import Metal
import simd
import StrataCore

/// Craft on bare ground, for the workbench to look at.
package enum CraftSheet {
    /// Draws them all as triangles, as the first fight to be made has it done.
    package static func ready() { Pieces.ready() }
    /// `pieces` in metres, on a plane `span` metres wide about `center`, at `time` seconds. `apart`: their shadows in a pass of their own, as a battle has them.
    package static func draw(_ cb: MTLCommandBuffer, _ gpu: GPU, _ pieces: [Piece], center: SIMD2<Float>, span: Float, into out: MTLTexture, optic: Optic, sun: Float, time: Float, apart: Bool = false, headroom: Float = 1) {
        let gpu = optic == .satellite ? gpu.camera : gpu
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Board.light, width: out.width, height: out.height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        let light = gpu.device.makeTexture(descriptor: d)!, r = MTLRenderPassDescriptor()
        r.colorAttachments[0].texture = light
        r.colorAttachments[0].loadAction = .dontCare
        r.colorAttachments[0].storeAction = .store
        var look = Look(center: center, span: [span, span * Float(out.height) / Float(out.width)], out: SIMD2<Float>(out.size), line: max(1.25 * Float(out.width) / 1728, 1), part: 1, time: time, dawn: 1, dusk: 0, headroom: headroom,
                        encoded: out.pixelFormat == .rgba16Float ? 0 : 1, n: 1, rate: 30, optic: optic.number, sun: sun, metre: 1)
        d.pixelFormat = .r8Unorm
        let umbra = gpu.device.makeTexture(descriptor: d)!, u = MTLRenderPassDescriptor()
        (u.colorAttachments[0].texture, u.colorAttachments[0].loadAction, u.colorAttachments[0].storeAction) = (umbra, .clear, .store)
        let first = cb.makeRenderCommandEncoder(descriptor: u)!
        if apart { Pieces.shade(first, gpu, pieces, look) }
        first.endEncoding()
        let e = cb.makeRenderCommandEncoder(descriptor: r)!
        e.setRenderPipelineState(gpu.shape("wholeVertex", "craftGroundFragment", Board.light))
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.setFragmentTexture(umbra, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        Pieces.draw(e, gpu, pieces, look, League().houses.map(\.ink), shadows: !apart)
        e.endEncoding()
        let c = cb.makeComputeCommandEncoder()!
        c.setComputePipelineState(gpu.pipeline("craftPresent")!)
        c.setTextures([light, out], range: 0..<2)
        c.setBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        c.dispatchThreads(MTLSize(width: out.width, height: out.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        c.endEncoding()
    }
}
