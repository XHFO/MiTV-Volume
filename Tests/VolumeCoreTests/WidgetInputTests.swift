import XCTest
@testable import VolumeCore

final class WidgetInputTests: XCTestCase {
    func testRequestsAreBoundToOneTVAndExpire() throws {
        let now = Date()
        let request = WidgetInputRequest(id: "34", host: "tv.local", created: now)
        XCTAssertTrue(request.matches("tv.local", now: now))
        XCTAssertFalse(request.matches("other.local", now: now))
        XCTAssertFalse(request.matches("tv.local", now: now.addingTimeInterval(15)))
        XCTAssertFalse(request.matches("tv.local", now: now.addingTimeInterval(-1)))
    }

    func testOnlyReportedControlsSurviveSnapshot() throws {
        var row = WidgetSnapshot.Source(id: "24", name: "Xbox", presetRaw: "game")
        row.switchable = true
        row.symbol = "gamecontroller"
        var snapshot = WidgetSnapshot(xhflowPaired: true, activeSourceID: "24", sources: [row])
        snapshot.inputHost = "tv.local"
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded, snapshot)
        let old = try JSONDecoder().decode(WidgetSnapshot.Source.self, from: Data(#"{"id":"30","name":"Mac"}"#.utf8))
        XCTAssertNil(old.switchable)
    }
}

extension WidgetInputTests {
    func testWideSlotFollowsComputerInsteadOfActiveSource() {
        let ids = ["29", "23", "24", "30", "34"]
        for mac in ids.dropLast() {
            let layout = InputCardLayout(ids, computerID: mac, id: \.self)
            XCTAssertEqual(layout.wide, mac)
            XCTAssertEqual(layout.compact, ids.filter { $0 != mac })
            XCTAssertEqual(layout.computerID, mac)
        }
        for invalid in [nil, "34", "99"] as [String?] {
            let layout = InputCardLayout(ids, computerID: invalid, id: \.self)
            XCTAssertEqual(layout.wide, "34")
            XCTAssertNil(layout.computerID)
        }
        XCTAssertNil(InputCardLayout([String](), computerID: "29", id: \.self).wide)
        XCTAssertNil(InputCardLayout(Array(ids.dropLast()), computerID: nil, id: \.self).wide)
    }
}
