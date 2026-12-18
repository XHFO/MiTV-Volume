#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
build="${BUILD_DIR:-${TMPDIR:-/tmp}/MiTVVolumeBuild}"
dist="${DIST_DIR:-$root/dist}"
mkdir -p "$build" "$dist"
export CLANG_MODULE_CACHE_PATH="$build/module-cache"
export SWIFT_MODULECACHE_PATH="$build/module-cache"
xcodebuild -project "$root/Driver/proxyAudioDevice.xcodeproj" -target ProxyAudioDevice \
  -configuration Release CONFIGURATION_BUILD_DIR="$build/driver" OBJROOT="$build/driver-obj" \
  SHARED_PRECOMPS_DIR="$build/precompiled" MODULE_CACHE_DIR="$build/module-cache" \
  CODE_SIGNING_ALLOWED=NO PRODUCT_BUNDLE_IDENTIFIER=local.xh.MiTVVolumeDriver \
  PRODUCT_NAME=MiTVVolumeDriver MARKETING_VERSION=0.3.6 CURRENT_PROJECT_VERSION=10 \
  MACOSX_DEPLOYMENT_TARGET=13.0 ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO build
# Build against the active macOS SDK (currently 27.x) so Liquid Glass symbols
# resolve correctly; Package.swift platforms still set the deployment floor.
sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
sdk_version="$(xcrun --sdk macosx --show-sdk-version)"
swift_sdk_flags=(-Xswiftc -sdk -Xswiftc "$sdk_path" -Xcc -isysroot -Xcc "$sdk_path")
printf 'Swift SDK: %s (%s)\n' "$sdk_version" "$sdk_path"
swift build --disable-sandbox --package-path "$root" --scratch-path "$build/swift" \
  -c release --arch arm64 --arch x86_64 "${swift_sdk_flags[@]}"
bin="$(swift build --disable-sandbox --package-path "$root" --scratch-path "$build/swift" -c release --arch arm64 --arch x86_64 "${swift_sdk_flags[@]}" --show-bin-path)"
stage="$(mktemp -d "${TMPDIR:-/tmp}/MiTVVolume-stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
chmod 755 "$stage"
# Filename becomes the Widget gallery parent name; keep it localized.
app="$stage/Applications/小米电视音量.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/MiTVVolume" "$app/Contents/MacOS/MiTVVolume"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.xh.MiTVVolume</string>
<key>CFBundleExecutable</key><string>MiTVVolume</string>
<key>CFBundleName</key><string>小米电视音量</string>
<key>CFBundleDisplayName</key><string>小米电视音量</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.13.0</string>
<key>CFBundleVersion</key><string>52</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>查找同一网络中的小米或 Redmi 电视，读取和调节音量。连接 XH 光流后，还可切换信号源和灯光场景。</string>
<key>NSBonjourServices</key>
<array>
  <string>_mitvvolume-lnp._tcp</string>
</array>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>CFBundleURLTypes</key>
<array>
  <dict>
    <key>CFBundleURLName</key><string>local.xh.MiTVVolume.widget</string>
    <key>CFBundleURLSchemes</key>
    <array><string>mitvvolume</string></array>
  </dict>
</array>
</dict></plist>
PLIST
# A reviewed Icon Composer document can be selected at build time.
icon_document="${APP_ICON_DOCUMENT:-$root/Resources/AppIcon.icon}"
if [ ! -d "$icon_document" ]; then
  printf 'missing app icon document: %s\n' "$icon_document" >&2
  exit 1
fi
icon_name="$(basename "$icon_document" .icon)"
xcrun actool "$icon_document" --compile "$app/Contents/Resources" \
  --platform macosx --target-device mac --minimum-deployment-target 13.0 \
  --app-icon "$icon_name" --output-partial-info-plist "$stage/icon-info.plist"
/usr/libexec/PlistBuddy -c "Merge $stage/icon-info.plist" "$app/Contents/Info.plist"
if [ ! -f "$app/Contents/Resources/AppIcon.icns" ] || [ ! -f "$app/Contents/Resources/Assets.car" ]; then
  printf 'actool did not emit AppIcon.icns / Assets.car\n' >&2
  exit 1
fi
ditto --norsrc --noextattr "$build/driver/MiTVVolumeDriver.driver" "$app/Contents/Resources/MiTVVolumeDriver.driver"
cp -X "$root/docs/GETTING_STARTED.md" "$app/Contents/Resources/GETTING_STARTED.md"
# Distribution builds can include the signed companion APK for offline use. A normal
# checkout with no APK configured gets releases from GitHub on demand.
if [[ -n "${XHFLOW_APK:-}" ]]; then
  digest="$(shasum -a 256 "$XHFLOW_APK" | awk '{print $1}')"
  if [[ "$digest" != "261c93558cffc01f73cf197c809d386ae19b6849a5a38dba753f316b6710c756" ]]; then
    echo "Unexpected XH Flow APK digest" >&2
    exit 1
  fi
  cp -X "$XHFLOW_APK" "$app/Contents/Resources/XHFlow-0.6.7.apk"
  chmod 644 "$app/Contents/Resources/XHFlow-0.6.7.apk"
  cp -X "$root/Resources/XHFlow-LICENSE.txt" "$app/Contents/Resources/"
