import CoreGraphics
import Metal
import simd
import StrataCore

typealias Spot = SIMD2<Float>

/// What a part is made of (CraftStuff in Shaders/Battle/Craft.metal).
struct Stuff {
    /// Linear colour in full light, and how it glints.
    var skin: SIMD3<Float>, gloss: Float
    /// How warm it is of itself (0: as cold as the hour), and how much of the piece's heat it takes; how much of its side's colour is in it; how much the coat differs from one to the next.
    var warmth: Float, heat: Float, dye: Float, coat: Float

    init(_ r: Float, _ g: Float, _ b: Float, gloss: Float = 0, warmth: Float = 0, heat: Float = 0, dye: Float = 0, coat: Float = 0) {
        (skin, self.gloss, self.warmth, self.heat, self.dye, self.coat) = (SIMD3(r, g, b), gloss, warmth, heat, dye, coat)
    }
}
enum Made: UInt32, CaseIterable {
    case oak, plank, tarred, canvas, hide, coat, mane, crew, bronze, iron, steel, olive, green, sand, dun, grey, navy, deck, teak, tarmac, rubber, track, glass, cloth, tunic, badge, leather, rope, silver, white, red, soot, hole, haze, engine, barrel, straw, ivory, dark, lamp, sea, paint, flame

    var stuff: Stuff {
        switch self {
        case .oak: return Stuff(0.20, 0.115, 0.055)
        case .plank: return Stuff(0.36, 0.245, 0.135)
        case .tarred: return Stuff(0.050, 0.034, 0.024)
        case .canvas: return Stuff(0.56, 0.50, 0.39)
        case .hide: return Stuff(0.165, 0.145, 0.130, warmth: 0.58)
        case .coat: return Stuff(0.125, 0.060, 0.030, gloss: 0.10, warmth: 0.64, coat: 1)
        case .mane: return Stuff(0.022, 0.014, 0.010, warmth: 0.5)
        case .crew: return Stuff(0.23, 0.16, 0.10, warmth: 0.62)
        case .bronze: return Stuff(0.42, 0.245, 0.075, gloss: 0.9)
        case .iron: return Stuff(0.060, 0.058, 0.060, gloss: 0.5)
        case .steel: return Stuff(0.26, 0.27, 0.29, gloss: 0.9)
        case .olive: return Stuff(0.115, 0.118, 0.058, gloss: 0.10)
        case .green: return Stuff(0.075, 0.105, 0.052, gloss: 0.10)
        case .sand: return Stuff(0.34, 0.265, 0.160, gloss: 0.10)
        case .dun: return Stuff(0.150, 0.115, 0.065, gloss: 0.08)
        case .grey: return Stuff(0.105, 0.115, 0.120, gloss: 0.14)
        case .navy: return Stuff(0.215, 0.235, 0.255, gloss: 0.16)
        case .deck: return Stuff(0.105, 0.112, 0.118)
        case .teak: return Stuff(0.33, 0.235, 0.145)
        case .tarmac: return Stuff(0.060, 0.063, 0.068)
        case .rubber: return Stuff(0.020, 0.020, 0.021, heat: 0.10)
        case .track: return Stuff(0.052, 0.045, 0.038, gloss: 0.12, heat: 0.24)
        case .glass: return Stuff(0.022, 0.032, 0.040, gloss: 3.0)
        case .cloth: return Stuff(0.30, 0.27, 0.23, dye: 0.85)
        case .tunic: return Stuff(0.16, 0.14, 0.11, warmth: 0.46, dye: 0.72)
        case .badge: return Stuff(0.34, 0.33, 0.31, dye: 0.95)
        case .leather: return Stuff(0.115, 0.055, 0.028)
        case .rope: return Stuff(0.27, 0.20, 0.115)
        case .silver: return Stuff(0.46, 0.475, 0.49, gloss: 1.6)
        case .white: return Stuff(0.50, 0.51, 0.51, gloss: 0.3)
        case .red: return Stuff(0.33, 0.030, 0.018)
        case .soot: return Stuff(0.014, 0.012, 0.011)
        case .hole: return Stuff(0.008, 0.008, 0.009)
        case .haze: return Stuff(0.27, 0.29, 0.31, gloss: 0.3)
        case .engine: return Stuff(0.060, 0.058, 0.052, gloss: 0.1, heat: 0.95)
        case .barrel: return Stuff(0.066, 0.068, 0.062, gloss: 0.4, heat: 0.60)
        case .straw: return Stuff(0.42, 0.31, 0.13)
        case .ivory: return Stuff(0.66, 0.60, 0.46, gloss: 0.4, warmth: 0.3)
        case .dark: return Stuff(0.034, 0.036, 0.036)
        case .lamp: return Stuff(0.9, 0.62, 0.25, gloss: 0.5, heat: 0.4)
        case .flame: return Stuff(3.2, 1.7, 0.6, heat: 2.2)
        case .paint: return Stuff(0.3, 0.3, 0.3, gloss: 1.2, coat: 2)
        case .sea: return Stuff(0.75, 0.80, 0.82)
        }
    }
}

