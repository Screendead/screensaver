import Foundation
import simd

/// How war is waged from trenches, and in streets.
extension Command {
    /// Whether both sides have dug themselves in, in lines one behind the other.
    var dugIn: Bool { field.setting?.trace.isEmpty == false }
    /// Whether they fight in a city.
    var streets: Bool { field.setting?.trace.isEmpty == true }

    /// Whether a unit has left its trench or its house for the assault: whoever looks on should see it.
    package func over(_ i: Int) -> Bool {
        let u = units[i]
        return field.setting != nil && !u.way.isEmpty && u.corps < staffs[u.side].corps.count && pours(staffs[u.side].corps[u.corps])
    }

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
        for (n, c) in deep.enumerated() {
            // Side by side behind the place where they are to go in.
            let foot = deep.filter { !s.corps[$0].horse }.count > 1 && !s.corps[c].horse, x = min(max(across(c) * camp.width / 2 + (foot ? (n % 2 == 0 ? -235 : 235) : 0), 230 - camp.width / 2), camp.width / 2 - 230), f = Front(centre: camp.at - camp.face * (camp.depth / 2 + (s.corps[c].horse ? 70 : 20)) + right * x, face: camp.face, width: 460, offsets: [0])
            set(s, c, f, 460)
        }
        // The batteries, each to a row of pits; what cannot reach that far behind the second trench; whoever has none, beside them.
        let pits = field.works.filter { $0.kind == .pit && $0.side == s.side && $0.width > 11 }.map { ($0.a + $0.b) / 2 }, guns = units.indices.filter { units[$0].side == s.side && units[$0].arm == .guns }
        let great = guns.filter { units[$0].drill.range > 1000 || pits.isEmpty }, small = guns.filter { !great.contains($0) }, rows = pits.count / Setting.battery
        for (k, i) in great.enumerated() where rows > 0 {
            let row = pits[((k % rows) * Setting.battery)..<((k % rows + 1) * Setting.battery)], at = row.reduce(.zero, +) / Float(Setting.battery) - camp.face * Float(k / rows) * 30
            station(i, at + camp.face * units[i].extent.x / 2, simd_normalize(SIMD2(row.first!.y - row.last!.y, row.last!.x - row.first!.x)) * (simd_dot(SIMD2(row.first!.y - row.last!.y, row.last!.x - row.first!.x), camp.face) < 0 ? -1 : 1), now: true)
        }
        for (k, i) in small.enumerated() {
            let x = ((Float(k) + 0.5) / Float(small.count) - 0.5) * camp.width * 0.92, trace = field.setting!.trace[s.side][1], p = trace.min { abs(simd_dot($0 - camp.at, right) - x) < abs(simd_dot($1 - camp.at, right) - x) }!
            station(i, p - camp.face * 24, camp.face, now: true)
        }
        // Storm troops in the saps and the foremost trench.
        for i in units.indices where units[i].side == s.side && units[i].arm == .rangers {
            let c = units[i].corps < s.corps.count ? units[i].corps : 0, k = front.firstIndex(of: c), x = k.map { (Float($0) + dice.uniform()) * wide - camp.width / 2 } ?? across(c) * camp.width / 2 + dice.uniform(-80, 80)
            let trace = field.setting!.trace[s.side][0], p = trace.min { abs(simd_dot($0 - camp.at, right) - x) < abs(simd_dot($1 - camp.at, right) - x) }!
            station(i, p + camp.face * 6, camp.face, now: true)
            units[i].berth = SIMD2(simd_dot(p - s.corps[c].standard, right), 0)
        }
        // Wire cutters behind the front trench, each to a stretch where men are to go over.
        for i in units.indices where units[i].side == s.side && units[i].arm == .raiders { station(i, field.setting!.trace[s.side][0].randomElement(&dice) - camp.face * 12, camp.face, now: true) }
        // Under the enemy's foremost trench, where the blow is to fall, sappers have laid a mine.
        if era == .greatWar, let l = s.corps.compactMap({ k in k.legs.first { $0.kind == .strike && $0.wait > 0 } }).min(by: { $0.wait < $1.wait }), let atlas, let foe = field.setting!.trace.indices.first(where: { $0 != s.side }) {
            let at = atlas.spots[Int(l.spot)]
            s.mines = [Mine(at: field.setting!.trace[foe][0].min { simd_distance_squared($0, at) < simd_distance_squared($1, at) }!)]
        }
        gather(s)
        s.whole = s.strength
        for c in s.corps.indices { s.corps[c].whole = max(s.corps[c].strength, 0.1) }
    }
    /// The hour of a side's first assault, in seconds; nil if it means to make none.
    func hour(_ s: Staff) -> Float? { s.corps.flatMap(\.legs).filter { $0.kind == .strike && $0.wait > 0 }.map(\.wait).min() }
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
    /// Until when he does not go over his plan again: not before he has seen what came of the first assault.
    func waits(_ s: Staff) -> Bool { dugIn && time < (hour(s) ?? -20) + 16 }
    /// Until when a general lets what he has begun take its course: an assault needs its bombardment, and then time to tell.
    func lull(_ s: Staff) -> Float { max(s.turned + 45, s.corps.flatMap(\.legs).map { $0.wait > 0 ? $0.wait + 40 : 0 }.max() ?? 0) }

    // MARK: What a company does

    /// How far one sees, for how far one does by day: less in the last of the night.
    var seeing: Float { dugIn ? 0.30 + 0.70 * swell(14, 23, time) : 1 }
    /// Ticks a second whoever looks on should see just now; nil where a battle has no say in it. The last of the night goes by fast, and so do the first streets of a city.
    package var cadence: Float? { dugIn ? 8 + 26 * (1 - swell(9, 20, time)) : streets ? 8 + 10 * (1 - swell(4, 18, time)) : nil }
    /// How high the sun stands over trenches, or a city: 1 at noon, 0 on the horizon.
    package var light: Float? {
        guard field.setting != nil else { return nil }
        return dugIn ? -0.30 + 0.34 * swell(9, 21, time) + 0.62 * (1 - exp(-max(time - 17, 0) / 60)) : 0.16 + 0.6 * (1 - exp(-time / 80))
    }
    /// Galleries that sappers drive under the enemy, for whoever looks on: from where to where, how far they have come, and whose.
    package var galleries: [(from: SIMD2<Float>, to: SIMD2<Float>, part: Float, side: Int)] {
        guard dugIn else { return [] }
        return staffs.flatMap { s in s.mines.filter { !$0.spent }.map { m in
            let near = field.setting!.trace[s.side][0].min { simd_distance_squared($0, m.at) < simd_distance_squared($1, m.at) }!
            return (near, m.at, min(time / 14, 1), s.side)
        } }
    }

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
        // By night the guns are silent, but for those that find the range.
        if u.arm == .guns { (units[i].look, units[i].holdsFire) = (u.facing, seeing < 0.7); return }
        if u.arm == .raiders || u.arm == .rangers, let hour = hour(s), time < hour - 5 { return patrol(s, c, i, until: hour) }
        guard u.arm != .raiders, pours(k) else {
            // In the line. An enemy who has come into it, or up to it, is met there.
            units[i].look = close < 400 ? simd_normalize(at - here + 0.01) : u.front
            if close < 75, u.arm != .rifles, simd_distance(at, u.station) < 120 { units[i].way = [at]; units[i].charges = true } else { away(u.station) }
            return
        }
        // Line after line, as far apart as they stood behind each other. Where drones look on, vehicles go one by one.
        let row = min(max(u.berth.y, 0) / 105, 6), leaves = k.legs[k.leg].wait + (u.arm == .rangers ? -1.5 : u.arm == .rifles ? 9 + 3 * row : u.arm == .horse ? (era == .greatWar ? 0 : Float(i % 8) * 6) : 2.6 * row)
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
    /// By night a few go out through the wire: they lie and listen, and cut lanes in the enemy's where the others are to go through. Before the hour they are back.
    private func patrol(_ s: Staff, _ c: Int, _ i: Int, until hour: Float) {
        let u = units[i], camp = field.camps[s.side], out = Float((i * 37) % 11) * 0.5
        units[i].holdsFire = true
        units[i].look = camp.face
        guard time > 2 + out, time < hour - 9, let foe = field.setting!.trace.indices.first(where: { $0 != s.side }) else { units[i].way = simd_distance(u.station, u.at) < 5 ? [] : [u.station]; return }
        // Straight across from where he stands, a little to one side each time.
        let right = camp.along, x = simd_dot(u.station - camp.at, right) + 26 * sin(time * 0.4 + Float(i)), across = field.setting!.trace[foe][0].min { abs(simd_dot($0 - camp.at, right) - x) < abs(simd_dot($1 - camp.at, right) - x) }!
        units[i].way = [across - camp.face * (u.arm == .raiders ? 44 : 110)]
        guard u.arm == .raiders else { return }
        for w in works.indices where works[w].kind == .wire && works[w].side != s.side && works[w].off(u.report.at) < 16 { labour(on: w, by: -0.14) }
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
        let guns = units.indices.filter { units[$0].side == s.side && units[$0].arm == .guns && units[$0].drill.range > 1000 && units[$0].report.men >= 1 && units[$0].report.engaged < 0.05 }
        guard !guns.isEmpty, let foe = field.setting?.trace.indices.first(where: { $0 != s.side }) else { return }
        let hour = goals.map(\.wait).min()!, left = hour - time
        // The mine goes up as the whistles go.
        for k in s.mines.indices where !s.mines[k].spent && left <= 0.4 { s.mines[k].spent = true; strikes.append(Strike(from: s.mines[k].at, to: s.mines[k].at, delay: 0.1, size: 52, side: s.side, kind: .mine)) }
        if era == .greatWar { gas(s, goals.min { $0.wait < $1.wait }!.at, left, dt) }
        // Shells a second from each gun.
        let rate: Float = left > 14 ? 0.05 : left > 0 ? 0.95 : 0.7
        var due = guns.reduce(Float(0)) { $0 + units[$1].report.men } * rate * dt
        while due > 0 {
            defer { due -= 1 }
            guard due >= 1 || dice.uniform() < due else { break }
            let stray = dice.uniform(), g = stray < 0.8 || left < 0 ? goals[dice.below(goals.count)].at : false_.isEmpty ? camp.at + right * dice.uniform(-0.5, 0.5) * camp.width : false_[dice.below(false_.count)]
            let x = simd_dot(g - camp.at, right) + dice.uniform(-150, 150), deep = left > 0 ? (dice.uniform() < 0.2 ? 1 : 0) : 0
            let line = field.setting!.trace[foe][deep], p = line.min { abs(simd_dot($0 - camp.at, right) - x) < abs(simd_dot($1 - camp.at, right) - x) }!
            // Before the hour on the wire and the trench; after it, on and on into their lines, at the pace of the men.
            let on = left > 14 ? dice.uniform(-60, 30) : left > 0 ? dice.normal() * 13 : -100 - left * 13 + dice.uniform(-16, 22)
            let to = simd_clamp(p + camp.face * on + right * dice.normal() * 5, SIMD2(6, 6), SIMD2<Float>(field.size) - 6), i = guns[dice.below(guns.count)], from = units[i].report.at + right * dice.uniform(-50, 50)
            strikes.append(Strike(from: from, to: to, delay: simd_distance(from, to) / 900, size: dice.uniform(5, 9), side: s.side, kind: .shell))
        }
    }
}

