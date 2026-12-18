import AppKit
import Network
import dnssd

/// macOS exposes no general Local Network permission query. This tests Bonjour
/// access only. TV discovery/readback separately establishes TV reachability.
@MainActor
enum LocalNetworkAccess {
    enum Status: Equatable, Sendable {
        case bonjourReady
        case denied
        /// The prompt may still be open, or Bonjour may be unavailable.
        case unknown
    }

    // Keep in sync with NSBonjourServices in scripts/build.sh.
    static let probeServiceType = "_mitvvolume-lnp._tcp"

    @discardableResult
    static func openSettings() -> Bool {
        let candidates = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork",
            "x-apple.systempreferences:com.apple.Settings.PrivacySecurity.extension?Privacy_LocalNetwork",
            "x-apple.systempreferences:com.apple.Settings.PrivacySecurity.extension"
        ]
        return candidates.contains { candidate in
            guard let url = URL(string: candidate) else { return false }
            return NSWorkspace.shared.open(url)
        }
    }

    /// A failed HTTP request can just mean that the TV is asleep. Only use
    /// the public Network.framework policy signal to identify TCP denial.
    static func accessDenied(to host: String) async -> Bool {
        let connection = NWConnection(host: NWEndpoint.Host(host), port: 6095, using: .tcp)
        connection.start(queue: .main)
        defer { connection.cancel() }
        for _ in 0..<12 {
            if let path = connection.currentPath {
                if path.unsatisfiedReason == .localNetworkDenied { return true }
                if path.status == .satisfied { return false }
            }
            if Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return connection.currentPath?.unsatisfiedReason == .localNetworkDenied
    }

    static func probe(timeout: TimeInterval = 8) async -> Status {
        guard !Task.isCancelled, timeout.isFinite, timeout > 0 else { return .unknown }
        let request = Probe()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                request.start(continuation, timeout: timeout)
            }
        } onCancel: {
            Task { @MainActor in request.finish(.unknown) }
        }
    }

    /// All callbacks, cancellation and timeout converge on the main actor.
    /// A ready browser alone can precede a policy denial. Also require a
    /// successful registration. DNS-SD port zero reserves a temporary random
    /// name without advertising a usable endpoint or opening a listening socket.
    @MainActor
    private final class Probe: NSObject, @preconcurrency NetServiceDelegate {
        let browser = NWBrowser(for: .bonjour(type: probeServiceType, domain: "local."), using: .tcp)
        let service = NetService(domain: "local.", type: probeServiceType + ".", name: UUID().uuidString, port: 0)
        private var continuation: CheckedContinuation<Status, Never>?
        private var deadline: Task<Void, Never>?
        private var browserReady = false
        private var published = false

        func start(_ continuation: CheckedContinuation<Status, Never>, timeout: TimeInterval) {
            self.continuation = continuation
            guard !Task.isCancelled else { finish(.unknown); return }
            deadline = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(timeout)) } catch { return }
                self?.finish(.unknown)
            }
            browser.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in self?.observe(state) }
            }
            browser.start(queue: .main)
            service.delegate = self
            service.publish()
        }

        private func observe(_ state: NWBrowser.State) {
            switch state {
            case .ready:
                browserReady = true
                if published { finish(.bonjourReady) }
            case .waiting(let error), .failed(let error):
                browserReady = false
                if case .dns(let code) = error, Int32(code) == kDNSServiceErr_PolicyDenied {
                    finish(.denied)
                } else if case .failed = state {
                    finish(.unknown)
                }
            case .cancelled:
                finish(.unknown)
            default:
                break
            }
        }

        func netServiceDidPublish(_ sender: NetService) {
            published = true
            if browserReady { finish(.bonjourReady) }
        }

        func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
            // A generic registration error can arrive before the browser's
            // policy result. Leave it time to report an explicit denial.
            if errorDict[NetService.errorCode]?.intValue == kDNSServiceErr_PolicyDenied {
                finish(.denied)
            }
        }

        func finish(_ status: Status) {
            guard let continuation else { return }
            self.continuation = nil
            deadline?.cancel()
            deadline = nil
            browser.stateUpdateHandler = nil
            browser.cancel()
            service.delegate = nil
            service.stop()
            continuation.resume(returning: status)
        }
    }
}
