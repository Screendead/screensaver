import Foundation
import simd

extension Drill {
    /// Whether it fights from inside armour with a gun that reaches for hundreds of metres.
    var tank: Bool { arm == .horse && long > 0 && missile >= Missile.bullet.rawValue }
    /// Whether its men fight on foot with something that shoots flat: rifles, machine guns, guns and missiles against tanks.
    var rifle: Bool { arm == .foot && missile == Missile.bullet.rawValue || arm == .rifles && missile >= Missile.bullet.rawValue }
    var chariot: Bool { craft == Craft.chariot.rawValue }
}

/// Captains whose arms leave them less choice than a network would like to have: tanks, which shoot for miles and have no business near the enemy, and chariots,
/// which are lost as soon as they stand. The others are in Command+Minds.swift.
extension Command {
    /// Whether two armies meet in the open country, in another age than that of powder, whose battle stays as it is.
    package var sting: Float { afield ? era.age.sting : 1 }
    package var afield: Bool { era != .powder && field.setting == nil && field.stronghold == nil && campaign == nil && besieging == nil }

    /// The nearest of its own, whom a unit keeps clear of: those before it rather than those behind.
    func mates(_ s: Staff, _ i: Int) {
        var beside = SIMD8<Int32>(repeating: -1), gaps = SIMD8<Float>(repeating: 200 * 200)
        let at = units[i].at + units[i].moved * 1.2
        for f in s.own where f.unit != i {
            let gap = simd_distance_squared(f.at, at)
            if gap < gaps.max(), formed(f.unit) { var k = 0; for n in 1..<8 where gaps[n] > gaps[k] { k = n }; (gaps[k], beside[k]) = (gap, Int32(f.unit)) }
        }
        units[i].beside = beside
    }
    /// Whether what is left of a unit has had enough.
    func broken(_ j: Int) -> Bool { let r = units[j].report; return runs(j) || r.nerve < 0.45 || r.broken > r.men || r.men < 0.3 * Float(units[j].men) }
    /// On towards its place in the line, or where its corps is going.
    private func onward(_ s: Staff, _ c: Int, _ i: Int) -> Route {
        let u = units[i], away = simd_distance(u.at, u.station)
        if !pours(s.corps[c]) {
            if away < 14 { return [] }
            if away < 400, open(u.at, u.station) { return [u.station] }
        }
        return abreast(s.corps[c], u.at) ?? router.way(from: u.at, down: s.far[c], reach: 130)
    }

