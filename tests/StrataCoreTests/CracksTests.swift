@testable import StrataCore
import XCTest

final class CracksTests: XCTestCase {
    // The saver puts the sheet away as it goes and takes it up as it next comes up.
    func testASheetPutAwayBreaksOnAsIfItHadStayed() throws {
        var stayed = Cracks(seed: 3, aspect: 1.55)
        for _ in 0..<700 { stayed.tick() }
        var back = try XCTUnwrap(Cracks(stayed.kept))
        for _ in 0..<300 { stayed.tick(); back.tick() }
        for (a, b) in zip(stayed.pieces, back.pieces) where a.live || b.live { XCTAssertTrue(a.live == b.live && a.a == b.a && a.b == b.b && a.born == b.born && a.full == b.full && a.gap == b.gap) }
        XCTAssertNil(Cracks(stayed.kept.dropLast(9)))
        XCTAssertNil(Cracks(Data("not a sheet".utf8)))
    }

    // It must neither fill up nor heal over, and what has healed must leave nothing behind in the way: none of that would show for an hour.
    func testItGoesOnBreakingAndHealing() {
        var c = Cracks(seed: 11, aspect: 1.55)
        for _ in 0..<2400 { c.tick() }
        let before = Set(c.pieces.filter(\.live).map(\.born))
        for _ in 0..<2400 { c.tick() }
        let live = c.pieces.filter(\.live), old = live.filter { before.contains($0.born) }
        XCTAssertTrue((3500...13000).contains(live.count), "\(live.count) pieces")
        XCTAssertLessThan(old.count, live.count / 3, "it hardly changes")
        XCTAssertEqual(c.stale, 0, "squares taken by cracks that are gone")
    }
}
