import XCTest
@testable import VolumeCore

final class SetupGuideTests: XCTestCase {
    func testOnlyAnActualVolumeReadingVerifiesTheConnection() {
        for hasLAN in [false, true] {
            for denied in [false, true] {
                XCTAssertEqual(NetworkCheck.result(readVolume: true, hasLAN: hasLAN, policyDenied: denied), .verified)
                let failed = NetworkCheck.result(readVolume: false, hasLAN: hasLAN, policyDenied: denied)
                XCTAssertEqual(failed, denied ? .denied : hasLAN ? .noTV : .noNetwork)
            }
        }
    }

    func testFreshAndInterruptedSetupResumeWithoutDisturbingExistingUsers() {
        XCTAssertEqual(SetupStep.initial(hasTV: false, hasOutput: false, pending: false), .network)
        XCTAssertEqual(SetupStep.initial(hasTV: true, hasOutput: false, pending: false), .devices)
        XCTAssertEqual(SetupStep.initial(hasTV: true, hasOutput: true, pending: true), .devices)
        XCTAssertNil(SetupStep.initial(hasTV: true, hasOutput: true, pending: false))
    }

    func testNoImplicitAdminRequestOrGuideActivation() {
        for guide in [false,true] {
            for active in [false,true] {
                for pending in [false,true] {
                    for ready in [false,true] {
                        let auto = SetupStep.mayApplySelection(guideOpen: guide, hasSession: active,
                                                              pending: pending, componentReady: ready)
                        XCTAssertEqual(auto, !guide && active && !pending && ready)
                    }
                }
            }
        }
    }
}

extension SetupGuideTests {
    func testBundledTutorialHasPermissionRecoveryAndTroubleshooting() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("docs/GETTING_STARTED.md"), encoding: .utf8)
        let chapters = GuideChapter.parse(text)
        XCTAssertGreaterThanOrEqual(chapters.count, 7)
        XCTAssertEqual(chapters.count, Set(chapters.map(\.id)).count)
        var content = ""
        var screenshots = 0
        for item in chapters.flatMap(\.items) {
            switch item {
            case .paragraph(let text): content += text
            case .screenshot(let path, let caption):
                let image = root.appendingPathComponent("docs").appendingPathComponent(path)
                XCTAssertTrue(FileManager.default.fileExists(atPath: image.path))
                XCTAssertFalse(caption.isEmpty)
                screenshots += 1
            }
        }
        XCTAssertEqual(screenshots, 11)
        XCTAssertTrue(content.contains("电视端安装与更新"))
        XCTAssertTrue(content.contains("展开「更多」，点第一项「显示新手引导」"))
        for word in ["本地网络", "管理员", "辅助功能", "备用音频", "小组件", "恢复"] {
            XCTAssertTrue(content.contains(word))
        }
        XCTAssertFalse(content.contains("<a id="))
        XCTAssertFalse(content.contains("|---"))
    }
}
