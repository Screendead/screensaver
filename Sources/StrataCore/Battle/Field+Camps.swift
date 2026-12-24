import Foundation
import simd

/// The bones of a battlefield, before there is any land: where the armies stand, broadside to whom they face, what they fight to keep, and the
/// barriers that part one way between them from another. The land is made to suit: whatever stops men lies in a barrier, and between two barriers,
/// or a barrier and the edge of the field, there is room for a corps.
struct Plan {
    /// Something nobody gets through, `r` wide either side of a line.
    struct Bar {
        var a: SIMD2<Float>, b: SIMD2<Float>, r: Float
        /// Whether what stands there fills all of it.
        var full = false
        /// How far inside it a place is, below 0 outside.
        @inline(__always) func inside(_ p: SIMD2<Float>) -> Float {
            let ab = b - a, t = min(max(simd_dot(p - a, ab) / max(simd_length_squared(ab), 1e-3), 0), 1)
            return r - simd_distance(p, a + ab * t)
        }
        /// The same of what really stands there, which nowhere fills all of it: it winds from side to side, swells and thins, and runs out at its ends.
        func inside(_ p: SIMD2<Float>, _ n: Noise, _ u: Float) -> Float {
            guard !full else { return inside(p) }
            let ab = b - a, l = simd_length(ab)
            guard l > r * 0.5 else { let o = p - (a + b) / 2, d = simd_length(o); return min(inside(p), r * (0.86 + 0.24 * n.at(o / max(d, 0.01) * 1.3 + a * 0.013)) - d) }
            let way = ab / l, side = SIMD2(-way.y, way.x), x = min(max(simd_dot(p - a, way), -0.5 * r), l + 0.5 * r), own = a.x * 0.013 + a.y * 0.029
            let full = r * (0.82 + 0.3 * n.at(SIMD2(x / (74 * u), own))), end = min(x + 0.5 * r, l + 0.5 * r - x) / (1.5 * r), here = min(full, r) * (0.5 + 0.5 * swell(-0.1, 1, end))
            let off = simd_dot(p - a, side) - (r - here) * min(max(1.7 * n.at(SIMD2(x / (120 * u), own + 40)), -0.9), 0.9), past = simd_dot(p - a, way) - x
            return here - (off * off + past * past).squareRoot()
        }
    }
    /// What kind of country asks for: a barrier on either wing, one great one, or two that a river makes, each guarding one army's flank.
    private enum Lie { case twin, great, bend }

    /// The middle of what lies between the first two, the way from the first to the second, and the way across it.
    var mid: SIMD2<Float>, axis: SIMD2<Float>, gap: Float, camps: [Field.Camp]
    /// The barriers; those on the wings, between the battle's middle and the ways round it, come first.
    var bars: [Bar] = [], wings = 0
    /// Ways round the wings, each as the places it leads through; the first is the one to keep hidden.
    var rounds: [[SIMD2<Float>]] = []
    /// How many armies the land is made for. The camps after theirs are found when it is there.
    let sides: Int
    var cross: SIMD2<Float> { SIMD2(-axis.y, axis.x) }

    /// How wide the narrowest way is for a corps, and how far apart two ways are, on a field 1728 units across.
    static let lane: Float = 130, apart: Float = 250

    /// How far a place is along the axis and across it, from the middle; and back.
    @inline(__always) func local(_ p: SIMD2<Float>) -> SIMD2<Float> { let d = p - mid; return SIMD2(simd_dot(d, axis), simd_dot(d, cross)) }
    @inline(__always) func world(_ q: SIMD2<Float>) -> SIMD2<Float> { mid + axis * q.x + cross * q.y }

