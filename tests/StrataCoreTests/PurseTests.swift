@testable import StrataCore
import XCTest

final class PurseTests: XCTestCase {
    // What has no price would be lost and fired for nothing, and a total that is only too small looks like any other.
    func testEverythingHasAPrice() {
        for era in Era.allCases {
            let p = Purse[era], rigs = Navy[era].rigs
            XCTAssertEqual(p.troops.count, era.troops.count, "troops, \(era)")
            XCTAssertEqual(p.shots.count, era.troops.count, "shots, \(era)")
            for (t, x) in zip(era.troops, zip(p.troops, p.shots)) {
                XCTAssertGreaterThan(x.0, 0, "\(t.name), \(era)")
                if t.drill.range > 0 { XCTAssertGreaterThan(x.1, 0, "what \(t.name) fire, \(era)") }
            }
            XCTAssertEqual(p.ships.count, rigs.count, "ships, \(era)")
            for r in rigs {
                for k in 0..<r.guns.count { XCTAssertGreaterThan(p.guns[r.guns[k].kind] ?? 0, 0, "\(r.guns[k].kind) of a \(r.craft), \(era)") }
                if r.wing > 0 { XCTAssertGreaterThan(p.wing, 0, "aircraft on deck, \(era)") }
            }
            guard Skies.over(era) else { continue }
            for (errand, s) in Skies.book(era) { XCTAssertGreaterThan(p.craft[s.craft] ?? 0, 0, "\(s.craft) for \(errand), \(era)") }
            for k in Skies.shield(era) { XCTAssertGreaterThan(p.craft[k == .jammer ? .jeep : .flak] ?? 0, 0, "\(k), \(era)") }
            XCTAssertGreaterThan(p.flak, 0, "\(era)")
        }
    }

    // It stands in a column that is as wide as the widest it can be.
    func testABillIsReadAtAGlance() {
        let pounds = Purse[.powder], shekels = Purse[.bronze]
        XCTAssertEqual([0, 940.4, 1240, 99_999].map(pounds.said), ["£0", "£940", "£1,240", "£99,999"])
        XCTAssertEqual([99_999.7, 123_456, 999_949, 999_960, 1_234_567, 212_700_000, 4_100_000_000].map(pounds.said), ["£100.0K", "£123.5K", "£999.9K", "£1.000M", "£1.235M", "£212.7M", "£4.100B"])
        XCTAssertEqual(shekels.said(1240), "1,240")
        for k in 0...60 { XCTAssertLessThanOrEqual(pounds.said(pow(10, Double(k) / 5)).count, 7) }
    }
}
