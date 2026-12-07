import XCTest
@testable import VolumeCore

final class ScenePresetTests: XCTestCase {
    func testPresetLabelsAndSymbols() {
        XCTAssertEqual(ScenePreset.cinema.label, "观影")
        XCTAssertEqual(ScenePreset.game.label, "游戏")
        XCTAssertEqual(ScenePreset.office.label, "办公")
        XCTAssertEqual(ScenePreset.night.label, "夜间")
        XCTAssertEqual(ScenePreset.off.label, "全关")
        XCTAssertFalse(ScenePreset.cinema.symbolName.isEmpty)
        XCTAssertEqual(ScenePreset.parse("OFF"), .off)
        XCTAssertNil(ScenePreset.parse("theatre"))
        XCTAssertEqual(ScenePreset.menuOrder.first, .off)
        XCTAssertEqual(ScenePreset.menuOrder.count, 5)
    }

    func testBindingsRoundTripAndUpsert() throws {
        var configuration: [String: Any] = [
            "schema": "xh-tv-wled-layout/v1",
            "scenes": ["bindings": [["source": "30", "preset": "office"]]]
        ]
        let parsed = SceneBindings.parse(from: configuration)
        XCTAssertEqual(parsed, [SceneBinding(source: "30", preset: .office)])

        _ = try SceneBindings.apply(.cinema, toSource: "23", in: &configuration)
        _ = try SceneBindings.apply(.game, toSource: "30", in: &configuration)
        let mapped = SceneBindings.dictionary(from: SceneBindings.parse(from: configuration))
        XCTAssertEqual(mapped["23"], .cinema)
        XCTAssertEqual(mapped["30"], .game)

        _ = try SceneBindings.apply(nil, toSource: "23", in: &configuration)
        XCTAssertEqual(SceneBindings.parse(from: configuration).map(\.source), ["30"])
    }

    func testRejectsInvalidSource() {
        var configuration: [String: Any] = ["scenes": ["bindings": []]]
        XCTAssertThrowsError(try SceneBindings.apply(.office, toSource: "usb", in: &configuration))
    }

    func testStatusParsesSceneAndEnabled() throws {
        let root: [String: Any] = [
            "enabled": true,
            "scene": "office",
            "savedConfigFingerprint": "abcd",
            "inputSource": ["id": "30", "label": "USB-C", "known": true],
            "inputsSupported": [
                ["id": "23", "label": "HDMI 1"],
                ["id": "30", "label": "USB-C"]
            ]
        ]
        let reading = try TVInputState.parseStatus(root)
        XCTAssertEqual(reading.current.identifier, "30")
        XCTAssertEqual(ScenePreset.parse(root["scene"] as? String), .office)
        XCTAssertEqual(root["enabled"] as? Bool, true)
    }
}
