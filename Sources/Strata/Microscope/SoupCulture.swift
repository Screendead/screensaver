import Metal
import simd
import StrataCore

/// Primordial soup: a quarter of a million molecules with inherited attractions (Shaders/Microscope/Soup.metal, whose Laws this
/// mirrors).
final class SoupCulture: Culture {
    struct Laws {
        var world: SIMD2<Float>
        var reach: Float, core: Float, push: Float, pull: Float, drag: Float, stir: Float, heat: Float, wander: Float
        var touch: Float, take: Float, die: Float, lone: Float, rest: Float, digest: Float, eat: Float, spark: Float
        var shy: Float, nose: Float, hunger: Float, leak: Float, spread: Float, fade: Float
        var mutation: Float, hue: Float, leap: Float, slip: Float, top: Float, room: Float, drive: Float, own: Float, fang: Float, bonds: Float, settle: Float, cool: Float, jostle: Float
        var cellsX: Int32, cellsY: Int32
        var count: UInt32, n: UInt32 = 0, seed: UInt32, slots: UInt32
    }
    struct Ink { var rest: Float, shine: Float, broth: Float, steps: Float, strokes: UInt32 }
    static let slots = 4096, molecule = 48
    /// How many times it lives through a tick.
    private static let pace = 2
    // Strain, in floats, and where the genes the log reads sit in it.
    static let genes = 69, badge = 65, haste = 66, bite = 67

    let lab: Lab
    private(set) var laws: Laws
    private let count: Int, cells: Int, every: Int, look: SIMD2<Float>
    private var molecules: [MTLBuffer]
    private(set) var scent: [MTLTexture]
    let strains: MTLBuffer, held: MTLBuffer, start: MTLBuffer
    private let tally: MTLBuffer, row: MTLBuffer, freed: MTLBuffer, copy: MTLBuffer
    private let dots: MTLRenderPipelineState, puffs: MTLRenderPipelineState
    let body: MTLTexture
    let heave: Float = 0.045

    init(_ lab: Lab) {
        self.lab = lab
        count = Int(lab.number("count", 256_000))
        // As wide as makes the soup equally thick however many molecules it has; the grid only sets how finely it is drawn.
        let g = lab.grid, scale = Float(g.x) / lab.number("units", 2.925 * Float(count).squareRoot()), world = SIMD2<Float>(g) / scale, reach = lab.number("reach", 8), fade = lab.number("fade", 0.0008)
        laws = Laws(world: world, reach: reach, core: lab.number("bump", 3), push: lab.number("push", 0.5), pull: lab.number("pull", 0.014), drag: lab.number("drag", 0.9),
                    stir: lab.number("stir", 0.6), heat: lab.number("heat", 0.02), wander: lab.number("wander", 0.6), touch: lab.number("touch", 4),
                    take: lab.number("take", 0.03), die: lab.number("die", 0.0004), lone: lab.number("lone", 70), rest: lab.number("rest", 12),
                    digest: lab.number("digest", 0.8), eat: lab.number("eat", 0.01), spark: lab.number("spark", 0.02), shy: lab.number("shy", 0.09),
                    nose: lab.number("nose", 0.3), hunger: lab.number("hunger", 0.15), leak: fade * 0.35, spread: lab.number("spread", 0.1), fade: fade,
                    mutation: lab.number("mutation", 0.1), hue: lab.number("hue", 0.012), leap: lab.number("leap", 0.15), slip: lab.number("slip", 9), top: lab.number("top", 0.8),
                    room: lab.number("room", 0.3), drive: lab.number("drive", 0.01), own: lab.number("own", 1), fang: lab.number("fang", 0.08),
                    bonds: lab.number("bonds", 20), settle: lab.number("settle", 0.15), cool: lab.number("cool", 0.965), jostle: lab.number("jostle", 3), cellsX: Int32(world.x / reach), cellsY: Int32(world.y / reach),
                    count: UInt32(count), seed: lab.seed, slots: UInt32(SoupCulture.slots))
        cells = Int(laws.cellsX * laws.cellsY)
        // One molecule of all is miscopied at a time, so in a small soup more seldom.
        every = Int(lab.number("every", max(512_000 / Float(count), 1)))
        // How far a molecule's thickness reaches either side of it, and how thick it is at its middle.
        look = SIMD2(2 * lab.number("wide", 5) * scale / 4, lab.number("thick", 0.2))
        molecules = [lab.buffer(count * SoupCulture.molecule), lab.buffer(count * SoupCulture.molecule)]
        strains = lab.buffer(SoupCulture.slots * SoupCulture.genes * 4)
        tally = lab.buffer(cells * 4)
        row = lab.buffer(Int(laws.cellsY) * 4)
        start = lab.buffer((cells + 1) * 4)
        held = lab.buffer(SoupCulture.slots * 4)
        freed = lab.buffer((SoupCulture.slots + 1) * 4)
        copy = lab.buffer(16)
        // Half floats lose the scents' slow spread, and with it what keeps bodies apart.
        let coarse = SIMD2(Int(world.x / 4), Int(world.y / 4))
        scent = [lab.texture(.rgba32Float, coarse, drawn: true), lab.texture(.rgba32Float, coarse, drawn: true)]
        body = lab.texture(.rgba16Float, g / 4, drawn: true)
        dots = lab.gpu.points("dotVertex", "dotFragment", into: .rgba16Float)
        puffs = lab.gpu.points("puffVertex", "puffFragment", into: .rgba32Float)
        lab.now {
            $0.run("seedStrains", SIMD2(SoupCulture.slots, 1), buffers: [strains], laws)
            $0.run("seedSoup", SIMD2(count, 1), buffers: [molecules[0], strains], laws)
            $0.add(puffs, count, into: scent[0], clearing: true, buffers: [molecules[0]], laws)
            count($0)
        }
    }

