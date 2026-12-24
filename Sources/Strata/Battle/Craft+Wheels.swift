import simd
import StrataCore

// On wheels and tracks.
extension Pen {
    // What they are made up of.

    /// A track from x0 to x1, its links on the move.
    private func track(_ x0: Float, _ x1: Float, _ y: Float, _ w: Float, step: Float = 0.30, ink: Float = 0.7) {
        fill([[x0 + 0.10, y - w / 2], [x1 - 0.10, y - w / 2], [x1, y - w / 2 + 0.06], [x1, y + w / 2 - 0.06], [x1 - 0.10, y + w / 2], [x0 + 0.10, y + w / 2], [x0, y + w / 2 - 0.06], [x0, y - w / 2 + 0.06]], .track, ink: ink, fine: 1.1)
        let n = Int((x1 - x0 - 0.1) / step)
        for i in 0..<n { on(.crawl, x0 + 0.05, y, a: x1 - x0 - 0.1, b: -2) { let x = x0 + 0.05 + step * (Float(i) + 0.5) * (x1 - x0 - 0.1) / (step * Float(n)); line([[x, y - w / 2 + 0.03], [x, y + w / 2 - 0.03]], .iron, ink: 0.35, wide: 0.07, fine: step * 0.75) } }
    }
    private func hatch(_ x: Float, _ y: Float, _ r: Float = 0.27, _ made: Made, ink: Float = 0.45) {
        disc(x, y, r, made, ink: ink, tall: 0.08, fine: r * 1.7)
        bar([x - r * 0.95, y - 0.09], [x - r * 0.95, y + 0.09], 0.07, nil, .iron, ink: 0, fine: 0.1)
        line([[x - 0.07, y], [x + 0.12, y]], .dark, ink: 0, wide: 0.03, fine: 0.08)
    }
    /// Louvres over an engine.
    private func grille(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ n: Int, along: Bool = false, ink: Float = 0.35) {
        box(x0, x1, y0, y1, .engine, ink: ink, fine: min(x1 - x0, y1 - y0) * 1.3)
        if along { hatch(n, from: ([x0, y0], [x1, y0]), to: ([x0, y1], [x1, y1]), .olive, ink: 0.22, wide: 0.05, fine: 0.16, for: .all, alpha: 0.9) }
        else { hatch(n, from: ([x0, y0], [x0, y1]), to: ([x1, y0], [x1, y1]), .olive, ink: 0.22, wide: 0.05, fine: 0.16, for: .all, alpha: 0.9) }
    }
    /// A gun from its mantlet on: sleeve, barrel, and a brake at the muzzle if it has one.
    private func gun(_ x: Float, _ long: Float, _ w: Float, brake: Bool = false, extractor: Float? = nil, y: Float = 0, high: Float = 0.8) {
        on(.recoil, a: 0.35) {
            shadow([x, y], [x + long, y], w, from: high + 1.1, to: high + 1.1)
            bar([x - 0.2, y], [x + long * 0.35, y], w * 1.35, w * 1.25, .barrel, ink: 0.9, aloft: (high * 0.4, high * 0.5), fine: 0.9)
            bar([x + long * 0.35, y], [x + long, y], w * 1.05, w * 0.9, .barrel, ink: 1.25, aloft: (high * 0.5, high * 0.5), fine: 9)
            if let e = extractor { bar([x + long * e, y], [x + long * e + 0.55, y], w * 1.6, nil, .barrel, ink: 0.7, fine: 0.45) }
            if brake { bar([x + long - 0.42, y], [x + long, y], w * 1.9, nil, .barrel, ink: 1.4, fine: 0.5); line([[x + long - 0.2, y - w * 0.9], [x + long - 0.2, y + w * 0.9]], .hole, ink: 0, wide: 0.09, fine: 0.15) }
            line([[x + long, y - w * 0.4], [x + long, y + w * 0.4]], .hole, ink: 2.2, wide: 0.05, fine: 0.7)
        }
    }
    private func machineGun(_ x: Float, _ y: Float, long: Float = 0.9, turn: Float = 0) {
        place(x, y, turn: turn) { bar([-0.35, 0], [0.12, 0], 0.13, nil, .iron, ink: 0.4, aloft: (0.3, 0.3), fine: 0.3); bar([0.1, 0], [long, 0], 0.055, nil, .barrel, ink: 0.8, aloft: (0.3, 0.3), fine: 0.6) }
    }
    /// Its house's pennant on an aerial.
    private func pennant(_ x: Float, _ y: Float, _ size: Float = 1) {
        on(.sway, x, y, a: 0.18, gone: true) { fill([[x, y - 0.03], [x - 0.95 * size, y - 0.24 * size], [x - 0.95 * size, y + 0.10 * size]], .badge, ink: 0, glow: 1.5, tall: 0.5, fine: 0.55) }
        disc(x, y, 0.05, .iron, ink: 0, fine: 0.1)
    }
    /// Patches of a second colour, no two tanks' alike but the same on all of one kind.
    private func camouflage(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ made: [Made], _ n: Int, seed: UInt32) {
        var dice = StrataCore.Dice(seed, 3)
        for i in 0..<n {
            let a = dice.uniform(0.18, 0.42) * (y1 - y0), b = dice.uniform(0.14, 0.26) * (y1 - y0), lean = dice.uniform(-0.8, 0.8), c = Spot(dice.uniform(x0 + a, max(x1 - a, x0 + a)), dice.uniform(y0 + a * 0.8, max(y1 - a * 0.8, y0 + a * 0.8)))
            let o = (0..<7).map { k -> Spot in let t = Float(k) / 7 * 2 * .pi, d = dice.uniform(0.65, 1.15), p = Spot(cos(t) * a * d, sin(t) * b * d); return c + Spot(cos(lean) * p.x - sin(lean) * p.y, sin(lean) * p.x + cos(lean) * p.y) }
            fill(smoothed(o, 3).map { simd_clamp($0, Spot(x0, y0), Spot(x1, y1)) }, made[i % made.count], fine: 0.7, alpha: 0.85, for: .day)
        }
    }
    private func rivets(_ a: Spot, _ b: Spot, every d: Float = 0.24) {
        let n = max(Int(simd_distance(a, b) / d), 1)
        for i in 0...n { let p = simd_mix(a, b, Spot(repeating: Float(i) / Float(n))); fill(oval(p.x, p.y, 0.035, 0.035, 6), .steel, ink: 0, fine: 0.045, alpha: 0.7, for: .day) }
    }
    private func box(_ x: Float, _ y: Float, _ a: Float, _ b: Float, _ made: Made, tall: Float = 0.25, ink: Float = 0.3) { box(x - a / 2, x + a / 2, y - b / 2, y + b / 2, made, ink: ink, bevel: min(a, b) * 0.12, tall: tall, fine: min(a, b) * 1.2) }
    private func lamps(_ x: Float, _ y: Float, _ r: Float = 0.09) { both { disc(x, y, r, .lamp, ink: 0, glow: 1.6, fine: r * 3) } }
    private func tyre(_ x: Float, _ y: Float, _ r: Float = 0.48, _ w: Float = 0.30) {
        fill([[x - r, y - w / 2 + 0.05], [x - r + 0.06, y - w / 2], [x + r - 0.06, y - w / 2], [x + r, y - w / 2 + 0.05], [x + r, y + w / 2 - 0.05], [x + r - 0.06, y + w / 2], [x - r + 0.06, y + w / 2], [x - r, y + w / 2 - 0.05]], .rubber, ink: 0.55, fine: 0.7)
        for i in 0..<5 { on(.crawl, x - r, y, a: 2 * r, b: 1) { let k = x - r + 2 * r * (Float(i) + 0.5) / 5; line([[k, y - w / 2 + 0.03], [k, y + w / 2 - 0.03]], .grey, ink: 0.25, wide: 0.03, fine: 0.16, alpha: 0.6) } }
    }

