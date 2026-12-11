import AppKit
import Network
import dnssd

/// Detects macOS Local Network privacy (Sequoia+). There is no public API to
/// re-show the system alert after the user has already allowed or denied;
/// denied access must be fixed in System Settings.
enum LocalNetworkAccess {
    enum Status: Equatable, Sendable {
        case allowed
        case denied
        /// Dialog may still be showing, or the probe timed out without a clear signal.
        case unknown
    }

    /// Bonjour type used only to exercise Local Network privacy (nothing advertises it).
    static let probeServiceType = "_mitvvolume-lnp._tcp"

    static func openSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork",
            "x-apple.systempreferences:com.apple.Settings.PrivacySecurity.extension?Privacy_LocalNetwork"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
        }
    }

    /// Apple-recommended denial check via `NWBrowser` + `kDNSServiceErr_PolicyDenied`.
    static func probe(timeout: TimeInterval = 1.6) async -> Status {
        await withCheckedContinuation { continuation in
            final class Gate: @unchecked Sendable {
                private let lock = NSLock()
                private var finished = false
                private let continuation: CheckedContinuation<Status, Never>
                init(_ continuation: CheckedContinuation<Status, Never>) {
                    self.continuation = continuation
                }
                func finish(_ status: Status) {
                    lock.lock()
                    defer { lock.unlock() }
                    guard !finished else { return }
                    finished = true
                    continuation.resume(returning: status)
                }
            }

            let gate = Gate(continuation)
            let browser = NWBrowser(for: .bonjour(type: probeServiceType, domain: "local."), using: .tcp)
            browser.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    gate.finish(.allowed)
                    browser.cancel()
                case .waiting(let error):
                    if case .dns(let code) = error, Int32(code) == kDNSServiceErr_PolicyDenied {
                        gate.finish(.denied)
                        browser.cancel()
                    }
                case .failed:
                    gate.finish(.unknown)
                    browser.cancel()
                case .cancelled:
                    break
                default:
                    break
                }
            }
            browser.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + timeout) {
                gate.finish(.unknown)
                browser.cancel()
            }
        }
    }
}
