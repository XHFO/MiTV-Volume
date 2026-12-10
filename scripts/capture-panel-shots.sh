#!/bin/bash
# Capture MITV_SCREENSHOT_DEMO panel shots over the live desktop wallpaper
# (so Liquid Glass refracts real background), then build the duo composite.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/docs/screenshots}"
mkdir -p "$out"
app="${QA_APP_DIR:-/Applications}/MiTV Volume.app"
bin="$app/Contents/MacOS/MiTVVolume"
# Extra wallpaper margin around the panel (points, converted with screen scale).
pad_pt="${SHOT_PAD_PT:-56}"

if [[ ! -x "$bin" ]]; then
  echo "missing app binary: $bin" >&2
  exit 1
fi

killall MiTVVolume 2>/dev/null || true
sleep 0.4
rm -f "$HOME/Library/Application Support/MiTVVolume/bridge.lock"
# Demo shots should show the full 流光溢彩 module.
defaults write local.xh.MiTVVolume SceneSectionExpanded -bool true 2>/dev/null || true

cat > /tmp/mitv-find-panel-window.swift <<'SWIFT'
import AppKit
let debug = CommandLine.arguments.contains("--debug")
let emitBounds = CommandLine.arguments.contains("--bounds")
func consider(_ w: [String: Any]) -> Bool {
  let owner = (w[kCGWindowOwnerName as String] as? String) ?? ""
  guard owner.contains("电视") || owner.localizedCaseInsensitiveContains("MiTV") else { return false }
  let bounds = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
  let width = bounds["Width"] ?? 0
  let height = bounds["Height"] ?? 0
  if debug {
    fputs("\(owner) \(Int(width))x\(Int(height)) id=\(w[kCGWindowNumber as String] ?? 0)\n", stderr)
  }
  return width >= 280 && height >= 120
}
func pick() -> [String: Any]? {
  let onscreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as! [[String: Any]]
  let tall = onscreen.filter(consider).sorted {
    (($0[kCGWindowBounds as String] as? [String: CGFloat])?["Height"] ?? 0)
      > (($1[kCGWindowBounds as String] as? [String: CGFloat])?["Height"] ?? 0)
  }
  if let first = tall.first { return first }
  let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]
  return all.first(where: consider)
}
guard let w = pick() else { exit(1) }
let id = w[kCGWindowNumber as String] as? Int ?? 0
if emitBounds {
  let b = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
  let x = b["X"] ?? 0
  let y = b["Y"] ?? 0
  let width = b["Width"] ?? 0
  let height = b["Height"] ?? 0
  // Global display coords (top-left origin) for screencapture -R.
  print("\(id) \(x) \(y) \(width) \(height)")
} else {
  print(id)
}
SWIFT
swiftc /tmp/mitv-find-panel-window.swift -o /tmp/mitv-find-panel-window

# Hide other apps briefly so wallpaper is what glass samples.
hide_others() {
  osascript <<'APPLESCRIPT' >/dev/null 2>&1 || true
tell application "System Events"
  set frontApp to name of first application process whose frontmost is true
end tell
tell application "Finder" to activate
delay 0.15
tell application "System Events" to set visible of (every process whose visible is true and name is not "Finder" and name is not "MiTVVolume" and name is not "小米电视音量" and background only is false) to false
APPLESCRIPT
}

