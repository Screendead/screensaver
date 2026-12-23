import Metal
import simd

struct Rules {
    var pull: Float, push: Float, limit: Float, most: Float, spread: Float
    var eat: Float, half: Float, die: Float, thin: Float, thinAt: Float
    var broth: Float, total: Float, feed: Float, keep: Float
    var mutation: Float, hue: Float, radius: Float, scale: Float, sigma: Float, season: Float, current: Float
    var n: UInt32 = 0, seed: UInt32
}
struct Blur { var step: SIMD2<Float>, sigma: Float, radius: Int32 }

final class Neural: Culture {
    let c: Context
    var rules: Rules
    var matter: [MTLTexture], ident: [MTLTexture]
    let senses: [MTLTexture], mids: [MTLTexture], vx: MTLTexture, vy: MTLTexture
    let body: MTLTexture, pigment: MTLTexture
    let genomes: MTLBuffer, count: MTLBuffer, freed: MTLBuffer, slip: MTLBuffer
    static let slots = 8192, genome = (8 * 4 + 8 + 2 + 2) * 16
    let sigmas: [Float], every: Int, soft: Float
    let raw: MTLTexture, mid: MTLTexture
    let optics = "flat"

    init(_ c: Context) {
        self.c = c
        // One number slows everything alike: the same life, played slower. The spread is what gives matter its diffusion
        // (none at a half), so it follows the pace too.
        let pace = c.param("pace", 0.4)
        rules = Rules(pull: c.param("pull", 6) * pace, push: c.param("push", 3) * pace, limit: c.param("limit", 1.5), most: 1.3 * pace, spread: 0.5 / (1 - 0.2308 * pace),
                      eat: c.param("eat", 0.012) * pace, half: c.param("half", 0.15), die: c.param("die", 0.002) * pace, thin: c.param("thin", 12), thinAt: c.param("thinAt", 0.12),
                      broth: c.param("broth", 0.2) * pace, total: c.param("total", 0.34), feed: c.param("feed", 0.00038) * pace, keep: c.param("keep", 0.5),
                      mutation: c.param("mutation", 0.2), hue: c.param("hue", 0.07), radius: c.param("radius", 8), scale: c.param("scale", 2.2), sigma: c.param("sigma", 3.2), season: c.param("season", 0.8), current: c.param("current", 0.0002) * pace, seed: c.seed)
        every = max(1, Int(c.param("every", 1.2) / pace))
        soft = c.param("soft", 1.6)
        let finest = rules.sigma
        sigmas = [finest, finest * 2, finest * 4, finest * 8]
        // Half floats round a little matter away every tick, and the whole culture with it in minutes.
        matter = [c.texture(.rgba32Float), c.texture(.rgba32Float)]
        ident = [c.texture(.r16Uint), c.texture(.r16Uint)]
        // The two wide scales live at half size: they hold nothing finer.
        let g = c.grid
        let sizes = [(g.x, g.y), (g.x, g.y), (g.x / 2, g.y / 2), (g.x / 2, g.y / 2)]
        senses = sizes.map { c.texture(.rgba16Float, $0.0, $0.1) }
        mids = sizes.map { c.texture(.rgba16Float, $0.0, $0.1) }
        raw = c.texture(.rgba16Float); mid = c.texture(.rgba16Float)
        vx = c.texture(.rgba16Float); vy = c.texture(.rgba16Float)
        body = c.texture(.rgba16Float); pigment = c.texture(.rg16Float)
        genomes = c.buffer(Neural.slots * Neural.genome)
        count = c.buffer(65536 * 4); freed = c.buffer((Neural.slots + 1) * 4); slip = c.buffer(16)
        c.now { cb in
            cb.run(c.pipeline("founders"), Neural.slots, buffers: [genomes]) { $0.set(self.rules, 1) }
            cb.run(c.pipeline("birth"), g.x, g.y, textures: [matter[0], ident[0]]) { $0.set(self.rules, 0) }
        }
        let duel = c.param("duel", 0)
        if duel > 0 { stageDuel(after: Double(duel)) }
    }

    // The test that selection is real: evolve for a while, then start the dish again with the commonest strains of the end and
    // of the first minutes in equal numbers of drops, and mutation off. `descendants` in stats() is the share of the living
    // matter the later ones then hold.
    private var isDescendant: [Bool]?
    private func stageDuel(after seconds: Double) {
        let each = 40, floats = Neural.genome / 4
        var n = 0
        func commonest(at t: Double) -> [[Float]] {
            while n < Int(t * 60) { autoreleasepool {
                let cb = c.queue.makeCommandBuffer()!
                for _ in 0..<16 { tick(cb, n); n += 1 }
                cb.commit(); cb.waitUntilCompleted()
            } }
            c.now { census($0) }
            let count = c.read(count, UInt32(), Neural.slots), all = c.read(genomes, Float(), Neural.slots * floats)
            return count.indices.dropFirst().sorted { count[$0] > count[$1] }.prefix(each).map { Array(all[($0 * floats)..<(($0 + 1) * floats)]) }
        }
        let early = commonest(at: 120), late = commonest(at: seconds)
        var table = [Float](), descends = [Bool]()
        for i in 0..<Neural.slots { let from = i % 2 == 0 ? late : early; table += from[(i / 2) % each]; descends.append(i % 2 == 0) }
        isDescendant = descends
        rules.mutation = 0
        rules.seed &+= 1000
        let b = c.buffer(table)
        c.now { cb in
            let e = cb.makeBlitCommandEncoder()!
            e.copy(from: b, sourceOffset: 0, to: genomes, destinationOffset: 0, size: genomes.length)
            e.endEncoding()
            cb.run(c.pipeline("birth"), c.grid.x, c.grid.y, textures: [matter[0], ident[0]]) { $0.set(self.rules, 0) }
        }
    }

