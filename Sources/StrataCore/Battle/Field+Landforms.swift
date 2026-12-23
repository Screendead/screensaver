import Foundation
import simd

// What each kind of country is. All of them are laid out in the plan's own frame, x along the axis from the first camp to the second and y across it,
// and none puts anything steep or wet where an army camps.
extension Maker {
    func shape() {
        switch landform {
        case .rivers: rivers()
        case .ranges: ranges()
        case .mesas: mesas()
        case .islands: islands()
        case .craters: craters()
        case .volcano: volcano()
        case .city: city()
        case .fortress: fortress()
        case .dunes: dunes()
        case .fjords: fjords()
        case .basalt: basalt()
        case .delta: delta()
        case .lakes: lakes()
        }
    }

    // MARK: tools

    /// 1 where an army camps, and 0 from about `soft` units off; its edge wanders, up to `spill` units out, and `behind` it
    /// goes that much further. Or only if more than two do.
    @inline(__always) func yard(_ p: SIMD2<Float>, _ soft: Float, spill: Float = 52, behind: Float = 0, many: Bool = false) -> Float {
        var off = Float.infinity
        if many, plan.sides < 3 { return 0 }
        for var c in plan.camps {
            c.at -= c.face * (behind * reach / 2)
            c.depth += behind * reach
            off = min(off, c.off(p))
        }
        let spill = spill * max(reach, 0.6)
        return off > soft + spill ? 0 : 1 - swell(0, soft, off - spill * min(max(0.42 + 1.1 * noise.fractal(p / (2.3 * spill) + 31, 2), 0), 1))
    }
    /// A map at the field's own scale of something so smooth that every fourth cell will do.
    func broad(_ to: Sheet<Float>, _ f: (SIMD2<Float>) -> Float) {
        let s = grid / 4, c = Float(Field.cell * 4), a = Sheet<Float>(s.x * s.y, 0)
        for y in 0..<s.y { for x in 0..<s.x { a[y * s.x + x] = f(SIMD2((Float(x) + 0.5) * c, (Float(y) + 0.5) * c)) } }
        for y in 0..<grid.y {
            let v = min(max((Float(y) + 0.5) / 4 - 0.5, 0), Float(s.y - 1)), i = min(Int(v), s.y - 2), t = v - Float(i)
            for x in 0..<grid.x {
                let u = min(max((Float(x) + 0.5) / 4 - 0.5, 0), Float(s.x - 1)), j = min(Int(u), s.x - 2), k = u - Float(j), q = i * s.x + j
                let low = a[q] + (a[q + 1] - a[q]) * k, high = a[q + s.x] + (a[q + s.x + 1] - a[q + s.x]) * k
                to[y * grid.x + x] = low + (high - low) * t
            }
        }
    }
    /// Woods over about `part` of the land, in patches some `wide` units across, never where an army camps.
    func grow(_ part: Float, _ wide: Float, _ f: ((SIMD2<Float>) -> Float)? = nil) {
        let t = 0.3 - 0.75 * part
        broad(cover) { p in swell(t, t + 0.1, noise.fractal(p / wide + 700, 3) + (f?(p) ?? 0)) * (1 - yard(p, 50)) }
    }
    /// A line across the whole field at right angles to the axis, `f(y)` along the axis at each y.
    func across(_ half: (Float) -> Float, lava: Bool = false, _ f: (Float) -> Float) -> Field.Stream {
        let long = simd_length(extent) * 0.75
        var s = Field.Stream(course: [], half: [], lava: lava)
        for y in stride(from: -long, through: long, by: 6) {
            let p = plan.world(SIMD2(f(y), y))
            if p.x > -40, p.y > -40, p.x < extent.x + 40, p.y < extent.y + 40 { s.course.append(p); s.half.append(half(y)) }
        }
        return s.course.count > 2 ? s : Field.Stream(course: [plan.mid, plan.mid + 1], half: [1, 1], lava: lava)
    }
    /// A winding way across the field that stays between the camps.
    func winding(_ most: Float) -> (Float) -> Float {
        let a = dice.uniform(0.45, 1) * most, l = dice.uniform(420, 900) * max(reach, 0.6) / (2 * .pi), phase = dice.uniform(0, 6.28), n = noise, off = dice.uniform(0, 900), rest = most - a
        return { y in a * sin(y / l + phase + 0.5 * n.at(SIMD2(y / 300, off))) + rest * n.at(SIMD2(y / 210, off + 40)) }
    }
    /// A riffle, where a stream runs broad and shallow and men can wade it.
    func riffle(_ s: Field.Stream, _ i: Int) {
        guard i > 0, i < s.course.count - 1 else { return }
        let way = simd_normalize(s.course[i + 1] - s.course[i - 1]), across = SIMD2(-way.y, way.x) * (s.half[i] + 7), p = s.course[i]
        guard plan.camps.prefix(plan.sides).allSatisfy({ $0.off(p) > 0 }), p.x > 20, p.y > 20, p.x < extent.x - 20, p.y < extent.y - 20 else { return }
        along(p - across, p + across, 22) { c, _, _ in self.works[c] = Work.ford }
        strokes.append(Field.Stroke(a: p - across, b: p + across, width: 40, kind: .ford))
        places.append(Field.Place(at: p, kind: .crossing, worth: 0.45))
    }
    /// Gentle country for armies and towns to stand on.
    private func downs(_ p: SIMD2<Float>, _ high: Float) -> Float { high * min(max(reach, 0.6), 1) * (0.5 + noise.fractal(p / (430 * max(reach, 0.6)) + 9, 5)) }
    /// From coarse to fine, worn a little at each step.
    private func weather(_ steps: (Int, Int, Int), _ k: Float, repose: Float = 1.5) {
        erode(steps.0, k, repose: repose)
        finer()
        erode(steps.1, k * 0.8, repose: repose)
        finer()
        erode(steps.2, k * 0.6, repose: repose)
        settle(2)
    }