    // They themselves.

    func rhomboid() {
        shadow(whole([3.95, 0, 3.95, 1.45, -3.95, 1.45, -3.95, 0].map { $0 }), to: 2.3)
        both { shadow([[-0.7, 1.4], [1.35, 1.4], [1.0, 2.1], [-0.5, 2.1]], from: 0.8, to: 1.7) }
        both {
            // A sponson on each flank, with its gun.
            on(.aim, 0.9, 1.85, a: 0.7) { gun(0.95, 1.35, 0.15, y: 1.85, high: 0.3); disc(0.9, 1.85, 0.27, .dun, ink: 0.7, dome: 1.2, fine: 0.5) }
            fill([[-0.75, 1.42], [1.15, 1.42], [0.92, 2.04], [-0.35, 2.08]], .dun, ink: 0.9, bevel: 0.06, tilt: [0, 0.15], fine: 9)
            rivets([-0.6, 1.52], [1.02, 1.52]); rivets([-0.32, 1.98], [0.86, 1.95])
        }
        box(-3.35, 2.5, -1.0, 1.0, .dun, ink: 0.55, fine: 1.4)
        fill([[2.5, -1.0], [3.35, -0.95], [3.35, 0.95], [2.5, 1.0]], .dun, ink: 0.5, tilt: [0.9, 0], fine: 1.2)
        // Over the top of each side frame the whole track goes by.
        both { track(-3.98, 3.98, 1.24, 0.54, step: 0.36, ink: 1.0) }
        for x: Float in [-2.4, -1.2, 0.1, 1.2] { rivets([x, -0.92], [x, 0.92]); line([[x, -0.95], [x, 0.95]], ink: 0.25, fine: 0.8) }
        both { rivets([-3.25, 0.9], [2.4, 0.9]) }
        camouflage(-3.2, 2.3, -0.95, 0.95, [.olive, .leather], 7, seed: 4)
        // The cab, with its slits; the exhaust along the roof; the beam it carries to climb out of a ditch.
        box(1.25, 2.6, -0.82, 0.82, .dun, ink: 0.9, bevel: 0.05, tall: 0.55, fine: 1.6)
        for y: Float in [-0.4, 0.4] { box(2.52, y, 0.12, 0.36, .hole, tall: 0, ink: 0.4); hatch(1.75, y, 0.22, .dun) }
        box(-0.35, 0.65, -0.45, 0.45, .dun, ink: 0.45, bevel: 0.04, tall: 0.25, fine: 0.9)
        bar([-3.3, 0.35], [-0.2, 0.35], 0.16, nil, .engine, ink: 0.7, aloft: (0.2, 0.2), fine: 0.8)
        bar([-1.6, 0.35], [-0.7, 0.35], 0.30, nil, .engine, ink: 0.6, aloft: (0.2, 0.2), fine: 0.6)
        grille(-2.6, -1.7, -0.7, 0.05, 6)
        bar([-2.95, -1.42], [-2.95, 1.42], 0.30, nil, .oak, ink: 0.75, aloft: (0.3, 0.3))
        box(2.75, 3.25, -0.5, 0.5, .badge, ink: 0, glow: 0.9, fine: 0.6)
    }

    func lightTank() {
        shadow([[-2.45, -1.08], [2.35, -1.08], [2.35, 1.08], [-2.45, 1.08]], to: 1.5)
        both { track(-2.45, 2.35, 0.92, 0.32) }
        fill(whole([2.2, 0.62, 1.1, 0.76, -2.2, 0.76, -2.4, 0.62]), .olive, ink: 0.9, fine: 9)
        fill(whole([2.2, 0.62, 1.1, 0.76]), .olive, ink: 0.4, tilt: [1.0, 0], fine: 1.0)
        both { fill([[2.36, 0.78], [2.1, 1.10], [-2.2, 1.10], [-2.4, 0.78]], .olive, ink: 0.35, bevel: 0.05, fine: 0.7) }
        lamps(2.12, 0.86)
        hatch(1.35, 0.32, 0.24, .olive)
        grille(-2.05, -1.0, -0.58, 0.58, 7)
        both { bar([-2.35, 0.45], [-1.8, 0.45], 0.13, nil, .engine, ink: 0.35, fine: 0.35) }
        box(-1.2, 0.95, 0.9, 0.22, .dun); box(0.4, -0.95, 0.7, 0.2, .oak)
        on(.aim, -0.05, 0, wreck: (0.35, 0.1, 0.2)) {
            gun(0.6, 1.35, 0.10, y: 0.05)
            fill(whole([0.72, 0.30, 0.45, 0.58, -0.15, 0.68, -0.72, 0.52, -0.86, 0.30], smooth: 2), .olive, ink: 1.0, bevel: 0.10, tall: 0.6, fine: 9)
            box(0.56, 0.05, 0.28, 0.42, .olive, tall: 0.1)
            hatch(-0.28, -0.22, 0.27, .olive)
            line([[-0.72, 0.50], [-0.86, 0.28], [-0.86, -0.28], [-0.72, -0.50]], .badge, ink: 1.1, wide: 0.11, fine: 0.8)
            on(.fixed, gone: true) { fill(oval(-0.28, -0.22, 0.16, 0.2, 12), .tunic, glow: 1.0, dome: 1.5, tall: 0.3, fine: 0.4); disc(-0.25, -0.22, 0.12, .leather, ink: 0, glow: 1.6, dome: 2, fine: 0.24) }
            pennant(-0.62, 0.36, 0.8)
        }
    }

