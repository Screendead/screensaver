import Foundation
import Strata
import StrataCore
import simd

// Trials of what men build: the same fight with a work and without it, side by side, to see what the work is worth to the soldiers (duel --scene name).

extension Stage {
    mutating func build(_ works: [Work]) { field.works += works; field.lay(field.works) }
}
/// A wall from north to south in pieces 32 units long, its face to the west.
private func wall(_ x: Float, _ from: Float, _ to: Float, side: Int) -> [Work] {
    stride(from: from, to: to, by: 32).map { Work(.wall, from: SIMD2(x, $0), to: SIMD2(x, min($0 + 32, to)), width: 10, side: side) }
}

let worksScenes: [String: () -> Stage] = [
    // Above, rifles behind a bank of earth against rifles in the open; below, the same without it.
    "parapet": {
        var s = Stage(SIMD2(800, 480))
        for (k, y) in ([120, 360] as [Float]).enumerated() {
            s.add(0, .rifles, .line, SIMD2(330, y), east); s.add(1, .rifles, .line, SIMD2(430, y), west)
            if k == 0 { s.build([Work(.parapet, from: SIMD2(339, y - 110), to: SIMD2(339, y + 110), width: 3, side: 0)]) }
        }
        s.script = { c, _ in for i in 0..<4 { engage(c, i, i ^ 1) } }
        return s
    },
    // Horse on foot that stands behind stakes, and on foot that stands without; and foot crossing wire under fire, and open ground.
    "stakes": {
        var s = Stage(SIMD2(800, 720))
        for (k, y) in ([90, 270, 450, 630] as [Float]).enumerated() {
            s.add(0, k < 2 ? .foot : .rifles, .line, SIMD2(300, y), east); s.add(1, k < 2 ? .horse : .foot, k < 2 ? .wedge : .line, SIMD2(k < 2 ? 560 : 470, y), west)
            if k == 0 { s.build([Work(.stakes, from: SIMD2(322, y - 120), to: SIMD2(322, y + 120), width: 4, side: 0)]) }
            if k == 2 { s.build([Work(.wire, from: SIMD2(350, y - 130), to: SIMD2(350, y + 130), width: 8, side: 0)]) }
        }
        // The foot the horse rides at stands where it is, behind its stakes or without any.
        s.script = { c, _ in for i in 0..<8 where i != 0 && i != 2 { engage(c, i, i ^ 1) } }
        return s
    },
    // Rifles on a wall against rifles below it; guns that batter the wall until a piece of it is down; and foot that waits for that, and goes in.
    "breach": {
        var s = Stage(SIMD2(900, 480))
        s.build(wall(500, 40, 440, side: 0) + [Work(.trench, from: SIMD2(300, 60), to: SIMD2(300, 180), width: 5, side: 1)])
        let held = s.add(0, .rifles, .line, SIMD2(508.5, 160), west), shot = s.add(1, .rifles, .line, SIMD2(400, 160), east), guns = [s.add(1, .guns, .line, SIMD2(240, 330), east), s.add(1, .guns, .line, SIMD2(240, 420), east)]
        let storm = s.add(1, .foot, .column, SIMD2(330, 376), east), behind = s.add(0, .foot, .line, SIMD2(640, 300), west), mark = s.add(0, .foot, .block, SIMD2(514, 376), west, men: 40)
        nonisolated(unsafe) var fell: Float?
        s.script = { c, t in
            engage(c, held, shot); engage(c, shot, held)
            for g in guns { c.units[g].target = c.works.contains { $0.fallen } ? nil : mark }
            if Int(t * 30) % 300 == 0 { print(String(format: "   %.0f s: the wall stands %@", t, c.works.filter { $0.kind == .wall }.map { String(format: "%.2f", $0.stands) }.joined(separator: " "))) }
            if fell == nil, let k = c.works.firstIndex(where: { $0.fallen }) { fell = t; print(String(format: "   a piece of the wall is down at %.1f s, at %.0f", t, c.works[k].a.y + 16)) }
            guard let fell, let gap = c.works.first(where: { $0.fallen }), t > fell + 2 else { return }
            if c.units[storm].way.isEmpty, c.units[storm].report.at.x < 470 { c.units[storm].way = [SIMD2(470, gap.a.y + 16), SIMD2(540, gap.a.y + 16)] }
            if c.units[storm].report.at.x > 500 { assault(c, storm, behind) }
            assault(c, behind, storm, within: 60)
        }
        return s
    },
]

