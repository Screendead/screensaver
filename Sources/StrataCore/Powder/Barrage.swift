import Foundation
import simd

/// One ball of powder and the strike it is thrown for.
package struct Throw {
    /// When it meets the others, and when it is let go, still out of sight: seconds from the beginning.
    package var strike: Double, born: Double
    /// The place of the strike; its velocity there, and that of all who meet there taken together; and how far it passes the place by.
    package var at: SIMD3<Double>, velocity: SIMD3<Double>, drift: SIMD3<Double>, aside: SIMD3<Double>
    package var radius: Double, count: Int
    /// How far from the axis of the ball it meets it is still struck; how hard it is thrown, how wide, and how far back; and how much of it is shed in flight.
    package var reach: Double, gain: Double, spread: Double, rebound: Double, shed: Double
    /// How many of its clumps leave as jets, and how many of its grains are heavy.
    package var jets: Double, grit: Double
    /// Where more than two meet: the way out of the plane they meet in, and how much of the half of it that each comes from is its own. 1 for two, who have it all.
    package var plane: SIMD3<Double>, share: Double
    package var hue: Hue, seed: UInt32
}

/// The gust of air a strike lets out.
package struct Gust { package var strike: Double, at: SIMD3<Double>, drift: SIMD3<Double>, radius: Double, force: Double }

package struct Burst { package var time: Double, balls: [Throw], gust: Gust, great: Bool }