/// Gas let out of cylinders: it goes with the wind, spreads and thins. It asks nobody whose he is.
package struct Cloud: Codable { package var at: SIMD2<Float>, wide: Float, born: Float
    /// How thick it still is, 0 to 1.
    package func thick(at time: Float) -> Float { let x = (time - born) / Cloud.lasts; return max(min((time - born) / 1.5, 1) * (1 - x), 0) }
    static let lasts: Float = 22
}
extension Command {
    /// If the wind stands towards the enemy, gas goes over before the men do, from their own foremost trench where the blow is to fall.
    private func gas(_ s: Staff, _ at: SIMD2<Float>, _ left: Float, _ dt: Float) {
        let camp = field.camps[s.side]
        guard left <= 11, left + dt > 11, simd_dot(field.wind, camp.face) > 0.35, s.moment != 1 else { return }
        s.moment = 1
        let x = simd_dot(at - camp.at, camp.along)
        for p in field.setting!.trace[s.side][0] where abs(simd_dot(p - camp.at, camp.along) - x) < 150 && Int(p.y / 8) % 4 == 0 { clouds.append(Cloud(at: p + camp.face * 14, wide: 20, born: time)) }
    }
    func drift(_ dt: Float) {
        for i in clouds.indices { clouds[i].at += field.wind * 17 * dt; clouds[i].wide += 1.5 * dt }
        clouds.removeAll { time - $0.born > Cloud.lasts }
    }
}

