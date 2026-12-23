import Foundation
import StrataCore
import simd

/// The duels of the table in Duel.swift, fought out on the staff's own: what a pupil learns from ought to agree with what soldiers do. No GPU.
func reckon() {
    print("A on B, on the staff's table            breaks   after s   fallen then, % A   B")
    let rows: [(Arm, Shape, Arm, Shape, SIMD2<Float>, Bool, String, String)] = [
        (.foot, .line, .foot, .line, west, true, "head-on", "even 31 s 33 34"), (.foot, .block, .foot, .block, west, true, "head-on", "even 38 s 33 31"), (.foot, .block, .foot, .line, west, true, "head-on", "A 24 s 16 17"),
        (.foot, .line, .foot, .line, north, false, "flank", "B 11 s 0 1"), (.foot, .line, .foot, .line, east, false, "rear", "B 7 s 0 0"), (.foot, .block, .foot, .ring, west, false, "at a halt", "B 39 s 28 31"),
        (.horse, .wedge, .foot, .line, west, false, "front", "B 13 s 13 62"), (.horse, .wedge, .foot, .line, north, false, "flank", "B 9 s 3 19"), (.horse, .wedge, .foot, .line, east, false, "rear", "B 10 s 6 22"),
        (.horse, .wedge, .foot, .block, west, false, "front", "A 12 s 14 49"), (.horse, .wedge, .foot, .ring, west, false, "front", "A 11 s 46 8"), (.rifles, .line, .horse, .wedge, west, true, "head-on", "A 11 s 66 0"),
        (.horse, .wedge, .rifles, .line, north, false, "flank", "B 6 s 0 47"), (.horse, .wedge, .horse, .wedge, west, true, "head-on", "even 16 s 37 39"), (.horse, .wedge, .rangers, .loose, west, true, "head-on", "B 8 s 0 70"),
        (.horse, .wedge, .guns, .line, west, false, "front", "B 7 s 1 93"), (.foot, .line, .rifles, .line, west, true, "head-on", "B 22 s 15 31"), (.foot, .line, .rifles, .line, north, false, "flank", "B 11 s 7 6"),
        (.rifles, .line, .rifles, .line, west, true, "70 apart", "even 54 s 81 83"), (.rifles, .line, .rangers, .loose, west, true, "70 apart", "B 84 s 44 91"), (.rangers, .loose, .rangers, .loose, west, true, "70 apart", "even 118 s 77 81"),
    ]
    for (x, p, y, q, face, both, how, real) in rows {
        let gun = x.drill.range > 0 && y.drill.range > 0, field = Field(flat: SIMD2(1024, 512))
        var units = [Unit(side: 0, corps: 0, arm: x, men: Int(x.drill.men), first: 0, at: SIMD2(gun ? 465 : 400, 256), face: east, shape: p),
                     Unit(side: 1, corps: 0, arm: y, men: Int(y.drill.men), first: 0, at: SIMD2(535, 256), face: face, shape: q)]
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
}
