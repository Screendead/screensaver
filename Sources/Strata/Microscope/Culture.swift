import Metal
import simd
import StrataCore

/// A world the microscope looks at, grown by local rules on a wrapping grid.
package protocol Culture: AnyObject {
    var lab: Lab { get }
    /// One sixtieth of a second of life; `n` counts them from birth.
    func tick(_ pass: Pass, _ n: Int)
    /// Brings `body` and `tone` up to date for a picture (what they hold: View in Shaders/Microscope/Common.metal).
    func expose(_ pass: Pass)
    var body: MTLTexture { get }
    var tone: MTLTexture { get }
    /// Where the matter of each place went in the last tick, in grid cells.
    var flow: MTLTexture { get }
    /// The picture's specks after `ticks` more of them, and into a display's trails.
    func drift(_ pass: Pass, _ view: View, n: Int, ticks: Int)
    func scatter(_ pass: Pass, _ view: View, into trail: MTLTexture)
    /// How hard its matter pushes the water about: harder for a lighter culture, so that the water swells alike over all.
    var heave: Float { get }
    /// The world in small, for the operator (Survey in StrataCore), from what expose() left.
    func survey(_ pass: Pass, _ blocks: SIMD2<Int>, into map: MTLBuffer)
    /// The levels, fills and water this culture is drawn with.
    func dress(_ view: inout View)
    /// How much of the grid an ordinary view shows across.
    var usualSpan: Double { get }
    /// Measurements for the microscope tool's log.
    func census() -> [(String, Double)]
}

extension Culture {
    func survey(_ p: Pass, _ blocks: SIMD2<Int>, into map: MTLBuffer) { p.run("survey", blocks, textures: [body, tone], buffers: [map]) }
    func dress(_ v: inout View) {}
}

/// View in Shaders/Microscope/Common.metal.
package struct View {
    var center = SIMD2<Float>(), span = SIMD2<Float>(), grid = SIMD2<Float>(), out = SIMD2<Float>()
    var time: Float = 0, line: Float = 1
    var skin: Float = 0.35, core: Float = 0.5, organ: Float = 0
    var fill: Float = 0.014, lit: Float = 0.036, firing: Float = 0.3, food: Float = 0.10, swirl: Float = 0
    var fade: Float = 1, headroom: Float = 1
    var encoded: UInt32 = 1, seed: UInt32 = 0
}

extension Slide {
    /// How many grid cells wide each culture's world is.
    private var across: Int {
        switch self {
        case .wild: return 1728
        case .dividing: return 1728
        case .soup: return 1728
        }
    }

    func culture(on lab: Lab) -> Culture {
        switch self {
        case .wild: return NeuralCulture(lab)
        case .dividing: return DividingCulture(lab)
        case .soup: return SoupCulture(lab)
        }
    }
    func culture(_ gpu: GPU, _ queue: MTLCommandQueue, seed: UInt32, aspect: Double, overrides: [String: Float]) -> Culture? {
        Lab(gpu: gpu, queue: queue, seed: seed, across: overrides["across"].map { Int($0) } ?? across, aspect: aspect, overrides: overrides).map(culture(on:))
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

/// A culture's `tone`: written place by place into `raw`, then each place given to the family that holds most of what is round it.
struct Tones {
    let raw: MTLTexture, seen: MTLTexture

    init(_ lab: Lab, _ size: SIMD2<Int>, seen small: SIMD2<Int>) {
        raw = lab.texture(.rgba16Float, size)
        seen = lab.texture(.rgba16Float, small)
    }
    func settle(_ p: Pass) { p.run("families", seen.size, textures: [raw, seen]) }
}
