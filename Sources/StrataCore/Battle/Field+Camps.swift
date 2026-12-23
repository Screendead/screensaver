import Foundation
import simd

/// Where the armies stand before there is any land: an axis from the first camp to the second, and four camps, broadside to whom they face.
struct Plan {
    /// The middle of what lies between the first two, the way from the first to the second, and the way across it.
    var mid: SIMD2<Float>, axis: SIMD2<Float>, gap: Float, camps: [Field.Camp]
    var cross: SIMD2<Float> { SIMD2(-axis.y, axis.x) }

    /// How far a place is along the axis and across it, from the middle; and back.
    @inline(__always) func local(_ p: SIMD2<Float>) -> SIMD2<Float> { let d = p - mid; return SIMD2(simd_dot(d, axis), simd_dot(d, cross)) }
    @inline(__always) func world(_ q: SIMD2<Float>) -> SIMD2<Float> { mid + axis * q.x + cross * q.y }

    /// How far it is from the middle to the edge of a field, that way.
    func edge(_ way: SIMD2<Float>, _ size: SIMD2<Float>) -> Float {
        min(((way.x > 0 ? size.x : 0) - mid.x) / (abs(way.x) < 1e-5 ? 1e-5 * (way.x > 0 ? 1 : -1) : way.x), ((way.y > 0 ? size.y : 0) - mid.y) / (abs(way.y) < 1e-5 ? 1e-5 * (way.y > 0 ? 1 : -1) : way.y))
    }

    private static func corners(_ c: Field.Camp) -> [SIMD2<Float>] {
        [(-1, -1), (-1, 1), (1, 1), (1, -1)].map { (x: Float, y: Float) in c.at + c.along * (x * c.width / 2) + c.face * (y * c.depth / 2) }
    }
    static func fits(_ c: Field.Camp, _ size: SIMD2<Float>, _ edge: Float = 10) -> Bool {
        corners(c).allSatisfy { $0.x > edge && $0.y > edge && $0.x < size.x - edge && $0.y < size.y - edge }
    }
    /// How far apart two camps' grounds are, below 0 if they meet.
    static func apart(_ a: Field.Camp, _ b: Field.Camp) -> Float {
        var least = Float.infinity
        for (a, b) in [(a, b), (b, a)] {
            let c = corners(a)
            for i in 0..<4 { for k in 0..<12 { least = min(least, b.off(c[i] + (c[(i + 1) % 4] - c[i]) * (Float(k) / 12))) } }
        }
        return least
    }

