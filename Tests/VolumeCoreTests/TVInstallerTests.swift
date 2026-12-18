import XCTest
@testable import VolumeCore

final class TVInstallerTests: XCTestCase {
    private let host = "192.168.1.80"
    private let target = "192.168.1.80:5555"
    private var directory: URL!
    private var fake: URL { directory.appendingPathComponent("mock-tool") }
    private var apk: URL { directory.appendingPathComponent("XH Flow; local.apk") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try Data("test".utf8).write(to: apk)
    }

    override func tearDownWithError() throws {
        if let directory { try FileManager.default.removeItem(at: directory) }
    }

    // No real ADB path or network connection is used in these tests.
    private func session(_ behavior: String = "", authorizationWait: Duration = .zero) throws -> TVInstaller.Session {
        let script = """
        #!/bin/sh
        cd "${0%/*}" || exit 7
        echo "$*" >> calls
        \(behavior)
        case "$*" in
          "connect \(target)") echo 'already connected to \(target)' ;;
          "disconnect \(target)") echo disconnected ;;
          "-s \(target) get-state") echo device ;;
          "-s \(target) shell dumpsys package net.xhfo.tvwled")
            if test -f installed; then
              echo '  Package [net.xhfo.tvwled] (abc123):'
              echo "    versionName=$(cat installed)"
            else
              echo "Unable to find package: net.xhfo.tvwled"
            fi ;;
          "-s \(target) install -r "*)
            test "$#" -eq 5 && test "$5" = "\(apk.path)" || exit 8
            echo '0.6.7' > installed
            echo Success ;;
          *) exit 9 ;;
        esac
        """
        try script.write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake.path)
        return try TVInstaller.Session(host: host, executable: fake, authorizationWait: authorizationWait)
    }

    private func version(_ value: String) throws {
        try value.write(to: directory.appendingPathComponent("installed"), atomically: true, encoding: .utf8)
    }

    private func calls() throws -> [String] {
        try String(contentsOf: directory.appendingPathComponent("calls"), encoding: .utf8)
            .split(separator: "\n").map(String.init)
    }

    func testRequiresCanonicalPrivateIPv4AndInstalledTool() throws {
        for valid in [host, "10.0.0.1", "172.16.1.5", "172.31.255.254"] {
            XCTAssertEqual(try TVInstaller.Session(host: valid, executable: fake).serial, "\(valid):5555")
        }
        for invalid in ["", "127.0.0.1", "172.15.0.1", "172.32.0.1", "203.0.113.2",
                        "192.168.1.255", "10.0.0.0", "10.1.1.1:5555", "192.168.01.2",
                        "10.2.1.2 ", "10.2.1.2;anything", "192.168.256.4", "http://10.0.0.1"] {
            XCTAssertThrowsError(try TVInstaller.Session(host: invalid, executable: fake))
        }
        XCTAssertThrowsError(try TVInstaller.Session(host: host, executable: nil))
    }

    func testFreshInstallAndVersionReadBackUseSingleTarget() async throws {
        let client = try session()
        let current = try await client.inspect()
        XCTAssertNil(current)
        try await client.install(apk: apk, version: "0.6.7")
        await client.disconnect()
        let inspect = ["connect \(target)", "-s \(target) get-state", "-s \(target) shell dumpsys package net.xhfo.tvwled"]
        XCTAssertEqual(try calls(), inspect + inspect + [
            "-s \(target) install -r \(apk.path)", inspect[2], "disconnect \(target)"
        ])
    }

    func testOlderVersionCanBeUpdatedWithoutUninstall() async throws {
        let client = try session()
        try version("0.6.6")
        try await client.install(apk: apk, version: "0.6.7")
        XCTAssertEqual(try calls().filter { $0.contains("install") }, ["-s \(target) install -r \(apk.path)"])
    }

    func testAcceptingTVPromptResumesSameConnection() async throws {
        try version("0.6.6")
        let client = try session("""
        if test "$1" = connect; then echo 'failed to authenticate'; exit 0; fi
        if test "$3" = get-state && ! test -f prompted; then
          echo pending > prompted
          echo 'device unauthorized' >&2
          exit 1
        fi
        """, authorizationWait: .seconds(5))
        let result = try await client.inspect()
        XCTAssertEqual(result, "0.6.6")
        XCTAssertEqual(try calls(), [
            "connect \(target)", "-s \(target) get-state", "-s \(target) get-state",
            "-s \(target) shell dumpsys package net.xhfo.tvwled"
        ])
    }

    func testExistingOrUnrecognizedVersionBlocksWrite() async throws {
        let client = try session()
        for old in ["0.6.7", "0.6.10", "debug"] {
            try version(old)
            do {
                try await client.install(apk: apk, version: "0.6.7")
                XCTFail("Must reject \(old)")
            } catch { XCTAssertTrue(error.localizedDescription.contains("版本") || error.localizedDescription.contains("降级")) }
        }
        XCTAssertFalse(try calls().contains(where: { $0.contains("install") }))
    }

    func testRejectsUnauthorizedUnconfirmedOrIncompatibleInstall() async throws {
        for (behavior, reason) in [
            ("if test \"$1\" = connect; then echo 'failed to authenticate'; exit 0; fi", "授权"),
            ("if test \"$3\" = get-state; then echo 'device unauthorized' >&2; exit 1; fi", "授权"),
            ("if test \"$3\" = shell; then echo 'permission denied'; exit 0; fi", "安装信息"),
            ("if test \"$3\" = install; then echo 'Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE]'; exit 1; fi", "签名"),
            ("if test \"$3\" = install; then echo Success; exit 0; fi", "未检测到")
        ] {
            let client = try session(behavior)
            do {
                try await client.install(apk: apk, version: "0.6.7")
                XCTFail("Expected \(reason)")
            } catch { XCTAssertTrue(error.localizedDescription.contains(reason), error.localizedDescription) }
        }
        XCTAssertEqual(try calls().filter { $0.contains("install") }.count, 2)
    }

    func testCancellationStopsBeforeInstall() async throws {
        let client = try session("exec /bin/sleep 20")
        let task = Task { try await client.install(apk: apk, version: "0.6.7") }
        // Process launch can be delayed on a cold build. Wait for the mock
        // itself to record the first call so we exercise in-flight cancellation.
        for _ in 0..<160 {
            if (try? calls().first) != nil { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        task.cancel()
        do { try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError {}
        XCTAssertEqual(try calls(), ["connect \(target)"])
    }
}
