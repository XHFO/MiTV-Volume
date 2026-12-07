import Foundation

/// Talks to XHFlow (电视端 XH 光流) over LAN on port 8768.
/// Same-LAN clients may omit the QR pairing token; Host must still be the TV address.
public enum XHFlowClient {
    public static let port = 8768
    public static let tokenHeader = "x-tvwled-token"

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

    /// True when XH 光流 answers on this host (LAN companion, no pairing code required).
    public static func probe(host: String, session: URLSession = session()) async -> Bool {
        (try? await status(host: host, token: "", session: session)) != nil
    }

    public static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 1.5
        config.timeoutIntervalForResource = 2
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.connectionProxyDictionary = [:]
        return URLSession(configuration: config)
    }

    public static func read(host: String, token: String, session: URLSession = session()) async throws
        -> (current: TVInputState, inputs: [TVInputState]) {
        let status = try await status(host: host, token: token, session: session)
        return (status.current, status.inputs)
    }

    public static func status(host: String, token: String, session: URLSession = session()) async throws -> XHFlowStatus {
        let root = try await jsonObject(host: host, token: token, path: "/api/status", method: "GET", session: session)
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
            savedConfigFingerprint: (fingerprint?.isEmpty == false) ? fingerprint : nil
        )
    }

    public static func editor(host: String, token: String, session: URLSession = session()) async throws -> XHFlowEditorSnapshot {
        let root = try await jsonObject(host: host, token: token, path: "/api/editor", method: "GET", session: session)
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
        source: String,
        preset: ScenePreset?,
        session: URLSession = session()
    ) async throws -> XHFlowSceneUpdate {
        let live = try await status(host: host, token: token, session: session)
        var snapshot = try await editor(host: host, token: token, session: session)
        _ = try SceneBindings.apply(preset, toSource: source, in: &snapshot.configuration)
        let savedFingerprint = try await saveConfiguration(
            host: host,
            token: token,
            configuration: snapshot.configuration,
            ifMatch: snapshot.fingerprint,
            session: session
        )
        var applied = false
        if live.enabled {
            try await applyConfiguration(host: host, token: token, ifMatch: savedFingerprint, session: session)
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
        configuration: [String: Any],
        ifMatch: String,
        session: URLSession = session()
    ) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: configuration, options: [])
        let root = try await jsonObject(
            host: host,
            token: token,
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
        ifMatch: String,
        session: URLSession = session()
    ) async throws {
        let body = try JSONSerialization.data(withJSONObject: [String: Any](), options: [])
        _ = try await jsonObject(
            host: host,
            token: token,
            path: "/api/apply",
            method: "POST",
            body: body,
            headers: ["If-Match": ifMatch, "Content-Type": "application/json"],
            session: session
        )
    }

    private static func jsonObject(
        host: String,
        token: String,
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
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        request.httpBody = body
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw VolumeError("无法连接电视上的 XH 光流（端口 \(port)），请确认应用在运行且配置后台已开启")
        }
        guard let http = response as? HTTPURLResponse else { throw VolumeError("XH 光流响应无效") }
        switch http.statusCode {
        case 200:
            break
        case 401:
            throw VolumeError("XH 光流需要更新电视端版本以支持局域网自动连接，或确认配置后台已开启")
        case 403:
            throw VolumeError("XH 光流拒绝了本机请求，请确认 IP 与电视地址一致")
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

    public init(
        current: TVInputState,
        inputs: [TVInputState],
        scene: ScenePreset?,
        enabled: Bool,
        savedConfigFingerprint: String?
    ) {
        self.current = current
        self.inputs = inputs
        self.scene = scene
        self.enabled = enabled
        self.savedConfigFingerprint = savedConfigFingerprint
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
