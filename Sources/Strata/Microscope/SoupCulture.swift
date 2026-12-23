import Metal
import simd
import StrataCore

/// Primordial soup: tens of thousands of molecules with inherited attractions (Shaders/Microscope/Soup.metal, whose Laws this
/// mirrors).
final class SoupCulture: Culture {
    struct Laws {
        var world: SIMD2<Float>
        var reach: Float, core: Float, push: Float, pull: Float, drag: Float, stir: Float, heat: Float, wander: Float
        var touch: Float, take: Float, die: Float, lone: Float, rest: Float, digest: Float, eat: Float, spark: Float
        var shy: Float, nose: Float, hunger: Float, leak: Float, spread: Float, fade: Float
        var mutation: Float, hue: Float, slip: Float, top: Float, room: Float, drive: Float, own: Float, fang: Float, bonds: Float, settle: Float, cool: Float
        var cellsX: Int32, cellsY: Int32
        var count: UInt32, n: UInt32 = 0, seed: UInt32, slots: UInt32
    }
    static let slots = 4096, molecule = 48
    // Strain, in floats, and where the genes the log reads sit in it.
    static let genes = 69, badge = 65, haste = 66, bite = 67

    let lab: Lab
    private(set) var laws: Laws
    private let count: Int, cells: Int, every: Int, look: SIMD2<Float>
    private var molecules: [MTLBuffer], scent: [MTLTexture]
    let strains: MTLBuffer, living: MTLBuffer
    private let tally: MTLBuffer, start: MTLBuffer, freed: MTLBuffer, copy: MTLBuffer
    private let dots: MTLRenderPipelineState, puffs: MTLRenderPipelineState
    let body: MTLTexture
    private let shade: MTLTexture, nearest: MTLTexture, tones: Tones
    var tone: MTLTexture { tones.seen }
    let usualSpan = 1000.0
    let heave: Float = 0.06

    init(_ lab: Lab) {
        self.lab = lab
        count = Int(lab.number("count", 42_000))
        // The world is always as many units across; the grid only sets how finely it is drawn.
        let g = lab.grid, scale = Float(g.x) / 600, world = SIMD2<Float>(g) / scale, small = g / Survey.block, reach = lab.number("reach", 8), fade = lab.number("fade", 0.0008)
        laws = Laws(world: world, reach: reach, core: lab.number("bump", 3), push: lab.number("push", 0.5), pull: lab.number("pull", 0.014), drag: lab.number("drag", 0.9),
                    stir: lab.number("stir", 0.6), heat: lab.number("heat", 0.02), wander: lab.number("wander", 0.6), touch: lab.number("touch", 4),
                    take: lab.number("take", 0.03), die: lab.number("die", 0.0004), lone: lab.number("lone", 70), rest: lab.number("rest", 12),
                    digest: lab.number("digest", 0.8), eat: lab.number("eat", 0.01), spark: lab.number("spark", 0.02), shy: lab.number("shy", 0.09),
                    nose: lab.number("nose", 0.3), hunger: lab.number("hunger", 0.15), leak: fade * 0.35, spread: lab.number("spread", 0.1), fade: fade,
                    mutation: lab.number("mutation", 0.1), hue: lab.number("hue", 0.012), slip: lab.number("slip", 9), top: lab.number("top", 0.8),
                    room: lab.number("room", 0.3), drive: lab.number("drive", 0.01), own: lab.number("own", 1), fang: lab.number("fang", 0.08),
                    bonds: lab.number("bonds", 20), settle: lab.number("settle", 0.15), cool: lab.number("cool", 0.965), cellsX: Int32(world.x / reach), cellsY: Int32(world.y / reach),
                    count: UInt32(count), seed: lab.seed, slots: UInt32(SoupCulture.slots))
        cells = Int(laws.cellsX * laws.cellsY)
        every = Int(lab.number("every", 6))
        // How far a molecule's thickness reaches either side of it, and how thick it is at its middle.
        look = SIMD2(2 * lab.number("wide", 5) * scale / Float(Survey.block), lab.number("thick", 0.2))
        molecules = [lab.buffer(count * SoupCulture.molecule), lab.buffer(count * SoupCulture.molecule)]
        strains = lab.buffer(SoupCulture.slots * SoupCulture.genes * 4)
        tally = lab.buffer(cells * 4)
        start = lab.buffer((cells + 1) * 4)
        living = lab.buffer(SoupCulture.slots * 4)
        freed = lab.buffer((SoupCulture.slots + 1) * 4)
        copy = lab.buffer(16)
        // Half floats lose the scents' slow spread, and with it what keeps bodies apart.
        let coarse = SIMD2(Int(world.x / 4), Int(world.y / 4))
        scent = [lab.texture(.rgba32Float, coarse, drawn: true), lab.texture(.rgba32Float, coarse, drawn: true)]
        body = lab.texture(.rgba16Float, small, drawn: true)
        shade = lab.texture(.rgba16Float, small, drawn: true)
        nearest = lab.texture(.r32Float, small, drawn: true)
        tones = Tones(lab, small, seen: small)
        dots = lab.gpu.points("dotVertex", "dotFragment", into: [.rgba16Float, .rgba16Float, .r32Float], largest: 2)
        puffs = lab.gpu.points("puffVertex", "puffFragment", into: [.rgba32Float])
        lab.now {
            $0.run("seedStrains", SIMD2(SoupCulture.slots, 1), buffers: [strains], laws)
            $0.run("seedSoup", SIMD2(count, 1), buffers: [molecules[0], strains], laws)
            $0.add(puffs, count, into: [scent[0]], clearing: true, buffers: [molecules[0]], laws)
            count($0)
        }
    }

