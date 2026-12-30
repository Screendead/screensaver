import Metal
import simd
import StrataCore

/// A battle as an aircraft's camera sees it, and as its thermal sight does (Shaders/Battle/Scape.metal, Troop.metal and Reek.metal): one display's, in place of the strategist's map.
/// Neither has anything in it that is not in the field; over the satellite's lie the generals' plans and words.
final class Camera {
    private let scape = Scape(), feed = Feed(), entry = Entry(), overlay = Overlay()
    private var umbra: MTLTexture!, picture: MTLTexture!

    func draw(_ cb: MTLCommandBuffer, _ look: Look, _ battle: Battle, into out: MTLTexture) {
        let lab = battle.lab, gpu = lab.gpu.through(look), size = out.size, havoc = battle.havoc, reek = battle.reek, ground = battle.ground, atlas = havoc.atlas!, part = look.part
        let inks = battle.command.houses.map(\.ink), shots = Int(battle.rules.shots), bursts = Int(battle.rules.bursts) * Battle.burstTicks
        // From where the camera hangs a man is a speck: he is drawn larger than life, and the more so where men are few, or nobody would find them.
        // The thermal sight is near enough for them to be nearly their own size.
        let few = [.worldWar, .jets, .drones].contains(battle.engagement.era)
        let above = look.optic == Optic.satellite.number, larger = lab.number("larger", above ? (battle.engagement.action == .streets ? 3 : few ? 2.4 : 1.5) : few ? 1.9 : 1.3)
        // Men who have lain three days before a place, or held it, do not stand as on parade.
        var seen = SIMD2(larger, battle.command.besieging != nil ? 2.2 : 1)
        var tale = havoc.tale, wind = havoc.wind, rules = battle.rules, look = look
        if look.optic == Optic.satellite.number, battle.engagement.action == .streets, let b = battle.command.field.setting?.buildings.min(by: { simd_distance($0.at, look.center) < simd_distance($1.at, look.center) }) { look.turn(along: b.way) }
        if picture?.size != size { (umbra, picture) = (lab.texture(.r8Unorm, size, drawn: true), lab.texture(Board.light, size, drawn: true)) }
        let moves = look.optic == Optic.thermal.number
        if moves { look.settle() }
        scape.develop(cb, lab, look, ground, rules, blaze: havoc.blaze, wear: reek.wear, moves: moves)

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
        // The men, in the order they are always drawn in: what is seen of them, then what their units and their arms are, and `seen`, for men, their shadows and their pikes alike.
        func men(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ seen: SIMD2<Float>, points: Bool = false, _ laying: GPU.Laying = .over, into: MTLPixelFormat = Board.light) {
            var seen = seen
            bind(e, vertex, fragment, [battle.men, battle.guises.men(battle.n), battle.guises.roll], points: points, laying, into: into)
            e.setVertexBuffer(battle.latest, offset: 0, index: 5)
            e.setVertexBuffer(battle.drills, offset: 0, index: 6)
            e.setVertexBytes(&seen, length: 8, index: 7)
        }
        func lay(_ depth: Depth, _ e: MTLRenderCommandEncoder) { for l in battle.layers where l.depth == depth { l.draw(e, gpu, look, battle) } }

        var e = target(umbra, .clear)
        if look.optic == Optic.satellite.number {
            men(e, "trooperShadeVertex", "trooperShadeFragment", seen, .most, into: .r8Unorm)
            strips(e, battle.count)
            for l in battle.layers { l.shade(e, gpu, look, battle) }
        }
        e.endEncoding()

        e = target(picture, .dontCare)
        // How the land lies (`lie` in Scape.metal) is there for all that is drawn from here on.
        e.setFragmentTexture(scape.lie, index: 7)
        // And where no sun comes, for whatever lays ground of its own over the land.
        e.setFragmentTexture(umbra, index: 6)
        e.setFragmentTexture(reek.wear, index: 8)
        whole(e, "plateFragment", [scape.coat, scape.lie, umbra, ground.grain, reek.now, reek.wore])
        var country = ground.country
        e.setFragmentBytes(&country, length: MemoryLayout<Ground.Country>.stride, index: 1)
        e.setFragmentBytes(&wind, length: 8, index: 2)
        e.setFragmentTexture(ground.grain, index: 0)
        let seats = atlas.citadels.map { var c = $0; c.beat -= (1 - part) * c.haste / battle.pace; return c }
        // A stronghold is a seat of its own.
        if look.optic != Optic.satellite.number || battle.command.besieging == nil { list(e, "redoubtVertex", "redoubtFragment", seats) }
        lay(.ground, e)
        bind(e, "fallenVertex", "fallenFragment", [battle.graves], points: true)
        e.setVertexBuffer(battle.bursts, offset: 0, index: 3)
        e.setVertexBytes(&rules.bursts, length: 4, index: 4)
        var toll = battle.toll(part)
        e.setVertexBytes(&toll, length: 4, index: 5)
        e.drawPrimitives(type: .point, indirectBuffer: battle.heads, indirectBufferOffset: 8)
        men(e, "trooperVertex", "trooperFragment", seen, points: true)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: battle.count)
        if battle.command.era.troops.contains(where: { $0.drill.pole > 0 }) {
            men(e, "pikeVertex", "strokeFragment", seen)
            zip(atlas.stirred, atlas.stir).map { simd_mix($0, $1, SIMD2(repeating: part)) }.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 8) }
            strips(e, battle.count)
        }
        // Cold cloth is nothing to a thermal sight.
        if look.optic == Optic.satellite.number {
            bind(e, "flagVertex", "flagFragment", [battle.guises.colours(battle.n)], points: true)
            e.setVertexBuffer(battle.latest, offset: 0, index: 3)
            e.setVertexBytes(&wind, length: 8, index: 4)
            e.setVertexBytes(&seen, length: 8, index: 5)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: battle.command.units.count)
        }
        if look.optic == Optic.satellite.number, battle.engagement.action == .streets, let fronts = ground.fronts {
            // Roofs and crowns over whoever is under them; and of those the fire at their muzzles, which comes out of the windows.
            fronts.cover(e, look, battle)
            men(e, "trooperVertex", "trooperFragment", SIMD2(larger, -1), points: true)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: battle.count)
        }
        if battle.engagement.action == .streets { entry.draw(e, gpu, look, battle, larger: larger) }
        lay(.men, e)
        var tail = 0.6 * battle.pace / 30, cells = UInt32(havoc.blaze.width), dust = simd_mix(ground.country.soil, ground.country.sand, SIMD4(repeating: 0.6)) * 1.25
        bind(e, "shotVertex", "strokeFragment", [battle.shots])
        var cools: UInt32 = 0
        e.setVertexBytes(&tail, length: 4, index: 3)
        e.setVertexBytes(&cools, length: 4, index: 4)
        strips(e, shots)
        whole(e, "pyreFragment", [havoc.blaze, ground.grain, havoc.blazed])
        bind(e, "flameVertex", "strokeFragment", [havoc.hearths])
        e.setVertexBytes(&wind, length: 8, index: 3)
        e.setVertexBytes(&cells, length: 4, index: 4)
        e.drawPrimitives(type: .triangleStrip, indirectBuffer: havoc.lit, indirectBufferOffset: 0)
        // Before a place that has been trodden for three days it hangs thin and low, and nothing in it burns unless there is powder.
        if battle.command.besieging != nil { dust.w = battle.engagement.era == .powder ? 1 : 0 }
        e.setFragmentBytes(&dust, length: 16, index: 3)
        whole(e, "reekFragment", [reek.before, reek.now, ground.grain])
        bind(e, "blastVertex", "craterFragment", [battle.bursts])
        strips(e, bursts)
        list(e, "blastVertex", "craterFragment", atlas.ruins)
        bind(e, "cinderVertex", "strokeFragment", [havoc.cinders])
        strips(e, Havoc.cinders)
        lay(.air, e)
        e.endEncoding()
        feed.take(cb, lab, picture, look, air: Camera.air(battle.engagement.action), into: out)
        guard look.optic == Optic.satellite.number else { return }
        overlay.lay(cb, lab, look, into: out) { e, gpu, look in
            var look = look
            let inks = battle.lit(look), standards = havoc.officers(part).filter { $0.rank == 0 }
            atlas.draw(e, gpu, look, inks: inks, great: battle.command.time < 0 ? false : nil, into: Overlay.format)
            // Whoever's words they are stands under a standard, as he does on the map.
            if !standards.isEmpty, let b = standards.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) {
                e.setRenderPipelineState(gpu.shape("bannerVertex", "bannerFragment", Overlay.format))
                e.setVertexBuffer(b, offset: 0, index: 0)
                e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
                inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
                e.setVertexBytes(&tale, length: MemoryLayout<Havoc.Tale>.stride, index: 3)
                e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
                strips(e, standards.count)
            }
            for l in battle.layers { l.chart(e, gpu, look, battle, into: Overlay.format) }
        }
    }
}

extension Camera {
    /// The weather over each sort of fight (Feed.take). Over a siege one bank of cloud at the most, far broader than the place: its edge is all the picture ever has of it.
    static func air(_ action: Action) -> SIMD4<Float> {
        switch action { case .battle: SIMD4(0.5, 0, 520, 0.86); case .siege: SIMD4(0.8, 0.3, 3400, 0.95); case .streets: SIMD4(0.4, 0.2, 2600, 0.95); default: SIMD4(0.7, 0.4, 900, 0.93) }
    }
}