/// How a part of a craft moves within it: CraftNode in Craft.metal, which has the arithmetic.
struct Joint {
    enum Kind: UInt32 { case fixed, aim, spin, swing, stride, roll, crawl, recoil, oar, hurl, draw, sway }
    var parent: UInt32 = 0, kind: UInt32 = 0, a: Float = 0, b: Float = 0
    var pivot = Spot(), phase: Float = 0
    /// What becomes of it in a wreck: turned so far, thrown so far, or gone.
    var turn: Float = 0, shift = Spot(), gone: Float = 0
    /// How far out on a throwing arm it hangs, keeping its shape; 0 if it is the arm.
    var hangs: Float = 0
}
struct CraftPart {
    /// Fill; line; the shadow of something that stands on what is there, swept from its foot to its top, or of a beam from one end to the other; a hole
    /// burnt in it; and smoke.
    enum Kind: UInt32 { case fill, line, shade, beam, scar, smoke }
    /// When there is anything of it to be seen.
    enum When: UInt32 { case always, running, resting }
    var node: UInt32, stuff: UInt32, kind: UInt32, mask: UInt32
    /// Its outline's light on the strategist's map, its own, its width in metres (a line's; 0: that of the pen), and its least extent.
    var ink: Float, glow: Float, wide: Float, thick: Float
    var low: Float = 0, high: Float = 0, fine: Float, when: UInt32
    var anchor: Spot, alpha: Float, seed: Float
}
struct CraftPoint { var at: Spot, out: Spot, slope: Spot, across: Float, part: UInt32 }

/// Which optics a part is for.
struct Eyes: OptionSet {
    let rawValue: UInt32
    static let map = Eyes(rawValue: 1), day = Eyes(rawValue: 2), heat = Eyes(rawValue: 4), all: Eyes = [.map, .day, .heat], real: Eyes = [.day, .heat]
}

/// Draws one craft, in metres, bow to the right (+x) and its starboard side down (+y), lowest part first, into the triangles all of its kind are drawn with.
final class Pen {
    private(set) var points: [CraftPoint] = [], parts: [CraftPart] = [], nodes = [Joint()], body: [[UInt32]] = [], ground: [[UInt32]] = []
    /// Where what is drawn next goes: about which point, turned and scaled how, on which joint.
    private var frame = matrix_identity_float3x3, node: UInt32 = 0, outlines: [([Spot], Float)] = [], riding = false
    /// What it covers of the ground, roughly.
    private var hide: [Spot]?

    // Where.

    func place(_ x: Float, _ y: Float, turn: Float = 0, scale: Float = 1, _ draw: () -> Void) {
        let c = cos(turn) * scale, s = sin(turn) * scale
        within(simd_float3x3(SIMD3(c, s, 0), SIMD3(-s, c, 0), SIMD3(x, y, 1)), draw)
    }
    /// The same to both sides of the centre line.
    func both(_ draw: () -> Void) {
        draw()
        within(simd_float3x3(diagonal: SIMD3(1, -1, 1)), draw)
    }
    /// Craft drawn on the deck of another, on which their shadows fall.
    func aboard(_ draw: () -> Void) { riding = true; draw(); riding = false }
    private func within(_ m: simd_float3x3, _ draw: () -> Void) {
        let old = frame
        frame = frame * m
        draw()
        frame = old
    }
    private func put(_ p: Spot) -> Spot { let q = frame * SIMD3(p, 1); return Spot(q.x, q.y) }
    private var size: Float { abs(simd_determinant(frame)).squareRoot() }

