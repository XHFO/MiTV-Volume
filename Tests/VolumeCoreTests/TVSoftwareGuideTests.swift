import XCTest
@testable import VolumeCore

final class TVSoftwareGuideTests: XCTestCase {
    func testOldPublicCertificatesRequireManualMigration() {
        let package = TVSoftwarePackage.bundled(URL(fileURLWithPath: "/tmp/mock.apk"))
        for installed in ["0.6.0", "0.6.2", "0.6.3", "v0.6.3"] {
            XCTAssertTrue(package.requiresMigration(from: installed))
        }
        for installed in [nil, "unknown", "0.6.6", "0.6.7", "0.6.8"] {
            XCTAssertFalse(package.requiresMigration(from: installed))
        }
    }

    func testUnknownOlderCurrentAndNewer() {
        let offer = TVSoftwarePackage.bundled(URL(fileURLWithPath: "/tmp/mock.apk"))
        XCTAssertFalse(offer.isUpdate(from: nil))
        XCTAssertFalse(offer.isUpdate(from: "unknown"))
        XCTAssertTrue(offer.isUpdate(from: "0.6.6"))
        XCTAssertFalse(offer.isUpdate(from: "0.6.7"))
        XCTAssertFalse(offer.isUpdate(from: "0.6.10"))
    }

    func testBundledCorruptFileNotWritten() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("invalid.apk"), output = dir.appendingPathComponent("copy.apk")
        try Data("corrupt".utf8).write(to: source)
        do {
            try await TVSoftwarePackage.bundled(source).materialize(at: output)
            XCTFail("Unexpected export")
        } catch { XCTAssertFalse(FileManager.default.fileExists(atPath: output.path)) }
    }

    func testVersionDoesNotRequireActiveInput() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockHTTP.self]
        let session = URLSession(configuration: config)
        defer { MockHTTP.handler = nil }
        for value in ["0.6.7","unknown",""] {
            MockHTTP.handler = { url in
                XCTAssertEqual(url.path, "/api/status")
                return (200, #"{"appVersion":"\#(value)","appVersionCode":22}"#)
            }
            let version = try await XHFlowClient.softwareVersion(host: "192.0.2.1", token: "", companionToken: "", session: session)
            XCTAssertEqual(version, value == "0.6.7" ? value : nil)
        }
    }

    func testStatusIncludesOptionalVersion() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockHTTP.self]
        defer { MockHTTP.handler = nil }
        MockHTTP.handler = { _ in
            (200, #"{"appVersion":"0.6.7","inputSource":{"id":"30","known":true},"inputsSupported":[{"id":"30","label":"USB-C"}]}"#)
        }
        let state = try await XHFlowClient.status(host:"192.0.2.1", token:"", session:URLSession(configuration:config))
        XCTAssertEqual(state.appVersion, "0.6.7")
        XCTAssertEqual(state.current.id, "30")
    }
}
