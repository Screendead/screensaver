import Metal
import simd

/// The air the powder is thrown into (Shaders/Powder/Air.metal), and how lit the dust in it is.
final class Air {
    /// GRID and CELL in Shaders/Powder/Common.metal.
    static let grid = SIMD3(192, 128, 112), cell: Float = 0.0625
    private static let group = SIMD3(4, 4, 4)
    /// Level in Air.metal.
    struct Level { var n: SIMD3<Int32>, coarser: SIMD3<Int32>, at: Int32, below: Int32, odd: Int32 = 0 }

    let lab: Lab
    /// xyz the air's velocity, w how much dust there is; how lit it is; and turbulence finer than the grid, on a tile that wraps.
    private(set) var now: MTLTexture
    let light: MTLTexture, eddy: MTLTexture
    /// How much of either lamp's light gets past what is far off (Shaders/Powder/Light.metal), and the dust that it has to get past, at four sizes.
    let cast: MTLTexture
    private let veil: MTLTexture, veils: [MTLTexture]
    /// What the grains hand the air in a step.
    let given: MTLBuffer
    private var next: MTLTexture
    private let curl: MTLTexture, dust: MTLTexture, pressure: MTLBuffer, strain: MTLBuffer, levels: [Level]

    init(_ lab: Lab) {
        self.lab = lab
        func volume(_ format: MTLPixelFormat, _ size: SIMD3<Int> = Air.grid, sizes: Int = 1) -> MTLTexture {
            let d = MTLTextureDescriptor()
            (d.textureType, d.pixelFormat, d.usage, d.storageMode) = (.type3D, format, [.shaderRead, .shaderWrite], .private)
            (d.width, d.height, d.depth, d.mipmapLevelCount) = (size.x, size.y, size.z, sizes)
            return lab.gpu.device.makeTexture(descriptor: d)!
        }
        (now, next, curl) = (volume(.rgba16Float), volume(.rgba16Float), volume(.rgba16Float))
        (dust, light, eddy) = (volume(.r16Float), volume(.r16Float), volume(.rgba16Float, SIMD3(repeating: 64)))
        (cast, veil) = (volume(.rg16Float, Air.grid / 2), volume(.r16Float, Air.grid / 2, sizes: 4))
        veils = (0..<4).map { [veil] in veil.makeTextureView(pixelFormat: .r16Float, textureType: .type3D, levels: $0..<($0 + 1), slices: 0..<1)! }
        given = lab.buffer(Air.grid.x * Air.grid.y * Air.grid.z * 16)
        var levels: [Level] = [], n = Air.grid, at = 0
        for i in 0..<4 {
            let below = at + (n.x + 2) * (n.y + 2) * (n.z + 2)
            levels.append(Level(n: SIMD3(truncatingIfNeeded: n), coarser: i < 3 ? SIMD3(truncatingIfNeeded: n / 2) : .one, at: Int32(at), below: Int32(below)))
            (n, at) = (n / 2, below)
        }
        self.levels = levels
        (pressure, strain) = (lab.buffer(at * 4), lab.buffer(at * 4))
        // Still air, and nothing of whatever the memory held before.
        for b in [given, pressure, strain] { lab.clear(b) }
        lab.now { p in
            for t in [self.now, self.next, self.curl, self.dust, self.light] { p.run("still", Air.grid, by: Air.group, textures: [t], buffers: []) }
            p.run("still", Air.grid / 2, by: Air.group, textures: [self.cast], buffers: [])
            p.run("eddies", SIMD3(repeating: 64), by: Air.group, textures: [self.eddy], buffers: [])
        }
    }

    /// The first half of its step: it moves, takes the push of the grains, and begins to give way.
    func blow(_ p: Pass, _ m: Moment) {
        p.run("blow", Air.grid, by: Air.group, textures: [now, curl, next], buffers: [(given, 0)], m)
        p.run("strain", Air.grid, by: Air.group, textures: [next], buffers: [(strain, 0)], m)
        for (i, l) in levels.enumerated() {
            relax(p, l, i == levels.count - 1 ? 10 : 2)
            if i < levels.count - 1 { p.run("coarsen", SIMD3(truncatingIfNeeded: l.coarser), by: Air.group, buffers: [(pressure, 0), (strain, 0)], l) }
        }
    }
    /// The second, about as much work: it gives way, and the dust it carries is lit.
    func settle(_ p: Pass, _ m: Moment) {
        for l in levels.dropLast().reversed() {
            p.run("refine", SIMD3(truncatingIfNeeded: l.n), by: Air.group, buffers: [(pressure, 0)], l)
            relax(p, l, 2)
        }
        p.run("release", Air.grid, by: Air.group, textures: [next, now, curl, dust], buffers: [(pressure, 0)])
        for i in veils.indices { p.run(i == 0 ? "thicken" : "halve", Air.grid / (2 << i), by: Air.group, textures: [i == 0 ? dust : veils[i - 1], veils[i]], buffers: []) }
        p.run("shadow", Air.grid / 2, by: Air.group, textures: [veil, cast], buffers: [], m)
        p.run("illumine", Air.grid, by: Air.group, textures: [dust, cast, light], buffers: [], m)
    }
    private func relax(_ p: Pass, _ l: Level, _ times: Int) {
        for i in 0..<(2 * times) {
            var l = l
            l.odd = Int32(i % 2)
            p.run("relax", SIMD3(Int(l.n.x) / 2, Int(l.n.y), Int(l.n.z)), by: SIMD3(8, 4, 4), buffers: [(pressure, 0), (strain, 0)], l)
        }
    }
}
