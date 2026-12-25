import simd

/// What the night tells whoever looks on (Telling): who is who; and then each general's turn, in which he hears what matters most for what he will do, weighs a few plans one at
/// a time, sees each come to nothing on the staff's table or not, and takes one. Nothing of the battle follows from it.
extension Command {
    /// The onlooker's seconds at a moment of the night, all of which goes by at one pace.
    private func seen(_ at: Float) -> Float { clock + (at - time) * 30 / tempo }

    /// By each standard whose it is, and how many he has.
    func introduce() {
        for s in 0..<sides {
            let men = units.reduce(0) { $0 + ($1.side == s && !$1.phantom ? $1.men : 0) }, round = (men + 50) / 100 * 100
            telling.write(s, .name, houses[s].name, row: 0, from: clock + 0.6 + 0.5 * Float(s), until: clock + 7)
            telling.write(s, .men, round < 1000 ? "\(round) men" : "\(round / 1000),\(String(round % 1000 + 1000).dropFirst()) men", row: 1, from: clock + 1.2 + 0.5 * Float(s), until: clock + 7)
        }
    }

    /// Where a sector of the front lies, or an end of it, as the map has it: north is up.
    func quarter(_ p: SIMD2<Float>, among all: [SIMD2<Float>]) -> Spot {
        let low = all.reduce(p) { simd_min($0, $1) }, high = all.reduce(p) { simd_max($0, $1) }, off = p - (low + high) / 2, wide = high - low
        guard max(wide.x, wide.y) > 60, max(abs(off.x), abs(off.y)) > 0.2 * max(wide.x, wide.y) else { return Spot("the middle", "in", loose: true) }
        return Spot(abs(off.x) > abs(off.y) ? (off.x < 0 ? "the west" : "the east") : off.y < 0 ? "the north" : "the south", "in", loose: true)
    }
    /// The parts of a front, what lies at the ends of it, and the ways round: called by where they lie on the picture, where the arrows are seen to go, unless two would be called the same.
    private func quarters(_ side: Int, _ foe: Int) -> (ways: [Spot], ends: [Spot], round: [Approach?]) {
        guard let atlas else { return ([], [], []) }
        let ways = atlas.approaches(of: side, to: foe), gates = ways.map { atlas.spots[$0.gate] }, round = [atlas.round(true, of: side, to: foe), atlas.round(false, of: side, to: foe)]
        let d = simd_normalize(atlas.spots[foe] - atlas.spots[side] + SIMD2(1e-3, 0)), right = SIMD2(-d.y, d.x), middle = gates.reduce(.zero, +) / Float(max(gates.count, 1))
        let plain = gates.map(part), names = Set(plain.map(\.name)).count == gates.count ? plain : gates.map { quarter($0, among: gates) }
        return (names, [-1, 1].map { quarter(middle + right * $0 * 200, among: [middle - right * 200, middle + right * 200]) }, round)
    }
    /// Where a plan falls on the enemy as its orders have it, from his left end to his right: a way round that somebody takes, or a sector of the front that is broken through, by the
    /// spot half way. Whoever was to go round where there is no way goes through them there. Nowhere in particular if everybody goes at once.
    func thrusts(_ i: Idea, _ side: Int, by legs: [[Leg]]) -> [(gate: Int, round: Bool, at: Spot)] {
        guard let atlas, case let ways = atlas.approaches(of: side, to: i.foe), !ways.isEmpty, i.kind != .storm else { return [] }
        let q = quarters(side, i.foe), last = ways.count - 1
        func end(_ e: Int) -> (gate: Int, round: Bool, at: Spot) {
            if let r = q.round[e], legs.contains(where: { $0.contains { $0.kind == .flank && [r.near, r.gate, r.beyond].contains(Int($0.spot)) } }) { return (r.gate, true, q.ends[e]) }
            return (ways[e * last].gate, false, q.ways[e * last])
        }
        switch i.kind {
        case .hook: return [end(i.main == 0 ? 0 : 1)]
        case .pincers: let both = [end(0), end(1)]; return both[0].gate == both[1].gate ? [both[0]] : both
        default: let k = min(i.main, last); return [(ways[k].gate, false, q.ways[k])]
        }
    }
    /// A plan in a few words, by what its orders make of it.
    func title(_ i: Idea, of side: Int, by legs: [[Leg]]) -> String {
        let q = quarters(side, i.foe), k = min(i.main, q.ways.count - 1), falls = thrusts(i, side, by: legs), foe = sides > 2 ? houses[i.foe].name : nil
        guard k >= 0 else { return "" }
        if falls.count == 2, falls.contains(where: { !$0.round }) { return (falls.contains(where: \.round) ? Word.oneEnd(foe: foe) : .bothWings(foe: foe)).said(era) }
        let kind = i.kind == .hook || i.kind == .pincers && falls.count == 1 ? falls[0].round ? .hook : .through : i.kind
        return Word.plan(kind, kind == i.kind ? q.ways[k] : falls[0].at, end: q.ends[i.main == 0 ? 0 : 1], show: q.ways[min(i.feint, q.ways.count - 1)], foe: foe).said(era)
    }

