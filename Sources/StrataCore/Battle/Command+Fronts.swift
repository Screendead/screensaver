import Foundation
import simd

/// How war is waged from trenches, and in streets.
extension Command {
    /// Whether both sides have dug themselves in, in lines one behind the other.
    var dugIn: Bool { field.setting?.trace.isEmpty == false }
    /// Whether they fight in a city.
    var streets: Bool { field.setting?.trace.isEmpty == true }

    /// Ticks a second whoever looks on sees, so that all goes as fast as it does in life; and in trenches.
    package static let life: Float = 5
    package var cadence: Float? { dugIn ? Campaign.pace : nil }
    /// Whether nothing goes on just now that anybody would miss, and nobody speaks: an army marches up by night; a siege has its quiet days; in a city they make ready for the next house.
    package var idle: Bool {
        guard victor == nil, clock > telling.over else { return false }
        if let eve, time < 0 { return eve.spoken == sides && time < -1.6 }
        if let besieging { return besieging.idle(time) }
        guard streets, let a = campaign?.attack else { return false }
        return a.over.map { time > $0 + 1 } ?? (time < a.opens - 0.8)
    }
    /// What there is to see next, for whoever waits in the dark.
    package var ahead: String {
        guard let s = besieging else { return time < 0 ? "Dawn" : "Later" }
        return s.began != nil ? "An hour later" : time < Siege.day * 1.6 ? s.stand.sally == 1 && time < 27.5 ? "That night" : "The second day" : "The third day"
    }
    /// How high the sun stands over trenches, or a city: 1 at noon, 0 on the horizon. The last attacks upon trenches are made by night.
    package var light: Float? {
        guard field.setting != nil else { return nil }
        return dugIn ? max(0.9 * sin(.pi * (time + 14) / 185), -0.3) : 0.16 + 0.6 * (1 - exp(-time / 80))
    }
}

/// Gas let out of cylinders: it goes with the wind, spreads and thins. It asks nobody whose he is.
package struct Cloud: Codable { package var at: SIMD2<Float>, wide: Float, born: Float
    /// Smoke, not gas: it hides whoever is behind it, and does him no harm.
    package var smoke = false
    /// How thick it still is, 0 to 1.
    package func thick(at time: Float) -> Float { let x = (time - born) / (smoke ? Cloud.lasts * 0.4 : Cloud.lasts); return max(min((time - born) / (smoke ? 0.5 : 1.5), 1) * (1 - x), 0) }
    static let lasts: Float = 22
}
extension Command {
    /// How fast the wind carries it, in units a second: somewhat ahead of the men.
    package static let gale: Float = 46
    func drift(_ dt: Float) {
        for i in clouds.indices { clouds[i].at += field.wind * (clouds[i].smoke ? 1.5 : Command.gale) * dt; clouds[i].wide += 1.5 * dt }
        clouds.removeAll { time - $0.born > Cloud.lasts * ($0.smoke ? 0.4 : 1) }
    }
}

extension Field {
    /// Where whatever drives can go in a city: not where nobody can, nor where there was a house before the battle, whatever has become of it since.
    package var driven: [Bool] {
        var open = (bare.isEmpty ? going : bare).map { $0 > 0 }
        for b in setting?.buildings ?? [] {
            let r = simd_length(b.half) + 2, low = simd_max((b.at - r) / 2, .zero), high = simd_min((b.at + r) / 2, SIMD2<Float>(grid &- 1)), across = SIMD2(-b.way.y, b.way.x)
            guard low.x <= high.x, low.y <= high.y else { continue }
            for y in Int(low.y)...Int(high.y) { for x in Int(low.x)...Int(high.x) {
                let o = (SIMD2(Float(x), Float(y)) + 0.5) * 2 - b.at
                if abs(simd_dot(o, b.way)) <= b.half.x, abs(simd_dot(o, across)) <= b.half.y { open[y * grid.x + x] = false }
            } }
        }
        return open
    }
    /// Whether no house stands between two places, but for the one that either is in.
    package func unwalled(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        guard !built.isEmpty else { return true }
        let far = simd_distance(a, b), way = (b - a) / max(far, 0.01)
        var x: Float = 16
        while x < far - 16 { if built[index(a + way * x)].x > 140 { return false }; x += 7 }
        return true
    }
}

extension Ways {
    /// The next few places from `p` down a map of distances.
    func down(from p: SIMD2<Float>, _ far: UnsafePointer<Float>, reach: Float) -> Route {
        var q = footing(p), route = Route(), gone: Float = 0, at = p
        while gone < reach, far[q] > 0, case let next = onward(q, far), next != q { q = next; gone += simd_distance(at, stand[q]); at = stand[q]; route.append(at) }
        return route
    }
}
