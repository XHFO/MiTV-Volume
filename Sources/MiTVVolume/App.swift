import AppKit
import ServiceManagement
import CoreAudio
import OSLog
import VolumeCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private let preferences = RuntimePreferences()
    private let panelModel = ControlPanelModel()
    private let panel = ControlPanelPresenter()
    private var worker: Task<Void, Never>?
    private var discovery: Task<Void, Never>?
    private var activation: Task<Void, Never>?
    private var sceneTask: Task<Void, Never>?
    private var lockFD: Int32 = -1
    private var activating = false
    private var searching = false
    private var panelOpen = false
    private var menuMessage = ""
    private var televisions: [DiscoveredTV] = []
    private var outputs: [ProxyDevice.Output] = []
    private var selectedTV: DiscoveredTV?
    private var selectedOutputUID: String?
    private var sourceWorker: Task<Void, Never>?
    private let sourceReader = TVInputReader()
    private var sourceObservedAt = Date.distantPast
    private var sourceState: TVInputState?
    private var sourceInputs: [TVInputState] = []
    private var sourceMessage = "信号源由电视端 XH 光流提供…"
    private var activeScene: ScenePreset?
    private var sceneBindings: [String: ScenePreset] = [:]
    private var sceneMessage = ""
    private var syncEnabledOnTV = false
    private var sceneBusy = false
    private var lastSceneBindSourceID: String?
    private let windowRelocator = WindowRelocator()
    private var lastComputerInputActive: Bool?
    private var windowMoveMessage = ""
    private var statusTitle = "未配置 · 请选择电视和输出设备"
    private var syncedVolume: TVVolume?
    private var xhflowReachable = false
    private var xhflowNeedsPairing = false
    private var xhflowAutoPairing = false
    private var xhflowCompanionPaired = false
    private var recheckNetworkOnOpen = false
    private var lastManualHost: String?
    private let discoveryLog = Logger(subsystem: "local.xh.MiTVVolume", category: "Discovery")
    private var checkAccessibilityTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MiTVVolume")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        lockFD = open(directory.appendingPathComponent("bridge.lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard lockFD >= 0, flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { NSApp.terminate(nil); return }
        let defaults = UserDefaults.standard
        selectedOutputUID = defaults.string(forKey: "OutputUID")
        if let host = defaults.string(forKey: "TVHost"), let name = defaults.string(forKey: "TVName") {
            selectedTV = .init(host: host, name: name, identity: defaults.string(forKey: "TVIdentity"))
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "speaker.wave.2", accessibilityDescription: "小米电视音量")
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        panel.onVisibilityChange = { [weak self] open in
            self?.panelOpen = open
            guard open, let self else { return }
            if self.panelModel.xhflowPaired { self.panelModel.tvSoftware.checkIfDue() }
            if self.preferences.windowMoveOnAway && !self.panelModel.windowMoveTrusted && WindowRelocator.isTrusted {
                self.checkAccessibilityTask?.cancel()
                self.accessibilityGranted()
            }
            if self.recheckNetworkOnOpen {
                self.recheckNetworkOnOpen = false
                self.checkNetworkAndDiscover()
            }
            if self.panelModel.guideStep == nil || self.panelModel.guideStep == .extras {
                self.refreshScenes(force: true)
            }
        }
        item.isVisible = preferences.showMenuBarIcon || selectedTV == nil || selectedOutputUID == nil || defaults.bool(forKey: "PendingActivation")
        if !isScreenshotDemo {
            panelModel.guideStep = SetupStep.initial(hasTV: selectedTV != nil, hasOutput: selectedOutputUID != nil,
                                                   pending: defaults.bool(forKey: "PendingActivation"))
            if panelModel.guideStep == nil && selectedOutputUID.map(ProxyDevice.isConnected) == true && !AudioSetup.isReady {
                panelModel.guideStep = .devices
            }
            if panelModel.guideStep != nil { item.isVisible = true }
        }
        installSceneWidgetBridge()
        installWidgetURLHandler()
        refreshPanel()
        drainPendingSceneBind()
        // Widget taps can race app launch / LSUIElement activation — retry briefly.
        for delay in [0.4, 1.0, 2.0] as [TimeInterval] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.drainPendingSceneBind()
            }
        }
        if selectedTV != nil && !defaults.bool(forKey: "PendingActivation") &&
            (AudioSetup.isReady || !ProxyDevice.isConnected(selectedOutputUID ?? "")) {
            start(activate: ProxyDevice.currentOutputUID == selectedOutputUID)
        }
        // Explain local network access before making the first LAN request.
        if panelModel.guideStep != .network && !isScreenshotDemo {
            search()
        }
        if panelModel.guideStep != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.presentGuideIfNeeded()
            }
        }
        if isScreenshotDemo {
            // Optional: MITV_SCREENSHOT_APPEARANCE=light|dark for marketing captures.
            let appearanceFlag = ProcessInfo.processInfo.environment["MITV_SCREENSHOT_APPEARANCE"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            switch appearanceFlag {
            case "dark":
                NSApp.appearance = NSAppearance(named: .darkAqua)
            case "light":
                NSApp.appearance = NSAppearance(named: .aqua)
            default:
                break
            }
            // Auto-open so capture scripts don't need a menu-bar click.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.refreshPanel()
                self.panel.present(relativeTo: self.item.button, model: self.panelModel, actions: self.panelActions())
                // Second pass: SwiftUI fittingSize is often stubby on first present.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    self?.refreshPanel()
                    self?.panel.relayoutToFittingSize()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                    self?.panel.relayoutToFittingSize()
                }
            }
        }
    }

    private var isScreenshotDemo: Bool {
        let flag = ProcessInfo.processInfo.environment["MITV_SCREENSHOT_DEMO"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return flag == "1" || flag == "true" || flag == "yes"
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        preferences.showMenuBarIcon = true; item.isVisible = true
        refreshPanel()
        panel.present(relativeTo: item.button, model: panelModel, actions: panelActions())
        return false
    }

    @objc private func togglePanel() {
        refreshPanel()
        panel.toggle(relativeTo: item.button, model: panelModel, actions: panelActions())
    }

    private func presentGuideIfNeeded() {
        guard panelModel.guideStep != nil, !panel.isVisible else { return }
        refreshPanel()
        panel.present(relativeTo: item.button, model: panelModel, actions: panelActions())
    }

    private func showGuide(_ step: SetupStep?) {
        panelModel.guideStep = step
        if step == .extras, !xhflowReachable, selectedTV != nil {
            refreshScenes(force: true)
        }
        refreshPanel()
    }

    private func useProxy() {
        guard panelModel.isSessionReady, syncedVolume != nil else { return }
        do {
            try ProxyDevice.makeDefault(ProxyDevice.uid)
            menuMessage = ""
        } catch { menuMessage = error.localizedDescription }
        refreshPanel()
    }

    private func panelActions() -> ControlPanelActions {
        ControlPanelActions(
            showTVSoftware: { [weak self] show in
                guard let self else { return }
                self.panelModel.showingTVSoftware = show
                self.refreshPanel()
                if show {
                    self.panelModel.tvSoftware.open(token: self.xhflowTokenOrEmpty(),
                                                    companion: self.xhflowCompanionOrEmpty())
                }
            },
            showGuide: { [weak self] step in self?.showGuide(step) },
            checkNetwork: { [weak self] in self?.checkNetworkAndDiscover() },
            useProxy: { [weak self] in self?.useProxy() },
            selectTV: { [weak self] tv in self?.selectTV(tv) },
            searchTVs: { [weak self] in self?.checkNetworkAndDiscover() },
            enterTVHost: { [weak self] in self?.setManualTVHost() },
            selectOutput: { [weak self] uid in self?.selectOutput(uid) },
            enableSelection: { [weak self] in self?.save() },
            selectDelay: { [weak self] delay in
                self?.preferences.volumeQuietInterval = delay
                self?.menuMessage = ""
                self?.refreshPanel()
            },
            pairXHFlow: { [weak self] in self?.setXHFlowPairing() },
            enterXHFlowHost: { [weak self] in self?.setManualXHFlowHost() },
            clearXHFlow: { [weak self] in self?.clearXHFlowManualHost() },
            clearXHFlowToken: { [weak self] in self?.clearXHFlowToken() },
            reconnectXHFlow: { [weak self] in
                self?.xhflowReachable = false
                self?.xhflowNeedsPairing = false
                self?.startSourceMonitor()
                self?.refreshScenes(force: true)
                self?.refreshPanel()
            },
            toggleSourceSwitch: { [weak self] in
                self?.preferences.sourceSwitchEnabled.toggle()
                self?.refreshPanel()
            },
            switchTVInput: { [weak self] id in self?.switchTVInput(id) },
            selectComputerInput: { [weak self] id in
                self?.preferences.computerInputID = id
                self?.refreshPanel()
            },
            selectFallback: { [weak self] uid in
                self?.preferences.fallbackOutputUID = uid
                self?.refreshPanel()
            },
            toggleWindowMove: { [weak self] in self?.toggleWindowMove() },
            toggleWindowRestore: { [weak self] in
                self?.preferences.windowRestoreOnReturn.toggle()
                self?.refreshPanel()
            },
            selectWindowDisplay: { [weak self] id in self?.selectWindowDisplay(id) },
            openAccessibility: { [weak self] in
                self?.watchAccessibilityGrant()
                WindowRelocator.openAccessibilitySettings()
            },
            suppressAccessibilityPrompt: { [weak self] in self?.suppressAccessibilityPrompt() },
            openLocalNetworkSettings: { [weak self] in
                self?.recheckNetworkOnOpen = true
                LocalNetworkAccess.openSettings()
            },
            suppressLocalNetworkPrompt: { [weak self] in self?.suppressLocalNetworkPrompt() },
            renameDevice: { [weak self] in self?.renameDevice() },
            resetDeviceName: { [weak self] in
                self?.preferences.customDeviceName = ""
                self?.menuMessage = ""
                self?.refreshPanel()
            },
            selectIcon: { [weak self] style in self?.selectIcon(style) },
            updateAudioComponent: { [weak self] in self?.updateAudioComponent() },
            toggleLogin: { [weak self] in self?.toggleLogin() },
            openLoginSettings: { SMAppService.openSystemSettingsLoginItems() },
            hideTray: { [weak self] in
                self?.panel.dismiss()
                self?.preferences.showMenuBarIcon = false
                self?.item.isVisible = false
            },
            quit: { NSApp.terminate(nil) },
            bindScene: { [weak self] source, preset in self?.bindScene(source: source, preset: preset) },
            refreshScenes: { [weak self] in self?.refreshScenes(force: true) },
            setVolume: { [weak self] scalar in self?.setPanelVolume(scalar) },
            renameSource: { [weak self] id, name in
                self?.preferences.setCustomName(name, forSource: id)
                self?.menuMessage = ""
                self?.refreshPanel()
            },
            setSourceIcon: { [weak self] id, symbol in
                self?.preferences.setCustomIcon(symbol, forSource: id)
                self?.menuMessage = ""
                self?.refreshPanel()
            },
            relayoutPanel: { [weak self] in
                self?.panel.relayoutToFittingSize()
            },
            focusPanelForEditing: { [weak self] in
                self?.panel.makeKeyForEditing()
            }
        )
    }

    private func setPanelVolume(_ scalar: Float) {
        do {
            try ProxyDevice().setUserVolume(scalar)
            let maximum = syncedVolume?.maximum ?? max(panelModel.volumeMaximum, 1)
            let value = Int((min(1, max(0, scalar)) * Float(maximum)).rounded())
            if let volume = try? TVVolume(value: value, maximum: maximum) {
                syncedVolume = volume
            }
            statusTitle = "正在同步 · \(value)/\(maximum)"
            if panelOpen { refreshPanel() }
        } catch {
            menuMessage = error.localizedDescription
            if panelOpen { refreshPanel() }
        }
    }

    private func refreshPanel() {
        outputs = (try? ProxyDevice.outputs()) ?? []
        panelModel.statusTitle = statusTitle
        panelModel.banner = menuMessage
        panelModel.searching = searching
        panelModel.activating = activating
        if let syncedVolume, !activating {
            panelModel.volumeValue = syncedVolume.value
            panelModel.volumeMaximum = syncedVolume.maximum
            panelModel.volumeConnected = true
        } else {
            panelModel.volumeValue = nil
            panelModel.volumeConnected = false
        }
        let defaults = UserDefaults.standard
        panelModel.pendingActivation = defaults.bool(forKey: "PendingActivation")
        let audioReady = AudioSetup.isReady
        if panelModel.guideStep != nil {
            panelModel.proxyIsDefault = ProxyDevice.currentOutputUID == ProxyDevice.uid
        }
        // Ready = persisted + matching current picks + sync worker alive (not merely selected).
        panelModel.isSessionReady = selectedTV != nil
            && selectedOutputUID != nil
            && outputs.contains(where: { $0.uid == selectedOutputUID })
            && defaults.string(forKey: "TVHost") == selectedTV?.host
            && defaults.string(forKey: "OutputUID") == selectedOutputUID
            && !defaults.bool(forKey: "PendingActivation")
            && !activating
            && worker != nil
            && audioReady
        panelModel.televisions = {
            var choices = televisions
            if let selectedTV, !choices.contains(where: { $0.host == selectedTV.host }) {
                choices.insert(selectedTV, at: 0)
            }
            return choices
        }()
        panelModel.selectedTV = selectedTV
        panelModel.outputs = outputs
        panelModel.selectedOutputUID = selectedOutputUID
        panelModel.quietInterval = preferences.volumeQuietInterval
        panelModel.sourceMessage = sourceMessage
        var sourceChoices = sourceInputs
        if let id = preferences.computerInputID, !sourceChoices.contains(where: { $0.identifier == id }) {
            sourceChoices.append(.external(id))
        }
        panelModel.sourceInputs = sourceChoices
        panelModel.sourceCustomNames = preferences.sourceCustomNames
        panelModel.sourceCustomIcons = preferences.sourceCustomIcons
        panelModel.computerInputID = preferences.computerInputID
        panelModel.sourceSwitchEnabled = preferences.sourceSwitchEnabled
        panelModel.fallbackOutputUID = preferences.fallbackOutputUID
        panelModel.xhflowHost = resolvedXHFlowHost()
        panelModel.tvSoftware.select(host: panelModel.xhflowHost, tv: selectedTV)
        panelModel.xhflowManualHost = preferences.xhflowManualHost
        panelModel.xhflowPaired = xhflowReachable
        panelModel.xhflowAutoPairing = xhflowAutoPairing
        panelModel.xhflowCompanionPaired = xhflowCompanionPaired || preferences.xhflowCompanionToken != nil
        panelModel.xhflowNeedsPairing = xhflowNeedsPairing
        panelModel.xhflowHasToken = preferences.xhflowToken != nil
        panelModel.xhflowHasCompanionToken = preferences.xhflowCompanionToken != nil
        panelModel.windowMoveOnAway = preferences.windowMoveOnAway
        panelModel.windowRestoreOnReturn = preferences.windowRestoreOnReturn
        panelModel.windowMoveTrusted = WindowRelocator.isTrusted
        if panelModel.windowMoveTrusted && preferences.accessibilityPromptSuppressed {
            preferences.accessibilityPromptSuppressed = false
        }
        panelModel.accessibilityPromptSuppressed = preferences.accessibilityPromptSuppressed
        panelModel.localNetworkPromptSuppressed = preferences.localNetworkPromptSuppressed
        panelModel.stageManagerEnabled = WindowRelocator.isStageManagerEnabled
        panelModel.windowDisplays = WindowRelocator.availableDisplays().map {
            .init(id: $0.displayID, label: $0.label, isBuiltin: $0.isBuiltin)
        }
        panelModel.windowTargetDisplayID = preferences.windowMoveTargetDisplayID
        panelModel.windowMoveMessage = windowMoveMessage
        panelModel.customDeviceName = preferences.customDeviceName
        panelModel.deviceIconStyle = preferences.deviceIconStyle
        panelModel.supportsDeviceIcons = ProxyDevice.supportsDeviceIcons
        panelModel.needsAudioAuthorization = !audioReady || !panelModel.supportsDeviceIcons
        switch preferences.loginStatus {
        case .enabled: panelModel.loginStatus = .on
        case .requiresApproval: panelModel.loginStatus = .needsApproval
        default: panelModel.loginStatus = .off
        }
        panelModel.activeScene = activeScene
        panelModel.sceneBindings = sceneBindings
        panelModel.sceneBusy = sceneBusy
        panelModel.sceneMessage = sceneMessage
        panelModel.syncEnabledOnTV = syncEnabledOnTV
        panelModel.activeSourceID = sourceState?.identifier
        panelModel.lastSceneFeedbackSourceID = lastSceneBindSourceID
        applyScreenshotDemoIfNeeded()
        WidgetBridge.publish(from: panelModel)
        if panel.isVisible {
            panel.refresh(model: panelModel, actions: panelActions())
        }
    }

    private func installSceneWidgetBridge() {
        guard #available(macOS 26.0, *) else { return }
        SceneWidgetHub.bindHandler = { [weak self] sourceID, presetRaw in
            guard let self else { return }
            guard let preset = ScenePreset.parse(presetRaw) else {
                throw BindSceneIntentError.invalidPreset
            }
            try await self.bindSceneAndWait(source: sourceID, preset: preset)
        }
        WidgetBridge.installPendingBindObserver { [weak self] in
            self?.drainPendingSceneBind()
            self?.drainWidgetInput()
        }
    }

    private func drainWidgetInput() {
        guard let host = switchHost, host == resolvedXHFlowHost(), xhflowReachable,
              let request = WidgetInputRequest.take(), request.matches(host) else { return }
        switchTVInput(request.id)
    }

    /// LSUIElement hosts often miss `application(_:open:)` unless Apple Events are wired.
    private func installWidgetURLHandler() {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    @objc private func handleGetURLEvent(_ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor) {
        guard let raw = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: raw) else { return }
        handleWidgetURL(url)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach(handleWidgetURL)
    }

    private func handleWidgetURL(_ url: URL) {
        UserDefaults.standard.set(url.absoluteString, forKey: "LastWidgetURL")
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "LastWidgetURLAt")
        guard #available(macOS 26.0, *) else { return }
        // Intent path may have queued the same bind; avoid double-apply.
        PendingSceneBind.clear()
        guard let bind = WidgetDeepLink.parseBind(url) else {
            sceneMessage = "无法解析小组件链接"
            menuMessage = sceneMessage
            refreshPanel()
            return
        }
        sceneMessage = "小组件：\(bind.preset.label)…"
        menuMessage = sceneMessage
        refreshPanel()
        bindScene(source: bind.sourceID, preset: bind.preset)
    }

    private func drainPendingSceneBind() {
        guard #available(macOS 26.0, *) else { return }
        guard let pending = PendingSceneBind.load() else { return }
        PendingSceneBind.clear()
        let preset = pending.preset
        bindScene(source: pending.sourceID, preset: preset)
    }

    /// Widget intent path — wait until the in-flight XH 光流 write finishes.
    private func bindSceneAndWait(source: String, preset: ScenePreset) async throws {
        guard let host = resolvedXHFlowHost() else {
            lastSceneBindSourceID = source
            sceneMessage = "请先选择电视，或手动指定 XH 光流 IP"
            menuMessage = sceneMessage
            refreshPanel()
            throw BindSceneIntentError.missingSource
        }
        lastSceneBindSourceID = source
        sceneBusy = true
        sceneMessage = "正在写入…"
        menuMessage = ""
        refreshPanel()
        defer {
            sceneBusy = false
            refreshPanel()
        }
        do {
            _ = try await ensureXHFlowConnected(host: host)
            let token = xhflowTokenOrEmpty()
            let companion = xhflowCompanionOrEmpty()
            let update = try await XHFlowClient.setSceneBinding(
                host: host,
                token: token,
                companionToken: companion,
                source: source,
                preset: preset
            )
            sceneBindings = SceneBindings.dictionary(from: update.bindings)
            sceneMessage = update.message
            menuMessage = ""
            let status = try await XHFlowClient.status(host: host, token: token, companionToken: companion)
            activeScene = status.scene
            syncEnabledOnTV = status.enabled
        } catch {
            sceneMessage = error.localizedDescription
            menuMessage = error.localizedDescription
            throw error
        }
    }

    /// Marketing / site screenshots: `MITV_SCREENSHOT_DEMO=1` paints a connected session
    /// (volume sync + XH 光流) without requiring live TV hardware.
    private func applyScreenshotDemoIfNeeded() {
        guard isScreenshotDemo else { return }

        let tv = DiscoveredTV(
            host: "192.168.1.80",
            name: "Redmi 显示器",
            identity: "demo-display"
        )
        let output = ProxyDevice.Output(id: 0, uid: "demo-hdmi-output", name: "Mi Monitor")
        let typeC = TVInputState.external("30", label: "Type-C / DP 2")
        let hdmi1 = TVInputState.external("23", label: "HDMI 1")
        let hdmi2 = TVInputState.external("24", label: "HDMI 2")

        panelModel.banner = ""
        panelModel.searching = false
        panelModel.activating = false
        panelModel.statusTitle = "正在同步 · 24/100"
        panelModel.volumeValue = 24
        panelModel.volumeMaximum = 100
        panelModel.volumeConnected = true
        panelModel.isSessionReady = true
        panelModel.televisions = [tv]
        panelModel.selectedTV = tv
        panelModel.outputs = [output]
        panelModel.selectedOutputUID = output.uid
        panelModel.quietInterval = 0.5
        panelModel.xhflowHost = tv.host
        panelModel.xhflowManualHost = nil
        panelModel.xhflowPaired = true
        panelModel.xhflowCompanionPaired = true
        panelModel.xhflowHasCompanionToken = true
        panelModel.xhflowAutoPairing = false
        panelModel.sourceMessage = "电视当前: Type-C / DP 2"
        panelModel.sourceInputs = [typeC, hdmi1, hdmi2]
        panelModel.computerInputID = typeC.identifier
        panelModel.sourceSwitchEnabled = true
        panelModel.fallbackOutputUID = nil
        panelModel.activeScene = .cinema
        panelModel.sceneBindings = [
            typeC.identifier: .office,
            hdmi1.identifier: .cinema,
            hdmi2.identifier: .game
        ]
        panelModel.sceneBusy = false
        panelModel.sceneMessage = ""
        panelModel.syncEnabledOnTV = true
        panelModel.activeSourceID = typeC.identifier
        panelModel.lastSceneFeedbackSourceID = nil
        panelModel.customDeviceName = "Mi Monitor（音量控制）"
        panelModel.deviceIconStyle = .display
    }

    private func selectTV(_ tv: DiscoveredTV) {
        lastManualHost = nil
        selectedTV = tv
        menuMessage = ""
        if preferences.xhflowManualHost == nil && panelModel.guideStep == nil {
            xhflowReachable = false
            xhflowNeedsPairing = false
            startSourceMonitor()
            refreshScenes(force: true)
        }
        refreshPanel()
        applySelectionIfReady()
    }

    private func setManualTVHost() {
        panel.dismiss()
        defer { presentGuideIfNeeded() }
        let field = NSTextField(string: lastManualHost ?? selectedTV?.host ?? UserDefaults.standard.string(forKey: "TVHost") ?? "")
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 26)
        field.placeholderString = "例如 192.168.1.80"
        field.setAccessibilityLabel("电视 IP")
        let response = runKeyAlert { alert in
            alert.messageText = "手动填写电视 IP"
            alert.informativeText = "在电视的「设置 → 网络」查看 IPv4 地址。只填地址，无需端口。连接时会尝试读取电视音量。"
            alert.accessoryView = field
            alert.addButton(withTitle: "连接")
            alert.addButton(withTitle: "取消")
            alert.window.initialFirstResponder = field
        }
        guard response == .alertFirstButtonReturn else { return }
        let host: String
        do {
            host = try XHFlowClient.validatedHost(field.stringValue)
        } catch {
            menuMessage = error.localizedDescription
            refreshPanel()
            return
        }
        lastManualHost = host
        searching = true
        panelModel.networkCheck = .checking
        menuMessage = "正在连接 \(host)…"
        refreshPanel()
        discovery?.cancel()
        discovery = Task { [weak self] in
            guard let self else { return }
            let response = await TVDiscovery.probeResult(host: host, session: TVDiscovery.session())
            guard !Task.isCancelled else { return }
            let denied = response == .unreachable ? await LocalNetworkAccess.accessDenied(to: host) : false
            guard !Task.isCancelled else { return }
            self.searching = false
            self.discoveryLog.notice("Manual connection: reachable=\(response != .unreachable) unsupported=\(response == .unsupported) denied=\(denied)")
            if case .found(let live) = response {
                self.markNetworkAvailable()
                if !self.televisions.contains(where: { $0.host == live.host }) {
                    self.televisions.insert(live, at: 0)
                } else if let index = self.televisions.firstIndex(where: { $0.host == live.host }) {
                    self.televisions[index] = live
                }
                if self.panelModel.guideStep == .network { self.panelModel.guideStep = .devices }
                self.selectTV(live)
            } else {
                self.panelModel.networkCheck = .result(readVolume: false, hasLAN: !TVDiscovery.localHosts().isEmpty, policyDenied: denied)
                if denied {
                    self.menuMessage = "macOS 阻止了本地网络访问，请在系统设置中允许。"
                } else if response == .unsupported {
                    self.menuMessage = "\(host) 有响应，但未能确认小米电视的音量接口。请核对地址和电视型号。"
                } else {
                    self.menuMessage = "\(host) 的音量服务没有响应。请核对电视 IP、网络连接和设备隔离设置。"
                }
                self.refreshPanel()
            }
        }
    }

    private func selectOutput(_ uid: String) {
        selectedOutputUID = uid
        menuMessage = ""
        refreshPanel()
        applySelectionIfReady()
    }

    /// Only an already running session can change devices without explicit activation.
    private func applySelectionIfReady() {
        guard !activating,
              let tv = selectedTV,
              let uid = selectedOutputUID,
              ((try? ProxyDevice.outputs()) ?? []).contains(where: { $0.uid == uid }) else { return }
        let defaults = UserDefaults.standard
        guard SetupStep.mayApplySelection(guideOpen: panelModel.guideStep != nil, hasSession: worker != nil,
            pending: defaults.bool(forKey: "PendingActivation"),
            componentReady: AudioSetup.isReady && ProxyDevice.supportsDeviceIcons) else { return }
        if defaults.string(forKey: "TVHost") == tv.host,
           defaults.string(forKey: "OutputUID") == uid,
           !defaults.bool(forKey: "PendingActivation") {
            return
        }
        save()
    }

    /// Preferred XH 光流 host: manual override, else the selected television IP.
    private func resolvedXHFlowHost() -> String? {
        if let manual = preferences.xhflowManualHost { return manual }
        return selectedTV?.host ?? UserDefaults.standard.string(forKey: "TVHost")
    }

    private func xhflowTokenOrEmpty() -> String {
        preferences.xhflowToken ?? ""
    }

    private func xhflowCompanionOrEmpty() -> String {
        preferences.xhflowCompanionToken ?? ""
    }

    /// status → 401 → companion pair → status. Persists the issued companion token.
    private func ensureXHFlowConnected(host: String) async throws -> XHFlowStatus {
        let hadCompanion = preferences.xhflowCompanionToken != nil
        if !hadCompanion { xhflowAutoPairing = true }
        defer { xhflowAutoPairing = false }
        let result = try await XHFlowClient.ensureConnected(
            host: host,
            token: xhflowTokenOrEmpty(),
            companionToken: xhflowCompanionOrEmpty(),
            clientId: preferences.xhflowCompanionClientId
        )
        if !result.companionToken.isEmpty {
            preferences.xhflowCompanionToken = result.companionToken
            xhflowCompanionPaired = true
        }
        if result.didPair {
            xhflowCompanionPaired = true
            preferences.xhflowPairingPromptSuppressed = false
        }
        xhflowReachable = true
        xhflowNeedsPairing = false
        if host == resolvedXHFlowHost() {
            panelModel.tvSoftware.receive(host: host, version: result.status.appVersion)
            if panelOpen { panelModel.tvSoftware.checkIfDue() }
        }
        return result.status
    }

    /// LSUIElement / accessory apps don't receive keystrokes in alerts unless briefly regular.
    @discardableResult
    private func runKeyAlert(_ configure: (NSAlert) -> Void) -> NSApplication.ModalResponse {
        let previous = NSApp.activationPolicy()
        if previous != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
        defer {
            if previous != .regular {
                NSApp.setActivationPolicy(previous)
            }
        }
        let alert = NSAlert()
        configure(alert)
        return alert.runModal()
    }

    private func clipboardXHFlowToken() -> String? {
        let raw = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !raw.isEmpty,
              let token = try? XHFlowClient.validatedToken(raw),
              !token.isEmpty else { return nil }
        return token
    }

    private func applyXHFlowToken(_ token: String) {
        preferences.xhflowToken = token
        preferences.xhflowPairingPromptSuppressed = false
        xhflowNeedsPairing = false
        xhflowReachable = false
        menuMessage = "已用二维码兜底配对，正在连接 XH 光流…"
        startSourceMonitor()
        refreshScenes(force: true)
        refreshPanel()
    }

    private func setXHFlowPairing() {
        panel.dismiss()
        defer { presentGuideIfNeeded() }
        // Fallback only: companion auto-pair is the primary path.
        if let token = clipboardXHFlowToken() {
            applyXHFlowToken(token)
            return
        }
        let response = runKeyAlert { alert in
            alert.messageText = "二维码兜底配对"
            alert.informativeText = "同网会自动配对。若仍失败，请升级电视端 XH 光流到 0.6.3+；或复制电视二维码链接后点「我已复制，开始配对」。"
            alert.addButton(withTitle: "我已复制，开始配对")
            alert.addButton(withTitle: "取消")
            if preferences.xhflowToken != nil || preferences.xhflowCompanionToken != nil {
                alert.addButton(withTitle: "清除凭证")
            }
        }
        if response == .alertThirdButtonReturn {
            clearXHFlowToken()
            return
        }
        guard response == .alertFirstButtonReturn else {
            if xhflowNeedsPairing { preferences.xhflowPairingPromptSuppressed = true }
            refreshPanel()
            return
        }
        if let token = clipboardXHFlowToken() {
            applyXHFlowToken(token)
        } else {
            menuMessage = "剪贴板里没有有效的二维码链接。请升级电视端或再复制一次后重试。"
            refreshPanel()
        }
    }

    private func setManualXHFlowHost() {
        panel.dismiss()
        defer { presentGuideIfNeeded() }
        let field = NSTextField(string: preferences.xhflowManualHost ?? resolvedXHFlowHost() ?? "")
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 26)
        field.placeholderString = "例如 192.168.1.80"
        field.setAccessibilityLabel("XH 光流 IP")
        let response = runKeyAlert { alert in
            alert.messageText = "手动指定 XH 光流地址"
            alert.informativeText = "默认自动使用所选电视的局域网 IP。仅当电视音量发现的地址与 XH 光流不一致时，才需要手动填写。"
            alert.accessoryView = field
            alert.addButton(withTitle: "保存")
            alert.addButton(withTitle: "取消")
            alert.window.initialFirstResponder = field
        }
        guard response == .alertFirstButtonReturn else { return }
        do {
            preferences.xhflowManualHost = try XHFlowClient.validatedHost(field.stringValue)
            xhflowReachable = false
            xhflowNeedsPairing = false
            menuMessage = "已指定 XH 光流地址 \(preferences.xhflowManualHost!)"
            startSourceMonitor()
            refreshScenes(force: true)
        } catch {
            menuMessage = error.localizedDescription
        }
        refreshPanel()
    }

    private func clearXHFlowManualHost() {
        preferences.xhflowManualHost = nil
        xhflowReachable = false
        xhflowNeedsPairing = false
        sourceState = nil
        sourceInputs = []
        activeScene = nil
        sceneBindings = [:]
        syncEnabledOnTV = false
        sceneMessage = ""
        sourceMessage = "已恢复自动发现：将使用所选电视 IP 连接 XH 光流"
        menuMessage = sourceMessage
        startSourceMonitor()
        refreshScenes(force: true)
        refreshPanel()
    }

    private func clearXHFlowToken() {
        preferences.xhflowToken = nil
        preferences.xhflowCompanionToken = nil
        xhflowCompanionPaired = false
        preferences.xhflowPairingPromptSuppressed = false
        xhflowReachable = false
        xhflowNeedsPairing = false
        sceneBindings = [:]
        menuMessage = "已清除凭证，将重新自动配对"
        startSourceMonitor()
        refreshScenes(force: true)
        refreshPanel()
    }

    private func handleXHFlowFailure(_ error: Error) {
        xhflowReachable = false
        if XHFlowClient.isNeedsUpgrade(error) || XHFlowClient.isNeedsPairing(error) {
            xhflowNeedsPairing = true
            sourceMessage = error.localizedDescription
            sceneMessage = error.localizedDescription
            // Pairing is optional. Show the QR action on demand instead of
            // presenting a modal (or reading the clipboard) during volume setup.
        } else {
            sourceMessage = error.localizedDescription
        }
    }

    private func toggleWindowMove() {
        preferences.windowMoveOnAway.toggle()
        checkAccessibilityTask?.cancel()
        if preferences.windowMoveOnAway {
            preferences.accessibilityPromptSuppressed = false
            if !WindowRelocator.isTrusted {
                _ = WindowRelocator.requestTrust()
                watchAccessibilityGrant()
            }
        }
        if !preferences.windowMoveOnAway {
            lastComputerInputActive = nil
            windowRelocator.clearSnapshots()
            windowMoveMessage = ""
        } else if !WindowRelocator.isTrusted {
            windowMoveMessage = preferences.accessibilityPromptSuppressed
                ? "已开启窗口归位，但辅助功能未授权；已按你的选择不再弹窗索取"
                : "请在系统设置 → 隐私与安全性 → 辅助功能中允许“小米电视音量”"
        } else {
            windowMoveMessage = WindowRelocator.isStageManagerEnabled
                ? "已开启。检测到台前调度：仅在切源时搬窗，新窗口仍可能落在台前当前屏"
                : "已开启：电视切离电脑输入后，现有与新开窗口都会归到指定显示器"
            applyWindowPolicy(for: sourceState, force: true)
        }
        menuMessage = windowMoveMessage
        refreshPanel()
    }

    private func watchAccessibilityGrant() {
        checkAccessibilityTask?.cancel()
        checkAccessibilityTask = Task { [weak self] in
            for _ in 0..<120 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, self.preferences.windowMoveOnAway else { return }
                if WindowRelocator.isTrusted {
                    self.accessibilityGranted()
                    return
                }
            }
        }
    }

    private func accessibilityGranted() {
        preferences.accessibilityPromptSuppressed = false
        windowMoveMessage = "辅助功能已授权，窗口归位可用"
        menuMessage = windowMoveMessage
        applyWindowPolicy(for: sourceState, force: true)
        refreshPanel()
    }

    private func suppressAccessibilityPrompt() {
        preferences.accessibilityPromptSuppressed = true
        windowMoveMessage = "已停止索取辅助功能权限；需要时可在系统设置中手动开启，或重新开关窗口归位"
        menuMessage = windowMoveMessage
        refreshPanel()
    }

    private func markNetworkAvailable() {
        panelModel.networkCheck = .verified
        preferences.localNetworkPromptSuppressed = false
    }

    private func checkNetworkAndDiscover() {
        guard !activating else { return }
        // A status panel is normally nonactivating. Put this user-initiated
        // privacy request in the foreground, without activating at login.
        if panelModel.guideStep == .network { NSApp.activate() }
        menuMessage = ""
        preferences.localNetworkPromptSuppressed = false
        recheckNetworkOnOpen = false
        search()
    }

    private func suppressLocalNetworkPrompt() {
        preferences.localNetworkPromptSuppressed = true
        menuMessage = "已停止提醒局域网权限；可随时在系统设置 → 本地网络中开启"
        refreshPanel()
    }

    private func selectWindowDisplay(_ displayID: UInt32) {
        preferences.windowMoveTargetDisplayID = displayID
        menuMessage = "窗口目标显示器已更新"
        if preferences.windowMoveOnAway, let state = sourceState {
            applyWindowPolicy(for: state, force: true)
            if !windowMoveMessage.isEmpty { menuMessage = windowMoveMessage }
        }
        refreshPanel()
    }

    private func applyWindowPolicy(for state: TVInputState?, force: Bool = false) {
        guard preferences.windowMoveOnAway,
              let computer = preferences.computerInputID,
              let state else { return }
        let onComputer = state.identifier == computer
        let changed = lastComputerInputActive != onComputer
        let stageManager = WindowRelocator.isStageManagerEnabled
        if onComputer {
            lastComputerInputActive = true
            guard changed || force, preferences.windowRestoreOnReturn else { return }
            guard WindowRelocator.isTrusted else { return }
            windowRelocator.restoreMovedWindows()
            windowMoveMessage = windowRelocator.lastMessage
            return
        }
        lastComputerInputActive = false
        guard WindowRelocator.isTrusted else {
            if changed || force {
                windowMoveMessage = "电视已离开电脑输入，但缺少辅助功能权限"
            }
            return
        }
        if stageManager && !(changed || force) {
            return
        }
        windowRelocator.moveAllWindows(toTargetDisplayID: preferences.windowMoveTargetDisplayID)
        if force || changed || windowRelocator.lastMovedCount > 0 || stageManager {
            windowMoveMessage = windowRelocator.lastMessage
        }
    }

    private func selectIcon(_ style: DeviceIconStyle) {
        preferences.deviceIconStyle = style
        do {
            try ProxyDevice.setIcon(style)
            menuMessage = style.systemHint
        } catch {
            menuMessage = error.localizedDescription
        }
        refreshPanel()
    }

    private func updateAudioComponent() {
        guard !activating else { return }
        activating = true
        refreshPanel()
        activation = Task { [weak self] in
            guard let self else { return }
            defer {
                self.activating = false
                self.refreshPanel()
            }
            do {
                try await AudioSetup.ensureReady { self.statusTitle = $0; self.refreshPanel() }
                try ProxyDevice.setIcon(self.preferences.deviceIconStyle)
                self.menuMessage = self.preferences.deviceIconStyle.systemHint
            } catch {
                self.menuMessage = error.localizedDescription
            }
        }
    }

    private func renameDevice() {
        panel.dismiss()
        let field = NSTextField(string: preferences.customDeviceName)
        field.frame = NSRect(x: 0, y: 0, width: 300, height: 26)
        field.setAccessibilityLabel("音频设备名称")
        let response = runKeyAlert { alert in
            alert.messageText = "自定义音频设备名称"
            alert.informativeText = "留空使用原设备名 +（音量控制）。"
            alert.accessoryView = field
            alert.addButton(withTitle: "保存")
            alert.addButton(withTitle: "取消")
            alert.window.initialFirstResponder = field
        }
        if response == .alertFirstButtonReturn {
            do {
                preferences.customDeviceName = try DeviceNaming.validatedCustomName(field.stringValue)
                menuMessage = ""
            } catch {
                menuMessage = error.localizedDescription
            }
        }
        refreshPanel()
    }

    private func toggleLogin() {
        do {
            try preferences.setLoginEnabled(preferences.loginStatus != .enabled && preferences.loginStatus != .requiresApproval)
            menuMessage = ""
        } catch {
            menuMessage = "无法修改自动启动：\(error.localizedDescription)"
        }
        refreshPanel()
    }

    private func search() {
        guard !activating else { return }
        discovery?.cancel()
        searching = true
        panelModel.networkCheck = .checking
        refreshPanel()
        let preferred = selectedTV?.host ?? lastManualHost ?? UserDefaults.standard.string(forKey: "TVHost")
        discovery = Task { [weak self] in
            let network = await LocalNetworkAccess.probe()
            guard !Task.isCancelled else { return }
            let hosts = TVDiscovery.localHosts()
            var denied = network == .denied
            // Don't probe the entire subnet when macOS has denied access.
            let devices = denied ? [] : await TVDiscovery.discover(hosts: hosts, preferredHost: preferred)
            guard !Task.isCancelled else { return }
            if !denied, devices.isEmpty, let address = preferred ?? hosts.first {
                denied = await LocalNetworkAccess.accessDenied(to: address)
            }
            guard !Task.isCancelled, let self else { return }
            self.televisions = devices
            self.searching = false
            let result = NetworkCheck.result(readVolume: !devices.isEmpty, hasLAN: !hosts.isEmpty, policyDenied: denied)
            self.discoveryLog.notice("Discovery: bonjour=\(String(describing: network), privacy: .public) LAN=\(!hosts.isEmpty) TVs=\(devices.count) result=\(String(describing: result), privacy: .public)")
            self.panelModel.networkCheck = result
            if result == .verified { self.preferences.localNetworkPromptSuppressed = false }
            if let previous = self.selectedTV,
               let found = TVDiscovery.matching(devices, identity: previous.identity, previousHost: previous.host, previousName: previous.name) {
                self.selectedTV = found
            } else if self.selectedTV == nil && devices.count == 1 { self.selectedTV = devices.first }
            self.refreshPanel()
        }
    }

    private func save() {
        guard !activating, !searching, let tv = selectedTV, let uid = selectedOutputUID else { return }
        guard let output = ((try? ProxyDevice.outputs()) ?? []).first(where: { $0.uid == uid }) else {
            menuMessage = "所选设备已断开。请重新连接，或重新选择输出设备。"
            refreshPanel()
            return
        }
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "TVIdentity") != tv.identity || defaults.string(forKey: "TVName") != tv.name {
            preferences.sourceSwitchEnabled = false; preferences.computerInputID = nil
        }
        if preferences.fallbackOutputUID == output.uid { preferences.fallbackOutputUID = nil }
        defaults.set(tv.host, forKey: "TVHost"); defaults.set(tv.name, forKey: "TVName")
        defaults.set(tv.identity, forKey: "TVIdentity"); defaults.set(output.uid, forKey: "OutputUID")
        defaults.set(true, forKey: "PendingActivation")
        activating = true; menuMessage = ""; statusTitle = "正在验证电视连接…"
        syncedVolume = nil
        discovery?.cancel(); searching = false; worker?.cancel(); sourceWorker?.cancel()
        refreshPanel()
        let previousWorker = worker
        activation = Task { [weak self] in
            await previousWorker?.value
            guard let self else { return }
            defer {
                self.activating = false
                self.refreshPanel()
                self.presentGuideIfNeeded()
            }
            do {
                guard let live = await TVDiscovery.probe(host: tv.host, session: TVDiscovery.session()),
                      TVDiscovery.matching([live], identity: tv.identity, previousHost: tv.host, previousName: tv.name) != nil else {
                    let blocked = await LocalNetworkAccess.accessDenied(to: tv.host)
                    self.panelModel.networkCheck = .result(readVolume: false, hasLAN: !TVDiscovery.localHosts().isEmpty,
                                                          policyDenied: blocked)
                    throw VolumeError(blocked ? "macOS 已阻止本地网络访问，请在系统设置中允许。" :
                        "电视的音量服务没有响应。请核对电视电源、IP 和局域网连接，再重新搜索。")
                }
                self.markNetworkAvailable()
                try await AudioSetup.ensureReady { self.statusTitle = $0; self.refreshPanel() }
                try ProxyDevice.configure(outputUID: output.uid)
                try ProxyDevice.setIcon(self.preferences.deviceIconStyle)
                try ProxyDevice.setName(DeviceNaming.resolved(custom: self.preferences.customDeviceName, outputName: output.name))
                let sync = VolumeSync(device: ProxyDevice(), tv: MiTVClient(host: tv.host))
                await sync.tick()
                guard sync.connected else { throw VolumeError(sync.status) }
                if !self.preferences.sourceSwitchEnabled { try ProxyDevice.makeDefault(ProxyDevice.uid) }
                defaults.set(false, forKey: "PendingActivation")
                self.statusTitle = sync.status
                self.syncedVolume = sync.currentVolume
                self.start(activate: self.preferences.sourceSwitchEnabled)
                if self.panelModel.guideStep == .devices { self.panelModel.guideStep = .extras }
            } catch {
                self.statusTitle = "未启用 · 请重试"
                self.menuMessage = error.localizedDescription
            }
        }
    }

    private func bindScene(source: String, preset: ScenePreset?) {
        guard !sceneBusy, let host = resolvedXHFlowHost() else {
            lastSceneBindSourceID = source
            sceneMessage = "请先选择电视，或手动指定 XH 光流 IP"
            menuMessage = sceneMessage
            refreshPanel()
            return
        }
        lastSceneBindSourceID = source
        sceneBusy = true
        sceneMessage = "正在写入…"
        // Keep success feedback on the source row; top banner is for errors / blocking notes.
        menuMessage = ""
        refreshPanel()
        sceneTask?.cancel()
        sceneTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.sceneBusy = false
                self.refreshPanel()
            }
            do {
                _ = try await self.ensureXHFlowConnected(host: host)
                let token = self.xhflowTokenOrEmpty()
                let companion = self.xhflowCompanionOrEmpty()
                let update = try await XHFlowClient.setSceneBinding(
                    host: host,
                    token: token,
                    companionToken: companion,
                    source: source,
                    preset: preset
                )
                guard !Task.isCancelled else { return }
                self.sceneBindings = SceneBindings.dictionary(from: update.bindings)
                self.sceneMessage = update.message
                self.menuMessage = ""
                let status = try await XHFlowClient.status(host: host, token: token, companionToken: companion)
                self.activeScene = status.scene
                self.syncEnabledOnTV = status.enabled
            } catch {
                guard !Task.isCancelled else { return }
                self.handleXHFlowFailure(error)
                self.sceneMessage = error.localizedDescription
                self.menuMessage = error.localizedDescription
            }
        }
    }

    private func refreshScenes(force: Bool) {
        guard let host = resolvedXHFlowHost() else {
            sceneBindings = [:]
            activeScene = nil
            syncEnabledOnTV = false
            xhflowReachable = false
            xhflowNeedsPairing = false
            if force { sceneMessage = "" }
            refreshPanel()
            return
        }
        guard force || panelOpen else { return }
        sceneTask?.cancel()
        sceneBusy = true
        if preferences.xhflowCompanionToken == nil {
            sceneMessage = "正在与电视自动配对…"
        }
        refreshPanel()
        sceneTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.sceneBusy = false
                self.refreshPanel()
            }
            do {
                let status = try await self.ensureXHFlowConnected(host: host)
                guard !Task.isCancelled else { return }
                self.activeScene = status.scene
                self.syncEnabledOnTV = status.enabled
                self.sourceInputs = status.inputs
                if self.xhflowCompanionPaired || self.preferences.xhflowCompanionToken != nil {
                    if force { self.sceneMessage = "已自动配对" }
                } else if force {
                    self.sceneMessage = ""
                }
                let token = self.xhflowTokenOrEmpty()
                let companion = self.xhflowCompanionOrEmpty()
                // Editor is optional: first-run TVs may answer status before a config exists.
                do {
                    let snapshot = try await XHFlowClient.editor(
                        host: host,
                        token: token,
                        companionToken: companion
                    )
                    guard !Task.isCancelled else { return }
                    self.sceneBindings = SceneBindings.dictionary(from: snapshot.bindings)
                } catch {
                    guard !Task.isCancelled else { return }
                    if XHFlowClient.isNeedsPairing(error) || XHFlowClient.isNeedsUpgrade(error) {
                        self.handleXHFlowFailure(error)
                    } else if force {
                        self.sceneMessage = error.localizedDescription
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.handleXHFlowFailure(error)
                if force || self.xhflowNeedsPairing {
                    self.sceneMessage = error.localizedDescription
                }
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        activating ? .terminateCancel : .terminateNow
    }

    private var inputTask: Task<Void, Never>?
    private var switchHost: String?

    private func switchTVInput(_ id: String) {
        guard !panelModel.switchingInput, let host = resolvedXHFlowHost(), host == switchHost,
              let input = panelModel.switchableInputs.first(where: { $0.identifier == id }) else { return }
        panelModel.switchingInput = true
        panelModel.inputFeedback = "正在切换到 " + panelModel.displayName(for: input)
        inputTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            defer { if !Task.isCancelled { self.panelModel.switchingInput = false; self.refreshPanel() } }
            do {
                try await XHFlowClient.switchInput(host: host, token: self.xhflowTokenOrEmpty(),
                    companionToken: self.xhflowCompanionOrEmpty(), id: id)
                guard !Task.isCancelled else { return }
                self.panelModel.inputFeedback = ""
            } catch {
                guard !Task.isCancelled else { return }
                self.panelModel.inputFeedback = error.localizedDescription
            }
        }
    }

    private func resetInputControl() {
        inputTask?.cancel()
        switchHost = nil
        panelModel.switchingInput = false
        panelModel.inputFeedback = ""
        panelModel.switchableInputs = []
    }

    private func startSourceMonitor() {
        resetInputControl()
        let previous = sourceWorker; previous?.cancel(); sourceState = nil
        sourceWorker = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            var stable = StableTVInput()
            var verifiedHost: String?; var verificationTime = Date.distantPast
            var nextDiscovery = Date.distantPast
            let defaults = UserDefaults.standard
            while !Task.isCancelled {
                let wantsStatus = self.preferences.sourceSwitchEnabled
                    || self.preferences.windowMoveOnAway
                    || self.panelOpen
                    || self.resolvedXHFlowHost() != nil
                if !wantsStatus {
                    stable.observe(nil); self.sourceState = nil
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { break }
                    continue
                }
                do {
                    guard var host = self.resolvedXHFlowHost() else {
                        throw VolumeError("请先选择电视，或手动指定 XH 光流 IP")
                    }
                    let usingManual = self.preferences.xhflowManualHost != nil
                    // Best-effort volume-port rediscovery for DHCP IP changes — never block XH 光流.
                    if !usingManual,
                       verifiedHost != host || Date().timeIntervalSince(verificationTime) > 15 {
                        let identity = self.selectedTV?.identity ?? defaults.string(forKey: "TVIdentity")
                        let name = self.selectedTV?.name
                            ?? defaults.string(forKey: "TVName")
                            ?? ""
                        let probe = await TVDiscovery.probe(host: host, session: TVDiscovery.session())
                        if let probe,
                           TVDiscovery.matching([probe], identity: identity, previousHost: host, previousName: name) != nil
                            || probe.host == host {
                            verifiedHost = host
                            verificationTime = Date()
                            if defaults.string(forKey: "TVHost") == nil {
                                defaults.set(probe.host, forKey: "TVHost")
                                defaults.set(probe.name, forKey: "TVName")
                                defaults.set(probe.identity, forKey: "TVIdentity")
                            }
                        } else if Date() >= nextDiscovery {
                            nextDiscovery = Date().addingTimeInterval(10)
                            let devices = await TVDiscovery.discover(preferredHost: host)
                            if let found = TVDiscovery.matching(
                                devices,
                                identity: identity,
                                previousHost: host,
                                previousName: name
                            ) ?? devices.first(where: { $0.host == host }) {
                                host = found.host
                                defaults.set(host, forKey: "TVHost")
                                defaults.set(found.name, forKey: "TVName")
                                defaults.set(found.identity, forKey: "TVIdentity")
                                if var selected = self.selectedTV, selected.host != found.host {
                                    selected = found
                                    self.selectedTV = selected
                                } else if self.selectedTV == nil {
                                    self.selectedTV = found
                                }
                                verifiedHost = host
                                verificationTime = Date()
                            }
                        }
                    }
                    let reading = try await self.ensureXHFlowConnected(host: host)
                    guard !Task.isCancelled else { break }
                    stable.observe(reading.current); self.sourceState = stable.value; self.sourceObservedAt = Date()
                    if self.switchHost != host {
                        self.resetInputControl()
                        self.switchHost = host
                    }
                    let capabilitiesChanged = self.panelModel.switchableInputs != reading.switchableInputs
                    self.panelModel.switchableInputs = reading.switchableInputs
                    self.sourceInputs = reading.inputs
                    self.activeScene = reading.scene
                    self.syncEnabledOnTV = reading.enabled
                    let via = usingManual ? "手动 IP \(host)" : "电视 IP \(host)"
                    let pairedNote = self.preferences.xhflowCompanionToken != nil ? " · 已自动配对" : ""
                    self.sourceMessage = stable.value.map {
                        let scene = reading.scene.map { " · \($0.label)" } ?? ""
                        return "电视当前：\($0.label)\(scene) · XH 光流（\(via)）\(pairedNote)"
                    } ?? "电视正在切换信号源…"
                    if let confirmed = stable.value {
                        self.applyWindowPolicy(for: confirmed)
                    }
                    self.drainWidgetInput()
                    if self.panelOpen || self.panelModel.activeSourceID != self.sourceState?.id
                        || self.panelModel.sourceInputs != self.sourceInputs
                        || self.panelModel.xhflowPaired != self.xhflowReachable
                        || self.panelModel.activeScene != self.activeScene
                        || self.panelModel.xhflowHost != host || capabilitiesChanged {
                        self.refreshPanel()
                    }
                } catch {
                    guard !Task.isCancelled else { break }
                    self.handleXHFlowFailure(error)
                    if !self.xhflowNeedsPairing {
                        stable.observe(nil); self.sourceState = nil
                    }
                    if self.panelOpen || self.panelModel.xhflowPaired { self.refreshPanel() }
                }
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { break }
            }
        }
    }

    private func start(activate: Bool) {
        startSourceMonitor()
        worker?.cancel()
        let defaults = UserDefaults.standard
        guard let initialHost = defaults.string(forKey: "TVHost"), let name = defaults.string(forKey: "TVName"),
              let outputUID = defaults.string(forKey: "OutputUID") else { return }
        let identity = defaults.string(forKey: "TVIdentity")
        let oldWorker = worker
        worker = Task { [weak self] in
            await oldWorker?.value
            guard !Task.isCancelled, let self else { return }
            var host = initialHost
            var engine: VolumeSync?
            var shouldActivate = activate
            var configuredID: UInt32?
            var configuredName: String?
            var recovery = OutputRecovery()
            var nextDiscovery = Date.distantPast
            let probeSession = TVDiscovery.session()
            while !Task.isCancelled {
                do {
                    let physicalConnected = ProxyDevice.isConnected(outputUID)
                    let currentOutput = ProxyDevice.currentOutputUID
                    if shouldActivate && currentOutput != outputUID && currentOutput != ProxyDevice.uid {
                        shouldActivate = false
                    }
                    let sourceEnabled = self.preferences.sourceSwitchEnabled && self.preferences.computerInputID != nil
                    if physicalConnected && sourceEnabled && (self.sourceState == nil || Date().timeIntervalSince(self.sourceObservedAt) > 3.5) {
                        engine?.invalidate()
                        self.syncedVolume = nil
                        self.statusTitle = "音量控制已暂停 · \(self.sourceMessage)"
                        self.item.button?.toolTip = self.statusTitle
                        if self.panelOpen { self.refreshPanel() }
                        try await Task.sleep(nanoseconds: 500_000_000)
                        continue
                    }
                    let sourceAway = sourceEnabled && self.sourceState.map { $0.identifier != self.preferences.computerInputID } == true
                    guard physicalConnected && !sourceAway else {
                        var missingFallback = false
                        let ownedOutput = shouldActivate && currentOutput == outputUID ? ProxyDevice.uid : currentOutput
                        if recovery.disconnected(defaultUID: ownedOutput, proxyUID: ProxyDevice.uid,
                            preferredFallbackUID: self.preferences.fallbackOutputUID) {
                            if let fallback = try ProxyDevice.useFallback(preferredUID: self.preferences.fallbackOutputUID) {
                                recovery.usedFallback(fallback)
                            } else { missingFallback = true }
                        }
                        engine?.invalidate(); configuredID = nil
                        self.syncedVolume = nil
                        self.statusTitle = missingFallback ? "备用音频设备未连接" :
                            sourceAway ? "电视已切走 · 使用备用音频设备" : "输出设备已断开 · 等待重新连接"
                        self.item.button?.toolTip = self.statusTitle
                        if self.panelOpen { self.refreshPanel() }
                        try await Task.sleep(nanoseconds: 500_000_000)
                        continue
                    }
                    let restore = recovery.connected(defaultUID: ProxyDevice.currentOutputUID,
                        proxyUID: ProxyDevice.uid, physicalUID: outputUID)
                    let proxyID = try ProxyDevice.lookup(ProxyDevice.uid)
                    if configuredID != proxyID {
                        try ProxyDevice.configure(outputUID: outputUID)
                        if ProxyDevice.supportsDeviceIcons { try ProxyDevice.setIcon(self.preferences.deviceIconStyle) }
                        configuredID = proxyID; configuredName = nil; engine?.invalidate()
                    }
                    let outputName = try ProxyDevice.string(ProxyDevice.lookup(outputUID), kAudioObjectPropertyName)
                    let deviceName = DeviceNaming.resolved(custom: self.preferences.customDeviceName, outputName: outputName)
                    if configuredName != deviceName {
                        try ProxyDevice.setName(deviceName); configuredName = deviceName
                    }
                    if engine == nil && Date() >= nextDiscovery {
                        self.statusTitle = "正在自动查找电视…"
                        if self.panelOpen { self.refreshPanel() }
                        var found: DiscoveredTV?
                        if let candidate = await TVDiscovery.probe(host: host, session: probeSession) {
                            found = TVDiscovery.matching([candidate], identity: identity, previousHost: host, previousName: name)
                        }
                        if found == nil {
                            let candidates = await TVDiscovery.discover(preferredHost: host)
                            found = TVDiscovery.matching(candidates, identity: identity, previousHost: host, previousName: name)
                        }
                        guard !Task.isCancelled else { break }
                        if let found {
                            host = found.host; defaults.set(host, forKey: "TVHost")
                            engine = VolumeSync(device: ProxyDevice(), tv: MiTVClient(host: host))
                        } else {
                            self.statusTitle = "未找到所选电视 · 请在菜单中重新选择"
                            nextDiscovery = Date().addingTimeInterval(10)
                        }
                    }
                    if let sync = engine {
                        sync.quietInterval = self.preferences.volumeQuietInterval
                        await sync.tick()
                        guard !Task.isCancelled else { break }
                        if (shouldActivate || restore) && sync.connected {
                            try ProxyDevice.makeDefault(ProxyDevice.uid); shouldActivate = false
                            recovery.restored(proxyUID: ProxyDevice.uid)
                        }
                        self.statusTitle = sync.status
                        self.syncedVolume = sync.connected ? sync.currentVolume : nil
                        if sync.connected && !self.searching && self.panelModel.networkCheck != .verified { self.markNetworkAvailable() }
                        if !sync.connected {
                            engine = nil
                            self.syncedVolume = nil
                            nextDiscovery = Date().addingTimeInterval(2)
                        }
                    }
                } catch {
                    engine?.invalidate(); configuredID = nil
                    self.syncedVolume = nil
                    self.statusTitle = "未同步 · \(error.localizedDescription)"
                }
                self.item.button?.toolTip = self.statusTitle
                if self.panelOpen { self.refreshPanel() }
                do {
                    let delay = engine?.nextTickDelay ?? 1
                    if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                    else { await Task.yield() }
                }
                catch { break }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        worker?.cancel(); discovery?.cancel(); sourceWorker?.cancel(); sceneTask?.cancel()
        panel.dismiss()
        if let proxy = try? ProxyDevice.lookup(ProxyDevice.uid), (try? ProxyDevice.defaultOutput()) == proxy,
           let uid = UserDefaults.standard.string(forKey: "OutputUID") { try? ProxyDevice.makeDefault(uid) }
        if lockFD >= 0 { close(lockFD) }
    }
}

@main struct Main {
    @MainActor static func main() throws {
        if CommandLine.arguments.dropFirst().elementsEqual(["--prepare-onboarding-test"]) {
            // Only reset the current app's service state after the operator has
            // separately backed up and cleared the preferences domain.
            guard UserDefaults.standard.object(forKey: "TVHost") == nil,
                  UserDefaults.standard.object(forKey: "OutputUID") == nil,
                  let suite = WidgetAppGroup.suite,
                  let backup = ProcessInfo.processInfo.environment["MITV_ONBOARDING_BACKUP"] else { exit(2) }
            let dir = URL(fileURLWithPath: backup, isDirectory: true)
            let saved = dir.appendingPathComponent("preferences.plist")
            guard let original = NSDictionary(contentsOf: saved), original["TVHost"] != nil else { exit(2) }
            let keys = [WidgetAppGroup.snapshotKey, WidgetAppGroup.pendingBindKey, WidgetInputRequest.key]
            var state = Dictionary(uniqueKeysWithValues: keys.compactMap { key in
                suite.data(forKey: key).map { (key, $0) }
            })
            let login = SMAppService.mainApp.status
            state["loginStatus"] = Data(String(login.rawValue).utf8)
            let snapshot = try PropertyListEncoder().encode(state)
            try snapshot.write(to: dir.appendingPathComponent("service-state.plist"), options: .withoutOverwriting)
            for key in keys { suite.removeObject(forKey: key) }
            suite.synchronize()
            if login == .enabled || login == .requiresApproval { try SMAppService.mainApp.unregister() }
            print("Login registration status", login.rawValue, "->", SMAppService.mainApp.status.rawValue)
        } else if CommandLine.arguments.contains("--list-outputs") {
            for output in try ProxyDevice.outputs() { print("\(output.name)\t\(output.uid)") }
        } else if CommandLine.arguments.contains("--prepare-audio") {
            let app = NSApplication.shared; app.setActivationPolicy(.accessory)
            Task {
                do {
                    try await AudioSetup.ensureReady { print($0); fflush(stdout) }
                    print("Audio component ready"); exit(0)
                } catch { print(error.localizedDescription); exit(1) }
            }
            app.run()
        } else if CommandLine.arguments.contains("--discover") {
            Task {
                let devices = await TVDiscovery.discover()
                for device in devices { print(device.label) }
                print("发现 \(devices.count) 台支持音量读取的电视")
                exit(0)
            }
            dispatchMain()
        } else {
            let app = NSApplication.shared; app.setActivationPolicy(.accessory)
            let delegate = AppDelegate(); app.delegate = delegate; app.run()
        }
    }
}