    /// What `draw` draws moves so.
    func on(_ kind: Joint.Kind, _ x: Float = 0, _ y: Float = 0, a: Float = 0, b: Float = 0, phase: Float = 0, hangs: Float = 0, wreck: (turn: Float, x: Float, y: Float)? = nil, gone: Bool = false, _ draw: () -> Void) {
        let old = node, hand: Float = simd_determinant(frame) < 0 ? -1 : 1
        var j = Joint(parent: old, kind: kind.rawValue, a: a, b: b, pivot: put([x, y]), phase: phase, gone: gone ? 1 : 0, hangs: hangs * size)
        switch kind {
        case .swing, .oar, .draw, .sway: j.a *= hand
        case .aim: j.phase *= hand
        case .stride: let d = frame * SIMD3(a, b, 0); (j.a, j.b) = (d.x, d.y)
        case .recoil, .crawl: j.a *= size
        default: break
        }
        if let w = wreck { let d = frame * SIMD3(w.x, w.y, 0); (j.turn, j.shift) = (w.turn * hand, Spot(d.x, d.y)) }
        nodes.append(j)
        node = UInt32(nodes.count - 1)
        draw()
        node = old
    }

    // What.

    /// A solid shape. bevel: how far in from its edge it is rounded; tilt: which way and how steeply it falls away; dome: rounded all over, that steep at its rim; tall:
    /// how far it stands above what is under it, on which its shadow falls; stands: how high above the ground it is, which it shades.
    /// What has neither an outline nor light of its own is not on the map, unless it is asked for to hide what is under it.
    func fill(_ outline: [Spot], _ made: Made, ink: Float = 0.5, glow: Float = 0, bevel: Float = 0, tilt: Spot = .zero, dome: Float = 0, tall: Float = 0, stands: Float? = nil, fine: Float? = nil, alpha: Float = 1,
              for eyes: Eyes? = nil, when: CraftPart.When = .always, slopes: [Spot]? = nil) {
        // What rides on another's deck has its engines off.
        guard !(riding && when == .running) else { return }
        let eyes = eyes ?? (ink == 0 && glow == 0 ? .real : .all)
        var o = outline.map(put), lean = slopes?.map(turned)
        if area(o) < 0 { o.reverse(); lean?.reverse() }
        let n = o.count, m = miters(o), thick = 2 * abs(area(o)) / max(girth(o), 1e-4), fall = turned(tilt)
        if let stands { if riding { shade(o, low: stands * size, high: stands * size, into: &body, fine: .infinity) } else { outlines.append((o, stands * size)) } }
        if tall > 0 { shade(o, low: 0, high: tall * size, into: &body, fine: fine ?? .infinity) }
        let p = part(.fill, made, eyes, ink: 0, glow: glow, wide: 0, thick: thick, fine: fine ?? thick * 1.4, alpha: alpha, when: when, anchor: middle(o))
        let round = bevel * size
        func lie(_ i: Int) -> Spot { lean?[i] ?? (dome > 0 ? normals(o, i) * dome : bevel > 0 ? fall + normals(o, i) * 1.1 : fall) }
        let first = UInt32(points.count)
        for i in 0..<n {
            points.append(CraftPoint(at: o[i], out: m[i] * 0.5, slope: lie(i), across: 1, part: p))
            points.append(CraftPoint(at: o[i], out: -m[i] * 0.5, slope: lie(i), across: 0, part: p))
        }
        var index: [UInt32] = []
        func ring(_ a: (Int) -> UInt32, _ b: (Int) -> UInt32) { for i in 0..<n { let j = (i + 1) % n; index += [a(i), a(j), b(i), b(i), a(j), b(j)] } }
        ring({ first + UInt32(2 * $0) }, { first + UInt32(2 * $0 + 1) })
        if dome > 0 {
            // In towards the line along its middle.
            let lo = o.reduce(o[0]) { simd_min($0, $1) }, hi = o.reduce(o[0]) { simd_max($0, $1) }, mid = (lo + hi) / 2, half = (hi - lo) / 2, slack = simd_max(half - min(half.x, half.y), .zero) * 0.9
            var from: (Int) -> UInt32 = { first + UInt32(2 * $0 + 1) }
            for s: Float in [0.86, 0.62, 0.34, 0] {
                let start = UInt32(points.count)
                for i in 0..<n {
                    let spine = mid + simd_clamp(o[i] - mid, -slack, slack)
                    points.append(CraftPoint(at: spine + (o[i] - spine) * s, out: .zero, slope: normals(o, i) * min(s / max(1 - s * s, 0.05).squareRoot() * 0.75, dome) + fall, across: 0, part: p))
                }
                ring(from) { start + UInt32($0) }
                from = { start + UInt32($0) }
            }
        } else if round > 0 {
            let start = UInt32(points.count)
            for i in 0..<n { points.append(CraftPoint(at: o[i] - m[i] * round, out: .zero, slope: fall, across: 0, part: p)) }
            ring({ first + UInt32(2 * $0 + 1) }, { start + UInt32($0) })
            for t in cut(o) { index.append(start + UInt32(t)) }
        } else {
            for t in cut(o) { index.append(first + UInt32(2 * t + 1)) }
        }
        body.append(index)
        if ink > 0 { trace(o, closed: true, .soot, ink: ink, wide: 0, thick: thick, fine: fine ?? thick * 1.4, for: eyes, when: when, alpha: alpha) }
    }
    /// A line: `wide` metres, or as thin as the pen draws.
    func line(_ spots: [Spot], _ made: Made = .dark, ink: Float = 0.4, wide: Float = 0, fine: Float = 0.5, tall: Float = 0, for eyes: Eyes = .all, when: CraftPart.When = .always, alpha: Float = 1, closed: Bool = false) {
        guard !(riding && when == .running) else { return }
        let o = spots.map(put), eyes = ink == 0 ? eyes.subtracting(.map) : eyes
        trace(o, closed: closed, made, ink: ink, wide: wide * size, thick: wide > 0 ? wide * size : 1, fine: fine * size, for: eyes, when: when, alpha: alpha)
    }
    private func trace(_ o: [Spot], closed: Bool, _ made: Made, ink: Float, wide: Float, thick: Float, fine: Float, for eyes: Eyes, when: CraftPart.When, alpha: Float) {
        guard o.count > 1 else { return }
        let p = part(.line, made, eyes, ink: ink, glow: 0, wide: wide, thick: thick, fine: fine, alpha: alpha, when: when, anchor: middle(o)), first = UInt32(points.count), m = closed ? miters(o) : ribs(o)
        for (q, d) in zip(o, m) { for s: Float in [-1, 1] { points.append(CraftPoint(at: q, out: d * s, slope: d * s * (wide > 0 ? 1.6 : 0), across: s, part: p)) } }
        var index: [UInt32] = []
        for i in 0..<(closed ? o.count : o.count - 1) { let a = first + UInt32(2 * i), b = first + UInt32(2 * ((i + 1) % o.count)); index += [a, a + 1, b, b, a + 1, b + 1] }
        body.append(index)
    }
    /// A beam, a barrel, a spar: round, from a to b, so wide at each. aloft: how high each end is, for its shadow on what is under it.
    func bar(_ a: Spot, _ b: Spot, _ w0: Float, _ w1: Float? = nil, _ made: Made, ink: Float = 0.5, glow: Float = 0, aloft: (Float, Float)? = nil, fine: Float? = nil, flat: Bool = false, for eyes: Eyes = .all, when: CraftPart.When = .always, alpha: Float = 1) {
        let d = simd_normalize(b - a), s = Spot(-d.y, d.x), w1 = w1 ?? w0, o = [a - s * w0 / 2, b - s * w1 / 2, b + s * w1 / 2, a + s * w0 / 2]
        if let aloft { beam(o, low: aloft.0, high: aloft.1, into: &body, fine: fine ?? .infinity) }
        // What is thin is one line on the map, not two.
        fill(o, made, ink: 0, glow: glow, fine: 9, alpha: alpha, for: ink == 0 ? eyes.subtracting(.map) : eyes, when: when, slopes: flat ? nil : [-s * 2, -s * 2, s * 2, s * 2])
        guard ink > 0, eyes.contains(.map) else { return }
        if max(w0, w1) > 0.3 { trace(o.map(put), closed: true, made, ink: ink, wide: 0, thick: 1, fine: (fine ?? 9) * size, for: .map, when: when, alpha: alpha) }
        else { trace([a, b].map(put), closed: false, made, ink: ink, wide: 0, thick: 1, fine: (fine ?? 9) * size, for: .map, when: when, alpha: alpha) }
    }
    /// The shadow of a beam on what is drawn already, or on the ground.
    func shadow(_ a: Spot, _ b: Spot, _ wide: Float, from low: Float, to high: Float) {
        guard !riding else { return }
        let d = simd_normalize(b - a), s = Spot(-d.y, d.x) * wide / 2
        beam([a - s, b - s, b + s, a + s], low: low, high: high, onGround: 1, into: &ground, fine: .infinity)
    }
    /// The shadow of something that stands on the ground.
    func shadow(_ outline: [Spot], from low: Float = 0, to high: Float) { if !riding { hide = hide ?? outline.map(put); shade(outline.map(put), low: low * size, high: high * size, onGround: 1, into: &ground, fine: .infinity) } }
    /// The same on what is drawn already.
    func fall(_ outline: [Spot], from low: Float, to high: Float) { shade(outline.map(put), low: low * size, high: high * size, into: &body, fine: .infinity) }