    func tick(_ p: Pass, _ n: Int) { for i in 0..<SoupCulture.pace { live(p, SoupCulture.pace * n + i) } }
    private func live(_ p: Pass, _ n: Int) {
        laws.n = UInt32(truncatingIfNeeded: n)
        let all = SIMD2(count, 1)
        p.run("wipe", SIMD2(cells, 1), buffers: [tally])
        p.run("tally", all, buffers: [molecules[0], tally], laws)
        let rows = SIMD2(Int(laws.cellsY), 1)
        p.run("rowTotals", rows, buffers: [tally, row], laws)
        p.run("offsets", rows, buffers: [tally, start, row], laws)
        p.run("place", all, buffers: [molecules[0], molecules[1], tally], laws)
        p.run("order", all, buffers: [molecules[1], molecules[0], start], laws)
        p.run("interact", all, textures: [scent[0]], buffers: [molecules[0], molecules[1], start, strains], laws)
        molecules.swapAt(0, 1)
        if n % 64 == 0 { count(p) }
        if n % every == 0, laws.mutation > 0 {
            p.run("miscopy", SIMD2(1, 1), buffers: [molecules[0], strains, freed, copy], laws)
            p.run("adopt", all, buffers: [molecules[0], copy, strains], laws)
        }
        p.add(puffs, count, into: scent[0], clearing: false, buffers: [molecules[0]], laws)
        p.run("spread", scent[0].size, textures: scent, laws)
        scent.swapAt(0, 1)
    }

    /// The molecules each strain holds, and so which genome slots are free.
    func count(_ p: Pass) {
        p.run("wipe", SIMD2(SoupCulture.slots, 1), buffers: [held])
        p.run("strainCount", SIMD2(count, 1), buffers: [molecules[0], held])
        p.run("strainFree", SIMD2(1, 1), buffers: [held, freed], laws)
    }

    var living: [MTLResource] { [molecules[0], scent[0], strains, freed, copy] }

    // Its molecules are its specks.
    func show(_ p: Pass, _ n: Int, ticks: Int) { p.add(dots, count, into: body, clearing: true, buffers: [molecules[0]], laws, look) }
    func scatter(_ p: Pass, _ v: View, ticks: Int, into trail: MTLTexture) {
        let ticks = min(ticks, 2), strokes = 3 * ticks
        p.add(lab.gpu.points("moleculeVertex", "speckFragment", into: trail.pixelFormat, solid: true), count, times: strokes, into: trail, clearing: false,
              buffers: [molecules[0]], laws, v, Ink(rest: lab.number("glow", 1.8), shine: lab.number("shine", 3), broth: lab.number("broth", 0.2),
                                                    steps: Float(SoupCulture.pace * ticks), strokes: UInt32(strokes)))
    }
}
