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
    /// The levels, fills and water this culture is drawn with.
    func dress(_ view: inout View)
    /// How much of the grid an ordinary view shows across.
    var usualSpan: Double { get }
    /// Measurements for the microscope tool's log.
    func census() -> [(String, Double)]
}

/// View in Shaders/Microscope/Common.metal.
package struct View {
    var center = SIMD2<Float>(), span = SIMD2<Float>(), grid = SIMD2<Float>(), out = SIMD2<Float>()
    var time: Float = 0, line: Float = 1
    var skin: Float = 0.35, core: Float = 0.5, organ: Float = 0
    var fill: Float = 0.014, lit: Float = 0.05, firing: Float = 0.3, food: Float = 0.10, swirl: Float = 0
    var fade: Float = 1
    var encoded: UInt32 = 1, seed: UInt32 = 0
}

extension Slide {
    /// How many grid cells wide each culture's world is.
    private var across: Int { self == .wild ? 1152 : 576 }

    func culture(on lab: Lab) -> Culture {
        switch self {
        case .wild: return NeuralCulture(lab)
        case .dividing: return DividingCulture(lab)
        }
    }
    func culture(_ gpu: GPU, seed: UInt32, aspect: Double, overrides: [String: Float] = [:]) -> Culture? {
        Lab(gpu: gpu, seed: seed, across: across, aspect: aspect, overrides: overrides).map(culture(on:))
    }
}