    /// Tanks. They stop where they can see the enemy and he is well within range, at a crest or the edge of a wood if there is one, a good way from each other, and
    /// shoot. They go on by halves, one shooting while the other drives; whoever is getting the worst of it backs off behind smoke with his face to the enemy; and they
    /// close only on somebody who is broken. Men with rifles do the same on foot, from cover to cover, and storm whoever is broken or alone against many.
    func duel(_ s: Staff, _ c: Int, _ i: Int) {
        let u = units[i], k = s.corps[c], here = u.at, range = u.drill.range, tank = u.drill.tank
        mates(s, i)
        var foe = -1, close = Float.infinity, against: Float = 0, along: Float = u.strength, whole = false
        for g in s.known where time - g.time < 20 && units[g.unit].report.men >= 1 {
            let far = simd_distance(g.at, here)
            if far < range * 1.1 { against += g.strength; whole = whole || !broken(g.unit) }
            if far < close { (close, foe) = (far, g.unit) }
        }
        for f in s.own where f.unit != i && simd_distance_squared(f.at, here) < 300 * 300 { along += units[f.unit].strength }
        (units[i].foe, units[i].quarry, units[i].charges, units[i].holdsFire, units[i].gait) = (close, nil, false, false, 0)
        // Tanks that are to go round drive on past whomever they see, firing as they go, and stop only for somebody right before them; and whoever attacks goes straight
        // on until he has somebody within range.
        let rounds = tank && !k.there && k.leg < k.legs.count && k.legs[k.leg].kind == .flank
        guard foe >= 0, close < range * (rounds ? 0.3 : pours(k) ? 1.05 : 1.7) else {
            units[i].way = onward(s, c, i)
            units[i].shape = tank && (simd_distance(here, u.station) > 160 || pours(k)) && files(u, k, (units[i].way.last ?? here) - here) ? .column : u.drill.knows(.line) ? .line : .loose
            units[i].look = u.front
            return
        }
        let enemy = s.sightings[foe].at, to = simd_normalize(enemy - here + 0.01), near = min(range, 700)
        units[i].look = to
        units[i].shape = u.drill.knows(.line) ? .line : .loose
        /// The best of the places round about: how gladly he would stand at each, and nobody else there already.
        func pick(_ steps: [Float], _ worth: (SIMD2<Float>) -> Float) -> SIMD2<Float>? {
            var best = worth(here) + 0.3 - crowd(here), at: SIMD2<Float>?
            for far in steps { for n in 0..<12 {
                let a = Float(n) * .pi / 6, p = here + far * SIMD2(to.x * cos(a) - to.y * sin(a), to.x * sin(a) + to.y * cos(a))
                guard open(here, p) else { continue }
                let v = worth(p) - crowd(p)
                if v > best { (best, at) = (v, p) }
            } }
            return at
        }
        func crowd(_ p: SIMD2<Float>) -> Float {
            var sum: Float = 0
            for f in s.own where f.unit != i {
                let v = units[f.unit], bound = v.way.last ?? f.at, room = f.half + u.extent.y + (v.drill.long > 0 && u.drill.long > 0 ? 34 : tank ? 14 : 5), d = min(simd_distance(bound, p), simd_distance(f.at, p) + 10)
                if d < room { sum += 2.2 * (1 - d / room) }
            }
            return sum
        }
        // The worst of it: too few left, or too few beside him. He goes on backing until he has got out of it.
        let beaten = broken(i) || u.report.men < 0.55 * Float(u.men) && whole || whole && along < 0.45 * against
        if beaten, close < range * 0.95 {
            if tank, units[i].smoke == 0 { units[i].smoke = Unit.smokes }
            units[i].way = pick([130, 70]) { p in simd_dot(p - here, -to) / 60 + self.lie.cover[self.lie.square(p)] * 0.5 }.map { [$0] } ?? []
            units[i].gait = u.drill.pace * (tank ? 0.72 : 1.3)
            return
        }
        if !whole && along > against || u.arm == .foot && along > 2.4 * against && close < 0.6 * near, close < range {
            units[i].way = close > 60 ? [enemy - to * (tank ? 40 : 10)] : []
            units[i].charges = close > (tank ? 60 : 20)
            return
        }
        // One half drives while the other shoots; and nobody turns back from where he is going before he is there.
        let turn = (Int(time / 6) + i) % 2 == 0
        if !u.way.isEmpty, close > 0.45 * near, turn { return }
        guard turn || u.target == nil else { units[i].way = []; return }
        let pouring = pours(k), far = UnsafePointer(s.far[c]), now = far[lie.square(here)], bold = along > 1.3 * against
        units[i].way = pick([50, 110, 190]) { p in
            let q = self.lie.square(p), gap = simd_distance(p, enemy) / near, ahead = p + to * 26
            var v = -4 * max(gap - 0.72, 0) - 7 * max((bold ? 0.42 : 0.52) - gap, 0)
            if self.field.clear(p, enemy) { v += 0.7 }
            v += 0.45 * min(max(self.lie.prominence[q] / 12, -1), 1)
            // At the edge of a wood, not in the middle of it.
            if !tank { v += 0.9 * min(self.lie.cover[q], 0.6) + (self.field.built.isEmpty ? 0 : 0.7 * self.field.sheltered(p, from: enemy)) } else {
            v += self.lie.cover[q] > 0.15 && self.field.cover[self.field.index(simd_clamp(ahead, .zero, SIMD2<Float>(self.field.size) - 1))] < 0.12 ? 0.5 : -0.5 * self.lie.cover[q]
            }
            if pouring { v += (bold ? 0.9 : 0.35) * min(max((now - far[q]) / 110, -1), 1) } else { v -= max(simd_distance(p, u.station) - 180, 0) / 90 }
            return v
        }.map { [$0] } ?? []
    }

