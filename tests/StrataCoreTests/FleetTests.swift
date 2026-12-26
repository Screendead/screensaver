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

    // A ship that had lost her masts went on as fast as before, and one that sank was gone in seconds: there was nothing on the sea to go round.
    func testAShipThatLiesInTheWayIsGoneRound() {
        let sea = Sea(seed: 3, size: SIMD2(1728, 1120), era: .worldWar)
        for state in [Armada.State.fights, .sinks] {
            var fleet = Armada(sea, era: .worldWar, seed: 3, houses: ["A", "B"])
            let goes = fleet.squads.first { $0.side == 0 && $0.duty == .line }!.first, lies = fleet.squads.first { $0.side == 0 && $0.duty == .carriers }!.first
            for i in fleet.ships.indices where i != goes && i != lies { fleet.ships[i].state = .gone }
            let from = SIMD2<Float>(sea.size.x / 2 - 250, sea.size.y / 2)
            for (i, x) in [(goes, Float(0)), (lies, 200)] { (fleet.ships[i].at, fleet.ships[i].head) = (from + SIMD2(x, 0), i == goes ? 0 : 1.4) }
            (fleet.ships[lies].drive, fleet.ships[lies].speed, fleet.ships[lies].state) = (0.05, 0, state)
            let there = fleet.ships[lies].at
            var aside: Float = 0
            for _ in 0..<1800 {
                (fleet.ships[goes].course, fleet.ships[goes].pace, fleet.haste) = (0, 1, 1)
                let mesh = Mesh(sea.size, fleet.ships)
                fleet.n += 1
                fleet.keepClear(mesh, sea, fleet.navy.rigs)
                fleet.sail(sea, fleet.navy.rigs, 1 / 30)
                XCTAssertLessThan(across(fleet, goes, lies), 0, "\(state): over her")
                aside = max(aside, abs(fleet.ships[goes].at.y - from.y))
                if fleet.ships[goes].at.x > from.x + 330 { break }
            }
            XCTAssertGreaterThan(fleet.ships[goes].at.x, from.x + 330, "\(state): he never got by")
            XCTAssertGreaterThan(aside, 5)
            XCTAssertLessThan(simd_distance(fleet.ships[lies].at, there), 60)
        }
    }

    func testNobodyIsMusteredOnTopOfAnother() {
        for era in [Era.antiquity, .greatWar, .worldWar, .drones] {
            let fleet = Armada(Sea(seed: 1, size: SIMD2(1728, 1120), era: era), era: era, seed: 1, houses: ["A", "B"])
            for i in fleet.ships.indices { for j in 0..<i where simd_distance(fleet.ships[i].at, fleet.ships[j].at) < 60 { XCTAssertLessThan(across(fleet, i, j), 0, "\(era): \(i) and \(j)") } }
        }
    }

    // Whoever fired used to say so, once, for a whole broadside; when ships were slowed to their pace in life its flashes went down her side for six seconds and its sound was over in one and a half.
    func testEveryFlashIsHeardAsItIsSeen() {
        for era in [Era.powder, .greatWar] {
            let sea = Sea(seed: 3, size: SIMD2(1728, 1120), era: era)
            var fleet = Armada(sea, era: era, seed: 3, houses: ["A", "B"]), seen: [(at: SIMD2<Float>, when: Float)] = [], heard = seen, flashed = Set<Int>()
            for q in fleet.squads.indices { fleet.squads[q].order = Order(act: .charge) }
            // At one another as fast as may be, and then as the saver shows it.
            var fires = 0
            for _ in 0..<3000 where fires < 300 {
                let from = Float(fleet.n) / 30
                if fires > 0 { fires += 1 } else { fleet.haste = 6 }
                fleet.step(sea)
                if fires == 0, !fleet.bangs.isEmpty { fires = 1 }
                for b in fleet.bangs where b.kind == Armada.Bang.Kind.muzzle.rawValue && b.born > from && b.born <= fleet.time {
                    seen.append((b.at, b.born))
                    flashed.insert(Int(b.at.x) / 40 * 1000 + Int(b.at.y) / 40)
                }
                for x in fleet.din.noises where x.sound == .cannon || x.sound == .gun { heard.append((x.at * sea.size, from + x.moment / 30)) }
            }
            XCTAssertGreaterThan(seen.count, 4, "\(era): nobody fired")
            XCTAssertGreaterThan(flashed.count, 1)
            for a in seen { XCTAssertEqual(heard.filter { simd_distance($0.at, a.at) < 1 && abs($0.when - a.when) < 0.002 }.count, 1, "\(era): a flash at \(a.when) s") }
        }
    }
}