    func mediumTank() {
        shadow([[-3.0, -1.42], [2.9, -1.42], [2.9, 1.42], [-3.0, 1.42]], to: 1.8)
        both { track(-3.0, 2.95, 1.19, 0.46) }
        // The plates of the hull: roof, glacis, flanks, tail.
        fill(whole([2.75, 0.92, 1.55, 0.98, -2.55, 0.98, -3.05, 0.88]), .olive, ink: 0.95, fine: 9)
        fill(whole([2.75, 0.92, 1.55, 0.98]), .olive, ink: 0.45, tilt: [1.3, 0], fine: 1.0)
        fill(whole([-2.5, 0.98, -3.05, 0.88]), .olive, ink: 0.3, tilt: [-1.3, 0], fine: 0.8)
        both {
            fill([[1.55, 0.86], [1.55, 1.22], [-2.7, 1.22], [-2.7, 0.86]], .olive, ink: 0.35, tilt: [0, 0.8], fine: 0.6)
            fill([[2.98, 0.94], [2.7, 1.44], [1.7, 1.44], [1.5, 1.22], [1.5, 0.94]], .olive, ink: 0.4, bevel: 0.04, fine: 0.7)
        }
        lamps(2.72, 1.08)
        hatch(1.28, 0.48, 0.26, .olive); hatch(1.28, -0.48, 0.26, .olive)
        // A machine gun in the bow, spare links on the glacis, a cable along the side.
        disc(2.05, 0.45, 0.15, .olive, ink: 0.3, dome: 1.5, fine: 0.3); bar([2.05, 0.45], [2.6, 0.45], 0.05, nil, .barrel, ink: 0.5, fine: 0.4)
        for i in 0..<4 { box(2.2, -0.75 + 0.22 * Float(i), 0.34, 0.18, .track, tall: 0.05, ink: 0.15) }
        line([[1.3, -1.12], [0.2, -1.17], [-1.4, -1.12], [-2.4, -1.15]], .iron, ink: 0, wide: 0.045, fine: 0.12)
        grille(-2.45, -1.35, -0.78, -0.10, 7); grille(-2.45, -1.35, 0.10, 0.78, 7)
        both { bar([-2.75, 0.62], [-3.12, 0.62], 0.17, nil, .engine, ink: 0.6, fine: 0.4) }
        both { bar([-1.9, 1.08], [-2.75, 1.08], 0.36, nil, .dun, ink: 0.4, aloft: (0.2, 0.2), fine: 0.55) }
        box(-0.6, 1.12, 0.95, 0.30, .dun); box(0.7, 1.12, 0.6, 0.24, .oak)
        on(.aim, 0.35, 0, wreck: (0.5, 0.2, 0.35)) {
            gun(1.35, 2.75, 0.17)
            fill(whole([1.45, 0.34, 1.12, 0.66, 0.35, 0.92, -0.62, 0.84, -1.10, 0.52, -1.18, 0.30], smooth: 2), .olive, ink: 1.05, bevel: 0.17, tall: 0.75, fine: 9)
            fill(whole([1.62, 0.20, 1.55, 0.36, 1.25, 0.42, 1.25, 0.42], smooth: 2), .olive, ink: 0.6, dome: 1.2, tall: 0.1, fine: 0.8)
            hatch(-0.12, -0.40, 0.29, .olive); hatch(0.05, 0.42, 0.24, .olive)
            box(-0.75, 0, 0.42, 0.62, .dun, tall: 0.2); disc(0.62, 0.38, 0.09, .dark, ink: 0.3, fine: 0.2)
            line([[-0.45, 0.84], [-0.92, 0.66], [-1.13, 0.40], [-1.13, -0.40], [-0.92, -0.66], [-0.45, -0.84]], .badge, ink: 1.2, wide: 0.13, fine: 0.9)
            on(.fixed, gone: true) { fill(oval(-0.12, -0.40, 0.17, 0.22, 12), .tunic, glow: 1.0, dome: 1.5, tall: 0.3, fine: 0.4); disc(-0.09, -0.40, 0.12, .leather, ink: 0, glow: 1.6, dome: 2, fine: 0.24) }
            machineGun(0.25, 0.05, turn: 0.15)
            pennant(-0.85, 0.5)
        }
    }

    func heavyTank() {
        shadow([[-3.2, -1.78], [3.1, -1.78], [3.1, 1.78], [-3.2, 1.78]], to: 2.0)
        both { track(-3.2, 3.1, 1.42, 0.70, step: 0.28, ink: 0.9) }
        fill(whole([2.92, 1.02, 2.92, 1.02, -3.12, 1.02, -3.12, 1.02]), .dun, ink: 1.0, fine: 9)
        fill(whole([2.92, 1.02, 2.92, 1.02, 2.15, 1.02, 2.15, 1.02]), .dun, ink: 0.4, tilt: [1.0, 0], fine: 1.0)
        both { box(-2.95, 2.15, 0.94, 1.42, .dun, ink: 0.4, bevel: 0.03, fine: 0.8); fill([[3.16, 1.06], [3.16, 1.74], [2.15, 1.74], [2.15, 1.06]], .dun, ink: 0.4, bevel: 0.04, fine: 0.8); box(-0.4, 1.60, 4.4, 0.28, .dun, tall: 0.1, ink: 0.25) }
        camouflage(-1.0, 2.0, -1.3, 1.3, [.olive, .leather], 5, seed: 11)
        // Two fans under round gratings, and the intakes beside them.
        both { grille(-2.75, -1.55, 0.62, 0.98, 8); disc(-2.25, 0.36, 0.27, .engine, ink: 0.5, fine: 0.6); on(.spin, -2.25, 0.36, a: 1.5) { for k in 0..<4 { let t = Float(k) * .pi / 2; line([[-2.25, 0.36], [-2.25 + 0.24 * cos(t), 0.36 + 0.24 * sin(t)]], .olive, ink: 0.25, wide: 0.05, fine: 0.2) } } }
        box(-2.6, -1.7, -0.07, 0.07, .dun, ink: 0, fine: 0.2)
        both { bar([-3.05, 0.45], [-3.38, 0.45], 0.26, nil, .engine, ink: 0.7, fine: 0.5) }
        hatch(1.55, 0.52, 0.27, .dun); hatch(1.55, -0.52, 0.27, .dun)
        disc(2.55, 0.5, 0.17, .dun, ink: 0.3, dome: 1.5, fine: 0.3); bar([2.55, 0.5], [3.2, 0.5], 0.055, nil, .barrel, ink: 0.5, fine: 0.4)
        lamps(2.85, 1.42)
        line([[1.9, 1.12], [0.0, 1.16], [-1.5, 1.10]], .iron, ink: 0, wide: 0.05, fine: 0.12)
        on(.aim, -0.05, 0, wreck: (-0.45, -0.2, 0.3)) {
            gun(1.45, 3.85, 0.20, brake: true, high: 1)
            fill(whole([1.30, 0.86, 1.30, 0.86, 0.35, 1.04, -0.75, 1.02, -1.35, 0.72, -1.52, 0.35], smooth: 2), .dun, ink: 1.1, bevel: 0.07, tall: 0.85, fine: 9)
            camouflage(-1.1, 1.0, -0.75, 0.75, [.olive, .leather], 3, seed: 14)
            box(1.42, 0, 0.36, 1.55, .dun, tall: 0.15, ink: 0.7)
            fill(whole([-1.50, 0.62, -1.50, 0.62, -1.98, 0.55, -1.98, 0.55]), .dun, ink: 0.6, bevel: 0.04, fine: 0.8)
            disc(-0.45, -0.55, 0.36, .dun, ink: 0.7, bevel: 0.08, tall: 0.25)
            hatch(-0.45, -0.55, 0.25, .dun, ink: 0.4); hatch(0.05, 0.58, 0.25, .dun)
            both { for i in 0..<3 { bar([0.72 + 0.14 * Float(i), 1.0], [0.92 + 0.14 * Float(i), 1.22], 0.10, nil, .iron, ink: 0.3, fine: 0.25) } }
            line([[-0.3, 1.02], [-0.85, 0.98]], .track, ink: 0, wide: 0.16, fine: 0.2)
            line([[-1.98, -0.55], [-1.98, 0.55]], .badge, ink: 1.4, wide: 0.13, fine: 0.9)
            on(.fixed, gone: true) { fill(oval(-0.45, -0.55, 0.17, 0.22, 12), .tunic, glow: 1.0, dome: 1.5, tall: 0.3, fine: 0.4); disc(-0.42, -0.55, 0.12, .dark, ink: 0, glow: 1.6, dome: 2, fine: 0.24) }
            pennant(-1.3, 0.6)
        }
    }

