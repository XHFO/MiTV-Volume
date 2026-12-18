import Foundation

/// Talks to XHFlow (电视端 XH 光流) over LAN on port 8768.
/// Same-LAN Mac companions auto-pair via `POST /api/companion/pair` and persist
/// `x-tvwled-companion`. Legacy QR tokens and private-LAN open auth still work.
public enum XHFlowClient {
    public static let port = 8768
    public static let tokenHeader = "x-tvwled-token"
    public static let companionHeader = "x-tvwled-companion"
    public static let companionProtocol = 1

    /// Thrown when the TV still asks for a credential after companion pair failed.
    public struct NeedsPairingError: Error, LocalizedError, Sendable, Equatable {
        public init() {}
        public var errorDescription: String? {
            "请升级电视端 XH 光流（0.6.3+）以自动配对；也可复制电视二维码链接作为兜底。"
        }
    }

    /// Thrown when the TV build does not expose companion pairing.
    public struct NeedsUpgradeError: Error, LocalizedError, Sendable, Equatable {
        public init() {}
        public var errorDescription: String? {
            "请升级电视端 XH 光流（0.6.3+）以启用自动配对"
        }
    }

    public struct CompanionPairResult: Sendable, Equatable {
        public let companionToken: String
        public let tvInstanceId: String
        public let protocolVersion: Int
        public let clientId: String

        public init(companionToken: String, tvInstanceId: String, protocolVersion: Int, clientId: String) {
            self.companionToken = companionToken
            self.tvInstanceId = tvInstanceId
            self.protocolVersion = protocolVersion
            self.clientId = clientId
        }
    }

    public struct EnsureConnectedResult: Sendable, Equatable {
        public let status: XHFlowStatus
        public let companionToken: String
        public let didPair: Bool

        public init(status: XHFlowStatus, companionToken: String, didPair: Bool) {
            self.status = status
            self.companionToken = companionToken
            self.didPair = didPair
        }
    }

