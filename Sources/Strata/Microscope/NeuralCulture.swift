import Metal
import simd

/// The wild culture: matter whose every speck carries a small recurrent network, inherited with errors
/// (Shaders/Microscope/Neural.metal, whose Rules and Genome this mirrors).
final class NeuralCulture: Culture {
    struct Rules {
        var pull: Float, push: Float, limit: Float, most: Float, spread: Float
        var eat: Float, half: Float, die: Float, thin: Float, thinAt: Float
        var broth: Float, total: Float, feed: Float, keep: Float
        var mutation: Float, hue: Float, radius: Float, scale: Float, sigma: Float, season: Float, current: Float, swirl: Float
        var tempo: Float, squeeze: Float, pump: Float
        var n: UInt32 = 0, seed: UInt32
    }
    struct Blur { var step: SIMD2<Float>, pairs: Int32, middle: Float }
    // Genome, in floats, and where the genes the log reads sit in it.
    static let genes = 312, excite = 300, make = 304, appetite = 308, hears = 311
    static let slots = 8192

    let lab: Lab
    var rules: Rules
    // stageDuel's: whether each genome slot holds a strain from the end of the run.
    var descends: [Bool]?
    private(set) var matter: [MTLTexture], ident: [MTLTexture]
    let mind: MTLTexture, felt: MTLTexture               // the signal and its recovery; matter with the signal it carries
    private let senses: [MTLTexture], mids: [MTLTexture], broths: [MTLTexture], brothMid: MTLTexture
    private let vx: MTLTexture, vy: MTLTexture, raw: MTLTexture, mid: MTLTexture, hues: MTLTexture
    let body: MTLTexture, tone: MTLTexture
    let genomes: MTLBuffer, living: MTLBuffer            // the places each strain holds
    private let freed: MTLBuffer, slip: MTLBuffer, spore: MTLBuffer
    private let sight: [Lens], smell: [Lens], focus: Lens, every: Int, visits: Int
    let usualSpan = 415.0

    init(_ lab: Lab) {
        self.lab = lab
        // One number slows everything alike: the same life, played slower. The spread is what gives matter its diffusion
        // (none at a half), so it follows the pace too.
        let pace = lab.number("pace", 0.4)
        rules = Rules(pull: lab.number("pull", 6) * pace, push: lab.number("push", 3) * pace, limit: lab.number("limit", 1.5), most: 1.3 * pace,
                      spread: 0.5 / (1 - 0.2308 * pace), eat: lab.number("eat", 0.012) * pace, half: lab.number("half", 0.15),
                      die: lab.number("die", 0.002) * pace, thin: lab.number("thin", 12), thinAt: lab.number("thinAt", 0.28),
                      broth: lab.number("broth", 0.2) * pace, total: lab.number("total", 0.34), feed: lab.number("feed", 0.0012) * pace, keep: lab.number("keep", 0.5),
                      mutation: lab.number("mutation", 0.2), hue: lab.number("hue", 0.035), radius: lab.number("radius", 8), scale: lab.number("scale", 2.2),
                      sigma: lab.number("sigma", 3.2), season: lab.number("season", 0.8), current: lab.number("current", 0.0002) * pace,
                      swirl: lab.number("swirl", 0.045), tempo: lab.number("tempo", 1), squeeze: lab.number("squeeze", 0.4), pump: lab.number("pump", 0.5), seed: lab.seed)
        every = max(1, Int(lab.number("every", 1.2) / pace))
        visits = Int(lab.number("visits", 40) * 60)
        // Half floats round a little matter away every tick, and the whole culture with it in minutes.
        matter = [lab.texture(.rgba32Float), lab.texture(.rgba32Float)]
        ident = [lab.texture(.r16Uint), lab.texture(.r16Uint)]
        mind = lab.texture(.rg16Float)
        felt = lab.texture(.rgba16Float)
        // The wider scales live at half size and broth at a quarter: they hold nothing finer.
        let g = lab.grid, sizes = [g, g / 2, g / 2, g / 2]
        // Each scale is twice the one before it and blurs that one, by the difference of their variances; broth starts at the third.
        let finest = rules.sigma, more = Float(3).squareRoot()
        sight = [finest, finest * more / 2, finest * more, finest * more * 2].map { Lens(lab, $0) }
        smell = [finest, finest * more].map { Lens(lab, $0) }
        // Lines follow the matter as a lens would resolve it, not every grain of the grid.
        focus = Lens(lab, 1.6)
        senses = sizes.map { lab.texture(.rgba16Float, $0) }
        mids = sizes.map { lab.texture(.rgba16Float, $0) }
        broths = (0..<2).map { _ in lab.texture(.rgba16Float, g / 4) }
        brothMid = lab.texture(.rgba16Float, g / 4)
        vx = lab.texture(.rgba16Float)
        vy = lab.texture(.rgba16Float)
        raw = lab.texture(.rgba16Float)
        mid = lab.texture(.rgba16Float)
        hues = lab.texture(.rg16Float)
        body = lab.texture(.rgba16Float)
        tone = lab.texture(.rgba16Float)
        genomes = lab.buffer(NeuralCulture.slots * NeuralCulture.genes * 4)
        living = lab.buffer(NeuralCulture.slots * 4)
        freed = lab.buffer((NeuralCulture.slots + 1) * 4)
        slip = lab.buffer(16)
        spore = lab.buffer(16)
        lab.now {
            $0.run("founders", SIMD2(NeuralCulture.slots, 1), buffers: [genomes], rules)
            sow($0)
        }
        let duel = lab.number("duel", 0)
        if duel > 0 { stageDuel(after: Double(duel)) }
    }

