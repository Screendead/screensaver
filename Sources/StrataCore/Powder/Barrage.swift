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
    package var hue: Hue, seed: UInt32
}

/// The gust of air a strike lets out.
package struct Gust { package var strike: Double, at: SIMD3<Double>, drift: SIMD3<Double>, radius: Double, force: Double }

/// Who is thrown at whom, and when. It all follows from the seed, one strike after another without end.
package struct Barrage {
    private var dice: Mulberry, aspect: Double
    private var nextBig = 9.0, nextSmall = 0.9, round = 0, side = 1.0, planned = 0

    /// `aspect`: the width over the height of the widest picture that is taken of it, beyond whose edge a ball is let go.
    package init(seed: UInt32, aspect: Double) {
        dice = Mulberry(seed &* 7717)
        self.aspect = aspect
    }

    private static let pairs: [[(Hue, Hue)]] = [
        [(.cyan, .violet), (.yellow, .pink), (.blue, .magenta), (.green, .cyan), (.pink, .orange)],
        [(.pink, .violet), (.cyan, .green), (.orange, .yellow), (.magenta, .blue), (.red, .yellow), (.cyan, .pink)],
        [(.yellow, .green), (.blue, .cyan), (.red, .magenta), (.violet, .cyan), (.orange, .pink)]]
    private static let big: [[Hue]] = [[.pink, .cyan, .violet, .yellow], [.orange, .blue, .pink, .green], [.cyan, .magenta, .yellow, .blue]]

    /// When the next strike falls.
    package var next: Double { min(nextSmall, nextBig) }

    /// The next strike.
    package mutating func strike() -> (throws: [Throw], gust: Gust) {
        if nextSmall < nextBig - 1.8 {
            let build = max(0, 1 - (nextBig - nextSmall) / 8), s = plan(nextSmall, big: false, build)
            nextSmall += dice.span(0.9, 1.4) * (1 - 0.3 * build)
            return s
        }
        let s = plan(nextBig, big: true, 1)
        round += 1
        nextSmall = nextBig + dice.span(1.3, 1.7)
        nextBig += dice.span(12, 13.5)
        return s
    }

    private mutating func plan(_ T: Double, big: Bool, _ build: Double) -> ([Throw], Gust) {
        let at = big ? SIMD3(dice.span(-0.5, 0.5), dice.span(0.2, 0.6), dice.span(0, 0.6))
                     : SIMD3(side * dice.span(1.0 + 0.7 * build, 3.1), dice.span(-1.2, 1.6), dice.span(-1.6, 2.0))
        side = -side
        let n = big ? 4 : 2, base = dice.next() * 2 * .pi, tilt = dice.span(-0.5, 0.5), speed = big ? 5.6 : dice.span(4, 5)
        let set = Barrage.pairs[round % 3], pair = set[planned % set.count]
        let hues = big ? Barrage.big[round % 3] : dice.next() < 0.5 ? [pair.0, pair.1] : [pair.1, pair.0]
        let r = big ? 0.52 : dice.span(0.22, 0.29) * (1 + 0.25 * build), count = big ? 1_500_000 : Int((300_000 * (r / 0.27) * (r / 0.27)).rounded())
        let ways = (0..<n).map { i in
            let a = base + Double(i) * 2 * .pi / Double(n) + dice.span(-0.3, 0.3), z = big ? (i % 2 == 1 ? 0.3 : -0.3) : (i == 1 ? -tilt : tilt) + dice.span(-0.2, 0.2)
            return simd_normalize(SIMD3(cos(a), sin(a) * 0.85, z)) * speed
        }
        let drift = ways.reduce(.zero, +) / Double(n), axis = simd_normalize(ways[0] - drift)
        let off = big ? 0 : (dice.next() < 0.45 ? dice.span(0.5, 1.1) : dice.span(0, 0.3)) * r
        let lateral = simd_normalize(simd_cross(axis, simd_normalize(SIMD3(dice.next() - 0.5, dice.next() - 0.5, dice.next() - 0.5)))) * off / 2
        planned += 1
        return (ways.enumerated().map { i, v in
            var back = 0.2
            while back < 4, Gaze(at: T - back).sees(at - v * back + SIMD3(0, -0.45 * back * back, 0), r * 1.6, aspect: aspect) { back += 0.02 }
            let gain = big ? 1.0 : dice.span(1, 1.25), shed = dice.span(0.15, 0.35)
            return Throw(strike: T, born: T - back, at: at, velocity: v, drift: drift, aside: i == 0 ? lateral : -lateral, radius: r, count: count,
                         reach: big ? 9 : r * 1.1, gain: gain, spread: big ? 0.75 : 1, rebound: big ? 2.5 : 0.6, shed: shed,
                         hue: hues[i], seed: 1 + UInt32(dice.next() * 1e6))
        }, Gust(strike: T, at: at, drift: drift, radius: r * (big ? 0.9 : 1.3), force: big ? 12 : 18))
    }
}

/// mulberry32: a stream of numbers from one seed.
struct Mulberry {
    private var state: UInt32
    init(_ seed: UInt32) { state = seed }
    mutating func next() -> Double {
        state &+= 0x6D2B79F5
        var t = (state ^ state >> 15) &* (1 | state)
        t = (t &+ (t ^ t >> 7) &* (61 | t)) ^ t
        return Double(t ^ t >> 14) / 4294967296
    }
    mutating func span(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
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
        let e = x - eye, z = simd_dot(e, forward), m = r * 2.2
        return z >= -r && abs(simd_dot(e, right)) - m < z * aspect * 0.5 / Gaze.focal && abs(simd_dot(e, up)) - m < z * 0.5 / Gaze.focal
    }
}
