import AppKit
import Combine
import VolumeCore

@MainActor final class ControlPanelModel: ObservableObject {
    struct DisplayChoice: Identifiable, Equatable {
        let id: UInt32
        let label: String
        let isBuiltin: Bool
    }

    let tvSoftware = TVSoftwareController()
    @Published var showingTVSoftware = false
    @Published var guideStep: SetupStep?
    @Published var networkCheck: NetworkCheck = .idle
    @Published var pendingActivation = false
    @Published var needsAudioAuthorization = false
    @Published var proxyIsDefault = false
    @Published var statusTitle = "未配置 · 请选择电视和输出设备"
    @Published var banner = ""
    @Published var searching = false
    @Published var activating = false
    /// Live TV volume while the sync session is connected.
    @Published var volumeValue: Int?
    @Published var volumeMaximum: Int = 100
    @Published var volumeConnected = false
    /// TV + output already chosen and session not waiting for enable.
    @Published var isSessionReady = false

    var volumeScalar: Float {
        guard let volumeValue, volumeMaximum > 0 else { return 0 }
        return Float(volumeValue) / Float(volumeMaximum)
    }
    @Published var televisions: [DiscoveredTV] = []
    @Published var selectedTV: DiscoveredTV?
    @Published var outputs: [ProxyDevice.Output] = []
    @Published var selectedOutputUID: String?
    @Published var quietInterval: TimeInterval = 0.5
    @Published var sourceMessage = "信号源由电视端 XH 光流提供…"
    @Published var switchableInputs: [TVInputState] = []
    @Published var switchingInput = false
    @Published var inputFeedback = ""
    @Published var sourceInputs: [TVInputState] = []
    @Published var sourceCustomNames: [String: String] = [:]
    @Published var sourceCustomIcons: [String: String] = [:]
    @Published var computerInputID: String?
    @Published var sourceSwitchEnabled = false
    @Published var fallbackOutputUID: String?
    /// True when XH 光流 answers on the resolved host (selected TV IP or manual override).
    @Published var xhflowPaired = false
    /// Auto companion pair in flight.
    @Published var xhflowAutoPairing = false
    /// Companion credential already issued and persisted.
    @Published var xhflowCompanionPaired = false
    /// Pair/upgrade still required after auto-pair failed — clipboard QR is fallback.
    @Published var xhflowNeedsPairing = false
    @Published var xhflowHost: String?
    @Published var xhflowManualHost: String?
    @Published var xhflowHasToken = false
    @Published var xhflowHasCompanionToken = false
    @Published var windowMoveOnAway = false
    @Published var windowRestoreOnReturn = true
    @Published var windowMoveTrusted = false
    @Published var accessibilityPromptSuppressed = false
    /// Only an explicit system policy denial counts. A timeout is inconclusive.
    var localNetworkDenied: Bool { networkCheck == .denied }
    @Published var localNetworkPromptSuppressed = false
    @Published var stageManagerEnabled = false
    @Published var windowDisplays: [DisplayChoice] = []
    @Published var windowTargetDisplayID: UInt32?
    @Published var windowMoveMessage = ""
    @Published var customDeviceName = ""
    @Published var deviceIconStyle: DeviceIconStyle = .display
    @Published var supportsDeviceIcons = true
    @Published var loginStatus: LoginPresentation = .off
    @Published var activeScene: ScenePreset?
    @Published var sceneBindings: [String: ScenePreset] = [:]
    @Published var sceneBusy = false
    @Published var sceneMessage = ""
    @Published var syncEnabledOnTV = false
    /// TV's currently active HDMI/Type-C input (for scene-chip emphasis).
    @Published var activeSourceID: String?
    /// Last source the user bound a scene to — row-local ack + temporary bloom.
    @Published var lastSceneFeedbackSourceID: String?

    let quietIntervals: [TimeInterval] = [0, 0.3, 0.5, 1, 1.5, 2]

    enum LoginPresentation: Equatable {
        case off, on, needsApproval
    }

    var canEnable: Bool {
        selectedTV != nil && outputs.contains(where: { $0.uid == selectedOutputUID })
    }

    var selectedOutputName: String? {
        outputs.first(where: { $0.uid == selectedOutputUID })?.name
    }

    var selectedTVSummary: String {
        selectedTV?.name ?? "未选择电视"
    }

    var selectedOutputSummary: String {
        selectedOutputName ?? (selectedOutputUID == nil ? "未选择输出" : "输出未连接")
    }

    func preset(for source: String) -> ScenePreset? {
        sceneBindings[source]
    }

    func displayName(for input: TVInputState) -> String {
        let custom = sourceCustomNames[input.identifier]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let custom, !custom.isEmpty { return custom }
        return input.label
    }

    func displaySymbol(for input: TVInputState) -> String {
        let custom = sourceCustomIcons[input.identifier]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let custom, !custom.isEmpty { return custom }
        return PanelSymbols.source(input.identifier)
    }
}