/// The same scenes on the staff's table, to set beside what the soldiers did (no GPU): the men each unit has in hand, every --every seconds.
func worksReckoned() {
    guard let make = worksScenes[a.scene] else { print("scenes: " + worksScenes.keys.sorted().joined(separator: ", ")); exit(2) }
    let stage = make(), c = Command(field: stage.field, houses: [League().houses[0], League().houses[5]], men: 0, seed: a.seed, units: stage.units), r = Reckoning(c)
    c.staffed = false
    var next = 0.0
    while Double(c.time) <= a.secs {
        if Double(c.time) >= next { print(String(format: "%5.0f s  ", c.time) + r.reports.map { String(format: "%4.0f", $0.men) }.joined(separator: " ")); next += a.every }
        stage.script(c, c.time)
        r.tick()
    }
}

/// How those who hold a place go about it, from the first storm to the end: how often a company is sent somewhere else, how far it walks for each step it gets nearer, and how thickly
/// they stand where nobody is at them.
struct Rounds {
    private var began: Double?, seconds = 0.0, to: [Int: SIMD2<Float>] = [:], told: [Int: Double] = [:], from: [Int: SIMD2<Float>] = [:], last: [Int: SIMD2<Float>] = [:]
    private var walked: Float = 0, got: Float = 0, changes = 0, soonest = Double.infinity, crowd = (men: 0, at: SIMD2<Float>(), time: Float(0), who: ""), given = false, companies = 0, most = 0