/// Who is thrown at whom, and when, without end: acts of some ten seconds, each with colours and a pace of its own, that lead up to a great strike of three
/// to five balls. It all follows from the seed. Every reel of ten minutes is drawn afresh from its number, so that any moment can be come back to at once.
package struct Barrage {
    package static let reel = 600.0
    /// How long a ball's dust can still be about after its strike: from five seconds on it ages ever faster (Shaders/Powder/Grains.metal). And the most grains
    /// there can be at once, for that long.
    package static let lingers = 7.5, room = 19_000_000
    /// The widest picture a throw is good for. Whether one is thrown may not hang on the displays there are, or the same seed would go another way on others.
    private static let widest = 3.6
    private let seed: UInt32, aspect: Double
    private var dice: Dice, number: Int
    /// The rest of the act, never empty, and when it ends.
    private var ahead: [Burst] = [], end: Double
    private var side = 1.0, root = Hue(0), worn: [(Hue, Hue)] = [], last = Figure.clash

    /// From the first act that is not over by `time`. `aspect`: the width over the height of the widest picture that is taken of it, beyond whose edge a ball is let go.
    package init(seed: UInt32, aspect: Double, from time: Double = 0) {
        (self.seed, self.aspect) = (seed, aspect)
        number = Int(time / Barrage.reel)
        end = Double(number) * Barrage.reel
        dice = Dice(seed, UInt32(number))
        open()
        repeat { act() } while end < time
        while next < time { _ = burst() }
    }
    private mutating func open() {
        dice = Dice(seed, UInt32(truncatingIfNeeded: number))
        (side, root, worn, last) = (1, Hue(dice.span(0, 10)), [], .clash)
    }

    /// When the next strike falls.
    package var next: Double { ahead[0].time }
    package mutating func burst() -> Burst {
        let s = ahead.removeFirst()
        if ahead.isEmpty { act() }
        return s
    }

    private enum Figure: CaseIterable { case clash, graze, hammer, trio, lens, flurry }

    /// Plans the next act: strikes from just after the last great one up to the next.
    private mutating func act() {
        let begin = end, left = Double(number + 1) * Barrage.reel - begin
        // The last act of a reel ends as it does.
        end = left > 32 ? begin + dice.span(9.5, 15) : left > 17 ? begin + left / 2 : begin + left
        ahead = []
        let hues = palette(), haste = dice.span(0.85, 1.2), size = dice.span(0.9, 1.15)
        // It answers the great strike at once, while the cloud of that still hangs, and hurries again towards the next.
        var t = begin + dice.span(0.75, 1.0)
        while t < end - 1.05 {
            let calm = min(max((t - begin - 2) / 3, 0), 1) * min(max((end - t) / 5, 0), 1)
            ahead += figure(t, hues, size * (1.1 - 0.15 * calm))
            t = ahead.last!.time + dice.span(0.62, 0.85) * haste + 0.42 * calm * dice.span(0.6, 1.3)
        }
        ahead.append(great(end, hues))
        if left <= 17 {
            number += 1
            open()
        }
    }

    /// Five hues that go together, some way round the wheel from the last act's.
    private mutating func palette() -> [Hue] {
        let was = root
        repeat { root = Hue(dice.span(0, 10)) } while root.away(from: was) < 1.5
        let ways: [[Double]] = [[0, 2, 4, 6, 8], [0, 1.2, 2.4, 5.1, 6.3], [0, 1.6, 3.3, 5, 6.6], [0, 1.3, 4.4, 5.8, 8.4]], way = ways[dice.below(ways.count)]
        return way.map { Hue(root.at + $0 + dice.span(-0.25, 0.25)) }
    }
    /// Two of the act's that liven each other, and that did not meet just now.
    private mutating func pair(_ hues: [Hue]) -> (Hue, Hue) {
        var all: [(Hue, Hue)] = []
        for a in hues { for b in hues where a.livens(b) { all.append((a, b)) } }
        let fresh = all.filter { p in !worn.contains { $0.0 == p.0 && $0.1 == p.1 || $0.0 == p.1 && $0.1 == p.0 } }
        let ring = all.isEmpty ? ring(2, hues) : [], p = !fresh.isEmpty ? fresh[dice.below(fresh.count)] : all.isEmpty ? (ring[0], ring[1]) : all[dice.below(all.count)]
        worn = worn.suffix(2) + [p]
        return p
    }
    /// `n` hues round a ring, no two alike, whose neighbours all liven each other: the act's own as far as they can, and others from round the wheel.
    private mutating func ring(_ n: Int, _ hues: [Hue]) -> [Hue] {
        let all = dice.shuffled(hues) + dice.shuffled((0..<20).map { Hue(root.at + Double($0) / 2) })
        func grown(_ ring: [Hue]) -> [Hue]? {
            if ring.count == n { return ring[n - 1].livens(ring[0]) ? ring : nil }
            for h in all where ring.allSatisfy({ $0.away(from: h) > 0.9 }) && ring.last?.livens(h) != false {
                if let whole = grown(ring + [h]) { return whole }
            }
            return nil
        }
        return grown([]) ?? Array(hues.prefix(n))
    }

    /// One of the lesser strikes, or a flurry of them.
    private mutating func figure(_ t: Double, _ hues: [Hue], _ size: Double) -> [Burst] {
        var f = last
        repeat { f = [.clash, .clash, .clash, .graze, .graze, .hammer, .hammer, .trio, .lens, .lens, .flurry][dice.below(11)] } while f == last && f != .clash
        last = f
        side = -side
        let at = SIMD3(side * dice.span(0.9, 2.9), dice.span(-1.0, 1.5), dice.span(-1.5, 1.8)), r = dice.span(0.22, 0.29) * size
        switch f {
        case .clash: return [two(t, at, pair(hues), r, r, off: dice.span(0, 0.3))]
        case .graze: return [two(t, at, pair(hues), r, r, off: dice.span(0.6, 1.15))]
        case .hammer: return [two(t, at, pair(hues), r * 1.4, r * 0.8, off: dice.span(0, 0.5))]
        case .lens: return [two(t, SIMD3(at.x * 0.7, at.y * 0.8, at.z), pair(hues), r, r, off: dice.span(0, 0.6), past: true)]
        case .trio: return [many(t, at, ring(3, hues), r, speed: dice.span(4.2, 5.2), lean: 0.6)]
        case .flurry:
            let n = 3 + dice.below(3), a = dice.span(0, 2 * .pi), step = SIMD3(cos(a), sin(a) * 0.6, dice.span(-0.4, 0.4)) * 0.85, p = (pair(hues), pair(hues)), gap = dice.span(0.15, 0.24)
            return (0..<n).map { i in two(t + Double(i) * gap, at * 0.6 + step * (Double(i) - Double(n - 1) / 2), i % 2 == 0 ? p.0 : p.1, r * 0.68, r * 0.68, off: dice.span(0, 0.5)) }
        }
    }

    /// Two that meet head on, `off` of a radius past each other's middle. `past`: one of them comes from behind the camera, close by it.
    private mutating func two(_ t: Double, _ at: SIMD3<Double>, _ hues: (Hue, Hue), _ r: Double, _ s: Double, off: Double, past: Bool = false) -> Burst {
        let g = Gaze(at: t)
        for _ in 0..<50 {
            let speed = dice.span(4, 5.2), a = dice.span(0, 2 * .pi), lean = dice.span(-0.6, 0.6)
            var v = [SIMD3(cos(a), sin(a) * 0.85, lean), SIMD3(-cos(a), -sin(a) * 0.85, -lean) + dice.within(0.3)].map { simd_normalize($0) * speed }
            if past {
                let lens = g.eye + g.forward * 0.4 + (g.right * cos(a) * 1.25 + g.up * sin(a)) * dice.span(1.1, 1.5)
                v[0] = simd_normalize(at - lens) * speed * 1.15
                v[1] = simd_normalize(g.right * -cos(a + 0.5) * dice.span(0.6, 1.4) + g.up * -sin(a + 0.5) + g.forward * -0.35) * speed
            }
            // The lighter is thrown about by the heavier.
            let (m, n) = (r * r * r, s * s * s), drift = (v[0] * m + v[1] * n) / (m + n), axis = simd_normalize(v[0] - v[1])
            let lateral = simd_normalize(simd_cross(axis, simd_normalize(dice.within(1) + SIMD3(0, 0, 1e-3)))) * off * (r + s) / 4
            guard let b0 = begins(t, at, v[0], r), let b1 = begins(t, at, v[1], s) else { continue }
            let balls = [(v[0], lateral, r, s, hues.0, b0), (v[1], -lateral, s, r, hues.1, b1)].map { v, aside, own, other, hue, born in
                Throw(strike: t, born: born, at: at, velocity: v, drift: drift, aside: aside, radius: own, count: grains(own), reach: other * 1.1, gain: dice.span(1, 1.25), spread: 1,
                      rebound: 0.66, shed: dice.span(0.15, 0.35), jets: 0.08, grit: 0.05, plane: axis, share: 1, hue: hue, seed: 1 + UInt32(dice.below(1_000_000)))
            }
            return Burst(time: t, balls: balls, gust: Gust(strike: t, at: at, drift: drift, radius: (r + s) * 0.65, force: 18), great: false)
        }
        // Nowhere for one of them to come from unseen: straight from either side.
        return many(t, SIMD3(0, at.y, 0), [hues.0, hues.1, hues.0], r, speed: 4.5, lean: 0)
    }

    /// Several that meet in a plane which nearly faces the camera, each with a wedge of it to burst into, so that none hides another.
    private mutating func many(_ t: Double, _ at: SIMD3<Double>, _ hues: [Hue], _ r: Double, speed: Double, lean: Double, great: Bool = false) -> Burst {
        let g = Gaze(at: t), n = hues.count
        var lean = lean
        while true {
            let normal = simd_normalize(simd_normalize(g.eye - at) + (g.right * dice.span(-1, 1) + g.up * dice.span(-1, 1)) * lean)
            // What falls would cover a ball that came from straight below: at a great strike that way lies between two.
            let turn = great ? .pi / 2 + (1 + dice.span(-0.4, 0.4)) * .pi / Double(n) : dice.span(0, 2 * .pi)
            let across = simd_normalize(simd_cross(SIMD3(0, 1, 0), normal)), over = simd_cross(normal, across)
            let v = (0..<n).map { i in
                let a = turn + (Double(i) + dice.span(-0.12, 0.12)) * 2 * .pi / Double(n)
                return simd_normalize(across * cos(a) + over * sin(a) + normal * dice.span(-0.12, 0.12)) * speed * dice.span(0.96, 1.04)
            }
            let drift = v.reduce(.zero, +) / Double(n), born = v.compactMap { begins(t, at, $0, r) }
            lean *= 0.8
            guard born.count == n else { continue }
            let balls = (0..<n).map { i in
                Throw(strike: t, born: born[i], at: at, velocity: v[i], drift: drift, aside: .zero, radius: r, count: great ? grains(r) * 4 / 3 : grains(r), reach: 9,
                      gain: 1, spread: great ? 0.75 : 0.9, rebound: great ? 2.75 : 1.5, shed: dice.span(0.15, 0.35), jets: great ? 0.03 : 0.08, grit: great ? 0.012 : 0.05, plane: normal, share: 2 / Double(n), hue: hues[i],
                      seed: 1 + UInt32(dice.below(1_000_000)))
            }
            return Burst(time: t, balls: balls, gust: Gust(strike: t, at: at, drift: drift, radius: r * (great ? 0.9 : 1.3), force: great ? 12 : 16), great: great)
        }
    }
    private mutating func great(_ t: Double, _ hues: [Hue]) -> Burst {
        let n = [4, 4, 4, 3, 5][dice.below(5)]
        return many(t, SIMD3(dice.span(-0.7, 0.7), dice.span(0, 0.6), dice.span(-0.3, 0.8)), ring(n, hues), dice.span(0.46, 0.54) * (n == 5 ? 0.92 : n == 3 ? 1.1 : 1),
                    speed: dice.span(5.2, 6), lean: 0.35, great: true)
    }

    private func grains(_ r: Double) -> Int { Int(300_000 * (r / 0.27) * (r / 0.27)) }
    /// When a ball is let go that is to be at a place at a time: just out of sight, or nil if it would come from the depth of a picture.
    private func begins(_ t: Double, _ at: SIMD3<Double>, _ v: SIMD3<Double>, _ r: Double) -> Double? {
        var born: Double?
        for back in stride(from: 0.2, to: 3.4, by: 0.02) {
            let g = Gaze(at: t - back), x = at - v * back + SIMD3(0, -0.45 * back * back, 0)
            if born == nil, !g.sees(x, r * 1.6, aspect: aspect) { born = t - back }
            if !g.sees(x, r * 1.6, aspect: Barrage.widest) { return born }
        }
        return nil
    }
}