    // MARK: country

    private func rivers() {
        let k = reach, room = plan.gap * (plan.sides > 2 ? 0.8 : 1), spread = min(room * 0.24, dice.uniform(70, 115) * k), course = winding(room * 0.15), high = dice.uniform(34, 60)
        begin { p in
            let q = plan.local(p), d = abs(q.x - course(q.y)) + 34 * k * noise.at(p / (120 * k)), vale = swell(spread * 0.9, spread + 190 * k, d), camp = yard(p, 90 * k)
            return 12 + q.y * 0.012 + vale * (24 + downs(p, high) * (1 - 0.35 * camp)) + 3.4 * noise.at(p / 34) * (1 - vale)
        }
        weather((6, 4, 1), 0.02)
        for i in 0..<(3 + dice.below(3)) {
            let l = dice.uniform(75, 150) * max(k, 0.6), phase = dice.uniform(0, 6.28), wide = (i == 0 ? dice.uniform(9, 13) : dice.uniform(4.5, 8.5)) * max(k, 0.75), n = noise, off = Float(i) * 71
            let s = across({ wide * (1 + 0.45 * n.at(SIMD2($0 / 60, off))) }) { y in course(y) + spread * 0.8 * (0.75 * sin(y / l + phase) + 0.5 * n.at(SIMD2(y / 90, off + 7))) }
            streams.append(s)
            lay(s, bank: 0.2)
            var at = 10 + dice.below(24)
            while at < s.course.count { riffle(s, at); at += 22 + dice.below(26) }
        }
        trace(38_000 * k)
        grow(0.24, 130)
    }

