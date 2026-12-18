import XCTest
@testable import VolumeCore

final class TVDiscoveryTests: XCTestCase {
    private func mockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockHTTP.self]
        return URLSession(configuration: config)
    }
    override func tearDown() {
        MockHTTP.handler = nil
        super.tearDown()
    }
    func testSubnetBoundsAndNoSelfProbe() {
        let hosts = TVDiscovery.hosts(address: 0xc0a80102, netmask: 0xfffffffc)
        XCTAssertEqual(hosts, ["192.168.1.1"])
        XCTAssertEqual(TVDiscovery.hosts(address: 0x0a000002, netmask: 0xffff0000).count, 253)
        XCTAssertTrue(TVDiscovery.hosts(address: 0xc0a80102, netmask: 0xffffffff).isEmpty)
    }
    func testReconnectFollowsIdentityAcrossIPChange() {
        let tv = DiscoveredTV(host: "192.168.1.80", name: "电视", identity: "aabbccddeeff")
        XCTAssertEqual(TVDiscovery.matching([tv], identity: tv.identity,
            previousHost: "192.168.1.50", previousName: tv.name), tv)
    }
    func testReconnectRejectsWrongTVAtOldIPAndAmbiguousIdentity() {
        let wrong = DiscoveredTV(host: "192.168.1.50", name: "电视", identity: "111111111111")
        XCTAssertNil(TVDiscovery.matching([wrong], identity: "aabbccddeeff",
            previousHost: wrong.host, previousName: wrong.name))
        XCTAssertNil(TVDiscovery.matching([wrong, wrong], identity: wrong.identity,
            previousHost: wrong.host, previousName: wrong.name))
    }
    func testWithoutIdentityDoesNotGuessAcrossIPs() {
        let tv = DiscoveredTV(host: "192.168.1.80", name: "电视", identity: nil)
        XCTAssertNil(TVDiscovery.matching([tv], identity: nil,
            previousHost: "192.168.1.50", previousName: tv.name))
    }
    func testDiscoveryRequiresReadableVolumeAndOnlyUsesReadEndpoints() async {
        MockHTTP.handler = { url in
            let action = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first!.value!
            XCTAssertTrue(["isalive", "getvolume", "getsysteminfo"].contains(action))
            if action == "isalive" { return (200, "{\"msg\":\"success\",\"data\":{\"devicename\":\"客厅电视\"}}") }
            if action == "getvolume" {
                return (200, url.host == "192.168.1.2"
                    ? "{\"msg\":\"success\",\"data\":{\"volume\":10,\"maxVolume\":100}}"
                    : "{\"msg\":\"success\",\"data\":{\"volume\":10,\"maxVolume\":0}}")
            }
            return (200, "{\"msg\":\"success\",\"data\":{\"ethmac\":\"AA:BB:CC:DD:EE:FF\"}}")
        }
        let devices = await TVDiscovery.discover(hosts: ["192.168.1.2", "192.168.1.3", "192.168.1.2"],
            session: mockSession())
        XCTAssertEqual(devices, [DiscoveredTV(host: "192.168.1.2", name: "客厅电视", identity: "aabbccddeeff")])
    }
    func testKnownHostRetriesTransientLossAndReadsNameFromSystemInfo() async {
        let host = "192.168.1.2"
        var attempts = 0
        MockHTTP.handler = { url in
            XCTAssertEqual(url.port, 6095)
            switch url.query {
            case "action=isalive":
                attempts += 1
                if attempts == 1 { throw URLError(.timedOut) }
                return (200, #"{"msg":"success","data":{"devicename":" "}}"#)
            case "action=getvolume":
                return (200, #"{"msg":"success","data":{"volume":10,"maxVolume":100}}"#)
            case "action=getsysteminfo":
                return (200, #"{"msg":"success","data":{"deviceName":" 客厅电视 "}}"#)
            default: XCTFail("Unexpected URL \(url)"); return (404, "")
            }
        }
        let devices = await TVDiscovery.discover(hosts: [host], preferredHost: host, session: mockSession())
        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(devices, [DiscoveredTV(host: host, name: "客厅电视", identity: nil)])
    }
    func testRespondingScanHostRetriesVolumeAndUsesVerifiedIdentityIfNameMissing() async {
        let host = "192.168.1.2"
        var attempts = 0
        MockHTTP.handler = { url in
            switch url.query {
            case "action=isalive":
                return (404, "missing")
            case "action=getvolume":
                attempts += 1
                if attempts == 1 { throw URLError(.networkConnectionLost) }
                return (200, #"{"msg":"success","data":{"volume":0,"maxVolume":30}}"#)
            case "action=getsysteminfo":
                return (200, #"{"msg":"success","data":{"ethmac":"00:00:00:00:00:00","wifimac":"AA-BB-CC-DD-EE-FF"}}"#)
            default: XCTFail("Unexpected URL \(url)"); return (404, "")
            }
        }
        let devices = await TVDiscovery.discover(hosts: [host], session: mockSession())
        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(devices, [DiscoveredTV(host: host, name: "小米电视", identity: "aabbccddeeff")])
    }
    func testRejectsGenericNameWithoutIdentity() async {
        MockHTTP.handler = { url in
            if url.query == "action=getvolume" {
                return (200, #"{"msg":"success","data":{"volume":1,"maxVolume":30}}"#)
            }
            return (200, #"{"msg":"success","data":{"ethmac":"FFFFFFFFFFFF"}}"#)
        }
        let result = await TVDiscovery.probeResult(host: "192.168.1.2", session: mockSession())
        XCTAssertEqual(result, .unsupported)
    }
    func testInvalidVolumeResponseIsUnsupportedAndNotRetried() async {
        var attempts = 0
        MockHTTP.handler = { url in
            if url.query == "action=isalive" { return (200, #"{"msg":"success","data":{"devicename":"电视"}}"#) }
            attempts += 1
            return (200, "not JSON")
        }
        let result = await TVDiscovery.probeResult(host: "192.168.1.2", session: mockSession())
        XCTAssertEqual(result, .unsupported)
        XCTAssertEqual(attempts, 1)
    }
    func testOfflineScanIsBoundedAndManualProbeRetriesOnce() async {
        var attempts = 0
        MockHTTP.handler = { _ in attempts += 1; throw URLError(.timedOut) }
        let session = mockSession()
        let devices = await TVDiscovery.discover(hosts: ["192.168.1.2"], session: session)
        XCTAssertTrue(devices.isEmpty)
        XCTAssertEqual(attempts, 1)
        let result = await TVDiscovery.probeResult(host: "192.168.1.2", session: session)
        XCTAssertEqual(result, .unreachable)
        XCTAssertEqual(attempts, 3)
    }
    func testCancelledAndOfflineRequestsAreNotRetried() async {
        for code in [URLError.Code.cancelled, .notConnectedToInternet] {
            var attempts = 0
            MockHTTP.handler = { _ in attempts += 1; throw URLError(code) }
            let result = await TVDiscovery.probeResult(host: "192.168.1.2", session: mockSession())
            XCTAssertEqual(result, .unreachable)
            XCTAssertEqual(attempts, 1)
        }
    }
}