    private func shade(_ outline: [Spot], low: Float, high: Float, onGround fallen: Float = 0, into list: inout [[UInt32]], fine: Float) {
        var o = outline
        if area(o) < 0 { o.reverse() }
        let swept = low != high
        if swept { o = wrapped(o) }
        let n = o.count, p = part(.shade, .soot, .day, ink: 0, glow: fallen, wide: 0, thick: 2 * area(o) / girth(o), fine: fine, alpha: 1, when: .always, anchor: middle(o), low: low, high: high), first = UInt32(points.count)
        // Every corner twice, once for each of its edges: those that face away from the sun go with the top.
        for i in 0..<n { for e in [(i + n - 1) % n, i] {
            let own = edge(o[e], o[(e + 1) % n]), f = e == i ? (i + n - 1) % n : i
            for s: Float in [1, 0] { points.append(CraftPoint(at: o[i], out: edge(o[f], o[(f + 1) % n]), slope: own, across: s, part: p)) }
        } }
        var index: [UInt32] = []
        let k = 2 * n
        for i in 0..<k { let a = first + UInt32(2 * i), b = first + UInt32(2 * ((i + 1) % k)); index += [a, b, a + 1, a + 1, b, b + 1] }
        if swept { for i in 1..<(k - 1) { index += [first + 1, first + UInt32(2 * i + 1), first + UInt32(2 * i + 3)] } }
        else { for t in cut(o) { index.append(first + UInt32(4 * t + 1)) } }
        list.append(index)
    }
    private func beam(_ outline: [Spot], low: Float, high: Float, onGround fallen: Float = 0, into list: inout [[UInt32]], fine: Float) {
        let o = outline.map(put), m = miters(area(o) < 0 ? o.reversed() : o), turned = area(o) < 0
        let p = part(.beam, .soot, .day, ink: 0, glow: fallen, wide: 0, thick: 2 * abs(area(o)) / girth(o), fine: fine, alpha: 1, when: .always, anchor: middle(o), low: low * size, high: high * size), first = UInt32(points.count)
        for i in 0..<4 { let out = m[turned ? 3 - i : i]; for s: Float in [1, 0] { points.append(CraftPoint(at: o[i], out: out * (s - 0.5), slope: [i == 1 || i == 2 ? 1 : 0, 0], across: s, part: p)) } }
        var index: [UInt32] = []
        for i in 0..<4 { let a = first + UInt32(2 * i), b = first + UInt32(2 * ((i + 1) % 4)); index += [a, b, a + 1, a + 1, b, b + 1] }
        index += [1, 3, 5, 1, 5, 7].map { first + $0 }
        list.append(index)
    }

