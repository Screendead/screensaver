import Foundation
import simd

/// How war is waged from trenches, and in streets.
extension Command {
    /// Whether both sides have dug themselves in, in lines one behind the other.
    var dugIn: Bool { field.setting?.trace.isEmpty == false }

    // MARK: Where they stand

    /// The trenches a corps may man that looks one way, as it meets them going back from `centre`: for each, the line at every step along the front, `x` to the right of `centre`.
    /// Whose they were does not matter: men stand in what they have taken.
    private func lines(_ f: Front) -> [(Float) -> SIMD2<Float>] {
        let right = f.right
        let all = field.setting!.trace.flatMap { $0 }.map { line in line.map { SIMD2(simd_dot($0 - f.centre, right), simd_dot($0 - f.centre, f.face)) }.sorted { $0.x < $1.x } }
        func ahead(_ line: [SIMD2<Float>], _ x: Float) -> Float {
            guard let i = line.firstIndex(where: { $0.x >= x }) else { return line.last!.y }
            guard i > 0 else { return line[0].y }
            let a = line[i - 1], b = line[i]
            return a.y + (b.y - a.y) * (x - a.x) / max(b.x - a.x, 1e-3)
        }
        return all.map { l in (l, ahead(l, 0)) }.filter { $0.1 < 70 }.sorted { $0.1 > $1.1 }.map { l, _ in { x in f.centre + right * x + f.face * ahead(l, x) } }
    }
    /// Mans a corps's stretch of the lines, `middle` of it and `wide`: whoever is to fight first in the foremost, with the machine guns among them; the others in those behind.
    /// Guns stay in their pits, tanks and whoever finds no room wait behind.
    func man(_ s: Staff, _ c: Int, on f: Front, middle: Float, wide: Float, now: Bool) {
        let lines = lines(f), mine = s.corps[c].units.filter { units[$0].report.men >= 1 }
        func width(_ i: Int) -> Float { var u = units[i]; u.shape = u.drill.knows(.line) ? .line : .loose; return 2 * u.extent.y + 3 }
        var foot = mine.filter { units[$0].arm == .foot }
        let light = mine.filter { units[$0].arm == .rifles || units[$0].arm == .rangers && !now }
        var rows: [[Int]] = []
        while !foot.isEmpty || rows.isEmpty {
            // Half the machine guns in front, a quarter in the second line, a quarter in the third.
            var row = light.enumerated().filter { [0, 1, 0, 2][$0.0 % 4] == rows.count }.map { $0.1 }, left = wide - row.reduce(0) { $0 + width($1) }
            while let i = foot.first, left > width(i) * 0.6 || row.isEmpty { row.append(i); left -= width(i); foot.removeFirst() }
            rows.append(row)
        }
        let rest = light.filter { i in !rows.contains { $0.contains(i) } }
        if !rest.isEmpty { rows[rows.count - 1] += rest }
        if case let tanks = mine.filter({ units[$0].arm == .horse }), !tanks.isEmpty { if s.corps[c].horse { rows = [tanks] } else { rows.append(tanks) } }
        for (r, row) in rows.enumerated() where !row.isEmpty {
            // Machine guns spread among the companies, and each keeps the side it is on.
            let mixed = now ? row.enumerated().sorted { a, b in let x = simd_fract(Float(a.0) * 0.618), y = simd_fract(Float(b.0) * 0.618); return x < y }.map { $0.1 } : row.sorted { simd_dot(units[$0].report.at, f.right) < simd_dot(units[$1].report.at, f.right) }
            let all = mixed.reduce(0) { $0 + width($1) }, spare = max(wide - all, 0) / Float(mixed.count)
            let line: (Float) -> SIMD2<Float> = r < lines.count && !(s.corps[c].horse) ? lines[r] : { x in (lines.last?(x) ?? f.centre + f.right * x) - f.face * Float(34 * (r - lines.count + 1) + (s.corps[c].horse ? 40 : 0)) }
            var x = middle - max(wide, all) / 2
            for i in mixed {
                let w = width(i) + spare, p = line(x + w / 2)
                units[i].shape = units[i].drill.knows(.line) ? .line : .loose
                // A line stands in its trench with as many behind its middle as before it.
                station(i, p + f.face * units[i].extent.x / 2, f.face, now: now)
                units[i].berth = SIMD2(x + w / 2 - middle, simd_dot(f.centre - p, f.face))
                x += w
            }
        }
    }
    /// The night before: every sector of the front has its corps in the three lines, the others lie behind the last of them, and the guns stand in their pits.
    func digIn(_ s: Staff) {
        let camp = field.camps[s.side], right = SIMD2(-camp.face.y, camp.face.x)
        s.mood = SIMD2(dice.uniform(-1, 1), dice.uniform(-1, 1))
        s.rockets = .infinity
        func across(_ c: Int) -> Float { berth(s, c)?.across ?? 0 }
        let all = s.corps.indices.filter { !s.corps[$0].units.isEmpty }, front = all.filter { !s.corps[$0].deep && !s.corps[$0].horse }.sorted { across($0) < across($1) }, wide = camp.width / Float(max(front.count, 1))
        for (k, c) in front.enumerated() {
            let x = (Float(k) + 0.5) * wide - camp.width / 2, f = Front(centre: camp.at + camp.face * (camp.depth / 2 - 20) + right * x, face: camp.face, width: wide, offsets: [0])
            set(s, c, f, wide)
        }
        let deep = all.filter { !front.contains($0) }
        for c in deep {
            let x = across(c) * camp.width / 2, f = Front(centre: camp.at - camp.face * (camp.depth / 2 + (s.corps[c].horse ? 70 : 20)) + right * x, face: camp.face, width: 300, offsets: [0])
            set(s, c, f, 300)
        }
        // The batteries, each to a row of pits.
        let pits = field.works.filter { $0.kind == .pit && $0.side == s.side && $0.width > 11 }.map { ($0.a + $0.b) / 2 }, guns = units.indices.filter { units[$0].side == s.side && units[$0].arm == .guns }
        for (k, i) in guns.enumerated() where pits.count >= 5 {
            let b = k % (pits.count / 5), row = pits[(b * 5)..<(b * 5 + 5)], at = row.reduce(.zero, +) / 5 - camp.face * Float(k / (pits.count / 5)) * 26
            station(i, at + camp.face * units[i].extent.x / 2, camp.face, now: true)
        }
        // Storm troops in the saps and the foremost trench.
        for i in units.indices where units[i].side == s.side && units[i].arm == .rangers {
            let c = units[i].corps < s.corps.count ? units[i].corps : 0, k = front.firstIndex(of: c), x = k.map { (Float($0) + dice.uniform()) * wide - camp.width / 2 } ?? across(c) * camp.width / 2 + dice.uniform(-80, 80)
            let trace = field.setting!.trace[s.side][0], p = trace.min { abs(simd_dot($0 - camp.at, right) - x) < abs(simd_dot($1 - camp.at, right) - x) }!
            station(i, p + camp.face * 6, camp.face, now: true)
            units[i].berth = SIMD2(simd_dot(p - s.corps[c].standard, right), 0)
        }
        gather(s)
        s.whole = s.strength
        for c in s.corps.indices { s.corps[c].whole = max(s.corps[c].strength, 0.1) }
    }
    private func set(_ s: Staff, _ c: Int, _ f: Front, _ wide: Float) {
        (s.corps[c].objective, s.corps[c].face, s.corps[c].standard, s.corps[c].heading, s.corps[c].wide) = (f.centre, f.face, f.centre, f.face, wide)
        man(s, c, on: f, middle: 0, wide: wide, now: true)
        router.distances(to: f.centre, into: s.far[c])
        s.corps[c].sent = true
    }

