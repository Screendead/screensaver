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
    mutating func span(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(uniform()) }
    package mutating func below(_ n: Int) -> Int { Int(bits() >> 33) % max(n, 1) }
    package mutating func normal() -> Float { (-2 * log(max(uniform(), 1e-7))).squareRoot() * cos(2 * .pi * uniform()) }
}

/// Smooth noise of a seed, -1 to 1.
struct Noise {
    let seed: UInt32
    @inline(__always) private func pull(_ x: Int32, _ y: Int32, _ f: SIMD2<Float>) -> Float {
        var h = UInt32(bitPattern: x) &* 1_597_334_677 ^ UInt32(bitPattern: y) &* 3_812_015_801 ^ seed
        h = (h ^ (h >> 15)) &* 0x2C1B_3C6D
        h = (h ^ (h >> 12)) &* 0x297A_2D39
        h ^= h >> 15
        return (Float(h & 0xFFFF) * (1 / 32768) - 1) * f.x + (Float(h >> 16) * (1 / 32768) - 1) * f.y
    }
    @inline(__always) func at(_ p: SIMD2<Float>) -> Float {
        let i = p.rounded(.down), f = p - i, u = f * f * f * (f * (f * 6 - 15) + 10), x = Int32(i.x), y = Int32(i.y)
        let a = pull(x, y, f), b = pull(x &+ 1, y, f - SIMD2(1, 0)), c = pull(x, y &+ 1, f - SIMD2(0, 1)), d = pull(x &+ 1, y &+ 1, f - SIMD2(1, 1))
        let low = a + (b - a) * u.x, high = c + (d - c) * u.x
        return (low + (high - low) * u.y) * 1.8
    }
    func fractal(_ p: SIMD2<Float>, _ octaves: Int) -> Float {
        var sum: Float = 0, a: Float = 0.5, q = p
        for _ in 0..<octaves { sum += a * at(q); q = SIMD2(q.x * 1.6 + q.y * 1.2, q.y * 1.6 - q.x * 1.2) + 17.3; a *= 0.5 }
        return sum
    }
    /// Sharp crests at 1, broad floors towards 0.
    func ridged(_ p: SIMD2<Float>, _ octaves: Int) -> Float {
        var sum: Float = 0, a: Float = 0.5, q = p
        for _ in 0..<octaves { sum += a * (1 - 2 * abs(at(q))); q = SIMD2(q.x * 1.6 + q.y * 1.2, q.y * 1.6 - q.x * 1.2) + 17.3; a *= 0.5 }
        return max(sum, 0)
    }
}

/// 0 up to `a`, 1 from `b` on, and smooth between.
@inline(__always) func swell(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }

/// A map of the ground in the making, cell by cell and row by row. It is not checked for bounds, which would double the time a field takes.
final class Sheet<T> {
    let cells: UnsafeMutablePointer<T>, count: Int
    init(_ count: Int, _ value: T) {
        self.count = count
        cells = .allocate(capacity: count)
        cells.initialize(repeating: value, count: count)
    }
    deinit { cells.deinitialize(count: count); cells.deallocate() }
    @inline(__always) subscript(i: Int) -> T {
        get { cells[i] }
        set { cells[i] = newValue }
    }
    var list: [T] { Array(UnsafeBufferPointer(start: cells, count: count)) }
    var copy: Sheet<T> { let s = Sheet(count, cells[0]); s.cells.update(from: cells, count: count); return s }
}

/// A field in the making. The armies' places are settled first and the land is made to suit them: `plan` says where they stand, and what
/// lies between them lies across its axis.
final class Maker {
    /// What men have built, or worn, in a cell.
    enum Work { static let none: UInt8 = 0, road: UInt8 = 1, deck: UInt8 = 2, solid: UInt8 = 3, ford: UInt8 = 4, ruin: UInt8 = 5 }

    let seed: UInt32, landform: Landform, size: SIMD2<Int>, grid: SIMD2<Int>, extent: SIMD2<Float>, noise: Noise
    /// The size of the land's own features against those of a field 1120 units high.
    let reach: Float
    var plan: Plan, dice: Dice

    /// The heights, on cells `cell` units across: coarse while the land takes shape, and at the end the field's own.
    var g: SIMD2<Int>, cell: Float, h: Sheet<Float>
    /// The way water goes over them: cells in an order in which each comes after the one it runs to, that one, and the ground that drains through it.
    var order = Sheet<Int32>(1, 0), to = Sheet<Int32>(1, 0), flow = Sheet<Float>(1, 0)

