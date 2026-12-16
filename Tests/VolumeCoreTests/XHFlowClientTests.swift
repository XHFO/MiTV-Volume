import XCTest
@testable import VolumeCore

final class XHFlowClientTests: XCTestCase {
    func testNeedsPairingDetection() {
        XCTAssertTrue(XHFlowClient.isNeedsPairing(XHFlowClient.NeedsPairingError()))
        XCTAssertTrue(XHFlowClient.isNeedsUpgrade(XHFlowClient.NeedsUpgradeError()))
        XCTAssertFalse(XHFlowClient.isNeedsPairing(VolumeError("无法连接")))
    }

    func testValidatedTokenAcceptsQRURLAndEmpty() throws {
        XCTAssertEqual(try XHFlowClient.validatedToken(""), "")
        let url = "http://192.168.1.80:8768/?token=0123456789abcdef0123456789abcdef"
        XCTAssertEqual(try XHFlowClient.validatedToken(url), "0123456789abcdef0123456789abcdef")
        XCTAssertEqual(
            try XHFlowClient.validatedToken("0123456789ABCDEF0123456789ABCDEF"),
            "0123456789abcdef0123456789abcdef"
        )
    }

    func testValidatedCompanionToken() throws {
        let token = String(repeating: "ab", count: 32)
        XCTAssertEqual(try XHFlowClient.validatedCompanionToken(token), token)
        XCTAssertEqual(try XHFlowClient.validatedCompanionToken(""), "")
        XCTAssertThrowsError(try XHFlowClient.validatedCompanionToken("short"))
        XCTAssertThrowsError(try XHFlowClient.validatedCompanionToken(String(repeating: "g", count: 64)))
    }

    func testValidatedClientId() throws {
        let id = "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
        XCTAssertEqual(try XHFlowClient.validatedClientId(id), id)
        XCTAssertThrowsError(try XHFlowClient.validatedClientId("bad"))
    }

    func testCompanionHeaderConstant() {
        XCTAssertEqual(XHFlowClient.companionHeader, "x-tvwled-companion")
        XCTAssertEqual(XHFlowClient.companionProtocol, 1)
    }
}

extension XHFlowClientTests {
    func testInputRequiresConfirmedReadback() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockHTTP.self]
        var calls = [String]()
        var ids = ["30", "24", "30", "24", "24"]
        MockHTTP.handler = { url in
            calls.append(url.path)
            XCTAssertEqual(url.port, 8768)
            if url.path == "/api/input" { return (200, #"{"accepted":true,"id":"24"}"#) }
            let id = ids.removeFirst()
            return (200, """
            {"supportsInputSwitch":true,"inputSource":{"known":true,"id":"\(id)"},
            "inputsSupported":[{"id":"24","label":"HDMI 2"},{"id":"30","label":"USB-C"}]}
            """)
        }
        defer { MockHTTP.handler = nil }
        try await XHFlowClient.switchInput(host: "192.0.2.1", token: "", companionToken: String(repeating: "a", count: 64),
            id: "24", session: URLSession(configuration: config))
        XCTAssertEqual(calls.filter { $0 == "/api/input" }.count, 1)
        XCTAssertTrue(ids.isEmpty)
    }

    func testOlderServerCannotReceiveInputCommands() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockHTTP.self]
        MockHTTP.handler = { url in
            XCTAssertEqual(url.path, "/api/status")
            return (200, #"{"inputSource":{"known":true,"id":"30"},"inputsSupported":[{"id":"24","label":"HDMI 2"}]}"#)
        }
        defer { MockHTTP.handler = nil }
        do {
            try await XHFlowClient.switchInput(host: "192.0.2.1", token: "", companionToken: "",
                id: "24", session: URLSession(configuration: config))
            XCTFail("Missing capability")
        } catch { XCTAssertTrue(error.localizedDescription.contains("未提供")) }
    }
}