    /// The way something may run right through the middle that keeps clear of what every army has at its back.
    var through: SIMD2<Float> {
        guard sides > 2 else { return axis }
        var best = axis, most: Float = -1
        for k in 0..<24 {
            let a = Float(k) * .pi / 24, way = SIMD2(cos(a), sin(a)), off = camps.map { c -> Float in let o = c.seat - mid; return abs(o.x * way.y - o.y * way.x) }.min()!
            if off > most { (most, best) = (off, way) }
        }
        return best
    }
    /// How far it is from the middle to the edge of a field, that way.
    func edge(_ way: SIMD2<Float>, _ size: SIMD2<Float>) -> Float {
        min(((way.x > 0 ? size.x : 0) - mid.x) / (abs(way.x) < 1e-5 ? 1e-5 * (way.x > 0 ? 1 : -1) : way.x), ((way.y > 0 ? size.y : 0) - mid.y) / (abs(way.y) < 1e-5 ? 1e-5 * (way.y > 0 ? 1 : -1) : way.y))
    }

    static func fits(_ c: Field.Camp, _ size: SIMD2<Float>, _ edge: Float = 10) -> Bool {
        c.corners.allSatisfy { $0.x > edge && $0.y > edge && $0.x < size.x - edge && $0.y < size.y - edge }
    }
    /// How far a place is from everything that stops men, the edge of the field among it.
    func clear(_ p: SIMD2<Float>, _ size: SIMD2<Float>) -> Float { min(-(bars.map { $0.inside(p) }.max() ?? -9999), min(p.min(), (size - p).min())) }

    init(size: SIMD2<Float>, sides: Int, _ landform: Landform, dice d: inout Dice) {
        self.sides = sides
        let u = size.x / 1728
        (mid, axis, gap, camps) = (size / 2, SIMD2(1, 0), d.uniform(206, 268) * u, [])
        if sides > 2 { ring(size, u, landform == .fortress, &d); return }
        // Side to side, or on a field high enough, top to bottom.
        let tall = size.y > 980 * u && d.uniform() < 0.3
        axis = (tall ? SIMD2(0, 1) : SIMD2(1, 0)) * (d.uniform() < 0.5 ? 1 : -1)
        let lie: Lie = landform == .rivers ? .bend : [.volcano, .fortress].contains(landform) ? .great : [.fjords, .city, .ranges].contains(landform) && d.uniform() < 0.4 ? .great : .twin
        // Half of the field along the axis and across it.
        let far = (tall ? size.y : size.x) / 2, half = (tall ? size.x : size.y) / 2, lane = (Plan.lane + 16) * u * (tall ? d.uniform(1.05, 1.35) : 1)
        let narrow = half < 440 * u, thick = (lie == .great ? d.uniform(188, 212) * (tall ? 1.24 : 1) : tall ? d.uniform(150, 236) : d.uniform(80, 92)) * (narrow ? 0.72 : 1) * u, s: Float = d.uniform() < 0.5 ? -1 : 1
        // From where to where across the field the battle's middle lies.
        var low = -half + lane + thick, high = half - lane - thick
        if lie == .great { if s > 0 { low = -half } else { high = half } }
        if narrow { (low, high) = (-half, half) }
        let room = high - low - 16 * u, width = min(room, 1080 * u) * d.uniform(0.92, 1), slack = (room - width) / 2, deep = min(236 * u, far - gap / 2 - 90 * u), centre = (low + high) / 2
        let frame = self
        camps = [-1, 1].map { (e: Float) in
            Field.Camp(at: frame.world(SIMD2(e * (frame.gap + deep) / 2, centre + d.uniform(-slack, slack))), face: frame.axis * -e, width: width, depth: deep,
                       seat: frame.world(SIMD2(e * (far - d.uniform(84, 104) * u), centre + d.uniform(-0.16, 0.16) * width)))
        }
        // The wings. A barrier beside a camp is no nearer to the enemy than the camp is long; on a low field it lies between the fronts alone.
        let long = narrow ? gap / 2 - 6 * u : far * (tall ? d.uniform(0.40, 0.48) : d.uniform(0.38, 0.47)), r = thick / 2
        func bar(_ x0: Float, _ x1: Float, _ y: Float) { bars.append(Bar(a: world(SIMD2(min(x0 + r, (x0 + x1) / 2), y)), b: world(SIMD2(max(x1 - r, (x0 + x1) / 2), y)), r: r, full: lie == .bend || [.fortress, .city].contains(landform))) }
        for e: Float in lie == .great ? [s] : [-1, 1] {
            // No two of them alike.
            let long = narrow ? long : long * d.uniform(0.7, 1.12), shift = narrow ? 0 : d.uniform(-0.09, 0.09) * far
            let y = e * (half - lane - r)
            switch lie {
            case .bend: e * s > 0 ? bar(-long, -30 * u, y) : bar(30 * u, long, y)
            case .great: bar(shift - long * 0.8, shift + long * 0.8, y)
            case .twin:
                // Sometimes there is a door in it, for a flank march to turn in by.
                let door = (Plan.lane + 16) * u, x = d.uniform(-0.3, 0.3) * long
                if !narrow, long * 2 - door > 6.4 * r, d.uniform() < 0.45 { bar(shift - long, shift + x - door / 2, y); bar(shift + x + door / 2, shift + long, y) } else { bar(shift - long, shift + long, y) }
            }
        }
        wings = bars.count
        for e: Float in [-1, 1] {
            let y = lie == .great && e != s ? e * (half - (Plan.lane * 0.5 + 8) * u) : e * (half - (Plan.lane * 0.5 + 6) * u), turn = min(long + 80 * u, far - 90 * u)
            rounds.append([SIMD2(-turn, y), SIMD2(0, y), SIMD2(turn, y)].map(world))
        }
        if d.uniform() < 0.5 { rounds.reverse() }
        if lie == .great, simd_dot(rounds[0][1] - mid, cross) * s < 0 { rounds.reverse() }
        // The field's corners, behind the ways round, where no one has to go.
        guard !narrow else { return }
        let turned = 1.12 * long + 0.09 * far + (Plan.lane + 12) * u, wet = [.islands, .lakes, .fjords, .delta].contains(landform)
        for ex: Float in [-1, 1] { for ey: Float in [-1, 1] where d.uniform() < (wet ? 1 : 0.86) {
            let r = min((wet ? d.uniform(130, 225) : d.uniform(96, 168)) * u, half - (ey > 0 ? high : -low) + 40 * u, (far - turned) / 0.62), x = max(turned + r, far * 0.74)
            guard r > 50 * u else { continue }
            let b = Bar(a: world(SIMD2(ex * x, ey * (half + 14 * u))), b: world(SIMD2(ex * (far + 20 * u), ey * (half - d.uniform(0, 0.5) * r))), r: r)
            if camps.allSatisfy({ b.inside($0.seat) < -104 * u }) { bars.append(b) }
        } }
    }

