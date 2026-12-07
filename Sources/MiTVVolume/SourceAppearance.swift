import Foundation

/// User overrides for TV signal-source display names and SF Symbols.
enum SourceIconChoice: String, CaseIterable, Identifiable {
    case hdmi
    case displayPort
    case usbC
    case cable
    case tv
    case desktop
    case game
    case switcher

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hdmi: return "HDMI"
        case .displayPort: return "DP"
        case .usbC: return "USB-C"
        case .cable: return "线缆"
        case .tv: return "电视"
        case .desktop: return "电脑"
        case .game: return "游戏"
        case .switcher: return "切换"
        }
    }

    var symbol: String {
        switch self {
        case .hdmi:
            return PanelSymbols.firstAvailable(["hdmi.cable", "hdmi.cable.fill", "h.square.fill"], fallback: "h.square.fill")
        case .displayPort:
            return PanelSymbols.firstAvailable(
                ["cable.connector.horizontal", "rectangle.connected.to.line.below"],
                fallback: "cable.connector.horizontal"
            )
        case .usbC:
            return PanelSymbols.firstAvailable(["usb.c", "usb.c.fill", "cable.connector"], fallback: "cable.connector")
        case .cable:
            return PanelSymbols.firstAvailable(["cable.connector", "cable.connector.horizontal"], fallback: "cable.connector")
        case .tv:
            return PanelSymbols.firstAvailable(["tv.inset.filled", "tv"], fallback: "tv")
        case .desktop:
            return "desktopcomputer"
        case .game:
            return "gamecontroller.fill"
        case .switcher:
            return PanelSymbols.signalSourcesMenu
        }
    }

    static func matching(symbol: String?) -> SourceIconChoice? {
        guard let symbol else { return nil }
        return allCases.first { $0.symbol == symbol }
    }
}