    /// What a general's scouts have found that matters for what he will do, and where it is. All of it is so.
    private func finding(_ s: Staff, _ plan: Weighed) -> (word: Word, at: SIMD2<Float>, reach: Float)? {
        guard let atlas, let e = eve else { return nil }
        let idea = plan.idea, round = thrusts(idea, s.side, by: plan.legs).filter(\.round)
        let foe = idea.foe, ways = atlas.approaches(of: s.side, to: foe), q = quarters(s.side, foe), k = min(idea.main, ways.count - 1), camp = field.camps[foe]
        let theirs = units.indices.filter { units[$0].side == foe && !units[$0].phantom }, ours = units.indices.filter { units[$0].side == s.side && !units[$0].phantom }
        guard k >= 0, !theirs.isEmpty else { return nil }
        // How many lie before each sector of the front.
        var lies = [Float](repeating: 0, count: ways.count), at = [SIMD2<Float>](repeating: .zero, count: ways.count)
        for i in theirs {
            let p = e.bivouacs[i].at, w = ways.indices.min { abs(simd_dot(atlas.spots[ways[$0].beyond] - p, camp.along)) < abs(simd_dot(atlas.spots[ways[$1].beyond] - p, camp.along)) }!, n = Float(units[i].men) * units[i].drill.worth
            (lies[w], at[w]) = (lies[w] + n, at[w] + p * n)
        }
        let mean = lies.reduce(0, +) / Float(lies.count), here = lies[k] > 0 ? at[k] / lies[k] : atlas.spots[ways[k].beyond]
        /// Where nobody of theirs lies: at an end of their line, at a place between the armies, before a sector.
        func empty(_ p: SIMD2<Float>, _ far: Float = 170) -> Bool { !theirs.contains { simd_distance(e.bivouacs[$0].at, p) < far } }
        func count(_ of: [Int], _ arm: Arm) -> Float { of.reduce(0) { $0 + (units[$1].arm == arm ? Float(units[$1].men) : 0) } }
        func thickest(_ arm: Arm) -> SIMD2<Float>? {
            let all = theirs.filter { units[$0].arm == arm }.map { e.bivouacs[$0].at }
            return all.max { a, b in all.filter { simd_distance($0, a) < 120 }.count < all.filter { simd_distance($0, b) < 120 }.count }
        }
        let men = theirs.reduce(0) { $0 + units[$1].men }, own = ours.reduce(0) { $0 + units[$1].men }, gate = atlas.spots[ways[k].gate]
        // What lies all along between the two camps: water, or a wood.
        let between: (name: String, at: SIMD2<Float>, water: Bool)? = {
            let own = field.camps[s.side], from = own.at + own.face * own.depth / 2, to = camp.at + camp.face * camp.depth / 2, right = camp.along
            var wet = 0, wooded = 0, at = (from + to) / 2, broad = 0
            for x in [-0.3, -0.15, 0, 0.15, 0.3] as [Float] {
                let line = stride(from: Float(0), through: 1, by: 0.02).map { simd_mix(from, to, SIMD2(repeating: $0)) + right * x * camp.width }.filter { all($0 .> 0) && all($0 .< SIMD2<Float>(field.size)) }
                let water = line.filter { field.water[field.index($0)] > 0 }
                if !water.isEmpty { wet += 1; broad = max(broad, water.count) }
                if x == 0, !water.isEmpty { at = water[water.count / 2] }
                if line.filter({ field.cover[field.index($0)] > 0.4 }).count * 3 > line.count { wooded += 1 }
            }
            return wet >= 4 ? (Float(broad) * 0.02 * simd_distance(from, to) < 160 ? "the river" : "the water", at, true) : wooded >= 4 ? ("the wood", at, false) : nil
        }()
        switch idea.kind {
        case .hook, .pincers:
            if round.count == 2, round.allSatisfy({ empty(atlas.spots[$0.gate]) }) { return (.ends, atlas.spots[round[0].gate], 80) }
            if round.count == 1, case let p = atlas.spots[round[0].gate], empty(p) { return (.open(round[0].at), p, 80) }
            // Whoever goes for both ends finds the middle strong.
            if idea.kind == .pincers, case let m = ways.count / 2, ways.count > 2, lies[m] > mean { return (.strong(q.ways[m]), at[m] / lies[m], 110) }
        case .counter:
            if let b = between, b.water { return (.between(b.name), b.at, 70) }
            if Float(men) > 1.03 * Float(own) { return (.outnumbered, camp.at, 170) }
            if count(theirs, .guns) > 1.08 * count(ours, .guns), let p = thickest(.guns) { return (.more(.guns), p, 90) }
            if count(theirs, .horse) > 1.08 * count(ours, .horse), let p = thickest(.horse) { return (.more(.horse), p, 90) }
            return between.map { (.between($0.name), $0.at, 70) } ?? (.awake, camp.at, 170)
        case .storm where Float(own) > 1.03 * Float(men): return (.few, camp.at, 170)
        case .through, .oblique, .feint, .storm: break
        }
        if lies.count > 1, lies[k] < 0.95 * mean { return (.thin(q.ways[k]), here, 110) }
        if idea.kind == .feint, case let f = min(idea.feint, ways.count - 1), f != k, lies[f] > mean { return (.strong(q.ways[f]), at[f] / lies[f], 110) }
        if let p = places.near(gate, 110), !p.dull, empty(gate) { return (.free(p), gate, 60) }
        if Float(own) > 1.03 * Float(men) { return (.few, camp.at, 170) }
        if let b = between { return (.between(b.name), b.at, 70) }
        if Float(men) > 1.03 * Float(own) { return (.outnumbered, camp.at, 170) }
        return empty(gate) && idea.kind != .pincers && idea.kind != .hook ? (.open(q.ways[k]), gate, 80) : (.awake, camp.at, 170)
    }