    private func ranges() {
        let k = reach, two = plan.gap > 500 * k && dice.uniform() < 0.6, high = dice.uniform(125, 175) * max(k, 0.55), a = winding(plan.gap * (two ? 0.05 : 0.11)), b = winding(plan.gap * 0.07)
        let wide = (two ? 0.19 : 0.29) * plan.gap, off = two ? 0.27 * plan.gap : 0
        let half = plan.edge(plan.cross, extent), many = 2 + dice.below(3), passes = (0..<many).map { ((Float($0) + dice.uniform(0.25, 0.75)) / Float(many) * 2 - 1) * half * 0.9 }, low = dice.uniform(0.12, 0.3)
        func crest(_ p: SIMD2<Float>) -> Float {
            let w = p + 60 * k * SIMD2(noise.at(p / (190 * k) + 3), noise.at(p / (190 * k) + 60)), q = plan.local(w), one = (q.x - a(q.y) + off) / wide, other = two ? (q.x - b(q.y) - off) / wide : 9
            var up = exp(-one * one * 1.3) + exp(-other * other * 1.3)
            for (i, y) in passes.enumerated() { let d = (q.y - y - (two && q.x > 0 ? 40 * k * Float(i % 2 * 2 - 1) : 0)) / (62 * k); up *= 1 - (1 - low) * exp(-d * d) }
            return up * (0.85 + 0.35 * noise.at(SIMD2(q.y / (190 * k), q.x / 900))) * (1 - yard(p, 120 * k, spill: 90, many: true))
        }
        begin { p in let c = crest(p); return 10 + downs(p, 46) * (1 - 0.3 * yard(p, 90 * k)) + c * high * 0.35 + 26 * noise.fractal(p / (90 * k) + 7, 3) * min(c * 1.5, 1) }
        erode(16, 0.09, lift: { crest($0) * high * 0.06 }, repose: 1.25)
        finer()
        change { p, z in z + 4 * noise.fractal(p / 24, 2) * min(max(z - 24, 0) / 60, 1) }
        erode(5, 0.08, lift: { crest($0) * high * 0.04 }, repose: 1.3)
        finer()
        erode(2, 0.05, repose: 1.4)
        settle(3)
        trace(30_000 * k)
        grow(0.2, 110) { p in -1.1 * max(self.crest(p, wide, a, off) - 0.35, 0) }
    }
    private func crest(_ p: SIMD2<Float>, _ wide: Float, _ a: (Float) -> Float, _ off: Float) -> Float { let q = plan.local(p), x = (q.x - a(q.y) + off) / wide; return exp(-x * x) }

    private func mesas() {
        let k = reach, course = winding(plan.gap * 0.2), wide = dice.uniform(300, 420) * max(k, 0.6), wet = dice.uniform() < 0.75, floor = dice.uniform() < 0.5
        begin { p in
            let q = plan.local(p), d = (q.x - course(q.y)) / (74 * k)
            let raw = 78 + 74 * noise.fractal(p / wide, 4) - 74 * exp(-d * d), camp = yard(p, 60 * k, spill: 130), low: Float = floor && q.x < 0 ? 46 : 78
            return raw + (low + 0.14 * (raw - 78) - raw) * camp
        }
        erode(9, 0.05, hard: { p, _ in 1 - 0.95 * self.yard(p, 40 * k) })
        finer()
        erode(4, 0.035, hard: { p, _ in 1 - 0.95 * self.yard(p, 40 * k) })
        finer()
        erode(1, 0.02)
        settle(1)
        // Hard beds hold up cliffs, and between them the ground lies nearly level; where the rock is rotten the cliffs are only slopes.
        let beds: [Float] = [-60, 0, 30, 62, 94, 126, 170]
        let rot = Sheet<Float>(h.count, 0)
        broad(rot) { p in swell(0.18, 0.4, noise.at(p / (150 * max(k, 0.6)) + 55)) }
        let (h, n) = (h, h.count)
        for c in 0..<n {
            let z = h[c]
            guard let i = beds.firstIndex(where: { $0 > z }), i > 0 else { continue }
            let low = beds[i - 1], tall = beds[i] - low, t = (z - low) / tall, cut = 0.74 - 0.5 * rot[c]
            h[c] = low + tall * (t < cut ? 0.2 * t / cut : 0.2 + 0.8 * swell(cut - 0.06, 1, t))
        }
        settle(1)
        let tall = min(max(k, 0.55), 1)
        if tall < 1 { change { _, z in z * tall } }
        if wet {
            let half = dice.uniform(6, 11) * max(k, 0.75), n = noise, s = across({ half * (1 + 0.3 * n.at(SIMD2($0 / 70, 5))) }) { course($0) + 9 * n.at(SIMD2($0 / 55, 77)) }
            streams.append(s)
            lay(s, bank: 0.2)
        }
        grow(0.07, 90)
    }