    func halftrack() {
        shadow([[-3.05, -1.02], [2.0, -1.02], [2.9, -0.55], [2.9, 0.55], [2.0, 1.02], [-3.05, 1.02]], to: 1.7)
        both { track(-2.75, -0.35, 0.90, 0.34, step: 0.24); on(.aim, 2.05, 0.86, a: 0.35) { tyre(2.05, 0.86, 0.44, 0.24) } }
        both { fill(smoothed([[2.72, 0.62], [2.62, 1.02], [2.62, 1.02], [1.35, 1.04], [1.1, 0.80], [1.1, 0.62]], 2), .olive, ink: 0.55, bevel: 0.06, fine: 0.9) }
        bar([3.0, -0.75], [3.0, 0.75], 0.20, nil, .iron, ink: 0.7, fine: 0.8)
        // The bonnet over its engine; the crew's plates; the open box and those who ride in it.
        fill([[2.85, -0.46], [2.85, 0.46], [1.05, 0.62], [1.05, -0.62]], .olive, ink: 0.85, bevel: 0.07, fine: 1.3)
        box(1.25, 2.5, -0.30, 0.30, .engine, ink: 0, fine: 0.4, alpha: 0.7, for: .heat)
        both { hatch(5, from: ([1.4, 0.38], [1.4, 0.52]), to: ([2.5, 0.33], [2.5, 0.43]), .dark, wide: 0.05, fine: 0.14) }
        line([[2.85, 0], [1.05, 0]], .dark, ink: 0.25, wide: 0.03, fine: 0.3)
        lamps(2.72, 0.76)
        fill(whole([1.12, 0.92, 1.12, 0.92, 0.65, 0.98, -2.95, 0.98, -3.05, 0.90]), .olive, ink: 1.0, fine: 9)
        fill(whole([0.98, 0.80, 0.98, 0.80, 0.6, 0.85, -2.85, 0.85, -2.85, 0.85]), .dark, ink: 0.45, fine: 1.4)
        box(0.98, 1.10, -0.80, 0.80, .glass, ink: 0.3, fine: 0.3)
        both { box(-2.75, 0.0, 0.50, 0.82, .plank, ink: 0.25, fine: 0.5) }
        man(0.45, -0.42, .tunic, helmet: .olive); man(0.45, 0.42, .tunic, helmet: .olive)
        for i in 0..<4 { both { man(-0.45 - 0.62 * Float(i), 0.56, turn: -.pi / 2, .tunic, helmet: .olive) } }
        on(.aim, 0.1, 0) { disc(0.1, 0, 0.22, .iron, ink: 0.4, fine: 0.4); machineGun(0.2, 0, long: 1.1); man(-0.25, 0, .tunic, helmet: .olive) }
        both { line([[-1.2, 0.98], [-2.2, 0.98]], .badge, ink: 1.0, wide: 0.10, fine: 0.6) }
        pennant(-2.9, 0.75, 0.8)
    }

    func truck() {
        shadow([[-3.45, -1.15], [3.3, -1.0], [3.3, 1.0], [-3.45, 1.15]], to: 2.5)
        both { on(.aim, 2.35, 0.92, a: 0.35) { tyre(2.35, 0.92) }; tyre(-1.2, 0.94, 0.48, 0.42); tyre(-2.45, 0.94, 0.48, 0.42) }
        both { fill(smoothed([[2.95, 0.58], [2.90, 1.08], [2.90, 1.08], [1.75, 1.10], [1.55, 0.80], [1.55, 0.58]], 2), .olive, ink: 0.55, bevel: 0.06, fine: 0.9) }
        fill([[3.32, -0.50], [3.32, 0.50], [1.75, 0.66], [1.75, -0.66]], .olive, ink: 0.85, bevel: 0.08, fine: 1.4)
        box(1.9, 3.1, -0.32, 0.32, .engine, ink: 0, fine: 0.4, alpha: 0.75, for: .heat)
        both { hatch(5, from: ([1.95, 0.44], [1.95, 0.58]), to: ([3.05, 0.36], [3.05, 0.48]), .dark, wide: 0.05, fine: 0.14) }
        line([[3.32, 0], [1.75, 0]], .dark, ink: 0.25, wide: 0.03, fine: 0.3)
        lamps(3.12, 0.76)
        fill([[1.82, -0.82], [1.82, 0.82], [1.62, 0.90], [1.62, -0.90]], .glass, ink: 0.5, tilt: [1.5, 0], fine: 0.7)
        box(0.72, 1.66, -0.96, 0.96, .olive, ink: 0.8, bevel: 0.10, tall: 0.4, fine: 1.4)
        disc(1.1, 0.35, 0.28, .dark, ink: 0.3, fine: 0.5)
        // The tilt over the back.
        box(-3.4, 0.6, -1.12, 1.12, .oak, ink: 0.9, fine: 9)
        let hoops: [Float] = [-3.36, -2.56, -1.76, -0.96, -0.16, 0.56]
        for (a, b) in zip(hoops, hoops.dropFirst()) { for s: Float in [-1, 1] { fill([[a, 0], [b, 0], [b, 1.10 * s], [a, 1.10 * s]], .olive, fine: 9, slopes: [[0, 0], [0, 0], [0, 1.3 * s], [0, 1.3 * s]]) } }
        for h in hoops { line([[h, -1.10], [h, 1.10]], .dun, ink: 0.45, wide: 0.05, fine: 0.7) }
        box(-3.36, -3.10, -1.08, 1.08, .badge, ink: 0, glow: 0.8, fine: 0.4)
    }

    func howitzer() {
        // Trails spread, spades dug in, a shield between two wheels, and a long piece over it with its cradle.
        both {
            shadow([-0.2, 0.3], [-3.6, 1.15], 0.24, from: 0.5, to: 0.2)
            on(.fixed, 0, 0.3, wreck: (0.12, 0, 0.1)) {
                bar([-0.1, 0.28], [-3.55, 1.10], 0.26, 0.20, .olive, ink: 0.9)
                fill([[-3.42, 0.80], [-3.42, 1.36], [-3.78, 1.42], [-3.78, 0.86]], .iron, ink: 0.6, bevel: 0.05, tall: 0.1, fine: 0.7)
            }
        }
        shadow([[-0.35, -1.18], [0.5, -1.18], [0.5, 1.18], [-0.35, 1.18]], to: 1.5)
        bar([0.08, -0.9], [0.08, 0.9], 0.20, nil, .iron, ink: 0.4)
        both { tyre(0.08, 0.98, 0.56, 0.30) }
        on(.aim, 0.1, 0, a: 0.45, wreck: (0.3, 0, 0)) {
            box(-1.35, 0.4, -0.27, 0.27, .olive, ink: 0.6, bevel: 0.04, tall: 0.5, fine: 0.8)
            gun(0.45, 2.95, 0.21, brake: true, high: 0.7)
            on(.recoil, a: 0.5) { box(-1.55, -0.85, -0.22, 0.22, .barrel, ink: 0.8, bevel: 0.05, tall: 0.3, fine: 0.7) }
            both { bar([-0.6, 0.18], [1.7, 0.12], 0.12, nil, .steel, ink: 0.3, fine: 0.4) }
            both { fill([[0.42, 0.20], [0.56, 0.20], [0.30, 1.05], [0.16, 1.05]], .olive, ink: 0.9, tilt: [1.2, 0], tall: 0.5, fine: 0.9) }
            line([[0.36, 0.55], [0.23, 1.0]], .badge, ink: 0.9, wide: 0.08, fine: 0.5)
        }
        man(-1.5, -0.75, turn: 0.5, .tunic, helmet: .olive); man(-1.75, 0.45, turn: -0.3, .tunic, helmet: .olive); man(-2.6, -0.2, .tunic, helmet: .olive); man(-0.7, 1.45, turn: -0.9, .tunic, helmet: .olive)
        for i in 0..<4 { bar([-2.9 + 0.17 * Float(i), 1.55], [-2.9 + 0.17 * Float(i), 2.0], 0.11, 0.05, .bronze, ink: 0.3, fine: 0.3) }
    }

