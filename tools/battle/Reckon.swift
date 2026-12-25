import Foundation
import StrataCore
import simd

/// The duels of the table in Duel.swift, fought out on the staff's own: what a pupil learns from ought to agree with what soldiers do. No GPU.
func reckon() {
    print("A on B, on the staff's table            breaks   after s   fallen then, % A   B")
    let rows: [(Arm, Shape, Arm, Shape, SIMD2<Float>, Bool, String, String)] = [
        (.foot, .line, .foot, .line, west, true, "head-on", "even 19 s 2 2"), (.foot, .block, .foot, .block, west, true, "head-on", "even 18 s 1 2"), (.foot, .block, .foot, .line, west, true, "head-on", "even 18 s 2 2"),
        (.foot, .line, .foot, .line, north, false, "flank", "B 12 s 1 7"), (.foot, .line, .foot, .line, east, false, "rear", "B 15 s 0 0"), (.foot, .block, .foot, .ring, west, false, "at a halt", "A 20 s 28 14"),
        (.horse, .wedge, .foot, .line, west, false, "front", "B 8 s 12 12"), (.horse, .wedge, .foot, .line, north, false, "flank", "B 7 s 6 8"), (.horse, .wedge, .foot, .line, east, false, "rear", "B 7 s 5 9"),
        (.horse, .wedge, .foot, .block, west, false, "front", "B 7 s 10 12"), (.horse, .wedge, .foot, .ring, west, false, "front", "A 10 s 71 3"), (.foot, .line, .horse, .wedge, west, true, "head-on", "A 7 s 10 5"),
        (.rifles, .line, .horse, .wedge, west, true, "head-on", "A 10 s 34 0"), (.horse, .wedge, .rifles, .line, north, false, "flank", "B 7 s 0 24"), (.horse, .wedge, .horse, .wedge, west, true, "head-on", "even 64 s 62 85"),
        (.horse, .wedge, .rangers, .loose, west, true, "head-on", "B 6 s 0 31"), (.horse, .wedge, .guns, .line, west, false, "front", "B 6 s 0 62"), (.foot, .line, .guns, .line, west, false, "front", "B 5 s 3 43"),
        (.foot, .line, .rangers, .loose, west, true, "head-on", "B 4 s 0 36"), (.foot, .line, .rifles, .line, west, true, "head-on", "B 12 s 1 26"), (.foot, .line, .rifles, .line, north, false, "flank", "B 9 s 0 21"),
        (.rifles, .line, .rifles, .line, west, true, "70 apart", "even 74 s 89 82"), (.rifles, .line, .rangers, .loose, west, true, "70 apart", "even 104 s 64 79"), (.rangers, .loose, .rangers, .loose, west, true, "70 apart", "even 113 s 80 73"),
    ]
    for (x, p, y, q, face, both, how, real) in rows {
        let gun = x.drill.range > 0 && y.drill.range > 0, field = Field(flat: SIMD2(1024, 512), a.era ?? .powder)
        var units = [Unit(side: 0, corps: 0, troop: x.troop, men: Int(x.drill.men), first: 0, at: SIMD2(gun ? 465 : 400, 256), face: east, shape: p),
                     Unit(side: 1, corps: 0, troop: y.troop, men: Int(y.drill.men), first: 0, at: SIMD2(535, 256), face: face, shape: q)]
        for i in 0..<2 { units[i].look = units[i].face }
        // Open order stands deep, and range counts from the middle.
        if p == .loose, q == .loose { units[0].at.x += 14; units[1].at.x -= 14; for i in 0..<2 { units[i].report.at = units[i].middle } }
        let c = Command(field: field, houses: Array(League().houses.prefix(2)), men: 0, seed: 1, units: units), r = Reckoning(c)
        c.staffed = false
        var met: Float?, broke = "neither", lost = SIMD2<Float>()
        while c.time < 150 {
            func go(_ i: Int, _ foe: Int) {
                let u = c.units[i], f = r.reports[foe]
                guard r.reports[i].men >= 1, f.men >= 1 else { return }
                if u.drill.range > 0 { c.units[i].target = simd_distance(r.reports[i].at, f.at) < u.drill.range ? foe : nil } else { c.units[i].way = [u.arm == .horse ? f.at + simd_normalize(f.at - r.reports[i].at + 0.01) * 80 : f.at]; c.units[i].charges = true }
            }
            go(0, 1)
            if both { go(1, 0) }
            r.tick()
            if a.marks { print(String(format: "   %.1f  A %.0f+%.0f nerve %.2f engaged %.2f at %.0f   B %.0f+%.0f nerve %.2f at %.0f", c.time, r.reports[0].men, r.reports[0].broken, r.reports[0].nerve, r.reports[0].engaged, r.reports[0].at.x, r.reports[1].men, r.reports[1].broken, r.reports[1].nerve, r.reports[1].at.x)) }
            lost = SIMD2(1 - (r.reports[0].men + r.reports[0].broken) / Float(units[0].men), 1 - (r.reports[1].men + r.reports[1].broken) / Float(units[1].men)) * 100
            if met == nil, max(r.reports[0].engaged, r.reports[1].engaged) > 0 || max(lost.x, lost.y) > 1 { met = c.time }
            if let k = (0..<2).first(where: { r.reports[$0].men < 1 || r.reports[$0].broken > r.reports[$0].men }) { broke = k == 0 ? "A" : "B"; break }
        }
        let name = "\(x) \(p) on \(y) \(q), \(how)".padding(toLength: 40, withPad: " ", startingAt: 0)
        print(String(format: "%@ %7@ %7.0f %10.0f %5.0f      soldiers: %@", name, broke, c.time - (met ?? c.time), lost.x, lost.y, real))
    }
    // Battalions at rest that the enemy has cut off.
    let c = Command(field: Field(flat: SIMD2(1024, 512), a.era ?? .powder), houses: Array(League().houses.prefix(2)), men: 0, seed: 1,
                    units: [Arm.foot, .rifles, .horse].enumerated().map { Unit(side: $0, corps: 0, troop: $1.troop, men: Int($1.drill.men), first: 0, at: SIMD2(300 + 200 * Float($0), 256), face: east) }.filter { $0.side < 2 }), r = Reckoning(c)
    c.staffed = false
    var broke = [Float](repeating: 0, count: c.units.count)
    while c.time < 60 { r.tick(); for i in broke.indices { c.units[i].cut = 99; if broke[i] == 0, r.reports[i].men < 1 { broke[i] = c.time } } }
    print("cut off and at rest, foot and rifles break after \(broke.map { "\(Int($0))" }.joined(separator: " and ")) s      soldiers: 31 and 30 s")
}
