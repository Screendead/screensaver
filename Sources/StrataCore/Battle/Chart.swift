import Foundation
import simd

/// A side's map of the war in squares of 32 units: where its own strength lies and where it believes its enemies' does, counted in
/// battalions, near by and over a wider country, and where their guns can reach.
final class Chart {
    static let square: Float = 32
    let size: SIMD2<Int>
    /// Own strength near and wide, enemy strength near and wide, enemy fire.
    static let layers = 5
    let maps: UnsafeMutablePointer<Float>
    private let count: Int

    init(_ field: SIMD2<Int>) {
        size = SIMD2((field.x + 31) / 32, (field.y + 31) / 32)
        count = size.x * size.y
        maps = .allocate(capacity: count * Chart.layers)
        maps.initialize(repeating: 0, count: count * Chart.layers)
    }
    deinit { maps.deallocate() }

    var data: Data {
        get { Data(bytes: maps, count: count * Chart.layers * 4) }
        set { _ = newValue.copyBytes(to: UnsafeMutableRawBufferPointer(start: maps, count: count * Chart.layers * 4)) }
    }
    func clear() { maps.update(repeating: 0, count: count * Chart.layers) }
    @inline(__always) func put(_ layer: Int, _ at: SIMD2<Float>, _ x: Float) {
        let c = simd_clamp(SIMD2(whole: at / Chart.square), .zero, size &- 1)
        maps[layer * count + c.y * size.x + c.x] += x
    }
    func spread() {
        for l in [(0, 1), (2, 3)] { (maps + l.1 * count).update(from: maps + l.0 * count, count: count) }
        for (l, reach) in [(0, 1.6), (1, 5), (2, 1.6), (3, 5), (4, 3)] as [(Int, Float)] { Chart.blur(maps + l * count, size, reach) }
    }
    /// Each value spreads as exp(-distance / reach) each way, and is still itself where it began.
    static func blur(_ m: UnsafeMutablePointer<Float>, _ size: SIMD2<Int>, _ reach: Float) {
        let a = exp(-1 / reach), w = size.x, h = size.y
        for y in 0..<h {
            let r = m + y * w
            var left: Float = 0
            // Forward keeps what came from the left; backward adds what comes from the right.
            withUnsafeTemporaryAllocation(of: Float.self, capacity: w) { from in
                for x in 0..<w { left = left * a + r[x]; from[x] = left }
                var right: Float = 0
                for x in stride(from: w - 1, through: 0, by: -1) { let v = r[x]; r[x] = from[x] + right * a; right = right * a + v }
            }
        }
        withUnsafeTemporaryAllocation(of: Float.self, capacity: w * h + w) { from in
            for x in 0..<w { from[x] = m[x] }
            for y in 1..<h { for x in 0..<w { from[y * w + x] = from[(y - 1) * w + x] * a + m[y * w + x] } }
            let below = from.baseAddress! + w * h
            for x in 0..<w { below[x] = 0 }
            for y in stride(from: h - 1, through: 0, by: -1) { for x in 0..<w { let v = m[y * w + x]; m[y * w + x] = from[y * w + x] + below[x] * a; below[x] = below[x] * a + v } }
        }
    }
    /// All layers at a place, between the middles of four squares.
    @inline(__always) func read(_ at: SIMD2<Float>) -> SIMD8<Float> {
        let q = simd_clamp(at / Chart.square - 0.5, .zero, SIMD2<Float>(size &- 1)), i = simd_min(SIMD2(whole: q), size &- 2), f = q - SIMD2<Float>(i)
        let wa = (1 - f.x) * (1 - f.y), wb = f.x * (1 - f.y), wc = (1 - f.x) * f.y, wd = f.x * f.y
        var out = SIMD8<Float>(), p = maps + i.y * size.x + i.x
        for l in 0..<Chart.layers {
            out[l] = p[0] * wa + p[1] * wb + p[size.x] * wc + p[size.x + 1] * wd
            p += count
        }
        return out
    }
}

/// What the staffs know of the lie of the land, by squares of the staff's map: the same for every side, and it does not change.
final class Lie {
    let squares: SIMD2<Int>
    /// Height, how far a place stands above the country round it, trees, and how fast men cross.
    let height: UnsafeMutablePointer<Float>, prominence: UnsafeMutablePointer<Float>, cover: UnsafeMutablePointer<Float>, going: UnsafeMutablePointer<Float>, wet: UnsafeMutablePointer<Float>
    init(_ field: Field) {
        let squares = field.size / Field.square, n = squares.x * squares.y, k = Field.square / Field.cell
        self.squares = squares
        func pooled(_ m: [Float]) -> UnsafeMutablePointer<Float> {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: n)
            for s in 0..<n {
                var sum: Float = 0
                for y in 0..<k { for x in 0..<k { sum += m[(s / squares.x * k + y) * field.grid.x + s % squares.x * k + x] } }
                p[s] = sum / Float(k * k)
            }
            return p
        }
        height = pooled(field.height)
        cover = pooled(field.cover)
        going = pooled(field.going)
        wet = pooled(field.water)
        prominence = .allocate(capacity: n)
        let weight = UnsafeMutablePointer<Float>.allocate(capacity: n)
        for s in 0..<n { prominence[s] = height[s]; weight[s] = 1 }
        Chart.blur(prominence, squares, 6)
        Chart.blur(weight, squares, 6)
        for s in 0..<n { prominence[s] = height[s] - prominence[s] / weight[s] }
        weight.deallocate()
    }
    deinit { for p in [height, prominence, cover, going, wet] { p.deallocate() } }
    @inline(__always) func square(_ p: SIMD2<Float>) -> Int {
        let c = simd_clamp(SIMD2(whole: p / Float(Field.square)), .zero, squares &- 1)
        return c.y * squares.x + c.x
    }
}

extension SIMD2<Int> {
    /// What `SIMD2<Int>(p)` gives, forty times as fast.
    @inline(__always) init(whole p: SIMD2<Float>) { self.init(Int(p.x), Int(p.y)) }
}
