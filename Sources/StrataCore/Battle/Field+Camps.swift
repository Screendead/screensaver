import Foundation
import simd

/// Where the armies stand before there is any land: an axis from the first camp to the second, and four camps, broadside to whom they face.
struct Plan {
    /// The middle of what lies between the first two, the way from the first to the second, and the way across it.
    var mid: SIMD2<Float>, axis: SIMD2<Float>, gap: Float, camps: [Field.Camp]
    /// How many armies the land is made for. The camps after theirs are found when it is there.
    let sides: Int
    var cross: SIMD2<Float> { SIMD2(-axis.y, axis.x) }

    /// How far a place is along the axis and across it, from the middle; and back.
    @inline(__always) func local(_ p: SIMD2<Float>) -> SIMD2<Float> { let d = p - mid; return SIMD2(simd_dot(d, axis), simd_dot(d, cross)) }
    @inline(__always) func world(_ q: SIMD2<Float>) -> SIMD2<Float> { mid + axis * q.x + cross * q.y }

    /// How far it is from the middle to the edge of a field, that way.
    func edge(_ way: SIMD2<Float>, _ size: SIMD2<Float>) -> Float {
        min(((way.x > 0 ? size.x : 0) - mid.x) / (abs(way.x) < 1e-5 ? 1e-5 * (way.x > 0 ? 1 : -1) : way.x), ((way.y > 0 ? size.y : 0) - mid.y) / (abs(way.y) < 1e-5 ? 1e-5 * (way.y > 0 ? 1 : -1) : way.y))
    }

    static func fits(_ c: Field.Camp, _ size: SIMD2<Float>, _ edge: Float = 10) -> Bool {
        c.corners.allSatisfy { $0.x > edge && $0.y > edge && $0.x < size.x - edge && $0.y < size.y - edge }
    }
    /// `wide`: what lies between them needs room.
    init(size: SIMD2<Float>, sides: Int, wide apart: Bool, dice d: inout Dice) {
        self.sides = sides
        let whole = size.x / 1728, room = 226_000 * whole * whole, middle = size / 2
        (mid, axis, gap, camps) = (middle, SIMD2(1, 0), 480 * whole, [])
        // Side to side, corner to corner or top to bottom; if that will not fit, whatever does. Fronts are long and not far apart, because an army
        // drawn up behind its front reaches back two or three times as far as its camp.
        let first = d.uniform()
        for tries in 0..<400 {
            let lot = tries < 200 ? first : d.uniform(), turn: Float, wide: Float
            if lot < 0.5 { (turn, wide) = (d.uniform(-0.16, 0.16), d.uniform(900, 1080)) }
            else if lot < 0.86 { (turn, wide) = ((d.uniform() < 0.5 ? -1 : 1) * d.uniform(0.3, 0.62), d.uniform(820, 1080)) }
            else { (turn, wide) = (.pi / 2 + d.uniform(-0.05, 0.05), d.uniform(1400, 1690)) }
            let flip: Float = d.uniform() < 0.5 ? 0 : .pi, width = tries < 399 ? wide * whole : min(size.y - 24, 900 * whole), deep = room / width
            axis = tries < 399 ? SIMD2(cos(turn + flip), sin(turn + flip)) : SIMD2(1, 0)
            gap = tries < 399 ? d.uniform(apart ? 420 : 360, 490) * whole : min(420 * whole, size.x - 2 * deep - 24)
            mid = tries < 399 ? middle + (axis * d.uniform(-20, 20) + cross * d.uniform(-50, 50)) * whole : middle
            // Two armies in opposite corners do not stand quite opposite each other.
            let lean = tries == 399 ? 0 : (lot >= 0.5 && lot < 0.86 ? -d.uniform(40, 170) * (axis.x * axis.y > 0 ? 1 : -1) : d.uniform(-60, 60)) * whole
            camps = [-1, 1].map { (s: Float) in Field.Camp(at: mid + axis * (s * (gap + deep) / 2) + cross * (s * lean), face: axis * -s, width: width, depth: deep) }
            if camps.allSatisfy({ Plan.fits($0, size) }) { break }
        }
        if sides > 2 { ring(size, whole, 2 * room / Float(sides), &d) }
    }

