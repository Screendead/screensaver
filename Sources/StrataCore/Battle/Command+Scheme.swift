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
    /// A road as a general draws it for his army: from its beginning to its end with one bend, through the place where it goes furthest out of the straight.
    private func bend(_ way: [SIMD2<Float>]) -> [SIMD2<Float>] {
        guard way.count > 2, let a = way.first, let b = way.last, simd_distance(a, b) > 1 else { return way }
        let d = simd_normalize(b - a), n = SIMD2(-d.y, d.x), m = way.max { abs(simd_dot($0 - a, n)) < abs(simd_dot($1 - a, n)) }!
        let c = abs(simd_dot(m - a, n)) < 0.08 * simd_distance(a, b) ? (a + b) / 2 : 2 * m - (a + b) / 2, steps = max(Int(long(way) / 16), 2)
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
        // While a side's orders are still on their way half of it does one thing and half another, and that is nobody's plan.
        for s in staffs where !beaten[s.side] && (time >= 0 || eve?.ordered(s.side) ?? true) && !s.corps.contains(where: { $0.mail.contains { $0.legs != nil && !$0.lost && ticks < $0.comes } }) {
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

    private func bodies(_ s: Staff, _ was: Scheme) -> [Scheme.Body] {
        guard let atlas else { return [] }
        // Whoever is to attack, or go round, now or when the hour strikes: together, if they have the same road before them.
        struct Band { var kind: Scheme.Kind, spots: [Int32], corps: [Int], weight: Float, lead: Float }
        var bands: [Band] = []
        for c in s.corps.indices.sorted(by: { s.corps[$0].strength > s.corps[$1].strength }) {
            let k = s.corps[c]
            guard !k.phantom, k.strength > 0.3, let last = k.legs.last, last.kind == .strike || last.kind == .flank else { continue }
            let kind: Scheme.Kind = k.legs.contains { $0.kind == .flank } ? .flank : .strike
            // Where armies are led as armies are, the arrow of whoever goes round ends where his blow falls, not at the far end of all he may do after it.
            let ahead = k.ahead.filter { $0.kind == .strike || $0.kind == .flank }, upTo = mortal && kind == .flank ? (ahead.lastIndex { $0.kind == .flank } ?? -1) + 2 : ahead.count
            let spots = road(atlas, from: k.at, by: ahead.prefix(upTo).map(\.spot)).spots
            if let b = bands.firstIndex(where: { $0.kind == kind && oneRoad($0.spots, spots) }) { bands[b].corps.append(c); bands[b].weight += k.strength }
            else { bands.append(Band(kind: kind, spots: spots, corps: [c], weight: k.strength, lead: k.strength)) }
        }
        let greats = was.bodies.filter(\.great)
        // Where armies are led as armies are, an arrow belongs to the troops it was drawn for: others on the same road have one of their own.
        func before(_ b: Band) -> Scheme.Body? { greats.first { old in old.kind == b.kind && (oneRoad(old.spots, b.spots) || old.spots.suffix(b.spots.count) == b.spots[...]) && (!mortal || b.corps.contains(where: old.corps.contains)) } }
        // Where the plan is to go round, that is the plan, however many others keep the enemy busy; and what was the plan stays it until something else is clearly more.
        let round = s.idea?.kind == .hook || s.idea?.kind == .pincers
        func rank(_ b: Band) -> Float { b.weight * (round && b.kind == .flank ? 2.5 : 1) * (before(b) != nil ? 1.4 : 1) }
        bands.sort { rank($0) > rank($1) }
        let most = bands.first.map(rank) ?? 0

        var out: [Scheme.Body] = [], done: Set<Int> = [], serial = was.serial
        for (n, b) in bands.prefix(2).enumerated() where n == 0 || rank(b) >= 0.6 * most {
            // Its tail is where those stand whom it was first drawn for, while any of them are left to go; of new ones, the strongest corps.
            let lead = mortal ? before(b).map { old in b.corps.filter(old.corps.contains) } ?? Array(b.corps.prefix(1)) : b.corps
            guard let m = mass(s.side, lead.flatMap { Array(s.corps[$0].units) }) else { continue }
            done.formUnion(b.corps)
            let (spots, road) = road(atlas, from: m.at, by: b.spots), all = mortal ? bend(road) : road, start = cut(all, 0, 110)
            guard let to = start.last, simd_distance(to, m.at) > 1 else { continue }
            let way = cut(all, front(m.at, m.units, simd_normalize(to - m.at)))
            // It has as good as arrived.
            guard long(way) > 90 else { continue }
            // Two that push on beside each other are one push.
            if let o = out.first, way.filter({ p in o.way.contains { simd_distance_squared($0, p) < 90 * 90 } }).count * 5 > way.count * 3 { continue }
            let hour = b.corps.map { c in s.corps[c].ahead.first { $0.kind == .strike || $0.kind == .flank }?.wait ?? 0 }.min()!
            var body = Scheme.Body(kind: b.kind, great: true, key: 0, way: way, weight: b.weight, sets: hour, made: time, spots: spots, corps: mortal ? lead : b.corps)
            if let old = before(b), !out.contains(where: { $0.key == old.key }) { (body.key, body.made) = (old.key, old.made) } else {
                serial += 1
                body.key = 1000 + serial
                // Others take over what the first could not carry through, and the general says so.
                if mortal, time > 1, let c = lead.first, greats.contains(where: { $0.kind == b.kind && oneRoad($0.spots, b.spots) }) { relieved(s, c) }
            }
            out.append(body)
        }
        schemes[s.side].serial = serial

        for c in s.corps.indices where !done.contains(c) {
            let k = s.corps[c], leg = k.ahead.first
            guard k.strength > 0.3 || k.phantom, let m = mass(s.side, Array(k.units)) else { continue }
            let kind = leg?.kind ?? .hold, face = simd_length(k.face) > 0.1 ? simd_normalize(k.face) : SIMD2(1, 0)
            var body = Scheme.Body(kind: kind, great: false, key: c * 8 + Int(kind.rawValue), way: [m.at], weight: k.phantom ? 3 : k.strength, sets: leg?.wait ?? 0, made: time, spots: [])
            switch kind {
            case .reserve: break
            case .hold: let at = m.at + face * front(m.at, m.units, face); body.way = [at, at + face * 24]
            default:
                let all = road(atlas, from: m.at, by: k.ahead.map(\.spot)).way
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
