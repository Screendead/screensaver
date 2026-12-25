import simd

/// The plans as whoever looks on may see them: one great arrow, or two, for what a side is after, and a small mark by each corps that has other work.
/// They follow the troops, and nothing in the battle follows from them.
extension Command {
    /// Where some of a side's units stand thickest, how strong they are there, and those units; nil if there is hardly anyone.
    private func mass(_ side: Int, _ some: [Int]) -> (at: SIMD2<Float>, strength: Float, units: [Int])? {
        let all = some.filter { units[$0].report.men >= 1 }
        guard !all.isEmpty else { return nil }
        // Those on ground another side holds count for less.
        let count = all.map { i -> Float in
            let c = simd_clamp(SIMD2<Int>(units[i].report.at / 32), .zero, sway.size &- 1), held = sway.held[c.y * sway.size.x + c.x]
            return max(units[i].strength, 0.01) * (held.max() > held[side] + 0.1 ? 0.35 : 1)
        }
        func about(_ p: SIMD2<Float>, _ reach: Float) -> [Int] { all.indices.filter { simd_distance_squared(units[all[$0]].report.at, p) < reach * reach } }
        let thick = all.map { i in about(units[i].report.at, 130).reduce(Float(0)) { $0 + count[$1] } }
        var near = about(units[all[thick.indices.max { thick[$0] < thick[$1] }!]].report.at, 200), at = SIMD2<Float>(), strength: Float = 0
        for _ in 0..<2 {
            strength = near.reduce(0) { $0 + units[all[$1]].strength }
            at = near.reduce(SIMD2<Float>()) { $0 + units[all[$1]].report.at * max(units[all[$1]].strength, 0.01) } / near.reduce(Float(0)) { $0 + max(units[all[$1]].strength, 0.01) }
            let again = about(at, 220)
            if again.isEmpty { break }
            near = again
        }
        return (at, strength, near.map { all[$0] })
    }
    /// How far in front of a place its units reach, looking along `to`: past most of them, not past the foremost.
    private func front(_ at: SIMD2<Float>, _ units: [Int], _ to: SIMD2<Float>) -> Float {
        let out = units.map { simd_dot(self.units[$0].report.at - at, to) }.sorted()
        return min(max(out[out.count * 4 / 5] + 14, 0), 170)
    }
    /// The spots still ahead of a place, on the way to the last of them, and the way there.
    func road(_ atlas: Atlas, from at: SIMD2<Float>, by spots: [Int32]) -> (spots: [Int32], way: [SIMD2<Float>]) {
        var square = field.ways.footing(at), ahead = spots, way = [at]
        while ahead.count > 1, case let on = atlas.far[Int(ahead[1])], on[square] < on[field.ways.footing(atlas.spots[Int(ahead[0])])] + 40 { ahead.removeFirst() }
        for spot in ahead {
            let next = atlas.next[Int(spot)]
            while case let q = Int(next[square]), q != square, way.count < 400 { square = q; way.append(field.ways.stand[q]) }
        }
        return (ahead, direct(way))
    }
    /// A way that does not go into a corner only to come out of it again.
    private func direct(_ way: [SIMD2<Float>]) -> [SIMD2<Float>] {
        var out: [SIMD2<Float>] = [], i = 0
        while i < way.count {
            out.append(way[i])
            let back = way.indices[(i + 1)...].prefix(34).last { $0 > i + 5 && simd_distance(way[$0], way[i]) < 5.5 * Float($0 - i) }
            i = back ?? i + 1
        }
        return out
    }
    /// A road as a general draws it for his army: from its beginning to its end with one bend, through a gate that lies about half way; or else through the place where it goes furthest out
    /// of the straight, `past`: once it has come so much of its way.
    private func bend(_ way: [SIMD2<Float>], through gate: SIMD2<Float>? = nil, past: Float = -.infinity) -> [SIMD2<Float>] {
        guard way.count > 2, let a = way.first, let b = way.last, case let far = simd_distance(a, b), far > 1 else { return way }
        let d = (b - a) / far
        func out(_ p: SIMD2<Float>) -> Float { abs(simd_dot(p - a, SIMD2(-d.y, d.x))) }
        let gate = gate.flatMap { (0.25...0.75).contains(simd_dot($0 - a, d) / far) ? $0 : nil }, m = gate ?? way.filter { simd_dot($0 - a, d) >= past * far }.max { out($0) < out($1) }!
        let c = gate == nil && out(m) < 0.08 * far ? (a + b) / 2 : 2 * m - (a + b) / 2, steps = max(Int(long(way) / 16), 2)
        return (0...steps).map { i in
            let t = Float(i) / Float(steps), p = (1 - t) * (1 - t) * a + 2 * t * (1 - t) * c + t * t * b
            return simd_clamp(p, SIMD2(8, 8), SIMD2<Float>(field.size) - 8)
        }
    }
    private func long(_ way: [SIMD2<Float>]) -> Float { zip(way, way.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } }
    /// A way without its first units, and no longer than `most`.
    private func cut(_ way: [SIMD2<Float>], _ first: Float, _ most: Float = .infinity) -> [SIMD2<Float>] {
        var out: [SIMD2<Float>] = [], gone: Float = 0
        for (a, b) in zip(way, way.dropFirst()) {
            let d = simd_distance(a, b)
            guard d > 1e-3 else { continue }
            if out.isEmpty, gone + d > first { out.append(simd_mix(a, b, SIMD2(repeating: (first - gone) / d))) }
            if !out.isEmpty {
                guard gone + d < first + most else { out.append(simd_mix(a, b, SIMD2(repeating: (first + most - gone) / d))); break }
                out.append(b)
            }
            gone += d
        }
        return out
    }
    /// Whether two lists of spots are one road, of which one may have more behind it than the other.
    func oneRoad(_ a: [Int32], _ b: [Int32]) -> Bool { a.last == b.last && (a.first.map(b.contains) ?? false || b.first.map(a.contains) ?? false) && (min(a.count, b.count) > 1 || a.count == b.count) }

