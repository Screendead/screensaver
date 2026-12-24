import Foundation
import simd

// Water: how it runs off the land and wears it down, the streams it gathers in, and where it stands.
extension Maker {
    private static let steps: [(Int, Int, Float)] = [(1, 0, 1), (0, 1, 1), (-1, 0, 1), (0, -1, 1), (1, 1, 0.7071), (-1, 1, 0.7071), (-1, -1, 0.7071), (1, -1, 0.7071)]

    /// Finds the way down from every cell to the field's edge or the sea, filling hollows as it goes, so that all of it drains.
    func drain() {
        let h = h, g = g, n = g.x * g.y, order = Sheet<Int32>(n, 0), to = Sheet<Int32>(n, -1), flow = Sheet<Float>(n, cell * cell)
        var low = Float.infinity, high = -Float.infinity
        for i in 0..<n { low = min(low, h[i]); high = max(high, h[i]) }
        // Cells wait in bins by height, first come first served, which is all the order that is needed.
        let bins = 8192, fit = Float(bins - 1) / max(high - low + 1, 1), first = Sheet<Int32>(bins, -1), last = Sheet<Int32>(bins, -1), next = Sheet<Int32>(n, -1), state = Sheet<UInt8>(n, 0)
        @inline(__always) func push(_ c: Int, _ b: Int) {
            if first[b] < 0 { first[b] = Int32(c) } else { next[Int(last[b])] = Int32(c) }
            last[b] = Int32(c)
            state[c] = 1
        }
        @inline(__always) func bin(_ z: Float) -> Int { min(max(Int((z - low) * fit), 0), bins - 1) }
        for y in 0..<g.y { for x in 0..<g.x {
            let c = y * g.x + x
            if x == 0 || y == 0 || x == g.x - 1 || y == g.y - 1 || h[c] <= sea { to[c] = Int32(c); push(c, bin(h[c])) }
        } }
        var count = 0, luck: UInt32 = 0x9E37_79B9 ^ UInt32(n)
        let least = 0.0015 * cell
        Maker.steps.withUnsafeBufferPointer { steps in
            for b in 0..<bins {
                while first[b] >= 0 {
                    let c = Int(first[b]), x = c % g.x, y = c / g.x, z = h[c], out = to[c] == Int32(c)
                    first[b] = next[c]
                    state[c] = 2
                    order[count] = Int32(c)
                    count += 1
                    var best = to[c], most: Float = 0
                    for k in 0..<8 {
                        let (dx, dy, near) = steps[k], u = x + dx, v = y + dy
                        guard u >= 0, v >= 0, u < g.x, v < g.y else { continue }
                        let q = v * g.x + u
                        if state[q] == 2 {
                            // The steepest way down, give or take, or every valley would run along the grid.
                            luck = luck &* 1_664_525 &+ 1_013_904_223
                            let s = (z - h[q]) * near * (0.75 + Float(luck >> 24) * (0.5 / 256))
                            if s > most { (most, best) = (s, Int32(q)) }
                        } else if state[q] == 0 {
                            to[q] = Int32(c)
                            if h[q] < z + least { h[q] = z + least }
                            push(q, max(b, bin(h[q])))
                        }
                    }
                    if !out { to[c] = best }
                }
            }
        }
        for i in stride(from: n - 1, through: 0, by: -1) { let c = Int(order[i]), t = Int(to[c]); if t != c { flow[t] += flow[c] } }
        (self.order, self.to, self.flow) = (order, to, flow)
    }

    /// Streams cut down as fast as their fall and the root of their flow, `k` in all and less where `hard` says; no slope is left steeper than `repose`.
    func erode(_ steps: Int, _ k: Float, lift: ((SIMD2<Float>) -> Float)? = nil, hard: ((SIMD2<Float>, Float) -> Float)? = nil, repose: Float = 1.6) {
        let n = g.x * g.y, wide = g.x, rise = lift.map { f in let s = Sheet<Float>(n, 0); for i in 0..<n { s[i] = f(spot(i % wide, i / wide)) }; return s }
        for _ in 0..<steps {
            drain()
            let h = h, order = order, to = to, flow = flow
            for i in 0..<n {
                let c = Int(order[i]), t = Int(to[c])
                guard t != c else { continue }
                let apart = abs(t - c) == 1 || abs(t - c) == wide ? cell : cell * 1.4142
                var f = k * flow[c].squareRoot() / apart
                if let hard { f *= hard(spot(c % wide, c / wide), h[c]) }
                let z = (h[c] + (rise?[c] ?? 0) + f * h[t]) / (1 + f)
                h[c] = min(z, h[t] + repose * apart)
            }
        }
    }

