import Metal
import simd
import StrataCore

extension Battle {
    /// Each side's ink, with as much of its light as it has while somebody is told of another.
    func lit(_ look: Look) -> [SIMD4<Float>] { command.houses.indices.map { command.houses[$0].ink * (look.optic == Optic.strategic.number ? command.telling.light($0, at: look.time) : 1) } }
}

/// One display's picture of a battle (Shaders/Battle/Ground.metal and Board.metal).
final class Board: Easel {
    /// The format light is gathered in: linear, and well above white.
    static let light = MTLPixelFormat.rg11b10Float

    private unowned let battle: Battle
    private var trail: MTLTexture!, picture: MTLTexture!, bend: MTLTexture!, drawn: Double?
    /// Who holds the ground, for each of the frames that may be on their way.
    private var sways: [MTLTexture] = [], frame = 0
    /// In place of all of these while the battle is seen through a camera.
    private var camera: Camera?, gaze = Gaze()

    init(_ battle: Battle) { self.battle = battle }

    func draw(_ cb: MTLCommandBuffer, part: Float, into out: MTLTexture, headroom: Float, optic: Optic, dawn: Float, dusk: Float, fixed: (SIMD2<Double>, Double)?) {
        let lab = battle.lab, gpu = lab.gpu, size = out.size, fresh = optic == .strategic && picture?.size != size
        if fresh {
            trail = lab.texture(Board.light, size, drawn: true)
            picture = lab.texture(Board.light, size, drawn: true)
            bend = lab.texture(.rg16Float, size / 4, drawn: true)
        }
        // A battle nobody has begun to fight has nothing to show.
        guard let atlas = battle.havoc.atlas else { return }
        if sways.first?.size != atlas.squares {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: atlas.squares.x, height: atlas.squares.y, mipmapped: false)
            d.storageMode = .shared
            sways = (0..<4).map { _ in gpu.device.makeTexture(descriptor: d)! }
        }
        frame += 1
        let sway = sways[frame % sways.count]
        // Where there are trenches they are the front.
        zip(atlas.before, atlas.held).map { battle.command.campaign != nil ? .zero : simd_mix($0, $1, SIMD4(repeating: part)) }.withUnsafeBytes {
            sway.replace(region: MTLRegionMake2D(0, 0, sway.width, sway.height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: sway.width * 16)
        }
        // `gone`: thirtieths of the onlooker's seconds since the last picture.
        let now = Double(battle.n - 1) + Double(part), ticks = min(max(now - (drawn ?? now), 0), 4), gone = Float(ticks) * 30 / battle.pace
        drawn = now
        let look = Look(battle, field: SIMD2<Float>(battle.command.field.size), part: part, into: out, headroom: headroom, optic: optic, dawn: dawn, dusk: dusk, fixed: fixed ?? (optic == .satellite ? battle.gazed(&gaze, shape: Double(out.width) / Double(out.height), now: battle.seconds) : optic != .strategic && battle.glide != nil ? nil : battle.framed(part, shape: Double(out.width) / Double(out.height)))), inks = battle.lit(look)
        guard optic == .strategic else {
            (picture, camera) = (nil, camera ?? Camera())
            camera!.draw(cb, look, battle, sway: sway, into: out)
            return
        }
        camera = nil
        let havoc = battle.havoc, shots = Int(battle.rules.shots), bursts = Int(battle.rules.bursts) * Battle.burstTicks
        var tale = havoc.tale
        // Buffers bind to the vertex function in the order given, then the look and the inks; the look to the fragment as well.
        func bind(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ buffers: [MTLBuffer], points: Bool = false, _ laying: GPU.Laying = .over, into: MTLPixelFormat = Board.light) {
            var look = look
            e.setRenderPipelineState(gpu.shape(vertex, fragment, into, points: points, laying))
            e.setVertexBuffers(buffers, offsets: buffers.map { _ in 0 }, range: 0..<buffers.count)
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: buffers.count)
            inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: buffers.count + 1) }
            e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        }
        func men(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String) {
            bind(e, vertex, fragment, [battle.men], points: true)
            e.setVertexBuffer(battle.latest, offset: 0, index: 3)
            e.setVertexBytes(&tale, length: MemoryLayout<Havoc.Tale>.stride, index: 4)
            zip(atlas.stirred, atlas.stir).map { simd_mix($0, $1, SIMD2(repeating: part)) }.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 5) }
            e.setVertexBuffer(battle.drills, offset: 0, index: 6)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: battle.count)
        }
        /// Spears, for an age that has any.
        func poles(_ e: MTLRenderCommandEncoder) {
            guard battle.command.era.troops.contains(where: { $0.drill.pole > 0 }) else { return }
            bind(e, "poleVertex", "strokeFragment", [battle.men])
            e.setVertexBuffer(battle.latest, offset: 0, index: 3)
            zip(atlas.stirred, atlas.stir).map { simd_mix($0, $1, SIMD2(repeating: part)) }.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 5) }
            e.setVertexBuffer(battle.drills, offset: 0, index: 6)
            strips(e, battle.count)
        }
        func strips(_ e: MTLRenderCommandEncoder, _ count: Int) { if count > 0 { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count) } }
        func fire(_ e: MTLRenderCommandEncoder, tail: Float, cools: Bool = false) {
            // In a siege one arrow in three is drawn (2): the rain from the walls is not the story.
            var tail = tail * battle.pace / 30, cools: UInt32 = (cools ? 1 : 0) | (battle.command.besieging != nil ? 2 : 0)
            bind(e, "shotVertex", "strokeFragment", [battle.shots])
            e.setVertexBytes(&tail, length: 4, index: 3)
            e.setVertexBytes(&cools, length: 4, index: 4)
            strips(e, shots)
        }
        func list<T>(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ values: [T], each: Int = 1, _ laying: GPU.Laying = .over, into: MTLPixelFormat = Board.light) {
            guard !values.isEmpty, let b = values.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
            bind(e, vertex, fragment, [b], laying, into: into)
            e.setVertexBytes(&tale, length: MemoryLayout<Havoc.Tale>.stride, index: 3)
            strips(e, values.count * each)
        }

        func lay(_ depth: Depth, _ e: MTLRenderCommandEncoder) { for l in battle.layers where l.depth == depth { l.draw(e, gpu, look, battle) } }

        // A moment drawn twice leaves its trails as they were.
        if fresh || ticks > 0 {
            let e = target(cb, trail, fresh ? .clear : .load), t = gone
            var lost = 0.004 * t
            bind(e, "wholeVertex", "coolFragment", [], .cooling)
            e.setBlendColor(red: pow(0.80, t), green: pow(0.80, t), blue: pow(0.82, t), alpha: 1)
            e.setFragmentBytes(&lost, length: 4, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if ticks > 0, dawn >= 1, dusk <= 0 {
                men(e, "wakeVertex", "speckFragment")
                fire(e, tail: 1 + t, cools: true)
            }
            e.endEncoding()
        }
        var e = target(cb, bend, .clear)
        bind(e, "bendVertex", "bendFragment", [battle.bursts], .sum, into: bend.pixelFormat)
        strips(e, bursts)
        list(e, "bendVertex", "bendFragment", atlas.ruins, .sum, into: bend.pixelFormat)
        e.endEncoding()

        e = target(cb, picture, .dontCare)
        battle.ground.draw(e, gpu, look, battle.rules, sway: sway, inks: inks)
        if let trees = battle.ground.trees {
            bind(e, "charVertex", "charFragment", [trees], points: true)
            e.setVertexTexture(havoc.blaze, index: 0)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: battle.ground.treeCount)
        }
        if dawn < 1 || dusk > 0 {
            var rules = battle.rules, tint = battle.ground.tint
            bind(e, "wholeVertex", "veilFragment", [], .veil)
            e.setFragmentBytes(&rules, length: MemoryLayout<Battle.Rules>.stride, index: 1)
            e.setFragmentBytes(&tint, length: MemoryLayout<Ground.Tint>.stride, index: 2)
            e.setFragmentTexture(battle.ground.relief, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        lay(.ground, e)
        atlas.draw(e, gpu, look, inks: inks, great: battle.command.time < 0 ? false : nil)
        bind(e, "graveVertex", "soldierFragment", [battle.graves], points: true)
        var shown: Float = battle.command.campaign == nil ? 1 : 6
        e.setVertexBytes(&shown, length: 4, index: 3)
        e.drawPrimitives(type: .point, indirectBuffer: battle.heads, indirectBufferOffset: 8)
        bind(e, "wholeVertex", "trailFragment", [])
        e.setFragmentTexture(trail, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        poles(e)
        men(e, "soldierVertex", "soldierFragment")
        lay(.men, e)
        fire(e, tail: 0.6)
        var wind = havoc.wind, cells = UInt32(havoc.blaze.width)
        bind(e, "flameVertex", "strokeFragment", [havoc.hearths])
        e.setVertexBytes(&wind, length: 8, index: 3)
        e.setVertexBytes(&cells, length: 4, index: 4)
        e.drawPrimitives(type: .triangleStrip, indirectBuffer: havoc.lit, indirectBufferOffset: 0)
        bind(e, "blastVertex", "blastFragment", [battle.bursts])
        strips(e, bursts)
        list(e, "blastVertex", "blastFragment", atlas.ruins)
        bind(e, "cinderVertex", "strokeFragment", [havoc.cinders])
        strips(e, Havoc.cinders)
        lay(.air, e)
        list(e, "citadelVertex", "citadelFragment", atlas.citadels.map { var c = $0; c.beat -= (1 - part) * c.haste / battle.pace; return c })
        list(e, "knellVertex", "knellFragment", [tale], each: 4)
        list(e, "bannerVertex", "bannerFragment", havoc.officers(part))
        lay(.chart, e)
        e.endEncoding()

        let last = cb.makeComputeCommandEncoder()!
        last.setComputePipelineState(gpu.pipeline("present")!)
        last.setTextures([picture, out, bend], range: 0..<3)
        withUnsafeBytes(of: look) { last.setBytes($0.baseAddress!, length: $0.count, index: 0) }
        last.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        last.endEncoding()
    }

    private func target(_ cb: MTLCommandBuffer, _ t: MTLTexture, _ load: MTLLoadAction) -> MTLRenderCommandEncoder {
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = t
        d.colorAttachments[0].loadAction = load
        d.colorAttachments[0].storeAction = .store
        return cb.makeRenderCommandEncoder(descriptor: d)!
    }
}

extension GPU {
    /// How a shape is laid on what is there: over it, as far as its alpha says; added to it; as so many times what is there; or taken from
    /// so much of it as the encoder's blend colour says; or only where it is more than what is there.
    enum Laying { case over, sum, veil, cooling, most }

    func shape(_ vertex: String, _ fragment: String, _ target: MTLPixelFormat, points: Bool = false, _ laying: Laying = .over) -> MTLRenderPipelineState {
        pipeline("shape \(vertex) \(fragment) \(target.rawValue) \(laying)") {
            let d = MTLRenderPipelineDescriptor(), a = d.colorAttachments[0]!
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.inputPrimitiveTopology = points ? .point : .triangle
            a.pixelFormat = target
            a.isBlendingEnabled = true
            let (from, to): (MTLBlendFactor, MTLBlendFactor) = switch laying { case .over: (.one, .oneMinusSourceAlpha); case .sum: (.one, .one); case .veil: (.destinationColor, .zero); case .cooling: (.one, .blendColor); case .most: (.one, .one) }
            if case .cooling = laying { a.rgbBlendOperation = .reverseSubtract }
            if case .most = laying { (a.rgbBlendOperation, a.alphaBlendOperation) = (.max, .max) }
            (a.sourceRGBBlendFactor, a.destinationRGBBlendFactor, a.sourceAlphaBlendFactor, a.destinationAlphaBlendFactor) = (from, to, from, to)
            return d
        }!
    }
}
