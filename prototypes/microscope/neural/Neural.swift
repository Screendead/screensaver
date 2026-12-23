import Metal
import simd

struct Rules {
    var pull: Float, push: Float, limit: Float, most: Float, spread: Float
    var eat: Float, half: Float, die: Float, thin: Float, thinAt: Float
    var broth: Float, total: Float
    var mutation: Float, hue: Float, radius: Float, scale: Float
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
    let sigmas: [Float], every: Int

    init(_ c: Context) {
        self.c = c
        rules = Rules(pull: c.param("pull", 6), push: c.param("push", 3), limit: c.param("limit", 1.5), most: c.param("most", 1.3), spread: c.param("spread", 0.65),
                      eat: c.param("eat", 0.012), half: c.param("half", 0.15), die: c.param("die", 0.002), thin: c.param("thin", 12), thinAt: c.param("thinAt", 0.12),
                      broth: c.param("broth", 0.2), total: c.param("total", 0.45),
                      mutation: c.param("mutation", 0.12), hue: c.param("hue", 0.07), radius: c.param("radius", 6), scale: c.param("scale", 2.2), seed: c.seed)
        every = Int(c.param("every", 8))
        let s0 = c.param("sigma", 1.6)
        sigmas = [s0, s0 * 2, s0 * 4, s0 * 8]
        matter = [c.texture(.rgba16Float), c.texture(.rgba16Float)]
        ident = [c.texture(.r16Uint), c.texture(.r16Uint)]
        // The two wide scales live at half size: they hold nothing finer.
        let g = c.grid
        let sizes = [(g.x, g.y), (g.x, g.y), (g.x / 2, g.y / 2), (g.x / 2, g.y / 2)]
        senses = sizes.map { c.texture(.rgba16Float, $0.0, $0.1) }
        mids = sizes.map { c.texture(.rgba16Float, $0.0, $0.1) }
        vx = c.texture(.rgba16Float); vy = c.texture(.rgba16Float)
        body = c.texture(.rgba16Float, mips: true); pigment = c.texture(.rgba16Float, mips: true)
        genomes = c.buffer(Neural.slots * Neural.genome)
        count = c.buffer(65536 * 4); freed = c.buffer((Neural.slots + 1) * 4); slip = c.buffer(16)
        c.now { cb in
            cb.run(c.pipeline("founders"), Neural.slots, buffers: [genomes]) { $0.set(self.rules, 1) }
            cb.run(c.pipeline("birth"), g.x, g.y, textures: [matter[0], ident[0]]) { $0.set(self.rules, 0) }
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
            let radius = Int32((s * 2.6).rounded(.up))
            cb.run(c.pipeline("blur"), to.width, to.height, textures: [from, mids[i]]) { $0.set(Blur(step: SIMD2(1 / Float(to.width), 0), sigma: s, radius: radius), 0) }
            cb.run(c.pipeline("blur"), to.width, to.height, textures: [mids[i], to]) { $0.set(Blur(step: SIMD2(0, 1 / Float(to.height)), sigma: s, radius: radius), 0) }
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

    private func census(_ cb: MTLCommandBuffer) {
        let e = cb.makeBlitCommandEncoder()!
        e.fill(buffer: count, range: 0..<count.length, value: 0)
        e.endEncoding()
        cb.run(c.pipeline("census"), c.grid.x, c.grid.y, textures: [ident[0]], buffers: [count])
        cb.run(c.pipeline("recycle"), 1, buffers: [count, freed]) { $0.set(UInt32(Neural.slots), 2) }
    }

    func expose(_ cb: MTLCommandBuffer) {
        cb.run(c.pipeline("show"), c.grid.x, c.grid.y, textures: [matter[0], ident[0], body, pigment], buffers: [genomes]) { $0.set(self.rules, 1) }
        cb.mips(body, pigment)
    }

    func stats() -> [(String, Double)] {
        c.now { census($0) }
        let n = c.read(count, UInt32(), Neural.slots).dropFirst().filter { $0 > 0 }.map(Double.init)
        let all = n.reduce(0, +)
        // Simpson's: how many equally common strains would be this diverse.
        let effective = all > 0 ? 1 / n.map { ($0 / all) * ($0 / all) }.reduce(0, +) : 0
        return [("strains", Double(n.count)), ("effective", effective)]
    }
}

@main enum Main { static func main() { prototype("neural", across: 1152) { Neural($0) } } }