    func flak() {
        // Four arms on jacks; the gun and its men turn on the middle.
        shadow([-2.9, 0], [2.9, 0], 0.3, from: 0.2, to: 0.2)
        bar([-2.85, 0], [2.85, 0], 0.34, nil, .grey, ink: 0.8); bar([0, -1.95], [0, 1.95], 0.26, nil, .grey, ink: 0.7)
        for (x, y): (Float, Float) in [(-2.8, 0), (2.8, 0), (0, 1.9), (0, -1.9)] { disc(x, y, 0.26, .iron, ink: 0.7, dome: 0.5, tall: 0.1, fine: 0.6) }
        disc(0, 0, 0.85, .grey, ink: 0.6, tall: 0.2, stands: 0.8, fine: 1.4)
        on(.aim, 0, 0, wreck: (0.6, 0, 0)) {
            shadow([-0.2, 0], [2.5, 0], 0.2, from: 1.4, to: 3.4)
            box(-0.75, 0.45, -0.50, 0.50, .grey, ink: 0.7, bevel: 0.05, tall: 0.6, fine: 0.9)
            both { fill([[0.62, 0.16], [0.76, 0.16], [0.50, 1.02], [0.36, 1.02]], .grey, ink: 0.85, tilt: [1.0, 0], tall: 0.6, fine: 0.8); disc(-0.35, 0.72, 0.17, .leather, ink: 0.3, fine: 0.3) }
            on(.recoil, a: 0.4) { box(-1.05, -0.3, -0.18, 0.18, .barrel, ink: 0.8, bevel: 0.04, tall: 0.3, fine: 0.6) }
            gun(0.4, 2.7, 0.17, brake: true, high: 1.2)
            bar([-0.4, 0.0], [1.4, 0], 0.13, nil, .steel, ink: 0, fine: 0.3)
            man(-0.40, 0.74, .tunic, helmet: .iron); man(-0.40, -0.74, .tunic, helmet: .iron); man(-1.35, 0.22, turn: -0.2, .tunic, helmet: .iron)
            line([[0.44, 0.98], [0.52, 0.55]], .badge, ink: 0.9, wide: 0.08, fine: 0.5)
        }
        man(-1.75, -0.9, turn: 0.7, .tunic, helmet: .iron)
        for i in 0..<5 { bar([-1.9 + 0.16 * Float(i), 1.15], [-1.9 + 0.16 * Float(i), 1.75], 0.11, 0.05, .bronze, ink: 0.3, fine: 0.3) }
    }

    /// A tank of our time. In the drone age it goes about under a roof of bars.
    func battleTank(caged: Bool) {
        shadow([[-3.4, -1.82], [3.3, -1.82], [3.3, 1.82], [-3.4, 1.82]], to: 1.6)
        both { track(-3.42, 3.42, 1.48, 0.62) }
        fill(whole([3.42, 0.95, 2.1, 1.12, -3.35, 1.12, -3.35, 1.12]), .green, ink: 1.0, fine: 9)
        fill(whole([3.42, 0.95, 2.1, 1.12]), .green, ink: 0.45, tilt: [0.7, 0], fine: 1.0)
        // Skirts over the tracks, in panels.
        both {
            fill([[3.3, 1.14], [3.45, 1.50], [3.3, 1.84], [-2.4, 1.84], [-2.4, 1.14]], .green, ink: 0.7, bevel: 0.05, fine: 1.2)
            for i in 0..<5 { let x = -1.35 + 0.95 * Float(i); line([[x, 1.45], [x, 1.84]], ink: 0.3, fine: 0.7) }
            box(-2.95, 1.52, 0.72, 0.42, .green, tall: 0.1)
        }
        camouflage(-3.2, 3.0, -1.75, 1.75, [.dark, .dun], 9, seed: 23)
        hatch(2.35, 0, 0.30, .green); for y: Float in [-0.30, 0, 0.30] { box(2.72, y, 0.10, 0.20, .glass, tall: 0, ink: 0) }
        lamps(3.2, 1.05)
        for y: Float in [-0.72, 0.72] { box(2.9, y, 0.22, 0.34, .iron, tall: 0.1) }
        grille(-3.1, -1.75, -0.95, -0.08, 8); grille(-3.1, -1.75, 0.08, 0.95, 8)
        both { box(-3.40, -3.18, 0.35, 0.92, .engine, ink: 0.5, fine: 0.4) }
        on(.aim, -0.25, 0, wreck: (0.4, -0.3, 0.5)) {
            gun(1.85, 3.75, 0.19, extractor: 0.52, high: 0.8)
            // Wedge cheeks, a flat roof, a bustle with its rack behind.
            fill(whole([2.15, 0.28, 1.55, 1.02, -0.6, 1.36, -1.65, 1.26, -1.65, 1.26]), .green, ink: 1.1, tilt: [0.15, 0], tall: 0.7, fine: 9)
            fill(whole([1.72, 0.26, 1.35, 0.72, -0.6, 1.02, -1.5, 1.00, -1.5, 1.00]), .green, ink: 0.4, fine: 1.4)
            both { fill([[2.15, 0.28], [1.55, 1.02], [1.35, 0.72], [1.72, 0.26]], .green, ink: 0.3, tilt: [0.9, 0.7], fine: 0.9) }
            camouflage(-1.4, 1.2, -0.9, 0.9, [.dark, .dun], 4, seed: 29)
            box(-2.25, -1.66, -1.12, 1.12, .dark, ink: 0.7, tall: 0.2, fine: 0.9)
            for i in 0..<4 { box(-1.96, -0.82 + 0.54 * Float(i), 0.44, 0.44, i % 2 == 0 ? .dun : .olive, tall: 0.1) }
            box(1.05, -0.42, 0.52, 0.40, .green, tall: 0.3); box(1.26, -0.42, 0.06, 0.28, .glass, tall: 0, ink: 0.8)
            disc(0.25, 0.55, 0.17, .dark, ink: 0.6, bevel: 0.04, tall: 0.35)
            hatch(-0.35, -0.50, 0.30, .green); hatch(-0.30, 0.52, 0.31, .green)
            machineGun(-0.15, 0.52, long: 1.15); machineGun(-0.25, -0.52, long: 0.8, turn: -0.2)
            both { for i in 0..<4 { bar([0.15 - 0.22 * Float(i), 1.18 + 0.03 * Float(i)], [0.32 - 0.22 * Float(i), 1.42 + 0.03 * Float(i)], 0.12, nil, .iron, ink: 0.3, fine: 0.25) } }
            line([[-1.66, -1.24], [-1.66, 1.24]], .badge, ink: 1.2, wide: 0.13, fine: 0.9)
            pennant(-1.45, 0.9)
            if caged {
                on(.fixed, wreck: (0.15, -0.5, 0.2)) {
                    for x: Float in [-2.1, 1.75] { for y: Float in [-1.4, 1.4] { disc(x, y, 0.09, .iron, ink: 0.4, fine: 0.3) } }
                    for i in 0..<9 { let y = -1.55 + 0.3875 * Float(i); bar([-2.35, y], [2.0, y], 0.06, nil, .steel, ink: 0.55, aloft: (0.8, 0.8), fine: 0.8) }
                    for i in 0..<8 { let x = -2.35 + 0.62 * Float(i); bar([x, -1.55], [x, 1.55], 0.06, nil, .steel, ink: 0.55, aloft: (0.8, 0.8), fine: 0.8) }
                    line([[-2.35, -1.55], [2.0, -1.55], [2.0, 1.55], [-2.35, 1.55]], .steel, ink: 1.0, wide: 0.10, fine: 9, closed: true)
                }
            }
        }
    }

