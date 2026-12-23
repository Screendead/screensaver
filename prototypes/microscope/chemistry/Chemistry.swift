import Metal
import simd

struct Rates {
    var du: Float, dv: Float, dw: Float, dt: Float
    var feed: Float, kill: Float, waste: Float, clear: Float, cost: Float
    var mutation: Float, hue: Float, radius: Float, season: Float
    var n: UInt32 = 0, seed: UInt32
}
struct Bump { var at: SIMD2<Float>, by: SIMD2<Float>, hue: Float, r: Float }

final class Chemistry: Culture {
    let c: Context
    var rates: Rates
    var chem: [MTLTexture], gene: [MTLTexture]
    let body: MTLTexture, pigment: MTLTexture
    let steps: Int, every: Int
    var dice: SystemSeeded

    init(_ c: Context) {
        self.c = c
        rates = Rates(du: c.param("du", 1.0), dv: c.param("dv", 0.5), dw: c.param("dw", 0.3), dt: c.param("dt", 0.9),
                      feed: c.param("feed", 0.03), kill: c.param("kill", 0.062), waste: c.param("waste", 0.0004), clear: c.param("clear", 0.002), cost: c.param("cost", 0.02),
                      mutation: c.param("mutation", 0.05), hue: c.param("hue", 0.12), radius: c.param("radius", 6), season: c.param("season", 0.15), seed: c.seed)
        steps = Int(c.param("steps", 12))
        every = Int(c.param("every", 10))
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
        if n % every == 0, rates.mutation > 0 {
            let b = Bump(at: SIMD2(Float(dice.unit()) * Float(c.grid.x), Float(dice.unit()) * Float(c.grid.y)),
                         by: SIMD2(dice.normal(), dice.normal()) * rates.mutation, hue: dice.normal() * rates.hue, r: rates.radius)
            let d = Int(rates.radius) * 2 + 1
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
        var w = 0.0, m = SIMD2<Double>(), s = SIMD2<Double>()
        for i in 0..<v.count where v[i].y > 0.1 { let k = Double(v[i].y), x = SIMD2(Double(g[i].x), Double(g[i].y)); w += k; m += x * k; s += x * x * k }
        guard w > 0 else { return [("extinct", 1)] }
        m /= w; s = s / w - m * m
        return [("copy", m.x), ("±", max(s.x, 0).squareRoot()), ("resist", m.y), ("±", max(s.y, 0).squareRoot())]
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
