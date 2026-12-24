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
    /// A block of a town that stands, and nobody gets through it.
    private func standing(_ at: SIMD2<Float>, _ way: SIMD2<Float>, _ half: SIMD2<Float>) {
        plot(at, way, half) { c in self.works[c] = Work.solid; self.cover[c] = 0 }
        outline(at, way, half, .wall)
        houses(at, way, half - 1.6, dice.uniform(9, 15), .house, whole: 1)
    }
    /// One in ruins, which slow men and hide them.
    private func ruins(_ at: SIMD2<Float>, _ way: SIMD2<Float>, _ half: SIMD2<Float>) {
        plot(at, way, half) { c in self.works[c] = Work.ruin; self.cover[c] = 0.75 }
        houses(at, way, half, dice.uniform(10, 15), .ruin, whole: 0.55)
    }

    /// Whole quarters stand where there are barriers, and nobody gets through them; between them all is ruins, squares and avenues.
    func city() {
        let k = max(reach, 0.6), n = noise, way = plan.axis, side = plan.cross
        begin { p in 24 + (34 * n.fractal(p / (460 * k), 4)) * (1 - 0.5 * yard(p, 80)) }
        weather(2)
        /// Streets: where each block begins and ends, from a line out both ways. Every fourth is an avenue.
        func cuts(_ from: Float, _ first: Float) -> [(Float, Float)] {
            let far = simd_length(extent)
            var all: [(Float, Float)] = [(from, from + first)]
            for e: Float in [-1, 1] {
                var at = e < 0 ? from : from + first, i = 0
                while abs(at) < far { at += e * (i % 4 == 3 ? dice.uniform(34, 44) : dice.uniform(20, 23)) * k; let l = dice.uniform(44, 84) * k; all.append(e < 0 ? (at - l, at) : (at, at + l)); at += e * l; i += 1 }
            }
            return all
        }
        // One row of blocks lies along the first barrier.
        let bar = plan.bars[0], along = plan.local((bar.a + bar.b) / 2).y, thick = 2 * bar.r - 12 * k, two = thick > 130 * k
        let columns = cuts(dice.uniform(-60, 0) * k, dice.uniform(44, 84) * k), rows = cuts(along - thick / 2, two ? thick / 2 - 10 * k : thick)
        let grown = 0.52 + 0.1 * dice.uniform()
        // Squares are left open, each with something in the middle of it.
        let squares = (0..<3).map { i in (plan.world(SIMD2(dice.uniform(-0.5, 0.5) * plan.gap, dice.uniform(-0.3, 0.3) * extent.y)), dice.uniform(38, 56) * k) }
        for q in squares { places.append(Field.Place(at: q.0 + way * 26, kind: .town, worth: 0.9)); ring(q.0, 13); ring(q.0, 8) }
        for (a, b) in columns { for (c, d) in rows {
            let half = SIMD2(b - a, d - c) / 2, at = plan.mid + way * ((a + b) / 2) + side * ((c + d) / 2), r = simd_length(half)
            guard at.x > -r, at.y > -r, at.x < extent.x + r, at.y < extent.y + r else { continue }
            let deep = block(at), stands = deep > min(half.x, half.y) * 0.8, o = (at - extent / 2) / extent, out = simd_length(o) + 0.14 * n.at(at / (110 * k)), seat = plan.camps.prefix(plan.sides).map { simd_distance($0.seat, at) }.min()!
            guard stands || out < grown && seat > r + 66 * k && !squares.contains(where: { simd_distance($0.0, at) < $0.1 + r * 0.5 }) else { continue }
            if stands { standing(at, way, half); continue }
            // Where the armies stand the ruins are thinner.
            let camp = plan.camps.prefix(plan.sides).contains { $0.off(at) < 0 }, lot = dice.uniform()
            if lot > (camp ? (plan.sides > 2 ? 0.05 : 0.16) : 0.82) { continue }
            if !camp, lot < 0.05 { plot(at, way, half) { c in self.cover[c] = 1 }; outline(at, way, half, .ruin); continue }
            ruins(at, way, half)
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
    private func tower(_ at: SIMD2<Float>, _ r: Float) {
        along(at, at + 0.01, r) { c, _, _ in self.works[c] = Work.solid }
        ring(at, r)
    }
    private func ring(_ at: SIMD2<Float>, _ r: Float) {
        for i in 0..<8 { let a = Float(i) * .pi / 4, b = a + .pi / 4; strokes.append(Field.Stroke(a: at + r * SIMD2(cos(a), sin(a)), b: at + r * SIMD2(cos(b), sin(b)), width: 1, kind: .wall)) }
    }

    /// A star fort on a river: bastions, a moat, and a bridge at every gate.
    func fortress() {
        // It is the first barrier, and what holds the way past it.
        let k = max(reach, 0.6), n = noise, bar = plan.bars[0], at = (bar.a + bar.b) / 2, line = plan.sides == 2 ? plan.local(at).y : 0
        let points = 5 + dice.below(2), r = bar.r * 0.79, wide = bar.r * 0.15, slope = 44 * k, start = dice.uniform(0, 6.28), river = dice.uniform() < 0.8, bend = winding(16 * k), way = plan.through, side = SIMD2(-way.y, way.x)
        func course(_ x: Float) -> Float { line + bend(x) * swell(r, 2 * r, abs(x)) }
        begin { p in
            let q = p - plan.mid, d = abs(simd_dot(q, side) - course(simd_dot(q, way))), vale = river ? swell(20 * k, 190 * k, d) : 1, fort = 1 - swell(r, r + 90 * k, simd_distance(p, at)), b = plan.bars.dropFirst().map { $0.inside(p) }.max() ?? -999
            let z = 14 + vale * (8 + 38 * (0.5 + n.fractal(p / (380 * k), 5)) * (1 - 0.45 * yard(p, 80 * k))) + 46 * swell(-24 * k, 26 * k, b + 10 * n.at(p / (34 * k)))
            return z + (22 - z) * fort
        }
        weather(4)
        if river {
            let half = dice.uniform(7, 11) * k, s = onward({ half * (1 + 0.25 * n.at(SIMD2($0 / 80, 2))) }, course)
            streams.append(s)
            lay(s, bank: 0.25)
        }
        trace(36_000 * k)
        // Each bastion: out of the curtain, along its flank to its shoulder, to its point, and back.
        var wall: [SIMD2<Float>] = []
        let step = 2 * Float.pi / Float(points), inner = r * 0.66
        for i in 0..<points {
            let a = start + step * Float(i)
            for (t, q) in [(-0.2, inner), (-0.235, r * 0.84), (0, r), (0.235, r * 0.84), (0.2, inner)] as [(Float, Float)] { wall.append(at + q * SIMD2(cos(a + t * step), sin(a + t * step))) }
        }
        let count = wall.count
        /// How far outside the walls a place is.
        func off(_ p: SIMD2<Float>) -> Float {
            var d = Float.infinity, inside = false, j = count - 1
            for i in 0..<count {
                let a = wall[i], b = wall[j], ab = b - a, t = min(max(simd_dot(p - a, ab) / simd_length_squared(ab), 0), 1)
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
            if d < 4, d > -4 { works[c] = Work.solid }
        } }
        for i in 0..<count { for o: Float in [0, 1] {
            let a = wall[i], b = wall[(i + 1) % count], s = 1 - o * 5 / r
            strokes.append(Field.Stroke(a: at + (a - at) * s, b: at + (b - at) * s, width: 1, kind: .wall))
        } }
        // Gates in the middle of curtains, one of them towards each camp.
        let gates = 3, first = dice.below(points)
        for i in 0..<gates {
            let a = start + step * (Float((first + i * points / gates) % points) + 0.5), out = SIMD2(cos(a), sin(a)), from = at + out * (inner - 26)
            var to = at + out * (inner + wide)
            while off(to) < wide + 16 { to += out * 4 }
            along(from, to, 11) { c, _, _ in self.works[c] = Work.deck; if self.shore[c] < 0 { self.h[c] = 24 } }
            let p = at + out * (inner * cos(step * 0.3)), side = SIMD2(-out.y, out.x)
            strokes = strokes.flatMap { s -> [Field.Stroke] in
                guard s.kind == .wall, simd_distance((s.a + s.b) / 2, p) < 12 else { return [s] }
                let l = simd_distance(s.a, s.b), way = (s.b - s.a) / l
                return [Field.Stroke(a: s.a, b: s.a + way * (l / 2 - 11), width: 1, kind: .wall), Field.Stroke(a: s.b - way * (l / 2 - 11), b: s.b, width: 1, kind: .wall)]
            }
            strokes.append(Field.Stroke(a: p, b: to, width: 20, kind: .bridge))
            for e: Float in [-1, 1] { tower(p + side * (e * 15), 4) }
            places.append(Field.Place(at: (from + to) / 2, kind: .crossing, worth: 0.8))
        }
        // Barracks round a parade, and a keep.
        places.append(Field.Place(at: at + SIMD2(cos(start), sin(start)) * 24 * k, kind: .town, worth: 1))
        for i in 0..<points {
            let a = start + step * Float(i), out = SIMD2(cos(a), sin(a))
            standing(at + out * inner * 0.72, SIMD2(-out.y, out.x), SIMD2(inner * 0.24, 8 * k))
            ring(at + out * r * 0.84, 6 * k)
        }
        standing(at, SIMD2(cos(start), sin(start)), SIMD2(repeating: 11 * k))
        ring(at, 17 * k)
        let keep = cover.copy
        grow(0.24, 120) { p in -1.2 * (1 - swell(r + 60 * k, r + 150 * k, simd_distance(p, at))) }
        for c in 0..<cover.count { cover[c] = max(cover[c], keep[c]) }
    }
}
