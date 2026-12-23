import Metal
import simd
import StrataCore

/// The ground on the GPU: its height, which bursts dig into, what lies on it, and how it is drawn (Shaders/Battle/Ground.metal).
final class Ground {
    /// Height in units; and as parts of 1 how fast men cross (of 1.25), trees, and depth of water (of 16 units).
    let relief: MTLTexture, land: MTLTexture
    private let trees: MTLBuffer?, treeCount: Int

    init(_ lab: Lab, _ field: Field) {
        relief = lab.texture(.r32Float, field.grid, drawn: true)
        land = lab.texture(.rgba8Unorm, field.grid)
        treeCount = field.trees.count
        trees = field.trees.isEmpty ? nil : field.trees.withUnsafeBytes { lab.gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }
        let g = field.grid, n = g.x * g.y, heights = lab.buffer(n * 4, shared: true), kinds = lab.buffer(n * 4, shared: true)
        heights.contents().bindMemory(to: Float.self, capacity: n).update(from: field.height, count: n)
        let k = kinds.contents().bindMemory(to: SIMD4<UInt8>.self, capacity: n)
        for i in 0..<n {
            k[i] = SIMD4<UInt8>(simd_clamp(SIMD4(field.going[i] / 1.25, field.cover[i], field.water[i] / 16, 0), .zero, .one) * 255, rounding: .up)
        }
        let cb = lab.queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!, all = MTLSize(width: g.x, height: g.y, depth: 1)
        for (from, to) in [(heights, relief), (kinds, land)] {
            e.copy(from: from, sourceOffset: 0, sourceBytesPerRow: g.x * 4, sourceBytesPerImage: n * 4, sourceSize: all, to: to, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        }
        e.endEncoding()
        cb.commit()
    }

    /// All of the picture that no one moves, over the whole target.
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Board.Look, _ rules: Battle.Rules) {
        var look = look, rules = rules
        e.setRenderPipelineState(gpu.shape("wholeVertex", "groundFragment", Board.light))
        e.setFragmentBytes(&look, length: MemoryLayout<Board.Look>.stride, index: 0)
        e.setFragmentBytes(&rules, length: MemoryLayout<Battle.Rules>.stride, index: 1)
        e.setFragmentTextures([relief, land], range: 0..<2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if let trees {
            e.setRenderPipelineState(gpu.shape("treeVertex", "speckFragment", Board.light, points: true))
            e.setVertexBuffer(trees, offset: 0, index: 0)
            e.setVertexBytes(&look, length: MemoryLayout<Board.Look>.stride, index: 1)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: treeCount)
        }
    }
}
