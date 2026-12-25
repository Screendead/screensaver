import Foundation
import StrataCore
import simd

/// Everything that whoever looks on is told of a battle fought on the staff's table, and how much of it there is. No GPU.
func mail() {
    let e = Engagement(Wish(era: a.era ?? .powder, action: a.action ?? .battle, terrain: a.landform, armies: a.armies), seed: a.seed), sides = e.action == .battle ? a.armies ?? 2 : 2
    let field = Field(seed: a.seed, size: SIMD2(1728, 1120), landform: a.landform, sides: sides, for: e), houses = League().contenders(a.seed, sides: sides).map { League().houses[$0] }
    let c = Command(field: field, houses: houses, men: Command.men(sides), seed: a.seed, wit: a.set["wit"] == 1 ? .rash : .full), r = Reckoning(c), start = Date()
    print("\(field.landform.title); places: \(c.names.joined(separator: ", "))")
    var sent = 0, lost = Set<Int>(), last = 0
    while c.victor == nil, c.time < Float(a.secs > 10 ? a.secs : 200) {
        (c.tempo, c.clock) = (8, c.time * 30 / 8)
        r.tick()
        words(c)
        for d in c.dispatches where d.rank == 0 { if d.id > last { (sent, last) = (sent + 1, d.id) }; if d.lost != nil { lost.insert(d.id) } }
    }
    print(String(format: "%.0f s of battle, %.0f to look at: %d lines read, %d messages between general and marshals, %d of them taken; %.1f s of work", c.time, c.time * 3.75, read.count, sent, lost.count, Date().timeIntervalSince(start)))
}