capture_one() {
  local appearance="$1"
  local dest="$2"
  killall MiTVVolume 2>/dev/null || true
  sleep 0.35
  hide_others
  MITV_SCREENSHOT_DEMO=1 MITV_SCREENSHOT_APPEARANCE="$appearance" "$bin" >/tmp/mitv-shot-"$appearance".log 2>&1 &
  local pid=$!
  local info=""
  for i in $(seq 1 36); do
    sleep 0.25
    info="$(/tmp/mitv-find-panel-window --bounds 2>/dev/null || true)"
    if [[ -n "$info" && "$i" -ge 12 ]]; then
      local h
      h="$(awk '{print int($5+0.5)}' <<<"$info")"
      if [[ "$h" -ge 400 ]]; then
        break
      fi
    fi
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "MiTVVolume exited during $appearance capture" >&2
      cat /tmp/mitv-shot-"$appearance".log >&2 || true
      exit 2
    fi
  done
  if [[ -z "$info" ]]; then
    echo "panel window not found for $appearance" >&2
    /tmp/mitv-find-panel-window --debug || true
    exit 3
  fi
  sleep 1.0
  info="$(/tmp/mitv-find-panel-window --bounds 2>/dev/null || true)"
  local wid x y w h
  read -r wid x y w h <<<"$info"
  # screencapture -R uses global top-left points (may be negative on left displays).
  # Grow so wallpaper frames the glass — do not clamp to 0 (that captures the wrong screen).
  local rx ry rw rh
  rx=$(python3 -c "print(float('$x') - float('$pad_pt'))")
  ry=$(python3 -c "print(float('$y') - float('$pad_pt'))")
  rw=$(python3 -c "print(float('$w') + 2*float('$pad_pt'))")
  rh=$(python3 -c "print(float('$h') + 2*float('$pad_pt'))")
  echo "panel bounds id=$wid x=$x y=$y w=$w h=$h → region ${rx},${ry} ${rw}x${rh}"
  # Region capture keeps desktop wallpaper under Liquid Glass (window-only flattens it).
  screencapture -x -R"${rx},${ry},${rw},${rh}" "$dest"
  echo "wrote $dest (window $wid region ${rw}x${rh} @${rx},${ry} pad=${pad_pt}pt)"
  sips -g pixelWidth -g pixelHeight "$dest"
  killall MiTVVolume 2>/dev/null || true
}

light="$out/panel-v0.9.0-light.png"
dark="$out/panel-v0.9.0-dark.png"
duo="$out/panel-duo-v0.9.0.png"

capture_one light "$light"
capture_one dark "$dark"

cat > /tmp/mitv-compose-duo.swift <<'SWIFT'
import AppKit
let args = CommandLine.arguments
guard args.count >= 4 else { fputs("usage: light dark out\n", stderr); exit(1) }
guard let light = NSImage(contentsOfFile: args[1]),
      let dark = NSImage(contentsOfFile: args[2]) else {
  fputs("failed to load shots\n", stderr); exit(2)
}
let gap: CGFloat = 44
let pad: CGFloat = 28
let lw = light.size.width
let lh = light.size.height
let dw = dark.size.width
let dh = dark.size.height
let height = max(lh, dh)
let width = lw + dw + gap + pad * 2
let size = NSSize(width: width, height: height + pad * 2)
let image = NSImage(size: size)
image.lockFocus()
NSColor.clear.setFill()
NSRect(origin: .zero, size: size).fill()
light.draw(in: NSRect(x: pad, y: pad + (height - lh) / 2, width: lw, height: lh),
           from: .zero, operation: .sourceOver, fraction: 1)
dark.draw(in: NSRect(x: pad + lw + gap, y: pad + (height - dh) / 2, width: dw, height: dh),
          from: .zero, operation: .sourceOver, fraction: 1)
image.unlockFocus()
guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
  fputs("encode failed\n", stderr); exit(3)
}
try png.write(to: URL(fileURLWithPath: args[3]))
print("wrote \(args[3]) \(Int(width))x\(Int(height + pad * 2))")
SWIFT
swiftc /tmp/mitv-compose-duo.swift -o /tmp/mitv-compose-duo
/tmp/mitv-compose-duo "$light" "$dark" "$duo"

sips -Z 640 "$light" --out "$out/thumb-panel-v0.9.0.png" >/dev/null
cp -f "$duo" "$out/panel-v0.9.0.png"
sips -g pixelWidth -g pixelHeight "$light" "$dark" "$duo" "$out/thumb-panel-v0.9.0.png"
echo "done -> $out"
