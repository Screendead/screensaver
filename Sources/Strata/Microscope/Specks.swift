import Metal
import simd

/// What a culture is seen as (Shaders/Microscope/Specks.metal, whose records these mirror): specks that ride its currents.
final class Specks {
    struct Drift { var count: UInt32, n: UInt32, ticks: Float, jitter: Float, crowd: Float }
    static let mote = 24

    private let lab: Lab, count: Int, motes: MTLBuffer, jitter: Float, crowd: Float

    init(_ lab: Lab, jitter: Float) {
        self.lab = lab
        count = Int(lab.number("motes", 400_000))
        self.jitter = lab.number("jitter", jitter)
        crowd = lab.number("crowd", 1.2)
        motes = lab.buffer(count * Specks.mote)
        lab.clear(motes)
    }
    /// Carried along by the ticks since the last picture.
    func drift(_ p: Pass, _ culture: Culture, _ v: View, n: Int, ticks: Int) {
        p.run("drift", SIMD2(count, 1), textures: [culture.body, culture.tone, culture.flow], buffers: [motes], v,
              Drift(count: UInt32(count), n: UInt32(truncatingIfNeeded: n), ticks: Float(ticks), jitter: jitter, crowd: crowd))
    }
    func scatter(_ p: Pass, _ v: View, into trail: MTLTexture) {
        p.add(lab.gpu.points("moteVertex", "speckFragment", into: [trail.pixelFormat], largest: 0), count, into: [trail], clearing: false, buffers: [motes], v)
    }
}

/// The water over a culture (Shaders/Microscope/Water.metal), at a quarter of its grid.
final class Water {
    struct Waves { var speed: Float, drag: Float, push: Float, beat: Float }
    private var waves: [MTLTexture], rules: Waves
    var surface: MTLTexture { waves[0] }

    init(_ lab: Lab) {
        waves = (0..<2).map { _ in lab.texture(.rgba32Float, lab.grid / 4) }
        rules = Waves(speed: lab.number("ripple", 0.3), drag: lab.number("still", 0.992), push: lab.number("push2", 0.25), beat: lab.number("beat", 0.05))
        // Flat to begin with, over the matter as it stands.
        var calm = rules
        (calm.push, calm.beat, calm.speed, calm.drag) = (0, 0, 0, 0)
        still = calm
    }
    private let still: Waves
    private var poured = false
    func ripple(_ p: Pass, _ culture: Culture, ticks: Int) {
        for _ in 0..<ticks {
            p.run("ripple", surface.size, textures: [waves[0], waves[1], culture.body], poured ? rules : still)
            waves.swapAt(0, 1)
            poured = true
        }
    }
}

/// One display's picture: the trails the specks have left on it, seen through the water.
final class Picture {
    struct Trail { var center: SIMD2<Float>, span: SIMD2<Float>, ticks: Float, scatter: Float }
    struct Light { var bend: Float, split: Float, shimmer: Float, crest: Float }

    private var trails: [MTLTexture] = [], before: (View, n: Int)?

    func draw(_ p: Pass, _ culture: Culture, _ water: Water, _ view: View, n: Int, into out: MTLTexture) {
        if trails.first?.size != out.size {
            trails = (0..<2).map { _ in culture.lab.texture(.rgba16Float, out.size, drawn: true) }
            before = nil
        }
        var v = view
        v.encoded = 0
        let last = before?.0 ?? v
        // A trail starts from nothing: longer ago than any lasts.
        let ticks = before.map { Float(n - $0.n) } ?? 1e4
        p.run("fade", out.size, textures: trails, v, Trail(center: last.center, span: last.span, ticks: ticks, scatter: culture.lab.number("scatter", 1.6)))
        culture.scatter(p, v, into: trails[1])
        let lab = culture.lab
        p.run("develop", out.size, textures: [trails[1], water.surface, out], view,
              Light(bend: lab.number("bend", 90), split: lab.number("split", 0.35), shimmer: lab.number("shimmer", 6), crest: lab.number("crest", 0)))
        trails.swapAt(0, 1)
        before = (v, n)
    }
}
