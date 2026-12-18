#!/bin/bash
set -euo pipefail
umask 077
base="$HOME/.local/share/micloud-dev"
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
export GOPROXY=https://goproxy.cn,direct
export npm_config_registry=https://registry.npmmirror.com
export RUSTUP_DIST_SERVER=https://rsproxy.cn
export RUSTUP_UPDATE_ROOT=https://rsproxy.cn/rustup
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
if [[ -d "$base/rustup/toolchains" ]]; then
  export RUSTUP_HOME="$base/rustup" CARGO_HOME="$base/cargo"
fi
if [[ -x "$base/gems/bin/pod" ]]; then
  export GEM_HOME="$base/gems"
  export PATH="$GEM_HOME/bin:/usr/local/opt/ruby/bin:$PATH"
fi
export PATH="$base/bin:$base/node_modules/.bin:$base/flutter/bin:$HOME/develop/flutter/bin:$HOME/development/flutter/bin:$HOME/flutter/bin:$HOME/.cargo/bin:$HOME/.pub-cache/bin:/usr/local/go/bin:/usr/local/bin:/opt/homebrew/bin:$PATH"
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  for xcode in /Applications/Xcode.app "$HOME/Applications/Xcode.app" "$HOME/Downloads/Xcode.app"; do
    if [[ -x "$xcode/Contents/Developer/usr/bin/xcodebuild" ]]; then
      if [[ "$xcode" == "$HOME/Downloads/Xcode.app" ]]; then
        codesign -v -R='anchor apple and identifier "com.apple.dt.Xcode"' "$xcode"
      fi
      export DEVELOPER_DIR="$xcode/Contents/Developer"
      break
    fi
  done
fi
export RUSTUP_TOOLCHAIN="${MICLOUD_RUST_VERSION:?Missing Rust version}"
export CARGO_BUILD_JOBS=2 GOMAXPROCS=2
# Direct connections for all remote builds, regardless of local proxy state.
unset http_proxy https_proxy all_proxy ftp_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY FTP_PROXY
unset npm_config_proxy npm_config_https_proxy NPM_CONFIG_PROXY NPM_CONFIG_HTTPS_PROXY
export NO_PROXY='*' no_proxy='*' CARGO_HTTP_PROXY='' npm_config_noproxy='*'
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.proxy GIT_CONFIG_VALUE_0=''
mode=$1
if [[ "$mode" == check ]]; then
  [[ $(uname -s) == Darwin && $(uname -m) == x86_64 ]] || { echo "Expected Intel macOS"; exit 1; }
  sw_vers
  missing=0
  for cmd in git flutter dart go cargo rustc xcodebuild xcrun codesign; do
    command -v "$cmd" || { echo "Missing: $cmd"; missing=1; }
  done
  for cmd in npm appdmg; do
    command -v "$cmd" || echo "DMG only: install $cmd"
  done
  if [[ $(stat -f '%Su' /dev/console) != "$(id -un)" ]]; then
    echo "Sign into the Mac desktop with the SSH account first."
    missing=1
  fi
  if ! xcodebuild -version || ! xcrun --sdk macosx --show-sdk-path || ! xcodebuild -checkFirstLaunchStatus; then
    echo "Install and open full Xcode, then finish first-launch setup."
    missing=1
  fi
  if command -v flutter >/dev/null; then flutter --no-version-check --version || missing=1; fi
  if command -v go >/dev/null; then go version || missing=1; fi
  if ! rustup run "$RUSTUP_TOOLCHAIN" rustc --version; then
    echo "Missing pinned Rust toolchain: $RUSTUP_TOOLCHAIN"
    missing=1
  fi
  if command -v pod >/dev/null; then
    pod --version || missing=1
  else
    echo "CocoaPods unavailable for plugins requiring it"
  fi
  df -h "$HOME"
  [[ $missing == 0 ]] || exit 1
  exit 0
fi

