import Foundation
import StrataCore
import simd

/// A line of what is told, and whether it names a place that is not on the map.
func checked(_ words: String, _ side: Int, _ labels: [Label]) -> String {
    let named = Label.named(in: words, by: side, among: labels)
    let on = named.labels.map { labels[$0].written } + named.points.map { "(" + Label.compass[$0].dropFirst(4) + ")" }
    return words + (on.isEmpty ? "" : "   [" + on.joined(separator: ", ") + "]") + (Label.missing(from: words, by: side, among: labels).map { "   NOT ON THE MAP: \($0)" } ?? "")
}
/// Everything that whoever looks on is told of a fight, with the places it names: a battle fought on the staff's table, a raid or a fight at sea. No GPU.
func mail() {
    let e = Engagement(Wish(era: a.era ?? .powder, action: a.action ?? .battle, terrain: a.landform, armies: a.armies), seed: a.seed), sides = e.action == .battle ? a.armies ?? 2 : 2, grid = SIMD2(1728, 1120)
    func listen(_ t: Telling, _ now: Float, _ labels: [Label]) {
        for l in t.lines.sorted(by: { $0.born < $1.born }) where l.born < now && read.insert("\(l.side) \(l.words) \(l.born)").inserted { print(String(format: "  %6.1f  side %d  %@", l.born, l.side, checked(l.words, l.side, labels))) }
    }
    if e.action == .raid || e.action == .rescue {
        var (site, m) = Mission.begin(seed: a.seed, grid: grid, e, place: a.set["place"].map { Int($0) }, plays: Int(a.set["plays"] ?? 8))
        let labels = m.labels(site)
        print("\(site.theme) \(site.aim); places: \(labels.map(\.name).joined(separator: ", "))")
        while m.n < 12600, m.victor == nil || m.n % 30 != 0 { if let w = m.wonders, m.n >= w + 89, m.answer == nil { m.answer = m.pondered(site) }; m.tick(site); listen(m.telling, Float(m.n) / 30, labels) }
        return
    }
    if e.action == .sea {
        let sea = Sea(seed: a.seed, size: grid, era: e.era)
        var f = Armada(sea, era: e.era, seed: a.seed, houses: ["A", "B"])
        print("\(sea.lie); places: \(sea.labels.map(\.name).joined(separator: ", "))")
        while f.n < 30 * 420, f.victor == nil { f.hush(); f.step(sea); listen(f.telling, f.time, sea.labels) }
        return
    }
    let field = Field(seed: a.seed, size: grid, landform: a.landform, sides: sides, for: e), houses = League().contenders(a.seed, sides: sides).map { League().houses[$0] }
    let c = Command(field: field, houses: houses, men: Command.men(sides), seed: a.seed, wit: a.set["wit"] == 1 ? .rash : .full, eve: a.set["eve"] == 1), r = Reckoning(c), start = Date()
    print("\(field.landform.title); places: \(c.labels.map(\.name).joined(separator: ", "))")
    var sent = 0, lost = Set<Int>(), last = 0
    while c.victor == nil, c.time < Float(a.secs > 10 ? a.secs : 200) {
        (c.tempo, c.clock) = (8, Float(c.ticks) / 8)
        r.tick()
        listen(c.telling, c.clock, c.labels)
        for d in c.dispatches where d.rank == 0 { if d.id > last { (sent, last) = (sent + 1, d.id) }; if d.lost != nil { lost.insert(d.id) } }
    }
    print(String(format: "%.0f s of battle, %.0f to look at: %d lines read, %d messages between general and marshals, %d of them taken; %.1f s of work", c.time, c.clock, read.count, sent, lost.count, Date().timeIntervalSince(start)))
}
