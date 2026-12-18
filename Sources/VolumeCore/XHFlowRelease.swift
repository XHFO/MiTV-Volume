import CryptoKit
import Foundation

/// A validated, stable XHFlow release. Installation is always a separate user action.
public struct XHFlowRelease: Sendable, Equatable {
    public let version: String
    public let notes: String
    public let sha256: String
    public let downloadURL: URL
    private let size: Int

    private static let endpoint = URL(string: "https://api.github.com/repos/XHFO/XHFlow/releases/latest")!
    private static let releases = "https://github.com/XHFO/XHFlow/releases"
    private static let maximumAPKSize = 32 * 1024 * 1024

    private struct Release: Decodable {
        let tag_name: String
        let html_url: String
        let draft: Bool
        let prerelease: Bool
        let body: String?
        let assets: [Asset]

        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
            let state: String
            let size: Int
            let digest: String?
        }
    }

    /// Accept only a three-part numeric version, optionally prefixed with "v".
    private static func components(_ text: String) -> [Int]? {
        let number = text.dropFirst(text.hasPrefix("v") ? 1 : 0)
        let parts = number.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var result: [Int] = []
        for part in parts {
            guard let n = Int(part), n >= 0, String(n) == part else { return nil }
            result.append(n)
        }
        return result
    }

    public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult? {
        guard let left = components(lhs), let right = components(rhs) else { return nil }
        if left == right { return .orderedSame }
        return left.lexicographicallyPrecedes(right) ? .orderedAscending : .orderedDescending
    }

    public static func latest(session: URLSession = .shared) async throws -> Self {
        let data = try await fetch(endpoint, limit: 1024 * 1024, session: session)
        guard let release = try? JSONDecoder().decode(Release.self, from: data),
              !release.draft, !release.prerelease, let parts = components(release.tag_name),
              release.html_url == "\(releases)/tag/\(release.tag_name)" else {
            throw VolumeError("无法确认 XH 光流的正式发布版本。请稍后再试。")
        }
        let version = parts.map(String.init).joined(separator: ".")
        let name = "XHFlow-\(version).apk"
        let candidates = release.assets.filter { $0.name == name }
        guard candidates.count == 1, let apk = candidates.first,
              apk.state == "uploaded", (1...maximumAPKSize).contains(apk.size),
              apk.browser_download_url == "\(releases)/download/\(release.tag_name)/\(name)",
              let url = URL(string: apk.browser_download_url),
              let digest = apk.digest, digest.hasPrefix("sha256:") else {
            throw VolumeError("未找到可验证的 XH 光流正式版 APK。请查看官方发布页。")
        }
        let hash = digest.dropFirst("sha256:".count)
        guard hash.count == 64, hash.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw VolumeError("XH 光流发布页上的 SHA-256 校验值无效。")
        }
        return Self(version: version, notes: release.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                    sha256: hash.lowercased(), downloadURL: url, size: apk.size)
    }

    public func download(to file: URL, session: URLSession = .shared) async throws {
        guard file.isFileURL else { throw VolumeError("请选择本机的保存位置。") }
        let data = try await Self.fetch(downloadURL, limit: size, session: session)
        guard data.count == size, data.starts(with: [0x50, 0x4b, 0x03, 0x04]),
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == sha256 else {
            throw VolumeError("XH 光流安装包校验失败。请重新下载。")
        }
        try Task.checkCancellation()
        try data.write(to: file, options: .withoutOverwriting)
    }

    /// Enforce the limit while streaming even when Content-Length is absent or inaccurate.
    private static func fetch(_ url: URL, limit: Int, session: URLSession) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("MiTV-Volume", forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        let policy = RedirectPolicy(source: url)
        let (bytes, response) = try await session.bytes(for: request, delegate: policy)
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, policy.accepts(http.url) else {
            throw VolumeError("无法从 GitHub 获取 XH 光流，请检查网络或稍后再试。")
        }
        let tooLarge = VolumeError("下载内容超过预期大小，已停止下载。")
        guard http.expectedContentLength <= limit else { throw tooLarge }
        var result = Data()
        for try await byte in bytes {
            guard result.count < limit else { throw tooLarge }
            result.append(byte)
        }
        try Task.checkCancellation()
        return result
    }

    private final class RedirectPolicy: NSObject, URLSessionTaskDelegate {
        private let source: URL
        init(source: URL) { self.source = source }

        func accepts(_ url: URL?) -> Bool {
            guard let url else { return false }
            if url == source { return true }
            // GitHub's asset CDN path includes the permanent XHFO/XHFlow repository ID.
            return source != XHFlowRelease.endpoint && url.scheme == "https"
                && url.host == "release-assets.githubusercontent.com"
                && url.user == nil && url.password == nil && url.port == nil
                && url.path.hasPrefix("/github-production-release-asset/1437362541/")
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            accepts(request.url) ? request : nil
        }
    }
}
