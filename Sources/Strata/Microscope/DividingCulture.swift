import Metal
import simd

/// Dividing cells: three dissolved chemicals whose reaction rates are inherited with errors (Shaders/Microscope/Dividing.metal,
/// whose Rates and Bump this mirrors).
final class DividingCulture: Culture {
    struct Rates {
        var du: Float, dv: Float, dw: Float, dt: Float, rate: Float
        var feed: Float, kill: Float, waste: Float, clear: Float, harm: Float, zeal: Float, cost: Float, strain: Float, thrift: Float, ease: Float
        var flee: Float, girth: Float, haste: Float, dread: Float, season: Float, drift: Float
        var copy0: Float, girth0: Float, flee0: Float, spread: Float, stale: Float, crowd: Float
        var n: UInt32 = 0, seed: UInt32
    }
    struct Bump: Codable { var by: SIMD4<Float>, at: SIMD2<Int32>, r: Float }
    private struct Change: Codable { var born: Int, bump: Bump }
    private struct Aside: Codable { var dice: Dice, changes: [Change] }
    // The ticks a mutation takes to slide in, so that no colour jumps.
    private static let slide = 300

    let lab: Lab
    private var rates: Rates
    private(set) var chem: [MTLTexture], gene: [MTLTexture]
    let body: MTLTexture
    private let flow: MTLTexture, specks: Specks
    private let mutation: Float, hue: Float, radius: Float, steps: Int, every: Int
    private var dice: Dice
    private var changes: [Change] = []
    let heave: Float = 0.09

    init(_ lab: Lab) {
        self.lab = lab
        // dread no higher: at 1 the fastest runners join into travelling spirals, which take the slide from the cells in eight minutes.
        rates = Rates(du: lab.number("du", 0.4), dv: lab.number("dv", 0.2), dw: lab.number("dw", 0.4), dt: lab.number("dt", 0.9), rate: lab.number("rate", 0.9),
                      feed: lab.number("feed", 0.024), kill: lab.number("kill", 0.055), waste: lab.number("waste", 0.0006), clear: lab.number("clear", 0.004),
                      harm: lab.number("harm", 1), zeal: lab.number("zeal", 1.1), cost: lab.number("cost", 0.04), strain: lab.number("strain", 0.04),
                      thrift: lab.number("thrift", 0.1), ease: lab.number("ease", 0.005), flee: lab.number("flee", 5.5), girth: lab.number("girth", 0.25),
                      haste: lab.number("haste", 0.08), dread: lab.number("dread", 0.5), season: lab.number("season", 0.25), drift: lab.number("drift", 0.0004), copy0: lab.number("copy0", 0),
                      girth0: lab.number("girth0", 0), flee0: lab.number("flee0", 0), spread: lab.number("spread", 1), stale: lab.number("stale", 0.11),
                      crowd: lab.number("crowd", 0.8), seed: lab.seed)
        // A patch as wide as the spots grow, so that one changes whole and stays one flat colour.
        mutation = lab.number("mutation", 0.3)
        hue = lab.number("hue", 0.05)
        radius = lab.number("radius", 26)
        steps = Int(lab.number("steps", 5))
        every = Int(lab.number("every", 25))
        dice = Dice(lab.seed)
        // Half floats lose the small steps of a slow reaction.
        chem = [lab.texture(.rgba32Float), lab.texture(.rgba32Float)]
        gene = [lab.texture(.rgba32Float), lab.texture(.rgba32Float)]
        body = lab.texture(.rgba16Float)
        flow = lab.texture(.rg16Float)
        specks = Specks(lab, jitter: 0.3)
        lab.now { $0.run("sow", lab.grid, textures: [chem[0], gene[0]], rates) }
    }

    func tick(_ p: Pass, _ n: Int) {
        rates.n = UInt32(truncatingIfNeeded: n)
        for _ in 0..<steps {
            p.run("react", lab.grid, textures: [chem[0], gene[0], chem[1], gene[1]], rates)
            chem.swapAt(0, 1)
            gene.swapAt(0, 1)
        }
        if n % every == 0, mutation > 0 {
            // Colour drifts a shade at a time; now and then a new one appears, so a lineage that has won can still split.
            let shade = dice.unit() < 0.45 ? hue * 12 : hue
            let by = SIMD4(dice.normal() * mutation, dice.normal() * mutation, dice.normal() * shade, dice.normal() * mutation * 2)
            changes.append(Change(born: n, bump: Bump(by: by, at: SIMD2<Int32>(SIMD2(dice.unit(), dice.unit()) * SIMD2<Float>(lab.grid), rounding: .down), r: radius)))
        }
        changes.removeAll { n - $0.born >= DividingCulture.slide }
        let d = Int(radius) * 2 + 1, slide = Float(DividingCulture.slide)
        for c in changes {
            var b = c.bump
            b.by *= (1 - cos(2 * .pi * (Float(n - c.born) + 0.5) / slide)) / slide
            p.run("bump", SIMD2(d, d), textures: [gene[0]], b)
        }
    }

    func show(_ p: Pass, _ n: Int, ticks: Int) {
        p.run("showDividing", lab.grid, textures: [chem[0], gene[0], body, flow], rates, Float(steps), SIMD2(lab.number("slowly", 0.02), lab.number("fast", 0.05)))
        specks.drift(p, body, flow, n, ticks: ticks)
    }
    func scatter(_ p: Pass, _ v: View, ticks: Int, into trail: MTLTexture) { specks.scatter(p, v, into: trail) }

    var living: [MTLResource] { [chem[0], gene[0]] }
    var aside: Data {
        get { (try? PropertyListEncoder().encode(Aside(dice: dice, changes: changes))) ?? Data() }
        set { if let a = try? PropertyListDecoder().decode(Aside.self, from: newValue) { (dice, changes) = (a.dice, a.changes) } }
    }
}

/// A stream of random numbers from one seed.
struct Dice: Codable {
    private var s: UInt64
    init(_ seed: UInt32) { s = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 | 1 }
    private mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
    mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func normal() -> Float { (-2 * log(max(unit(), 1e-7))).squareRoot() * cos(2 * .pi * unit()) }
}