    func troopCarrier() {
        shadow([[-2.6, -1.3], [2.3, -1.3], [2.3, 1.3], [-2.6, 1.3]], to: 1.9)
        both { track(-2.6, 2.55, 1.16, 0.38) }
        fill(whole([2.5, 1.0, 1.65, 1.14, -2.6, 1.14, -2.6, 1.14]), .green, ink: 1.0, fine: 9)
        fill(whole([2.5, 1.0, 1.65, 1.14]), .green, ink: 0.45, tilt: [1.4, 0], fine: 0.9)
        both { fill([[2.4, 1.02], [2.2, 1.36], [-2.55, 1.36], [-2.55, 1.12]], .green, ink: 0.35, tilt: [0, 0.6], fine: 0.7) }
        camouflage(-2.4, 1.5, -1.05, 1.05, [.dark, .dun], 6, seed: 31)
        fill(whole([2.42, 0.80, 2.42, 0.80, 2.02, 0.86, 2.02, 0.86]), .green, ink: 0.3, tilt: [1.4, 0], tall: 0.05, fine: 0.6)
        lamps(2.42, 0.94)
        grille(0.75, 1.55, 0.15, 0.95, 6); bar([0.5, 1.02], [1.35, 1.02], 0.13, nil, .engine, ink: 0.4, fine: 0.35)
        hatch(1.15, -0.55, 0.29, .green); for y: Float in [-0.8, -0.55, -0.3] { box(1.54, y, 0.09, 0.18, .glass, tall: 0, ink: 0) }
        // The roof hatch, open, with those who ride standing in it.
        box(-2.25, -0.55, -0.62, 0.62, .hole, ink: 0.7, fine: 1.0)
        both { box(-2.25, -0.55, 0.64, 1.02, .green, ink: 0.4, bevel: 0.03, tall: 0.15, fine: 0.7) }
        for (i, y) in ([-0.3, 0.3, -0.3, 0.3] as [Float]).enumerated() { man(-0.9 - 0.65 * Float(i / 2) - 0.08 * Float(i % 2), y, turn: y * 2, .tunic, helmet: .olive) }
        on(.aim, 0.15, 0) {
            disc(0.15, 0, 0.42, .green, ink: 0.7, bevel: 0.06, tall: 0.3); disc(0.15, 0, 0.27, .hole, ink: 0, fine: 0.4)
            both { fill([[0.62, 0.14], [0.70, 0.14], [0.48, 0.52], [0.40, 0.52]], .green, ink: 0.6, tilt: [1, 0], tall: 0.3, fine: 0.5) }
            machineGun(0.55, 0, long: 1.35); man(0.1, 0, .tunic, helmet: .olive)
        }
        line([[-2.55, -1.1], [-2.55, 1.1]], .badge, ink: 1.1, wide: 0.12, fine: 0.8)
        pennant(-2.3, -0.95)
    }

    func fightingVehicle() {
        shadow([[-3.2, -1.6], [2.9, -1.6], [2.9, 1.6], [-3.2, 1.6]], to: 1.9)
        both { track(-3.2, 3.15, 1.32, 0.52) }
        fill(whole([3.25, 0.98, 1.75, 1.18, -3.25, 1.18, -3.25, 1.18]), .green, ink: 1.0, fine: 9)
        fill(whole([3.25, 0.98, 1.75, 1.18]), .green, ink: 0.45, tilt: [1.0, 0], fine: 1.0)
        both { fill([[3.1, 1.05], [3.2, 1.35], [3.05, 1.62], [-3.05, 1.62], [-3.15, 1.16]], .green, ink: 0.6, bevel: 0.05, fine: 1.0); for i in 0..<5 { let x = -1.9 + 1.0 * Float(i); line([[x, 1.2], [x, 1.62]], ink: 0.28, fine: 0.7) } }
        camouflage(-3.0, 1.7, -1.5, 1.5, [.dark, .dun], 8, seed: 37)
        grille(1.0, 2.15, 0.12, 0.98, 8); hatch(1.6, -0.58, 0.29, .green); for y: Float in [-0.82, -0.58, -0.34] { box(1.98, y, 0.09, 0.18, .glass, tall: 0, ink: 0) }
        lamps(3.02, 0.98)
        both { box(-2.85, -1.55, 0.10, 0.86, .green, ink: 0.4, bevel: 0.03, tall: 0.1, fine: 0.8) }
        both { box(-2.3, 1.36, 1.1, 0.34, .dun, tall: 0.15) }
        on(.aim, 0.05, 0.12, wreck: (-0.5, 0.2, 0.3)) {
            gun(0.95, 2.15, 0.10, y: 0.12)
            fill([[1.05, -0.22], [0.75, 0.80], [-0.62, 0.92], [-1.08, 0.62], [-1.08, -0.42], [-0.62, -0.72], [0.75, -0.58]], .green, ink: 1.05, bevel: 0.13, tall: 0.6, fine: 9)
            // Two missiles in a box on its flank.
            box(-0.55, 0.75, 0.88, 1.30, .green, ink: 0.9, bevel: 0.04, tall: 0.5, fine: 0.8); for y: Float in [0.99, 1.19] { disc(0.75, y, 0.08, .hole, ink: 0, glow: 1.5, fine: 0.3) }
            hatch(-0.42, 0.42, 0.27, .green); hatch(-0.42, -0.22, 0.27, .green); box(0.35, 0.45, 0.36, 0.34, .dark, tall: 0.2); box(0.52, 0.45, 0.05, 0.24, .glass, tall: 0, ink: 0.7)
            line([[-1.08, 0.62], [-1.08, -0.42]], .badge, ink: 1.2, wide: 0.12, fine: 0.8)
            pennant(-0.95, -0.35)
        }
    }