    /// Who takes over a stretch of the line goes straight to his place in it.
    func relieve(_ s: Staff, _ c: Int) {
        (s.corps[c].standard, s.corps[c].there) = (s.corps[c].objective, true)
        for i in s.corps[c].units { (units[i].station, units[i].front) = (units[i].post, units[i].facing) }
    }
    /// Until when a general lets what he has begun take its course: an assault needs its bombardment, and then time to tell.
    func lull(_ s: Staff) -> Float { max(s.turned + 45, s.corps.flatMap(\.legs).map { $0.wait > 0 ? $0.wait + 40 : 0 }.max() ?? 0) }

    // MARK: What a company does

    /// How far one sees, for how far one does by day: less in the last of the night.
    var seeing: Float { dugIn ? 0.35 + 0.65 * swell(17, 27, time) : 1 }

    /// By the book of trench warfare. Until the hour every unit stands in its trench and looks out. Then they climb out, line after line, and walk straight on behind their
    /// shells, each keeping its place in the line; whoever comes upon the enemy's trench goes in and clears it, and goes on once it is clear. Machine guns follow when the line is won.
    /// Whoever holds a line drives out any enemy who has got into it.
    func serve(_ s: Staff, _ c: Int, _ i: Int) {
        let u = units[i], k = s.corps[c], here = u.at
        var foe = -1, close = Float.infinity
        for g in s.known where time - g.time < 12 && units[g.unit].report.men >= 1 { let far = simd_distance(g.at, here); if far < close { close = far; foe = g.unit } }
        units[i].foe = close
        units[i].holdsFire = false
        units[i].charges = false
        let at = foe >= 0 ? s.sightings[foe].at : .zero
        func away(_ p: SIMD2<Float>) { units[i].way = simd_distance(p, here) < 5 ? [] : [p] }
        if u.arm == .guns { units[i].look = u.facing; if simd_distance(here, u.post) > 40, !u.post.x.isNaN { units[i].way = [u.post] }; return }
        guard pours(k) else {
            // In the line. An enemy who has come into it, or up to it, is met there.
            units[i].look = close < 400 ? simd_normalize(at - here + 0.01) : u.front
            if close < 75, u.arm != .rifles, simd_distance(at, u.station) < 120 { units[i].way = [at]; units[i].charges = true } else { away(u.station) }
            return
        }
        // Line after line, as far apart as they stood behind each other.
        let row = min(max(u.berth.y, 0) / 105, 6), leaves = k.legs[k.leg].wait + (u.arm == .rangers ? -1.5 : u.arm == .rifles ? 9 + 3 * row : u.arm == .horse ? 0 : 2.6 * row)
        guard time >= leaves else { away(u.station); return }
        let goal = atlas!.spots[Int(k.legs[k.leg].spot)], last = k.leg == k.legs.count - 1, on = last ? simd_normalize(goal - k.at + 0.01) : camp(s.side).face
        units[i].look = on
        units[i].shape = u.drill.knows(.line) && u.arm != .rifles ? .line : u.shape
        // An enemy ahead, near by: at him. Storm troops leave whoever is not in their way to the others.
        if u.arm != .rifles, close < (u.arm == .rangers ? 55 : 95), simd_dot(at - here, on) > -30 {
            units[i].way = [at + simd_normalize(at - here + 0.01) * 6]
            units[i].look = simd_normalize(at - here + 0.01)
            units[i].charges = close < 70
            return
        }
        if u.arm == .rifles, close < 330 { units[i].way = []; units[i].look = simd_normalize(at - here + 0.01); return }
        // Straight on, but where the ground bars the way or the end of it is near.
        let step = here + on * 90, off = simd_dot(goal - here, on)
        if last || off < 60 && !last || !passable(here, step) { units[i].way = router.way(from: here, down: s.far[c], reach: 130) } else { units[i].way = [step] }
    }
    private func camp(_ s: Int) -> Field.Camp { field.camps[s] }
    private func passable(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        guard all(b .> 8), all(b .< SIMD2<Float>(field.size) - 8) else { return false }
        return (1...6).allSatisfy { field.going[field.index(a + (b - a) * (Float($0) / 6))] > 0 }
    }