    /// `wide`: what lies between them needs room.
    init(size: SIMD2<Float>, wide apart: Bool, dice d: inout Dice) {
        let whole = size.x / 1728, room = 226_000 * whole * whole, middle = size / 2
        (mid, axis, gap, camps) = (middle, SIMD2(1, 0), 480 * whole, [])
        // Side to side, corner to corner or top to bottom; if that will not fit, whatever does.
        let first = d.uniform()
        for tries in 0..<400 {
            let lot = tries < 200 ? first : d.uniform(), turn: Float, wide: Float
            if lot < 0.42 { (turn, wide) = (d.uniform(-0.2, 0.2), d.uniform(700, 1060)) }
            else if lot < 0.78 { (turn, wide) = ((d.uniform() < 0.5 ? -1 : 1) * d.uniform(0.45, 0.8), d.uniform(620, 860)) }
            else { (turn, wide) = (.pi / 2 + d.uniform(-0.12, 0.12), d.uniform(860, 1400)) }
            let flip: Float = d.uniform() < 0.5 ? 0 : .pi, width = tries < 399 ? wide * whole : min(size.y - 24, 900 * whole), deep = room / width
            axis = tries < 399 ? SIMD2(cos(turn + flip), sin(turn + flip)) : SIMD2(1, 0)
            gap = tries < 399 ? d.uniform(apart ? 490 : 360, 598) * whole : min(480 * whole, size.x - 2 * deep - 24)
            mid = tries < 399 ? middle + SIMD2(d.uniform(-60, 60), d.uniform(-50, 50)) * whole : middle
            // Two armies in opposite corners do not stand quite opposite each other.
            let lean = tries == 399 ? 0 : (lot >= 0.42 && lot < 0.78 ? -d.uniform(40, 170) * (axis.x * axis.y > 0 ? 1 : -1) : d.uniform(-60, 60)) * whole
            camps = [-1, 1].map { (s: Float) in Field.Camp(at: mid + axis * (s * (gap + deep) / 2) + cross * (s * lean), face: axis * -s, width: width, depth: deep) }
            if camps.allSatisfy({ Plan.fits($0, size) }) { break }
        }
        // The others have what the first two leave them, but not the middle, where the land is at its best.
        let q0 = gap * 0.5, q1 = (abs(cross.x) * size.x + abs(cross.y) * size.y) * 0.29
        while camps.count < 4 {
            var best: Field.Camp?, most = -Float.infinity
            for k in 0..<700 {
                let p = SIMD2(d.uniform(), d.uniform()) * size, to = mid - p + SIMD2(d.uniform(-160, 160), d.uniform(-160, 160)) * whole
                let r = room * d.uniform(0.2, 0.62), w = r.squareRoot() * d.uniform(1.15, 2.1), a = (atan2(to.y, to.x) / (.pi / 8)).rounded() * (.pi / 8)
                let turn = k % 2 == 0 ? a : atan2(to.y, to.x), c = Field.Camp(at: p, face: SIMD2(cos(turn), sin(turn)), width: w, depth: r / w)
                guard Plan.fits(c, size) else { continue }
                let off = camps.map { Plan.apart(c, $0) }.min()!
                guard off > 18 * whole else { continue }
                var inside: Float = 0
                for y: Float in [-0.5, -0.17, 0.17, 0.5] { for x: Float in [-0.5, -0.17, 0.17, 0.5] { let q = local(c.at + c.along * (x * w) + c.face * (y * c.depth)); if abs(q.x) < q0, abs(q.y) < q1 { inside += 1 / 16 } } }
                let score = r / room + 0.45 * min(off / whole, 160) / 160 - 3 * inside
                if score > most { (best, most) = (c, score) }
            }
            camps.append(best ?? Field.Camp(at: mid + cross * ((camps.count == 2 ? -0.3 : 0.3) * size.y), face: cross * (camps.count == 2 ? 1 : -1), width: 260 * whole, depth: 120 * whole))
        }
    }

    /// Shifts and turns each of the first two camps a little, to open ground, and until its front runs along the slope of the land and not up it.
    mutating func settle(on m: Maker) {
        let whole = m.extent.x / 1728, h = m.h, wide = m.grid.x
        var d = Dice(m.seed, 11)
        for i in camps.indices {
            let was = camps[i], others = camps.indices.filter { $0 != i }.map { camps[$0] }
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
            var best = worth(was) + 0.01
            let poor = i > 1 && best < 0.85
            for k in 0..<(i < 2 ? 70 : poor ? 160 : 40) {
                var c = was
                if poor, k > 40 {
                    // No good ground where it was meant to be: anywhere will do.
                    c.at = SIMD2(d.uniform(), d.uniform()) * m.extent
                    c.face = simd_normalize(mid - c.at + 0.01)
                    (c.width, c.depth) = (was.width * 0.8, was.depth * 0.8)
                }
                let turn = d.uniform(-0.2, 0.2), s = sin(turn), k = cos(turn)
                c.face = SIMD2(c.face.x * k - c.face.y * s, c.face.x * s + c.face.y * k)
                c.at += (was.face * d.uniform(-70, 30) + was.along * d.uniform(-60, 60)) * whole
                guard Plan.fits(c, m.extent), others.allSatisfy({ Plan.apart(c, $0) > (i < 2 && camps[1 - i].at == $0.at ? 340 : 18) * whole }) else { continue }
                if i < 2 {
                    let o = camps[1 - i], between = abs(simd_dot(c.at + c.face * c.depth / 2 - o.at - o.face * o.depth / 2, axis))
                    guard between < 600 * whole, between > 350 * whole else { continue }
                }
                let w = worth(c)
                if w > best { (best, camps[i]) = (w, c) }
            }
        }
    }
}
