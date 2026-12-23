import Metal
import simd

struct Laws {
    var world: SIMD2<Float>
    var reach: Float, core: Float, push: Float, force: Float, drag: Float, heat: Float
    var touch: Float, take: Float, die: Float, lone: Float, crowd: Float
    var mutation: Float, hue: Float, slip: Float
    var cells: SIMD2<Int32>
    var count: UInt32, n: UInt32 = 0, seed: UInt32, slots: UInt32
}

final class Soup: Culture {
    let c: Context
    var laws: Laws
    let count: Int, every: Int, look: SIMD2<Float>
    var molecules: [MTLBuffer]
    let strains: MTLBuffer, tally: MTLBuffer, start: MTLBuffer, alive: MTLBuffer, freed: MTLBuffer, copy: MTLBuffer
    let body: MTLTexture, pigment: MTLTexture
    let dots: MTLRenderPipelineState
    static let slots = 4096, molecule = 32, strain = (25 + 5 + 5 + 5 + 1 + 4) * 4

    init(_ c: Context) {
        self.c = c
        count = Int(c.param("count", 90_000))
        let reach = c.param("reach", 15), g = c.grid
        laws = Laws(world: SIMD2<Float>(g), reach: reach, core: c.param("core", 4.2), push: c.param("push", 2.4), force: c.param("force", 0.045), drag: c.param("drag", 0.55), heat: c.param("heat", 0.05),
                    touch: c.param("touch", 6), take: c.param("take", 0.05), die: c.param("die", 0.0012), lone: c.param("lone", 20), crowd: c.param("crowd", 70),
                    mutation: c.param("mutation", 0.12), hue: c.param("hue", 0.08), slip: c.param("slip", 9),
                    cells: SIMD2(Int32(Float(g.x) / reach), Int32(Float(g.y) / reach)), count: UInt32(count), seed: c.seed, slots: UInt32(Soup.slots))
        every = Int(c.param("every", 6))
        look = SIMD2(c.param("dot", 11), c.param("ink", 0.30))
        molecules = [c.buffer(count * Soup.molecule), c.buffer(count * Soup.molecule)]
        strains = c.buffer(Soup.slots * Soup.strain)
        let cells = Int(laws.cells.x * laws.cells.y)
        tally = c.buffer(cells * 4); start = c.buffer((cells + 1) * 4)
        alive = c.buffer(Soup.slots * 4); freed = c.buffer((Soup.slots + 1) * 4); copy = c.buffer(16)
        func map() -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: g.x, height: g.y, mipmapped: true)
            d.usage = [.shaderRead, .renderTarget]
            d.storageMode = .private
            return c.device.makeTexture(descriptor: d)!
        }
        body = map(); pigment = map()
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = c.library.makeFunction(name: "dotVertex")
        d.fragmentFunction = c.library.makeFunction(name: "dotFragment")
        d.inputPrimitiveTopology = .point
        for i in 0..<2 {
            let a = d.colorAttachments[i]!
            a.pixelFormat = .rgba16Float
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .one; a.destinationRGBBlendFactor = .one
            a.sourceAlphaBlendFactor = .one; a.destinationAlphaBlendFactor = .one
        }
        dots = try! c.device.makeRenderPipelineState(descriptor: d)
        c.now { cb in
            cb.run(c.pipeline("seedStrains"), Soup.slots, buffers: [strains]) { $0.set(self.laws, 1) }
            cb.run(c.pipeline("seedSoup"), count, buffers: [molecules[0]]) { $0.set(self.laws, 1) }
        }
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
        cb.run(c.pipeline("interact"), count, buffers: [molecules[1], molecules[0], start, strains]) { $0.set(self.laws, 4) }
        if n % 64 == 0 { census(cb) }
        if n % every == 0, laws.mutation > 0 {
            cb.run(c.pipeline("miscopy"), 1, buffers: [molecules[0], strains, freed, copy]) { $0.set(self.laws, 4) }
            cb.run(c.pipeline("adopt"), count, buffers: [molecules[0], copy]) { $0.set(self.laws, 2) }
        }
    }

    private func census(_ cb: MTLCommandBuffer) {
        clear(cb, alive)
        cb.run(c.pipeline("strainCount"), count, buffers: [molecules[0], alive])
        cb.run(c.pipeline("strainFree"), 1, buffers: [alive, freed]) { $0.set(self.laws, 2) }
    }

    func expose(_ cb: MTLCommandBuffer) {
        let p = MTLRenderPassDescriptor()
        for (i, t) in [body, pigment].enumerated() {
            p.colorAttachments[i].texture = t
            p.colorAttachments[i].loadAction = .clear
            p.colorAttachments[i].clearColor = MTLClearColorMake(0, 0, 0, 0)
            p.colorAttachments[i].storeAction = .store
        }
        let e = cb.makeRenderCommandEncoder(descriptor: p)!
        e.setRenderPipelineState(dots)
        e.setVertexBuffer(molecules[0], offset: 0, index: 0)
        e.setVertexBuffer(strains, offset: 0, index: 1)
        var l = laws, k = look
        e.setVertexBytes(&l, length: MemoryLayout<Laws>.stride, index: 2)
        e.setVertexBytes(&k, length: 8, index: 3)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        e.endEncoding()
        cb.mips(body, pigment)
    }

    func stats() -> [(String, Double)] {
        c.now { census($0) }
        let n = c.read(alive, UInt32(), Soup.slots).map(Double.init), living = n.dropFirst().filter { $0 > 0 }, all = living.reduce(0, +)
        return [("free", n[0] / Double(count)), ("strains", Double(living.count)),
                ("effective", all > 0 ? 1 / living.map { ($0 / all) * ($0 / all) }.reduce(0, +) : 0)]
    }
}

@main enum Main { static func main() { prototype("soup", across: 1152) { Soup($0) } } }