    /// Land in the sea, or water in the land.
    private func islands() {
        let k = reach
        sea = 20
        var isles: [(SIMD2<Float>, Float)] = (0..<(5 + dice.below(5))).map { _ in (plan.world(SIMD2(dice.uniform(-0.36, 0.36) * plan.gap, dice.uniform(-0.55, 0.55) * extent.y)), dice.uniform(55, 130) * k) }
        for _ in 0..<7 { isles.append((SIMD2(dice.uniform(), dice.uniform()) * extent, dice.uniform(40, 110) * k)) }
        begin { p in
            let w = p + 30 * k * SIMD2(noise.at(p / (90 * k) + 5), noise.at(p / (90 * k) + 45)), rough = noise.fractal(p / (210 * k), 5)
            var up = yard(p, 90 * k, spill: 170, behind: 260)
            for (at, r) in isles { up = max(up, 1 - swell(0.45, 1.25, simd_distance(w, at) / r)) }
            return sea - 40 + 58 * up + rough * (34 + 40 * up) * (1 - 0.72 * yard(p, 50 * k))
        }
        weather((5, 3, 1), 0.022)
        change { p, z in z < sea ? z : z + 3 * swell(0, 6, z - sea) }
        grow(0.26, 100)
    }
    private func lakes() {
        let k = max(reach, 0.6), turn = dice.uniform(0, .pi), c = cos(turn), s = sin(turn), long = dice.uniform(2.2, 4), wide = dice.uniform(74, 110) * k, dry = dice.uniform(-0.02, 0.05)
        sea = 20
        begin { p in
            let w = p + 40 * k * SIMD2(noise.at(p / (170 * k) + 5), noise.at(p / (170 * k) + 45)), q = SIMD2((w.x * c + w.y * s) / long, w.y * c - w.x * s) / wide
            let camp = yard(p, 46 * k, behind: 120)
            return sea + 34 * min(k, 1) * (1 - 0.5 * camp) * (noise.fractal(q, 4) + dry) + 10 * noise.at(p / (400 * k)) + 15 * camp
        }
        erode(2, 0.01)
        finer()
        finer()
        settle(1)
        grow(0.34, 90)
    }

    private func craters() {
        let k = reach
        var pits: [(at: SIMD2<Float>, r: Float, seed: Float, worn: Float)] = []
        for _ in 0..<(1 + dice.below(3)) { pits.append((plan.world(SIMD2(dice.uniform(-0.18, 0.18) * plan.gap, dice.uniform(-0.45, 0.45) * extent.y)), dice.uniform(0.3, 0.46) * plan.gap, dice.uniform(0, 99), 1)) }
        // Where an army camps they are old and worn down, and nothing stops men.
        for _ in 0..<230 {
            let r = 16 * pow(dice.uniform(0.01, 1), -0.52) * k, at = SIMD2(dice.uniform(), dice.uniform()) * extent, off = plan.camps.map { $0.off(at) }.min()!
            pits.append((at, r, dice.uniform(0, 99), 0.26 + 0.74 * swell(0, 0.6, (off - r * 0.7) / r)))
        }
        pits.sort { $0.r > $1.r }
        begin { p in 60 + 24 * noise.fractal(p / (420 * k), 4) }
        finer()
        for pit in pits {
            let n = noise, reach = pit.r * 2.1, low = simd_max((pit.at - reach) / cell, .zero), high = simd_min((pit.at + reach) / cell, SIMD2<Float>(g &- 1)), h = h, deep = min(0.34 * pit.r, 26 + 0.1 * pit.r) * pit.worn
            guard low.x < high.x, low.y < high.y else { continue }
            let mid = height(pit.at)
            for y in Int(low.y)...Int(high.y) { for x in Int(low.x)...Int(high.x) {
                let p = spot(x, y), o = p - pit.at, d = simd_length(o)
                guard d < reach else { continue }
                let way = o / max(d, 0.1), a = d / (pit.r * (1 + 0.1 * n.at(way * 1.6 + pit.seed) + 0.04 * n.at(way * 6 + pit.seed))), c = y * g.x + x
                let bowl = -deep + (deep * 1.32) * pow(min(a, 1), pit.r > 60 * k ? 5 : 2.6) + (pit.r > 80 * k ? deep * 0.5 * exp(-a * a * 60) : 0)
                let out = deep * 0.32 * pow(max(a, 1), -4.2) * (1 - swell(1.4, 2.0, a)) * (1 + 0.5 * n.at(way * 5 + pit.seed + 9))
                h[c] = a < 1 ? h[c] + (mid - h[c]) * 0.75 * (1 - swell(0.6, 1, a)) + bowl : h[c] + out
            } }
        }
        finer()
        settle(1)
    }

