import AppKit
import SwiftUI
import VolumeCore

/// Status-item drawer. Shell uses frosted `NSGlassEffectView` (Gaussian blur base);
/// interactive chips / slider use SwiftUI Liquid Glass inside the content.
@MainActor final class ControlPanelPresenter {
    private var panel: NSPanel?
    private var hosting: NSHostingView<ControlPanelRoot>?
    private var glassChrome: NSView?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private weak var anchoredButton: NSStatusBarButton?
    private let appearanceObserver = GlassAppearanceObserver()
    private(set) var isVisible = false
    var onVisibilityChange: ((Bool) -> Void)?

    private let drawerWidth: CGFloat = 328
    private let preferredMaxHeight: CGFloat = 640
    private let cornerRadius: CGFloat = 14

    init() {
        appearanceObserver.onChange = { [weak self] in
            self?.reapplyGlassFromSystem()
        }
        appearanceObserver.start()
    }

    func toggle(relativeTo button: NSStatusBarButton?, model: ControlPanelModel, actions: ControlPanelActions) {
        if isVisible { dismiss(); return }
        present(relativeTo: button, model: model, actions: actions)
    }

    func present(relativeTo button: NSStatusBarButton?, model: ControlPanelModel, actions: ControlPanelActions) {
        guard let button, let buttonWindow = button.window else { return }
        dismissKeepingObserver()

        let root = ControlPanelRoot(model: model, actions: actions) { [weak self] in
            self?.dismiss()
        }
        let hosting = NSHostingView(rootView: root)
        configureHosting(hosting)

        let fitting = measuredContentSize(for: hosting)
        let placed = frameForPresentation(
            preferredSize: NSSize(width: drawerWidth, height: max(fitting.height, 140)),
            relativeTo: button,
            in: buttonWindow
        )
        hosting.frame = NSRect(origin: .zero, size: placed.size)

        let chrome = makeGlassChrome(hosting: hosting, size: placed.size)

        // Nonactivating + keyable: stays out of the way until a TextField needs typing.
        let panel = KeyablePanel(
            contentRect: NSRect(origin: .zero, size: placed.size),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.contentView = chrome
        panel.setFrame(placed, display: true)

        self.panel = panel
        self.hosting = hosting
        self.glassChrome = chrome
        self.anchoredButton = button
        isVisible = true
        onVisibilityChange?(true)
        panel.orderFrontRegardless()
        installClickMonitors(statusButton: button)
        appearanceObserver.startPollingWhileVisible()
    }

    /// Call before focusing a TextField — menu-bar panels otherwise accept selection but not keys.
    func makeKeyForEditing() {
        guard let panel else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        appearanceObserver.stopPolling()
        dismissKeepingObserver()
    }

    private func dismissKeepingObserver() {
        guard isVisible || panel != nil else { return }
        removeClickMonitors()
        panel?.orderOut(nil)
        panel = nil
        hosting = nil
        glassChrome = nil
        if isVisible {
            isVisible = false
            onVisibilityChange?(false)
        }
    }

    func refresh(model: ControlPanelModel, actions: ControlPanelActions) {
        guard let hosting else { return }
        hosting.rootView = ControlPanelRoot(model: model, actions: actions) { [weak self] in
            self?.dismiss()
        }
        relayoutToFittingSize()
    }

    /// Remeasure SwiftUI content after local expand/collapse so the panel
    /// grows immediately — without waiting for a mouse-move redraw.
    func relayoutToFittingSize() {
        guard isVisible, let hosting, let panel, let button = anchoredButton, let buttonWindow = button.window else {
            return
        }
        hosting.invalidateIntrinsicContentSize()
        hosting.needsLayout = true
        hosting.layoutSubtreeIfNeeded()
        let fitting = measuredContentSize(for: hosting)
        let placed = frameForPresentation(
            preferredSize: NSSize(width: drawerWidth, height: max(fitting.height, 140)),
            relativeTo: button,
            in: buttonWindow
        )
        hosting.frame = NSRect(origin: .zero, size: placed.size)
        resizeChrome(to: placed.size)
        if #available(macOS 26.0, *), let glass = glassChrome as? NSGlassEffectView {
            GlassAppearance.apply(to: glass)
        }
        panel.setFrame(placed, display: true)
        panel.displayIfNeeded()
    }

    private func reapplyGlassFromSystem() {
        guard isVisible, let panel, let hosting, let button = anchoredButton, let buttonWindow = button.window else {
            return
        }
        detachHosting(hosting)
        let chrome = makeGlassChrome(hosting: hosting, size: panel.frame.size)
        panel.contentView = chrome
        glassChrome = chrome
        relayoutToFittingSize()
    }