    func selfPropelledGun() {
        shadow([[-3.3, -1.65], [3.2, -1.65], [3.2, 1.65], [-3.3, 1.65]], to: 2.0)
        both { track(-3.3, 3.25, 1.38, 0.50) }
        fill(whole([3.35, 1.0, 2.3, 1.18, -3.35, 1.18, -3.35, 1.18]), .green, ink: 1.0, fine: 9)
        fill(whole([3.35, 1.0, 2.3, 1.18]), .green, ink: 0.4, tilt: [1.0, 0], fine: 1.0)
        both { fill([[3.2, 1.10], [3.1, 1.62], [-3.2, 1.62], [-3.2, 1.10]], .green, ink: 0.5, bevel: 0.05, fine: 0.9) }
        camouflage(0.6, 2.4, -1.4, 1.4, [.dark, .dun], 4, seed: 41)
        grille(1.35, 2.35, 0.12, 0.98, 7); hatch(1.95, -0.58, 0.29, .green); lamps(3.12, 0.95)
        on(.aim, -1.35, 0, wreck: (0.35, 0, 0.3)) {
            gun(0.35, 5.35, 0.25, brake: true, extractor: 0.40, high: 1.0)
            fill(whole([0.35, 0.45, 0.05, 1.22, -1.85, 1.38, -1.85, 1.38]), .green, ink: 1.1, bevel: 0.08, tall: 0.95, fine: 9)
            camouflage(-1.7, 0.0, -1.1, 1.1, [.dark, .dun], 4, seed: 43)
            box(0.28, 0, 0.45, 0.72, .green, tall: 0.2, ink: 0.6)
            hatch(-0.55, 0.72, 0.29, .green); hatch(-0.85, -0.70, 0.27, .green); machineGun(-0.5, 0.72, long: 1.0)
            both { box(-1.45, 0.72, 0.6, 0.8, .dun, tall: 0.15) }
            line([[-1.85, -1.34], [-1.85, 1.34]], .badge, ink: 1.2, wide: 0.13, fine: 0.9)
            pennant(-1.6, -1.1)
        }
    }

    /// A lorry's cab of the last fifty years, and its wheels.
    private func cab(_ x: Float, _ w: Float, _ paint: Made, wheels: [Float]) {
        both { for (i, a) in wheels.enumerated() { if i == 0 { on(.aim, a, w - 0.2, a: 0.3) { tyre(a, w - 0.2, 0.55, 0.38) } } else { tyre(a, w - 0.2, 0.55, 0.38) } } }
        box(-x - 0.05, x - 0.6, -0.55, 0.55, .iron, ink: 0.4, fine: 1.0)
        fill(whole([x, w - 0.22, x - 0.10, w, x - 1.75, w, x - 1.75, w]), paint, ink: 1.0, bevel: 0.08, tall: 0.3, fine: 9)
        fill(whole([x - 0.08, w - 0.28, x - 0.42, w - 0.16, x - 0.42, w - 0.16]), .glass, ink: 0.6, tilt: [1.0, 0], fine: 0.7)
        both { hatch(x - 1.0, 0.5, 0.26, paint) }
        both { bar([x - 0.2, w + 0.02], [x - 0.2, w + 0.24], 0.07, 0.14, .dark, ink: 0.3, fine: 0.25) }
        box(x - 1.72, x - 1.45, -w + 0.2, w - 0.2, .engine, ink: 0, fine: 0.3, alpha: 0.9, for: .heat)
        lamps(x - 0.02, w - 0.35)
    }

    func rocketTruck() {
        shadow([[-3.9, -1.2], [3.8, -1.2], [3.8, 1.2], [-3.9, 1.2]], to: 2.2)
        cab(3.9, 1.22, .green, wheels: [2.75, -1.55, -2.95])
        box(-3.9, 2.1, -1.0, 1.0, .green, ink: 0.7, bevel: 0.04, fine: 1.6)
        both { box(1.35, 0.85, 1.2, 0.4, .dun, tall: 0.15) }
        // Forty tubes on a turntable.
        on(.aim, -2.0, 0, wreck: (0.5, 0, 0.5)) {
            disc(-2.0, 0, 0.85, .iron, ink: 0.4, fine: 1.0)
            on(.recoil, a: 0.12) {
                box(-3.35, 0.15, -1.02, 1.02, .green, ink: 1.05, tall: 1.0, fine: 9)
                for i in 0..<8 { let y = -0.89 + 0.254 * Float(i); bar([-3.3, y], [0.12, y], 0.235, nil, .green, ink: 0, fine: 0.5); if i > 0 { line([[-3.35, y - 0.127], [0.15, y - 0.127]], ink: 0.45, fine: 0.62, for: .map) }; box(0.05, 0.16, y - 0.08, y + 0.08, .barrel, ink: 0, glow: 1.5, fine: 0.36) }
                for x: Float in [-2.9, -1.6, -0.4] { line([[x, -1.03], [x, 1.03]], .iron, ink: 0.3, wide: 0.10, fine: 0.6) }
            }
            line([[-3.30, -1.0], [-3.30, 1.0]], .badge, ink: 1.2, wide: 0.12, fine: 0.8)
        }
    }

    func missileTruck() {
        shadow([[-4.6, -1.35], [4.5, -1.35], [4.5, 1.35], [-4.6, 1.35]], to: 2.4)
        cab(4.7, 1.42, .green, wheels: [3.5, 1.95, -1.9, -3.4])
        box(-4.65, 2.8, -1.15, 1.15, .green, ink: 0.7, bevel: 0.04, fine: 1.8)
        camouflage(-4.4, 2.6, -1.1, 1.1, [.dark, .dun], 6, seed: 53)
        box(1.9, 0, 1.0, 1.7, .green, tall: 0.5, ink: 0.5); grille(1.55, 2.25, -0.7, 0.7, 5)
        both { bar([-4.3, 1.1], [-4.3, 1.55], 0.18, nil, .iron, ink: 0.3, fine: 0.4); disc(-4.3, 1.62, 0.22, .iron, ink: 0.4, fine: 0.5) }
        on(.aim, -2.2, 0, wreck: (-0.35, 0, 0.4)) {
            disc(-2.2, 0, 1.0, .iron, ink: 0.4, fine: 1.2)
            box(-4.35, 1.05, -1.22, 1.22, .iron, ink: 0.5, tall: 1.0, fine: 1.8)
            // Four canisters, side by side.
            for i in 0..<4 {
                let y = -0.90 + 0.60 * Float(i)
                bar([-4.5, y], [1.15, y], 0.55, nil, .olive, ink: 0.85, fine: 9)
                for x: Float in [-3.4, -1.7, 0.0] { line([[x, y - 0.27], [x, y + 0.27]], .iron, ink: 0.3, wide: 0.10, fine: 0.5) }
                fill(oval(1.12, y, 0.09, 0.24, 14), .barrel, ink: 0, glow: 1.4, fine: 0.5)
            }
            line([[-4.38, -1.18], [-4.38, 1.18]], .badge, ink: 1.2, wide: 0.13, fine: 0.9)
        }
    }

    func jeep() {
        shadow([[-2.2, -0.95], [2.1, -0.85], [2.1, 0.85], [-2.2, 0.95]], to: 1.3)
        both { on(.aim, 1.40, 0.82, a: 0.4) { tyre(1.40, 0.82, 0.40, 0.24) }; tyre(-1.35, 0.82, 0.40, 0.24) }
        both { fill([[2.10, 0.46], [2.05, 0.98], [0.85, 0.98], [0.72, 0.62], [0.72, 0.46]], .dun, ink: 0.5, bevel: 0.05, fine: 0.8); box(-1.95, -0.85, 0.62, 0.98, .dun, ink: 0.45, bevel: 0.05, fine: 0.7) }
        fill([[2.15, -0.46], [2.15, 0.46], [0.65, 0.60], [0.65, -0.60]], .dun, ink: 0.85, bevel: 0.07, fine: 1.4)
        box(0.85, 1.95, -0.30, 0.30, .engine, ink: 0, fine: 0.4, alpha: 0.7, for: .heat)
        both { hatch(4, from: ([0.95, 0.38], [0.95, 0.52]), to: ([1.8, 0.33], [1.8, 0.44]), .dark, wide: 0.05, fine: 0.14) }
        lamps(2.08, 0.62)
        fill(whole([0.66, 0.74, 0.66, 0.74, -2.05, 0.78, -2.05, 0.78]), .dun, ink: 1.0, fine: 9)
        fill(whole([0.50, 0.62, 0.50, 0.62, -1.92, 0.66, -1.92, 0.66]), .dark, ink: 0.3, fine: 1.2)
        box(0.52, 0.64, -0.68, 0.68, .glass, ink: 0.7, fine: 0.5)
        both { box(-0.45, 0.05, 0.12, 0.60, .leather, ink: 0.3, bevel: 0.05, fine: 0.5) }
        disc(-2.18, 0.25, 0.36, .rubber, ink: 0.5, fine: 0.7)
        man(-0.12, -0.36, .tunic, helmet: .olive); man(-0.12, 0.36, .tunic, helmet: .olive)
        on(.aim, -1.25, 0) { disc(-1.25, 0, 0.13, .iron, ink: 0.3, fine: 0.3); machineGun(-0.95, 0, long: 1.35); man(-1.45, 0, .tunic, helmet: .olive) }
        both { line([[0.4, 0.75], [-0.75, 0.77]], .badge, ink: 0.8, wide: 0.08, fine: 0.5) }
    }