    // MARK: Who holds what

    /// Trenches and houses go to whoever is in them. A few of them are looked at in every tick, so that all are once a second.
    func occupy() {
        let every = 30, n = ticks % every
        for i in stride(from: n, to: works.count, by: every) where [.trench, .pit, .house].contains(works[i].kind) {
            let w = works[i], p = (w.a + w.b) / 2
            var there = SIMD4<Float>()
            for u in units where u.fights && u.arm != .guns {
                let near = 16 + u.report.spread
                if abs(u.report.at.x - p.x) < near, abs(u.report.at.y - p.y) < near, simd_distance_squared(u.report.at, p) < near * near { there[u.side] += u.strength }
            }
            let most = there.max()
            if most > 0.03, most > 0.75 * there.sum(), let k = (0..<4).first(where: { there[$0] == most }), k != w.side { works[i].side = k }
        }
    }

    // MARK: The guns before the assault

    /// Shells on whatever a side is about to storm: at first here and there, to find the range and cut the wire; then on the foremost trench with all they have; and once the hour has
    /// come, a wall of fire that goes on ahead of the men. Some fall elsewhere, so that nobody can tell where the blow will come.
    func barrage(_ s: Staff, _ dt: Float) {
        let camp = field.camps[s.side], right = SIMD2(-camp.face.y, camp.face.x)
        guard let atlas else { return }
        var goals: [(at: SIMD2<Float>, wait: Float)] = [], false_: [SIMD2<Float>] = []
        for k in s.corps where !k.units.isEmpty {
            if let l = k.ahead.first(where: { $0.kind == .strike }), l.wait > 0, time < l.wait + 14 { goals.append((atlas.spots[Int(l.spot)], l.wait)) }
            if let l = k.ahead.first(where: { $0.kind == .feint }) { false_.append(atlas.spots[Int(l.spot)]) }
        }
        guard !goals.isEmpty else { return }
        let guns = units.indices.filter { units[$0].side == s.side && units[$0].arm == .guns && units[$0].report.men >= 1 && units[$0].report.engaged < 0.05 }
        guard !guns.isEmpty, let foe = field.setting?.trace.indices.first(where: { $0 != s.side }) else { return }
        let hour = goals.map(\.wait).min()!, left = hour - time
        // Shells a second from each gun.
        let rate: Float = left > 14 ? 0.05 : left > 0 ? 0.30 : 0.26
        var due = guns.reduce(Float(0)) { $0 + units[$1].report.men } * rate * dt
        while due > 0 {
            defer { due -= 1 }
            guard due >= 1 || dice.uniform() < due else { break }
            let stray = dice.uniform(), g = stray < 0.8 || left < 0 ? goals[dice.below(goals.count)].at : false_.isEmpty ? camp.at + right * dice.uniform(-0.5, 0.5) * camp.width : false_[dice.below(false_.count)]
            let x = simd_dot(g - camp.at, right) + dice.uniform(-150, 150), deep = left > 0 ? (dice.uniform() < 0.2 ? 1 : 0) : 0
            let line = field.setting!.trace[foe][deep], p = line.min { abs(simd_dot($0 - camp.at, right) - x) < abs(simd_dot($1 - camp.at, right) - x) }!
            // Before the hour on the wire and the trench; after it, on and on into their lines, at the pace of the men.
            let on = left > 14 ? dice.uniform(-60, 30) : left > 0 ? dice.normal() * 13 : -120 - left * 21 + dice.uniform(-16, 22)
            let to = simd_clamp(p + camp.face * on + right * dice.normal() * 5, SIMD2(6, 6), SIMD2<Float>(field.size) - 6), i = guns[dice.below(guns.count)], from = units[i].report.at + right * dice.uniform(-50, 50)
            strikes.append(Strike(from: from, to: to, delay: simd_distance(from, to) / 900, size: dice.uniform(7, 12), side: s.side, kind: .shell))
        }
    }
}