    /// Three armies or four, each as clear of all the others as two would be, and facing the middle. What lies between them lies along the widest
    /// way through that none of them camps on.
    private mutating func ring(_ size: SIMD2<Float>, _ whole: Float, _ room: Float, _ d: inout Dice) {
        var clear = 352 * whole, room = room, good = 0, through = size / 2
        gap = 0
        mid = size / 2
        for tries in 1... {
            // Where they cannot be had, a little less of each will do.
            if tries % 1500 == 0 { clear *= 0.95; room *= 0.95 }
            let start = d.uniform(0, 2 * .pi)
            var found: [Field.Camp] = []
            for i in 0..<sides {
                let a = start + 2 * .pi * (Float(i) + d.uniform(-0.12, 0.12)) / Float(sides), way = SIMD2(cos(a), sin(a)), wide = (room * d.uniform(1.4, 3)).squareRoot(), turn = a + .pi + d.uniform(-0.45, 0.45)
                var c = Field.Camp(at: mid, face: SIMD2(cos(turn), sin(turn)), width: wide, depth: room / wide), far = edge(way, size)
                while far > 0 { c.at = mid + way * far; if Plan.fits(c, size) { break }; far -= 12 * whole }
                guard far > 0, found.allSatisfy({ c.apart($0) > clear }) else { break }
                found.append(c)
            }
            guard found.count == sides else { continue }
            // Of a few such rings, the one with the widest way through.
            let all = found.flatMap(\.corners)
            var most: (gap: Float, way: SIMD2<Float>, at: SIMD2<Float>) = (0, SIMD2(1, 0), mid)
            for k in 0..<24 { for shift in -4...4 {
                let a = Float(k) * .pi / 24, way = SIMD2(cos(a), sin(a)), at = mid + way * (Float(shift) * 50 * whole), least = 2 * all.map { abs(simd_dot($0 - at, way)) }.min()!
                if least > most.gap, Set(found.map { simd_dot($0.at - at, way) > 0 }).count > 1 { most = (least, way, at) }
            } }
            if most.gap > gap || good == 0 { (gap, axis, through, camps) = (most.gap, most.way, most.at, found) }
            good += 1
            if good == 5 { break }
        }
        mid = through
        var one = (0, 1)
        for i in 0..<sides { for j in 0..<i where simd_distance(camps[i].at, camps[j].at) > simd_distance(camps[one.0].at, camps[one.1].at) { one = (j, i) } }
        camps = [camps[one.0], camps[one.1]] + camps.indices.filter { $0 != one.0 && $0 != one.1 }.map { camps[$0] }
        if simd_dot(camps[1].at - camps[0].at, axis) < 0 { axis = -axis }
        gap = min(max(gap, 180 * whole), 600 * whole)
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
                for k in 0..<2000 {
                    if k >= 200, let best, best.0 > -1 { break }
                    let room = was.width * was.depth * d.uniform(0.07, 0.5) * (k < 600 ? 1 : 0.3), wide = (room * d.uniform(1.2, 2.6)).squareRoot(), at = SIMD2(d.uniform(), d.uniform()) * m.extent, turn = d.uniform(-0.3, 0.3), to = simd_normalize(mid - at + 0.01)
                    let c = Field.Camp(at: at, face: SIMD2(to.x * cos(turn) - to.y * sin(turn), to.x * sin(turn) + to.y * cos(turn)), width: wide, depth: room / wide)
                    guard Plan.fits(c, m.extent), m.free[m.index(at)] >= Maker.gate else { continue }
                    let off = others.map { c.apart($0) }.min()!
                    let w = worth(c) + 0.6 * min(off / (300 * whole), 1) + 0.2 * room / (was.width * was.depth) - (off < 12 * whole ? 3 : 0)
                    if w > best?.0 ?? -.infinity { best = (w, c) }
                }
                if let best { camps.append(best.1) }
                continue
            }
            var best = worth(was) + 0.01
            for _ in 0..<70 {
                var c = was
                let turn = d.uniform(-0.2, 0.2), s = sin(turn), k = cos(turn)
                c.face = SIMD2(was.face.x * k - was.face.y * s, was.face.x * s + was.face.y * k)
                c.at += (was.face * d.uniform(-70, 30) + was.along * d.uniform(-60, 60)) * whole
                guard Plan.fits(c, m.extent), others.allSatisfy({ let now = c.apart($0); return now > 350 * whole || now >= was.apart($0) }) else { continue }
                if sides == 2 {
                    let o = camps[1 - i], between = abs(simd_dot(c.at + c.face * c.depth / 2 - o.at - o.face * o.depth / 2, axis))
                    guard between < 600 * whole else { continue }
                }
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
