#!/bin/bash
# Install the release zip (or matching dist app) into /Applications and relaunch.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
ZIP="$root/dist/MiTV-Volume-0.10.1.zip"
APP_SRC="$root/dist/小米电视音量.app"
DST="/Applications/小米电视音量.app"
APPEX_REL="Contents/PlugIns/MiTVVolumeWidget.appex"
LS="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
stage="$(mktemp -d "${TMPDIR:-/tmp}/MiTV-Volume-install.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

echo "Stopping MiTVVolume..."
killall MiTVVolume MiTVVolumeWidget chronod 2>/dev/null || true
sleep 0.4

if [[ -f "$ZIP" ]]; then
  echo "Unpacking ${ZIP}..."
  ditto -x -k "$ZIP" "$stage"
  SRC="$(find "$stage" -maxdepth 2 -name '*.app' -type d | head -1)"
elif [[ -d "$APP_SRC" ]]; then
  SRC="$APP_SRC"
elif [[ -d "$root/dist/MiTV Volume.app" ]]; then
  SRC="$root/dist/MiTV Volume.app"
else
  echo "missing release zip and app bundle under $root/dist" >&2
  echo "run ./scripts/build.sh first" >&2
  exit 1
fi

if [[ ! -f "$SRC/Contents/Resources/AppIcon.icns" || ! -f "$SRC/Contents/Resources/Assets.car" ]]; then
  echo "refusing to install: app icon resources missing from $SRC" >&2
  exit 1
fi

echo "Installing to $DST..."
# Drop stale LaunchServices / pluginkit records before replacing the bundle.
if [[ -d "$DST" ]]; then
  "$LS" -u "$DST" >/dev/null 2>&1 || true
  pluginkit -r "$DST/$APPEX_REL" >/dev/null 2>&1 || true
fi
rm -rf "$DST" "/Applications/MiTV Volume.app"
ditto --norsrc --noextattr "$SRC" "$DST"
xattr -cr "$DST" || true
# Keep the build's team signature — ad-hoc resign hides the widget from the gallery.
identity="${CODESIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'\"' '/Apple Development|Developer ID Application/{print $2; exit}')"
fi
if [[ -n "$identity" ]]; then
  codesign --force --sign "$identity" \
    --entitlements "$root/Widget/MiTVVolumeWidget.entitlements" \
    --generate-entitlement-der \
    --options runtime \
    "$DST/$APPEX_REL" >/dev/null
  codesign --force --sign "$identity" "$DST/Contents/Resources/MiTVVolumeDriver.driver" >/dev/null || true
  codesign --force --sign "$identity" \
    --entitlements "$root/Resources/MiTVVolume.entitlements" \
    --generate-entitlement-der \
    --options runtime \
    "$DST" >/dev/null
fi

# Force LaunchServices to re-read CFBundleVersion so chronod stops rejecting
# archives with "Bundle version did not match".
"$LS" -f -R "$DST" >/dev/null 2>&1 || "$LS" -f "$DST" || true
pluginkit -a "$DST/$APPEX_REL" >/dev/null 2>&1 || true
pluginkit -e use -i local.xh.MiTVVolume.SceneWidget >/dev/null 2>&1 || true
killall chronod 2>/dev/null || true

SIZE=$(stat -f%z "$DST/Contents/MacOS/MiTVVolume")
VER=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$DST/$APPEX_REL/Contents/Info.plist" 2>/dev/null || echo '?')
echo "Installed binary size: $SIZE (widget build $VER)"
open "$DST"
echo "Done — 小组件添加列表里找「小米电视音量」/「流光溢彩」。"
sleep 1