extension Council {
    /// What there is to think of in trenches: where to strike, after how long a bombardment, and what to do elsewhere meanwhile. There is no way round.
    func ideas(dugIn foe: Int, _ k: Int, _ dice: inout Dice) -> [Idea] {
        var out: [Idea] = []
        for main in 0..<k {
            let far = main < k / 2 ? k - 1 : 0
            out.append(Idea(kind: .through, foe: foe, main: main, hour: 26, feint: far))
            out.append(Idea(kind: .feint, foe: foe, main: main, hour: 34, feint: far))
            out.append(Idea(kind: .counter, foe: foe, main: main, hour: 30, feint: main))
            if k > 1 { out.append(Idea(kind: .oblique, foe: foe, main: main, hour: 28, feint: far)) }
        }
        if k > 1 { out.append(Idea(kind: .pincers, foe: foe, main: 0, hour: 30, feint: k / 2)) }
        out.append(Idea(kind: .storm, foe: foe, main: dice.below(k), hour: 32, feint: 0))
        return out
    }
    /// What each corps is to do in trenches. Nobody leaves them before the hour, and until then the guns prepare the way: where no blow is to fall, the line holds.
    func orders(dugIn idea: Idea, _ side: Int, _ all: [Counter], now: Float) -> [[Leg]] {
        let mine = all.filter { $0.side == side && $0.strength > 0 }, ways = atlas.approaches(of: side, to: idea.foe), foe = idea.foe
        var legs = [[Leg]](repeating: [], count: (all.filter { $0.side == side }.map(\.corps).max() ?? -1) + 1)
        guard !ways.isEmpty else { return legs }
        let seat = atlas.spots[side], to = simd_normalize(atlas.spots[foe] - seat + SIMD2(1e-3, 0)), right = SIMD2(-to.y, to.x), k = ways.count, main = min(idea.main, k - 1), hour = now + idea.hour
        func across(_ c: Counter) -> Float { simd_dot(c.at - seat, right) }
        func leg(_ spot: Int, _ kind: Scheme.Kind, _ wait: Float = 0) -> Leg { Leg(spot: Int32(spot), kind: kind, wait: wait) }
        func press(_ w: Int, _ wait: Float, then: [Leg] = []) -> [Leg] { [leg(ways[w].gate, .strike, wait), leg(ways[w].beyond, .strike, wait)] + then + [leg(foe, .strike)] }
        func hold(_ w: Int) -> [Leg] { [leg(ways[w].near, .hold)] }
        var free = mine.filter { !$0.horse && !$0.show }.sorted { across($0) < across($1) }, line: [Int: Counter] = [:]
        for w in ways.indices.sorted(by: { abs($0 * 2 - k + 1) < abs($1 * 2 - k + 1) }) where !free.isEmpty {
            line[w] = free.remove(at: free.indices.min { abs(across(free[$0]) - ways[w].across) < abs(across(free[$1]) - ways[w].across) }!)
        }
        let horse = mine.filter(\.horse), turn = main < k / 2 ? min(main + 1, k - 1) : max(main - 1, 0)
        for w in ways.indices {
            guard let c = line[w] else { continue }
            switch idea.kind {
            case .storm: legs[c.corps] = press(w, hour)
            case .pincers: legs[c.corps] = k > 1 && (w == 0 || w == k - 1) ? press(w, hour, then: k > 2 ? [leg(ways[k / 2].beyond, .strike)] : []) : hold(w)
            case .oblique, .hook: legs[c.corps] = w == main ? press(w, hour, then: k > 1 ? [leg(ways[turn].beyond, .strike)] : []) : w == turn ? press(w, hour + 9) : hold(w)
            case .through, .feint: legs[c.corps] = w == main ? press(w, hour) : hold(w)
            case .counter: legs[c.corps] = hold(w) + (w == main ? press(w, hour + 22) : [])
            }
        }
        for (n, c) in (free + horse).enumerated() {
            let w = idea.kind == .pincers && n % 2 == 1 ? k - 1 : idea.kind == .pincers ? 0 : main, late: Float = c.horse ? 1 : 8
            legs[c.corps] = idea.kind == .counter ? [leg(ways[w].near, .reserve)] + press(w, hour + 22 + late) : press(w, hour + late)
        }
        for c in mine where c.show { legs[c.corps] = [leg(ways[min(idea.feint, k - 1)].gate, .feint), leg(ways[min(idea.feint, k - 1)].near, .feint)] }
        return legs
    }
}