    /// Three armies or four about the middle, each facing it, their neighbours' flanks as near as an enemy's front ought to be; and barriers here
    /// and there, none of them between two fronts, so placed that there are ways enough. `held`: a stronghold
    /// has the middle.
    private mutating func ring(_ size: SIMD2<Float>, _ u: Float, _ held: Bool, _ d: inout Dice) {
        let clear = 256 * u, middle = size / 2, sides = sides, frame = self
        var most: Float = -1
        for _ in 0..<400 {
            let start = d.uniform(0, 2 * .pi)
            let ways = (0..<sides).map { i -> Float in start + 2 * .pi * (Float(i) + d.uniform(-0.13, 0.13)) / Float(sides) }
            let widths = ways.map { _ in d.uniform(sides == 3 ? 430 : 340, sides == 3 ? 600 : 480) * u }, turns = ways.map { _ in d.uniform(-0.3, 0.3) }
            func camps(_ out: Float) -> [Field.Camp] {
                (0..<sides).map { i in
                    let way = SIMD2(cos(ways[i]), sin(ways[i])), a = ways[i] + .pi + turns[i], deep = 130 * u, at = middle + way * (frame.edge(way, size) * out)
                    return Field.Camp(at: at, face: SIMD2(cos(a), sin(a)), width: widths[i], depth: deep)
                }
            }
            // As near to the middle as they may be, which leaves them the most room behind.
            guard let found = stride(from: Float(0.3), through: 0.84, by: 0.03).lazy.map(camps).first(where: { all in
                (0..<sides).allSatisfy { i in (0..<i).allSatisfy { all[i].apart(all[$0]) > clear } }
            }), found.allSatisfy({ Plan.fits($0, size) }) else { continue }
            // Each comes on by itself until its nearest neighbour is no further off than that.
            var near = found
            for _ in 0..<3 { for i in near.indices {
                var c = near[i]
                for _ in 0..<30 {
                    c.at += simd_normalize(middle - c.at) * 8 * u
                    guard simd_distance(c.at, middle) > 120 * u, near.indices.allSatisfy({ $0 == i || c.apart(near[$0]) > clear }) else { break }
                    near[i] = c
                }
            } }
            let behind = near.map { c -> Float in var t: Float = 0; while case let p = c.at - c.face * t, p.min() > 0, (size - p).min() > 0 { t += 10 * u }; return t }.min()!
            if behind > most { (most, self.camps) = (behind, near) }
        }
        for i in camps.indices {
            let c = camps[i], foes = camps.indices.filter { $0 != i }.map { camps[$0].at }
            var best = -Float.infinity
            for _ in 0..<160 {
                let p = SIMD2(d.uniform(88 * u, size.x - 88 * u), d.uniform(88 * u, size.y - 88 * u)), o = p - c.at, side = abs(simd_dot(o, c.along))
                guard simd_dot(o, c.face) < 0, side < c.width * 0.7 else { continue }
                let v = foes.map { simd_distance($0, p) }.min()! - 0.4 * side
                if v > best { (best, camps[i].seat) = (v, p) }
            }
            if best < 0 { camps[i].seat = simd_clamp(c.at - c.face * 90 * u, SIMD2(repeating: 88 * u), size - 88 * u) }
        }
        var one = (0, 1)
        for i in 0..<sides { for j in 0..<i where simd_distance(camps[i].seat, camps[j].seat) > simd_distance(camps[one.0].seat, camps[one.1].seat) { one = (j, i) } }
        camps = [camps[one.0], camps[one.1]] + camps.indices.filter { $0 != one.0 && $0 != one.1 }.map { camps[$0] }
        mid = middle
        axis = simd_normalize(camps[1].at - camps[0].at)
        gap = clear
        if held { bars.append(Bar(a: mid, b: mid, r: min(camps.map { $0.off(mid) }.min()! - 40 * u, 96 * u), full: true)) }
        for tries in 0..<260 where bars.count < 6 {
            // The first few reach in from the edge.
            let out = tries < 90, r = (out ? d.uniform(70, 130) : d.uniform(34, 56)) * u, a = d.uniform(0, 2 * .pi), long = out ? 0 : d.uniform(0, 130) * u, way = SIMD2(cos(a), sin(a))
            var at = SIMD2(d.uniform(), d.uniform()) * size
            if out { at = mid + way * (edge(way, size) + 0.2 * r) }
            let b = Bar(a: at - SIMD2(-way.y, way.x) * long, b: at + SIMD2(-way.y, way.x) * long, r: r), spine = (0...6).map { b.a + (b.b - b.a) * (Float($0) / 6) }
            guard spine.allSatisfy({ p in
                camps.allSatisfy { $0.off(p) > r + 16 * u && simd_distance($0.seat, p) > r + 104 * u }
                    && bars.allSatisfy { $0.inside(p) < -(r + (Plan.lane + 40) * u) }
                    && (out || min(p.min(), (size - p).min()) > r + (Plan.lane + 12) * u)
                    && camps.indices.allSatisfy { i in (0..<i).allSatisfy { Bar(a: camps[i].at + camps[i].face * 60 * u, b: camps[$0].at + camps[$0].face * 60 * u, r: r + 40 * u).inside(p) < 0 } }
            }) else { continue }
            bars.append(b)
        }
        wings = bars.count
    }

