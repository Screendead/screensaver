@testable import StrataCore
import simd
import XCTest

final class SiegeTests: XCTestCase {
    // Who is sent to ground that somebody else has been given can only walk over him.
    func testEveryBesiegerHasGroundOfHisOwn() {
        for era in [Era.bronze, .antiquity, .medieval, .powder] {
            let e = Engagement(Wish(era: era, action: .siege), seed: 103), field = Field(seed: 103, size: SIMD2(1728, 1120), landform: era != .powder && Landform(drawnBy: 103) == .fortress ? .mesas : nil, sides: 2, for: e)
            let c = Command(field: field, houses: League().contenders(103, sides: 2).map { League().houses[$0] }, men: Command.men(2), seed: 103, wit: .quick), r = Reckoning(c)
            c.patient = true
            for time: Float in [2, 60, 74, 90, 106, 135] {
                while c.time < time, c.victor == nil { r.tick() }
                let siege = c.besieging!, waits = c.units.indices.filter { c.units[$0].side == 0 && c.units[$0].report.men >= 1 && siege.tasks[$0].line != nil }
                let ground = waits.map { i -> Plot in
                    var u = c.units[i]
                    u.shape = .block
                    return Plot(at: siege.tasks[i].to!, ahead: siege.tasks[i].face!, half: SIMD2(u.extent.x / 2, u.extent.y))
                }
                XCTAssertGreaterThan(waits.count, 5, "\(era) at \(time)")
                for (n, a) in ground.enumerated() {
                    XCTAssertFalse(c.inside(a.at), "\(era) at \(time): \(siege.tasks[waits[n]].role) within the walls")
                    for (m, b) in ground.enumerated() where m > n { XCTAssertGreaterThan(a.off(b).gap, -1, "\(era) at \(time): \(siege.tasks[waits[n]].role) and \(siege.tasks[waits[m]].role)") }
                }
            }
        }
    }
}