extension Field {
    /// Where whatever drives can go in a city: not where nobody can, nor where there was a house before the battle, whatever has become of it since.
    package var driven: [Bool] {
        var open = (bare.isEmpty ? going : bare).map { $0 > 0 }
        for b in setting?.buildings ?? [] {
            let r = simd_length(b.half) + 2, low = simd_max((b.at - r) / 2, .zero), high = simd_min((b.at + r) / 2, SIMD2<Float>(grid &- 1)), across = SIMD2(-b.way.y, b.way.x)
            guard low.x <= high.x, low.y <= high.y else { continue }
            for y in Int(low.y)...Int(high.y) { for x in Int(low.x)...Int(high.x) {
                let o = (SIMD2(Float(x), Float(y)) + 0.5) * 2 - b.at
                if abs(simd_dot(o, b.way)) <= b.half.x, abs(simd_dot(o, across)) <= b.half.y { open[y * grid.x + x] = false }
            } }
        }
        return open
    }
    /// Whether no house stands between two places, but for the one that either is in.
    package func unwalled(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        guard !built.isEmpty else { return true }
        let far = simd_distance(a, b), way = (b - a) / max(far, 0.01)
        var x: Float = 16
        while x < far - 16 { if built[index(a + way * x)].x > 140 { return false }; x += 7 }
        return true
    }
}

