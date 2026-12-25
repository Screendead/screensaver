import Metal
import simd
import StrataCore

/// A few words in the middle of a picture that is kept dark: what the light comes back to (Fight.ahead), in the lettering of the age. One for each display.
final class Caption {
    private let letters: Lettering
    private var sheet: MTLTexture?, said = ""
    private static let room = SIMD2<Float>(620, 60)

    init(_ device: MTLDevice, _ era: Era) { letters = Lettering(device, era) }

    func draw(_ cb: MTLCommandBuffer, _ gpu: GPU, _ words: String, into out: MTLTexture, headroom: Float, light: Float) {
        guard light > 0, !words.isEmpty else { return }
        let scale = Float(out.width) / 1728, pixels = SIMD2<Int>((Caption.room * scale).rounded(.up))
        if sheet?.size != pixels { (sheet, said) = (Legend.sheet(gpu, pixels), "") }
        if said != words {
            let d = MTLRenderPassDescriptor(), page = Legend.page(pixels, scale)
            d.colorAttachments[0].texture = sheet
            d.colorAttachments[0].loadAction = .clear
            d.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            d.colorAttachments[0].storeAction = .store
            let e = cb.makeRenderCommandEncoder(descriptor: d)!
            letters.write(words, at: page.center, ink: SIMD4(0.62, 0.68, 0.76, 1), size: 26 * 1728 / page.span.x, light: 1.6)
            letters.draw(e, gpu, page, into: sheet!.pixelFormat)
            e.endEncoding()
            said = words
        }
        Legend.lay(cb, gpu, sheet!, at: (out.size &- pixels) / 2, into: out, headroom: headroom, optic: .strategic, light: light)
    }
}
