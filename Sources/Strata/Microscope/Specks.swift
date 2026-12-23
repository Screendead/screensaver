import Metal
import simd

/// What a culture is seen as (Shaders/Microscope/Specks.metal, whose records these mirror): specks that ride its currents.
final class Specks {
    struct Drift { var grid: SIMD2<Float>, count: UInt32, n: UInt32, seed: UInt32, ticks: Float, jitter: Float, crowd: Float, glow: Float }
    static let mote = 24

    private let lab: Lab, motes: MTLBuffer
    private var rules: Drift

    init(_ lab: Lab, jitter: Float) {
        self.lab = lab
        rules = Drift(grid: SIMD2<Float>(lab.grid), count: UInt32(lab.number("motes", 400_000)), n: 0, seed: lab.seed, ticks: 0,
                      jitter: lab.number("jitter", jitter), crowd: lab.number("crowd", 1.2), glow: lab.number("glow", 1.5))
        motes = lab.buffer(Int(rules.count) * Specks.mote)
        lab.clear(motes)
    }
    /// Carried along by the ticks since the last picture. body: what Mote in Specks.metal reads; flow: where the matter of each place
    /// went in the last tick, in grid cells.
    func drift(_ p: Pass, _ body: MTLTexture, _ flow: MTLTexture, _ n: Int, ticks: Int) {
        rules.n = UInt32(truncatingIfNeeded: n)
        rules.ticks = Float(ticks)
        p.run("drift", SIMD2(Int(rules.count), 1), textures: [body, flow], buffers: [motes], rules)
    }
    func scatter(_ p: Pass, _ v: View, into trail: MTLTexture) {
        p.add(lab.gpu.points("moteVertex", "speckFragment", into: trail.pixelFormat, solid: true), Int(rules.count), into: trail, clearing: false, buffers: [motes], v)
    }
}

/// The water over a culture (Shaders/Microscope/Water.metal), a sixteenth as fine as its grid.
package final class Water {
    struct Waves { var speed: Float, drag: Float, thick: Float, push: Float, beat: Float, time: Float = 0, seed: UInt32 }
    private var waves: [MTLTexture], rules: Waves, poured = false
    package let lens: MTLTexture

    init(_ culture: Culture) {
        let lab = culture.lab
        waves = (0..<2).map { _ in lab.texture(.rgba32Float, lab.grid / 16) }
        lens = lab.texture(.rgba16Float, lab.grid / 16)
        rules = Waves(speed: lab.number("ripple", 0.0075), drag: lab.number("still", 0.995), thick: lab.number("thickness", 0.03),
                      push: lab.number("heave", culture.heave), beat: lab.number("beat", 0.02), seed: lab.seed)
    }
    func ripple(_ p: Pass, _ culture: Culture, _ n: Int, ticks: Int) {
        for i in 0..<ticks {
            rules.time = Float(n - ticks + i) / 60
            var now = rules
            // Flat to begin with, over the matter as it stands.
            if !poured { (now.push, now.beat) = (0, 0) }
            p.run("ripple", lens.size, textures: [waves[0], waves[1], lens, culture.body], now)
            waves.swapAt(0, 1)
            poured = true
        }
    }
}

/// One display's plate: the trails the specks have left on it, developed through the water.
package final class Plate {
    struct Trail { var center: SIMD2<Float>, span: SIMD2<Float>, cool: (Float, Float, Float), ticks: Float, floor: Float }
    struct Light { var bend: Float, split: Float, toe: Float }
    /// How far the water bends light, in line widths for each unit of its slope.
    package static let bend: Float = 90

    private var trails: [MTLTexture] = [], view = View(), drawn: Int?

    /// The trails, and on them the specks as they are `age` ticks after the first world began.
    func draw(_ p: Pass, _ culture: Culture, _ v: View, _ age: Int) {
        let lab = culture.lab, size = SIMD2(Int(v.out.x), Int(v.out.y))
        if trails.first?.size != size {
            trails = (0..<2).map { _ in lab.texture(.rg11b10Float, size, drawn: true) }
            drawn = nil
        }
        // At first there are none: any have had longer than one lasts to go out.
        let ticks = drawn.map { age - $0 } ?? 10_000, last = drawn == nil ? v : view
        p.run("fade", size, textures: trails, v, Trail(center: last.center, span: last.span, cool: (lab.number("red", 0.86), lab.number("green", 0.885), lab.number("blue", 0.945)),
                                                       ticks: Float(ticks), floor: lab.number("floor", 0.003)))
        culture.scatter(p, v, ticks: ticks, into: trails[1])
        trails.swapAt(0, 1)
        (view, drawn) = (v, age)
    }
    /// What draw() left, through the water, for a screen that can show `headroom` times white.
    func develop(_ p: Pass, _ lab: Lab, _ water: Water, into out: MTLTexture, headroom: Float) {
        var v = view
        v.headroom = headroom
        v.encoded = out.pixelFormat == .rgba16Float ? 0 : 1
        p.run("develop", out.size, textures: [trails[0], water.lens, out], v,
              Light(bend: lab.number("bend", Plate.bend), split: lab.number("split", 0.06), toe: lab.number("toe", 0.004)))
    }
}