    /// Shifts and turns each camp a little, to open ground, and until its front runs along the slope of the land and not up it.
    mutating func settle(on m: Maker) {
        let whole = m.extent.x / 1728, h = m.h, wide = m.grid.x
        var d = Dice(m.seed, 11)
        for i in 0..<4 {
            let spare = i >= sides, was = spare ? camps[0] : camps[i], others = camps.indices.filter { $0 != i }.map { camps[$0] }
            func worth(_ c: Field.Camp) -> Float {
                var open: Float = 0, count: Float = 0, down: Float = 0, all: Float = 1
                for y in stride(from: -c.depth / 2 + 6, through: c.depth / 2, by: 18) { for x in stride(from: -c.width / 2 + 6, through: c.width / 2, by: 18) {
                    let k = m.index(c.at + c.along * x + c.face * y), g = m.going[k]
                    open += g > 0.6 ? 1 : g > 0 ? 0.35 : -0.5
                    count += 1
                } }
                for x in stride(from: -c.width / 2, through: c.width / 2, by: 14) { for y: Float in [-10, 20, 50] {
                    let p = c.at + c.along * x + c.face * (c.depth / 2 + y), k = m.index(p)
                    guard k % wide > 1, k % wide < wide - 2, k >= 2 * wide, k < h.count - 2 * wide else { continue }
                    let s = SIMD2(h[k + 2] - h[k - 2], h[k + 2 * wide] - h[k - 2 * wide]), l = simd_length(s)
                    down += abs(simd_dot(s, c.face))
                    all += l
                } }
                return open / count + 0.3 * down / all
            }
            if spare {
                // No army is meant to stand here, but if one must, this is the best that is left.
                var best: (Float, Field.Camp)?
                for k in 0..<1000 {
                    if k >= 60, let best, best.0 > -1 { break }
                    let room = was.width * was.depth * d.uniform(0.07, 0.5) * (k < 600 ? 1 : 0.3), wide = (room * d.uniform(1.2, 2.6)).squareRoot(), at = SIMD2(d.uniform(), d.uniform()) * m.extent, turn = d.uniform(-0.3, 0.3), to = simd_normalize(mid - at + 0.01)
                    let c = Field.Camp(at: at, face: SIMD2(to.x * cos(turn) - to.y * sin(turn), to.x * sin(turn) + to.y * cos(turn)), width: wide, depth: room / wide)
                    guard Plan.fits(c, m.extent), m.free[m.index(at)] >= Maker.gate else { continue }
                    let off = others.map { c.apart($0) }.min()!
                    let w = worth(c) + 0.6 * min(off / (300 * whole), 1) + 0.2 * room / (was.width * was.depth) - (off < 12 * whole ? 3 : 0)
                    if w > best?.0 ?? -.infinity { best = (w, c) }
                }
                if var c = best?.1 { c.seat = c.at; camps.append(c) }
                continue
            }
            var best = worth(was) + 0.01
            for _ in 0..<60 {
                var c = was
                let turn = d.uniform(-0.09, 0.09), s = sin(turn), k = cos(turn)
                c.face = SIMD2(was.face.x * k - was.face.y * s, was.face.x * s + was.face.y * k)
                c.at += (was.face * d.uniform(-16, 8) + was.along * d.uniform(-24, 24)) * whole
                guard Plan.fits(c, m.extent), others.allSatisfy({ let now = c.apart($0); return now > 200 * whole && (now < 285 * whole || now <= was.apart($0)) || now == was.apart($0) }),
                      stride(from: Float(-0.5), through: 0.5, by: 0.125).allSatisfy({ clear(c.at + c.along * ($0 * c.width) + c.face * (c.depth / 2), m.extent) > 0 }) else { continue }
                let w = worth(c)
                if w > best { (best, camps[i]) = (w, c) }
            }
        }
    }
}

extension Field.Camp {
    package var corners: [SIMD2<Float>] { [(-1, -1), (-1, 1), (1, 1), (1, -1)].map { (x: Float, y: Float) in at + along * (x * width / 2) + face * (y * depth / 2) } }
    /// How far its ground is from another camp's; below 0 if they meet.
    package func apart(_ other: Field.Camp) -> Float {
        var least = Float.infinity
        for (a, b) in [(self, other), (other, self)] {
            let c = a.corners
            for i in 0..<4 { for k in 0..<12 { least = min(least, b.off(c[i] + (c[(i + 1) % 4] - c[i]) * (Float(k) / 12))) } }
        }
        return least
    }
}