    /// Chariots. They go in front of the line, where there is room to drive: past the enemy in a file, within bowshot and out of reach of his spears, shooting as they
    /// go; then they wheel away, and while they breathe their horses the next come round. Through him they drive only if he is running. When their own foot
    /// comes up they make way for it, off to the wing they are nearer to, and look for somebody whose flank is open.
    func sweep(_ s: Staff, _ c: Int, _ i: Int) {
        let u = units[i], here = u.at, size = SIMD2<Float>(field.size)
        mates(s, i)
        (units[i].charges, units[i].holdsFire, units[i].gait) = (false, false, 0)
        var best: Float = 620, foe = -1, close = Float.infinity
        for g in s.known where time - g.time < 12 && units[g.unit].report.men >= 1 {
            let far = simd_distance(g.at, here)
            close = min(close, far)
            guard far < 620 else { continue }
            var cost = far - (g.unit == u.quarry ? 90 : 0) - (broken(g.unit) ? 110 : 0) + (g.arm == .rangers ? 330 : 0)
            for f in s.own where units[f.unit].arm == .foot && simd_distance_squared(f.at, g.at) < 170 * 170 { cost += 260; break }
            for f in s.own where f.unit != i && units[f.unit].quarry == g.unit { cost += 170 }
            if cost < best { (best, foe) = (cost, g.unit) }
        }
        (units[i].foe, units[i].quarry) = (close, foe >= 0 ? foe : nil)
        guard foe >= 0 else {
            units[i].way = onward(s, c, i)
            units[i].shape = simd_distance(here, u.station) > 120 || pours(s.corps[c]) ? .column : .line
            units[i].look = u.front
            return
        }
        let g = s.sightings[foe], from = simd_normalize(here - g.at + 0.01), right = SIMD2(-from.y, from.x)
        units[i].look = -from
        // One in three rides; the others stand in line until it is their turn, and keep out of his reach.
        let rides = (Int(time / 9) + i) % 3 == 0, under = u.quarry != nil && u.way.first != nil && u.gait > 0
        // Whoever has once ridden stays in his file: chariots do not turn on the spot.
        if !under, let aside = wing(s, i) { (units[i].shape, units[i].way) = (.column, [aside]); return }
        if !rides, !under {
            let back = here + from * 110
            units[i].way = close < 190 && open(here, back) ? [back] : []
            if units[i].way.first != nil { units[i].shape = .column }
            return
        }
        units[i].shape = .column
        // A round once begun is driven to its end, unless he has gone from where it was to pass.
        if u.quarry == foe, u.way.last != nil, let last = u.way.last, simd_distance(last, g.at) < 420 { units[i].gait = u.drill.rush * 0.92; units[i].charges = u.charges; return }
        units[i].gait = u.drill.rush * 0.92
        if broken(foe), close < 260, case let through = g.at - from * 130, open(here, g.at), open(g.at, through) {
            units[i].charges = true
            units[i].way = [g.at, through]
            return
        }
        let deep = units[foe].extent.x / 2, pass = deep + 0.6 * u.drill.range
        // All wheel the same way, or they would meet head on.
        for side: Float in [1, -1] {
            let way = [(pass + 10, -170), (pass, 0), (pass + 10, 170), (pass + 110, 250), (pass + 190, 130), (pass + 190, -90)].map { g.at + from * Float($0.0) + right * side * Float($0.1) }
            let begin = way.indices.prefix(3).min { simd_distance(way[$0], here) < simd_distance(way[$1], here) }!
            let round = Array(way[begin...])
            if round.allSatisfy({ all($0 .> 16) && all($0 .< size - 16) }), zip([here] + round, round).allSatisfy({ open($0, $1) }) { units[i].way = Route(round); return }
        }
        // No room to go round: he stands off and shoots.
        let stand = g.at + from * pass
        units[i].way = simd_distance(stand, here) > 40 && open(here, stand) ? [stand] : []
    }
    /// Where chariots go whose own foot has come up behind them: past the end of it that is nearer.
    private func wing(_ s: Staff, _ i: Int) -> SIMD2<Float>? {
        let here = units[i].at, face = field.camps[s.side].face, right = SIMD2(-face.y, face.x), size = SIMD2<Float>(field.size)
        var up = false, low = Float.infinity, high = -Float.infinity, front = -Float.infinity
        for f in s.own where units[f.unit].arm == .foot && units[f.unit].report.men >= 1 {
            let d = f.at - here, x = simd_dot(d, right)
            if simd_length_squared(d) < 105 * 105 { up = true }
            guard abs(simd_dot(d, face)) < 260 else { continue }
            (low, high, front) = (min(low, x - f.half), max(high, x + f.half), max(front, simd_dot(d, face)))
        }
        guard up else { return nil }
        for x in high < -low ? [high + 70, low - 70] : [low - 70, high + 70] {
            let p = here + right * x + face * min(front, 60), q = simd_clamp(p, SIMD2(40, 40), size - 40)
            if simd_distance(p, q) < 60, open(here, q) { return q }
        }
        return nil
    }
}

// MARK: Fire
/// Woods burn. The soldiers' own fires are told to command three ticks late, like all else of a tick (Havoc): which squares of the staff's map are alight.
extension Command {
    /// `alight`: how many of each square's cells burn.
    package func smell(_ alight: UnsafeBufferPointer<UInt32>) {
        var any = false
        if burning.count != alight.count { burning = Array(repeating: 0, count: alight.count) }
        for q in alight.indices { burning[q] = UInt8(min(alight[q], 255)); any = any || alight[q] > 0 }
        if !any { burning = [] }
    }
    package func burns(_ p: SIMD2<Float>) -> Bool { !burning.isEmpty && burning[lie.square(p)] > 0 }