    private func volcano() {
        let k = reach, n = noise
        struct Cone { var at: SIMD2<Float>, r: Float, high: Float, mouth: Float }
        let r = dice.uniform(0.46, 0.54) * plan.gap
        var cones = [Cone(at: plan.world(SIMD2(dice.uniform(-0.05, 0.05) * plan.gap, dice.uniform(-0.12, 0.12) * extent.y)), r: r, high: dice.uniform(150, 200) * max(k, 0.5), mouth: r * dice.uniform(0.2, 0.3))]
        for _ in 0..<(1 + dice.below(3)) { let r = dice.uniform(70, 130) * k; cones.append(Cone(at: plan.world(SIMD2(dice.uniform(-0.3, 0.3) * plan.gap, (dice.uniform() < 0.5 ? -1 : 1) * dice.uniform(0.32, 0.5) * extent.y)), r: r, high: r * 0.75, mouth: r * 0.22)) }
        begin { p in
            let w = p + 16 * k * SIMD2(n.at(p / (80 * k) + 5), n.at(p / (80 * k) + 45)), camp = yard(p, 40 * k)
            var z = 16 + downs(p, 34) * (1 - 0.4 * camp)
            for c in cones { let x = simd_distance(w, c.at) / c.r; if x < 1.5 { z += c.high * pow(max(1 - x / 1.5, 0), 2.3) * (1.35 + 0.16 * n.at(simd_normalize(w - c.at + 0.01) * 5)) } }
            return z + 5 * n.fractal(p / 40, 2)
        }
        weather((9, 4, 2), 0.05, repose: 2)
        let top = cones[0]
        // The mouths, after the rain has cut the flanks.
        for c in cones {
            let low = simd_max((c.at - c.mouth * 1.8) / cell, .zero), high = simd_min((c.at + c.mouth * 1.8) / cell, SIMD2<Float>(g &- 1)), h = h, edge = height(c.at + SIMD2(0, c.mouth * 1.1)), deep = c.mouth * 0.72
            guard low.x < high.x, low.y < high.y else { continue }
            for y in Int(low.y)...Int(high.y) { for x in Int(low.x)...Int(high.x) {
                let o = spot(x, y) - c.at, a = simd_length(o) / (c.mouth * (1 + 0.13 * n.at(simd_normalize(o + 0.01) * 1.7 + 3) + 0.05 * n.at(o / 16))), i = y * g.x + x
                h[i] = min(h[i], edge - deep + deep * 1.1 * pow(a, 3.2))
            } }
        }
        let g = grid, lake = top.mouth * 0.62
        for y in 0..<g.y { for x in 0..<g.x {
            let o = spot(x, y) - top.at, d = simd_length(o)
            if d < lake * 2 { lava[y * g.x + x] = lake * (1 + 0.2 * n.at(simd_normalize(o + 0.01) * 1.4 + 8)) - d }
        } }
        molten = true
        // Lava comes out under the rim and goes the way the ground falls, more or less.
        let mouths = 2 + dice.below(3), first = dice.uniform(0, 6.28)
        for i in 0..<mouths {
            let a = first + (Float(i) + dice.uniform(-0.3, 0.3)) * 2 * .pi / Float(mouths), start = top.at + SIMD2(cos(a), sin(a)) * top.mouth * 1.12
            var p = start, way = simd_normalize(start - top.at), s = Field.Stream(course: [], half: [], lava: true)
            let long = dice.uniform(0.9, 1.9) * top.r, wide = dice.uniform(3.2, 5.5) * max(k, 0.7), bend = dice.uniform(0, 99)
            while Float(s.course.count) * 5 < long, plan.camps.allSatisfy({ $0.off(p) > 30 * k }) {
                s.course.append(p)
                let t = Float(s.course.count) * 5 / long
                s.half.append(wide * (0.9 + 1.7 * t * t) * (1 + 0.4 * n.at(p / 22)) * (1 - swell(0.93, 1, t) * 0.8))
                let e: Float = 9, fall = SIMD2(height(p - SIMD2(e, 0)) - height(p + SIMD2(e, 0)), height(p - SIMD2(0, e)) - height(p + SIMD2(0, e)))
                way = simd_normalize(way * 1.3 + 0.7 * simd_normalize(p - top.at) + (simd_length(fall) > 0.01 ? simd_normalize(fall) : way) + 1.2 * SIMD2(n.at(p / 42 + bend), n.at(p / 42 + bend + 60)))
                p += way * 5
                guard p.x > 0, p.y > 0, p.x < extent.x, p.y < extent.y else { break }
            }
            guard s.course.count > 14 else { continue }
            streams.append(s)
            lay(s, bank: 0.12)
        }
        trace(46_000 * k)
        grow(0.16, 110) { p in -0.9 * (1 - swell(0.7, 1.25, simd_distance(p, top.at) / top.r)) }
    }

