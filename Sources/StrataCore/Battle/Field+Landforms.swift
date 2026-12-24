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

    /// How far inside a barrier a place is, below 0 outside.
    func block(_ p: SIMD2<Float>) -> Float {
        let u = extent.x / 1728
        var most: Float = -999
        for b in plan.bars { let plain = b.inside(p); most = max(most, plain < -100 * u ? plain : b.inside(p, noise, u)) }
        return most < -90 * u ? most : most + 7 * u * noise.at(p / (32 * u) + 77) - 2 * u
    }
    /// 1 where an army camps, and 0 from about `soft` units off; its edge wanders, up to `spill` units out. The ground between the fronts counts
    /// as theirs, and as much as `behind` at their backs.
    @inline(__always) func yard(_ p: SIMD2<Float>, _ soft: Float, spill: Float = 52, behind: Float = 0) -> Float {
        var off = Float.infinity
        let ahead = plan.gap * 0.5, back = behind * reach
        for i in 0..<plan.sides {
            var c = plan.camps[i]
            c.at += c.face * ((ahead - back) / 2)
            c.depth += ahead + back
            off = min(off, c.off(p), simd_distance(c.seat, p) - 74 * extent.x / 1728)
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
    /// A line right through the field, `f(x)` across its way at each x along it: with two armies, from behind the one to behind the other.
    func onward(_ half: (Float) -> Float, _ f: (Float) -> Float) -> Field.Stream {
        let long = simd_length(extent) * 0.75
        let way = plan.through, side = SIMD2(-way.y, way.x)
        var s = Field.Stream(course: [], half: [])
        for x in stride(from: -long, through: long, by: 6) {
            let p = plan.mid + way * x + side * f(x)
            if p.x > -40, p.y > -40, p.x < extent.x + 40, p.y < extent.y + 40 { s.course.append(p); s.half.append(half(x)) }
        }
        return s
    }
    /// How far a place is from a line.
    func off(_ line: [SIMD2<Float>], _ p: SIMD2<Float>, every: Int = 1) -> Float {
        var d = Float.infinity
        for i in stride(from: every, to: line.count, by: every) {
            let a = line[i - every], ab = line[i] - a, t = min(max(simd_dot(p - a, ab) / max(simd_length_squared(ab), 1e-3), 0), 1)
            d = min(d, simd_distance_squared(p, a + ab * t))
        }
        return d.squareRoot()
    }
    /// Outside the barriers nothing stops men: cliffs come down to slopes, the sea leaves land, lava has not come; and about what each army fights
    /// to keep the ground is firm and nearly level.
    func tame() {
        let h = h, n = h.count, wide = g.x, high = g.y, u = extent.x / 1728
        if sea > -.infinity { for c in 0..<n where bars[c] < 0 { h[c] = max(h[c], sea + 1.2 + min(-bars[c] * 0.12, 7)) } }
        for c in 0..<n where lava[c] > bars[c] - 3 { lava[c] = bars[c] - 3 }
        for camp in plan.camps.prefix(plan.sides) {
            let r = 124 * u, low = simd_max((camp.seat - r) / cell, .zero), up = simd_min((camp.seat + r) / cell, SIMD2<Float>(g &- 1))
            var sum: Float = 0, count: Float = 0
            func each(_ f: (Int, Float) -> Void) { for y in Int(low.y)...Int(up.y) { for x in Int(low.x)...Int(up.x) { let d = simd_distance(spot(x, y), camp.seat); if d < r { f(y * wide + x, d) } } } }
            each { c, _ in sum += h[c]; count += 1 }
            let mean = max(sum / max(count, 1), sea + 4)
            each { c, d in h[c] += (mean + 0.1 * (h[c] - mean) - h[c]) * (1 - swell(78 * u, r, d)); if d < 70 * u { cover[c] = 0; bog[c] = 0 } }
        }
        ease()
    }
    /// Outside the barriers no slope is steeper than men climb: of the highest ground that rises no faster and the lowest that falls no faster, what lies halfway.
    func ease() {
        let h = h, n = h.count, wide = g.x, high = g.y
        let step = 0.6 * cell, across = step * 1.4142, over = Sheet<Float>(n, 1e6), under = Sheet<Float>(n, -1e6)
        for c in 0..<n where bars[c] < 0 { (over[c], under[c]) = (h[c], h[c]) }
        @inline(__always) func pass(_ c: Int, _ a: Int, _ b: Int, _ d: Int, _ e: Int) {
            guard bars[c] < 0 else { return }
            over[c] = min(over[c], min(over[a], over[b]) + step, min(over[d], over[e]) + across)
            under[c] = max(under[c], max(under[a], under[b]) - step, max(under[d], under[e]) - across)
        }
        for y in 1..<(high - 1) { for x in 1..<(wide - 1) { let c = y * wide + x; pass(c, c - 1, c - wide, c - wide - 1, c - wide + 1) } }
        for y in stride(from: high - 2, to: 0, by: -1) { for x in stride(from: wide - 2, to: 0, by: -1) { let c = y * wide + x; pass(c, c + 1, c + wide, c + wide + 1, c + wide - 1) } }
        for c in 0..<n where bars[c] < 0 { h[c] = (over[c] + under[c]) * 0.5 }
        for x in 0..<wide { h[x] = h[x + wide]; h[n - wide + x] = h[n - 2 * wide + x] }
        for y in 0..<high { h[y * wide] = h[y * wide + 1]; h[y * wide + wide - 1] = h[y * wide + wide - 2] }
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

    /// A river comes in behind one army's flank, turns across between the fronts, broad and shallow, and leaves by the other's: deep where there are barriers.
    private func rivers() {
        let k = reach, n = noise, spread = dice.uniform(44, 64) * k, high = dice.uniform(40, 66), bars = plan.bars.prefix(plan.wings).map { plan.local(($0.a + $0.b) / 2) }, bend = winding(20 * k)
        // From wing to wing if each guards one of them, or else straight through the middle.
        let early = bars.min { $0.x < $1.x }?.y ?? 0, late = bars.max { $0.x < $1.x }?.y ?? 0, turn = plan.sides == 2
        func course(_ x: Float) -> Float { bend(x) + (turn ? (early + late) / 2 + (late - early) / 2 * tanh(x / (78 * k)) : 0) }
        let bed = onward({ _ in 1 }, course).course
        begin { p in
            let q = plan.local(p), d = off(bed, p, every: 4) + 26 * k * n.at(p / (120 * k)), vale = swell(spread * 0.8, spread + 170 * k, d), camp = yard(p, 90 * k)
            return 12 - q.x * 0.012 + vale * (20 + downs(p, high) * (1 - 0.4 * camp)) + 3.4 * n.at(p / 34) * (1 - vale)
        }
        weather((6, 4, 1), 0.02)
        for i in 0..<(3 + dice.below(3)) {
            let l = dice.uniform(60, 120) * max(k, 0.6), phase = dice.uniform(0, 6.28), wide = (i == 0 ? dice.uniform(11, 15) : dice.uniform(5, 9)) * max(k, 0.75), out = Float(i) * 71
            var s = onward({ wide * (1 + 0.4 * n.at(SIMD2($0 / 60, out))) }) { course($0) }
            // Its strands wind about each other, off to either side of the course.
            let line = s.course
            for j in 1..<(line.count - 1) {
                let way = simd_normalize(line[j + 1] - line[j - 1]), x = Float(j) * 6
                s.course[j] += SIMD2(-way.y, way.x) * (i == 0 ? 0.3 : 0.85) * spread * (0.75 * sin(x / l + phase) + 0.5 * n.at(SIMD2(x / 90, out + 7)))
            }
            let strand = s.even(6)
            streams.append(strand)
            lay(strand, bank: 0.2)
            var at = 10 + dice.below(24)
            while at < strand.course.count { riffle(strand, at); at += 22 + dice.below(26) }
        }
        trace(38_000 * k)
        grow(0.24, 130)
    }

    /// Ridges between the ways, with spurs down to them, and whole mountains in the corners.
    private func ranges() {
        let k = reach, high = dice.uniform(112, 150) * max(k, 0.55), n = noise
        func crest(_ p: SIMD2<Float>) -> Float {
            let b = block(p + 12 * k * SIMD2(n.at(p / (70 * k) + 3), n.at(p / (70 * k) + 60)))
            return b < -110 * k ? 0 : 0.42 * swell(-105 * k, 0, b) + 0.58 * swell(-14 * k, 46 * k, b) * (0.8 + 0.4 * n.at(p / (120 * k)))
        }
        begin { p in let c = crest(p); return 10 + downs(p, 50) * (1 - 0.3 * yard(p, 90 * k)) + c * high * 0.6 + 24 * n.fractal(p / (80 * k) + 7, 3) * min(c * 1.5, 1) }
        erode(13, 0.09, lift: { crest($0) * high * 0.055 }, repose: 1.9)
        finer()
        change { p, z in z + 4 * n.fractal(p / 24, 2) * min(max(z - 24, 0) / 60, 1) }
        erode(5, 0.08, lift: { crest($0) * high * 0.04 }, repose: 2)
        finer()
        erode(2, 0.05, repose: 2)
        settle(3)
        trace(30_000 * k)
        grow(0.2, 110) { p in -1.1 * max(crest(p) - 0.3, 0) }
    }

    /// Table hills and canyons: a barrier is the one or the other.
    private func mesas() {
        let k = reach, n = noise, wide = dice.uniform(240, 340) * max(k, 0.6), wet = plan.sides == 2 && dice.uniform() < 0.8, down = (0..<16).map { _ in dice.uniform() < 0.42 }
        // The river has its canyon on one wing and runs on the level either side of it.
        let bed = wet ? plan.local((plan.bars[0].a + plan.bars[0].b) / 2).y : 0
        begin { p in
            var up: Float = 0
            for (i, b) in plan.bars.enumerated() { let x = b.inside(p) + 9 * k * n.at(p / (40 * k) + 9); if x > -60 * k { up += (wet && abs(plan.local((b.a + b.b) / 2).y - bed) < 4 || i >= plan.wings && down[i % 16] ? -76 : 54) * swell(-26 * k, 24 * k, x) } }
            let raw = 78 + 62 * n.fractal(p / wide, 4), camp = yard(p, 60 * k, spill: 100)
            return raw + (74 + 0.3 * (raw - 78) - raw) * camp + up
        }
        erode(7, 0.04, hard: { p, _ in 1 - 0.95 * self.yard(p, 40 * k) })
        finer()
        erode(4, 0.03, hard: { p, _ in 1 - 0.95 * self.yard(p, 40 * k) })
        finer()
        erode(1, 0.02)
        settle(1)
        // Hard beds hold up cliffs, and between them the ground lies nearly level; where the rock is rotten the cliffs are only slopes.
        let beds: [Float] = [-60, -30, 0, 30, 62, 94, 126, 158, 200]
        let rot = Sheet<Float>(h.count, 0)
        broad(rot) { p in swell(0.18, 0.4, n.at(p / (150 * max(k, 0.6)) + 55)) }
        let (h, count) = (h, h.count)
        for c in 0..<count {
            let z = h[c]
            guard let i = beds.firstIndex(where: { $0 > z }), i > 0 else { continue }
            let low = beds[i - 1], tall = beds[i] - low, t = (z - low) / tall, cut = 0.74 - 0.5 * rot[c]
            h[c] = low + tall * (t < cut ? 0.2 * t / cut : 0.2 + 0.8 * swell(cut - 0.06, 1, t))
        }
        settle(1)
        let tall = min(max(k, 0.55), 1)
        if tall < 1 { change { _, z in z * tall } }
        if wet {
            let half = dice.uniform(7, 11) * max(k, 0.75), s = onward({ half * (1 + 0.3 * n.at(SIMD2($0 / 70, 5))) }) { bed + 9 * k * n.at(SIMD2($0 / 55, 77)) + 12 * k * n.at(SIMD2($0 / 170, 7)) }
            streams.append(s)
            lay(s, bank: 0.2)
        }
        grow(0.09, 90)
    }

    /// Land in the sea, or water in the land.
    private func islands() {
        let k = reach, n = noise
        sea = 20
        // Islets, in the wider waters.
        let isles = (0..<26).compactMap { _ -> (SIMD2<Float>, Float)? in
            let p = SIMD2(dice.uniform(), dice.uniform()) * extent, r = dice.uniform(16, 40) * k
            return block(p) > r + 12 * k ? (p, r) : nil
        }
        begin { p in
            let rough = n.fractal(p / (190 * k), 5), b = block(p) + 7 * k * n.at(p / (30 * k) + 9)
            var up = 1 - swell(-12 * k, 12 * k, b)
            for (at, r) in isles { up = max(up, 1 - swell(0.6, 1.2, simd_distance(p, at) / r)) }
            return sea - 34 + 52 * up + rough * (20 + 64 * up * swell(6 * k, -60 * k, b)) * (1 - 0.6 * yard(p, 50 * k)) + 8 * up * swell(-10 * k, -110 * k, b)
        }
        weather((5, 3, 1), 0.022)
        change { p, z in z < sea ? z : z + 3 * swell(0, 6, z - sea) }
        grow(0.28, 100)
    }
    private func lakes() {
        let k = max(reach, 0.6), n = noise, turn = atan2(plan.axis.y, plan.axis.x) + dice.uniform(-0.5, 0.5), c = cos(turn), s = sin(turn), long = dice.uniform(2.2, 4), wide = dice.uniform(74, 110) * k, dry = dice.uniform(0.02, 0.1)
        sea = 20
        begin { p in
            let w = p + 40 * k * SIMD2(n.at(p / (170 * k) + 5), n.at(p / (170 * k) + 45)), q = SIMD2((w.x * c + w.y * s) / long, w.y * c - w.x * s) / wide
            let camp = yard(p, 46 * k), z = 36 * min(k, 1) * (1 - 0.4 * camp) * (n.fractal(q, 4) + dry) + 8 * n.at(p / (400 * k)), b = block(p)
            return sea + z + 5 * camp - (18 + 0.7 * max(z, 0)) * swell(-2 * k, 20 * k, b) + 8 * swell(0, -30 * k, b)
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
        // The young ones, deep and sheer, are the barriers; one or two giants, long worn down, have the battle in them.
        for b in plan.bars {
            let long = simd_distance(b.a, b.b), many = max(Int((long / (b.r * 1.5)).rounded()), 0)
            for i in 0...many { pits.append((b.a + (b.b - b.a) * (many > 0 ? Float(i) / Float(many) : 0.5), b.r * dice.uniform(0.9, 1.04), dice.uniform(0, 99), 1.15)) }
        }
        for _ in 0..<(1 + dice.below(3)) { pits.append((plan.world(SIMD2(dice.uniform(-0.3, 0.3), dice.uniform(-0.26, 0.26)) * extent.y), dice.uniform(130, 250) * k, dice.uniform(0, 99), 0.62)) }
        for _ in 0..<230 {
            let r = 16 * pow(dice.uniform(0.01, 1), -0.52) * k, at = SIMD2(dice.uniform(), dice.uniform()) * extent
            pits.append((at, min(r, 110 * k), dice.uniform(0, 99), block(at) > 0 ? 1 : dice.uniform(0.3, 0.8)))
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
        // The volcano is the greatest barrier, and lesser cones make the others.
        let bars = plan.bars.indices.sorted { ($0 < plan.wings ? 1 : 0, plan.bars[$0].r) > ($1 < plan.wings ? 1 : 0, plan.bars[$1].r) }.map { plan.bars[$0] }
        var cones: [Cone] = []
        for (i, b) in bars.enumerated() {
            let at = (b.a + b.b) / 2, r = b.r * (i == 0 ? 2.1 : 1.8)
            cones.append(Cone(at: at, r: r, high: b.r * (i == 0 ? 1.45 : 1.1), mouth: b.r * (i == 0 ? 0.46 : 0.36)))
            if i > 0 || b.r < 60 * k { for e in [b.a, b.b] where simd_distance(e, at) > b.r * 1.4 { cones.append(Cone(at: e, r: r * 0.9, high: b.r, mouth: b.r * 0.3)) } }
        }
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
        let mouths = 2 + dice.below(3), first = atan2(bars[0].b.y - bars[0].a.y, bars[0].b.x - bars[0].a.x + 0.01)
        for i in 0..<mouths {
            let a = first + (Float(i) + dice.uniform(-0.3, 0.3)) * 2 * .pi / Float(mouths), start = top.at + SIMD2(cos(a), sin(a)) * top.mouth * 1.12
            var p = start, way = simd_normalize(start - top.at), s = Field.Stream(course: [], half: [], lava: true)
            let long = dice.uniform(1, 2.6) * top.r, wide = dice.uniform(3.6, 6) * max(k, 0.7), bend = dice.uniform(0, 99)
            // It keeps to the barrier, and cools where that ends.
            while Float(s.course.count) * 5 < long, block(p) > 9 * k {
                s.course.append(p)
                let t = Float(s.course.count) * 5 / long
                s.half.append(wide * (0.9 + 1.7 * t * t) * (1 + 0.4 * n.at(p / 22)) * (1 - swell(0.93, 1, t) * 0.8))
                let e: Float = 9, fall = SIMD2(height(p - SIMD2(e, 0)) - height(p + SIMD2(e, 0)), height(p - SIMD2(0, e)) - height(p + SIMD2(0, e)))
                way = simd_normalize(way * 1.3 + 0.7 * simd_normalize(p - top.at) + (simd_length(fall) > 0.01 ? simd_normalize(fall) : way) + 1.2 * SIMD2(n.at(p / 42 + bend), n.at(p / 42 + bend + 60)))
                p += way * 5
                guard p.x > 0, p.y > 0, p.x < extent.x, p.y < extent.y else { break }
            }
            guard s.course.count > 7 else { continue }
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
        let oases = (0..<(1 + dice.below(2))).map { _ in (plan.world(SIMD2(dice.uniform(-0.25, 0.25) * plan.gap, dice.uniform(-0.42, 0.42) * extent.y)), dice.uniform(24, 40) * k) }
        // How far on in the pattern a place is, how high its dunes are, and what they lie on: smooth, so mapped broadly first.
        let phase = Sheet<Float>(grid.x * grid.y, 0), size = Sheet<Float>(grid.x * grid.y, 0), base = Sheet<Float>(grid.x * grid.y, 0)
        broad(phase) { p in simd_dot(p, blow) / long + 0.95 * n.fractal(SIMD2(simd_dot(p, side) / (230 * k), simd_dot(p, blow) / (520 * k)), 3) + 0.16 * n.at(SIMD2(simd_dot(p, side) / (62 * k), 4)) }
        broad(size) { p in (0.25 + 0.75 * swell(-0.3, 0.35, n.at(SIMD2(simd_dot(p, side) / (150 * k), simd_dot(p, blow) / (300 * k)) + 90))) * (1 - 0.45 * yard(p, 60 * k)) }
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
            // Bare rock stands out of the sand.
            let b = bars[Int(p.y / 2) * grid.x + Int(p.x / 2)]
            if b > -8 { z += (16 + 26 * swell(4, 40, b)) * swell(-3, 9, b + 6 * n.at(p / 13)) * (0.8 + 0.8 * n.ridged(p / 30, 2)) }
            for (at, r) in oases where simd_distance_squared(p, at) < 16 * r * r { let x = simd_distance(p, at) / (r * (1 + 0.3 * n.at(p / r + 3))); z = (z - 7) * swell(0.9, 3.4, x) + 7 - 9 * (1 - swell(0.5, 1.3, x)) }
            return max(z, sea - 6)
        }
        settle(2)
        broad(cover) { p in oases.reduce(Float(0)) { max($0, 1 - swell(1.5, 3, simd_distance(p, $1.0) / $1.1)) } * swell(-0.3, 0.3, n.at(p / 30)) }
    }

    /// Deep water between sheer walls, on high ground.
    private func fjords() {
        let k = reach, n = noise, tall = min(max(k, 0.55), 1), high = dice.uniform(84, 118) * tall, bed = -34 * tall
        sea = 0
        begin { p in
            let camp = yard(p, 60 * k), b = block(p + 9 * k * SIMD2(n.at(p / (46 * k) + 5), n.at(p / (46 * k) + 45)))
            let z = high * (0.62 + min(max(k, 0.7), 1) * (0.9 - 0.7 * camp) * n.fractal(p / (280 * k), 5) + 0.34 * n.ridged(p / (200 * k) + 60, 3) * (1 - camp) + 0.22 * swell(-120 * k, 0, b))
            return b < 0 ? z : max(bed + (z - bed) * (1 - swell(-3 * k, 25 * k, b)), bed)
        }
        weather((5, 4, 1), 0.024, repose: 3.2)
        trace(26_000 * k)
        grow(0.22, 100)
    }

    private func basalt() {
        let k = max(reach, 0.6), n = noise, wide = dice.uniform(130, 190) * k, turn = dice.uniform(0, .pi), c = cos(turn), s = sin(turn), long = dice.uniform(1, 1.7), seed = seed
        struct Plate { var at: SIMD2<Float>, high: Float, tilt: SIMD2<Float> }
        func plate(_ x: Int, _ y: Int) -> Plate {
            var d = Dice(seed ^ UInt32(truncatingIfNeeded: x &* 73_856_093 ^ y &* 19_349_663), 31)
            let at = (SIMD2(Float(x), Float(y)) + SIMD2(d.uniform(0.05, 0.95), d.uniform(0.05, 0.95))) * wide, real = SIMD2(at.x * c * long - at.y * s, at.x * s * long + at.y * c)
            let camp = plan.camps.contains { $0.off(real) < 30 * k }, a = d.uniform(0, 6.28), lean = (camp ? 0.5 : 1) * d.uniform(0.05, 0.2)
            return Plate(at: at, high: camp ? 48 : 34 + 13 * Float(d.below(3)), tilt: SIMD2(cos(a), sin(a)) * lean)
        }
        let low = -Int(extent.y / wide) - 3, high = Int((extent.x + extent.y) / wide) + 3
        let across = high - low + 1, plates = Sheet<Plate>(across * across, plate(0, 0))
        for y in low...high { for x in low...high { plates[(y - low) * across + x - low] = plate(x, y) } }
        let camp = Sheet<Float>(grid.x * grid.y, 0)
        broad(camp) { p in yard(p, 110 * k, spill: 60) }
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
            // Where there are barriers the plates have been thrown up, one above another, or down.
            let here = Int(p.y / 2) * grid.x + Int(p.x / 2), deep = bars[here], thrown = deep < -4 ? 0 : (a.tilt.x > -0.05 ? 1 : -0.8) * (30 * swell(-3, 5, deep) + 24 * swell(20 * k, 27 * k, deep + 60 * a.tilt.y))
            return all + (48 + 0.6 * (all - 48) - all) * camp[here] + 2.2 * n.at(p / 60) + thrown
        }
        settle(3)
        grow(0.1, 70)
    }

    private func delta() {
        let k = reach, n = noise, up: Float = dice.uniform() < 0.5 ? 1 : -1, back = plan.edge(plan.cross * -up, extent), long = plan.edge(plan.cross * up, extent), coast = 0.62 * long
        sea = 8
        func local(_ p: SIMD2<Float>) -> SIMD2<Float> { let q = plan.local(p); return SIMD2(q.x, q.y * up) }
        begin { p in
            let q = local(p), camp = yard(p, 70 * k), b = block(p) + 8 * k * n.at(p / (34 * k) + 9)
            let land = 14 + max(coast - q.y, 0) * 0.02 + 8 * n.fractal(p / (150 * k), 4) + 8 * swell(0.5, 1.2, abs(q.x) / plan.gap)
            return max(land, 12) + 4 * camp - 26 * swell(-6 * k, 26 * k, b)
        }
        finer()
        finer()
        settle(1)
        // Arms part, and part again, and none comes near a camp.
        func arm(_ from: SIMD2<Float>, _ way: Float, _ half: Float, _ depth: Int) {
            var p = from, a = way, s = Field.Stream(course: [], half: [])
            let far = (depth == 0 ? dice.uniform(150, 260) : dice.uniform(120, 250)) * k, turn = dice.uniform(0, 99)
            while Float(s.course.count) * 5 < far || depth > 2 {
                s.course.append(plan.world(SIMD2(p.x, p.y * up)))
                s.half.append(half * (1 + 0.2 * n.at(p / 60)))
                a += 0.16 * n.at(SIMD2(Float(s.course.count) / 9, turn)) - 0.05 * a
                func free(_ b: Float) -> Float { let q = p + 46 * k * SIMD2(sin(a + b), cos(a + b)), w = plan.world(SIMD2(q.x, q.y * up)); return plan.camps.prefix(plan.sides).map { min($0.off(w), simd_distance($0.seat, w) - 70 * k) }.min()! }
                let left = free(-0.8), right = free(0.8)
                if min(left, right) < 50 * k { a += left > right ? -0.22 : 0.22 }
                a = min(max(a, -1.05), 1.05)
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
