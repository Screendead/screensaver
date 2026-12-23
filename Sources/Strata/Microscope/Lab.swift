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
    package private(set) var used: Set<String> = []

    /// `across` cells wide, and as high as `aspect` (width over height) makes it, in eights.
    package init?(gpu: GPU, queue: MTLCommandQueue, seed: UInt32, across: Int, aspect: Double, overrides: [String: Float] = [:]) {
        guard gpu.makeKernels() else { return nil }
        self.gpu = gpu
        self.queue = queue
        self.seed = seed
        self.overrides = overrides
        grid = SIMD2(across, max(64, Int((Double(across) / aspect / 8).rounded()) * 8))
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
        let alone = Pass.each.map { _ in cb.commandQueue.makeCommandBuffer()! }
        let p = gpu.pipeline(kernel)!, e = alone?.makeComputeCommandEncoder() ?? kernels ?? cb.makeComputeCommandEncoder()!
        if alone == nil { kernels = e }
        e.setComputePipelineState(p)
        e.setTextures(textures, range: 0..<textures.count)
        e.setBuffers(buffers, offsets: buffers.map { _ in 0 }, range: 0..<buffers.count)
        var i = buffers.count
        repeat bind(each constants, to: e, at: &i)
        e.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1),
                          threadsPerThreadgroup: size.y == 1 ? MTLSize(width: min(size.x, p.maxTotalThreadsPerThreadgroup), height: 1, depth: 1)
                                                             : MTLSize(width: 16, height: 16, depth: 1))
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

    /// `count` points added into `targets`. Textures and buffers bind to the vertex function in the order given, then `constants`
    /// from the next buffer index on.
    func add<each C>(_ points: MTLRenderPipelineState, _ count: Int, into targets: [MTLTexture], clearing: Bool, textures: [MTLTexture] = [],
                     buffers: [MTLBuffer] = [], _ constants: repeat each C) {
        end()
        let alone = Pass.each.map { _ in cb.commandQueue.makeCommandBuffer()! }
        let d = MTLRenderPassDescriptor()
        for (i, t) in targets.enumerated() {
            d.colorAttachments[i].texture = t
            d.colorAttachments[i].loadAction = clearing ? .clear : .load
            d.colorAttachments[i].clearColor = MTLClearColorMake(0, 0, 0, 0)
            d.colorAttachments[i].storeAction = .store
        }
        let e = (alone ?? cb).makeRenderCommandEncoder(descriptor: d)!
        e.setRenderPipelineState(points)
        e.setVertexTextures(textures, range: 0..<textures.count)
        e.setVertexBuffers(buffers, offsets: buffers.map { _ in 0 }, range: 0..<buffers.count)
        var i = buffers.count
        func bind<T>(_ value: T) {
            withUnsafeBytes(of: value) { e.setVertexBytes($0.baseAddress!, length: $0.count, index: i) }
            i += 1
        }
        repeat bind(each constants)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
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
