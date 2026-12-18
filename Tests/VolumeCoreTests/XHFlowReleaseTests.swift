import CryptoKit
import XCTest
@testable import VolumeCore

final class XHFlowReleaseTests: XCTestCase {
    private let api = "https://api.github.com/repos/XHFO/XHFlow/releases/latest"
    private let releaseURL = "https://github.com/XHFO/XHFlow/releases"
    private let payload = "PK\u{03}\u{04}fixture"

    private var asset: [String: Any] {
        let hash = SHA256.hash(data: Data(payload.utf8)).map { String(format: "%02x", $0) }.joined()
        return ["name": "XHFlow-0.6.10.apk", "state": "uploaded", "size": payload.utf8.count,
                "digest": "sha256:\(hash)", "browser_download_url": "\(releaseURL)/download/v0.6.10/XHFlow-0.6.10.apk"]
    }

    private func session(release: [String: Any] = [:], apk: String? = nil, status: Int = 200) throws -> URLSession {
        let metadata: [String: Any] = [
            "tag_name": "v0.6.10", "html_url": "\(releaseURL)/tag/v0.6.10", "body": " 新增功能\n",
            "draft": false, "prerelease": false, "assets": [asset]
        ]
        let body = try JSONSerialization.data(withJSONObject: metadata.merging(release) { _, new in new })
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockHTTP.self]
        MockHTTP.handler = { [api, payload, releaseURL] url in
            if url.absoluteString == api { return (status, String(decoding: body, as: UTF8.self)) }
            XCTAssertEqual(url.absoluteString, "\(releaseURL)/download/v0.6.10/XHFlow-0.6.10.apk")
            return (200, apk ?? payload)
        }
        return URLSession(configuration: config)
    }

    func testPublishedUpgradeUsesMigrationGuardEvenWhenNewerThanBundled() async throws {
        let release = try await XHFlowRelease.latest(session: session())
        let preferred = TVSoftwarePackage.preferred(bundled: URL(fileURLWithPath: "/tmp/mock.apk"), published: release)
        XCTAssertEqual(preferred, .published(release))
        XCTAssertEqual(preferred?.requiresMigration(from: "0.6.3"), true)
        XCTAssertEqual(preferred?.requiresMigration(from: "0.6.6"), false)
    }

    func testStrictNumericVersions() {
        XCTAssertEqual(XHFlowRelease.compare("v0.6.9", "0.6.10"), .orderedAscending)
        XCTAssertEqual(XHFlowRelease.compare("1.0.0", "v0.99.99"), .orderedDescending)
        XCTAssertEqual(XHFlowRelease.compare("0.6.7", "v0.6.7"), .orderedSame)
        for text in ["", "v", "0.6", "v0.6.", "0.+6.3", "0.06.3", "0.6.3-beta", "1.2.3.4", " 0.6.3", "0.-1.2"] {
            XCTAssertNil(XHFlowRelease.compare(text, "0.6.3"))
            XCTAssertNil(XHFlowRelease.compare("0.6.3", text))
        }
    }

    func testOnlyOfficialStableRelease() async throws {
        for invalid: [String: Any] in [
            ["draft": true], ["prerelease": true], ["tag_name": "v0.6.10-beta"],
            ["html_url": "\(releaseURL)/tag/v0.6.9"], ["assets": []], ["assets": [asset, asset]]
        ] {
            let client = try session(release: invalid)
            do { _ = try await XHFlowRelease.latest(session: client); XCTFail("Unexpected release") } catch {}
        }
        let client = try session(status: 403)
        do { _ = try await XHFlowRelease.latest(session: client); XCTFail("HTTP error") } catch {}
    }

    func testRejectsUntrustedOrUnverifiableAsset() async throws {
        for (key, value): (String, Any) in [
            ("browser_download_url", "https://example.org/XHFlow-0.6.10.apk"),
            ("browser_download_url", "\(releaseURL)/download/v0.6.9/XHFlow-0.6.10.apk"),
            ("name", "XHFlow-0.6.10-debug.apk"), ("state", "starter"), ("size", 0), ("size", 100_000_000),
            ("digest", NSNull()), ("digest", "sha256:abc"), ("digest", "sha256:" + String(repeating: "x", count: 64))
        ] {
            var invalid = asset
            invalid[key] = value
            let client = try session(release: ["assets": [invalid]])
            do { _ = try await XHFlowRelease.latest(session: client); XCTFail("Unexpected asset") } catch {}
        }
    }

    func testVerifiedDownloadAndNoOverwrite() async throws {
        let client = try session()
        let release = try await XHFlowRelease.latest(session: client)
        XCTAssertEqual(release.version, "0.6.10")
        XCTAssertEqual(release.notes, "新增功能")
        XCTAssertEqual(release.sha256.count, 64)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try await release.download(to: file, session: client)
        XCTAssertEqual(try Data(contentsOf: file), Data(payload.utf8))
        let existing = Data("其他文件".utf8)
        try existing.write(to: file)
        do { try await release.download(to: file, session: client); XCTFail("Overwrote existing file") } catch {}
        XCTAssertEqual(try Data(contentsOf: file), existing)
    }

    func testRejectsChangedTruncatedAndOversizedBytesBeforeSaving() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        for badBytes in [String(payload.dropLast()) + "!", String(payload.dropLast()), payload + "!"] {
            let client = try session(apk: badBytes)
            let release = try await XHFlowRelease.latest(session: client)
            do { try await release.download(to: file, session: client); XCTFail("Saved invalid bytes") } catch {}
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        }
    }
}
