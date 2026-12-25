@testable import StrataCore
import simd
import XCTest

final class FleetTests: XCTestCase {
    /// How far one hull lies in another, in units.
    private func across(_ f: Armada, _ i: Int, _ j: Int) -> Float {
        let a = f.ships[i], b = f.ships[j], li = f.rig(i), lj = f.rig(j)
        return (li.wide + lj.wide) / 2 - simd_length(Armada.between(a.at, heading(a.head) * (li.long - li.wide) / 2, b.at, heading(b.head) * (lj.long - lj.wide) / 2).0)
    }

    // A rule once pulled hulls apart wherever they came near each other, and set right what was mustered in one place. In a still nobody sees either.
    func testNoShipIsMovedButByHerOwnWayOrABlow() {
        let sea = Sea(seed: 3, size: SIMD2(1728, 1120), era: .drones), dt: Float = 0.1
        var fleet = Armada(sea, era: .drones, seed: 3, houses: ["A", "B"]), worst: Float = 0, blows = 0
        // At one another at once.
        for q in fleet.squads.indices { fleet.squads[q].order = Order(act: .charge) }
        for _ in 0..<420 {
            let was = fleet.ships
            // In seconds of the fight's own.
            fleet.haste = 1
            fleet.step(sea, dt)
            for (i, s) in fleet.ships.enumerated() where fleet.afloat(i) && was[i].state == s.state {
                if s.crashed == fleet.clock { blows += 1 }
                guard fleet.clock - s.crashed > 4, simd_length(was[i].slip) < 0.1 else { continue }
                worst = max(worst, simd_length(s.at - was[i].at - heading(s.head) * s.speed * dt))
            }
        }
        XCTAssertGreaterThan(blows, 0, "nobody met")
        XCTAssertLessThan(worst, 0.6)
    }

    func testNobodyIsMusteredOnTopOfAnother() {
        for era in [Era.antiquity, .greatWar, .worldWar, .drones] {
            let fleet = Armada(Sea(seed: 1, size: SIMD2(1728, 1120), era: era), era: era, seed: 1, houses: ["A", "B"])
            for i in fleet.ships.indices { for j in 0..<i where simd_distance(fleet.ships[i].at, fleet.ships[j].at) < 60 { XCTAssertLessThan(across(fleet, i, j), 0, "\(era): \(i) and \(j)") } }
        }
    }
}