    /// Once a second of battle.
    mutating func look(_ b: Battle) {
        let c = b.command, all = c.garrison, side = 1
        guard b.victor == nil else { return }
        // Where the wall is lost everybody's goal has fallen.
        if c.besieging!.yielded != nil, !given { given = true; told = [:]; for g in all { to[g.unit] = nil }; for (i, at) in last { got += simd_distance(from[i]!, at); from[i] = at } }
        companies = all.filter(\.company).count
        most = all.filter(\.company).map { c.units[$0.unit].men }.max() ?? 1
        if c.time > 108 {
            if began == nil { began = Double(b.seconds) }
            seconds = Double(b.seconds) - began!
            for g in all where g.company && c.units[g.unit].report.men >= 20 {
                let at = c.units[g.unit].report.at, i = g.unit
                if let was = to[i], let now = g.to, simd_distance(was, now) > 40 {
                    changes += 1
                    if let t = told[i] { soonest = min(soonest, Double(b.seconds) - t) }
                    told[i] = Double(b.seconds)
                    got += simd_distance(from[i]!, at)
                    from[i] = at
                }
                if let now = g.to { to[i] = now }
                if let was = last[i] { if simd_distance(was, at) > 8 { walked += simd_distance(was, at); last[i] = at } } else { (last[i], from[i]) = (at, at) }
            }
        }
        // Where there is no enemy within a hundred units, and no wall that has been attacked.
        let hot = c.besieging!.falls.map(\.at) + c.besieging!.ladders.map { c.works[$0.x].a }
        let cell: Float = 15, wide = 160
        var own = [Int](repeating: 0, count: wide * wide), foe = [Bool](repeating: false, count: wide * wide)
        func at(_ p: SIMD2<Float>) -> SIMD2<Int> { simd_clamp(SIMD2(Int(p.x / cell), Int(p.y / cell)), .zero, SIMD2(wide - 1, wide - 1)) }
        for m in b.people where !m.broken { let k = at(m.at); if c.units[m.unit].side == side { own[k.y * wide + k.x] += 1 } else { foe[k.y * wide + k.x] = true } }
        func round(_ x: Int, _ y: Int, _ r: Int, _ f: (Int) -> Void) { for v in max(y - r, 0)...min(y + r, wide - 1) { for u in max(x - r, 0)...min(x + r, wide - 1) where (u - x) * (u - x) + (v - y) * (v - y) <= r * r { f(v * wide + u) } } }
        for y in 0..<wide { for x in 0..<wide where own[y * wide + x] > 0 {
            var n = 0, near = false
            round(x, y, 3) { n += own[$0] }
            guard n > crowd.men else { continue }
            round(x, y, 7) { near = near || foe[$0] }
            let p = (SIMD2(Float(x), Float(y)) + 0.5) * cell
            guard !near, !hot.contains(where: { simd_distance($0, p) < 110 }) else { continue }
            crowd = (n, p, c.time, all.filter { simd_distance(c.units[$0.unit].report.at, p) < 55 && c.units[$0.unit].report.men >= 1 }.map { "\($0.role) \(Int(c.units[$0.unit].report.men))" }.joined(separator: ", "))
        } }
    }
    func said(_ c: Command) -> String {
        let left = from.keys.reduce(Float(0)) { $0 + simd_distance(from[$1]!, last[$1]!) }
        return String(format: "%d companies of %d; sent elsewhere %.1f times a minute each, %@ s after the last at the soonest; walked %.2f of the way they came; thickest %d at %.0f,%.0f, %.0f s: %@", companies, most,
                      Double(changes) / Double(max(companies, 1)) / max(seconds / 60, 0.1), soonest.isFinite ? String(format: "%.0f", soonest) : "-", walked / max(got + left, 1), crowd.men, crowd.at.x, crowd.at.y, crowd.time, crowd.who)
    }
}
/// Sieges one after another, from --seed on, with both councils sitting: who won, how each try at getting in went, and what it cost. On the staff's table, or with --marks 1
/// by the soldiers themselves, each with its digest, and put away and taken up again with --away s. One after another, on no more threads than a council takes: run one age at a time.
func sieges() {
    var won = [0, 0], first = 0, seen = Float(0)
    for seed in a.seed..<(a.seed + UInt32(a.count)) { autoreleasepool {
        let c: Command, long: Float
        var like = "", rounds = Rounds()
        if a.marks {
            guard let device, let gpu = GPU(device: device, library: "Battle"), var t = Theatre(gpu: gpu, seed: seed, aspect: Double(a.size.x) / Double(a.size.y), wish: Wish(era: a.era ?? .medieval, action: .siege), league: a.league, overrides: a.set) else { print("no GPU"); exit(1) }
            // Ticked here and not by the theatre, which would begin on the next siege, councils and all, as soon as one is won.
            func fight(to end: Int) { let b = t.battle; b.patient = true; while b.victor == nil, b.n < min(end, b.longest) { autoreleasepool { let cb = t.queue.makeCommandBuffer()!; b.tick(cb); cb.commit(); if a.corps > 0, b.n % Battle.rate == 0 { rounds.look(b) } } } }
            if let away = a.away { fight(to: Int(away * Double(Battle.rate))); t = again(t) }
            fight(to: .max)
            (c, long, like) = (t.battle.command, t.battle.seconds, String(format: " %016llx", t.battle.likeness))
        } else {
            let e = Engagement(Wish(era: a.era ?? .medieval, action: .siege), seed: seed), old = e.era.rawValue != "powder"
            let field = Field(seed: seed, size: SIMD2(1728, 1120), landform: old && Landform(drawnBy: seed) == .fortress ? .mesas : nil, sides: 2, for: e)
            c = Command(field: field, houses: a.league.contenders(seed, sides: 2).map { a.league.houses[$0] }, men: Command.men(2), seed: seed)
            let r = Reckoning(c)
            c.patient = true
            var s: Float = 0
            while c.victor == nil, c.time < Siege.dawn + Siege.last + Siege.through { s += c.idle ? 0 : 30 * Reckoning.step / Command.life; r.tick() }
            long = s
        }
        if let v = c.victor { won[v] += 1 }
        if c.besieging?.storms.first?.end != .lodged { first += 1 }
        seen += long / Float(a.count)
        print(String(format: "seed %d, side %@, %.0f s, %.0f to look at; %@%@", seed, c.victor.map(String.init) ?? "-", c.time, long, c.chronicle, like))
        if a.marks, a.corps > 0 { print("        " + rounds.said(c)) }
    } }
    print("\((a.era ?? .medieval).rawValue): the besieger won \(won[0]), the garrison \(won[1]); the first storm failed \(first) times of \(a.count); \(Int(seen)) s to look at")
}
