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
app="$stage/Applications/MiTV Volume.app"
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
<key>CFBundleShortVersionString</key><string>0.9.0</string>
<key>CFBundleVersion</key><string>35</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>读取并同步你指定的小米电视音量，并通过电视端 XH 光流读取信号源、写入场景预设。</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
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
cp "$root/Resources/enable-audio.sh" "$app/Contents/Resources/enable-audio.sh"
chmod 644 "$app/Contents/Resources/enable-audio.sh"
# Remove build-machine paths from debug symbols before signing public artifacts.
xcrun strip -S "$app/Contents/MacOS/MiTVVolume"
xcrun strip -S "$app/Contents/Resources/MiTVVolumeDriver.driver/Contents/MacOS/MiTVVolumeDriver"
# SwiftPM links with -target macos14.0 and stamps LC_BUILD_VERSION sdk=14.0 even
# when compiling against the 27.x SDK. AppKit gates Liquid Glass on the stamped
# SDK, so rewrite it before signing.
rewritten="$stage/MiTVVolume.sdkstamped"
vtool -set-build-version macos 14.0 "$sdk_version" -replace \
  -output "$rewritten" "$app/Contents/MacOS/MiTVVolume"
mv "$rewritten" "$app/Contents/MacOS/MiTVVolume"
chmod 755 "$app/Contents/MacOS/MiTVVolume"
codesign --force --sign - "$app/Contents/Resources/MiTVVolumeDriver.driver"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
printf 'Binary SDK stamp: '
vtool -show-build "$app/Contents/MacOS/MiTVVolume" | awk '/sdk /{print $2; exit}'
if [ -n "${QA_APP_DIR:-}" ]; then
  if [ -e "$QA_APP_DIR/MiTV Volume.app" ]; then
    bak="$QA_APP_DIR/MiTV Volume.app.replaced-$$"
    mv "$QA_APP_DIR/MiTV Volume.app" "$bak"
    mv "$bak" "${TMPDIR:-/tmp}/MiTV-Volume-replaced-$$" 2>/dev/null || true
  fi
  ditto --norsrc --noextattr "$app" "$QA_APP_DIR/MiTV Volume.app"
fi
# Keep dist/.app in sync with the zip so local install scripts never pick a stale bundle.
rm -rf "$dist/MiTV Volume.app"
ditto --norsrc --noextattr "$app" "$dist/MiTV Volume.app"
# The only downloadable item is one self-contained application. No separate installer.
ditto -c -k --norsrc --noextattr --keepParent "$app" "$dist/MiTV-Volume-0.9.0.zip"
printf 'Built: %s\n' "$dist/MiTV-Volume-0.9.0.zip"
