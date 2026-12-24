import Metal
import simd
import StrataCore

/// The last step of any fight's picture that is not a map (Shaders/Battle/Feed.metal and `expose` in Scape.metal): by daylight an aircraft's camera, by warmth what its thermal sight shows.
final class Feed {
    private struct Sensor { var step: Float, colour: Float }
    private var signal: MTLTexture?

    func take(_ cb: MTLCommandBuffer, _ lab: Lab, _ picture: MTLTexture, _ look: Look, into out: MTLTexture) {
        var look = look
        let gpu = lab.gpu, e = cb.makeComputeCommandEncoder()!, group = MTLSize(width: 16, height: 16, depth: 1)
        guard look.optic == Optic.satellite.number else {
            e.setComputePipelineState(gpu.pipeline("expose")!)
            e.setTextures([picture, out], range: 0..<2)
            e.setBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            e.dispatchThreads(MTLSize(width: out.width, height: out.height, depth: 1), threadsPerThreadgroup: group)
            e.endEncoding()
            return
        }
        // About as many of its pixels across as a screen has points, whatever the screen.
        let step = max((Double(out.width) / 1728).rounded(), 1), size = SIMD2(Int((Double(out.width) / step).rounded(.up)), Int((Double(out.height) / step).rounded(.up)))
        if signal?.size != size {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: size.x, height: size.y, mipmapped: true)
            (d.usage, d.storageMode, d.mipmapLevelCount) = ([.shaderRead, .shaderWrite], .private, 5)
            signal = gpu.device.makeTexture(descriptor: d)
        }
        var sensor = Sensor(step: Float(step), colour: lab.number("colour", 1))
        e.setComputePipelineState(gpu.pipeline("sense")!)
        e.setTextures([picture, signal], range: 0..<2)
        e.setBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.setBytes(&sensor, length: MemoryLayout<Sensor>.stride, index: 1)
        e.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: group)
        e.endEncoding()
        let b = cb.makeBlitCommandEncoder()!
        b.generateMipmaps(for: signal!)
        b.endEncoding()
        let last = cb.makeComputeCommandEncoder()!
        last.setComputePipelineState(gpu.pipeline("feed")!)
        last.setTextures([signal, out], range: 0..<2)
        last.setBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        last.setBytes(&sensor, length: MemoryLayout<Sensor>.stride, index: 1)
        last.dispatchThreads(MTLSize(width: out.width, height: out.height, depth: 1), threadsPerThreadgroup: group)
        last.endEncoding()
    }
}
