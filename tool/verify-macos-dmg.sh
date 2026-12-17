#!/usr/bin/env bash
set -euo pipefail

[[ $# == 2 && -f "$2" ]] || { echo "Expected an architecture and one DMG" >&2; exit 1; }
case "$1" in
  amd64) arch=x86_64 ;;
  arm64) arch=arm64 ;;
  *) exit 1 ;;
esac

tmp=$(mktemp -d)
mkdir "$tmp/mount"
hdiutil attach -readonly -nobrowse -mountpoint "$tmp/mount" "$2"
trap 'hdiutil detach "$tmp/mount"' EXIT
app="$tmp/miCloud.app"
ditto "$tmp/mount/miCloud.app" "$app"
hdiutil detach "$tmp/mount"
trap - EXIT

bin="$app/Contents/MacOS"
for exe in miCloud FlClashCore; do
  test -x "$bin/$exe"
  lipo "$bin/$exe" -verify_arch "$arch"
done
codesign --verify --deep --strict --verbose=2 "$app"
codesign -d --entitlements :- "$app" > "$tmp/entitlements.plist"
plutil -lint "$tmp/entitlements.plist"
for key in keychain-access-groups com.apple.security.get-task-allow; do
  if /usr/libexec/PlistBuddy -c "Print :$key" "$tmp/entitlements.plist" >/dev/null 2>&1; then
    echo "Unexpected release entitlement: $key" >&2
    exit 1
  fi
done

"$bin/miCloud" > "$tmp/start.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sleep 12
if ! kill -0 "$pid" || grep -Eq 'Unhandled Exception|EXCEPTION CAUGHT BY|Failed to start Flutter' "$tmp/start.log"; then
  echo "miCloud startup check failed on $arch" >&2
  tail -60 "$tmp/start.log"
  exit 1
fi
