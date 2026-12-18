/// The guide only auto-opens for unfinished setups. The user's saved selections
/// are independent of the live TV, audio and permission checks.
public enum SetupStep: Int, CaseIterable, Sendable {
    case network, devices, extras

    public static func initial(hasTV: Bool, hasOutput: Bool, pending: Bool) -> Self? {
        if !hasTV { return .network }
        return !hasOutput || pending ? .devices : nil
    }

    public static func mayApplySelection(guideOpen: Bool, hasSession: Bool, pending: Bool,
                                         componentReady: Bool) -> Bool {
        !guideOpen && hasSession && !pending && componentReady
    }
}

public enum NetworkCheck: Equatable, Sendable {
    case idle, checking, verified, denied, noNetwork, noTV

    /// A discovery framework registering successfully says nothing about
    /// reachability of a TV's HTTP volume service.
    public static func result(readVolume: Bool, hasLAN: Bool, policyDenied: Bool) -> Self {
        if readVolume { return .verified }
        if policyDenied { return .denied }
        return hasLAN ? .noTV : .noNetwork
    }
}