    func sow(_ p: Pass) { p.run("birth", lab.grid, textures: [matter[0], ident[0], mind, felt], rules) }

    func tick(_ p: Pass, _ n: Int) {
        rules.n = UInt32(truncatingIfNeeded: n)
        let g = lab.grid
        for i in 0..<4 { blur(p, i == 0 ? felt : senses[i - 1], mids[i], senses[i], sight[i]) }
        blur(p, matter[0], brothMid, broths[0], smell[0])
        blur(p, broths[0], brothMid, broths[1], smell[1])
        p.run("think", g, textures: [matter[0], ident[0], mind] + senses + broths + [vx, vy], buffers: [genomes], rules)
        p.run("flow", g, textures: [matter[0], ident[0], vx, vy, matter[1], ident[1], mind, felt, senses[0]], buffers: [genomes], rules)
        matter.swapAt(0, 1)
        ident.swapAt(0, 1)
        if n % 64 == 0 { count(p) }
        if n % every == 0, rules.mutation > 0 {
            let r = Int(rules.radius.rounded(.up)) * 2 + 1
            p.run("slip", SIMD2(1, 1), textures: [matter[0], ident[0]], buffers: [genomes, freed, slip], rules)
            p.run("stamp", SIMD2(r, r), textures: [ident[0]], buffers: [slip], rules)
        }
        // A stranger every `visits` ticks, taking the first four seconds of them to germinate.
        if visits > 0, rules.mutation > 0, n >= visits, n % visits < 240 {
            if n % visits == 0 { p.run("arrive", SIMD2(1, 1), textures: [senses[3]], buffers: [genomes, freed, spore], rules, SIMD2<Float>(g)) }
            let size = rules.sigma * 5, d = Int(size) * 2 + 1
            p.run("germinate", SIMD2(d, d), textures: [matter[0], ident[0], felt], buffers: [spore], rules, SIMD2<Float>(size, 0.9 / 240))
        }
    }

    private func blur(_ p: Pass, _ from: MTLTexture, _ mid: MTLTexture, _ to: MTLTexture, _ l: Lens) {
        p.run("blur", to.size, textures: [from, mid], buffers: [l.taps], Blur(step: SIMD2(1 / Float(to.width), 0), pairs: l.pairs, middle: l.middle))
        p.run("blur", to.size, textures: [mid, to], buffers: [l.taps], Blur(step: SIMD2(0, 1 / Float(to.height)), pairs: l.pairs, middle: l.middle))
    }

    func count(_ p: Pass) {
        p.run("wipe", SIMD2(NeuralCulture.slots, 1), buffers: [living])
        p.run("census", lab.grid, textures: [ident[0]], buffers: [living])
        p.run("recycle", SIMD2(1, 1), buffers: [living, freed], UInt32(NeuralCulture.slots))
    }

    func expose(_ p: Pass) {
        p.run("showNeural", lab.grid, textures: [matter[0], ident[0], mind, raw, hues], buffers: [genomes])
        p.run("families", lab.grid, textures: [hues, matter[0], tone])
        blur(p, raw, mid, body, focus)
    }

    func dress(_ v: inout View) {
        v.organ = 0.55
        v.swirl = rules.swirl
    }
}

/// A Gaussian of `sigma` texels, as taps between two texels each, either side of the middle.
struct Lens {
    let taps: MTLBuffer, pairs: Int32, middle: Float

    init(_ lab: Lab, _ sigma: Float) {
        func at(_ i: Int) -> Float { exp(-0.5 * Float(i * i) / (sigma * sigma)) }
        let taps = stride(from: 1, through: Int((sigma * 2.6).rounded(.up)), by: 2).map { SIMD2(Float($0) + at($0 + 1) / (at($0) + at($0 + 1)), at($0) + at($0 + 1)) }
        let all = 1 + 2 * taps.reduce(0) { $0 + $1.y }
        middle = 1 / all
        pairs = Int32(taps.count)
        self.taps = taps.map { SIMD2($0.x, $0.y / all) }.withUnsafeBytes { lab.gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)! }
    }
}
