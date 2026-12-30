import Metal
import simd
import StrataCore

/// What the generals mean to do and what they say to each other, laid on the finished picture of the satellite's camera (Shaders/Battle/Overlay.metal): the same plans and words as on
/// the strategist's map, drawn as they are there. One for each display.
final class Overlay {
    static let format = MTLPixelFormat.rgba16Float
    private var sheet: MTLTexture?

    /// `work` draws on a clear sheet, in this format, with the map's own shaders and as the map looks at the field.
    func lay(_ cb: MTLCommandBuffer, _ lab: Lab, _ look: Look, into out: MTLTexture, _ work: (MTLRenderCommandEncoder, GPU, Look) -> Void) {
        guard look.dawn > 0, look.dusk < 1 else { return }
        if sheet?.size != out.size { sheet = lab.texture(Overlay.format, out.size, drawn: true) }
        var map = look
        map.optic = Optic.strategic.number
        // On a field, with all that is on it, a line has to be broader than on black.
        map.line *= 1.3
        let d = MTLRenderPassDescriptor()
        (d.colorAttachments[0].texture, d.colorAttachments[0].loadAction, d.colorAttachments[0].storeAction) = (sheet, .clear, .store)
        d.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        var e = cb.makeRenderCommandEncoder(descriptor: d)!
        work(e, lab.gpu, map)
        e.endEncoding()
        (d.colorAttachments[0].texture, d.colorAttachments[0].loadAction) = (out, .load)
        e = cb.makeRenderCommandEncoder(descriptor: d)!
        e.setRenderPipelineState(lab.gpu.shape("wholeVertex", "overlayFragment", out.pixelFormat))
        e.setFragmentBytes(&map, length: MemoryLayout<Look>.stride, index: 0)
        e.setFragmentTexture(sheet, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }
}
