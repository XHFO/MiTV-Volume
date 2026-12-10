#!/bin/bash
# Build MiTVVolumeWidget.appex (macOS 26+) via Xcode so the binary uses
# -e _NSExtensionMain -fapplication-extension (required for chronod gallery).
# Prints ONLY the .appex path on stdout.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
stage="${1:?usage: build-widget.sh <stage-dir>}"
widget_xcode="$root/Widget/Xcode"
dd="${BUILD_DIR:-${TMPDIR:-/tmp}/MiTVVolumeBuild}/widget-dd"
appex_out="$stage/MiTVVolumeWidget.appex"
rm -rf "$appex_out" "$dd"
mkdir -p "$stage" "$widget_xcode/Sources" "$widget_xcode/Shared"

# Keep Xcode target sources in sync with the repo (single module, no VolumeCore import).
cp "$root/Widget/Sources/SceneWidget.swift" "$widget_xcode/Sources/SceneWidget.swift"
cp "$root/Widget/Sources/WidgetSourceIntent.swift" "$widget_xcode/Sources/WidgetSourceIntent.swift"
# SceneWidget in repo may `import VolumeCore`; the Xcode target compiles shared files in-process.
sed -i '' 's/^import VolumeCore$/\/\/ import VolumeCore — compiled into this target/' "$widget_xcode/Sources/SceneWidget.swift"
# Keep AppKit for NSWorkspace host activation from widget intents.
cp "$root/Sources/VolumeCore/VolumeSync.swift" "$widget_xcode/Shared/VolumeSync.swift"
cp "$root/Sources/VolumeCore/ScenePreset.swift" "$widget_xcode/Shared/ScenePreset.swift"
cp "$root/Sources/VolumeCore/WidgetSnapshot.swift" "$widget_xcode/Shared/WidgetSnapshot.swift"
cp "$root/Sources/VolumeCore/WidgetDeepLink.swift" "$widget_xcode/Shared/WidgetDeepLink.swift"
cp "$root/Sources/VolumeCore/BindSceneIntent.swift" "$widget_xcode/Shared/BindSceneIntent.swift"
cp "$root/Widget/Info.plist" "$widget_xcode/Info.plist"
cp "$root/Widget/MiTVVolumeWidget.entitlements" "$widget_xcode/MiTVVolumeWidget.entitlements"

if [[ ! -f "$widget_xcode/MiTVVolumeWidget.xcodeproj/project.pbxproj" ]]; then
  printf 'missing Widget/Xcode project — run once from repo bootstrap\n' >&2
  exit 1
fi

# Prefer a concrete identity for the final codesign; xcodebuild Automatic signing
# wants the generic "Apple Development" identity name.
resign_identity="${CODESIGN_IDENTITY:-}"
if [[ -z "$resign_identity" ]]; then
  resign_identity="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'\"' '/Apple Development|Developer ID Application/{print $2; exit}')"
fi
resign_identity="${resign_identity:--}"
xcode_identity="Apple Development"
if [[ "$resign_identity" == "-" ]]; then
  xcode_identity="-"
fi
printf 'widget xcode identity: %s (resign: %s)\n' "$xcode_identity" "$resign_identity" >&2

xcodebuild -project "$widget_xcode/MiTVVolumeWidget.xcodeproj" \
  -scheme MiTVVolumeWidget \
  -configuration Release \
  -derivedDataPath "$dd" \
  DEVELOPMENT_TEAM=2N92534HPD \
  CODE_SIGN_IDENTITY="$xcode_identity" \
  CODE_SIGN_STYLE=Automatic \
  MACOSX_DEPLOYMENT_TARGET=26.0 \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
  -allowProvisioningUpdates \
  build >&2

built="$dd/Build/Products/Release/MiTVVolumeWidget.appex"
if [[ ! -d "$built" ]]; then
  printf 'xcodebuild did not produce %s\n' "$built" >&2
  exit 1
fi
metadata="$built/Contents/Resources/Metadata.appintents/extract.actionsdata"
if [[ ! -f "$metadata" ]]; then
  printf 'widget appex missing Metadata.appintents — interactive Button(intent:) will not work\n' >&2
  exit 1
fi
if ! strings "$built/Contents/MacOS/MiTVVolumeWidget" | grep -q 'BindSceneIntent'; then
  printf 'widget binary missing BindSceneIntent symbol\n' >&2
  exit 1
fi
ditto --norsrc --noextattr "$built" "$appex_out"
# Re-sign with our entitlements file to be sure App Group + sandbox stick.
codesign_flags=(--force --sign "$resign_identity" --entitlements "$root/Widget/MiTVVolumeWidget.entitlements" --generate-entitlement-der)
if [[ "$resign_identity" != "-" ]]; then
  codesign_flags+=(--options runtime)
fi
codesign "${codesign_flags[@]}" "$appex_out" >&2
printf '%s\n' "$appex_out"
