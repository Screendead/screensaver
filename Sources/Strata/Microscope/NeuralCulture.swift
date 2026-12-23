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
        var tempo: Float, squeeze: Float, pump: Float, plague: Float
        var n: UInt32 = 0, seed: UInt32
    }
    struct Blur { var step: SIMD2<Float>, sigma: Float, radius: Int32 }
    // Genome, in floats, and where the genes the log reads sit in it.
    static let genes = 312, excite = 300, make = 304, appetite = 308, hears = 311
    static let slots = 8192

    let lab: Lab
    var rules: Rules
    // stageDuel's: whether each genome slot holds a strain from the end of the run.
    var descends: [Bool]?
    private(set) var matter: [MTLTexture], ident: [MTLTexture]
    let mind: MTLTexture, felt: MTLTexture               // the signal and its recovery; matter with the signal it carries
    private let senses: [MTLTexture], mids: [MTLTexture], broths: [MTLTexture], kin: MTLTexture, quarter: [MTLTexture]
    private let vx: MTLTexture, vy: MTLTexture, raw: MTLTexture, mid: MTLTexture
    let body: MTLTexture, tone: MTLTexture
    let genomes: MTLBuffer, living: MTLBuffer            // the places each strain holds
    private let freed: MTLBuffer, slip: MTLBuffer, spore: MTLBuffer
    private let sigmas: [Float], every: Int, visits: Int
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
                      swirl: lab.number("swirl", 0.045), tempo: lab.number("tempo", 1), squeeze: lab.number("squeeze", 0.4), pump: lab.number("pump", 0.5),
                      plague: lab.number("plague", 8), seed: lab.seed)
        every = max(1, Int(lab.number("every", 1.2) / pace))
        visits = Int(lab.number("visits", 40) * 60)
        let finest = rules.sigma
        sigmas = [finest, finest * 2, finest * 4, finest * 8]
        // Half floats round a little matter away every tick, and the whole culture with it in minutes.
        matter = [lab.texture(.rgba32Float), lab.texture(.rgba32Float)]
        ident = [lab.texture(.r16Uint), lab.texture(.r16Uint)]
        mind = lab.texture(.rg16Float)
        felt = lab.texture(.rgba16Float)
        // The two wide scales live at half size and broth at a quarter: they hold nothing finer.
        let g = lab.grid, sizes = [g, g, g / 2, g / 2]
        senses = sizes.map { lab.texture(.rgba16Float, $0) }
        mids = sizes.map { lab.texture(.rgba16Float, $0) }
        broths = (0..<2).map { _ in lab.texture(.rgba16Float, g / 4) }
        kin = lab.texture(.rgba16Float, g / 4)
        quarter = (0..<2).map { _ in lab.texture(.rgba16Float, g / 4) }
        vx = lab.texture(.rgba16Float)
        vy = lab.texture(.rgba16Float)
        raw = lab.texture(.rgba16Float)
        mid = lab.texture(.rgba16Float)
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
        for i in 0..<4 {
            // Each scale blurs the one before it, by the difference of their variances.
            let whole = i == 0 ? sigmas[0] : (sigmas[i] * sigmas[i] - sigmas[i - 1] * sigmas[i - 1]).squareRoot()
            blur(p, i == 0 ? felt : senses[i - 1], mids[i], senses[i], whole * Float(senses[i].width) / Float(g.x))
        }
        blur(p, matter[0], quarter[0], broths[0], sigmas[2] / 4)
        blur(p, broths[0], quarter[0], broths[1], (sigmas[3] * sigmas[3] - sigmas[2] * sigmas[2]).squareRoot() / 4)
        if n % 8 == 0 {
            p.run("surfaces", kin.size, textures: [matter[0], ident[0], quarter[1]], buffers: [genomes])
            blur(p, quarter[1], quarter[0], kin, 12)
        }
        p.run("think", g, textures: [matter[0], ident[0], mind] + senses + broths + [vx, vy], buffers: [genomes], rules)
        p.run("flow", g, textures: [matter[0], ident[0], vx, vy, matter[1], ident[1], mind, felt, senses[0], kin], buffers: [genomes], rules)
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

    private func blur(_ p: Pass, _ from: MTLTexture, _ mid: MTLTexture, _ to: MTLTexture, _ sigma: Float) {
        let radius = Int32((sigma * 2.6).rounded(.up))
        p.run("blur", to.size, textures: [from, mid], Blur(step: SIMD2(1 / Float(to.width), 0), sigma: sigma, radius: radius))
        p.run("blur", to.size, textures: [mid, to], Blur(step: SIMD2(0, 1 / Float(to.height)), sigma: sigma, radius: radius))
    }

    func count(_ p: Pass) {
        p.run("wipe", SIMD2(NeuralCulture.slots, 1), buffers: [living])
        p.run("census", lab.grid, textures: [ident[0]], buffers: [living])
        p.run("recycle", SIMD2(1, 1), buffers: [living, freed], UInt32(NeuralCulture.slots))
    }

    func expose(_ p: Pass) {
        p.run("showNeural", lab.grid, textures: [matter[0], ident[0], mind, raw, tone], buffers: [genomes], rules)
        // Lines follow the matter as a lens would resolve it, not every grain of the grid.
        blur(p, raw, mid, body, 1.6)
    }

    func dress(_ v: inout View) {
        v.organ = 0.55
        v.swirl = rules.swirl
    }
}