    private func dunes() {
        let k = max(reach, 0.6), a = atan2(plan.axis.y, plan.axis.x) + (dice.uniform() < 0.7 ? dice.uniform(-0.5, 0.5) : dice.uniform(0.6, 1.5)), n = noise
        let blow = SIMD2(cos(a), sin(a)), side = SIMD2(-blow.y, blow.x), long = dice.uniform(105, 165) * k, tall = long * dice.uniform(0.2, 0.25)
        wind = blow
        let oases = (0..<(1 + dice.below(2))).map { _ in (plan.world(SIMD2(dice.uniform(-0.25, 0.25) * plan.gap, dice.uniform(-0.42, 0.42) * extent.y)), dice.uniform(26, 44) * k) }
        let rocks = (0..<(2 + dice.below(4))).map { _ in (plan.world(SIMD2(dice.uniform(-0.4, 0.4) * plan.gap, dice.uniform(-0.55, 0.55) * extent.y)), dice.uniform(28, 60) * k) }
        // How far on in the pattern a place is, how high its dunes are, and what they lie on: smooth, so mapped broadly first.
        let phase = Sheet<Float>(grid.x * grid.y, 0), size = Sheet<Float>(grid.x * grid.y, 0), base = Sheet<Float>(grid.x * grid.y, 0)
        broad(phase) { p in simd_dot(p, blow) / long + 0.95 * n.fractal(SIMD2(simd_dot(p, side) / (230 * k), simd_dot(p, blow) / (520 * k)), 3) + 0.16 * n.at(SIMD2(simd_dot(p, side) / (62 * k), 4)) }
        broad(size) { p in (0.25 + 0.75 * swell(-0.3, 0.35, n.at(SIMD2(simd_dot(p, side) / (150 * k), simd_dot(p, blow) / (300 * k)) + 90))) * (1 - 0.72 * yard(p, 60 * k)) }
        broad(base) { p in 14 + 22 * n.fractal(p / (600 * k) + 50, 3) }
        begin(0) { p in
            let c = Int(p.y / 2) * grid.x + Int(p.x / 2), x = phase[c] - phase[c].rounded(.down), up: Float = 0.76
            let z = x < up ? pow(x / up, 1.35) : 1 - swell(0, 1, (x - up) / (1 - up))
            return base[c] + tall * size[c] * z + 1.1 * n.at(p / 26) * z
        }
        settle(1)
        sea = 3
        change { p, z in
            var z = z
            for (at, r) in rocks where simd_distance_squared(p, at) < 6 * r * r { let x = simd_distance(p, at) / (r * (1 + 0.45 * n.at(p / (0.7 * r) + 12))); z += r * 0.95 * (1 - swell(0.55, 1.05, x)) * (1 + 0.5 * n.ridged(p / 30, 2)) }
            for (at, r) in oases where simd_distance_squared(p, at) < 16 * r * r { let x = simd_distance(p, at) / (r * (1 + 0.3 * n.at(p / r + 3))); z = (z - 7) * swell(0.9, 3.4, x) + 7 - 9 * (1 - swell(0.5, 1.3, x)) }
            return max(z, sea - 6)
        }
        settle(2)
        broad(cover) { p in oases.reduce(Float(0)) { max($0, 1 - swell(1.5, 3, simd_distance(p, $1.0) / $1.1)) } * swell(-0.3, 0.3, n.at(p / 30)) }
    }