    /// Draws every side's plan again from where its troops are now.
    func sketch() {
        for s in staffs where !beaten[s.side] && (time >= 0 || eve?.ordered(s.side) ?? true) {
            let was = schemes[s.side].bodies.filter(\.great).map(\.key), new = bodies(s, schemes[s.side])
            // While an army draws up it means what it meant when the plan was made, whatever way its corps happen to go.
            schemes[s.side].bodies = time < 0 && !was.isEmpty ? new.filter { !$0.great || was.contains($0.key) } : new
        }
        // Arrows that go the same way along the same road lie side by side.
        var laid: [Scheme.Body] = []
        for s in schemes.indices { for b in schemes[s].bodies.indices where schemes[s].bodies[b].great {
            let mine = schemes[s].bodies[b].way, tail = mine.suffix(24)
            for o in laid {
                let close = tail.filter { p in o.way.contains { simd_distance_squared($0, p) < 45 * 45 } }.count
                if close * 2 > tail.count, simd_dot(mine.last! - tail.first!, o.way.last! - o.way.suffix(24).first!) > 0 { schemes[s].bodies[b].lane = max(schemes[s].bodies[b].lane, o.lane + 1) }
            }
            laid.append(schemes[s].bodies[b])
        } }
    }

    /// How far along a way whoever goes there will come: to those who bar it and are not to be brushed aside, and as far again as he may push them; or all the way.
    private func reach(_ way: [SIMD2<Float>], _ side: Int, against: Float) -> Float {
        var foes = units.filter { $0.side != side && !beaten[$0.side] && !$0.phantom && $0.fights && $0.strength > 0 }, met: Float = 0, gone: Float = 0
        for (k, p) in way.enumerated() {
            if k > 0 { gone += simd_distance(way[k - 1], p) }
            foes.removeAll { u in simd_distance_squared(u.report.at, p) < 100 * 100 ? { met += u.strength; return true }() : false }
            if met > against { return max(gone + 60, 160) }
        }
        return .infinity
    }
    /// A road along these spots as it is drawn: bent where it goes through the enemy's line, or round it, whatever turns it takes behind that. `round`: whose line it goes round, if it does:
    /// then it comes at the middle of that line from behind, half way to his seat, and what it winds about its own camp is left out; and once it is round, it goes straight for him.
    func drawn(_ road: [SIMD2<Float>], _ spots: [Int32], round foe: Int?) -> [SIMD2<Float>] {
        guard let atlas, mortal || foe != nil, let first = spots.first, let end = road.last else { return road }
        let line = atlas.avenues.first { $0.has(first) }, past = line.flatMap { spots.prefix(while: $0.has).last }.map { atlas.spots[Int($0)] }
        let k = past.map { p in road.indices.min { simd_distance_squared(road[$0], p) < simd_distance_squared(road[$1], p) }! } ?? 0, out = k > 2 ? Array(road[...k]) : road
        if let foe, case let to = (end + atlas.spots[foe]) / 2 { return bend((line?.round ?? 0) != 0 ? out + [to] : [road[0], (road[0] + to) / 2, to], past: 0.25) }
        return bend(out + [end], through: line.flatMap { spots.contains(Int32($0.gate)) ? atlas.spots[$0.gate] : nil })
    }
    /// Who of those who go together is drawn as going first: of those who go round, the horse, and whoever has the shortest way; else the strongest.
    func leads(_ legs: [Leg], horse: Bool, at: SIMD2<Float>, strength: Float) -> Float {
        guard let atlas, let end = legs.last(where: { $0.kind == .flank }) else { return strength }
        return (horse ? 20000 : 10000) - min(atlas.far[Int(end.spot)][field.ways.footing(at)], 9000)
    }
    /// Those of a corps' legs that its arrow goes by. That of whoever goes round ends where his blow falls, not at the far end of all he may do after it.
    func blows(_ legs: [Leg]) -> [Int32] {
        let all = legs.filter { $0.kind == .strike || $0.kind == .flank }
        return all.prefix(all.lastIndex { $0.kind == .flank }.map { $0 + 2 } ?? all.count).map(\.spot)
    }
    /// By which side of an enemy's army a way goes round it, as one sees it on the picture; nil if it goes through it.
    private func passes(_ way: [SIMD2<Float>], _ side: Int, _ foe: Int) -> Spot? {
        let theirs = units.filter { $0.side == foe && !$0.phantom && $0.report.men >= 1 }, all = theirs.reduce(Float(0)) { $0 + $1.strength }
        guard all > 0.1, case let from = seats[side].at else { return nil }
        let m = theirs.reduce(SIMD2<Float>()) { $0 + $1.report.at * $1.strength } / all, far = max(simd_distance(from, m), 1), to = (m - from) / far, right = SIMD2(-to.y, to.x)
        // Where it is furthest out from the straight way between the two armies.
        guard let out = way.filter({ simd_dot($0 - from, to) > 0.35 * far }).map({ simd_dot($0 - m, right) }).max(by: { abs($0) < abs($1) }) else { return nil }
        guard theirs.reduce(Float(0), { $0 + (simd_dot($1.report.at - m, right) * (out < 0 ? -1 : 1) > abs(out) ? $1.strength : 0) }) < 0.2 * all else { return nil }
        let off = right * out
        return Spot(abs(off.x) > abs(off.y) ? (off.x < 0 ? "the west" : "the east") : off.y < 0 ? "the north" : "the south", "in", loose: true)
    }
    /// The way of the strongest of those who are told to go round; of those, if there are any, who are told so only now.
    private func detour(_ s: Staff, _ legs: [[Leg]], round foe: Int) -> [SIMD2<Float>]? {
        let round = s.corps.indices.filter { $0 < legs.count && !s.corps[$0].phantom && legs[$0].contains { $0.kind == .flank } }, new = round.filter { legs[$0] != bidden(s.corps[$0]) }
        guard let atlas, let c = (new.isEmpty ? round : new).max(by: { s.corps[$0].strength < s.corps[$1].strength }) else { return nil }
        let way = road(atlas, from: s.corps[c].at, by: blows(legs[c]))
        return drawn(way.way, way.spots, round: foe)
    }
    /// The side by which whoever is told to go round will be seen to go, if nobody to speak of stands in his way.
    func roundabout(_ s: Staff, _ new: Choice) -> Spot? {
        guard let i = new.idea, let way = detour(s, new.legs, round: i.foe), reach(way, s.side, against: 1) == .infinity else { return nil }
        return passes(way, s.side, i.foe)
    }
    /// A plan made in the midst of it, in a few words: named by the way that is drawn. A way round that goes through them is none.
    func title(_ new: Choice, of s: Staff) -> String {
        guard let i = new.idea else { return "" }
        guard i.kind == .hook || i.kind == .pincers, let way = detour(s, new.legs, round: i.foe) else { return title(i, of: s.side, by: new.legs) }
        let foe = sides > 2 ? houses[i.foe].name : nil
        guard let end = passes(way, s.side, i.foe) else {
            let at = part(way.min { abs(simd_distance($0, s.at) - 260) < abs(simd_distance($1, s.at) - 260) }!)
            return Word.plan(i.kind == .hook ? .through : .storm, at, end: at, show: at, foe: foe).said(era)
        }
        return i.kind == .pincers ? title(i, of: s.side, by: new.legs) : Word.plan(.hook, end, end: end, show: end, foe: foe).said(era)
    }