private extension Dice {
    mutating func span(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(uniform()) }
    mutating func within(_ r: Double) -> SIMD3<Double> { SIMD3(span(-r, r), span(-r, r), span(-r, r)) }
    mutating func shuffled<T>(_ a: [T]) -> [T] {
        var a = a
        for i in stride(from: a.count - 1, to: 0, by: -1) { a.swapAt(i, below(i + 1)) }
        return a
    }
}

/// Where the camera is at a time, and which way it looks: always at the middle of the air, swaying about it.
package struct Gaze {
    package let eye: SIMD3<Double>, right: SIMD3<Double>, up: SIMD3<Double>, forward: SIMD3<Double>
    /// In picture heights.
    package static let focal = 1.55

    package init(at t: Double) {
        let a = 0.32 * sin(t * 0.083 + 0.4), b = 0.10 * sin(t * 0.061 + 1.0), d = 8.8 + 0.5 * sin(t * 0.047), roll = 0.035 * sin(t * 0.07)
        eye = SIMD3(d * sin(a) * cos(b), d * sin(b), d * cos(a) * cos(b))
        forward = simd_normalize(-eye)
        let level = simd_normalize(simd_cross(forward, SIMD3(0, 1, 0))), over = simd_cross(level, forward)
        right = level * cos(roll) + over * sin(roll)
        up = over * cos(roll) - level * sin(roll)
    }
    /// Whether any of a ball at `x`, `r` across either way and its tail with it, could be in a picture of this shape.
    package func sees(_ x: SIMD3<Double>, _ r: Double, aspect: Double) -> Bool {
        let e = x - eye, z = simd_dot(e, forward), half = max(z, 0) * 0.5 / Gaze.focal, m = r * 2.2
        return z >= -r && abs(simd_dot(e, right)) - m < half * aspect && abs(simd_dot(e, up)) - m < half
    }
}
