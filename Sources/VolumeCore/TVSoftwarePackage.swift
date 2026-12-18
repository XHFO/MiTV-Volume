import Foundation
import CryptoKit

/// Distribution builds can include the matching signed APK. Builds
/// without it use only validated release assets.
public enum TVSoftwarePackage: Equatable, Sendable {
    case bundled(URL)
    case published(XHFlowRelease)

    public static let bundledVersion = "0.6.7"
    public static let bundledFile = "XHFlow-\(bundledVersion).apk"
    static let bundledDigest = "261c93558cffc01f73cf197c809d386ae19b6849a5a38dba753f316b6710c756"

    public var version: String {
        switch self {
        case .bundled: return Self.bundledVersion
        case .published(let release): return release.version
        }
    }

    public var isBundled: Bool {
        if case .bundled = self { return true }
        return false
    }

    public static func preferred(bundled: URL?, published: XHFlowRelease?) -> Self? {
        if let published, bundled == nil || XHFlowRelease.compare(published.version, bundledVersion) == .orderedDescending {
            return .published(published)
        }
        return bundled.map(Self.bundled)
    }

    /// Public APKs from before the release signing key was established
    /// cannot be replaced in-place. Android still verifies every installation.
    public func requiresMigration(from installed: String?) -> Bool {
        guard let installed, let order = XHFlowRelease.compare(version, "0.6.7"),
              order != .orderedAscending else { return false }
        return ["0.6.0", "0.6.2", "0.6.3"].contains { XHFlowRelease.compare(installed, $0) == .orderedSame }
    }

    public func isUpdate(from installed: String?) -> Bool {
        guard let installed else { return false }
        return XHFlowRelease.compare(installed, version) == .orderedAscending
    }

    public func materialize(at file: URL) async throws {
        switch self {
        case .published(let release): try await release.download(to: file)
        case .bundled(let source):
            let data = try Data(contentsOf: source)
            guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == Self.bundledDigest else {
                throw VolumeError("随附安装包校验失败，请重新获取完整的 Mac 应用。")
            }
            try Task.checkCancellation()
            try data.write(to: file, options: .withoutOverwriting)
        }
    }
}
