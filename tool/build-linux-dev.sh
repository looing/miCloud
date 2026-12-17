#!/usr/bin/env bash
set -euo pipefail
src=$1
version=$2
shift 2
base=/opt/micloud-build
export PATH="$base/flutter/bin:$base/sdk-go/bin:$HOME/.cargo/bin:/usr/local/bin:/usr/bin:/bin"
export PUB_CACHE="$base/pub" GOMAXPROCS=6 CARGO_BUILD_JOBS=5
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn PUB_HOSTED_URL=https://pub.flutter-io.cn
export GOPROXY=https://goproxy.cn,https://proxy.golang.org,direct RUSTUP_DIST_SERVER=https://rsproxy.cn
for tool in flutter go cargo clang ninja cmake rsync; do
  command -v "$tool" >/dev/null || { echo "Missing WSL dependency: $tool" >&2; exit 1; }
done
mkdir -p "$base"
exec 9>"$base/idea.lock"
flock -n 9 || { echo "Another Linux build is running" >&2; exit 1; }
stage=$(mktemp -d "$base/src.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
tar -xf "$src/.micloud/linux-src.tar" -C "$stage"
test -f "$stage/core/Clash.Meta/go.mod"
test -f "$stage/plugins/prism_ui/pubspec.yaml"
# Only sync project sources; the build directory and caches belong to WSL.
if mkdir "$base/idea" 2>/dev/null; then
  touch "$base/idea/.micloud-wsl-cache"
fi
if [[ -L "$base/idea" || ! -f "$base/idea/.micloud-wsl-cache" ]]; then
  echo "Refusing to sync into an unmanaged directory: $base/idea" >&2
  exit 1
fi
rsync -a --delete --exclude=/.micloud-wsl-cache --exclude=/build --exclude=/.dart_tool --exclude=/libclash \
  --exclude=/linux/flutter/ephemeral --exclude=target/ "$stage/" "$base/idea/"
cd "$base/idea"
sed -i '/^targets = \[/,/^]/c\targets = ["x86_64-unknown-linux-gnu"]' plugins/rust_api/rust/rust-toolchain.toml
# Flutter filters proxy variables from native hooks. Warm Go's default cache first.
(cd core && CGO_ENABLED=0 go list -mod=readonly -deps -tags=with_gvisor ./cmd/core >/dev/null)
flutter --no-version-check pub get --offline || flutter --no-version-check pub get
flags=()
for define in "$@"; do flags+=("--dart-define=$define"); done
if [[ $(wslinfo --networking-mode 2>/dev/null || true) == nat ]]; then
  host=$(ip route show default | awk 'NR==1 {print $3}')
  if [[ -n $host ]]; then
    for entry in PANEL_BASE_URL:8080 MICLOUD_BASE_URL:2002 PANEL_WEB_URL:9527; do
      key=${entry%:*}
      if [[ " $* " != *" $key="* ]]; then
        flags+=("--dart-define=$key=http://$host:${entry#*:}")
      fi
    done
    echo "WSL gateway for unset service addresses: $host"
  fi
fi
flutter --no-version-check build linux --debug --no-pub --build-name="$version" "${flags[@]}"
bundle=build/linux/x64/debug/bundle
for file in miCloud FlClashCore FlClashHelperService; do test -x "$bundle/$file"; done
test -s "$bundle/manifest.json"
tar czf "$src/dist/dev/miCloud-$version-linux-x64-debug.tar.gz" -C "$bundle" .
