import Metal
import simd
import StrataCore

/// One display's picture of a battle (Shaders/Battle/Ground.metal and Board.metal, whose Look this mirrors).
final class Board {
    struct Look {
        var center: SIMD2<Float>, span: SIMD2<Float>, out: SIMD2<Float>
        var line: Float, part: Float, time: Float, dawn: Float, dusk: Float, headroom: Float
        var encoded: UInt32, n: UInt32, rate: Float
    }
    /// The format light is gathered in: linear, and well above white.
    static let light = MTLPixelFormat.rg11b10Float

    private var trail: MTLTexture!, picture: MTLTexture!, bend: MTLTexture!, drawn: Double?
    /// Who holds the ground, for each of the frames that may be on their way.
    private var sways: [MTLTexture] = [], frame = 0

    /// The battle `part` of the way from its last tick but one to its last, over the whole of `out`. `dawn` and `dusk`, 0 to 1: how far it
    /// has come up out of the dark, which takes about 3 s, and gone back into it, which takes about 4.
    func draw(_ cb: MTLCommandBuffer, _ battle: Battle, part: Float, into out: MTLTexture, headroom: Float, dawn: Float = 1, dusk: Float = 0, fixed: (SIMD2<Double>, Double)? = nil) {
        let inks = battle.command.houses.map(\.ink), lab = battle.lab, gpu = lab.gpu, size = out.size, field = SIMD2<Double>(battle.command.field.size), fresh = picture?.size != size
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
        zip(atlas.before, atlas.held).map { simd_mix($0, $1, SIMD4(repeating: part)) }.withUnsafeBytes {
            sway.replace(region: MTLRegionMake2D(0, 0, sway.width, sway.height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: sway.width * 16)
        }
        let shape = Double(size.x) / Double(size.y), wide = min(field.x, field.y * shape) * 0.985, (center, across) = fixed ?? (field / 2, wide)
        // `gone`: thirtieths of the onlooker's seconds since the last picture.
        let now = Double(battle.n - 1) + Double(part), ticks = min(max(now - (drawn ?? now), 0), 4), gone = Float(ticks) * 30 / battle.pace
        drawn = now
        let look = Look(center: SIMD2<Float>(center), span: SIMD2(Float(across), Float(across / shape)), out: SIMD2<Float>(size), line: max(1.25 * Float(size.x) / 1728, 1),
                        part: part, time: Float(now) / battle.pace, dawn: dawn, dusk: dusk, headroom: headroom, encoded: out.pixelFormat == .rgba16Float ? 0 : 1, n: UInt32(battle.n), rate: battle.pace)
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
            zip(atlas.stirred, atlas.stir).map { $0 + ($1 - $0) * part }.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 5) }
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: battle.count)
        }
        func strips(_ e: MTLRenderCommandEncoder, _ count: Int) { if count > 0 { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count) } }
        func fire(_ e: MTLRenderCommandEncoder, tail: Float) {
            var tail = tail * battle.pace / 30
            bind(e, "shotVertex", "strokeFragment", [battle.shots])
            e.setVertexBytes(&tail, length: 4, index: 3)
            strips(e, shots)
        }
        func list<T>(_ e: MTLRenderCommandEncoder, _ vertex: String, _ fragment: String, _ values: [T], each: Int = 1, _ laying: GPU.Laying = .over, into: MTLPixelFormat = Board.light) {
            guard !values.isEmpty, let b = values.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
            bind(e, vertex, fragment, [b], laying, into: into)
            e.setVertexBytes(&tale, length: MemoryLayout<Havoc.Tale>.stride, index: 3)
            strips(e, values.count * each)
        }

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
                fire(e, tail: 1 + t)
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
        for a in atlas.arrows {
            var sweep = a.sweep
            bind(e, "planVertex", "planFragment", [a.points])
            e.setVertexBytes(&sweep, length: MemoryLayout<Atlas.Sweep>.stride, index: 3)
            e.setFragmentBytes(&sweep, length: MemoryLayout<Atlas.Sweep>.stride, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: a.count * 2)
        }
        bind(e, "graveVertex", "soldierFragment", [battle.graves], points: true)
        e.drawPrimitives(type: .point, indirectBuffer: battle.heads, indirectBufferOffset: 8)
        bind(e, "wholeVertex", "trailFragment", [])
        e.setFragmentTexture(trail, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        men(e, "soldierVertex", "soldierFragment")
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
        list(e, "citadelVertex", "citadelFragment", atlas.citadels.map { var c = $0; c.beat -= (1 - part) * c.haste / battle.pace; return c })
        list(e, "knellVertex", "knellFragment", [tale], each: 4)
        list(e, "orderVertex", "strokeFragment", havoc.orders, each: Havoc.orderSteps)
        list(e, "bannerVertex", "bannerFragment", havoc.officers(part))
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
    /// so much of it as the encoder's blend colour says.
    enum Laying { case over, sum, veil, cooling }

    func shape(_ vertex: String, _ fragment: String, _ target: MTLPixelFormat, points: Bool = false, _ laying: Laying = .over) -> MTLRenderPipelineState {
        pipeline("shape \(vertex) \(fragment) \(target.rawValue) \(laying)") {
            let d = MTLRenderPipelineDescriptor(), a = d.colorAttachments[0]!
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.inputPrimitiveTopology = points ? .point : .triangle
            a.pixelFormat = target
            a.isBlendingEnabled = true
            let (from, to): (MTLBlendFactor, MTLBlendFactor) = switch laying { case .over: (.one, .oneMinusSourceAlpha); case .sum: (.one, .one); case .veil: (.destinationColor, .zero); case .cooling: (.one, .blendColor) }
            if case .cooling = laying { a.rgbBlendOperation = .reverseSubtract }
            (a.sourceRGBBlendFactor, a.destinationRGBBlendFactor, a.sourceAlphaBlendFactor, a.destinationAlphaBlendFactor) = (from, to, from, to)
            return d
        }!
    }
}
