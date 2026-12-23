import Metal
import simd
import StrataCore

/// One display's picture of a battle (Shaders/Battle/Ground.metal and Board.metal, whose Look this mirrors).
final class Board {
    struct Look {
        var center: SIMD2<Float>, span: SIMD2<Float>, out: SIMD2<Float>
        var line: Float, part: Float, time: Float, fade: Float, headroom: Float
        var encoded: UInt32, n: UInt32
    }
    private var trails: [MTLTexture] = [], picture: MTLTexture!, drawn: Double?

    /// The battle `part` of the way from its last tick but one to its last, over the whole of `out`.
    func draw(_ cb: MTLCommandBuffer, _ battle: Battle, part: Float, into out: MTLTexture, headroom: Float, fade: Float, fixed: (SIMD2<Double>, Double)? = nil) {
        let inks = battle.command.houses.map(\.ink), lab = battle.lab, gpu = lab.gpu, size = out.size, field = SIMD2<Double>(battle.command.field.size), fresh = picture?.size != size
        if fresh {
            trails = (0..<2).map { _ in lab.texture(.rg11b10Float, size, drawn: true) }
            picture = lab.texture(.rg11b10Float, size, drawn: true)
        }
        let shape = Double(size.x) / Double(size.y), wide = min(field.x, field.y * shape) * 0.985, (center, across) = fixed ?? (field / 2, wide)
        let now = Double(battle.n - 1) + Double(part), ticks = min(max(now - (drawn ?? now), 0), 4)
        drawn = now
        let look = Look(center: SIMD2<Float>(center), span: SIMD2(Float(across), Float(across / shape)), out: SIMD2<Float>(size), line: max(1.25 * Float(size.x) / 1728, 1),
                        part: part, time: Float(now) / Float(Battle.rate), fade: fade, headroom: headroom, encoded: out.pixelFormat == .rgba16Float ? 0 : 1, n: UInt32(battle.n))
        let c = pow(SIMD3(lab.number("red", 0.80), lab.number("green", 0.80), lab.number("blue", 0.82)), SIMD3(repeating: Float(ticks)))
        let compute = cb.makeComputeCommandEncoder()!
        encode(compute, gpu, "cool", size, [trails[0], trails[1]], fresh ? SIMD4(0, 0, 0, 1) : SIMD4(c, 0.004 * Float(ticks)))
        compute.endEncoding()
        trails.swapAt(0, 1)

        let soldiers = gpu.shape("soldierVertex", "speckFragment", .rg11b10Float, points: true), shots = gpu.shape("shotVertex", "strokeFragment", .rg11b10Float)
        func men(_ e: MTLRenderCommandEncoder, trails: Bool) {
            bind(e, soldiers, [battle.men], look, inks)
            e.setVertexBuffer(battle.latest, offset: 0, index: 3)
            var t = trails
            e.setVertexBytes(&t, length: 1, index: 4)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: battle.count)
        }
        func fire(_ e: MTLRenderCommandEncoder, tail: Float) {
            bind(e, shots, [battle.shots], look, inks)
            var t = tail
            e.setVertexBytes(&t, length: 4, index: 3)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Int(battle.rules.shots))
        }
        var e = target(cb, trails[0], .load)
        men(e, trails: true)
        if ticks > 0 { fire(e, tail: 1 + Float(ticks)) }
        e.endEncoding()

        e = target(cb, picture, .dontCare)
        e.setRenderPipelineState(gpu.shape("wholeVertex", "groundFragment", .rg11b10Float))
        var l = look, r = battle.rules
        e.setFragmentBytes(&l, length: MemoryLayout<Look>.stride, index: 0)
        e.setFragmentBytes(&r, length: MemoryLayout<Battle.Rules>.stride, index: 1)
        e.setFragmentTextures([battle.relief, battle.land], range: 0..<2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if let trees = battle.trees {
            bind(e, gpu.shape("treeVertex", "speckFragment", .rg11b10Float, points: true), [trees], look, inks)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: battle.treeCount)
        }
        bind(e, gpu.shape("graveVertex", "speckFragment", .rg11b10Float, points: true), [battle.graves], look, inks)
        e.drawPrimitives(type: .point, indirectBuffer: battle.heads, indirectBufferOffset: 8)
        e.setRenderPipelineState(gpu.shape("wholeVertex", "trailFragment", .rg11b10Float))
        e.setFragmentTexture(trails[0], index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        men(e, trails: false)
        fire(e, tail: 0.6)
        let bursts = Int(battle.rules.bursts) * Battle.burstTicks
        bind(e, gpu.shape("splinterVertex", "speckFragment", .rg11b10Float, points: true), [battle.bursts], look, inks)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 48, instanceCount: bursts)
        bind(e, gpu.shape("blastVertex", "blastFragment", .rg11b10Float), [battle.bursts], look, inks)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: bursts)
        e.endEncoding()

        let last = cb.makeComputeCommandEncoder()!
        encode(last, gpu, "present", size, [picture, out], look)
        last.endEncoding()
    }

    private func target(_ cb: MTLCommandBuffer, _ t: MTLTexture, _ load: MTLLoadAction) -> MTLRenderCommandEncoder {
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = t
        d.colorAttachments[0].loadAction = load
        d.colorAttachments[0].storeAction = .store
        return cb.makeRenderCommandEncoder(descriptor: d)!
    }
    private func bind(_ e: MTLRenderCommandEncoder, _ p: MTLRenderPipelineState, _ buffers: [MTLBuffer], _ look: Look, _ inks: [SIMD4<Float>]) {
        var look = look
        e.setRenderPipelineState(p)
        e.setVertexBuffers(buffers, offsets: buffers.map { _ in 0 }, range: 0..<buffers.count)
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: buffers.count)
        inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: buffers.count + 1) }
    }
    private func encode<C>(_ e: MTLComputeCommandEncoder, _ gpu: GPU, _ kernel: String, _ size: SIMD2<Int>, _ textures: [MTLTexture], _ constants: C) {
        e.setComputePipelineState(gpu.pipeline(kernel)!)
        e.setTextures(textures, range: 0..<textures.count)
        withUnsafeBytes(of: constants) { e.setBytes($0.baseAddress!, length: $0.count, index: 0) }
        e.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    }
}

extension GPU {
    /// A pipeline that lays solid shapes on what is there, as far as their alpha says.
    func shape(_ vertex: String, _ fragment: String, _ target: MTLPixelFormat, points: Bool = false) -> MTLRenderPipelineState {
        pipeline("shape \(vertex) \(fragment) \(target.rawValue)") {
            let d = MTLRenderPipelineDescriptor(), a = d.colorAttachments[0]!
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.inputPrimitiveTopology = points ? .point : .triangle
            a.pixelFormat = target
            a.isBlendingEnabled = true
            (a.sourceRGBBlendFactor, a.destinationRGBBlendFactor) = (.one, .oneMinusSourceAlpha)
            (a.sourceAlphaBlendFactor, a.destinationAlphaBlendFactor) = (.one, .oneMinusSourceAlpha)
            return d
        }!
    }
}