fi
guide_images="$app/Contents/Resources/screenshots"
mkdir -p "$guide_images/0.12.1" "$guide_images/0.13.0"
# Exclude Finder metadata on screenshots, which invalidates codesigning.
cp -X "$root/docs/screenshots/0.12.1/"{panel,input-medium,scene-medium}-light.png "$guide_images/0.12.1/"
cp -X "$root/docs/screenshots/0.13.0/"*.png "$guide_images/0.13.0/"
cp "$root/Resources/enable-audio.sh" "$app/Contents/Resources/enable-audio.sh"
chmod 644 "$app/Contents/Resources/enable-audio.sh"
# WidgetKit extension (macOS 26+): interactive 流光溢彩 scene controls.
widget_stage="$stage/widget-build"
mkdir -p "$widget_stage"
# arm64-only: macOS 27 deprecates x86_64; universal fat widgets confuse chronod on Apple silicon.
appex="$(BUILD_DIR="$build" WIDGET_ARM64_ONLY=1 "$root/scripts/build-widget.sh" "$widget_stage" | tail -n 1)"
if [[ ! -d "$appex" ]]; then
  printf 'widget build did not produce an .appex at: %s\n' "$appex" >&2
  exit 1
fi
mkdir -p "$app/Contents/PlugIns"
ditto --norsrc --noextattr "$appex" "$app/Contents/PlugIns/MiTVVolumeWidget.appex"
if [[ ! -x "$app/Contents/PlugIns/MiTVVolumeWidget.appex/Contents/MacOS/MiTVVolumeWidget" ]]; then
  printf 'widget appex missing executable\n' >&2
  exit 1
fi
# Remove build-machine paths from debug symbols before signing public artifacts.
xcrun strip -S "$app/Contents/MacOS/MiTVVolume"
xcrun strip -S "$app/Contents/Resources/MiTVVolumeDriver.driver/Contents/MacOS/MiTVVolumeDriver"
xcrun strip -S "$app/Contents/PlugIns/MiTVVolumeWidget.appex/Contents/MacOS/MiTVVolumeWidget" || true
# SwiftPM may stamp an older LC_BUILD_VERSION; rewrite so AppKit / WidgetKit
# gate Liquid Glass and interactive widgets correctly on macOS 26+.
rewritten="$stage/MiTVVolume.sdkstamped"
vtool -set-build-version macos 26.0 "$sdk_version" -replace \
  -output "$rewritten" "$app/Contents/MacOS/MiTVVolume"
mv "$rewritten" "$app/Contents/MacOS/MiTVVolume"
chmod 755 "$app/Contents/MacOS/MiTVVolume"
widget_rewritten="$stage/MiTVVolumeWidget.sdkstamped"
vtool -set-build-version macos 26.0 "$sdk_version" -replace \
  -output "$widget_rewritten" \
  "$app/Contents/PlugIns/MiTVVolumeWidget.appex/Contents/MacOS/MiTVVolumeWidget"
mv "$widget_rewritten" "$app/Contents/PlugIns/MiTVVolumeWidget.appex/Contents/MacOS/MiTVVolumeWidget"
chmod 755 "$app/Contents/PlugIns/MiTVVolumeWidget.appex/Contents/MacOS/MiTVVolumeWidget"
# Ad-hoc (- ) keeps the app runnable, but WidgetKit's gallery only lists
# extensions signed with a real team identity (Apple Development / Developer ID).
identity="${CODESIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'\"' '/Apple Development|Developer ID Application/{print $2; exit}')"
fi
identity="${identity:--}"
printf 'Codesign identity: %s\n' "$identity"
widget_sign=(--force --sign "$identity" --entitlements "$root/Widget/MiTVVolumeWidget.entitlements" --generate-entitlement-der)
app_sign=(--force --sign "$identity" --entitlements "$root/Resources/MiTVVolume.entitlements" --generate-entitlement-der)
if [[ "$identity" != "-" ]]; then
  widget_sign+=(--options runtime)
  app_sign+=(--options runtime)
fi
codesign "${widget_sign[@]}" "$app/Contents/PlugIns/MiTVVolumeWidget.appex"
codesign --force --sign "$identity" "$app/Contents/Resources/MiTVVolumeDriver.driver"
codesign "${app_sign[@]}" "$app"
codesign --verify --deep --strict "$app"
printf 'Binary SDK stamp: '
vtool -show-build "$app/Contents/MacOS/MiTVVolume" | awk '/sdk /{print $2; exit}'
if [ -n "${QA_APP_DIR:-}" ]; then
  for stale in "MiTV Volume.app" "小米电视音量.app"; do
    if [ -e "$QA_APP_DIR/$stale" ]; then
      bak="$QA_APP_DIR/${stale}.replaced-$$"
      mv "$QA_APP_DIR/$stale" "$bak"
      mv "$bak" "${TMPDIR:-/tmp}/MiTV-Volume-replaced-$$" 2>/dev/null || true
    fi
  done
  ditto --norsrc --noextattr "$app" "$QA_APP_DIR/小米电视音量.app"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$QA_APP_DIR/小米电视音量.app" || true
  xattr -dr com.apple.quarantine "$QA_APP_DIR/小米电视音量.app" 2>/dev/null || true
fi
# Keep dist/.app in sync with the zip so local install scripts never pick a stale bundle.
rm -rf "$dist/小米电视音量.app" "$dist/MiTV Volume.app"
ditto --norsrc --noextattr "$app" "$dist/小米电视音量.app"
# The only downloadable item is one self-contained application. No separate installer.
ditto -c -k --norsrc --noextattr --keepParent "$app" "$dist/MiTV-Volume-0.13.0.zip"
printf 'Built: %s\n' "$dist/MiTV-Volume-0.13.0.zip"