    private func fjords() {
        let k = reach, n = noise, main = winding(plan.gap * 0.13), up: Float = dice.uniform() < 0.5 ? 1 : -1, long = plan.edge(plan.cross * up, extent), end = dice.uniform(0.35, 0.75) * long
        sea = 0
        var arms: [(line: [SIMD2<Float>], half: Float)] = []
        arms.append((stride(from: -long * 1.5, through: end, by: 26 * k).map { plan.world(SIMD2(main($0), $0 * up)) }, dice.uniform(34, 50) * k))
        for i in 0..<(3 + dice.below(3)) {
            var v = -long * 0.85 + (end + long * 0.7) * (Float(i) + dice.uniform()) / 6, p = SIMD2(main(v), v), line = [plan.world(SIMD2(p.x, p.y * up))]
            let side: Float = i % 2 == 0 ? 1 : -1, rise = dice.uniform(0.5, 1.3), far = dice.uniform(0.35, 0.6) * plan.gap
            for _ in 0..<40 where abs(p.x) < far { p += SIMD2(side, rise + 0.7 * n.at(p / (130 * k))) * 17 * k; v = p.y; line.append(plan.world(SIMD2(p.x, p.y * up))) }
            arms.append((line, dice.uniform(15, 27) * k))
        }
        let tall = min(max(k, 0.55), 1), high = dice.uniform(84, 120) * tall, bed = -34 * tall
        begin { p in
            let camp = yard(p, 60 * k), w = p + 12 * k * SIMD2(n.at(p / (60 * k) + 5), n.at(p / (60 * k) + 45))
            var z = high * (0.62 + min(max(k, 0.7), 1) * (0.9 - 0.74 * camp) * n.fractal(p / (300 * k), 5) + 0.3 * n.ridged(p / (210 * k) + 60, 3) * (1 - camp))
            for arm in arms {
                var d = Float.infinity
                for i in 1..<arm.line.count { let a = arm.line[i - 1], ab = arm.line[i] - a, t = min(max(simd_dot(w - a, ab) / max(simd_length_squared(ab), 1), 0), 1); d = min(d, simd_distance_squared(w, a + ab * t)) }
                let x = (d.squareRoot() - arm.half) / (46 * k)
                if x < 1 { z += (min(z, bed + (z - bed) * swell(-0.75, 1, x)) - z) * (1 - camp) }
            }
            return max(z, bed)
        }
        weather((6, 4, 1), 0.024, repose: 2.2)
        trace(26_000 * k)
        grow(0.2, 100)
    }

    private func basalt() {
        let k = max(reach, 0.6), n = noise, wide = dice.uniform(150, 215) * k, turn = dice.uniform(0, .pi), c = cos(turn), s = sin(turn), long = dice.uniform(1, 1.7), seed = seed
        struct Plate { var at: SIMD2<Float>, high: Float, tilt: SIMD2<Float> }
        func plate(_ x: Int, _ y: Int) -> Plate {
            var d = Dice(seed ^ UInt32(truncatingIfNeeded: x &* 73_856_093 ^ y &* 19_349_663), 31)
            let at = (SIMD2(Float(x), Float(y)) + SIMD2(d.uniform(0.05, 0.95), d.uniform(0.05, 0.95))) * wide, real = SIMD2(at.x * c * long - at.y * s, at.x * s * long + at.y * c)
            let camp = plan.camps.contains { $0.off(real) < 30 * k }, a = d.uniform(0, 6.28), lean = (camp ? 0.4 : 1) * d.uniform(0.05, 0.2)
            return Plate(at: at, high: camp ? 48 : 22 + 26 * Float(d.below(4)), tilt: SIMD2(cos(a), sin(a)) * lean)
        }
        let low = -Int(extent.y / wide) - 3, high = Int((extent.x + extent.y) / wide) + 3
        let across = high - low + 1, plates = Sheet<Plate>(across * across, plate(0, 0))
        for y in low...high { for x in low...high { plates[(y - low) * across + x - low] = plate(x, y) } }
        let camp = Sheet<Float>(grid.x * grid.y, 0)
        broad(camp) { p in yard(p, 26 * k, spill: 20) }
        begin(0) { p in
            let w = p + SIMD2(9 * n.at(p / 58 + 5) + 3 * n.at(p / 17), 9 * n.at(p / 58 + 45) + 3 * n.at(p / 17 + 70)), q = SIMD2((w.x * c + w.y * s) / long, w.y * c - w.x * s), i = (q / wide).rounded(.down)
            var one = Float.infinity, two = Float.infinity, a = plates[0], b = a
            for y in -1...1 { for x in -1...1 {
                let u = min(max(Int(i.x) + x - low, 0), across - 1), v = min(max(Int(i.y) + y - low, 0), across - 1), t = plates[v * across + u], d = simd_distance_squared(t.at, q)
                if d < one { (two, b) = (one, a); (one, a) = (d, t) } else if d < two { (two, b) = (d, t) }
            } }
            // The way to the edge between the two nearest plates; a crack runs along it.
            let edge = (two - one) / (2 * max(simd_distance(a.at, b.at), 1)), z = a.high + simd_dot(q - a.at, a.tilt), other = b.high + simd_dot(q - b.at, b.tilt), t = 0.5 + 0.5 * swell(0, 5, edge)
            let all = other + (z - other) * t - 7 * (1 - swell(1, 7, edge)) * swell(-0.1, 0.25, n.at(p / 140 + 12))
            return all + (48 + 0.45 * (all - 48) - all) * camp[Int(p.y / 2) * grid.x + Int(p.x / 2)] + 2.2 * n.at(p / 60)
        }
        settle(3)
        grow(0.1, 70)
    }