    // MARK: streams

    /// The streams that drain more than `least` square units, the longest first; each ends in a longer one, in standing water, or at the edge.
    func trace(_ least: Float) {
        drain()
        let n = g.x * g.y, wide = g.x, fed = Sheet<Bool>(n, false), far = Sheet<Float>(n, 0), taken = Sheet<Bool>(n, false)
        for i in 0..<n {
            let c = Int(order[i]), t = Int(to[c])
            if t != c { far[c] = far[t] + (abs(t - c) == 1 || abs(t - c) == wide ? cell : cell * 1.4142); if flow[c] > least { fed[t] = true } }
        }
        let heads = (0..<n).filter { flow[$0] > least && !fed[$0] }.sorted { far[$0] != far[$1] ? far[$0] > far[$1] : $0 < $1 }
        for head in heads {
            var c = head, course = [spot(c % wide, c / wide)], half: [Float] = [0.8], ends = false
            while !ends, to[c] != Int32(c) {
                taken[c] = true
                c = Int(to[c])
                ends = taken[c] || shore[index(spot(c % wide, c / wide))] > 1
                course.append(spot(c % wide, c / wide))
                half.append(min(0.3 + 0.0062 * flow[c].squareRoot(), 9))
            }
            guard Float(course.count) * cell > 90 else { continue }
            // It winds a little, most where the land gives it no direction.
            let l = Float(course.count)
            for i in course.indices { let p = course[i], e = min(Float(i), l - 1 - Float(i)); course[i] += SIMD2(noise.at(p / 58 + 60), noise.at(p / 58 + 15)) * 17 * swell(0, 30, e) }
            let s = Field.Stream(course: Maker.eased(course, 24), half: half).even(4)
            // No brook runs through what an army has at its back.
            guard s.course.allSatisfy({ p in plan.camps.prefix(plan.sides).allSatisfy { simd_distance($0.seat, p) > 84 * extent.x / 1728 } }) else { continue }
            streams.append(s)
            lay(s)
        }
    }

    /// A line with its corners worn off, its ends where they were.
    static func eased(_ line: [SIMD2<Float>], _ passes: Int) -> [SIMD2<Float>] {
        var a = line
        guard a.count > 2 else { return a }
        for _ in 0..<passes {
            var last = a[0]
            for i in 1..<(a.count - 1) { let here = a[i]; a[i] = here * 0.5 + (last + a[i + 1]) * 0.25; last = here }
        }
        return a
    }

    /// Puts a stream into the land: its bed, its banks, which men can walk down, and its water.
    func lay(_ s: Field.Stream, bank: Float = 0.3) {
        let h = h, shore = s.lava ? lava : shore
        var z = Float.infinity
        let bed = s.course.map { p -> Float in z = min(z, height(p)); return z }
        for i in 1..<max(s.course.count, 1) {
            let wide = max(s.half[i - 1], s.half[i])
            along(s.course[i - 1], s.course[i], wide + 26) { c, d, t in
                let e = d - (s.half[i - 1] + (s.half[i] - s.half[i - 1]) * t), z = bed[i - 1] + (bed[i] - bed[i - 1]) * t
                h[c] = min(h[c], z + 0.4 + max(e, 0) * bank + max(e - 14, 0) * 1.5)
                if -e > shore[c] { shore[c] = -e }
            }
        }
        if s.lava { molten = true }
    }

    // MARK: standing water

    /// Labels the cells for which `f` holds by the piece of ground they belong to, and says how many cells each piece has. The first label is 1.
    func pieces(_ f: (Int) -> Bool) -> (Sheet<Int32>, [Int]) {
        let n = grid.x * grid.y, wide = grid.x, label = Sheet<Int32>(n, 0)
        var sizes = [0], stack: [Int32] = []
        for i in 0..<n { label[i] = f(i) ? -1 : 0 }
        for i in 0..<n where label[i] < 0 {
            let l = Int32(sizes.count)
            var size = 0
            label[i] = l
            stack.append(Int32(i))
            while let c32 = stack.popLast() {
                let c = Int(c32), x = c % wide
                size += 1
                if x > 0, label[c - 1] < 0 { label[c - 1] = l; stack.append(c32 - 1) }
                if x < wide - 1, label[c + 1] < 0 { label[c + 1] = l; stack.append(c32 + 1) }
                if c >= wide, label[c - wide] < 0 { label[c - wide] = l; stack.append(c32 - Int32(wide)) }
                if c + wide < n, label[c + wide] < 0 { label[c + wide] = l; stack.append(c32 + Int32(wide)) }
            }
            sizes.append(size)
        }
        return (label, sizes)
    }