    // Shapes there are many of.

    func disc(_ x: Float, _ y: Float, _ r: Float, _ made: Made, ink: Float = 0.5, glow: Float = 0, bevel: Float = 0, dome: Float = 0, tall: Float = 0, stands: Float? = nil, fine: Float? = nil, alpha: Float = 1, for eyes: Eyes? = nil, when: CraftPart.When = .always) {
        fill(oval(x, y, r, r), made, ink: ink, glow: glow, bevel: bevel, dome: dome, tall: tall, stands: stands, fine: fine, alpha: alpha, for: eyes, when: when)
    }
    func box(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ made: Made, ink: Float = 0.5, glow: Float = 0, bevel: Float = 0, tilt: Spot = .zero, tall: Float = 0, stands: Float? = nil, fine: Float? = nil, alpha: Float = 1, for eyes: Eyes? = nil, when: CraftPart.When = .always) {
        fill([[x0, y0], [x1, y0], [x1, y1], [x0, y1]], made, ink: ink, glow: glow, bevel: bevel, tilt: tilt, tall: tall, stands: stands, fine: fine, alpha: alpha, for: eyes, when: when)
    }
    /// A bright spot on the map in place of something `fine` metres small, until that can be drawn.
    func mark(_ x: Float, _ y: Float, _ r: Float, fine: Float, glow: Float = 0.9) { disc(x, y, r, .badge, ink: 0, glow: glow, fine: -fine, for: .map) }
    /// Lines side by side between two others: planks, slats, treads.
    func hatch(_ count: Int, from a: (Spot, Spot), to b: (Spot, Spot), _ made: Made = .dark, ink: Float = 0, wide: Float = 0, fine: Float, for eyes: Eyes = .day, alpha: Float = 0.5) {
        for i in 0..<count { let t = SIMD2<Float>(repeating: (Float(i) + 0.5) / Float(count)); line([simd_mix(a.0, b.0, t), simd_mix(a.1, b.1, t)], made, ink: ink, wide: wide, fine: fine, for: eyes, alpha: alpha) }
    }

