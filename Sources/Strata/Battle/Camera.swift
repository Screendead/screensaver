import Metal
import simd
import StrataCore

/// A battle as an aircraft's camera sees it, and as its thermal sight does (Shaders/Battle/Scape.metal, Troop.metal and Reek.metal): one display's, in place of the strategist's map.
/// What command knows and wants lies over the thermal picture as an analyst's marks; the camera's has nothing on it that is not in the field.
final class Camera {
    private let scape = Scape(), feed = Feed(), entry = Entry()
    private var umbra: MTLTexture!, picture: MTLTexture!

    func draw(_ cb: MTLCommandBuffer, _ look: Look, _ battle: Battle, sway: MTLTexture, into out: MTLTexture) {
        let lab = battle.lab, gpu = lab.gpu.through(look), size = out.size, havoc = battle.havoc, reek = battle.reek, ground = battle.ground, atlas = havoc.atlas!, part = look.part
        let inks = battle.command.houses.map(\.ink), shots = Int(battle.rules.shots), bursts = Int(battle.rules.bursts) * Battle.burstTicks
        // Where men are few they are drawn larger than life for the camera, or nobody would find them.
        // In a city it is near enough for a man to be a man beside a car: nobody there is more than a third larger than life (MAN in Troop.metal is a fifth of that).
        // By day the ground is warm, and a thermal sight that is to show living men sets its black by the ground: they are drawn a little larger and warmer, it darker (plateFragment).
        // By night and at sunrise nothing of this is so.
        let few = [.worldWar, .jets, .drones].contains(battle.engagement.era) ? Float(2.6) : 2
        let larger: Float = look.optic != Optic.satellite.number ? (look.optic != Optic.thermal.number ? 1 : battle.engagement.action == .trenches ? few : battle.engagement.action == .battle ? 1 + 0.7 * look.warm : 1) : lab.number("larger", battle.engagement.action == .streets ? 1.1 : [.worldWar, .jets, .drones].contains(battle.engagement.era) ? 1.9 : battle.engagement.era == .greatWar ? 1.5 : 1.1)
        // Men who have lain three days before a place, or held it, do not stand as on parade.
        var seen = SIMD2(larger, look.optic == Optic.satellite.number && battle.command.besieging != nil ? 2.2 : 1)
        var tale = havoc.tale, wind = havoc.wind, rules = battle.rules, look = look
        if look.optic == Optic.satellite.number, battle.engagement.action == .streets, let b = battle.command.field.setting?.buildings.min(by: { simd_distance($0.at, look.center) < simd_distance($1.at, look.center) }) { look.turn(along: b.way) }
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
        whole(e, "plateFragment", [scape.coat, scape.lie, umbra, ground.grain, reek.now])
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
            entry.draw(e, gpu, look, battle, larger: larger)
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
        // Before a place that has been trodden for three days it hangs thin and low, and nothing in it burns unless there is powder.
        if battle.command.besieging != nil { dust.w = battle.engagement.era == .powder ? 0.5 : 0 }
        e.setFragmentBytes(&dust, length: 16, index: 3)
        whole(e, "reekFragment", [reek.before, reek.now, ground.grain])
        bind(e, "blastVertex", "craterFragment", [battle.bursts])
        strips(e, bursts)
        list(e, "blastVertex", "craterFragment", atlas.ruins)
        bind(e, "cinderVertex", "strokeFragment", [havoc.cinders])
        strips(e, Havoc.cinders)
        lay(.air, e)

        defer { feed.take(cb, lab, picture, look, air: Camera.air(battle.engagement.action), into: out) }
        // The camera sees the field and nothing else.
        guard look.optic != Optic.satellite.number else { e.endEncoding(); return }
        inks.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 3) }
        whole(e, "frontFragment", [sway])
        atlas.draw(e, gpu, look, inks: inks)
        list(e, "citadelVertex", "citadelFragment", seats)
        list(e, "knellVertex", "knellFragment", [tale], each: 4)
        list(e, "bannerVertex", "bannerFragment", havoc.officers(part))
        lay(.chart, e)
        e.endEncoding()
    }
}

extension Camera {
    /// The weather over each sort of fight (Feed.take). Over a siege one bank of cloud at the most, far broader than the place: its edge is all the picture ever has of it.
    static func air(_ action: Action) -> SIMD4<Float> {
        switch action { case .battle: SIMD4(0.5, 0, 520, 0.86); case .siege: SIMD4(0.8, 0.5, 3400, 0.93); case .streets: SIMD4(0.6, 0.5, 2600, 0.92); default: SIMD4(1, 1, 520, 0.86) }
    }
}

extension Battle {
    /// What the camera looks at: the ground between the armies, or a stronghold and whoever lies before it.
    package func gazed(shape: Double) -> (SIMD2<Double>, Double)? { var g = Gaze(); return gazed(&g, shape: shape, now: 0) }
    func gazed(_ g: inout Gaze, shape: Double, now: Float) -> (SIMD2<Double>, Double)? {
        if command.field.stronghold != nil { return framed(0, shape: shape, steady: true) }
        let field = SIMD2<Float>(command.field.size), camps = command.field.camps.prefix(command.sides), across = min(Double(field.x), Double(field.y) * shape) * 0.985 * Double(lab.number("near", engagement.action == .streets ? 0.30 : 0.58))
        // In a city it has the building that is fought for, from near enough that a man is a man.
        if engagement.action == .streets { return g.cuts(to: command.scene, across: across * Double(lab.number("house", 0.74)), field: field, shape: shape) }
        if engagement.action == .trenches, let a = command.campaign?.attack {
            // A front is too long to be seen from near: the camera has the sector of the attack there is, from before its first shell.
            let y = Campaign.middle(a.plan.sector, command.field), sector = [-0.12, 0, 0.12].map { (at: SIMD2(field.x / 2, y + $0 * field.y), much: Float(1)) }
            return g.rests(on: sector[1].at, across: across, field: field, shape: shape, fight: sector, now: now, patience: 0.2)
        }
        let fight = command.units.filter { !$0.phantom && $0.report.engaged > 0.02 }.map { (at: $0.report.at, much: $0.report.men * $0.report.engaged) }
        return g.rests(on: camps.reduce(SIMD2<Float>()) { $0 + $1.at + $1.face * $1.depth / 2 } / Float(camps.count), across: across, field: field, shape: shape, fight: fight, now: now)
    }
}
