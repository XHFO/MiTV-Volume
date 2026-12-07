import AppKit

/// System Settings ▸ Appearance ▸ Liquid Glass slider (`NSGlassTintAmount` 0…1).
/// Panel shell follows Control Center / menu-bar HUD grade: neutral regular glass,
/// no custom cool tint (that reads as muddy gray in light mode).
@MainActor enum GlassAppearance {
    static let tintAmountKey = "NSGlassTintAmount"
    static let iconThemeKey = "AppleIconAppearanceTheme"

    static var signature: String {
        "\(String(format: "%.3f", tintAmount))|\(iconThemeToken)|\(reduceTransparency)"
    }

    /// 0 = clearer; 1 = denser frost. Absent key ≈ system default 0.5.
    static var tintAmount: CGFloat {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: tintAmountKey) != nil else { return 0.5 }
        let value = defaults.object(forKey: tintAmountKey)
        if let number = value as? NSNumber {
            return CGFloat(number.doubleValue).clamped(to: 0...1)
        }
        if let string = value as? String, let double = Double(string) {
            return CGFloat(double).clamped(to: 0...1)
        }
        return 0.5
    }

    static var iconThemeToken: String {
        (UserDefaults.standard.string(forKey: iconThemeKey) ?? "RegularLight")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var reduceTransparency: Bool {
        UserDefaults.standard.bool(forKey: "AppleReduceTransparency")
            || UserDefaults(suiteName: "com.apple.universalaccess")?.bool(forKey: "reduceTransparency") == true
    }

    static var prefersClearGlass: Bool { iconThemeToken.hasPrefix("Clear") }
    static var prefersTintedGlass: Bool { iconThemeToken.hasPrefix("Tinted") }

    @available(macOS 26.0, *)
    static func apply(to glass: NSGlassEffectView) {
        // Match menu-bar Control Center / “声音” popover: regular glass, no custom tint.
        // System Liquid Glass slider still tints the material globally; we must not
        // pile a cool gray tintColor on top (that is what made light mode look dirty).
        glass.style = .regular
        glass.tintColor = nil
        if #available(macOS 27.0, *) {
            glass.effectIsInteractive = false
        }
        glass.setValue(1, forKey: "_placesContentAboveGlass")
        glass.setValue(2, forKey: "_adaptiveAppearance")
    }
}

private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

@MainActor final class GlassAppearanceObserver: NSObject {
    var onChange: (() -> Void)?
    private var pollTimer: Timer?
    private var lastSignature = ""

    func start() {
        let defaults = UserDefaults.standard
        for key in [GlassAppearance.tintAmountKey, GlassAppearance.iconThemeKey, "AppleReduceTransparency"] {
            defaults.addObserver(self, forKeyPath: key, options: [.new], context: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(emit),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(emit),
            name: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil
        )
        lastSignature = GlassAppearance.signature
    }

    func stop() {
        stopPolling()
        let defaults = UserDefaults.standard
        for key in [GlassAppearance.tintAmountKey, GlassAppearance.iconThemeKey, "AppleReduceTransparency"] {
            defaults.removeObserver(self, forKeyPath: key)
        }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
    }

    func startPollingWhileVisible() {
        stopPolling()
        lastSignature = GlassAppearance.signature
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func poll() {
        let next = GlassAppearance.signature
        guard next != lastSignature else { return }
        lastSignature = next
        onChange?()
    }

    override func observeValue(
        forKeyPath keyPath: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.lastSignature = GlassAppearance.signature
            self?.onChange?()
        }
    }

    @objc private func emit(_ notification: Notification) {
        lastSignature = GlassAppearance.signature
        onChange?()
    }
}