    /// What the finished drawing needs besides: its shadow on the ground, its scars, its smoke, and the scorched earth a wreck lies on.
    func finish(flies: Bool, scars: Bool, smokes: Bool, scorches: Bool) {
        node = 0
        if flies, !outlines.isEmpty {
            let all = loops(outlines.dropFirst().reduce(path(outlines[0].0)) { $0.union(path($1.0)) }), high = outlines.map(\.1).max()!
            for o in all { shade(o, low: high, high: high, onGround: 1, into: &ground, fine: .infinity) }
            hide = all.max { area($0) < area($1) }
        } else { for (o, high) in outlines { shade(o, low: 0, high: high, onGround: 1, into: &ground, fine: .infinity) } }
        guard let main = hide ?? outlines.first?.0 else { return }
        var dice = StrataCore.Dice(UInt32(points.count), 77)
        let lo = main.reduce(main[0]) { simd_min($0, $1) }, hi = main.reduce(main[0]) { simd_max($0, $1) }, inside = path(main), broad = abs(area(main)).squareRoot() / 2
        func ragged(_ c: Spot, _ r: Spot) -> [Spot] { smoothed((0..<13).map { let a = Float($0) / 13 * 2 * .pi; return c + Spot(cos(a), sin(a)) * r * dice.uniform(0.6, 1.25) }, 3) }
        for k in 0..<(scars ? 9 : 0) {
            // Where it has a wound's breadth of itself about it.
            let spots = (0..<40).map { _ in lo + (hi - lo) * Spot(dice.uniform(), dice.uniform()) }.filter { inside.contains(CGPoint(x: Double($0.x), y: Double($0.y))) }
            guard let (c, room) = spots.prefix(4).map({ c in (c, main.indices.map { away(c, main[$0], main[($0 + 1) % main.count]) }.min()!) }).max(by: { $0.1 < $1.1 }) else { continue }
            blot(ragged(c, Spot(repeating: min(broad * dice.uniform(0.12, 0.42), room * 0.8))), .scar, seed: (Float(k) + 0.6) / 11)
        }
        if scorches { blot(ragged((lo + hi) / 2, (hi - lo) * 0.62), .scar, seed: 0.80); body.insert(body.removeLast(), at: 0) }
        if smokes { for i in 0..<18 { blot(oval(0, 0, 1, 1, 14), .smoke, seed: (Float(i) + 0.5) / 18, wide: broad, anchor: lo + (hi - lo) * (0.38 + 0.24 * Spot(dice.uniform(), dice.uniform()))) } }
    }
    /// How far from its middle it goes, with its turrets, yards and wreckage, and how high; an arm that is thrown up as high as it is long.
    var reach: SIMD2<Float> {
        let far = points.reduce(0) { max($0, simd_length($1.at)) }
        return [1.3 * far, parts.reduce(0) { max($0, $1.high) } + (nodes.contains { $0.kind == Joint.Kind.hurl.rawValue } ? far : 0)]
    }
    private func blot(_ o: [Spot], _ kind: CraftPart.Kind, seed: Float, wide: Float = 0, anchor: Spot? = nil) {
        parts.append(CraftPart(node: 0, stuff: Made.soot.rawValue, kind: kind.rawValue, mask: Eyes.all.rawValue, ink: 0, glow: 0, wide: wide, thick: 2 * abs(area(o)) / girth(o), fine: .infinity, when: 0, anchor: anchor ?? middle(o), alpha: 1, seed: seed))
        let first = UInt32(points.count), m = miters(o), n = o.count, p = UInt32(parts.count - 1)
        for i in 0..<n { for s: Float in [1, 0] { points.append(CraftPoint(at: o[i], out: m[i] * (s - 0.5), slope: o[i], across: s, part: p)) } }
        points.append(CraftPoint(at: middle(o), out: .zero, slope: .zero, across: 0, part: p))
        var index: [UInt32] = []
        for i in 0..<n { let a = first + UInt32(2 * i), b = first + UInt32(2 * ((i + 1) % n)); index += [a, b, a + 1, a + 1, b, b + 1, a + 1, b + 1, first + UInt32(2 * n)] }
        body.append(index)
    }