case "$mode" in debug|release|dmg) ;; *) exit 2 ;; esac
work=$(mktemp -d "$HOME/micloud-test.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
cd "$work"
tar -xzf -
if pgrep -x miCloud >/dev/null; then
  echo "Quit miCloud on the Mac before testing."
  exit 1
fi
if ! git -C plugins/prism_ui apply --reverse --check ../../tool/prism-hover.patch 2>/dev/null; then
  git -C plugins/prism_ui apply ../../tool/prism-hover.patch
fi
plutil -replace FLTEnableImpeller -bool NO macos/Runner/Info.plist
read -r bundle checksum < mac-ca.txt
ca=core/Clash.Meta/component/ca/ca-certificates.crt
curl -q --noproxy '*' -fsSL --retry 3 -o "$ca" "https://curl.se/ca/$bundle"
echo "$checksum  $ca" | shasum -a 256 -c -
flutter --no-version-check pub get
# Reuse only verified dependencies in the temporary Intel test project.
project=macos/Runner.xcodeproj/project.pbxproj
swift_hash=dcd8e5ec7b20398467028fdb42df1b9bee7c7eb8a0b1a2bd3dc158c4cc65fc97
if [[ -f "$base/swift.tgz" ]] && grep -Fq '"https://github.com/sindresorhus/LaunchAtLogin"' "$project"; then
  echo "$swift_hash  $base/swift.tgz" | shasum -a 256 -c -
  mkdir LaunchAtLogin
  tar -xzf "$base/swift.tgz" --strip-components 1 -C LaunchAtLogin
  git -C LaunchAtLogin init -q -b main
  git -C LaunchAtLogin add -f .
  git -C LaunchAtLogin -c user.name=Local -c user.email=local@example.invalid -c commit.gpgSign=false commit -qm 'LaunchAtLogin 9a894d7'
  sed -i '' "s|https://github.com/sindresorhus/LaunchAtLogin\"|file://$work/LaunchAtLogin\"|" "$project"
fi
sqlite_hash=6de79c73a781d6ce54d2303dd2cc509a7f7f27040cec0576bb50b4443fe135c8
if [[ -f "$base/libsqlite3.dylib" ]] && grep -Fq '/sqlite3-3.9.1/' .dart_tool/package_config.json; then
  echo "$sqlite_hash  $base/libsqlite3.dylib" | shasum -a 256 -c -
  sqdir=".dart_tool/hooks_runner/shared/sqlite3/build/download-${sqlite_hash:0:8}"
  mkdir -p "$sqdir"
  cp "$base/libsqlite3.dylib" "$sqdir/"
fi
export MICLOUD_BUILD_ID="$(date +%Y%m%d)-01"
defines=("--dart-define=SAFE_MODE=true" "--dart-define=APP_ENV=pre" "--dart-define=UPDATE_CHANNEL=beta" "--dart-define=MICLOUD_BUILD_ID=$MICLOUD_BUILD_ID")
while IFS= read -r pair; do
  case "$pair" in
    PANEL_BASE_URL=*|MICLOUD_BASE_URL=*|PANEL_WEB_URL=*)
      export "$pair"
      defines+=("--dart-define=$pair") ;;
    *) exit 2 ;;
  esac
done < mac-services.txt

if [[ "$mode" == dmg ]]; then
  command -v appdmg >/dev/null || { echo "Install appdmg with npm first"; exit 1; }
  MICLOUD_MAC_SAFE_MODE=true dart setup.dart macos --env pre --targets dmg
  set -- dist/miCloud-*-macos-amd64.dmg
  [[ $# == 1 && -f "$1" ]] || { echo "Expected one Intel DMG"; exit 1; }
  TMPDIR="$work" bash tool/verify-macos-dmg.sh amd64 "$1"
  mkdir -p "$HOME/Downloads"
  dest="$HOME/Downloads/miCloud-test-$(date +%Y%m%d-%H%M%S).dmg"
  cp "$1" "$dest"
  echo "DMG startup passed: $dest"
  exit 0
fi

flutter build macos "--$mode" --no-pub "${defines[@]}"
config=Release
if [[ "$mode" == debug ]]; then config=Debug; fi
app="$work/build/macos/Build/Products/$config/miCloud.app"
codesign --verify --deep --strict --verbose=2 "$app"
codesign -d --entitlements :- "$app" > entitlements.plist
plutil -lint entitlements.plist
if /usr/libexec/PlistBuddy -c 'Print :keychain-access-groups' entitlements.plist >/dev/null 2>&1; then
  echo "Unexpected keychain access group"
  exit 1
fi
for exe in miCloud FlClashCore; do
  lipo "$app/Contents/MacOS/$exe" -verify_arch x86_64
done
echo "Starting miCloud on the Mac. Quit it from the tray to finish."
"$app/Contents/MacOS/miCloud" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' HUP INT TERM
sleep 12
if ! kill -0 "$pid" 2>/dev/null; then
  echo "Startup failed. Check Console > Crash Reports on the Mac."
  wait "$pid" || true
  exit 1
fi
echo "Startup passed (12 seconds). Safe mode: check the interface on the Mac."
wait "$pid"
