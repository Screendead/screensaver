import Metal
import simd

struct Laws {
    var world: SIMD2<Float>
    var reach: Float, core: Float, push: Float, pull: Float, drag: Float, stir: Float, heat: Float, wander: Float
    var touch: Float, take: Float, die: Float, lone: Float, rest: Float, digest: Float, eat: Float, spark: Float
    var shy: Float, nose: Float, hunger: Float, leak: Float, spread: Float, fade: Float
    var mutation: Float, hue: Float, slip: Float, top: Float, room: Float, drive: Float, own: Float, fang: Float, bonds: Float, settle: Float
    var cellsX: Int32, cellsY: Int32
    var count: UInt32, n: UInt32 = 0, seed: UInt32, slots: UInt32
}
/// Where the measured genes sit in the shader's Strain, in floats.
enum Genome {
    static let floats = 69, badge = 65
    static let spans: [(String, Range<Int>)] = [("haste", 66..<67), ("bite", 67..<68), ("pull", 0..<25), ("strange", 25..<30), ("shy", 30..<35), ("nose", 35..<40), ("hunger", 40..<45), ("drive", 45..<50), ("size", 50..<55)]
}

final class Soup: Culture {
    let c: Context
    var laws: Laws
    let count: Int, every: Int, look: SIMD2<Float>
    var optics: String { "drawing" }
    var molecules: [MTLBuffer], scent: [MTLTexture]
    let strains: MTLBuffer, tally: MTLBuffer, start: MTLBuffer, alive: MTLBuffer, freed: MTLBuffer, copy: MTLBuffer
    let body: MTLTexture, pigment: MTLTexture
    private var dots: MTLRenderPipelineState!, puffs: MTLRenderPipelineState!
    static let slots = 4096, molecule = 48

