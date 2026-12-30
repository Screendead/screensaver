import Metal
import simd

/// What a culture is grown on: the microscope's shaders, a seed, a wrapping grid, and tuning numbers to use in place of a
/// culture's own (the microscope tool's --set).
package final class Lab {
    package let gpu: GPU
    package let queue: MTLCommandQueue
    package let seed: UInt32
    package let grid: SIMD2<Int>
    private let overrides: [String: Float]
    private var used: Set<String> = ["across"]

    /// `across` cells wide, and as high as `aspect` (width over height) makes it, in sixteens; or `grid`.
    package init?(gpu: GPU, queue: MTLCommandQueue, seed: UInt32, across: Int = 1728, aspect: Double, grid: SIMD2<Int>? = nil, overrides: [String: Float] = [:]) {
        guard gpu.makeKernels() else { return nil }
        self.gpu = gpu
        self.queue = queue
        self.seed = seed
        self.overrides = overrides
        let across = overrides["across"].map { Int($0) } ?? across
        self.grid = grid ?? SIMD2(across, Int((Double(across) / aspect / 16).rounded()) * 16)
    }

    func number(_ name: String, _ value: Float) -> Float {
        used.insert(name)
        return overrides[name] ?? value
    }
    /// Overrides nothing asked for: a misspelt --set.
    package var unread: [String] { overrides.keys.filter { !used.contains($0) } }

    /// `drawn`: points are added into it as well.
    func texture(_ format: MTLPixelFormat, _ size: SIMD2<Int>? = nil, drawn: Bool = false) -> MTLTexture {
        let s = size ?? grid, d = MTLTextureDescriptor.kernel(format, width: s.x, height: s.y)
        if drawn { d.usage.insert(.renderTarget) }
        return gpu.device.makeTexture(descriptor: d)!
    }
    func buffer(_ length: Int, shared: Bool = false) -> MTLBuffer {
        gpu.device.makeBuffer(length: length, options: shared ? .storageModeShared : .storageModePrivate)!
    }

    func clear(_ b: MTLBuffer) {
        let cb = queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        e.fill(buffer: b, range: 0..<b.length, value: 0)
        e.endEncoding()
        cb.commit()
    }

    /// Encodes `work` and waits for it.
    package func now(_ work: (Pass) -> Void) {
        let cb = queue.makeCommandBuffer()!
        let pass = Pass(cb, gpu)
        work(pass)
        pass.end()
        cb.commit()
        cb.waitUntilCompleted()
    }
}

/// A run of kernels and draws, each seeing what those before it wrote. Kernels in a row share an encoder.
package final class Pass {
    private let cb: MTLCommandBuffer, gpu: GPU
    private var kernels: MTLComputeCommandEncoder?
    /// Set while the workbench asks what each step costs: every one then goes in a command buffer of its own, given here.
    package static var each: ((String, MTLCommandBuffer) -> Void)?

    package init(_ cb: MTLCommandBuffer, _ gpu: GPU) {
        self.cb = cb
        self.gpu = gpu
    }
    package func end() {
        kernels?.endEncoding()
        kernels = nil
    }

    /// One kernel over `size`. Textures and buffers bind in the order given, then `constants` from the next buffer index on.
    func run<each C>(_ kernel: String, _ size: SIMD2<Int>, textures: [MTLTexture] = [], buffers: [MTLBuffer] = [], _ constants: repeat each C) {
        run(kernel, SIMD3(size, 1), by: size.y == 1 ? nil : SIMD3(16, 16, 1), textures: textures, buffers: buffers.map { ($0, 0) }, repeat each constants)
    }
    /// Over a volume or a row, by threadgroups of a size, or as many in a row as there can be; each buffer from an offset.
    func run<each C>(_ kernel: String, _ size: SIMD3<Int>, by group: SIMD3<Int>?, textures: [MTLTexture] = [], buffers: [(MTLBuffer, Int)], _ constants: repeat each C) {
        let alone = Pass.each.map { _ in cb.commandQueue.makeCommandBuffer()! }
        let p = gpu.pipeline(kernel)!, e = alone?.makeComputeCommandEncoder() ?? kernels ?? cb.makeComputeCommandEncoder()!
        if alone == nil { kernels = e }
        e.setComputePipelineState(p)
        e.setTextures(textures, range: 0..<textures.count)
        e.setBuffers(buffers.map(\.0), offsets: buffers.map(\.1), range: 0..<buffers.count)
        var i = buffers.count
        repeat bind(each constants, to: e, at: &i)
        let by = group ?? SIMD3(min(size.x, p.maxTotalThreadsPerThreadgroup), 1, 1)
        e.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: size.z), threadsPerThreadgroup: MTLSize(width: by.x, height: by.y, depth: by.z))
        if let alone {
            e.endEncoding()
            alone.commit()
            Pass.each?(kernel, alone)
        }
    }
    private func bind<T>(_ value: T, to e: MTLComputeCommandEncoder, at i: inout Int) {
        withUnsafeBytes(of: value) { e.setBytes($0.baseAddress!, length: $0.count, index: i) }
        i += 1
    }

    /// Draws into `target`, cleared first.
    func draw(_ name: String, into target: MTLTexture, _ work: (MTLRenderCommandEncoder) -> Void) {
        end()
        let alone = Pass.each.map { _ in cb.commandQueue.makeCommandBuffer()! }, d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = target
        d.colorAttachments[0].loadAction = .clear
        d.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        d.colorAttachments[0].storeAction = .store
        let e = (alone ?? cb).makeRenderCommandEncoder(descriptor: d)!
        work(e)
        e.endEncoding()
        if let alone {
            alone.commit()
            Pass.each?(name, alone)
        }
    }

    /// `count` points into `target`, `times` over. Buffers bind to the vertex function in the order given, then `constants` from the next index on.
    func add<each C>(_ points: MTLRenderPipelineState, _ count: Int, times: Int = 1, into target: MTLTexture, clearing: Bool, buffers: [MTLBuffer], _ constants: repeat each C) {
        end()
        let alone = Pass.each.map { _ in cb.commandQueue.makeCommandBuffer()! }
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = target
        d.colorAttachments[0].loadAction = clearing ? .clear : .load
        d.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        d.colorAttachments[0].storeAction = .store
        let e = (alone ?? cb).makeRenderCommandEncoder(descriptor: d)!
        e.setRenderPipelineState(points)
        e.setVertexBuffers(buffers, offsets: buffers.map { _ in 0 }, range: 0..<buffers.count)
        var i = buffers.count
        func bind<T>(_ value: T) {
            withUnsafeBytes(of: value) { e.setVertexBytes($0.baseAddress!, length: $0.count, index: i) }
            i += 1
        }
        repeat bind(each constants)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count, instanceCount: times)
        e.endEncoding()
        if let alone {
            alone.commit()
            Pass.each?("points", alone)
        }
    }
}

extension MTLTexture {
    var size: SIMD2<Int> { SIMD2(width, height) }
}
