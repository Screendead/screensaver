import Metal
import simd
import StrataCore

/// A battle as a satellite's camera sees it, and as a thermal camera does (Shaders/Battle/Scape.metal, Troop.metal and Reek.metal): one display's, in place of the strategist's map.
/// What command knows and wants lies over the photograph as an analyst's marks.
final class Camera {
    private let scape = Scape()
    private var umbra: MTLTexture!, picture: MTLTexture!

    func draw(_ cb: MTLCommandBuffer, _ look: Look, _ battle: Battle, sway: MTLTexture, into out: MTLTexture) {
        let lab = battle.lab, gpu = lab.gpu, size = out.size, havoc = battle.havoc, reek = battle.reek, ground = battle.ground, atlas = havoc.atlas!, part = look.part
        let inks = battle.command.houses.map(\.ink), shots = Int(battle.rules.shots), bursts = Int(battle.rules.bursts) * Battle.burstTicks
        var tale = havoc.tale, wind = havoc.wind, rules = battle.rules, look = look
        if picture?.size != size { (umbra, picture) = (lab.texture(.r8Unorm, size, drawn: true), lab.texture(Board.light, size, drawn: true)) }
        scape.develop(cb, lab, look, ground, rules, blaze: havoc.blaze, wear: reek.wear)

        func target(_ t: MTLTexture, _ load: MTLLoadAction) -> MTLRenderCommandEncoder {
            let d = MTLRenderPassDescriptor()
            (d.colorAttachments[0].texture, d.colorAttachments[0].loadAction, d.colorAttachments[0].storeAction) = (t, load, .store)
            return cb.makeRenderCommandEncoder(descriptor: d)!
        }
        // Buffers bind to the vertex function in the order given, then the look and the inks; the look to the fragment as well.
        func bind(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ buffers: [MTLBuffer], points: Bool = false, _ laying: GPU.Laying = .over, into: MTLPixelFormat = Board.light) {
            e.setRenderPipelineState(gpu.shape(vertex, fragment, into, points: points, laying))
            e.setVertexBuffers(buffers, offsets: buffers.map { _ in 0 }, range: 0..<buffers.count)
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: buffers.count)
            inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: buffers.count + 1) }
            e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        }
        func whole(_ e: MTLRenderCommandEncoder, _ fragment: String, _ textures: [MTLTexture]) {
            bind(e, "wholeVertex", fragment, [])
            e.setFragmentBytes(&rules, length: MemoryLayout<Battle.Rules>.stride, index: 1)
            e.setFragmentBytes(&wind, length: 8, index: 2)
            e.setFragmentTextures(textures, range: 0..<textures.count)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        func strips(_ e: MTLRenderCommandEncoder, _ count: Int) { if count > 0 { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count) } }
        func list<T>(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ values: [T], each: Int = 1) {
            guard !values.isEmpty, let b = values.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
            bind(e, vertex, fragment, [b])
            e.setVertexBytes(&tale, length: MemoryLayout<Havoc.Tale>.stride, index: 3)
            strips(e, values.count * each)
        }
        func lay(_ depth: Depth, _ e: MTLRenderCommandEncoder) { for l in battle.layers where l.depth == depth { l.draw(e, gpu, look, battle) } }

        var e = target(umbra, .clear)
        if look.optic == Optic.satellite.number {
            bind(e, "trooperShadeVertex", "trooperShadeFragment", [battle.men], .most, into: .r8Unorm)
            e.setVertexBuffer(battle.latest, offset: 0, index: 3)
            e.setVertexBuffer(battle.drills, offset: 0, index: 4)
            strips(e, battle.count)
            for l in battle.layers { l.shade(e, gpu, look, battle) }
        }
        e.endEncoding()

        e = target(picture, .dontCare)
        // How the land lies (`lie` in Scape.metal) is there for all that is drawn from here on.
        e.setFragmentTexture(scape.lie, index: 7)
        // And where no sun comes, for whatever lays ground of its own over the land.
        e.setFragmentTexture(umbra, index: 6)
        whole(e, "plateFragment", [scape.coat, scape.lie, umbra, ground.grain, reek.now])
        var country = ground.country
        e.setFragmentBytes(&country, length: MemoryLayout<Ground.Country>.stride, index: 1)
        e.setFragmentBytes(&wind, length: 8, index: 2)
        e.setFragmentTexture(ground.grain, index: 0)
        let seats = atlas.citadels.map { var c = $0; c.beat -= (1 - part) * c.haste / battle.pace; return c }
        list(e, "redoubtVertex", "redoubtFragment", seats)
        lay(.ground, e)
        bind(e, "fallenVertex", "fallenFragment", [battle.graves], points: true)
        e.drawPrimitives(type: .point, indirectBuffer: battle.heads, indirectBufferOffset: 8)
        bind(e, "trooperVertex", "trooperFragment", [battle.men], points: true)
        e.setVertexBuffer(battle.latest, offset: 0, index: 3)
        e.setVertexBuffer(battle.drills, offset: 0, index: 4)
        e.setVertexBytes(&wind, length: 8, index: 5)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: battle.count)
        if battle.command.era.troops.contains(where: { $0.drill.pole > 0 }) {
            bind(e, "poleVertex", "strokeFragment", [battle.men])
            e.setVertexBuffer(battle.latest, offset: 0, index: 3)
            zip(atlas.stirred, atlas.stir).map { $0 + ($1 - $0) * part }.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 5) }
            e.setVertexBuffer(battle.drills, offset: 0, index: 6)
            strips(e, battle.count)
        }
        lay(.men, e)
        var tail = 0.6 * battle.pace / 30, cells = UInt32(havoc.blaze.width), dust = simd_mix(ground.country.soil, ground.country.sand, SIMD4(repeating: 0.6)) * 1.25
        bind(e, "shotVertex", "strokeFragment", [battle.shots])
        var cools: UInt32 = 0
        e.setVertexBytes(&tail, length: 4, index: 3)
        e.setVertexBytes(&cools, length: 4, index: 4)
        strips(e, shots)
        whole(e, "pyreFragment", [havoc.blaze, ground.grain])
        bind(e, "flameVertex", "strokeFragment", [havoc.hearths])
        e.setVertexBytes(&wind, length: 8, index: 3)
        e.setVertexBytes(&cells, length: 4, index: 4)
        e.drawPrimitives(type: .triangleStrip, indirectBuffer: havoc.lit, indirectBufferOffset: 0)
        e.setFragmentBytes(&dust, length: 16, index: 3)
        whole(e, "reekFragment", [reek.before, reek.now, ground.grain])
        bind(e, "blastVertex", "craterFragment", [battle.bursts])
        strips(e, bursts)
        list(e, "blastVertex", "craterFragment", atlas.ruins)
        bind(e, "cinderVertex", "strokeFragment", [havoc.cinders])
        strips(e, Havoc.cinders)
        lay(.air, e)

        inks.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 3) }
        whole(e, "frontFragment", [sway])
        for a in atlas.arrows {
            var sweep = a.sweep
            bind(e, "planVertex", "planFragment", [a.points])
            e.setVertexBytes(&sweep, length: MemoryLayout<Atlas.Sweep>.stride, index: 3)
            e.setFragmentBytes(&sweep, length: MemoryLayout<Atlas.Sweep>.stride, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: a.count * 2)
        }
        list(e, "citadelVertex", "citadelFragment", seats)
        list(e, "knellVertex", "knellFragment", [tale], each: 4)
        list(e, "bannerVertex", "bannerFragment", havoc.officers(part))
        lay(.chart, e)
        e.endEncoding()

        let last = cb.makeComputeCommandEncoder()!
        last.setComputePipelineState(gpu.pipeline("expose")!)
        last.setTextures([picture, out], range: 0..<2)
        last.setBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        last.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        last.endEncoding()
    }
}