    /// Wherever an army may come along on its way to another, a point every thirty units or so: no place for words.
    package var thoroughfares: [SIMD2<Float>] {
        guard let atlas, let e = eve else { return [] }
        return staffs.flatMap { s in s.corps.filter { !$0.phantom && !$0.units.isEmpty }.flatMap { k -> [SIMD2<Float>] in
            let from = k.units.reduce(SIMD2<Float>()) { $0 + e.bivouacs[$1].at } / Float(k.units.count)
            return (0..<sides).filter { $0 != s.side }.flatMap { foe -> [SIMD2<Float>] in
                let ways = atlas.approaches(of: s.side, to: foe), round = ways.isEmpty ? [] : [true, false].compactMap { atlas.round($0, of: s.side, to: foe) }
                return (ways.map { ($0, foe) } + round.map { ($0, ways[ways.count / 2].beyond) }).flatMap { w, end in
                    let spots = [w.near, w.gate, w.beyond, end].map(Int32.init), way = drawn(road(atlas, from: from, by: spots).way, spots, round: end == foe ? nil : foe)
                    return stride(from: 0, to: way.count, by: 2).map { way[$0] }
                }
            }
        } }
    }

    /// A general's turn: a few plans that would have gone worse, and the one he takes. If one would have gone better, he says why he does not do it: it is what they look for, or not
    /// the way of his house; if there is no such reason, or it would have gone far
    /// better, that is not shown. Nobody is shown to turn down the better of two poor plans: whoever has little hope takes what he takes as the best chance there is.
    func turn(_ s: Staff, _ all: [Weighed], taken: Idea?) {
        guard let e = eve, let best = all.first(where: { $0.idea == taken }) else { return }
        let h = e.hours, begins = h.begins(s.side), ends = begins + h.turn, fancies = Temper(houses[s.side])
        func name(_ w: Weighed) -> String { title(w.idea, of: s.side, by: w.legs) }
        telling.turns.append(Telling.Turn(side: s.side, from: seen(begins), until: seen(ends)))
        // Never two that would read the same, and each better than the one before it.
        var shown: [Weighed] = []
        func fits(_ w: Weighed) -> Bool { w.tried > 1 && name(w) != name(best) && !shown.contains { name($0) == name(w) || $0.odds == w.odds } }
        // The enemy's council went by the same trials: what it was tried against most is what it looks for.
        let looked = all.map(\.tried).max() ?? 0
        func but(_ w: Weighed) -> Word? { w.tried == looked ? .expected : fancies.fancy(w.idea) < fancies.fancy(best.idea) ? .unlike : nil }
        let bold = best.odds > 3, rival = !bold ? nil : all.filter { $0.odds > best.odds && $0.odds < best.odds + 3 && $0.tried > 3 && fits($0) && but($0) != nil }.max { ($0.odds, $0.worth) < ($1.odds, $1.worth) }
        if let rival { shown.append(rival) }
        for want in [0, 2] where shown.count < h.plans - 1 {
            func off(_ x: Weighed) -> Float { Float(abs(x.odds - max(best.odds - 3 + want, 0))) + (shown.contains { $0.idea.kind == x.idea.kind } || x.idea.kind == best.idea.kind ? 2 : 0) }
            if let w = all.filter({ $0.odds < best.odds && $0.idea.foe == best.idea.foe && fits($0) }).min(by: { (off($0), -$0.worth) < (off($1), -$1.worth) }) { shown.append(w) }
        }
        shown.sort { $0.odds < $1.odds }

        if let f = finding(s, best) {
            telling.write(s.side, .hears, f.word.said(era), row: 0, from: seen(begins), until: seen(ends))
            telling.mark(s.side, at: simd_clamp(f.at, SIMD2(repeating: f.reach + 18), SIMD2<Float>(field.size) - f.reach - 18), reach: f.reach, born: seen(begins) + 0.5, gone: seen(begins + h.hears))
        }
        // Whoever weighs fewer than there is time for hears for longer what there is to hear.
        for (n, w) in (shown + [best]).enumerated() {
            let last = n == shown.count, dear = w.idea == rival?.idea, over = last ? ends : ends - h.best - (dear ? 0 : rival == nil ? h.poor * Float(shown.count - 1 - n) : h.poor * Float(shown.count - 1 - n) + h.but)
            let laid = last ? ends - h.best : over - h.poor - (dear ? h.but : 0), goes = laid + 2.6, sees = goes + 3
            telling.write(s.side, .says, name(w), row: 1, from: seen(laid), until: seen(over) - 0.25, struck: last ? nil : seen(over) - 1.0)
            telling.write(s.side, .odds, (last && !bold ? Word.chance : .odds(w.odds)).said(era), row: 2, from: seen(sees), until: seen(over) - 0.25)
            if last { telling.write(s.side, .but, Word.agreed.said(era), row: 3, from: seen(sees) + 1.1, until: seen(over) - 0.25) }
            if dear, let why = but(w) { telling.write(s.side, .but, why.said(era), row: 3, from: seen(sees) + 0.8, until: seen(over) - 0.25) }
            lay(s, w, laid: laid, goes: goes, struck: last ? .infinity : over - 1.6)
        }
    }