// MARK: In streets
extension Command {
    /// Before it begins: every squad in a house, and whatever drives in a street, nose to tail.
    func billet(_ s: Staff) {
        guard let atlas, let ways = atlas.streets, let foe = staffs.first(where: { $0.side != s.side })?.side else { return }
        var taken: [SIMD2<Float>] = []
        for i in units.indices where units[i].side == s.side {
            let u = units[i]
            if u.arm == .horse {
                let far = atlas.byStreet[foe], long = 0.5 * Float(u.men) * u.drill.gap
                let free = ways.stand.filter { p in p.x >= 0 && !taken.contains { simd_distance_squared($0, p) < (long + 26) * (long + 26) } }
                guard let p = free.min(by: { simd_distance_squared($0, u.at) < simd_distance_squared($1, u.at) }), let next = ways.down(from: p, far, reach: 40).last else { continue }
                taken.append(p)
                units[i].shape = .column
                station(i, p, simd_normalize(next - p + 1e-3), now: true)
            } else if u.arm != .guns { station(i, house(near: u.at, for: i, s), field.camps[s.side].face, now: true) }
        }
        gather(s)
    }
    /// From house to house. A squad goes to the next house on its way while others cover it, and from there looks for the next; one that sees an enemy close by goes in after him;
    /// one that is fired on stays behind its walls and fires back. Machine guns and missiles take a window and keep the street; whatever drives keeps to the streets, and behind those
    /// who go on foot.
    func prowl(_ s: Staff, _ c: Int, _ i: Int) {
        let u = units[i], k = c < s.corps.count ? s.corps[c] : s.corps[0], here = u.report.at
        var foe = -1, close = Float.infinity, beside: Float = .infinity
        for g in s.known where time - g.time < 6 && units[g.unit].report.men >= 1 { let far = simd_distance(g.at, here); if far < close { close = far; foe = g.unit } }
        for f in s.own where f.unit != i && units[f.unit].arm == .foot { beside = min(beside, simd_distance_squared(f.at, here)) }
        let at = foe >= 0 ? s.sightings[foe].at : .zero, to = foe >= 0 ? simd_normalize(at - here + 0.01) : u.front, pouring = pours(k), rides = u.arm == .horse
        (units[i].foe, units[i].holdsFire, units[i].charges) = (.infinity, false, false)
        units[i].look = close < 700 ? to : u.front
        units[i].shape = rides ? .column : u.drill.knows(.loose) ? .loose : u.drill.knows(.line) ? .line : u.shape
        guard u.arm != .guns || u.drill.range < 1000 else { units[i].way = simd_distance(u.at, u.station) > 20 ? [u.station] : []; return }
        // He has come where he was going, or it is time to look round again.
        let there = u.way.isEmpty, spot = Int(k.legs.isEmpty ? Int32(s.side) : k.legs[k.leg].spot)
        if rides {
            // No further ahead of the foot than a street's width when the enemy is near; and those who have him before their gun stand and fire.
            let sees = u.target != nil && close < u.drill.range * 0.8
            guard !sees, pouring || !there, close > 330 || beside < 130 * 130 else { units[i].way = []; return }
            guard let ways = atlas?.streets, let far = atlas?.byStreet[spot], pouring || simd_distance(u.at, u.station) > 60 else { units[i].way = []; return }
            units[i].way = ways.down(from: u.at, far, reach: 190)
            // Nose to tail: whoever comes up behind others of his own waits for them.
            if let next = units[i].way.first, s.own.contains(where: { f in f.unit != i && units[f.unit].arm == .horse && simd_distance_squared(f.at, here) < 62 * 62 && simd_dot(f.at - here, next - here) > 0.5 * simd_distance(f.at, here) * simd_distance(next, here) && far[ways.footing(f.at)] < far[ways.footing(here)] - 8 }) { units[i].way = [] }
            if let next = units[i].way.first { units[i].look = close < 500 ? to : simd_normalize(next - u.at + 0.01) }
            return
        }
        // Into the house next door, if they are in it.
        if close < 58, u.arm != .rifles, u.report.nerve > 0.45 { units[i].way = [at]; units[i].charges = true; return }
        guard there || simd_distance(u.at, here) > 60 else { return }
        if !pouring {
            units[i].way = simd_distance(u.at, house(near: u.station, for: i, s)) > 9 ? [house(near: u.station, for: i, s)] : []
            return
        }
        // Half of them move while the others cover them; and nobody moves whom the enemy has well in sight, unless he is close enough to be stormed.
        let turn = close > 420 || (Int(time / 2.6) + i) % 2 == 0, pinned = u.target != nil && (u.report.nerve < 0.7 || u.arm == .rifles)
        // Where there is no wall to stand behind nobody stops.
        guard field.bared(here) > 0.8 || turn && (!pinned || (i * 7 + Int(time / 5)) % 4 == 0) else { return }
        let route = router.way(from: here, down: s.far[c], reach: close < 300 ? 60 : 120)
        guard let next = route.last else { return }
        units[i].way = [house(near: next, for: i, s)]
    }
    /// The best house within reach of a place for a squad to go to: near, still standing, and not full; or the place itself.
    private func house(near p: SIMD2<Float>, for i: Int, _ s: Staff) -> SIMD2<Float> {
        let set = field.setting!
        var best: Float = 74, at = p
        for (n, b) in set.buildings.enumerated() where abs(b.at.x - p.x) < 80 && abs(b.at.y - p.y) < 80 {
            var cost = simd_distance(b.at, p) + (works[set.first + n].stands < 0.4 ? 22 : 0)
            for f in s.own where f.unit != i && simd_distance_squared(units[f.unit].way.last ?? units[f.unit].at, b.at) < 18 * 18 { cost += 26 }
            if cost < best { (best, at) = (cost, b.at) }
        }
        return at
    }
}
extension Ways {
    /// The next few places from `p` down a map of distances.
    func down(from p: SIMD2<Float>, _ far: UnsafePointer<Float>, reach: Float) -> Route {
        var q = footing(p), route = Route(), gone: Float = 0, at = p
        while gone < reach, far[q] > 0, case let next = onward(q, far), next != q { q = next; gone += simd_distance(at, stand[q]); at = stand[q]; route.append(at) }
        return route
    }
}

