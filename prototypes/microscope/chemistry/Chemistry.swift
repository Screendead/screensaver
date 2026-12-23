import Metal
import simd

struct Rates {
    var du: Float, dv: Float, dw: Float, dt: Float, rate: Float
    var feed: Float, kill: Float, waste: Float, clear: Float, harm: Float, zeal: Float, cost: Float, strain: Float, thrift: Float, ease: Float
    var girth: Float, haste: Float, flee: Float, season: Float, drift: Float
    var copy0: Float, girth0: Float, flee0: Float, spread: Float, stale: Float, crowd: Float
    var n: UInt32 = 0, seed: UInt32
}
struct Bump { var by: SIMD4<Float>, at: SIMD2<Float>, r: Float }

final class Chemistry: Culture {
    let c: Context
    var rates: Rates
    var chem: [MTLTexture], gene: [MTLTexture]
    let body: MTLTexture, pigment: MTLTexture
    let mutation: Float, hue: Float, radius: Float
    let steps: Int, every: Int
    var dice: SystemSeeded
    var changes: [(Int, Bump)] = []
    let slide = 300

    init(_ c: Context) {
        self.c = c
        rates = Rates(du: c.param("du", 1), dv: c.param("dv", 0.5), dw: c.param("dw", 1), dt: c.param("dt", 0.9), rate: c.param("rate", 0.18),
                      feed: c.param("feed", 0.024), kill: c.param("kill", 0.055), waste: c.param("waste", 0.0006), clear: c.param("clear", 0.004), harm: c.param("harm", 1),
                      zeal: c.param("zeal", 1.1), cost: c.param("cost", 0.04), strain: c.param("strain", 0.04), thrift: c.param("thrift", 0.1), ease: c.param("ease", 0.005),
                      girth: c.param("girth", 0.25), haste: c.param("haste", 0.08), flee: c.param("flee", 5.5),
                      season: c.param("season", 0.25), drift: c.param("drift", 0.0004), copy0: c.param("copy0", 0), girth0: c.param("girth0", 0), flee0: c.param("flee0", 0), spread: c.param("spread", 1), stale: c.param("stale", 0.11), crowd: c.param("crowd", 0.8), seed: c.seed)
        // A patch as wide as the spots grow, so that one changes whole and stays one flat colour.
        mutation = c.param("mutation", 0.3); hue = c.param("hue", 0.05); radius = c.param("radius", 26)
        steps = Int(c.param("steps", 5))
        every = Int(c.param("every", 25))
        dice = SystemSeeded(UInt64(c.seed))
        // Half floats lose the small steps of a slow reaction.
        chem = [c.texture(.rgba32Float), c.texture(.rgba32Float)]
        gene = [c.texture(.rgba32Float), c.texture(.rgba32Float)]
        body = c.texture(.rgba16Float, mips: true); pigment = c.texture(.rgba16Float, mips: true)
        c.now { $0.run(c.pipeline("seedChem"), c.grid.x, c.grid.y, textures: [chem[0], gene[0]]) { $0.set(self.rates, 0) } }
    }

    func tick(_ cb: MTLCommandBuffer, _ n: Int) {
        rates.n = UInt32(n)
        for _ in 0..<steps {
            cb.run(c.pipeline("react"), c.grid.x, c.grid.y, textures: [chem[0], gene[0], chem[1], gene[1]]) { $0.set(self.rates, 0) }
            chem.swapAt(0, 1); gene.swapAt(0, 1)
        }
        if n % every == 0, mutation > 0 {
            // Colour drifts a shade at a time; now and then a new one appears, so a lineage that has won can still split.
            let shade = dice.unit() < 0.45 ? hue * 12 : hue
            let by = SIMD4(dice.normal() * mutation, dice.normal() * mutation, dice.normal() * shade, dice.normal() * mutation * 2)
            changes.append((n, Bump(by: by, at: SIMD2(Float(dice.unit()) * Float(c.grid.x), Float(dice.unit()) * Float(c.grid.y)), r: radius)))
        }
        changes.removeAll { n - $0.0 >= slide }
        let d = Int(radius) * 2 + 1
        for (born, b) in changes {
            var b = b
            b.by *= (1 - cos(2 * .pi * (Float(n - born) + 0.5) / Float(slide))) / Float(slide)
            cb.run(c.pipeline("bump"), d, d, textures: [gene[0]]) { $0.set(b, 0) }
        }
    }

    func expose(_ cb: MTLCommandBuffer) {
        cb.run(c.pipeline("showChem"), c.grid.x, c.grid.y, textures: [chem[0], gene[0], body, pigment])
        cb.mips(body, pigment)
    }

    /// Mean and spread of each gene over living matter.
    func stats() -> [(String, Double)] {
        let v = c.read(chem[0], SIMD4<Float>()), g = c.read(gene[0], SIMD4<Float>())
        var w = 0.0, m = SIMD4<Double>(), s = SIMD4<Double>(), turn = SIMD2<Double>()
        for i in 0..<v.count where v[i].y > 0.1 {
            let k = Double(v[i].y), x = SIMD4<Double>(g[i])
            w += k; m += x * k; s += x * x * k
            turn += SIMD2(cos(.pi * x.z), sin(.pi * x.z)) * k
        }
        guard w > 0 else { return [("extinct", 1)] }
        m /= w; s = s / w - m * m
        func sd(_ i: Int) -> Double { max(s[i], 0).squareRoot() }
        return [("copy", m.x), ("±", sd(0)), ("girth", m.y), ("±", sd(1)), ("flee", m.w), ("±", sd(3)), ("one colour", simd_length(turn) / w)]
    }
}

struct SystemSeeded {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func normal() -> Float { Float((-2 * log(max(unit(), 1e-12))).squareRoot() * cos(2 * .pi * unit())) }
}

@main enum Main { static func main() { prototype("chemistry", across: 576) { Chemistry($0) } } }