    /// A plan's great arrow, or two: from those who were to attack, or go round, where they lie now.
    private func lay(_ s: Staff, _ w: Weighed, laid: Float, goes: Float, struck: Float) {
        guard let atlas else { return }
        // Together, if they had the same road before them, or went round the same end.
        var bands: [(round: [Int32], spots: [Int32], corps: [Int], weight: Float)] = []
        let stand = parade().filter { $0.side == s.side && !$0.show && $0.corps < w.legs.count }, first = stand.map { leads(w.legs[$0.corps], horse: $0.horse, at: $0.at, strength: $0.strength) }
        for (c, _) in zip(stand, first).sorted(by: { $0.1 > $1.1 }) {
            let legs = w.legs[c.corps], round = legs.filter { $0.kind == .flank }.map(\.spot), spots = blows(legs)
            guard let last = legs.last, last.kind == .strike || last.kind == .flank else { continue }
            if let b = bands.firstIndex(where: { $0.round.isEmpty == round.isEmpty && (oneRoad($0.spots, spots) || $0.round.contains(where: round.contains)) }) { bands[b].weight += c.strength; bands[b].corps.append(c.corps) }
            else { bands.append((round, spots, [c.corps], c.strength)) }
        }
        bands.sort { $0.weight > $1.weight }
        // Whoever goes where the plan falls; or, if everybody goes at once, the strongest.
        let told = thrusts(w.idea, s.side, by: w.legs).compactMap { t in bands.first { $0.spots.contains(Int32(t.gate)) } }
        for b in told.isEmpty ? bands.prefix(2).filter({ $0.weight >= 0.6 * bands[0].weight }) : told {
            let lead = b.corps[0], camps = s.corps[lead].units.map { eve!.bivouacs[$0].at }, from = camps.reduce(.zero, +) / Float(max(camps.count, 1)), way = drawn(road(atlas, from: from, by: b.spots).way, b.spots, round: b.round.isEmpty ? nil : w.idea.foe)
            guard way.count > 3 else { continue }
            let end = lead < w.ends.count ? w.ends[lead] : SIMD3(way[0].x, way[0].y, 1), near = way.indices.min { simd_distance_squared(way[$0], SIMD2(end.x, end.y)) < simd_distance_squared(way[$1], SIMD2(end.x, end.y)) }!
            let body = Scheme.Body(kind: b.round.isEmpty ? .strike : .flank, great: true, key: 5000 + eve!.sketches.count, way: way, weight: b.weight, sets: .infinity, made: laid, spots: b.spots)
            eve!.sketches.append(Eve.Sketch(side: s.side, body: body, corps: b.corps, got: min(max(Float(near) / Float(way.count - 1), 0.25), 0.94), broke: struck.isFinite && w.odds < 6, laid: laid, goes: goes, struck: struck))
        }
    }
    /// The units that the story of the moment is about. By night, those of the plan that is being weighed, and once it is taken those who are to carry it out.
    package var minded: Set<Int> {
        if time >= 0 {
            // While something is told, whoever is to act on it, and before that whoever has seen it; else whoever carries out the plan.
            let told = telling.passages.filter { $0.corps != nil && clock > $0.sent && clock < $0.comes + 5 }.flatMap { p in Array(staffs[p.side].corps[p.corps!].units) }
            if !told.isEmpty { return Set(told) }
            if let m = telling.marks.last(where: { clock > $0.born && clock < $0.gone }) { return Set(units.indices.filter { units[$0].side == m.side && simd_distance(units[$0].report.at, m.at) < 130 }) }
            return Set(schemes.indices.flatMap { s in schemes[s].bodies.filter(\.great).flatMap { $0.corps.flatMap { Array(staffs[s].corps[$0].units) } } })
        }
        guard let e = eve else { return [] }
        return Set(e.sketches.filter { time >= $0.laid && time < $0.struck }.flatMap { k in k.corps.flatMap { Array(staffs[k.side].corps[$0].units) } })
    }
}
