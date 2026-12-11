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