    private func bodies(_ s: Staff, _ was: Scheme) -> [Scheme.Body] {
        guard let atlas else { return [] }
        // By day what a corps has been told is what is drawn, from the moment it is said, though the messenger is still on his way; and whoever has given way is told nothing.
        func ahead(_ c: Int) -> [Leg] { time < 0 ? s.corps[c].ahead : bidden(s.corps[c]) }
        /// All that it has been told, with what of it is behind it.
        func told(_ c: Int) -> [Leg] { s.corps[c].mail.last { $0.legs != nil }?.legs ?? s.corps[c].legs }
        func fit(_ c: Int) -> Bool { s.corps[c].strength > 0.3 && (!mortal || fortunes[s.side].gave[c] == nil) }
        /// Whoever is sent home, which is no attack.
        func homeward(_ c: Int) -> Bool { ahead(c).last.map { Int($0.spot) == s.side && $0.kind == .strike } ?? false }
        // Whoever is to attack, or go round, now or when the hour strikes: together, if they have the same road before them, or go round the same end.
        struct Band { var kind: Scheme.Kind, spots: [Int32], round: [Int32], corps: [Int], weight: Float }
        var bands: [Band] = []
        // By night they are taken to be where they are to stand by sunrise.
        let first = s.corps.indices.map { leads(told($0), horse: s.corps[$0].horse, at: time < 0 ? s.corps[$0].standard : s.corps[$0].at, strength: s.corps[$0].strength) }
        for c in s.corps.indices.sorted(by: { first[$0] > first[$1] }) {
            let k = s.corps[c], legs = ahead(c)
            guard !k.phantom, fit(c), !homeward(c), let last = legs.last, last.kind == .strike || last.kind == .flank else { continue }
            // By day whoever lets them come has no arrow until he strikes.
            if time >= 0, let now = legs.first, now.kind == .hold || now.kind == .reserve || s.idea?.kind == .counter && now.wait > time { continue }
            let round = told(c).filter { $0.kind == .flank }.map(\.spot), kind: Scheme.Kind = round.isEmpty ? .strike : .flank
            let spots = road(atlas, from: k.at, by: blows(legs)).spots
            if let b = bands.firstIndex(where: { $0.kind == kind && (oneRoad($0.spots, spots) || $0.round.contains(where: round.contains)) }) { bands[b].corps.append(c); bands[b].weight += k.strength }
            else { bands.append(Band(kind: kind, spots: spots, round: round, corps: [c], weight: k.strength)) }
        }
        let greats = was.bodies.filter(\.great)
        // Where armies are led as armies are, an arrow belongs to the troops it was drawn for: others on the same road have one of their own.
        func before(_ b: Band) -> Scheme.Body? { greats.first { old in (old.kind == b.kind || old.kind == .strike && b.kind == .flank) && (oneRoad(old.spots, b.spots) || old.spots.suffix(b.spots.count) == b.spots[...]) && (!mortal || b.corps.contains(where: old.corps.contains)) } }
        // Whoever goes where the plan falls is the plan, however many others keep the enemy busy; and what was the plan stays it until something else is clearly more.
        let falls = s.idea.map { thrusts($0, s.side, by: s.corps.indices.map(told)).map { Int32($0.gate) } } ?? []
        func meant(_ b: Band) -> Int? { falls.firstIndex { gate in b.corps.contains { told($0).contains { $0.spot == gate } } } }
        // And whoever a general has just named is whom one looks for.
        func named(_ b: Band) -> Bool { mortal && time > 0 && was.told.map(b.corps.contains) ?? false }
        func weight(_ b: Band) -> Float { b.weight * (before(b) != nil ? 1.4 : 1) }
        func rank(_ b: Band) -> (Int, Float) { (named(b) ? 2 : meant(b) != nil ? 1 : 0, weight(b)) }
        bands.sort { rank($0) > rank($1) }
        // Beside the first there is room for one that is as much the plan, at the other end; or by day for one that is nearly as strong, and whoever goes round counts for more than he weighs.
        func beside(_ b: Band, _ first: Band) -> Bool {
            if named(first) { return false }
            if let one = meant(first), let two = meant(b) { return one != two }
            return (time >= 0 || falls.isEmpty) && weight(b) >= (first.kind == .flank && meant(first) != nil ? 1.5 : 0.6) * weight(first)
        }

        var out: [Scheme.Body] = [], done: Set<Int> = [], serial = was.serial
        for b in bands.prefix(1) + (bands.first.flatMap { first in bands.dropFirst().first { beside($0, first) } }.map { [$0] } ?? []) {
            // Its tail is where those stand whom it was first drawn for, while any of them are left to go; of new ones, those who lead.
            let led = mortal || b.kind == .flank, still = led ? before(b).map { old in b.corps.filter(old.corps.contains) } ?? [] : b.corps, lead = named(b) ? [was.told!] : still.isEmpty ? Array(b.corps.prefix(1)) : still
            guard let m = mass(s.side, lead.flatMap { Array(s.corps[$0].units) }) else { continue }
            done.formUnion(b.corps)
            let (spots, road) = road(atlas, from: m.at, by: b.spots), all = drawn(road, spots, round: b.kind == .flank ? s.idea?.foe : nil), start = cut(all, 0, 110), old = before(b)
            guard let to = start.last, simd_distance(to, m.at) > 1 else { continue }
            let hour = b.corps.map { c in ahead(c).first { $0.kind == .strike || $0.kind == .flank }?.wait ?? 0 }.min()!
            var way = cut(all, front(m.at, m.units, simd_normalize(to - m.at)))
            // Whoever is locked in the fight goes nowhere, and his arrow is no longer than his push; let go again, he goes on.
            let whole = lead.reduce(Float(0)) { $0 + s.corps[$1].strength }, busy = lead.reduce(Float(0)) { $0 + s.corps[$1].engaged * s.corps[$1].strength } / max(whole, 0.1), here = about(m.at, 260, s.side)
            let after = mortal && fortunes[s.side].pursues != nil, shut = mortal && !after && time > 0 && busy > (old?.shut == true ? 0.03 : 0.08) && here.foes > 0.25 * whole
            // Nor does whoever has hardly moved for a while, whatever holds him up: every eight seconds one sees how far he has come.
            var (post, since, slow) = (old?.post ?? m.at, max(old?.since ?? time, hour), old?.slow ?? false)
            if time >= since + 8 { (post, since, slow) = (m.at, time, simd_distance(post, m.at) < 80) }
            if shut {
                let d = simd_normalize(here.foesAt - m.at + SIMD2(1e-3, 0)), from = m.at + d * min(front(m.at, m.units, d), simd_distance(here.foesAt, m.at))
                way = (0...10).map { simd_clamp(from + d * Float($0) * 16, SIMD2(8, 8), SIMD2<Float>(field.size) - 8) }
            } else if mortal, time > 0 { way = cut(way, 0, slow && !after ? 160 : reach(way, s.side, against: 0.5 * whole)) }
            // It has as good as arrived.
            guard long(way) > 90 else { continue }
            // Two that push on beside each other are one push.
            if let o = out.first, way.filter({ p in o.way.contains { simd_distance_squared($0, p) < 90 * 90 } }).count * 5 > way.count * 3 { continue }
            let kind = old?.kind ?? (time > 0 && b.kind == .flank && s.idea.map { passes(all, s.side, $0.foe) == nil } ?? false ? .strike : b.kind)
            var body = Scheme.Body(kind: kind, great: true, key: 0, way: way, weight: b.weight, sets: hour, made: time, spots: spots, corps: led ? lead : b.corps, shut: shut, post: post, since: since, slow: slow)
            if let old, !out.contains(where: { $0.key == old.key }) { (body.key, body.made) = (old.key, old.made) } else {
                serial += 1
                body.key = 1000 + serial
                // Whoever let them come strikes back.
                if time > 1, !mute, s.idea?.kind == .counter, was.told == nil, !shut, fresh(s.side, 19, every: 30) { news(s.side, .counterstroke, at: m.at, weight: 7) }
                // Others take over what the first can carry no further, and the general says so if one sees them go.
                if mortal, time > 1, !shut, let c = lead.first, greats.contains(where: { $0.kind == b.kind && oneRoad($0.spots, b.spots) && !$0.corps.contains(where: fit) }) { relieved(s, c) }
            }
            out.append(body)
        }
        schemes[s.side].serial = serial

        for c in s.corps.indices where !done.contains(c) {
            let k = s.corps[c], leg = ahead(c).first
            guard k.phantom || fit(c) && !homeward(c), let m = mass(s.side, Array(k.units)) else { continue }
            let kind = leg?.kind ?? .hold, face = simd_length(k.face) > 0.1 ? simd_normalize(k.face) : SIMD2(1, 0)
            var body = Scheme.Body(kind: kind, great: false, key: c * 8 + Int(kind.rawValue), way: [m.at], weight: k.phantom ? 3 : k.strength, sets: leg?.wait ?? 0, made: time, spots: [])
            switch kind {
            case .reserve: break
            case .hold: let at = m.at + face * front(m.at, m.units, face); body.way = [at, at + face * 24]
            default:
                let all = road(atlas, from: m.at, by: ahead(c).map(\.spot)).way
                guard let to = cut(all, 0, 60).last, simd_distance(to, m.at) > 1 else { continue }
                body.way = cut(all, front(m.at, m.units, simd_normalize(to - m.at)), 150)
                guard long(body.way) > 40 else { continue }
            }
            if let old = was.bodies.first(where: { $0.key == body.key }) { body.made = old.made }
            out.append(body)
        }
        return out
    }
}