    /// The sea comes in over all that lies below it. Islets and ponds too small to matter are gone.
    func flood() {
        guard sea > -.infinity else { return }
        let h = h, sea = sea, n = grid.x * grid.y
        let (land, lands) = pieces { h[$0] > sea }
        for i in 0..<n where land[i] > 0 && lands[Int(land[i])] < 260 { h[i] = sea - 1 }
        let (pond, ponds) = pieces { h[$0] <= sea }
        for i in 0..<n where pond[i] > 0 && ponds[Int(pond[i])] < 160 { h[i] = sea + 0.6 }
        // Every cell learns the nearest place of the shore from its neighbours: forth over the field, and back.
        let wide = grid.x, high = grid.y, near = Sheet<SIMD2<Float>>(n, SIMD2(1e5, 1e5))
        for y in 1..<(high - 1) { for x in 1..<(wide - 1) {
            let c = y * wide + x, z = h[c] - sea, wet = z <= 0
            guard wet != (h[c - 1] <= sea) || wet != (h[c + 1] <= sea) || wet != (h[c - wide] <= sea) || wet != (h[c + wide] <= sea) else { continue }
            let slope = SIMD2(h[c + 1] - h[c - 1], h[c + wide] - h[c - wide]) * 0.5
            let off = slope * (z / max(simd_length_squared(slope), 1e-4)), far = simd_length(off)
            near[c] = SIMD2(Float(x), Float(y)) - (far > 1 ? off / far : off)
        } }
        @inline(__always) func hear(_ c: Int, _ p: SIMD2<Float>, _ q: Int) { if simd_distance_squared(near[q], p) < simd_distance_squared(near[c], p) { near[c] = near[q] } }
        for y in 0..<high {
            for x in 0..<wide {
                let c = y * wide + x, p = SIMD2(Float(x), Float(y))
                if x > 0 { hear(c, p, c - 1) }
                if y > 0 { hear(c, p, c - wide); if x > 0 { hear(c, p, c - wide - 1) }; if x < wide - 1 { hear(c, p, c - wide + 1) } }
            }
            for x in stride(from: wide - 2, through: 0, by: -1) { hear(y * wide + x, SIMD2(Float(x), Float(y)), y * wide + x + 1) }
        }
        for y in stride(from: high - 1, through: 0, by: -1) {
            for x in stride(from: wide - 1, through: 0, by: -1) {
                let c = y * wide + x, p = SIMD2(Float(x), Float(y))
                if x < wide - 1 { hear(c, p, c + 1) }
                if y < high - 1 { hear(c, p, c + wide); if x > 0 { hear(c, p, c + wide - 1) }; if x < wide - 1 { hear(c, p, c + wide + 1) } }
            }
            for x in 1..<wide { hear(y * wide + x, SIMD2(Float(x), Float(y)), y * wide + x - 1) }
        }
        for y in 0..<high { for x in 0..<wide {
            let c = y * wide + x, d = min(simd_distance(near[c], SIMD2(Float(x), Float(y))) * Float(Field.cell), 64)
            shore[c] = max(shore[c], h[c] <= sea ? d : -d)
        } }
    }
}

extension Field.Stream {
    /// The same course in steps of `apart` units.
    func even(_ apart: Float) -> Field.Stream {
        guard course.count > 1 else { return self }
        var s = self, left: Float = 0
        (s.course, s.half) = ([course[0]], [half[0]])
        for i in 1..<course.count {
            let far = simd_distance(course[i - 1], course[i])
            var at = apart - left
            while at <= far {
                let t = at / max(far, 1e-6)
                s.course.append(course[i - 1] + (course[i] - course[i - 1]) * t)
                s.half.append(half[i - 1] + (half[i] - half[i - 1]) * t)
                at += apart
            }
            left = far - (at - apart)
        }
        return s
    }
}