    /// At the field's own cells: how far inside water a place is, below 0 on land, and likewise lava; woods; how much bog slows men; works.
    let shore: Sheet<Float>, lava: Sheet<Float>, cover: Sheet<Float>, bog: Sheet<Float>, works: Sheet<UInt8>, going: Sheet<Float>
    /// How far each cell is from ground nobody can cross, in thirds of a cell.
    var free = Sheet<UInt16>(1, 0)
    /// How far inside a barrier each cell is, below 0 outside: nothing that stops men lies anywhere else.
    let bars: Sheet<Float>
    /// The height of standing water, below which land is flooded.
    var sea: Float = -.infinity
    var molten = false, wind = SIMD2<Float>(1, 0)
    var streams: [Field.Stream] = [], strokes: [Field.Stroke] = [], places: [Field.Place] = [], ways: Ways?
    /// What a front or a city is made of beside its works, and trees that somebody planted.
    var setting: Setting?, planted: [Field.Tree] = []
    /// What men have built that can be unmade again (Work.swift), and the place a siege is laid to (Field+Siege.swift).
    var built: [StrataCore.Work] = [], hold: Stronghold?

    init(seed: UInt32, size: SIMD2<Int>, landform: Landform, sides: Int) {
        (self.seed, self.size, self.landform) = (seed, size, landform)
        grid = size / Field.cell
        extent = SIMD2<Float>(size)
        noise = Noise(seed: seed &* 0x9E37_79B1 ^ 0x5BD1_E995)
        reach = Float(min(size.x, size.y)) / 1120
        dice = Dice(seed, 3)
        plan = Plan(size: extent, sides: min(max(sides, 2), 4), landform, dice: &dice)
        let n = grid.x * grid.y
        (g, cell, h) = (grid, Float(Field.cell), Sheet(1, 0))
        (shore, lava, cover, bog, works, going, bars) = (Sheet(n, -64), Sheet(n, -64), Sheet(n, 0), Sheet(n, 0), Sheet(n, 0), Sheet(n, 0), Sheet(n, 0))
        let a = dice.uniform(0, 2 * .pi)
        wind = SIMD2(cos(a), sin(a))
    }

    // MARK: the heights, from coarse to fine

    @inline(__always) func spot(_ x: Int, _ y: Int) -> SIMD2<Float> { SIMD2((Float(x) + 0.5) * cell, (Float(y) + 0.5) * cell) }
    /// Heights from nothing, on cells of 8 units, or of 4 or 2.
    func begin(_ level: Int = 2, _ f: (SIMD2<Float>) -> Float) {
        g = grid / (1 << level)
        cell = Float(Field.cell << level)
        let to = Sheet<Float>(g.x * g.y, 0)
        for y in 0..<g.y { for x in 0..<g.x { to[y * g.x + x] = f(spot(x, y)) } }
        h = to
    }
    func change(_ f: (SIMD2<Float>, Float) -> Float) {
        let h = h, g = g
        for y in 0..<g.y { for x in 0..<g.x { h[y * g.x + x] = f(spot(x, y), h[y * g.x + x]) } }
    }
    /// The same heights on cells half as wide.
    func finer() {
        let a = h, s = g, d = s &* 2, b = Sheet<Float>(d.x * d.y, 0)
        for y in 0..<d.y {
            let r = (y / 2) * s.x, r2 = min(max(y / 2 + (y & 1) * 2 - 1, 0), s.y - 1) * s.x
            for x in 0..<d.x {
                let c = x / 2, c2 = min(max(c + (x & 1) * 2 - 1, 0), s.x - 1)
                b[y * d.x + x] = (9 * a[r + c] + 3 * (a[r + c2] + a[r2 + c]) + a[r2 + c2]) * (1 / 16)
            }
        }
        (h, g, cell) = (b, d, cell / 2)
    }
    /// Rounds off what is sharp.
    func settle(_ passes: Int) {
        let g = g
        for _ in 0..<passes {
            let a = h, b = Sheet<Float>(a.count, 0)
            for y in 0..<g.y {
                let up = max(y - 1, 0) * g.x, r = y * g.x, down = min(y + 1, g.y - 1) * g.x
                for x in 0..<g.x {
                    let l = max(x - 1, 0), n = min(x + 1, g.x - 1)
                    let corners = a[up + l] + a[up + n] + a[down + l] + a[down + n], sides = a[up + x] + a[down + x] + a[r + l] + a[r + n]
                    b[r + x] = (corners + 2 * sides + 4 * a[r + x]) * (1 / 16)
                }
            }
            h = b
        }
    }
    func height(_ p: SIMD2<Float>) -> Float {
        let x = min(max(Int(p.x / cell), 0), g.x - 1), y = min(max(Int(p.y / cell), 0), g.y - 1)
        return h[y * g.x + x]
    }