extension Council {
    /// What there is to think of in trenches: where to strike, after how long a bombardment, and what to do elsewhere meanwhile. There is no way round.
    func ideas(dugIn foe: Int, _ k: Int, _ dice: inout Dice) -> [Idea] {
        var out: [Idea] = []
        for main in 0..<k {
            let far = main < k / 2 ? k - 1 : 0
            out.append(Idea(kind: .through, foe: foe, main: main, hour: 23, feint: far))
            out.append(Idea(kind: .feint, foe: foe, main: main, hour: 28, feint: far))
            out.append(Idea(kind: .counter, foe: foe, main: main, hour: 20, feint: main))
            if k > 1 { out.append(Idea(kind: .oblique, foe: foe, main: main, hour: 25, feint: far)) }
        }
        if k > 1 { out.append(Idea(kind: .pincers, foe: foe, main: 0, hour: 26, feint: k / 2)) }
        out.append(Idea(kind: .storm, foe: foe, main: dice.below(k), hour: 27, feint: 0))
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
            case .counter: legs[c.corps] = hold(w) + (w == main ? press(w, hour + 14) : [])
            }
        }
        for (n, c) in (free + horse).enumerated() {
            let w = idea.kind == .pincers && n % 2 == 1 ? k - 1 : idea.kind == .pincers ? 0 : main, late: Float = c.horse ? 1 : 8
            legs[c.corps] = idea.kind == .counter ? [leg(ways[w].near, .reserve)] + press(w, hour + 14 + late) : press(w, hour + late)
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