    private func part(_ kind: CraftPart.Kind, _ made: Made, _ eyes: Eyes, ink: Float, glow: Float, wide: Float, thick: Float, fine: Float, alpha: Float, when: CraftPart.When, anchor: Spot, low: Float = 0, high: Float = 0) -> UInt32 {
        parts.append(CraftPart(node: node, stuff: made.rawValue, kind: kind.rawValue, mask: eyes.rawValue, ink: ink, glow: glow, wide: wide, thick: thick, low: low, high: high, fine: fine, when: when.rawValue, anchor: anchor, alpha: alpha,
                               seed: Float((parts.count * 7919) % 997) / 997))
        return UInt32(parts.count - 1)
    }
    private func turned(_ d: Spot) -> Spot { let q = frame * SIMD3(d, 0); return Spot(q.x, q.y) / max(size, 1e-6) }
}

// Outlines.

/// Half an outline, from bow to stern along the starboard side, as x, y, x, y: made whole about the centre line.
func whole(_ h: [Float], smooth: Int = 0) -> [Spot] {
    let half = spots(h), other = half.reversed().filter { abs($0.y) > 1e-4 }.map { Spot($0.x, -$0.y) }
    return smooth > 0 ? smoothed(half + other, smooth) : half + other
}
func spots(_ v: [Float]) -> [Spot] { stride(from: 0, to: v.count - 1, by: 2).map { Spot(v[$0], v[$0 + 1]) } }
func oval(_ x: Float, _ y: Float, _ a: Float, _ b: Float, _ n: Int? = nil) -> [Spot] {
    let n = n ?? min(20 + Int(4 * max(a, b)), 56)
    return (0..<n).map { let t = Float($0) / Float(n) * 2 * .pi; return Spot(x + a * cos(t), y + b * sin(t)) }
}
/// A closed curve through these; a point named twice is a corner.
func smoothed(_ p: [Spot], _ steps: Int, closed: Bool = true) -> [Spot] {
    let n = p.count
    var o: [Spot] = []
    func at(_ i: Int) -> Spot { closed ? p[(i + n) % n] : p[min(max(i, 0), n - 1)] }
    for i in 0..<(closed ? n : n - 1) {
        let (a, b, c, d) = (at(i - 1), at(i), at(i + 1), at(i + 2))
        if simd_distance(b, c) < 1e-5 { continue }
        for k in 0..<steps {
            let t = Float(k) / Float(steps), u = t * t, w = u * t
            let x = b * 2 + (c - a) * t, y = (a * 2 - b * 5 + c * 4 - d) * u, z = (b * 3 - a - c * 3 + d) * w
            o.append((x + y + z) * 0.5)
        }
    }
    if !closed { o.append(p[n - 1]) }
    return o
}
func area(_ o: [Spot]) -> Float { o.indices.reduce(0) { let a = o[$1], b = o[($1 + 1) % o.count]; return $0 + a.x * b.y - a.y * b.x } / 2 }
private func girth(_ o: [Spot]) -> Float { o.indices.reduce(0) { $0 + simd_distance(o[$1], o[($1 + 1) % o.count]) } }
private func away(_ p: Spot, _ a: Spot, _ b: Spot) -> Float { let d = b - a; return simd_distance(p, a + d * simd_clamp(simd_dot(p - a, d) / max(simd_dot(d, d), 1e-9), 0, 1)) }
private func middle(_ o: [Spot]) -> Spot { o.reduce(.zero, +) / Float(o.count) }
private func edge(_ a: Spot, _ b: Spot) -> Spot { let d = b - a, l = simd_length(d); return l > 1e-6 ? Spot(d.y, -d.x) / l : .zero }
private func normals(_ o: [Spot], _ i: Int) -> Spot { let n = o.count, s = edge(o[(i + n - 1) % n], o[i]) + edge(o[i], o[(i + 1) % n]), l = simd_length(s); return l > 1e-4 ? s / l : .zero }
private func corner(_ a: Spot, _ b: Spot) -> Spot { let m = (a + b) / max(1 + simd_dot(a, b), 0.3), l = simd_length(m); return l > 2.2 ? m * 2.2 / l : m }
/// Which way a corner moves as its edges move out by one.
private func miters(_ o: [Spot]) -> [Spot] { let n = o.count; return (0..<n).map { corner(edge(o[($0 + n - 1) % n], o[$0]), edge(o[$0], o[($0 + 1) % n])) } }
private func ribs(_ o: [Spot]) -> [Spot] { let n = o.count; return (0..<n).map { i in let a = i > 0 ? edge(o[i - 1], o[i]) : edge(o[0], o[1]), b = i < n - 1 ? edge(o[i], o[i + 1]) : a; return corner(a, b) } }
/// An outline that runs the way its area is positive, cut into triangles, ear by ear.
private func cut(_ o: [Spot]) -> [Int] {
    var left = Array(o.indices), out: [Int] = []
    func turn(_ a: Spot, _ b: Spot, _ c: Spot) -> Float { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
    while left.count > 3 {
        let n = left.count
        var ear: Int?
        for i in 0..<n {
            let a = o[left[(i + n - 1) % n]], b = o[left[i]], c = o[left[(i + 1) % n]]
            guard turn(a, b, c) > 1e-9 else { continue }
            if left.contains(where: { let p = o[$0]; return p != a && p != b && p != c && turn(a, b, p) >= 0 && turn(b, c, p) >= 0 && turn(c, a, p) >= 0 }) { continue }
            ear = i
            break
        }
        // Nothing but slivers left.
        let i = ear ?? (0..<n).min { abs(turn(o[left[($0 + n - 1) % n]], o[left[$0]], o[left[($0 + 1) % n]])) < abs(turn(o[left[($1 + n - 1) % n]], o[left[$1]], o[left[($1 + 1) % n]])) }!
        out += [left[(i + n - 1) % n], left[i], left[(i + 1) % n]]
        left.remove(at: i)
    }
    return out + left
}
/// A string drawn tight around them.
private func wrapped(_ o: [Spot]) -> [Spot] {
    let p = o.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
    func half(_ p: [Spot]) -> [Spot] {
        var h: [Spot] = []
        for q in p {
            while h.count > 1, let b = h.last, case let a = h[h.count - 2], (b.x - a.x) * (q.y - a.y) - (b.y - a.y) * (q.x - a.x) <= 1e-6 { h.removeLast() }
            h.append(q)
        }
        return h.dropLast()
    }
    return half(p) + half(p.reversed())
}
private func path(_ o: [Spot]) -> CGPath {
    let p = CGMutablePath()
    p.addLines(between: o.map { CGPoint(x: Double($0.x), y: Double($0.y)) })
    p.closeSubpath()
    return p
}
private func loops(_ p: CGPath) -> [[Spot]] {
    var all: [[Spot]] = []
    p.applyWithBlock { e in
        let q = e.pointee
        switch q.type {
        case .moveToPoint: all.append([Spot(Float(q.points[0].x), Float(q.points[0].y))])
        case .addLineToPoint:
            let s = Spot(Float(q.points[0].x), Float(q.points[0].y))
            if let l = all.last?.last, simd_distance(l, s) > 1e-3 { all[all.count - 1].append(s) }
        default: break
        }
    }
    return all.compactMap { l in
        let o = l.count > 1 && simd_distance(l[0], l[l.count - 1]) < 1e-3 ? Array(l.dropLast()) : l
        return o.count > 2 && area(o) > 0.01 ? o : nil
    }
}