extension Command {
    /// How each corps of a side fares, for the workbench: what it has been told, how strong it still is and how far its foremost units have come towards the enemy's seat.
    package func corps(of side: Int) -> [String] {
        let s = staffs[side], camp = field.camps[side]
        return s.corps.indices.filter { !s.corps[$0].units.isEmpty }.map { c in
            let k = s.corps[c], mine = k.units.filter { units[$0].report.men >= 1 }, on = mine.map { simd_dot(units[$0].report.at - camp.at, camp.face) }.sorted()
            let told = k.legs.enumerated().map { ($0.0 == k.leg ? ">" : "") + "\($0.1.kind)@\($0.1.spot)" + ($0.1.wait > 0 ? "+\(Int($0.1.wait))" : "") }.joined(separator: " ")
            let shapes = Dictionary(grouping: mine, by: { "\(units[$0].arm)" }).mapValues(\.count).sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")
            return "\(c)\(k.horse ? "h" : "")\(k.deep ? "d" : "") \(told)  strength \((k.strength * 10).rounded() / 10) of \((k.whole * 10).rounded() / 10)  from \(Int(on.first ?? 0)) by \(Int(on.isEmpty ? 0 : on[on.count / 2])) to \(Int(on.last ?? 0))  charging \(mine.filter { units[$0].charges }.count)  still \(mine.filter { units[$0].way.isEmpty }.count)  \(shapes)"
        }
    }
}