    func tick(_ p: Pass, _ n: Int) { for i in 0..<2 { live(p, 2 * n + i) } }
    private func live(_ p: Pass, _ n: Int) {
        laws.n = UInt32(truncatingIfNeeded: n)
        let all = SIMD2(count, 1)
        p.run("wipe", SIMD2(cells, 1), buffers: [tally])
        p.run("tally", all, buffers: [molecules[0], tally], laws)
        p.run("offsets", SIMD2(1, 1), buffers: [tally, start], laws)
        p.run("place", all, buffers: [molecules[0], molecules[1], tally], laws)
        p.run("order", SIMD2(cells, 1), buffers: [molecules[1], start])
        p.run("interact", all, textures: [scent[0]], buffers: [molecules[1], molecules[0], start, strains], laws)
        if n % 64 == 0 { count(p) }
        if n % every == 0, laws.mutation > 0 {
            p.run("miscopy", SIMD2(1, 1), buffers: [molecules[0], strains, freed, copy], laws)
            p.run("adopt", all, buffers: [molecules[0], copy, strains], laws)
        }
        p.add(puffs, count, into: [scent[0]], clearing: false, buffers: [molecules[0]], laws)
        p.run("spread", scent[0].size, textures: scent, laws)
        scent.swapAt(0, 1)
    }

    /// The molecules each strain holds, and so which genome slots are free.
    func count(_ p: Pass) {
        p.run("wipe", SIMD2(SoupCulture.slots, 1), buffers: [living])
        p.run("strainCount", SIMD2(count, 1), buffers: [molecules[0], living])
        p.run("strainFree", SIMD2(1, 1), buffers: [living, freed], laws)
    }

    func expose(_ p: Pass) {
        p.add(dots, count, into: [body, shade, nearest], clearing: true, buffers: [molecules[0]], laws, look)
        p.run("showSoup", body.size, textures: [body, shade, nearest, tones.raw])
        tones.settle(p)
    }

    // Its molecules are its specks.
    var flow: MTLTexture { body }
    func drift(_ p: Pass, _ v: View, n: Int, ticks: Int) {}
    func scatter(_ p: Pass, _ v: View, into trail: MTLTexture) {
        p.add(lab.gpu.points("moleculeVertex", "speckFragment", into: [trail.pixelFormat], solid: true), count, into: [trail], clearing: false,
              textures: [tone], buffers: [molecules[0]], laws, v, SIMD2(lab.number("glow", 1.3), lab.number("shine", 2.4)))
    }
}
