import Foundation
import simd

// Towns and walls.
extension Maker {
    /// The cells of a four-cornered plot: its middle, the way its length runs, and half its length and width.
    private func plot(_ at: SIMD2<Float>, _ way: SIMD2<Float>, _ half: SIMD2<Float>, _ f: (Int) -> Void) {
        let r = simd_length(half) + 2, c = Float(Field.cell), low = simd_max((at - r) / c, .zero), high = simd_min((at + r) / c, SIMD2<Float>(grid &- 1))
        guard low.x <= high.x, low.y <= high.y else { return }
        for y in Int(low.y)...Int(high.y) { for x in Int(low.x)...Int(high.x) {
            let o = SIMD2((Float(x) + 0.5) * c, (Float(y) + 0.5) * c) - at
            if abs(simd_dot(o, way)) <= half.x, abs(simd_dot(o, SIMD2(-way.y, way.x))) <= half.y { f(y * grid.x + x) }
        } }
    }
    private func outline(_ at: SIMD2<Float>, _ way: SIMD2<Float>, _ half: SIMD2<Float>, _ kind: Field.Stroke.Kind, whole: Float = 1) {
        let side = SIMD2(-way.y, way.x), c = [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { (x: Float, y: Float) in at + way * (x * half.x) + side * (y * half.y) }
        for i in 0..<4 {
            let a = c[i], b = c[(i + 1) % 4]
            if whole >= 1 { strokes.append(Field.Stroke(a: a, b: b, width: 1, kind: kind)); continue }
            // What is left of a wall: a piece from one corner, or from the other, or both.
            let one = dice.uniform() < whole ? dice.uniform(0.2, 0.9) : 0, two = dice.uniform() < whole ? dice.uniform(0.1, 0.5) : 0
            if one > 0 { strokes.append(Field.Stroke(a: a, b: simd_mix(a, b, SIMD2(repeating: one)), width: 1, kind: kind)) }
            if two > 0, one + two < 1 { strokes.append(Field.Stroke(a: b, b: simd_mix(b, a, SIMD2(repeating: two)), width: 1, kind: kind)) }
        }
    }
    /// A plot cut into houses, along its length and across, until none is much longer than `least`.
    private func houses(_ at: SIMD2<Float>, _ way: SIMD2<Float>, _ half: SIMD2<Float>, _ least: Float, _ kind: Field.Stroke.Kind, whole: Float) {
        if max(half.x, half.y) > least {
            let part = dice.uniform(0.35, 0.65), long = half.x >= half.y, full = long ? half.x : half.y, a = full * part, side = SIMD2(-way.y, way.x), along = long ? way : side
            houses(at - along * (full - a), way, long ? SIMD2(a, half.y) : SIMD2(half.x, a), least, kind, whole: whole)
            houses(at + along * a, way, long ? SIMD2(full - a, half.y) : SIMD2(half.x, full - a), least, kind, whole: whole)
        } else if whole >= 1 || dice.uniform() < 0.8 {
            // Yards between the houses; some of the roofs are ridged.
            let lot = dice.uniform(), half = half - (lot < 0.3 ? 2.4 : 0.9)
            if whole >= 1, lot > 0.88 { return }
            outline(at, way, half, kind, whole: whole)
            guard whole >= 1, lot > 0.5 else { return }
            let long = half.x >= half.y, side = SIMD2(-way.y, way.x), along = long ? way : side, across = long ? side : way, run = max(half.x, half.y), wide = min(half.x, half.y), n = max(Int(wide / 1.7), 1)
            for i in 0..<n {
                let o = across * (wide * ((Float(i) + 1) / Float(n + 1) * 2 - 1))
                strokes.append(Field.Stroke(a: at + o - along * run, b: at + o + along * run, width: 1, kind: .ruin))
            }
        }
    }
    /// A block of a town: standing, and nobody gets through it; or in ruins, which slow men and hide them.
    private func block(_ at: SIMD2<Float>, _ way: SIMD2<Float>, _ half: SIMD2<Float>, standing: Bool) {
        plot(at, way, half) { c in
            self.works[c] = standing ? Work.solid : Work.ruin
            self.cover[c] = standing ? 0 : 0.75
        }
        if standing { outline(at, way, half, .wall) }
        houses(at, way, half - (standing ? 1.6 : 0), dice.uniform(standing ? 9 : 10, 15), standing ? .house : .ruin, whole: standing ? 1 : 0.55)
    }

    func city() {
        let k = max(reach, 0.6), n = noise, wet = dice.uniform() < 0.55, course = winding(plan.gap * 0.1)
        begin { p in 24 + (34 * n.fractal(p / (460 * k), 4)) * (1 - 0.6 * yard(p, 80)) + 0.05 * abs(plan.local(p).x) }
        weather(2)
        if wet {
            let half = dice.uniform(9, 14) * k, s = across({ half * (1 + 0.12 * n.at(SIMD2($0 / 90, 2))) }, course)
            streams.append(s)
            lay(s, bank: 0.3)
        }
        let turn = atan2(plan.axis.y, plan.axis.x) + (dice.uniform() < 0.5 ? 0 : dice.uniform(-0.5, 0.5)), way = SIMD2(cos(turn), sin(turn)), side = SIMD2(-way.y, way.x)
        /// Streets: where each block begins and ends. Every fourth is an avenue.
        func cuts() -> [(Float, Float)] {
            let far = simd_length(extent) * 0.62
            var at = -far, all: [(Float, Float)] = [], i = dice.below(4)
            while at < far { let l = dice.uniform(46, 88) * k; all.append((at, at + l)); i += 1; at += l + (i % 4 == 0 ? dice.uniform(34, 40) : dice.uniform(20, 22)) }
            return all
        }
        let columns = cuts(), rows = cuts(), long = max(plan.edge(plan.cross, extent), plan.edge(-plan.cross, extent)), reachY = dice.uniform(0.8, 1.2) * long, reachX = plan.gap * 0.5 + dice.uniform(60, 340) * k
        if !wet, dice.uniform() < 0.75 { wall(columns, rows, way, side, k) }
        // Squares are left open, each with something in the middle of it.
        let squares = (0..<2).map { i in (plan.world(SIMD2(dice.uniform(-0.25, 0.25) * plan.gap, (i == 0 ? dice.uniform(-0.2, 0.2) : dice.uniform(-0.75, 0.75)) * reachY)), dice.uniform(36, 50) * k) }
        for q in squares { places.append(Field.Place(at: q.0 + way * 26, kind: .town, worth: 0.9)); tower(q.0, 13); tower(q.0, 8) }
        for (a, b) in columns { for (c, d) in rows {
            let half = SIMD2(b - a, d - c) / 2, at = plan.mid + way * ((a + b) / 2) + side * ((c + d) / 2), q = plan.local(at), r = simd_length(half)
            guard at.x > -r, at.y > -r, at.x < extent.x + r, at.y < extent.y + r else { continue }
            let out = pow(pow(abs(q.x) / reachX, 4) + pow(abs(q.y) / reachY, 4), 0.25) + 0.2 * n.at(at / (110 * k)), off = plan.camps.map { $0.off(at) }.min()!
            guard out < 1, off > 8 + min(half.x, half.y), !squares.contains(where: { simd_distance($0.0, at) < $0.1 }) else { continue }
            if wet, abs(q.x - course(q.y)) < (half.x + half.y) * 0.5 + 27 * k { continue }
            let lot = dice.uniform() + 0.4 * out * out
            if lot > 1.36 { continue }
            if dice.uniform() < 0.05 { plot(at, way, half) { c in self.cover[c] = 1 }; outline(at, way, half, .ruin); continue }
            block(at, way, half, standing: lot < 0.74)
        } }
        let keep = cover.copy
        grow(0.12, 80)
        for c in 0..<cover.count { cover[c] = works[c] == Work.none ? max(cover[c] * 0.8, keep[c]) : keep[c] }
    }
    private func weather(_ steps: Int) {
        erode(steps, 0.012)
        finer()
        erode(1, 0.01)
        finer()
        settle(2)
    }
    /// An old town's wall with its towers, in the middle of the streets round it, and a gate at the end of every other street within.
    private func wall(_ columns: [(Float, Float)], _ rows: [(Float, Float)], _ way: SIMD2<Float>, _ side: SIMD2<Float>, _ k: Float) {
        func span(_ cuts: [(Float, Float)], _ half: Float) -> (Float, Float, [Float])? {
            guard let i = cuts.firstIndex(where: { $0.0 > -half }), let j = cuts.lastIndex(where: { $0.1 < half }), i > 0, j > i + 1 else { return nil }
            func street(_ i: Int) -> Float { (cuts[i - 1].1 + cuts[i].0) / 2 }
            return (street(i), street(j + 1), ((i + 1)...j).filter { ($0 - i) % 2 == 1 }.map(street))
        }
        guard let x = span(columns, plan.gap * dice.uniform(0.3, 0.44)), let y = span(rows, dice.uniform(170, 330) * k) else { return }
        func at(_ u: Float, _ v: Float) -> SIMD2<Float> { plan.mid + way * u + side * v }
        func run(_ a: SIMD2<Float>, _ b: SIMD2<Float>) {
            let on = simd_normalize(b - a), out = SIMD2(-on.y, on.x)
            along(a, b, 5) { c, _, _ in self.works[c] = Work.solid }
            for o: Float in [-3.4, 3.4] { strokes.append(Field.Stroke(a: a + out * o, b: b + out * o, width: 1, kind: .wall)) }
        }
        for v in [y.0, y.1] {
            var from = x.0
            for g in x.2 { run(at(from, v), at(g - 15, v)); tower(at(g - 17, v), 5); tower(at(g + 17, v), 5); from = g + 15 }
            run(at(from, v), at(x.1, v))
        }
        for u in [x.0, x.1] {
            var from = y.0
            for g in y.2 { run(at(u, from), at(u, g - 15)); tower(at(u, g - 17), 5); tower(at(u, g + 17), 5); from = g + 15 }
            run(at(u, from), at(u, y.1))
        }
        for c in [at(x.0, y.0), at(x.0, y.1), at(x.1, y.0), at(x.1, y.1)] { tower(c, 9) }
    }
    private func tower(_ at: SIMD2<Float>, _ r: Float) {
        along(at, at + 0.01, r) { c, _, _ in self.works[c] = Work.solid }
        for i in 0..<8 { let a = Float(i) * .pi / 4, b = a + .pi / 4; strokes.append(Field.Stroke(a: at + r * SIMD2(cos(a), sin(a)), b: at + r * SIMD2(cos(b), sin(b)), width: 1, kind: .wall)) }
    }

    /// A star fort on a river: bastions, a moat, and a bridge at every gate.
    func fortress() {
        let k = max(reach, 0.6), n = noise, course = winding(plan.gap * 0.06), at = plan.world(SIMD2(0, dice.uniform(-0.12, 0.12) * extent.y)), away = plan.local(at)
        let points = 5 + dice.below(4), r = min(dice.uniform(0.40, 0.47) * plan.gap, 215 * k), start = dice.uniform(0, 6.28), river = dice.uniform() < 0.8
        begin { p in
            let q = plan.local(p), d = abs(q.x - course(q.y) - away.x), vale = river ? swell(20 * k, 190 * k, d) : 1, fort = 1 - swell(r, r + 90 * k, simd_distance(p, at))
            let z = 14 + vale * (8 + 34 * (0.5 + n.fractal(p / (380 * k), 5)) * (1 - 0.55 * yard(p, 80 * k)))
            return z + (22 - z) * fort
        }
        weather(4)
        if river {
            let half = dice.uniform(8, 13) * k, s = across({ half * (1 + 0.25 * n.at(SIMD2($0 / 80, 2))) }) { course($0) + away.x }
            streams.append(s)
            lay(s, bank: 0.25)
        }
        trace(36_000 * k)
        // Each bastion: out of the curtain, along its flank to its shoulder, to its point, and back.
        var line: [SIMD2<Float>] = []
        let step = 2 * Float.pi / Float(points), inner = r * 0.66
        for i in 0..<points {
            let a = start + step * Float(i)
            for (t, q) in [(-0.2, inner), (-0.235, r * 0.84), (0, r), (0.235, r * 0.84), (0.2, inner)] as [(Float, Float)] { line.append(at + q * SIMD2(cos(a + t * step), sin(a + t * step))) }
        }
        let count = line.count, wide = 24 * k, slope = 80 * k
        /// How far outside the walls a place is.
        func off(_ p: SIMD2<Float>) -> Float {
            var d = Float.infinity, inside = false, j = count - 1
            for i in 0..<count {
                let a = line[i], b = line[j], ab = b - a, t = min(max(simd_dot(p - a, ab) / simd_length_squared(ab), 0), 1)
                d = min(d, simd_distance_squared(p, a + ab * t))
                if (a.y > p.y) != (b.y > p.y), p.x < ab.x * (p.y - a.y) / ab.y + a.x { inside.toggle() }
                j = i
            }
            return d.squareRoot() * (inside ? -1 : 1)
        }
        let far = r + wide + slope + 12, low = simd_max((at - far) / 2, .zero), high = simd_min((at + far) / 2, SIMD2<Float>(grid &- 1))
        for y in Int(low.y)...Int(high.y) { for x in Int(low.x)...Int(high.x) {
            let p = spot(x, y), c = y * grid.x + x
            guard simd_distance_squared(p, at) < far * far else { continue }
            let d = off(p)
            shore[c] = d < 6 ? -min(6 - d, 64) : max(shore[c], min(d - 6, 6 + wide - d))
            if d < 6 + wide { h[c] = 24 } else if d < 6 + wide + slope {
                let up = 24 - 6 * (d - 6 - wide) / slope
                if shore[c] < 0 { h[c] += (up - h[c]) * (1 - swell(0.5, 1, (d - 6 - wide) / slope)) }
            }
            if d < 5, d > -5 { works[c] = Work.solid }
        } }
        for i in 0..<count { for o: Float in [0, 1] {
            let a = line[i], b = line[(i + 1) % count], s = 1 - o * 7 / r
            strokes.append(Field.Stroke(a: at + (a - at) * s, b: at + (b - at) * s, width: 1, kind: .wall))
        } }
        // Gates in the middle of curtains, one of them towards each camp.
        let gates = points > 6 ? 4 : 3 + dice.below(2), first = dice.below(points)
        for i in 0..<gates {
            let a = start + step * (Float((first + i * points / gates) % points) + 0.5), out = SIMD2(cos(a), sin(a)), from = at + out * (inner - 26)
            var to = at + out * (inner + wide)
            while off(to) < wide + 16 { to += out * 4 }
            along(from, to, 16) { c, _, _ in self.works[c] = Work.deck; if self.shore[c] < 0 { self.h[c] = 24 } }
            let p = at + out * (inner * cos(step * 0.3)), side = SIMD2(-out.y, out.x)
            strokes = strokes.flatMap { s -> [Field.Stroke] in
                guard s.kind == .wall, simd_distance((s.a + s.b) / 2, p) < 12 else { return [s] }
                let l = simd_distance(s.a, s.b), way = (s.b - s.a) / l
                return [Field.Stroke(a: s.a, b: s.a + way * (l / 2 - 17), width: 1, kind: .wall), Field.Stroke(a: s.b - way * (l / 2 - 17), b: s.b, width: 1, kind: .wall)]
            }
            strokes.append(Field.Stroke(a: p, b: to, width: 28, kind: .bridge))
            for e: Float in [-1, 1] { tower(p + side * (e * 23), 6) }
            places.append(Field.Place(at: (from + to) / 2, kind: .crossing, worth: 0.8))
        }
        // Barracks round a parade, and a keep.
        places.append(Field.Place(at: at + SIMD2(cos(start), sin(start)) * 44 * k, kind: .town, worth: 1))
        for i in 0..<points {
            let a = start + step * Float(i), out = SIMD2(cos(a), sin(a))
            block(at + out * inner * 0.7, SIMD2(-out.y, out.x), SIMD2(inner * 0.2, 11 * k), standing: true)
            tower(at + out * r * 0.84, 10 * k)
        }
        block(at, SIMD2(cos(start), sin(start)), SIMD2(repeating: 17 * k), standing: true)
        tower(at, 26 * k)
        let keep = cover.copy
        grow(0.24, 120) { p in -1.2 * (1 - swell(r + 60 * k, r + 150 * k, simd_distance(p, at))) }
        for c in 0..<cover.count { cover[c] = max(cover[c], keep[c]) }
    }
}
