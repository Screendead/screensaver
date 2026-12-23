import Metal
import simd

/// What a culture is seen as (Shaders/Microscope/Specks.metal, whose records these mirror): specks that ride its currents.
final class Specks {
    struct Drift { var count: UInt32, n: UInt32, ticks: Float, jitter: Float, crowd: Float, rest: Float }
    static let mote = 24

    private let lab: Lab, count: Int, motes: MTLBuffer, jitter: Float, crowd: Float, rest: Float

    init(_ lab: Lab, jitter: Float) {
        self.lab = lab
        count = Int(lab.number("motes", 400_000))
        self.jitter = lab.number("jitter", jitter)
        crowd = lab.number("crowd", 1.2)
        rest = lab.number("glow", 0.9)
        motes = lab.buffer(count * Specks.mote)
        lab.clear(motes)
    }
    /// Carried along by the ticks since the last picture.
    func drift(_ p: Pass, _ culture: Culture, _ v: View, n: Int, ticks: Int) {
        p.run("drift", SIMD2(count, 1), textures: [culture.body, culture.tone, culture.flow], buffers: [motes], v,
              Drift(count: UInt32(count), n: UInt32(truncatingIfNeeded: n), ticks: Float(ticks), jitter: jitter, crowd: crowd, rest: rest))
    }
    func scatter(_ p: Pass, _ v: View, into trail: MTLTexture) {
        p.add(lab.gpu.points("moteVertex", "speckFragment", into: [trail.pixelFormat], solid: true), count, into: [trail], clearing: false, buffers: [motes], v)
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
    func ripple(_ p: Pass, _ culture: Culture, n: Int, ticks: Int) {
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

/// One display's picture: the trails the specks have left on it, seen through the water.
package final class Picture {
    /// How far the water bends light, in line widths for each unit of its slope.
    package static let bend: Float = 90
    struct Trail { var center: SIMD2<Float>, span: SIMD2<Float>, cool: (Float, Float, Float), ticks: Float, floor: Float }
    struct Light { var bend: Float, split: Float, toe: Float }

    private var trails: [MTLTexture] = [], before: (View, n: Int)?

    func draw(_ p: Pass, _ culture: Culture, _ water: Water, _ view: View, n: Int, into out: MTLTexture) {
        let lab = culture.lab
        if trails.first?.size != out.size {
            trails = (0..<2).map { _ in lab.texture(.rgba16Float, out.size, drawn: true) }
            before = nil
        }
        let last = before?.0 ?? view
        // A trail starts from nothing: longer ago than any lasts.
        let ticks = before.map { Float(n - $0.n) } ?? 1e4
        p.run("fade", out.size, textures: trails, view, Trail(center: last.center, span: last.span, cool: (lab.number("coolR", 0.86), lab.number("coolG", 0.885), lab.number("coolB", 0.945)),
                                                              ticks: ticks, floor: lab.number("floor", 0.003)))
        culture.scatter(p, view, into: trails[1])
        trails.swapAt(0, 1)
        before = (view, n)
        develop(p, lab, water, into: out, headroom: view.headroom)
    }
    /// The last picture, for a screen that can show `headroom` times white.
    func develop(_ p: Pass, _ lab: Lab, _ water: Water, into out: MTLTexture, headroom: Float) {
        guard var v = before?.0 else { return }
        v.headroom = headroom
        v.encoded = out.pixelFormat == .rgba16Float ? 0 : 1
        p.run("develop", out.size, textures: [trails[0], water.lens, out], v,
              Light(bend: lab.number("bend", Picture.bend), split: lab.number("split", 0.1), toe: lab.number("toe", 0.004)))
    }
}
