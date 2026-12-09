#!/bin/bash
# Install the release zip (or matching dist app) into /Applications and relaunch.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
ZIP="$root/dist/MiTV-Volume-0.9.0.zip"
APP_SRC="$root/dist/MiTV Volume.app"
DST="/Applications/MiTV Volume.app"
stage="$(mktemp -d "${TMPDIR:-/tmp}/MiTV-Volume-install.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

echo "Stopping MiTVVolume…"
killall MiTVVolume 2>/dev/null || true
sleep 0.4

if [[ -f "$ZIP" ]]; then
  echo "Unpacking $ZIP…"
  ditto -x -k "$ZIP" "$stage"
  SRC="$stage/MiTV Volume.app"
elif [[ -d "$APP_SRC" ]]; then
  SRC="$APP_SRC"
else
  echo "missing release zip and app bundle under $root/dist" >&2
  echo "run ./scripts/build.sh first" >&2
  exit 1
fi

if [[ ! -f "$SRC/Contents/Resources/AppIcon.icns" || ! -f "$SRC/Contents/Resources/Assets.car" ]]; then
  echo "refusing to install: app icon resources missing from $SRC" >&2
  exit 1
fi

echo "Installing to $DST…"
rm -rf "$DST"
ditto --norsrc --noextattr "$SRC" "$DST"
xattr -cr "$DST" || true
codesign --force --sign - "$DST" >/dev/null

SIZE=$(stat -f%z "$DST/Contents/MacOS/MiTVVolume")
echo "Installed binary size: $SIZE (icons present)"
open "$DST"
echo "Done — click the menu-bar speaker icon to open the panel."
sleep 1