    /// The ways to each corps's goal lead round what burns.
    func skirt(_ s: Staff, _ c: Int) {
        let k = s.corps[c]
        guard !burning.isEmpty || k.skirts else { return }
        s.corps[c].skirts = !burning.isEmpty
        let n = field.ways.stand.count
        withUnsafeTemporaryAllocation(of: Float.self, capacity: n) { dread in
            for q in 0..<n {
                dread[q] = burning.isEmpty || burning[q] == 0 ? 0 : 12
                if k.wary { let v = s.chart.read(SIMD2(Float(q % lie.squares.x) + 0.5, Float(q / lie.squares.x) + 0.5) * Float(Field.square)); dread[q] += min(1.2 * v[3] / 4 + 1.5 * v[2], 4) * (1 - 0.6 * lie.cover[q]) }
            }
            router.distances(to: k.objective, into: s.far[c], dread: dread.baseAddress!)
        }
        s.corps[c].way = []
    }

    /// The nearest ground to a place that does not burn, with room for `half` either side; upwind of the fire rather than where it is going. For unit `i`: and where
    /// none of its own stands or is going. `far`: how far every square is from there by the ways men can go.
    func refuge(_ here: SIMD2<Float>, half: Float, for i: Int? = nil, by far: UnsafePointer<Float>? = nil) -> SIMD2<Float>? {
        let taken = i.map { i in units.indices.filter { $0 != i && units[$0].side == units[i].side && units[$0].report.men >= 1 && simd_distance_squared(units[$0].at, here) < 400 * 400 }.map { (at: units[$0].way.last ?? units[$0].at, room: units[$0].extent.y + half + 12) } } ?? []
        let reach = min(Int(half / Float(Field.square)) + 1, 3), wide = lie.squares.x, tall = lie.squares.y, at = SIMD2<Int>(here / Float(Field.square))
        var best = Float.infinity, chosen: SIMD2<Float>?
        for y in max(at.y - 14, 1)...min(at.y + 14, tall - 2) { for x in max(at.x - 14, 1)...min(at.x + 14, wide - 2) {
            let q = y * wide + x, p = field.ways.stand[q]
            guard burning[q] == 0, p.x >= 0, lie.going[q] > 0.3 else { continue }
            let d = p - here
            var cost = (far?[q] ?? simd_length(d)) + 0.35 * simd_dot(d, field.wind)
            guard cost < best else { continue }
            for t in taken { let far = simd_distance(t.at, p); if far < t.room { cost += 110 * (1 - far / t.room) } }
            guard cost < best else { continue }
            var clear = true
            for v in max(y - reach, 0)...min(y + reach, tall - 1) { for u in max(x - reach, 0)...min(x + reach, wide - 1) where burning[v * wide + u] > 0 { clear = false } }
            if clear { (best, chosen) = (cost, p) }
        } }
        return chosen
    }
    /// For the workbench: how a unit means to get out of a fire.
    package func plight(_ i: Int) -> String { let u = units[i]; return u.flees ? " on its way out" : burns(u.at) ? " standing in it" : " not all out" }
    /// Whoever stands in a wood that burns leaves it at once, and draws up again outside. Says whether he does.
    func escape(_ i: Int) -> Bool {
        guard !burning.isEmpty else { if units[i].flees { (units[i].flees, units[i].gait) = (false, 0) }; return false }
        let u = units[i], e = u.extent, right = SIMD2(-u.face.y, u.face.x)
        let afire = [u.report.at, u.at, u.at - u.face * e.x, u.middle + right * e.y * 0.7, u.middle - right * e.y * 0.7].filter { burns(simd_clamp($0, .zero, SIMD2<Float>(field.size) - 1)) }.count
        // Once under way he does not stop at the first cool spot.
        guard afire > 0 || u.flees && u.way.first != nil && u.way.last.map({ !burns($0) }) ?? false else { if u.flees { (units[i].flees, units[i].gait) = (false, 0) }; return false }
        if u.flees, let last = u.way.last, !burns(last) { return true }
        let n = field.ways.stand.count
        let way = withUnsafeTemporaryAllocation(of: Float.self, capacity: n) { far -> Route? in
            router.distances(to: u.at, into: far.baseAddress!)
            guard let out = refuge(u.at, half: max(e.y, e.x / 2), for: i, by: far.baseAddress!) else { return nil }
            if open(u.at, out) { return [out] }
            router.distances(to: out, into: far.baseAddress!)
            return router.way(from: u.at, down: far.baseAddress!, reach: 200)
        }
        guard let way else { return false }
        (units[i].flees, units[i].charges, units[i].quarry) = (true, false, nil)
        units[i].gait = max(u.drill.rush, u.drill.pace)
        units[i].way = way
        units[i].shape = u.arm == .guns ? .line : u.drill.knows(.loose) ? .loose : u.shape == .ring ? .line : u.shape
        return true
    }
}