    func tick(_ cb: MTLCommandBuffer, _ n: Int) {
        rules.n = UInt32(n)
        let g = c.grid
        for i in 0..<4 {
            let from = i == 0 ? matter[0] : senses[i - 1], to = senses[i]
            // Each scale blurs the one before it, by the difference of their variances.
            let whole = i == 0 ? sigmas[0] : (sigmas[i] * sigmas[i] - sigmas[i - 1] * sigmas[i - 1]).squareRoot()
            let scale = Float(to.width) / Float(g.x), s = whole * scale
            blur(cb, from, mids[i], to, s)
        }
        cb.run(c.pipeline("think"), g.x, g.y, textures: [matter[0], ident[0]] + senses + [vx, vy], buffers: [genomes]) { $0.set(self.rules, 1) }
        cb.run(c.pipeline("flow"), g.x, g.y, textures: [matter[0], ident[0], vx, vy, matter[1], ident[1]], buffers: [genomes]) { $0.set(self.rules, 1) }
        matter.swapAt(0, 1); ident.swapAt(0, 1)
        if n % 64 == 0 { census(cb) }
        if n % every == 0, rules.mutation > 0 {
            cb.run(c.pipeline("slip"), 1, textures: [matter[0], ident[0]], buffers: [genomes, nil, freed, slip]) { $0.set(self.rules, 1) }
            let r = Int(rules.radius.rounded(.up)) * 2 + 1
            cb.run(c.pipeline("stamp"), r, r, textures: [ident[0]], buffers: [slip]) { $0.set(self.rules, 1) }
        }
    }

    private func blur(_ cb: MTLCommandBuffer, _ from: MTLTexture, _ mid: MTLTexture, _ to: MTLTexture, _ sigma: Float) {
        let radius = Int32((sigma * 2.6).rounded(.up)), w = to.width, h = to.height
        cb.run(c.pipeline("blur"), w, h, textures: [from, mid]) { $0.set(Blur(step: SIMD2(1 / Float(w), 0), sigma: sigma, radius: radius), 0) }
        cb.run(c.pipeline("blur"), w, h, textures: [mid, to]) { $0.set(Blur(step: SIMD2(0, 1 / Float(h)), sigma: sigma, radius: radius), 0) }
    }

    private func census(_ cb: MTLCommandBuffer) {
        let e = cb.makeBlitCommandEncoder()!
        e.fill(buffer: count, range: 0..<count.length, value: 0)
        e.endEncoding()
        cb.run(c.pipeline("census"), c.grid.x, c.grid.y, textures: [ident[0]], buffers: [count])
        cb.run(c.pipeline("recycle"), 1, buffers: [count, freed]) { $0.set(UInt32(Neural.slots), 2) }
    }

    func expose(_ cb: MTLCommandBuffer) {
        cb.run(c.pipeline("show"), c.grid.x, c.grid.y, textures: [matter[0], ident[0], raw, pigment], buffers: [genomes]) { $0.set(self.rules, 1) }
        // Lines follow the matter as a lens would resolve it, not every grain of the grid.
        blur(cb, raw, mid, body, soft)
    }

    func stats() -> [(String, Double)] {
        c.now { census($0) }
        let held = c.read(count, UInt32(), Neural.slots)
        let n = held.dropFirst().filter { $0 > 0 }.map(Double.init)
        let all = n.reduce(0, +)
        if let d = isDescendant { return [("descendants", held.indices.dropFirst().filter { d[$0] }.reduce(0.0) { $0 + Double(held[$1]) } / max(all, 1))] }
        let floats = Neural.genome / 4, table = c.read(genomes, Float(), Neural.slots * floats)
        func mean(_ gene: Int) -> Double { held.indices.dropFirst().reduce(0.0) { $0 + Double(held[$1]) * Double(table[$1 * floats + gene]) } / max(all, 1) }
        let make = Neural.genome / 4 - 8
        // Simpson's: how many equally common strains would be this diverse.
        let effective = all > 0 ? 1 / n.map { ($0 / all) * ($0 / all) }.reduce(0, +) : 0
        let total = c.read(matter[0], SIMD4<Float>()).reduce(0.0) { $0 + Double($1.sum()) } / Double(c.grid.x * c.grid.y)
        return [("total", total), ("strains", Double(n.count)), ("effective", effective), ("appetite", exp(mean(make + 4))),
                ("dense", mean(make + 1))]
    }
}

@main enum Main { static func main() { prototype("neural", across: 1152, zoom: 0.36, drift: 0.8) { Neural($0) } } }
