import Metal
import simd
import StrataCore

/// The last step of any fight's picture that is not a map (Shaders/Battle/Feed.metal): by daylight a satellite's camera, by warmth a gunship's thermal sight.
final class Feed {
    private var signal: MTLTexture?, sky: MTLTexture?

    /// Below nothing for the first: no clouds, and a camera made for the dark, with half the grain.
    /// `air`: how dark the shadows of clouds are that pass over the land, how thick the mist lies on it, and how many units across a bank of cloud is, and how much of the light the air lets through.
    func take(_ cb: MTLCommandBuffer, _ lab: Lab, _ picture: MTLTexture, _ look: Look, air: SIMD4<Float> = SIMD4(0, 0, 520, 0.86), into out: MTLTexture) {
        var look = look, air = air
        let gpu = lab.gpu.through(look), e = cb.makeComputeCommandEncoder()!, group = MTLSize(width: 16, height: 16, depth: 1)
        // About as many of its pixels across as a screen has points, whatever the screen.
        let step = max((Double(out.width) / 1728).rounded(), 1), size = SIMD2(Int((Double(out.width) / step).rounded(.up)), Int((Double(out.height) / step).rounded(.up)))
        if signal?.size != size {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: size.x, height: size.y, mipmapped: true)
            (d.usage, d.storageMode, d.mipmapLevelCount) = ([.shaderRead, .shaderWrite], .private, 5)
            signal = gpu.device.makeTexture(descriptor: d)
        }
        if sky == nil { sky = lab.texture(.rg16Float, SIMD2(192, 124)) }
        if air.x > 0 {
            e.setComputePipelineState(gpu.pipeline("overcast")!)
            e.setTexture(sky, index: 0)
            e.setBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            e.setBytes(&air, length: 16, index: 1)
            e.dispatchThreads(MTLSize(width: 192, height: 124, depth: 1), threadsPerThreadgroup: group)
        }
        var across = Float(step), grain = lab.number("grain", 1)
        e.setComputePipelineState(gpu.pipeline("sense")!)
        e.setTextures([picture, signal, sky], range: 0..<3)
        e.setBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.setBytes(&across, length: 4, index: 1)
        e.setBytes(&air, length: 16, index: 2)
        e.setBytes(&grain, length: 4, index: 3)
        e.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: group)
        e.endEncoding()
        let b = cb.makeBlitCommandEncoder()!
        b.generateMipmaps(for: signal!)
        b.endEncoding()
        let last = cb.makeComputeCommandEncoder()!
        last.setComputePipelineState(gpu.pipeline("feed")!)
        last.setTextures([signal, out], range: 0..<2)
        last.setBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        last.setBytes(&across, length: 4, index: 1)
        last.dispatchThreads(MTLSize(width: out.width, height: out.height, depth: 1), threadsPerThreadgroup: group)
        last.endEncoding()
    }
}

extension GPU {
    /// The shaders for what is seen through this optic: whatever is no map has what only a camera sees.
    func through(_ look: Look) -> GPU { look.optic == Optic.strategic.number ? self : camera }
}
