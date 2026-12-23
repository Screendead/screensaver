import Metal
import simd
import StrataCore

/// A world the microscope looks at, grown by local rules on a wrapping grid.
package protocol Culture: AnyObject {
    var lab: Lab { get }
    /// One sixtieth of a second of life; `n` counts them from birth.
    func tick(_ pass: Pass, _ n: Int)
    /// Brings up to date what it shows of itself: `body`, and its specks, `ticks` after the last time.
    func show(_ pass: Pass, _ n: Int, ticks: Int)
    /// r the matter at each place, b its signal times that matter.
    var body: MTLTexture { get }
    /// How hard its matter pushes the water about: harder for a lighter culture, so that the water swells alike over all.
    var heave: Float { get }
    /// Its specks, into the trails of a display that last drew them `ticks` ago.
    func scatter(_ pass: Pass, _ view: View, ticks: Int, into trail: MTLTexture)
    /// Measurements for the microscope tool's log.
    func census() -> [(String, Double)]
}

/// View in Shaders/Microscope/Common.metal.
package struct View {
    var center = SIMD2<Float>(), span = SIMD2<Float>(), grid = SIMD2<Float>(), out = SIMD2<Float>()
    var line: Float = 1, fade: Float = 1, headroom: Float = 1
    var encoded: UInt32 = 1
}

extension Slide {
    func culture(on lab: Lab) -> Culture {
        switch self {
        case .wild: return NeuralCulture(lab)
        case .dividing: return DividingCulture(lab)
        case .soup: return SoupCulture(lab)
        }
    }
    /// `aspect`: width over height.
    func culture(_ gpu: GPU, _ queue: MTLCommandQueue, seed: UInt32, aspect: Double, overrides: [String: Float]) -> Culture? {
        Lab(gpu: gpu, queue: queue, seed: seed, across: 1728, aspect: aspect, overrides: overrides).map(culture(on:))
    }
}

/// A Gaussian of `sigma` texels, as taps between two texels each, either side of the middle.
struct Lens {
    struct Blur { var step: SIMD2<Float>, pairs: Int32, middle: Float }
    private let taps: MTLBuffer, pairs: Int32, middle: Float

    init(_ lab: Lab, _ sigma: Float) {
        func at(_ i: Int) -> Float { exp(-0.5 * Float(i * i) / (sigma * sigma)) }
        let taps = stride(from: 1, through: Int((sigma * 2.6).rounded(.up)), by: 2).map { SIMD2(Float($0) + at($0 + 1) / (at($0) + at($0 + 1)), at($0) + at($0 + 1)) }
        let all = 1 + 2 * taps.reduce(0) { $0 + $1.y }
        middle = 1 / all
        pairs = Int32(taps.count)
        self.taps = taps.map { SIMD2($0.x, $0.y / all) }.withUnsafeBytes { lab.gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)! }
    }
    func blur(_ p: Pass, _ from: MTLTexture, through mid: MTLTexture, to: MTLTexture) {
        p.run("blur", to.size, textures: [from, mid], buffers: [taps], Blur(step: SIMD2(1 / Float(to.width), 0), pairs: pairs, middle: middle))
        p.run("blur", to.size, textures: [mid, to], buffers: [taps], Blur(step: SIMD2(0, 1 / Float(to.height)), pairs: pairs, middle: middle))
    }
}