    private func detachHosting(_ hosting: NSHostingView<ControlPanelRoot>) {
        if #available(macOS 26.0, *), let old = glassChrome as? NSGlassEffectView {
            old.contentView = nil
        } else {
            hosting.removeFromSuperview()
        }
    }

    private func resizeChrome(to size: NSSize) {
        glassChrome?.setFrameSize(size)
        if #available(macOS 26.0, *), let glass = glassChrome as? NSGlassEffectView {
            glass.contentView?.frame = NSRect(origin: .zero, size: size)
        }
    }

    private func configureHosting(_ hosting: NSHostingView<ControlPanelRoot>) {
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.layer?.isOpaque = false
    }

    /// `fittingSize` collapses `ScrollView` content to a stub (~140pt), which made
    /// marketing captures look like a broken truncated panel. Prefer a full drawer
    /// height in screenshot demo; otherwise clamp fittingSize into the normal range.
    private func measuredContentSize(for hosting: NSHostingView<ControlPanelRoot>) -> NSSize {
        if Self.isScreenshotDemoProcess {
            // Match previous 0.9.0 site shots (~600pt content @2x → ~1200px).
            return NSSize(width: drawerWidth, height: preferredMaxHeight)
        }
        let fitted = hosting.fittingSize.height
        let height = min(preferredMaxHeight, max(fitted, 140))
        return NSSize(width: drawerWidth, height: height)
    }

    private static var isScreenshotDemoProcess: Bool {
        let flag = ProcessInfo.processInfo.environment["MITV_SCREENSHOT_DEMO"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return flag == "1" || flag == "true" || flag == "yes"
    }

    private func makeGlassChrome(hosting: NSHostingView<ControlPanelRoot>, size: NSSize) -> NSView {
        if GlassAppearance.reduceTransparency {
            return makeMenuMaterialChrome(hosting: hosting, size: size)
        }

        if #available(macOS 26.0, *) {
            var chrome: NSView!
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0
                ctx.allowsImplicitAnimation = false
                let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: size))
                glass.cornerRadius = cornerRadius
                hosting.frame = NSRect(origin: .zero, size: size)
                glass.contentView = hosting
                GlassAppearance.apply(to: glass)
                chrome = glass
            }
            return chrome
        }

        return makeMenuMaterialChrome(hosting: hosting, size: size)
    }

    private func makeMenuMaterialChrome(hosting: NSHostingView<ControlPanelRoot>, size: NSSize) -> NSView {
        // Pre-Liquid Glass / Reduce Transparency: same semantic as menu-bar popovers.
        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        effect.material = .menu
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = cornerRadius
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 0.5
        effect.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.55).cgColor
        hosting.frame = effect.bounds
        hosting.autoresizingMask = [.width, .height]
        if hosting.superview !== effect {
            hosting.removeFromSuperview()
            effect.addSubview(hosting)
        }
        return effect
    }

    private func frameForPresentation(
        preferredSize: NSSize,
        relativeTo button: NSStatusBarButton,
        in buttonWindow: NSWindow
    ) -> NSRect {
        if Self.isScreenshotDemoProcess {
            return screenshotDemoFrame(size: preferredSize)
        }
        return placedFrame(preferredSize: preferredSize, relativeTo: button, in: buttonWindow)
    }

    /// Full drawer centered for marketing captures.
    /// Prefer the menu-bar/`main` screen so glass samples that display's wallpaper
    /// (pointer can sit on a left external display with negative global coords).
    private func screenshotDemoFrame(size: NSSize) -> NSRect {
        let screen = NSScreen.main
            ?? NSScreen.screens.max(by: {
                ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height)
            })
        let visible = screen?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width = size.width
        let height = min(preferredMaxHeight, max(size.height, 500))
        return NSRect(
            x: visible.midX - width / 2,
            y: visible.midY - height / 2,
            width: width,
            height: height
        )
    }

    /// Fit the panel on-screen under the status item. When content grows past the
    /// space below the menu bar, raise and/or clamp height so options stay visible.
    private func placedFrame(
        preferredSize: NSSize,
        relativeTo button: NSStatusBarButton,
        in buttonWindow: NSWindow
    ) -> NSRect {
        let buttonRect = button.convert(button.bounds, to: nil)
        let anchor = buttonWindow.convertToScreen(buttonRect)
        let visible = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame
            ?? NSScreen.screens.first?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let margin: CGFloat = 8
        let gap: CGFloat = 6

        let maxHeight = min(preferredMaxHeight, max(160, visible.height - margin * 2))
        var height = min(max(preferredSize.height, 140), maxHeight)
        let width = preferredSize.width

        var origin = NSPoint(
            x: anchor.midX - width / 2,
            y: anchor.minY - height - gap
        )
        origin.x = min(max(visible.minX + margin, origin.x), visible.maxX - width - margin)

        // Prefer hanging below the status item; if the bottom would clip, slide up.
        if origin.y < visible.minY + margin {
            origin.y = visible.minY + margin
        }
        // If sliding up pushes the top past the visible area, shrink to fit.
        if origin.y + height > visible.maxY - margin {
            height = max(140, visible.maxY - margin - origin.y)
        }
        // Keep a little air under the menu bar when there is room.
        if origin.y + height > anchor.minY - gap {
            let capped = max(140, anchor.minY - gap - origin.y)
            if capped >= 140 { height = min(height, capped) }
        }

        var frame = NSRect(origin: origin, size: NSSize(width: width, height: height))
        // Status-item coords can be nonsense when launched headless / demo — never leave the panel off-screen.
        let intersectsScreen = NSScreen.screens.contains { $0.frame.intersects(frame) }
        if !intersectsScreen {
            let fallback = NSScreen.main?.visibleFrame ?? visible
            frame.origin = NSPoint(
                x: fallback.midX - width / 2,
                y: min(fallback.maxY - height - 24, max(fallback.minY + margin, fallback.midY - height / 2))
            )
        }
        return frame
    }

    private func installClickMonitors(statusButton: NSStatusBarButton) {
        removeClickMonitors()
        let handler: (NSEvent) -> Void = { [weak self] _ in
            guard let self, let panel = self.panel else { return }
            if NSApp.modalWindow != nil { return }
            if let model = self.hosting?.rootView.model, model.guideStep != nil,
               model.activating || model.networkCheck == .checking { return }
            let point = NSEvent.mouseLocation
            if panel.frame.contains(point) { return }
            if let buttonWindow = statusButton.window {
                let buttonRect = statusButton.convert(statusButton.bounds, to: nil)
                let screenRect = buttonWindow.convertToScreen(buttonRect)
                if screenRect.contains(point) { return }
            }
            for window in NSApp.windows where window !== panel && window.isVisible {
                if window.level.rawValue >= NSWindow.Level.popUpMenu.rawValue, window.frame.contains(point) {
                    return
                }
            }
            self.dismiss()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            handler(event)
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: handler)
    }

    private func removeClickMonitors() {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
    }
}

