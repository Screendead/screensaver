import Metal
import simd
import StrataCore

/// The last step of any fight's picture that is not a map (Shaders/Battle/Feed.metal and `expose` in Scape.metal): by daylight an aircraft's camera, by warmth what its thermal sight shows.
final class Feed {
    private var signal: MTLTexture?, sky: MTLTexture?

    /// Below nothing for the first: no clouds, and a camera made for the dark, with half the grain.
    /// `air`: how dark the shadows of clouds are that pass over the land, how thick the mist lies on it, and how many units across a bank of cloud is, and how much of the light the air lets through.
    func take(_ cb: MTLCommandBuffer, _ lab: Lab, _ picture: MTLTexture, _ look: Look, air: SIMD4<Float> = SIMD4(0, 0, 520, 0.86), into out: MTLTexture) {
        var look = look, air = air
        let gpu = lab.gpu.through(look), e = cb.makeComputeCommandEncoder()!, group = MTLSize(width: 16, height: 16, depth: 1)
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
    /// The shaders for what is seen through this optic.
    func through(_ look: Look) -> GPU { look.optic == Optic.satellite.number ? camera : self }
}

/// Where the camera looks: at the ground that is to be fought over, from nearer than the map shows it. It hangs still. Only if the fight has gone elsewhere for good does the picture
/// cut, once, to where it is now.
struct Gaze {
    private var at: SIMD2<Double>?, gone: Float?

    /// A fight that is about one place after another: the camera hangs over the place there is, and cuts to the next once there is one.
    mutating func cuts(to place: SIMD2<Float>?, across: Double, field: SIMD2<Float>, shape: Double) -> (SIMD2<Double>, Double) {
        let half = SIMD2(across, across / shape) / 2, whole = SIMD2<Double>(field)
        if let place { at = simd_clamp(SIMD2<Double>(place), simd_min(half, whole / 2), simd_max(whole - half, whole / 2)) }
        return (at ?? whole / 2, across)
    }

    /// `first`: the middle of that ground. `across`: how much of it is seen, in units. `fight`: where there is fighting just now, and how much; `now`: the onlooker's seconds;
    /// `patience`: for how many of them it may be out of sight.
    mutating func rests(on first: SIMD2<Float>, across: Double, field: SIMD2<Float>, shape: Double, fight: [(at: SIMD2<Float>, much: Float)], now: Float, patience: Float = 7) -> (SIMD2<Double>, Double) {
        let half = SIMD2(across, across / shape) / 2, whole = SIMD2<Double>(field)
        func within(_ p: SIMD2<Float>) -> SIMD2<Double> { simd_clamp(SIMD2<Double>(p), simd_min(half, whole / 2), simd_max(whole - half, whole / 2)) }
        let here = at ?? within(first)
        at = here
        let much = fight.reduce(0) { $0 + $1.much }, seen = fight.reduce(0) { $0 + (all(abs(SIMD2<Double>($1.at) - here) .< half) ? $1.much : 0) }
        guard much > 0, seen < 0.35 * much else { gone = nil; return (here, across) }
        gone = min(gone ?? now, now)
        if now - gone! > patience { (at, gone) = (within(fight.reduce(SIMD2<Float>()) { $0 + $1.at * $1.much } / much), nil) }
        return (at!, across)
    }
}
