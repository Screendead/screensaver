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
    package init?(gpu: GPU, seed: UInt32, across: Int, aspect: Double, overrides: [String: Float] = [:]) {
        guard let queue = gpu.device.makeCommandQueue(), gpu.makeKernels() else { return nil }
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

    func texture(_ format: MTLPixelFormat, _ size: SIMD2<Int>? = nil) -> MTLTexture {
        let s = size ?? grid
        return gpu.device.makeTexture(descriptor: .kernel(format, width: s.x, height: s.y))!
    }
    func buffer(_ length: Int, shared: Bool = false) -> MTLBuffer {
        gpu.device.makeBuffer(length: length, options: shared ? .storageModeShared : .storageModePrivate)!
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

/// A run of kernels in one encoder, each seeing what those before it wrote.
package final class Pass {
    private let e: MTLComputeCommandEncoder
    private let gpu: GPU

    package init(_ cb: MTLCommandBuffer, _ gpu: GPU) {
        e = cb.makeComputeCommandEncoder()!
        self.gpu = gpu
    }
    package func end() { e.endEncoding() }

    /// One kernel over `size`. Textures and buffers bind in the order given, then `constants` from the next buffer index on.
    func run<each C>(_ kernel: String, _ size: SIMD2<Int>, textures: [MTLTexture] = [], buffers: [MTLBuffer] = [], _ constants: repeat each C) {
        let p = gpu.pipeline(kernel)!
        e.setComputePipelineState(p)
        e.setTextures(textures, range: 0..<textures.count)
        e.setBuffers(buffers, offsets: buffers.map { _ in 0 }, range: 0..<buffers.count)
        var i = buffers.count
        repeat bind(each constants, at: &i)
        e.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1),
                          threadsPerThreadgroup: size.y == 1 ? MTLSize(width: min(size.x, p.maxTotalThreadsPerThreadgroup), height: 1, depth: 1)
                                                             : MTLSize(width: 16, height: 16, depth: 1))
    }
    private func bind<T>(_ value: T, at i: inout Int) {
        withUnsafeBytes(of: value) { e.setBytes($0.baseAddress!, length: $0.count, index: i) }
        i += 1
    }
}

extension MTLTexture {
    var size: SIMD2<Int> { SIMD2(width, height) }
}