    private func delta() {
        let k = reach, n = noise, up: Float = dice.uniform() < 0.5 ? 1 : -1, back = plan.edge(plan.cross * -up, extent), long = plan.edge(plan.cross * up, extent), coast = dice.uniform(0.4, 0.66) * long, lean = dice.uniform(-0.3, 0.3)
        sea = 8
        func local(_ p: SIMD2<Float>) -> SIMD2<Float> { let q = plan.local(p); return SIMD2(q.x, q.y * up) }
        begin { p in
            let q = local(p), camp = yard(p, 70 * k, spill: 110), out = q.y - coast - (long * 0.9 - coast) * swell(0.36, 0.62, abs(q.x) / plan.gap) - 0.4 * lean * q.x - 70 * k * n.fractal(p / (150 * k), 4) - 60 * k * max(1 - abs(q.x) / (200 * k), 0)
            let land = 13 + max(-out, 0) * 0.03 + 7 * n.fractal(p / (170 * k), 4) + (abs(q.x) > plan.gap * 0.5 ? 9 * swell(0.5, 0.8, abs(q.x) / plan.gap) : 0)
            return max(land, 12) + 5 * camp - 26 * swell(-20 * k, 90 * k, out) * (1 - camp)
        }
        finer()
        finer()
        settle(1)
        // Arms part, and part again, and none comes near a camp.
        func arm(_ from: SIMD2<Float>, _ way: Float, _ half: Float, _ depth: Int) {
            var p = from, a = way, s = Field.Stream(course: [], half: [])
            let far = (depth == 0 ? dice.uniform(150, 260) : dice.uniform(120, 250)) * k, turn = dice.uniform(0, 99)
            while Float(s.course.count) * 5 < far || depth > 3 {
                s.course.append(plan.world(SIMD2(p.x, p.y * up)))
                s.half.append(half * (1 + 0.2 * n.at(p / 60)))
                a += 0.16 * n.at(SIMD2(Float(s.course.count) / 9, turn)) - 0.05 * a
                func free(_ b: Float) -> Float { let q = p + 46 * k * SIMD2(sin(a + b), cos(a + b)), w = plan.world(SIMD2(q.x, q.y * up)); return plan.camps.map { $0.off(w) }.min()! }
                let left = free(-0.8), right = free(0.8)
                if min(left, right) < 50 * k { a += left > right ? -0.22 : 0.22 }
                p += SIMD2(sin(a), cos(a)) * 5
                let w = plan.world(SIMD2(p.x, p.y * up))
                let off = simd_length(simd_max(simd_max(-w, w - extent), .zero))
                guard height(w) > sea - 5, off < (depth == 0 ? 160 : 30), s.course.count < 400 else { s.course.append(w); s.half.append(half); streams.append(s); lay(s, bank: 0.15); return }
            }
            s.course.append(plan.world(SIMD2(p.x, p.y * up)))
            s.half.append(half)
            streams.append(s)
            lay(s, bank: 0.15)
            let part = dice.uniform(0.34, 0.6)
            arm(p, a - part, half * dice.uniform(0.66, 0.85), depth + 1)
            arm(p, a + part, half * dice.uniform(0.66, 0.85), depth + 1)
        }
        arm(SIMD2(dice.uniform(-0.1, 0.1) * plan.gap, -back - 6), 0, dice.uniform(13, 18) * max(k, 0.7), 0)
        for s in streams { var at = 12 + dice.below(20); while at < s.course.count - 8 { riffle(s, at); at += 30 + dice.below(40) } }
        broad(bog) { p in let q = local(p); return 0.42 * swell(coast - 330 * k, coast, q.y) * swell(-0.15, 0.25, n.at(p / (80 * k) + 200)) * (1 - yard(p, 40 * k)) }
        grow(0.26, 70) { p in 0.3 * swell(coast - 300 * k, coast, local(p).y) }
    }
}