    init(_ c: Context) {
        self.c = c
        count = Int(c.param("count", 42_000))
        // The world is always as many units across; the grid only sets how finely it is drawn.
        let g = c.grid, scale = Float(g.x) / c.param("wide", 600), world = SIMD2<Float>(g) / scale, reach = c.param("reach", 8), fade = c.param("fade", 0.0008)
        laws = Laws(world: world, reach: reach, core: c.param("bump", 3.0), push: c.param("push", 0.5), pull: c.param("pull", 0.014), drag: c.param("drag", 0.9),
                    stir: c.param("stir", 0.6), heat: c.param("heat", 0.02), wander: c.param("wander", 0.6),
                    touch: c.param("touch", 4), take: c.param("take", 0.03), die: c.param("die", 0.0004), lone: c.param("lone", 70), rest: c.param("rest", 12),
                    digest: c.param("digest", 0.8), eat: c.param("eat", 0.01), spark: c.param("spark", 0.02),
                    shy: c.param("shy", 0.09), nose: c.param("nose", 0.3), hunger: c.param("hunger", 0.15), leak: fade * 0.35, spread: c.param("spread", 0.1), fade: fade,
                    mutation: c.param("mutation", 0.1), hue: c.param("hue", 0.012), slip: c.param("slip", 9), top: c.param("top", 0.8), room: c.param("room", 0.3), drive: c.param("drive", 0.01), own: c.param("own", 1), fang: c.param("fang", 0.08), bonds: c.param("bonds", 20), settle: c.param("settle", 0.15),
                    cellsX: Int32(world.x / reach), cellsY: Int32(world.y / reach), count: UInt32(count), seed: c.seed, slots: UInt32(Soup.slots))
        every = Int(c.param("every", 6))
        look = SIMD2(c.param("dot", 8) * scale, c.param("ink", 0.3))
        molecules = [c.buffer(count * Soup.molecule), c.buffer(count * Soup.molecule)]
        strains = c.buffer(Soup.slots * Genome.floats * 4)
        let cells = Int(laws.cellsX * laws.cellsY)
        tally = c.buffer(cells * 4); start = c.buffer((cells + 1) * 4)
        alive = c.buffer(Soup.slots * 4); freed = c.buffer((Soup.slots + 1) * 4); copy = c.buffer(16)
        scent = (0..<2).map { _ in
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: Int(world.x / 4), height: Int(world.y / 4), mipmapped: false)
            d.usage = [.shaderRead, .shaderWrite, .renderTarget]
            d.storageMode = .private
            return c.device.makeTexture(descriptor: d)!
        }
        func map() -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: g.x, height: g.y, mipmapped: true)
            d.usage = [.shaderRead, .renderTarget]
            d.storageMode = .private
            return c.device.makeTexture(descriptor: d)!
        }
        body = map(); pigment = map()
        func additive(_ vertex: String, _ fragment: String, _ targets: Int, _ format: MTLPixelFormat) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = c.library.makeFunction(name: vertex)
            d.fragmentFunction = c.library.makeFunction(name: fragment)
            d.inputPrimitiveTopology = .point
            for i in 0..<targets {
                let a = d.colorAttachments[i]!
                a.pixelFormat = format
                a.isBlendingEnabled = true
                a.sourceRGBBlendFactor = .one; a.destinationRGBBlendFactor = .one
                a.sourceAlphaBlendFactor = .one; a.destinationAlphaBlendFactor = .one
            }
            return try! c.device.makeRenderPipelineState(descriptor: d)
        }
        dots = additive("dotVertex", "dotFragment", 2, .rgba16Float)
        puffs = additive("puffVertex", "puffFragment", 1, .rgba32Float)
        c.now { cb in
            cb.run(c.pipeline("seedStrains"), Soup.slots, buffers: [strains]) { $0.set(self.laws, 1) }
            cb.run(c.pipeline("seedSoup"), count, buffers: [molecules[0], nil, strains]) { $0.set(self.laws, 1) }
            splat(cb, puffs, into: [scent[0]], load: .clear)
            census(cb)
        }
    }

    private func splat(_ cb: MTLCommandBuffer, _ pipe: MTLRenderPipelineState, into targets: [MTLTexture], load: MTLLoadAction) {
        let p = MTLRenderPassDescriptor()
        for (i, t) in targets.enumerated() {
            p.colorAttachments[i].texture = t
            p.colorAttachments[i].loadAction = load
            p.colorAttachments[i].clearColor = MTLClearColorMake(0, 0, 0, 0)
            p.colorAttachments[i].storeAction = .store
        }
        let e = cb.makeRenderCommandEncoder(descriptor: p)!
        e.setRenderPipelineState(pipe)
        e.setVertexBuffer(molecules[0], offset: 0, index: 0)
        var l = laws, k = look
        e.setVertexBytes(&l, length: MemoryLayout<Laws>.stride, index: 1)
        e.setVertexBytes(&k, length: 8, index: 2)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        e.endEncoding()
    }

    private func clear(_ cb: MTLCommandBuffer, _ b: MTLBuffer) {
        let e = cb.makeBlitCommandEncoder()!
        e.fill(buffer: b, range: 0..<b.length, value: 0)
        e.endEncoding()
    }

    func tick(_ cb: MTLCommandBuffer, _ n: Int) {
        laws.n = UInt32(n)
        clear(cb, tally)
        cb.run(c.pipeline("tally"), count, buffers: [molecules[0], tally]) { $0.set(self.laws, 2) }
        cb.run(c.pipeline("offsets"), 1, buffers: [tally, start]) { $0.set(self.laws, 2) }
        cb.run(c.pipeline("place"), count, buffers: [molecules[0], molecules[1], tally]) { $0.set(self.laws, 3) }
        cb.run(c.pipeline("interact"), count, textures: [scent[0]], buffers: [molecules[1], molecules[0], start, strains]) { $0.set(self.laws, 4) }
        if n % 64 == 0 { census(cb) }
        if n % every == 0, laws.mutation > 0 {
            cb.run(c.pipeline("miscopy"), 1, buffers: [molecules[0], strains, freed, copy]) { $0.set(self.laws, 4) }
            cb.run(c.pipeline("adopt"), count, buffers: [molecules[0], copy, nil, strains]) { $0.set(self.laws, 2) }
        }
        splat(cb, puffs, into: [scent[0]], load: .load)
        cb.run(c.pipeline("spread"), scent[0].width, scent[0].height, textures: [scent[0], scent[1]]) { $0.set(self.laws, 0) }
        scent.swapAt(0, 1)
    }

    private func census(_ cb: MTLCommandBuffer) {
        clear(cb, alive)
        cb.run(c.pipeline("strainCount"), count, buffers: [molecules[0], alive])
        cb.run(c.pipeline("strainFree"), 1, buffers: [alive, freed]) { $0.set(self.laws, 2) }
    }

    func expose(_ cb: MTLCommandBuffer) {
        splat(cb, dots, into: [body, pigment], load: .clear)
        cb.mips(body, pigment)
    }

    /// Mean genes over the living molecules. `kinds` is how many evenly filled twelfths of the badge wheel would be as varied.
    func stats() -> [(String, Double)] {
        c.now { census($0) }
        let n = c.read(alive, UInt32(), Soup.slots).map(Double.init), genes = c.read(strains, Float(), Soup.slots * Genome.floats)
        var living = 0, all = 0.0, squares = 0.0, sum = [Double](repeating: 0, count: Genome.spans.count), wheel = [Double](repeating: 0, count: 12)
        for s in 1..<Soup.slots where n[s] > 0 {
            let x = genes[(s * Genome.floats)..<((s + 1) * Genome.floats)]
            living += 1; all += n[s]; squares += n[s] * n[s]
            for (i, g) in Genome.spans.enumerated() { sum[i] += Double(g.1.reduce(0) { $0 + x[x.startIndex + $1] }) / Double(g.1.count) * n[s] }
            wheel[min(11, Int(x[x.startIndex + Genome.badge] * 12))] += n[s]
        }
        all = max(all, 1)
        let kinds = exp(-wheel.filter { $0 > 0 }.map { $0 / all * log($0 / all) }.reduce(0, +))
        return [("free", n[0] / Double(count)), ("strains", Double(living)), ("effective", all * all / max(squares, 1)), ("kinds", kinds)]
            + zip(Genome.spans.map(\.0), sum.map { $0 / all })
    }
}

@main enum Main { static func main() { prototype("soup", across: 1728, threshold: 0.35) { Soup($0) } } }