    func robot() {
        shadow([[-0.88, -0.56], [0.88, -0.56], [0.88, 0.56], [-0.88, 0.56]], to: 0.6)
        both { track(-0.90, 0.90, 0.46, 0.22, step: 0.12, ink: 0.9) }
        fill(whole([0.72, 0.33, 0.72, 0.33, -0.78, 0.33, -0.78, 0.33]), .dun, ink: 0.9, bevel: 0.05, fine: 9)
        grille(-0.70, -0.42, -0.22, 0.22, 4)
        disc(0.62, 0.18, 0.05, .glass, ink: 0, glow: 3, fine: 0.3)
        on(.aim, 0, 0, wreck: (0.8, 0, 0)) {
            disc(0, 0, 0.27, .grey, ink: 0.7, bevel: 0.04, tall: 0.15)
            on(.recoil, a: 0.06) { bar([-0.40, 0], [0.28, 0], 0.13, nil, .iron, ink: 0.7, aloft: (0.3, 0.3), fine: 0.4); bar([0.26, 0], [1.02, 0], 0.05, nil, .barrel, ink: 1.4, aloft: (0.3, 0.3), fine: 9) }
            box(-0.22, 0.14, 0.13, 0.31, .dun, ink: 0.5, bevel: 0.03, tall: 0.15, fine: 0.35); disc(0.10, -0.20, 0.07, .glass, ink: 0.3, glow: 2.4, tall: 0.2, fine: 0.35)
        }
        line([[-0.76, -0.28], [-0.76, 0.28]], .badge, ink: 1.0, wide: 0.07, fine: 0.5)
        on(.sway, -0.6, 0.24, a: 0.1) { fill([[-0.6, 0.23], [-1.0, 0.14], [-1.0, 0.30]], .badge, ink: 0, glow: 1.4, tall: 0.4, fine: 0.4) }
    }

    func car() {
        shadow(whole([2.05, 0.6, 1.9, 0.85, -2.1, 0.85, -2.2, 0.6]), to: 1.3)
        both { tyre(1.35, 0.78, 0.32, 0.20); tyre(-1.35, 0.78, 0.32, 0.20) }
        fill(whole([2.22, 0.42, 2.12, 0.74, 1.75, 0.88, 0.2, 0.90, -1.8, 0.88, -2.14, 0.76, -2.22, 0.50], smooth: 2), .paint, ink: 0.9, bevel: 0.14, fine: 9)
        fill(whole([0.95, 0.60, 0.95, 0.60, 0.52, 0.72, -1.05, 0.72, -1.55, 0.62, -1.55, 0.62]), .glass, ink: 0.5, bevel: 0.05, tall: 0.35, fine: 1.0)
        fill(whole([0.40, 0.57, 0.40, 0.57, -0.95, 0.57, -0.95, 0.57], smooth: 1), .paint, ink: 0.35, bevel: 0.07, fine: 0.9)
        both { line([[2.1, 0.48], [1.0, 0.56]], .dark, ink: 0.2, wide: 0.02, fine: 0.2); fill(oval(0.62, 0.96, 0.10, 0.08, 10), .paint, fine: 0.15); line([[-0.28, 0.58], [-0.28, 0.74]], .paint, ink: 0, wide: 0.05, fine: 0.12) }
        both { fill([[2.20, 0.50], [2.08, 0.76], [1.95, 0.74], [2.08, 0.48]], .lamp, ink: 0, glow: 0.8, fine: 0.25); fill([[-2.20, 0.52], [-2.08, 0.78], [-1.98, 0.76], [-2.10, 0.50]], .red, ink: 0, glow: 0.5, fine: 0.25) }
        box(0.9, 1.9, -0.4, 0.4, .engine, ink: 0, fine: 0.4, alpha: 0.6, for: .heat)
    }

    func bus() {
        shadow([[-5.9, -1.22], [5.9, -1.22], [5.9, 1.22], [-5.9, 1.22]], to: 3.0)
        both { tyre(3.7, 1.16, 0.50, 0.30); tyre(-3.0, 1.16, 0.50, 0.30) }
        fill(whole([6.0, 0.85, 5.75, 1.25, -5.85, 1.25, -6.0, 1.05]), .paint, ink: 1.0, bevel: 0.16, fine: 9)
        fill(whole([5.96, 0.85, 5.62, 1.05, 5.62, 1.05]), .glass, ink: 0.4, glow: 1.1, tilt: [2, 0], fine: 2)
        both { bar([5.8, 1.2], [6.15, 1.45], 0.07, 0.16, .dark, ink: 0.7, fine: 0.8) }
        both { line([[5.4, 1.21], [-5.6, 1.21]], .glass, ink: 0.3, wide: 0.09, fine: 0.5) }
        both { line([[5.5, 0.98], [-5.7, 0.98]], ink: 0.4, fine: 1.2, for: .map); for i in 0..<9 { let x = -5.2 + 1.3 * Float(i); line([[x, 0.98], [x, 1.24]], ink: 0.8, fine: 1.2, for: .map) } }
        box(1.4, 3.6, -0.62, 0.62, .white, ink: 0.5, bevel: 0.10, tall: 0.3, fine: 1.4); box(-3.4, -1.4, -0.62, 0.62, .white, ink: 0.5, bevel: 0.10, tall: 0.3, fine: 1.4)
        both { disc(2.0, 0.3, 0.20, .dark, ink: 0.2, fine: 0.4); disc(-2.0, 0.3, 0.20, .dark, ink: 0.2, fine: 0.4); hatch(2, from: ([-0.9, 0.35], [-0.2, 0.35]), to: ([-0.9, 0.6], [-0.2, 0.6]), .dark, fine: 0.3) }
        box(0.1, 0.9, -0.35, 0.35, .paint, ink: 0.35, bevel: 0.05, tall: 0.08, fine: 0.8); box(4.3, 5.0, -0.35, 0.35, .paint, ink: 0.35, bevel: 0.05, tall: 0.08, fine: 0.8)
        for i in 0..<9 { let x = -5.2 + 1.3 * Float(i); line([[x, -1.05], [x, 1.05]], .dark, ink: 0.15, wide: 0.025, fine: 0.4) }
        box(-5.8, -5.0, -0.9, 0.9, .engine, ink: 0, fine: 0.8, alpha: 0.7, for: .heat)
    }
}