    public static func validatedHost(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), let host = url.host, !host.isEmpty {
            return try validatedHost(host)
        }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) else {
            throw VolumeError("请输入电视局域网 IPv4 地址，例如 192.168.1.80")
        }
        return trimmed
    }

    public static func validatedToken(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }
        if let url = URL(string: trimmed),
           let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
           let token = items.first(where: { $0.name == "token" })?.value {
            return try validatedToken(token)
        }
        let token = trimmed.lowercased()
        guard token.range(of: #"^[a-f0-9]{32}$"#, options: .regularExpression) != nil else {
            throw VolumeError("配对码格式无效（可选）；留空即可用局域网自动连接")
        }
        return token
    }

    public static func validatedCompanionToken(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty { return "" }
        guard trimmed.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil else {
            throw VolumeError("伴侣凭证无效")
        }
        return trimmed
    }

    public static func validatedClientId(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.range(of: #"^[a-f0-9-]{8,64}$"#, options: .regularExpression) != nil else {
            throw VolumeError("伴侣客户端标识无效")
        }
        return trimmed
    }

    /// True when XH 光流 answers on this host (LAN companion, no pairing code required).
    public static func probe(host: String, session: URLSession = session()) async -> Bool {
        (try? await status(host: host, token: "", companionToken: "", session: session)) != nil
    }

    public static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        // First-run / cold TV process can be a bit slower than the volume probe.
        config.timeoutIntervalForRequest = 2.5
        config.timeoutIntervalForResource = 4
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.connectionProxyDictionary = [:]
        return URLSession(configuration: config)
    }

    public static func isNeedsPairing(_ error: Error) -> Bool {
        if error is NeedsPairingError { return true }
        return (error as? LocalizedError)?.errorDescription?.contains("需要配对") == true
            || (error as? LocalizedError)?.errorDescription?.contains("自动配对") == true
    }

    public static func isNeedsUpgrade(_ error: Error) -> Bool {
        error is NeedsUpgradeError
    }

    public static func read(
        host: String,
        token: String,
        companionToken: String = "",
        session: URLSession = session()
    ) async throws -> (current: TVInputState, inputs: [TVInputState]) {
        let status = try await status(host: host, token: token, companionToken: companionToken, session: session)
        return (status.current, status.inputs)
    }

    public static func status(
        host: String,
        token: String,
        companionToken: String = "",
        session: URLSession = session()
    ) async throws -> XHFlowStatus {
        let root = try await jsonObject(
            host: host,
            token: token,
            companionToken: companionToken,
            path: "/api/status",
            method: "GET",
            session: session
        )
        let reading = try TVInputState.parseStatus(root)
        let scene = ScenePreset.parse(root["scene"] as? String)
        let enabled = root["enabled"] as? Bool ?? false
        let fingerprint = (root["savedConfigFingerprint"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return XHFlowStatus(
            current: reading.current,
            inputs: reading.inputs,
            scene: scene,
            enabled: enabled,
            savedConfigFingerprint: (fingerprint?.isEmpty == false) ? fingerprint : nil,
            switchableInputs: reading.inputs.filter { input in
                if input == .builtIn { return root["supportsHomeSwitch"] as? Bool == true }
                return root["supportsInputSwitch"] as? Bool == true && ["23", "24", "29", "30"].contains(input.identifier)
            },
            supportsCompanionPair: root["supportsCompanionPair"] as? Bool ?? false,
            appVersion: validatedVersion(root["appVersion"])
        )
    }

    private static func validatedVersion(_ raw: Any?) -> String? {
        guard let value = raw as? String, XHFlowRelease.compare(value, value) == .orderedSame else { return nil }
        return value
    }

    // An unknown input on the TV must not prevent a version check.
    public static func softwareVersion(host: String, token: String, companionToken: String,
                                       session: URLSession = session()) async throws -> String? {
        let root = try await jsonObject(host: host, token: token, companionToken: companionToken,
                                        path: "/api/status", method: "GET", session: session)
        return validatedVersion(root["appVersion"])
    }

    public static func pairCompanion(
        host: String,
        clientId: String,
        clientName: String = "小米电视音量",
        platform: String = "macOS",
        session: URLSession = session()
    ) async throws -> CompanionPairResult {
        let id = try validatedClientId(clientId)
        let body = try JSONSerialization.data(
            withJSONObject: [
                "clientId": id,
                "clientName": clientName,
                "platform": platform,
                "protocol": companionProtocol
            ] as [String: Any],
            options: []
        )
        let root: [String: Any]
        do {
            root = try await jsonObject(
                host: host,
                token: "",
                companionToken: "",
                path: "/api/companion/pair",
                method: "POST",
                body: body,
                headers: ["Content-Type": "application/json"],
                session: session
            )
        } catch let error as VolumeError {
            if error.localizedDescription.contains("404")
                || error.localizedDescription.contains("HTTP 请求失败（404）") {
                throw NeedsUpgradeError()
            }
            throw error
        } catch is NeedsPairingError {
            throw NeedsUpgradeError()
        }
        guard root["ok"] as? Bool == true,
              let token = root["companionToken"] as? String,
              let validated = try? validatedCompanionToken(token),
              !validated.isEmpty else {
            throw VolumeError("电视未返回有效的伴侣凭证")
        }
        let instance = ((root["tvInstanceId"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let protocolVersion = root["protocol"] as? Int ?? companionProtocol
        return CompanionPairResult(
            companionToken: validated,
            tvInstanceId: instance,
            protocolVersion: protocolVersion,
            clientId: id
        )
    }

    /// status → pair when needed (or opportunistically for a durable credential) → status again.
    public static func ensureConnected(
        host: String,
        token: String = "",
        companionToken: String = "",
        clientId: String,
        session: URLSession = session()
    ) async throws -> EnsureConnectedResult {
        let qr = try validatedToken(token)
        var companion = try validatedCompanionToken(companionToken)
        do {
            let live = try await status(host: host, token: qr, companionToken: companion, session: session)
            // Private-LAN open auth can succeed without a token; still mint a durable
            // companion credential when the TV supports it so later sessions stay paired.
            if companion.isEmpty && live.supportsCompanionPair {
                if let paired = try? await pairCompanion(host: host, clientId: clientId, session: session) {
                    companion = paired.companionToken
                    return EnsureConnectedResult(status: live, companionToken: companion, didPair: true)
                }
            }
            return EnsureConnectedResult(status: live, companionToken: companion, didPair: false)
        } catch let error where isNeedsPairing(error) {
            let paired: CompanionPairResult
            do {
                paired = try await pairCompanion(host: host, clientId: clientId, session: session)
            } catch is NeedsUpgradeError {
                throw NeedsUpgradeError()
            } catch is NeedsPairingError {
                throw NeedsUpgradeError()
            } catch {
                throw error
            }
            companion = paired.companionToken
            let live = try await status(host: host, token: qr, companionToken: companion, session: session)
            return EnsureConnectedResult(status: live, companionToken: companion, didPair: true)
        }
    }

    public static func editor(
        host: String,
        token: String,
        companionToken: String = "",
        session: URLSession = session()
    ) async throws -> XHFlowEditorSnapshot {
        let root = try await jsonObject(
            host: host,
            token: token,
            companionToken: companionToken,
            path: "/api/editor",
            method: "GET",
            session: session
        )
        guard let configuration = root["configuration"] as? [String: Any] else {
            throw VolumeError("XH 光流尚未保存配置，请先在电视网页控制台完成一次设置")
        }
        let fingerprint = ((root["savedConfigFingerprint"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fingerprint.isEmpty else {
            throw VolumeError("XH 光流未返回配置指纹，无法安全写入场景预设")
        }
        return XHFlowEditorSnapshot(
            configuration: configuration,
            fingerprint: fingerprint,
            bindings: SceneBindings.parse(from: configuration)
        )
    }

    /// Bind or clear a scene preset for one signal source, then apply when sync is enabled.
    @discardableResult
    public static func setSceneBinding(
        host: String,
        token: String,
        companionToken: String = "",
        source: String,
        preset: ScenePreset?,
        session: URLSession = session()
    ) async throws -> XHFlowSceneUpdate {
        let live = try await status(host: host, token: token, companionToken: companionToken, session: session)
        var snapshot = try await editor(host: host, token: token, companionToken: companionToken, session: session)
        _ = try SceneBindings.apply(preset, toSource: source, in: &snapshot.configuration)
        let savedFingerprint = try await saveConfiguration(
            host: host,
            token: token,
            companionToken: companionToken,
            configuration: snapshot.configuration,
            ifMatch: snapshot.fingerprint,
            session: session
        )
        var applied = false
        if live.enabled {
            try await applyConfiguration(
                host: host,
                token: token,
                companionToken: companionToken,
                ifMatch: savedFingerprint,
                session: session
            )
            applied = true
        }
        let label = TVInputState.fallbackLabel(for: source)
        let message: String
        if let preset {
            message = applied
                ? "已将 \(label) 绑定为「\(preset.label)」并应用到电视"
                : "已保存 \(label) → 「\(preset.label)」；电视同步关闭，待开启后生效"
        } else {
            message = applied
                ? "已清除 \(label) 的场景绑定并应用到电视"
                : "已清除 \(label) 的场景绑定；电视同步关闭，待开启后生效"
        }
        return XHFlowSceneUpdate(
            bindings: SceneBindings.parse(from: snapshot.configuration),
            fingerprint: savedFingerprint,
            applied: applied,
            message: message
        )
    }

    public static func saveConfiguration(
        host: String,
        token: String,
        companionToken: String = "",
        configuration: [String: Any],
        ifMatch: String,
        session: URLSession = session()
    ) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: configuration, options: [])
        let root = try await jsonObject(
            host: host,
            token: token,
            companionToken: companionToken,
            path: "/api/config",
            method: "POST",
            body: body,
            headers: ["If-Match": ifMatch, "Content-Type": "application/json"],
            session: session
        )
        let fingerprint = ((root["savedConfigFingerprint"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fingerprint.isEmpty else {
            throw VolumeError("XH 光流保存成功但未返回指纹")
        }
        return fingerprint
    }

    public static func applyConfiguration(
        host: String,
        token: String,
        companionToken: String = "",
        ifMatch: String,
        session: URLSession = session()
    ) async throws {
        let body = try JSONSerialization.data(withJSONObject: [String: Any](), options: [])
        _ = try await jsonObject(
            host: host,
            token: token,
            companionToken: companionToken,
            path: "/api/apply",
            method: "POST",
            body: body,
            headers: ["If-Match": ifMatch, "Content-Type": "application/json"],
            session: session
        )
    }

    /// Dispatch once. The player can ignore a background launch even after HTTP acceptance.
    public static func switchInput(host: String, token: String, companionToken: String, id: String,
                                   session: URLSession = session()) async throws {
        let live = try await status(host: host, token: token, companionToken: companionToken, session: session)
        guard live.switchableInputs.contains(where: { $0.identifier == id }) else {
            throw VolumeError("电视未提供此输入的切换能力")
        }
        guard id == TVInputState.builtIn.id || live.current.identifier != id else { return }
        try Task.checkCancellation()
        let reply = try await jsonObject(host: host, token: token, companionToken: companionToken,
            path: "/api/input", method: "POST", body: JSONEncoder().encode(["id": id]),
            headers: ["Content-Type": "application/json"], session: session)
        guard reply["accepted"] as? Bool == true, reply["id"] as? String == id else {
            throw VolumeError("电视未接受切换请求")
        }
        var matched = false
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            try await Task.sleep(nanoseconds: 500_000_000)
            let root = try await jsonObject(host: host, token: token, companionToken: companionToken,
                path: "/api/status", method: "GET", session: session)
            let source = root["inputSource"] as? [String: Any]
            let confirmed = source?["known"] as? Bool == true && source?["id"] as? String == id
            if matched && confirmed { return }
            matched = confirmed
        }
        throw VolumeError("未确认切换，请检查电视画面和后台启动权限")
    }

    private static func jsonObject(
        host: String,
        token: String,
        companionToken: String,
        path: String,
        method: String,
        body: Data? = nil,
        headers: [String: String] = [:],
        session: URLSession
    ) async throws -> [String: Any] {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) else {
            throw VolumeError("电视地址无效")
        }
        let hostAddress = try validatedHost(host)
        let secret = try validatedToken(token)
        let companion = try validatedCompanionToken(companionToken)
        var components = URLComponents()
        components.scheme = "http"
        components.host = hostAddress
        components.port = port
        components.path = path
        guard let url = components.url else { throw VolumeError("电视地址无效") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if !secret.isEmpty {
            request.setValue(secret, forHTTPHeaderField: tokenHeader)
        }
        if !companion.isEmpty {
            request.setValue(companion, forHTTPHeaderField: companionHeader)
        }
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        request.httpBody = body
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw VolumeError("无法连接电视上的 XH 光流（端口 \(port)）。请在电视打开 XH 光流并确认配置后台已开启（离开应用后部分固件会停掉后台）")
        }
        guard let http = response as? HTTPURLResponse else { throw VolumeError("XH 光流响应无效") }
        switch http.statusCode {
        case 200:
            break
        case 401:
            throw NeedsPairingError()
        case 403:
            throw VolumeError("XH 光流拒绝了本机请求，请确认 IP 与电视地址一致，且 Host 指向电视局域网地址")
        case 404:
            throw VolumeError("XH 光流 HTTP 请求失败（404）")
        case 409:
            throw VolumeError("XH 光流配置已被其他端修改，请稍后重试")
        default:
            if let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let message = (root["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !message.isEmpty {
                throw VolumeError(message)
            }
            throw VolumeError("XH 光流 HTTP 请求失败（\(http.statusCode)）")
        }
        if data.isEmpty { return [:] }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw VolumeError("XH 光流响应格式无效")
        }
        return root
    }
}

public struct XHFlowStatus: Sendable, Equatable {
    public let current: TVInputState
    public let inputs: [TVInputState]
    public let scene: ScenePreset?
    public let enabled: Bool
    public let savedConfigFingerprint: String?
    public let switchableInputs: [TVInputState]
    public let supportsCompanionPair: Bool
    public let appVersion: String?

    public init(
        current: TVInputState,
        inputs: [TVInputState],
        scene: ScenePreset?,
        enabled: Bool,
        savedConfigFingerprint: String?,
        switchableInputs: [TVInputState] = [],
        supportsCompanionPair: Bool = false,
        appVersion: String? = nil
    ) {
        self.current = current
        self.inputs = inputs
        self.scene = scene
        self.enabled = enabled
        self.savedConfigFingerprint = savedConfigFingerprint
        self.switchableInputs = switchableInputs
        self.supportsCompanionPair = supportsCompanionPair
        self.appVersion = appVersion
    }
}

public struct XHFlowEditorSnapshot: @unchecked Sendable {
    public var configuration: [String: Any]
    public let fingerprint: String
    public let bindings: [SceneBinding]

    public init(configuration: [String: Any], fingerprint: String, bindings: [SceneBinding]) {
        self.configuration = configuration
        self.fingerprint = fingerprint
        self.bindings = bindings
    }
}

public struct XHFlowSceneUpdate: Sendable, Equatable {
    public let bindings: [SceneBinding]
    public let fingerprint: String
    public let applied: Bool
    public let message: String

    public init(bindings: [SceneBinding], fingerprint: String, applied: Bool, message: String) {
        self.bindings = bindings
        self.fingerprint = fingerprint
        self.applied = applied
        self.message = message
    }
}
