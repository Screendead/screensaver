import Foundation
import StrataCore
import simd

/// Everything that is written in a battle on the staff's table, and what became of it. No GPU.
func mail() {
    let e = Engagement(Wish(era: a.era ?? .powder, action: a.action ?? .battle, terrain: a.landform, armies: a.armies), seed: a.seed), sides = a.armies ?? 2
    let field = Field(seed: a.seed, size: SIMD2(1728, 1120), landform: a.landform, sides: sides, for: e), houses = League().contenders(a.seed, sides: sides).map { League().houses[$0] }
    let c = Command(field: field, houses: houses, men: Command.men(sides), seed: a.seed, wit: a.set["wit"] == 1 ? .rash : .full), r = Reckoning(c)
    c.tempo = 8
    print("\(field.landform.title); places: \(c.names.joined(separator: ", "))")
    var seen = Set<Int>(), taken = Set<Int>(), all = 0, silent = 0, small = 0, rides: [Float] = []
    let start = Date()
    while c.victor == nil, c.time < Float(a.secs > 10 ? a.secs : 200) {
        r.tick()
        for d in c.dispatches {
            if d.lost != nil, taken.insert(d.id).inserted { print(String(format: "%6.1f s  %@: taken on the way", Float(d.lost!) / 30, houses[d.side].name) + (d.words.isEmpty ? "" : ", \"\(d.words)\"")) }
            guard seen.insert(d.id).inserted else { continue }
            if d.rank == 0 { all += 1; rides.append(Float(d.comes - d.sent) / 8) } else { small += 1 }
            guard !d.words.isEmpty else { if d.rank == 0 { silent += 1 }; continue }
            print(String(format: "%6.1f s  %@ %@ (%d) %@   [%@, %.1f s to look at]", Float(d.sent) / 30, houses[d.side].name.padding(toLength: 9, withPad: " ", startingAt: 0), d.up ? "reports" : "orders ", d.weight, d.words, "\(d.manner)", Float(d.comes - d.sent) / 8))
        }
    }
    let s = c.time * 3.75
    print(String(format: "%.0f s of battle, %.0f to look at: %d between general and marshals, %d of them wordless, %d taken; %d between marshals and captains; the longest ride %.1f s; %.1f s of work", c.time, s, all, silent, taken.count, small, rides.max() ?? 0, Date().timeIntervalSince(start)))
}
