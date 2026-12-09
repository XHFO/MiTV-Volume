#!/bin/bash
# Capture MITV_SCREENSHOT_DEMO panel shots (light + dark) and build the duo composite.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/docs/screenshots}"
mkdir -p "$out"
app="${QA_APP_DIR:-/Applications}/MiTV Volume.app"
bin="$app/Contents/MacOS/MiTVVolume"

if [[ ! -x "$bin" ]]; then
  echo "missing app binary: $bin" >&2
  exit 1
fi

killall MiTVVolume 2>/dev/null || true
sleep 0.4
rm -f "$HOME/Library/Application Support/MiTVVolume/bridge.lock"

cat > /tmp/mitv-find-panel-window.swift <<'SWIFT'
import AppKit
let debug = CommandLine.arguments.contains("--debug")
func consider(_ w: [String: Any]) -> Bool {
  let owner = (w[kCGWindowOwnerName as String] as? String) ?? ""
  guard owner.contains("电视") || owner.localizedCaseInsensitiveContains("MiTV") else { return false }
  let bounds = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
  let width = bounds["Width"] ?? 0
  let height = bounds["Height"] ?? 0
  if debug {
    fputs("\(owner) \(Int(width))x\(Int(height)) id=\(w[kCGWindowNumber as String] ?? 0)\n", stderr)
  }
  // Panel ~328pt wide; ignore status-item chrome. Wait for expanded height when possible.
  return width >= 280 && height >= 120
}
let onscreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as! [[String: Any]]
for w in onscreen where consider(w) {
  // Prefer taller (laid-out) panels first.
  let bounds = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
  if (bounds["Height"] ?? 0) >= 400 {
    print(w[kCGWindowNumber as String] as? Int ?? 0)
    exit(0)
  }
}
for w in onscreen where consider(w) {
  print(w[kCGWindowNumber as String] as? Int ?? 0)
  exit(0)
}
let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]
for w in all where consider(w) {
  print(w[kCGWindowNumber as String] as? Int ?? 0)
  exit(0)
}
exit(1)
SWIFT
swiftc /tmp/mitv-find-panel-window.swift -o /tmp/mitv-find-panel-window

capture_one() {
  local appearance="$1"
  local dest="$2"
  killall MiTVVolume 2>/dev/null || true
  sleep 0.35
  MITV_SCREENSHOT_DEMO=1 MITV_SCREENSHOT_APPEARANCE="$appearance" "$bin" >/tmp/mitv-shot-"$appearance".log 2>&1 &
  local pid=$!
  local wid=""
  # Wait up to ~8s for demo relayout to expand the panel.
  for i in $(seq 1 32); do
    sleep 0.25
    wid="$(/tmp/mitv-find-panel-window 2>/dev/null || true)"
    if [[ -n "$wid" && "$i" -ge 10 ]]; then
      break
    fi
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "MiTVVolume exited during $appearance capture" >&2
      cat /tmp/mitv-shot-"$appearance".log >&2 || true
      exit 2
    fi
  done
  if [[ -z "$wid" ]]; then
    echo "panel window not found for $appearance" >&2
    /tmp/mitv-find-panel-window --debug || true
    exit 3
  fi
  sleep 0.8
  wid="$(/tmp/mitv-find-panel-window 2>/dev/null || true)"
  screencapture -l"$wid" "$dest"
  echo "wrote $dest (window $wid)"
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
