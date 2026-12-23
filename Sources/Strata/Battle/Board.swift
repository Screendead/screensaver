import Metal
import simd
import StrataCore

/// One display's picture of a battle (Shaders/Battle/Ground.metal and Board.metal, whose Look this mirrors).
final class Board {
    struct Look {
        var center: SIMD2<Float>, span: SIMD2<Float>, out: SIMD2<Float>
        var line: Float, part: Float, time: Float, dawn: Float, dusk: Float, headroom: Float
        var encoded: UInt32, n: UInt32
    }
    /// The format light is gathered in: linear, and well above white.
    static let light = MTLPixelFormat.rg11b10Float

    private var trails: [MTLTexture] = [], picture: MTLTexture!, bend: MTLTexture!, drawn: Double?

    /// The battle `part` of the way from its last tick but one to its last, over the whole of `out`. `dawn` and `dusk`, 0 to 1: how far it
    /// has come up out of the dark, which takes about 3 s, and gone back into it, which takes about 4.
    func draw(_ cb: MTLCommandBuffer, _ battle: Battle, part: Float, into out: MTLTexture, headroom: Float, dawn: Float = 1, dusk: Float = 0, fixed: (SIMD2<Double>, Double)? = nil) {
        let inks = battle.command.houses.map(\.ink), lab = battle.lab, gpu = lab.gpu, size = out.size, field = SIMD2<Double>(battle.command.field.size), fresh = picture?.size != size
        if fresh {
            trails = (0..<2).map { _ in lab.texture(Board.light, size, drawn: true) }
            picture = lab.texture(Board.light, size, drawn: true)
            bend = lab.texture(.rg16Float, size / 4, drawn: true)
        }
        let shape = Double(size.x) / Double(size.y), wide = min(field.x, field.y * shape) * 0.985, (center, across) = fixed ?? (field / 2, wide)
        let now = Double(battle.n - 1) + Double(part), ticks = min(max(now - (drawn ?? now), 0), 4)
        drawn = now
        let look = Look(center: SIMD2<Float>(center), span: SIMD2(Float(across), Float(across / shape)), out: SIMD2<Float>(size), line: max(1.25 * Float(size.x) / 1728, 1),
                        part: part, time: Float(now) / Float(Battle.rate), dawn: dawn, dusk: dusk, headroom: headroom, encoded: out.pixelFormat == .rgba16Float ? 0 : 1, n: UInt32(battle.n))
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
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: battle.count)
        }
        func strips(_ e: MTLRenderCommandEncoder, _ count: Int) { if count > 0 { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count) } }
        func fire(_ e: MTLRenderCommandEncoder, tail: Float) {
            var tail = tail
            bind(e, "shotVertex", "strokeFragment", [battle.shots])
            e.setVertexBytes(&tail, length: 4, index: 3)
            strips(e, shots)
        }
        func list<T>(_ values: [T]) -> [MTLBuffer] { values.isEmpty ? [havoc.motes] : values.withUnsafeBytes { [gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)!] } }

        // A moment drawn twice leaves its trails as they were.
        if fresh || ticks > 0 {
            let c = pow(SIMD3(lab.number("red", 0.80), lab.number("green", 0.80), lab.number("blue", 0.82)), SIMD3(repeating: Float(ticks))), compute = cb.makeComputeCommandEncoder()!
            encode(compute, gpu, "cool", size, trails, fresh ? SIMD4(0, 0, 0, 1) : SIMD4(c, 0.004 * Float(ticks)))
            compute.endEncoding()
            trails.swapAt(0, 1)
        }
        if ticks > 0, dawn >= 1, dusk <= 0 {
            let e = target(cb, trails[0], .load)
            men(e, "wakeVertex", "speckFragment")
            fire(e, tail: 1 + Float(ticks))
            e.endEncoding()
        }
        var e = target(cb, bend, .clear)
        bind(e, "bendVertex", "bendFragment", [battle.bursts], .sum, into: bend.pixelFormat)
        strips(e, bursts)
        e.endEncoding()

        e = target(cb, picture, .dontCare)
        battle.ground.draw(e, gpu, look, battle.rules)
        if let trees = havoc.trees {
            bind(e, "charVertex", "charFragment", [trees], points: true)
            e.setVertexTexture(havoc.blaze, index: 0)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: havoc.treeCount)
        }
        if dawn < 1 || dusk > 0 {
            var rules = battle.rules
            bind(e, "wholeVertex", "veilFragment", [], .veil)
            e.setFragmentBytes(&rules, length: MemoryLayout<Battle.Rules>.stride, index: 1)
            e.setFragmentTexture(battle.ground.relief, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        bind(e, "graveVertex", "soldierFragment", [battle.graves], points: true)
        e.drawPrimitives(type: .point, indirectBuffer: battle.heads, indirectBufferOffset: 8)
        bind(e, "wholeVertex", "trailFragment", [])
        e.setFragmentTexture(trails[0], index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        men(e, "soldierVertex", "soldierFragment")
        fire(e, tail: 0.6)
        bind(e, "blastVertex", "blastFragment", [battle.bursts])
        strips(e, bursts)
        bind(e, "moteVertex", "strokeFragment", [havoc.motes])
        strips(e, Havoc.motes)
        bind(e, "knellVertex", "knellFragment", list([tale]))
        strips(e, 4)
        bind(e, "orderVertex", "strokeFragment", list(havoc.orders))
        strips(e, havoc.orders.count * Havoc.orderSteps)
        let officers = havoc.officers(part)
        bind(e, "bannerVertex", "bannerFragment", list(officers))
        e.setVertexBytes(&tale, length: MemoryLayout<Havoc.Tale>.stride, index: 3)
        strips(e, officers.count)
        e.endEncoding()

        let last = cb.makeComputeCommandEncoder()!
        encode(last, gpu, "present", size, [picture, out, bend], look)
        last.endEncoding()
    }

    private func target(_ cb: MTLCommandBuffer, _ t: MTLTexture, _ load: MTLLoadAction) -> MTLRenderCommandEncoder {
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = t
        d.colorAttachments[0].loadAction = load
        d.colorAttachments[0].storeAction = .store
        return cb.makeRenderCommandEncoder(descriptor: d)!
    }
    private func encode<C>(_ e: MTLComputeCommandEncoder, _ gpu: GPU, _ kernel: String, _ size: SIMD2<Int>, _ textures: [MTLTexture], _ constants: C) {
        e.setComputePipelineState(gpu.pipeline(kernel)!)
        e.setTextures(textures, range: 0..<textures.count)
        withUnsafeBytes(of: constants) { e.setBytes($0.baseAddress!, length: $0.count, index: 0) }
        e.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    }
}

extension GPU {
    /// How a shape is laid on what is there: over it, as far as its alpha says; added to it; or as so many times what is there.
    enum Laying { case over, sum, veil }

    func shape(_ vertex: String, _ fragment: String, _ target: MTLPixelFormat, points: Bool = false, _ laying: Laying = .over) -> MTLRenderPipelineState {
        pipeline("shape \(vertex) \(fragment) \(target.rawValue)") {
            let d = MTLRenderPipelineDescriptor(), a = d.colorAttachments[0]!
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.inputPrimitiveTopology = points ? .point : .triangle
            a.pixelFormat = target
            a.isBlendingEnabled = true
            let (from, to): (MTLBlendFactor, MTLBlendFactor) = switch laying { case .over: (.one, .oneMinusSourceAlpha); case .sum: (.one, .one); case .veil: (.destinationColor, .zero) }
            (a.sourceRGBBlendFactor, a.destinationRGBBlendFactor, a.sourceAlphaBlendFactor, a.destinationAlphaBlendFactor) = (from, to, from, to)
            return d
        }!
    }
}