struct ControlPanelActions {
    var showTVSoftware: (Bool) -> Void = { _ in }
    var showGuide: (SetupStep?) -> Void = { _ in }
    var checkNetwork: () -> Void = {}
    var useProxy: () -> Void = {}
    var selectTV: (DiscoveredTV) -> Void = { _ in }
    var searchTVs: () -> Void = {}
    var enterTVHost: () -> Void = {}
    var selectOutput: (String) -> Void = { _ in }
    var enableSelection: () -> Void = {}
    var selectDelay: (TimeInterval) -> Void = { _ in }
    var pairXHFlow: () -> Void = {}
    var enterXHFlowHost: () -> Void = {}
    var clearXHFlow: () -> Void = {}
    var clearXHFlowToken: () -> Void = {}
    var reconnectXHFlow: () -> Void = {}
    var toggleSourceSwitch: () -> Void = {}
    var switchTVInput: (String) -> Void = { _ in }
    var selectComputerInput: (String) -> Void = { _ in }
    var selectFallback: (String?) -> Void = { _ in }
    var toggleWindowMove: () -> Void = {}
    var toggleWindowRestore: () -> Void = {}
    var selectWindowDisplay: (UInt32) -> Void = { _ in }
    var openAccessibility: () -> Void = {}
    var suppressAccessibilityPrompt: () -> Void = {}
    var openLocalNetworkSettings: () -> Void = {}
    var suppressLocalNetworkPrompt: () -> Void = {}
    var renameDevice: () -> Void = {}
    var resetDeviceName: () -> Void = {}
    var selectIcon: (DeviceIconStyle) -> Void = { _ in }
    var updateAudioComponent: () -> Void = {}
    var toggleLogin: () -> Void = {}
    var openLoginSettings: () -> Void = {}
    var hideTray: () -> Void = {}
    var quit: () -> Void = {}
    var bindScene: (String, ScenePreset?) -> Void = { _, _ in }
    var refreshScenes: () -> Void = {}
    var setVolume: (Float) -> Void = { _ in }
    var renameSource: (String, String?) -> Void = { _, _ in }
    var setSourceIcon: (String, String?) -> Void = { _, _ in }
    var relayoutPanel: () -> Void = {}
    var focusPanelForEditing: () -> Void = {}
}

/// Status-item drawer must be able to become key so TextFields receive keystrokes.
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct ControlPanelRoot: View {
    @ObservedObject var model: ControlPanelModel
    let actions: ControlPanelActions
    let dismiss: () -> Void

    var body: some View {
        if model.showingTVSoftware {
            TVSoftwareView(model: model, software: model.tvSoftware, actions: actions)
        } else if let step = model.guideStep {
            SetupGuideView(model: model, actions: actions, step: step)
        } else {
            ControlPanelView(model: model, actions: actions, dismiss: dismiss)
        }
    }
}