    /// The cells within `far` of a line between two places, at the field's own scale: their index, their distance from it, and how far along they are, 0 to 1.
    @inline(__always) func along(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ far: Float, _ f: (Int, Float, Float) -> Void) {
        let low = simd_min(a, b) - far, high = simd_max(a, b) + far, c = Float(Field.cell), ab = b - a, l = max(simd_length_squared(ab), 1e-6)
        guard high.x >= 0, high.y >= 0, low.x < extent.x, low.y < extent.y else { return }
        let x0 = max(Int(low.x / c), 0), x1 = min(Int(high.x / c), grid.x - 1), y0 = max(Int(low.y / c), 0), y1 = min(Int(high.y / c), grid.y - 1)
        guard x0 <= x1, y0 <= y1 else { return }
        for y in y0...y1 { for x in x0...x1 {
            let p = SIMD2((Float(x) + 0.5) * c, (Float(y) + 0.5) * c), t = min(max(simd_dot(p - a, ab) / l, 0), 1), d = simd_distance_squared(p, a + ab * t)
            if d <= far * far { f(y * grid.x + x, d.squareRoot(), t) }
        } }
    }
    func index(_ p: SIMD2<Float>) -> Int {
        let x = min(max(Int(p.x) / Field.cell, 0), grid.x - 1), y = min(max(Int(p.y) / Field.cell, 0), grid.y - 1)
        return y * grid.x + x
    }

    // MARK: all of it

    func make() {
        broad(bars, block)
        shape()
        tame()
        flood()
        judge()
        plan.settle(on: self)
        level()
        connect()
        rank()
    }
}

extension Field {
    /// The same seed always makes the same field. No landform: the seed draws one. With more `sides` than two, that many smaller camps stand as clear
    /// of each other as two would; the camps after theirs are no more than places to stand.
    package init(seed: UInt32, size: SIMD2<Int>, landform: Landform? = nil, sides: Int = 2, for engagement: Engagement? = nil) {
        let m = Maker(seed: seed, size: size, landform: landform ?? engagement?.country ?? (engagement?.action == .siege ? Landform(siegeDrawnBy: seed) : Landform(drawnBy: seed)), sides: sides)
        switch engagement?.action {
        case .trenches: m.trenches(thin: engagement?.era == .drones)
        case .streets: m.streets(engagement!.era)
        default: m.make()
        }
        if engagement?.action == .siege { m.stronghold(engagement!.era) }
        self.init(m)
        if let engagement { self.engagement = engagement }
    }
    private init(_ m: Maker) {
        (seed, landform, size, grid) = (m.seed, m.landform, m.size, m.grid)
        (height, going, cover, shore, lava) = (m.h.list, m.going.list, m.cover.list, m.shore.list, m.molten ? m.lava.list : [])
        water = shore.map { $0 > 0 ? min(0.6 + $0 * 0.4, 12) : 0 }
        (strokes, places, camps, wind, setting) = (m.strokes, m.places, m.plan.camps, m.wind, m.setting)
        ways = m.ways ?? Ways(size: m.size, grid: m.grid, going: going)
        (works, stronghold) = (m.built, m.hold)
        lay(works)
        // A stream stops where something has been put in its way since.
        for s in m.streams {
            var part = Stream(course: [], half: [], lava: s.lava)
            for (p, half) in zip(s.course, s.half) {
                if (s.lava ? m.lava : m.shore)[index(p)] > 0 || p.x < 0 || p.y < 0 || p.x > Float(size.x) || p.y > Float(size.y) { part.course.append(p); part.half.append(half); continue }
                if part.course.count > 5 { streams.append(part) }
                (part.course, part.half) = ([], [])
            }
            if part.course.count > 5 { streams.append(part) }
        }
        trees = m.planted
        var d = Dice(seed, 2)
        let s = SIMD2<Float>(size)
        for _ in 0..<(grid.x * grid.y / 6) {
            let p = SIMD2(d.uniform(), d.uniform()) * s, i = index(p)
            if d.uniform() < cover[i] * 0.9, shore[i] < -1.5, m.works[i] == Maker.Work.none { trees.append(Tree(at: p, size: d.uniform(0.8, 2.0), shade: d.uniform())) }
        }
    }
    /// Open, level ground, for trials: what is at stake there is the men and nothing else.
    package init(flat size: SIMD2<Int>, _ era: Era = .powder) {
        engagement = Engagement(Wish(era: era, action: .battle), seed: 0)
        let grid = size / Field.cell, n = grid.x * grid.y, open = [Float](repeating: 1, count: n), none = [Float](repeating: 0, count: n)
        (seed, landform, self.size, self.grid) = (0, .rivers, size, grid)
        (height, going, cover, water, shore) = (none, open, none, none, [Float](repeating: -64, count: n))
        ways = Ways(size: size, grid: grid, going: open)
        let s = SIMD2<Float>(size)
        camps = [(0.25, 0.5, SIMD2<Float>(1, 0)), (0.75, 0.5, SIMD2(-1, 0)), (0.5, 0.2, SIMD2(0, 1)), (0.5, 0.8, SIMD2(0, -1))].map { Camp(at: s * SIMD2($0.0, $0.1), face: $0.2, width: s.y * 0.6, depth: s.x * 0.2, seat: s * SIMD2($0.0, $0.1) - $0.2 * s.x * 0.084) }
    }
}
