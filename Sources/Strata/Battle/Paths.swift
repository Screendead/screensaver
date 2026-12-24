import Metal
import simd
import StrataCore

/// How men find their way: how far every place is from water, cliff and wall, and how far each of the staff's squares is, the way men must go,
/// from every goal two squares wide, and from the edge of the field where each side's broken men leave it.
struct Paths {
    /// Units to the nearest place no man can stand; below 0 in it.
    let shore: MTLTexture
    let roads: MTLBuffer, stands: MTLBuffer, squares: SIMD2<Int32>, goals: SIMD2<Int32>, open: Bool
    /// The way out of the field, over open ground.
    let flights: [SIMD2<Float>]

    /// `homes`: where each side's broken men run.
    init(_ lab: Lab, _ field: Field, homes: [SIMD2<Float>]) {
        let g = field.grid, ways = field.ways, s = ways.squares, device = lab.gpu.device
        open = field.going.allSatisfy { $0 > 0 }
        let goals = (s &+ 1) / 2
        (squares, self.goals) = (SIMD2<Int32>(truncatingIfNeeded: s), SIMD2<Int32>(truncatingIfNeeded: goals))
        let edges: [(way: SIMD2<Float>, squares: [Int])] = homes.map { home in
            let all = SIMD2<Float>(field.size), off = [home.x, all.x - home.x, home.y, all.y - home.y], k = off.indices.min { off[$0] < off[$1] }!
            switch k {
            case 0: return (SIMD2(-1, 0), (0..<s.y).map { $0 * s.x })
            case 1: return (SIMD2(1, 0), (0..<s.y).map { $0 * s.x + s.x - 1 })
            case 2: return (SIMD2(0, -1), (0..<s.x).map { $0 })
            default: return (SIMD2(0, 1), (0..<s.x).map { (s.y - 1) * s.x + $0 })
            }
        }
        flights = edges.map(\.way)
        var ends = edges.map(\.squares)
        if !open {
            ends = (0..<(goals.x * goals.y)).map { i in
                let o = SIMD2(i % goals.x, i / goals.x) &* 2, middle = (SIMD2<Float>(o) + 1) * Float(Field.square)
                let near = (0..<4).map { o &+ SIMD2($0 % 2, $0 / 2) }.filter { $0.x < s.x && $0.y < s.y }.map { $0.y * s.x + $0.x }.filter { ways.stand[$0].x >= 0 }
                return [near.min { simd_distance_squared(ways.stand[$0], middle) < simd_distance_squared(ways.stand[$1], middle) } ?? ways.footing(middle)]
            } + ends
        }
        let far = open ? [UInt16](repeating: 0, count: 8) : ways.roads(to: ends)
        roads = far.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)! }
        stands = ways.stand.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)! }

        shore = Paths.shore(lab, g, field.going.map { $0 <= 0 }, open: open)
    }
    /// How far each place is from the nearest that is `solid`, in units.
    static func shore(_ lab: Lab, _ g: SIMD2<Int>, _ solid: [Bool], open: Bool = false) -> MTLTexture {
        let shore = lab.texture(.r16Float, g), n = g.x * g.y
        let out = open ? [Float](repeating: 400, count: n) : Paths.distances(to: solid, g), into = open ? out : Paths.distances(to: solid.map { !$0 }, g)
        let b = lab.buffer(n * 2, shared: true), v = b.contents().bindMemory(to: Float16.self, capacity: n)
        for i in 0..<n { v[i] = Float16(min(solid[i] ? 0.5 - into[i] : out[i] - 0.5, 400) * Float(Field.cell)) }
        let cb = lab.queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        e.copy(from: b, sourceOffset: 0, sourceBytesPerRow: g.x * 2, sourceBytesPerImage: n * 2, sourceSize: MTLSize(width: g.x, height: g.y, depth: 1),
               to: shore, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        e.endEncoding()
        cb.commit()
        return shore
    }

    /// From each cell to the nearest of those marked, in cells: down the columns, then for each row the lowest of the parabolas over it.
    private static func distances(to marked: [Bool], _ g: SIMD2<Int>) -> [Float] {
        var d = marked.map { $0 ? Float(0) : 1e4 }
        for x in 0..<g.x {
            for y in 1..<g.y { d[y * g.x + x] = min(d[y * g.x + x], d[(y - 1) * g.x + x] + 1) }
            for y in (0..<(g.y - 1)).reversed() { d[y * g.x + x] = min(d[y * g.x + x], d[(y + 1) * g.x + x] + 1) }
        }
        var f = [Float](repeating: 0, count: g.x), v = [Int](repeating: 0, count: g.x), z = [Float](repeating: 0, count: g.x + 1)
        for y in 0..<g.y {
            for x in 0..<g.x { f[x] = d[y * g.x + x] * d[y * g.x + x] }
            var k = 0
            (v[0], z[0], z[1]) = (0, -.infinity, .infinity)
            for q in 1..<g.x {
                func meet() -> Float { (f[q] - f[v[k]] + Float(q * q - v[k] * v[k])) / Float(2 * (q - v[k])) }
                var s = meet()
                while s <= z[k] { k -= 1; s = meet() }
                k += 1
                (v[k], z[k], z[k + 1]) = (q, s, .infinity)
            }
            k = 0
            for q in 0..<g.x {
                while z[k + 1] < Float(q) { k += 1 }
                d[y * g.x + q] = (Float((q - v[k]) * (q - v[k])) + f[v[k]]).squareRoot()
            }
        }
        return d
    }
}
