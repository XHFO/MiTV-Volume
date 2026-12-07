import AppKit

/// Resolves SF Symbols with preferred names that may be missing on older catalogs.
enum PanelSymbols {
    static func available(_ name: String) -> String? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil ? nil : name
    }

    static func firstAvailable(_ names: [String], fallback: String) -> String {
        for name in names {
            if available(name) != nil { return name }
        }
        return fallback
    }

    /// HDMI / DP / USB-C / 内置 — prefer connector glyphs, never a TV set for HDMI.
    static func source(_ id: String) -> String {
        switch id {
        case "23", "24":
            // Prefer real HDMI glyph when the catalog has it; else H-square.
            return firstAvailable(["hdmi.cable", "hdmi.cable.fill", "h.square.fill"], fallback: "h.square.fill")
        case "29":
            return firstAvailable(
                ["cable.connector.horizontal", "rectangle.connected.to.line.below"],
                fallback: "cable.connector.horizontal"
            )
        case "30":
            // USB-C / Type-C plug shape.
            return firstAvailable(
                ["usb.c", "usb.c.fill", "cable.connector"],
                fallback: "cable.connector"
            )
        case "34", "__builtin__":
            return firstAvailable(["tv.inset.filled", "inset.filled.tv", "tv"], fallback: "tv")
        default:
            return firstAvailable(["cable.connector", "switch.2"], fallback: "cable.connector")
        }
    }

    static let signalSourcesMenu = firstAvailable(
        ["switch.2", "arrow.triangle.swap", "rectangle.on.rectangle.angled"],
        fallback: "switch.2"
    )
}
