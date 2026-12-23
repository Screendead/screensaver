import Foundation
import StrataCore
import simd

/// What each side gets up to beside fighting, counted over whole battles on the staff's table with the armies at full size. No GPU.
func tricks() {
    let minds = a.minds.isEmpty ? ["drilled"] : a.minds, n = max(a.count == 200 ? 6 : a.count, 1)
    var totals: [String: Int] = [:], order: [String] = []
    func note(_ name: String, _ x: Int = 1) { if totals[name] == nil { order.append(name) }; totals[name, default: 0] += x }
    for b in 0..<n {
        let field = Field(seed: a.seed &+ UInt32(b) &* 31, size: SIMD2(1728, 1120), landform: a.landform)
        let houses = League().houses.prefix(a.armies ?? 2).enumerated().map { k, h in var h = h; h.genome = genome(minds[k % minds.count]); return h }
        let c = Command(field: field, houses: houses, men: Command.men(houses.count), seed: a.seed &+ UInt32(b)), r = Reckoning(c)
        var alive = c.officers.map(\.alive), masked = Set<Int>(), worn = Set<Int>(), phantoms = Set(c.units.indices.filter { c.units[$0].phantom }), lit = 0, dark = 0
        while c.victor == nil, c.time < 540 {
            r.tick()
            for s in c.strikes { note(s.kind == .mine ? "mines set off" : s.kind == .magazine ? (s.size > 20 ? "batteries blown up by saboteurs" : "officers murdered by saboteurs") : "rockets") }
            for (i, o) in c.officers.enumerated() { if alive[i], !o.alive { note(o.rank == 0 ? "generals fallen" : "marshals fallen") }; alive[i] = o.alive }
            for i in c.units.indices {
                if c.units[i].colours != c.units[i].side { if worn.insert(i).inserted { note("squads that put on false colours") } } else if worn.contains(i), masked.insert(i).inserted { note("of them found out, or shown by their deed") }
                if phantoms.contains(i), r.reports[i].men < 1 { phantoms.remove(i); note("phantom battalions seen through") }
                if c.units[i].report.men >= 1, !c.units[i].phantom { if c.units[i].seen { lit += 1 } else { dark += 1 } }
            }
        }
        note("seconds of battle", Int(c.time))
        note("% of the time a unit is known to no enemy", 100 * dark / max(lit + dark, 1))
        print("battle \(b + 1), \(field.landform.title): won by \(c.victor.map(String.init) ?? "nobody") in \(Int(c.time)) s, will \(c.will.map { String(format: "%.2f", $0) }.joined(separator: " "))")
    }
    print("a battle, on average:")
    for k in order { print(String(format: "  %6.1f %@", Double(totals[k]!) / Double(n), k)) }
}
