import Foundation
import simd

/// Random numbers from a seed, the same on every run.
package struct Dice: Codable {
    private var a: UInt64
    package init(_ seed: UInt32, _ stream: UInt32 = 0) { a = (UInt64(seed) << 32 | UInt64(stream)) &* 0x9E37_79B9_7F4A_7C15 &+ 0x632B_E59B_D9B4_E019 }
    package mutating func bits() -> UInt64 {
        a = a &+ 0x9E37_79B9_7F4A_7C15
        var z = a
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    package mutating func uniform() -> Float { Float(bits() >> 40) * (1 / 16_777_216) }
    package mutating func uniform(_ a: Float, _ b: Float) -> Float { a + (b - a) * uniform() }
    package mutating func below(_ n: Int) -> Int { Int(bits() >> 33) % max(n, 1) }
    package mutating func normal() -> Float { (-2 * log(max(uniform(), 1e-7))).squareRoot() * cos(2 * .pi * uniform()) }
}

/// Smooth noise of a seed, -1 to 1.
struct Noise {
    let seed: UInt32
    private func hash(_ x: Int, _ y: Int) -> SIMD2<Float> {
        var h = UInt32(truncatingIfNeeded: x) &* 1_597_334_677 ^ UInt32(truncatingIfNeeded: y) &* 3_812_015_801 ^ seed
        h = (h ^ (h >> 16)) &* 0x45D9_F3B
        h = (h ^ (h >> 16)) &* 0x45D9_F3B
        let a = Float(h ^ (h >> 16)) * (2 * .pi / 4_294_967_296)
        return SIMD2(cos(a), sin(a))
    }
    func at(_ p: SIMD2<Float>) -> Float {
        let i = p.rounded(.down), f = p - i, u = f * f * f * (f * (f * 6 - 15) + 10), x = Int(i.x), y = Int(i.y)
        let a = simd_dot(hash(x, y), f), b = simd_dot(hash(x + 1, y), f - SIMD2(1, 0)), c = simd_dot(hash(x, y + 1), f - SIMD2(0, 1)), d = simd_dot(hash(x + 1, y + 1), f - 1)
        return simd_mix(simd_mix(a, b, u.x), simd_mix(c, d, u.x), u.y) * 1.5
    }
    func fractal(_ p: SIMD2<Float>, _ octaves: Int) -> Float {
        var sum: Float = 0, a: Float = 0.5, q = p
        for _ in 0..<octaves { sum += a * at(q); q = SIMD2(q.x * 1.6 + q.y * 1.2, q.y * 1.6 - q.x * 1.2) + 17.3; a *= 0.5 }
        return sum
    }
}

extension Field {
    package init(seed: UInt32, size: SIMD2<Int>) {
        let grid = size / Field.cell, n = grid.x * grid.y, noise = Noise(seed: seed), dice = Dice(seed, 1)
        _ = dice
        var height = [Float](repeating: 0, count: n), going = height, cover = height, water = height
        for i in 0..<n {
            let p = (SIMD2<Float>(SIMD2(i % grid.x, i / grid.x)) + 0.5) * Float(Field.cell)
            let q = p / 420 + 0.35 * SIMD2(noise.at(p / 300 + 40), noise.at(p / 300 + 90))
            height[i] = 46 + 60 * noise.fractal(q, 5)
            let river = abs(noise.fractal(p / 700 + 200, 3)) * 700
            let bank = Float(smoothstep(10, 90, Double(river)))
            height[i] = 8 + (height[i] - 8) * bank
            water[i] = max(0, 1 - river / 11) * 6
            cover[i] = Float(smoothstep(0.08, 0.2, Double(noise.fractal(p / 160 + 700, 3)))) * bank
        }
        for i in 0..<n {
            let x = i % grid.x, y = i / grid.x, l = height[y * grid.x + max(x - 1, 0)], r = height[y * grid.x + min(x + 1, grid.x - 1)]
            let u = height[max(y - 1, 0) * grid.x + x], d = height[min(y + 1, grid.y - 1) * grid.x + x], slope = simd_length(SIMD2(r - l, d - u)) / Float(2 * Field.cell)
            // Fords every so often along the river.
            let ford = noise.at(SIMD2(Float(x), Float(y)) / 60 + 311) > 0.25
            going[i] = slope > 1 || (water[i] > 0 && !ford) ? 0 : (water[i] > 0 ? 0.4 : 1) / (1 + pow(slope / 0.5, 2)) * (1 - 0.45 * cover[i])
            if water[i] > 0 { cover[i] = 0 }
        }
        self.seed = seed
        landform = .rivers
        self.size = size
        self.grid = grid
        (self.height, self.going, self.cover, self.water) = (height, going, cover, water)
        ways = Ways(size: size, grid: grid, going: going)
        let s = SIMD2<Float>(size), wide = s.y * 0.82, deep = s.x * 0.24
        camps = [Camp(at: s * SIMD2(0.27, 0.5), face: SIMD2(1, 0), width: wide, depth: deep), Camp(at: s * SIMD2(0.73, 0.5), face: SIMD2(-1, 0), width: wide, depth: deep),
                 Camp(at: s * SIMD2(0.5, 0.2), face: SIMD2(0, 1), width: s.x * 0.4, depth: s.y * 0.18), Camp(at: s * SIMD2(0.5, 0.8), face: SIMD2(0, -1), width: s.x * 0.4, depth: s.y * 0.18)]
        var d = Dice(seed, 2)
        // Knolls, well apart.
        for i in (0..<n).filter({ $0 % grid.x % 8 == 4 && $0 / grid.x % 8 == 4 && going[$0] > 0.5 }).sorted(by: { height[$0] > height[$1] }) where places.count < 11 {
            let p = (SIMD2<Float>(SIMD2(i % grid.x, i / grid.x)) + 0.5) * Float(Field.cell)
            if !places.contains(where: { simd_distance($0.at, p) < s.y / 4 }) { places.append(Place(at: p, kind: .height, worth: d.uniform(0.4, 1))) }
        }
        for _ in 0..<(n / 12) {
            let p = SIMD2(d.uniform(), d.uniform()) * s
            if d.uniform() < cover[index(p)] * 0.8 { trees.append(Tree(at: p, size: d.uniform(1.0, 2.2), shade: d.uniform())) }
        }
    }
}

extension Field {
    /// Open, level ground, for trials: what is at stake there is the men and nothing else.
    package init(flat size: SIMD2<Int>) {
        let grid = size / Field.cell, n = grid.x * grid.y, open = [Float](repeating: 1, count: n), none = [Float](repeating: 0, count: n)
        (seed, landform, self.size, self.grid) = (0, .rivers, size, grid)
        (height, going, cover, water) = (none, open, none, none)
        ways = Ways(size: size, grid: grid, going: open)
        let s = SIMD2<Float>(size)
        camps = [(0.25, 0.5, SIMD2<Float>(1, 0)), (0.75, 0.5, SIMD2(-1, 0)), (0.5, 0.2, SIMD2(0, 1)), (0.5, 0.8, SIMD2(0, -1))].map { Camp(at: s * SIMD2($0.0, $0.1), face: $0.2, width: s.y * 0.6, depth: s.x * 0.2) }
    }
}
