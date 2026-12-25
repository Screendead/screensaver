import simd
import StrataCore

// In the air.
extension Pen {
    // What they are made up of.

    /// Half a wing, or a tailplane, from its root's leading edge round its tip: both sides of it.
    private func wings(_ half: [Float], _ made: Made, ink: Float = 1.0, bevel: Float, tall: Float = 0, fine: Float = 9, tilt: Float = 0.12) {
        both {
            let o = spots(half)
            fill([[o[0].x, 0]] + o + [[o[o.count - 1].x, 0]], made, ink: 0, bevel: bevel, tilt: [0, tilt], tall: tall, stands: 1.6, fine: fine, for: .all)
            line(o, ink: ink, fine: fine, for: .map); line(o, .soot, ink: 0, fine: fine, for: .day, alpha: 0.7)
        }
    }
    /// The hinge lines of flaps and ailerons, and the spars' rivets.
    private func seams(_ all: [(Spot, Spot)], ink: Float = 0.25, fine: Float = 0.9) { both { for (a, b) in all { line([a, b], .dark, ink: ink, wide: 0.05, fine: fine, alpha: 0.6) } } }
    /// A propeller, edge on: its blades as they come round, and what they blur to.
    private func propeller(_ x: Float, _ y: Float, _ r: Float, blades: Int = 3, rate: Float = 1, spinner: Float = 0.3, _ hub: Made = .dark) {
        fill(whole([0.10, r * 0.5, 0.05, r, -0.05, r, -0.10, r * 0.5]).map { $0 + Spot(x, y) }, .dark, ink: 0, glow: 0.32, fine: 9, alpha: 0.30, when: .running)
        for k in 0..<blades { on(.roll, x, y, a: rate, phase: Float(k) / Float(blades)) { fill([[x + 0.09, y], [x + 0.15, y + r * 0.45], [x + 0.03, y + r], [x - 0.07, y + r], [x - 0.13, y + r * 0.45], [x - 0.08, y]], .dark, ink: 0, glow: 1.0, fine: r * 0.6, alpha: 0.75) } }
        fill([[x + spinner * 1.6, y], [x + spinner * 0.8, y + spinner * 0.75], [x - 0.1, y + spinner], [x - 0.1, y - spinner], [x + spinner * 0.8, y - spinner * 0.75]], hub, ink: 0.6, dome: 1.6, fine: spinner * 3)
    }
    /// A rotor from above: a faint disc, and blades with a trail of themselves while it turns.
    private func rotor(_ x: Float, _ y: Float, _ r: Float, blades: Int, wide w: Float, rate: Float = 1, high: Float = 1.6, tip: Made = .lamp) {
        disc(x, y, r, .grey, ink: 0, fine: 99, alpha: 0.09, for: .real, when: .running)
        line(oval(x, y, r, r, 64), ink: 0.20, fine: 99, for: .map, when: .running, closed: true)
        on(.spin, x, y, a: rate, gone: true) { for k in 0..<blades {
            let t = Float(k) / Float(blades) * 2 * .pi
            place(x, y, turn: t) { shadow([r * 0.05, 0], [r, 0], w, from: high, to: high) }
            for g in (0..<7).reversed() { place(x, y, turn: t - 0.055 * Float(g)) {
                let faint = g == 0 ? Float(1) : 0.16 * (1 - Float(g) / 7), when: CraftPart.When = g == 0 ? .always : .running
                fill([[r * 0.06, -w * 0.35], [r * 0.18, -w / 2], [r, -w / 2], [r, w / 2], [r * 0.06, w * 0.35]], .grey, ink: 0, glow: 0, fine: r * 0.5, alpha: faint, for: .real, when: when)
                line([[r * 0.06, 0], [r, 0]], ink: g == 0 ? 0.95 : 0.5, fine: r * 0.6, for: .map, when: when, alpha: faint)
                // By day a blade's tip is paint that the weather has had, and no lamp.
                if g == 0 { box(r * 0.965, r, -w / 2, w / 2, tip, ink: 0, fine: w * 2, for: .heat); box(r * 0.965, r, -w / 2, w / 2, .dun, ink: 0, fine: w * 2, for: .day) }
            } }
        } }
        disc(x, y, r * 0.055, .iron, ink: 0.8, glow: 0.8, dome: 1.2, fine: r * 0.4)
    }
    private func canopy(_ o: [Spot], frames: [Float] = [], fine: Float = 1.2) {
        fill(o, .glass, ink: 0.8, glow: 0.5, dome: 1.2, fine: fine)
        let w = o.map { $0.y }.max()!
        for x in frames { line([[x, -w * 0.85], [x, w * 0.85]], .grey, ink: 0.3, wide: 0.05, fine: 0.4) }
    }
    private func flame(_ x: Float, _ y: Float, _ long: Float, _ w: Float) { fill([[x, y - w / 2], [x - long * 0.35, y - w * 0.42], [x - long, y], [x - long * 0.35, y + w * 0.42], [x, y + w / 2]], .flame, ink: 0, glow: 1, fine: w * 3, alpha: 0.8, when: .running) }
    private func bands(_ x0: Float, _ x1: Float, _ y: Float, _ w: Float) { both { fill([[x1, y], [x1, y + w], [x0, y + w], [x0, y]], .badge, ink: 0, glow: 1.0, fine: w * 1.8) } }

    // They themselves.

    func balloon() {
        // A kite balloon: its three fat fins, its gores and ropes; the basket hangs under it, and its cable goes down.
        both { fill(smoothed([[-6.5, 2.4], [-7.2, 4.9], [-9.4, 6.3], [-11.8, 5.6], [-12.4, 3.4], [-11.0, 1.2]], 4), .canvas, ink: 0.9, dome: 1.4, stands: 2, fine: 9) }
        fill(whole([12.5, 0, 11.6, 2.2, 8.6, 3.9, 4, 4.5, -2, 4.4, -7, 3.5, -10.6, 1.9, -12.3, 0], smooth: 5), .canvas, ink: 1.1, dome: 2.2, stands: 3, fine: 9)
        for x: Float in [9.5, 6.4, 3.2, 0, -3.2, -6.4, -9.4] { let w: Float = 4.45 * (1 - pow(abs(x / 12.6), 3)).squareRoot(); line((0...10).map { let t = Float($0) / 5 - 1; return Spot(x + 0.35 * (1 - t * t), w * t) }, .rope, ink: 0.35, wide: 0.07, fine: 1.4) }
        line([[12.4, 0], [-10.5, 0]], .rope, ink: 0.3, wide: 0.07, fine: 1.4)
        fill(smoothed([[-6.0, 0], [-8.0, 0.75], [-12.0, 0.85], [-13.6, 0], [-12.0, -0.85], [-8.0, -0.75]], 4), .canvas, ink: 0.8, dome: 2.2, tall: 1.5, fine: 3)
        both { line([[7.0, 3.95], [-4.5, 4.0]], .rope, ink: 0.3, wide: 0.10, fine: 1.2) }
        fill(whole([5.4, 4.30, 5.4, 4.30, 3.4, 4.46, 3.4, 4.46]), .badge, ink: 0, glow: 0.8, bevel: 0.3, fine: 2)
        both { for x: Float in [3, 0, -3] { line([[x, 4.35], [x * 0.3 + 0.2, 5.2]], .rope, ink: 0.2, wide: 0.05, fine: 1.0) } }
    }

    func biplane() {
        // The lower wing shows behind the upper, with the struts between.
        wings([1.05, 0.3, 1.05, 3.5, 0.85, 3.85, 0.15, 3.9, -0.15, 3.6, -0.15, 0.3], .canvas, ink: 0.55, bevel: 0.10, fine: 3)
        fill(whole([2.75, 0.28, 2.55, 0.44, 1.4, 0.46, -0.6, 0.38, -2.6, 0.12, -2.9, 0.05]), .canvas, ink: 0.9, dome: 1.6, stands: 1.5, fine: 9)
        fill(whole([2.80, 0.30, 2.62, 0.46, 1.75, 0.47, 1.75, 0.47]), .engine, ink: 0.7, glow: 0.3, dome: 1.2, fine: 0.9)
        wings([-2.0, 0.06, -2.15, 1.05, -2.45, 1.35, -2.75, 1.25, -2.85, 0.06], .canvas, ink: 0.8, bevel: 0.05, tall: 0.2, fine: 1.8)
        fill(whole([-2.2, 0.03, -2.95, 0.06, -3.15, 0.02]), .badge, ink: 0.7, glow: 0.8, tall: 0.7, fine: 0.7)
        man(-0.15, 0, .leather, helmet: .leather)
        both { let o = smoothed([[2.0, 0], [2.0, 0], [2.0, 3.6], [1.75, 4.18], [0.85, 4.22], [0.52, 3.8], [0.55, 0.55], [0.85, 0], [0.85, 0]], 3)
            fill(o, .canvas, ink: 0, bevel: 0.14, stands: 2.5, fine: 9, for: .all); line(o.filter { $0.y > 0.02 }, ink: 1.05, fine: 9, for: .map)
            for i in 0..<9 { let y = 0.45 + 0.42 * Float(i); line([[1.94, y], [0.62, y]], .rope, ink: 0.16, wide: 0.03, fine: 0.38) }
            fill([[1.95, 3.0], [1.95, 3.55], [0.58, 3.55], [0.58, 3.0]], .badge, ink: 0, glow: 0.8, fine: 0.9); line([[0.95, 2.3], [0.95, 3.8]], .dark, ink: 0.2, wide: 0.03, fine: 0.5)
            disc(1.7, 2.6, 0.05, .iron, ink: 0.4, fine: 0.3); disc(0.9, 2.6, 0.05, .iron, ink: 0.4, fine: 0.3)
        }
        both { bar([0.35, 0.16], [1.7, 0.16], 0.07, nil, .barrel, ink: 0.7, aloft: (0.2, 0.2), fine: 0.7) }
        propeller(2.95, 0, 1.3, blades: 2, spinner: 0.16, .oak)
    }

    func fighter() {
        wings([1.75, 0.4, 1.45, 2.6, 1.05, 4.6, 0.55, 5.35, 0.0, 5.5, -0.42, 5.0, -0.72, 2.8, -0.85, 0.4], .olive, bevel: 0.16)
        both { fill(smoothed([[1.3, 1.4], [1.1, 2.6], [0.2, 2.9], [-0.7, 1.9], [-0.2, 1.1]], 3), .dun, fine: 1.2, alpha: 0.8, for: .day); fill(smoothed([[0.9, 3.9], [0.7, 4.8], [-0.2, 4.7], [-0.3, 3.9]], 3), .dun, fine: 1.2, alpha: 0.8, for: .day) }
        seams([([-0.30, 0.6], [-0.22, 2.9]), ([-0.22, 2.9], [-0.05, 5.0]), ([-0.22, 2.9], [-0.72, 2.9]), ([0.7, 0.6], [0.6, 4.6])])
        bands(-0.62, 1.32, 3.15, 0.55)
        both { for y: Float in [1.9, 2.15, 2.4] { bar([1.3, y], [2.15, y], 0.07, nil, .barrel, ink: 0.7, fine: 0.4) } }
        wings([-2.85, 0.10, -3.05, 1.45, -3.35, 1.85, -3.75, 1.75, -3.85, 0.10], .olive, ink: 0.85, bevel: 0.07, fine: 2.4)
        fill(whole([3.95, 0.32, 3.4, 0.50, 1.8, 0.56, -0.4, 0.52, -2.4, 0.30, -4.2, 0.08, -4.35, 0.03]), .olive, ink: 1.0, dome: 1.9, tall: 0.5, stands: 1.6, fine: 9)
        box(1.6, 3.6, -0.32, 0.32, .engine, ink: 0, fine: 0.6, alpha: 0.75, for: .heat); both { for i in 0..<5 { bar([3.2 - 0.28 * Float(i), 0.46], [3.04 - 0.28 * Float(i), 0.62], 0.12, nil, .engine, ink: 0.3, fine: 0.25) } }
        fill(whole([-2.9, 0.03, -3.6, 0.07, -4.5, 0.03]), .olive, ink: 0.6, tall: 1.0, fine: 0.8); box(-3.0, -2.55, -0.27, 0.27, .badge, ink: 0, glow: 0.8, fine: 0.7)
        canopy(whole([1.25, 0.10, 0.95, 0.27, 0.0, 0.30, -0.9, 0.18, -1.15, 0.04], smooth: 3), frames: [0.85, 0.35, -0.2])
        propeller(4.1, 0, 1.65, spinner: 0.32, .red)
    }

    func diveBomber() {
        // Gulled wings: the inner panels fall away, the outer rise.
        both {
            let inner: [Spot] = [[1.9, 0.4], [1.75, 2.3], [-1.0, 2.35], [-1.15, 0.4]], outer: [Spot] = [[1.75, 2.3], [1.05, 5.9], [0.65, 6.7], [-0.55, 6.85], [-0.85, 6.3], [-1.0, 2.35]]
            fill(inner, .grey, ink: 0, tilt: [0.05, 0.55], stands: 1.6, fine: 9, for: .all); fill(outer, .grey, ink: 0, bevel: 0.14, tilt: [0.05, -0.22], stands: 1.6, fine: 9, for: .all)
            line(inner.dropLast(2) + outer.dropFirst() + [[-1.15, 0.4]], ink: 1.0, fine: 9, for: .map); line([[1.75, 2.3], [-1.0, 2.35]], .dark, ink: 0.5, wide: 0.04, fine: 1.4)
            fill([[-1.15, 0.7], [-1.10, 6.1], [-1.38, 6.05], [-1.45, 0.7]], .grey, ink: 0.4, fine: 0.8)
            bar([0.2, 2.8], [0.1, 5.0], 0.12, nil, .iron, ink: 0.35, fine: 0.5)
            // The wheels in their spats.
            fill(smoothed([[2.25, 2.0], [1.9, 2.32], [0.3, 2.22], [-0.1, 2.0], [0.3, 1.78], [1.9, 1.68]], 3), .grey, ink: 0.7, dome: 1.4, fine: 1.4)
        }
        bands(-0.95, 1.55, 3.7, 0.7)
        wings([-3.6, 0.12, -3.65, 2.35, -4.0, 2.6, -4.7, 2.55, -4.85, 0.12], .grey, ink: 0.85, bevel: 0.08, fine: 2.6)
        both { line([[-3.7, 1.5], [-2.9, 0.3]], .iron, ink: 0.3, wide: 0.06, fine: 0.8) }
        fill(whole([4.7, 0.36, 4.2, 0.58, 2.6, 0.64, -1.0, 0.56, -3.4, 0.30, -5.2, 0.08, -5.35, 0.03]), .grey, ink: 1.0, dome: 1.9, tall: 0.5, stands: 1.8, fine: 9)
        box(2.4, 4.4, -0.38, 0.38, .engine, ink: 0, fine: 0.7, alpha: 0.75, for: .heat); both { for i in 0..<6 { bar([3.9 - 0.26 * Float(i), 0.55], [3.75 - 0.26 * Float(i), 0.72], 0.12, nil, .engine, ink: 0.3, fine: 0.25) } }
        fill(whole([-3.7, 0.03, -4.6, 0.08, -5.5, 0.03]), .grey, ink: 0.6, tall: 0.6, fine: 0.8); box(-3.4, -2.9, -0.32, 0.32, .badge, ink: 0, glow: 0.8, fine: 0.8)
        canopy(whole([1.9, 0.12, 1.6, 0.34, 0.2, 0.38, -1.4, 0.32, -1.9, 0.12], smooth: 3), frames: [1.4, 0.9, 0.4, -0.1, -0.6, -1.1])
        on(.aim, -1.7, 0, a: 0.8, phase: .pi) { bar([-1.7, 0], [-0.55, 0], 0.06, nil, .barrel, ink: 0.9, aloft: (0.2, 0.2), fine: 0.9) }
        propeller(4.9, 0, 1.7, spinner: 0.34, .badge)
    }

    /// An engine in its nacelle on a wing, its propeller before it.
    private func nacelle(_ x: Float, _ y: Float, _ long: Float, _ r: Float, _ made: Made, prop: Float, rate: Float = 1) {
        fill(whole([long * 0.45, r * 0.8, long * 0.36, r, -long * 0.1, r * 0.92, -long * 0.55, r * 0.35]).map { $0 + Spot(x, y) }, made, ink: 0.8, dome: 1.7, tall: 0.3, stands: 1.6, fine: r * 6.5)
        fill(whole([long * 0.42, r * 0.6, long * 0.3, r * 0.75, 0, r * 0.6]).map { $0 + Spot(x, y) }, .engine, ink: 0, fine: r, alpha: 0.8, for: .heat)
        bar([x + long * 0.12, y + r * 0.8], [x - long * 0.35, y + r * 0.8], r * 0.22, nil, .engine, ink: 0.35, fine: r * 0.8)
        propeller(x + long * 0.48, y, prop, rate: rate, spinner: r * 0.34)
    }

    func heavyBomber() {
        wings([4.6, 1.0, 3.55, 7.5, 2.3, 14.4, 1.7, 15.5, 0.9, 15.8, 0.1, 15.3, -0.55, 8.0, -1.0, 1.0], .olive, bevel: 0.30)
        both { fill(smoothed([[3.6, 2.6], [3.0, 5.6], [0.6, 6.4], [-0.6, 4.4], [0.8, 2.6]], 3), .dun, fine: 2.4, alpha: 0.75, for: .day); fill(smoothed([[2.6, 9.4], [2.2, 12.4], [0.6, 12.6], [0.2, 10.0]], 3), .dun, fine: 2.4, alpha: 0.75, for: .day) }
        seams([([0.05, 1.2], [0.4, 8.0]), ([0.4, 8.0], [0.7, 14.8]), ([0.4, 8.0], [-0.55, 8.0]), ([2.7, 1.2], [1.7, 14.0]), ([4.3, 3.0], [-0.9, 3.0]), ([3.6, 6.4], [-0.7, 6.4])], fine: 1.6)
        bands(0.2, 2.6, 12.9, 1.2)
        both { nacelle(4.6, 3.9, 4.2, 0.72, .olive, prop: 1.95); nacelle(3.6, 7.9, 4.0, 0.70, .olive, prop: 1.95, rate: 1.07) }
        wings([-7.6, 0.2, -8.1, 3.6, -8.6, 5.0, -9.5, 5.1, -9.9, 4.4, -10.1, 0.2], .olive, ink: 0.85, bevel: 0.16, fine: 4)
        fill(whole([11.1, 0.5, 10.4, 0.95, 8.0, 1.14, 2, 1.18, -3, 1.05, -8, 0.6, -10.8, 0.36, -11.1, 0.15], smooth: 2), .olive, ink: 1.05, dome: 1.9, tall: 1.0, stands: 2.5, fine: 9)
        line([[8.4, 0], [-7.0, 0]], .dark, ink: 0, wide: 0.05, fine: 0.4)
        // Noses and turrets of glass, each with its guns.
        canopy(whole([11.2, 0.3, 10.9, 0.62, 10.0, 0.78, 10.0, 0.78], smooth: 2), frames: [10.8, 10.4], fine: 1.8)
        canopy(whole([8.7, 0.35, 8.3, 0.66, 7.0, 0.66, 6.6, 0.3], smooth: 2), frames: [8.2, 7.6, 7.0], fine: 1.8)
        for (x, rest, arc): (Float, Float, Float) in [(5.2, 0, 0), (-1.6, .pi, 2.4)] { disc(x, 0, 0.62, .olive, ink: 0.5, tall: 0.2, fine: 1.2); on(.aim, x, 0, a: arc, phase: rest) { disc(x, 0, 0.50, .glass, ink: 0.7, glow: 0.7, dome: 1.2, tall: 0.3, fine: 1.4); for y: Float in [-0.17, 0.17] { bar([x + 0.2, y], [x + 1.5, y], 0.08, nil, .barrel, ink: 0.8, aloft: (0.3, 0.3), fine: 1.2) } } }
        on(.aim, -10.6, 0, a: 1.0, phase: .pi) { for y: Float in [-0.14, 0.14] { bar([-10.6, y], [-9.4, y], 0.08, nil, .barrel, ink: 0.8, fine: 1.2) } }; disc(-10.9, 0, 0.34, .glass, ink: 0.6, glow: 0.6, dome: 1.2, fine: 1.0)
        fill(whole([-5.6, 0.05, -8.6, 0.16, -10.6, 0.16, -10.9, 0.05]), .olive, ink: 0.8, tall: 0.6, fine: 1.8); box(-6.9, -5.9, -0.78, 0.78, .badge, ink: 0, glow: 0.8, fine: 1.6)
    }

    func transport() {
        wings([4.1, 1.0, 3.95, 4.4, 1.9, 13.2, 1.2, 14.4, 0.4, 14.5, -0.3, 13.6, -0.8, 4.4, -0.9, 1.0], .olive, bevel: 0.26)
        seams([([0.1, 1.2], [0.1, 4.4]), ([0.1, 4.4], [0.45, 13.4]), ([2.6, 1.2], [2.4, 4.4]), ([2.4, 4.4], [1.0, 13.4]), ([3.95, 4.4], [-0.8, 4.4])], fine: 1.6)
        bands(-0.2, 2.75, 9.0, 1.0); bands(-0.05, 2.35, 11.0, 0.5)
        both { nacelle(4.4, 2.9, 4.0, 0.72, .olive, prop: 1.75) }
        wings([-6.4, 0.2, -7.3, 3.2, -7.9, 4.0, -8.6, 3.9, -8.9, 0.2], .olive, ink: 0.85, bevel: 0.14, fine: 3.6)
        fill(whole([9.7, 0.4, 9.2, 0.85, 7.6, 1.2, 4, 1.28, -2, 1.22, -6, 0.7, -9.2, 0.18, -9.6, 0.05], smooth: 2), .olive, ink: 1.05, dome: 1.9, tall: 1.2, stands: 2.4, fine: 9)
        line([[7.0, 0], [-6.0, 0]], .dark, ink: 0, wide: 0.05, fine: 0.4)
        canopy(whole([8.55, 0.25, 8.25, 0.75, 7.75, 0.82, 7.75, 0.82]), frames: [8.2], fine: 1.6); line([[8.6, 0], [7.8, 0]], .olive, ink: 0.3, wide: 0.08, fine: 0.4)
        disc(6.6, 0, 0.28, .glass, ink: 0.4, fine: 0.6)
        fill(whole([-5.4, 0.05, -7.8, 0.15, -9.4, 0.12, -9.7, 0.04]), .olive, ink: 0.8, tall: 0.6, fine: 1.8)
        for k: Float in [0, 1, 2] { box(-3.4 - 0.8 * k, -3.0 - 0.8 * k, -1.02 + 0.06 * k, 1.02 - 0.06 * k, k == 1 ? .white : .badge, ink: 0, glow: k == 1 ? 0.25 : 0.9, fine: 1.2) }
    }

    func jet() {
        flame(-6.6, 0, 3.6, 0.8)
        both { bar([1.5, 4.95], [-1.9, 4.95], 0.16, nil, .white, ink: 0.7, fine: 0.9); fill([[-1.1, 4.72], [-1.8, 4.5], [-1.9, 5.4], [-1.5, 5.4]], .white, fine: 0.5) }
        // Strakes that flow into cropped wings.
        wings([5.6, 0.25, 2.4, 1.05, 1.3, 1.6, -1.35, 4.75, -2.35, 4.75, -2.75, 1.0], .haze, bevel: 0.10)
        seams([([-1.95, 1.1], [-1.85, 3.2]), ([-1.85, 3.2], [-2.6, 3.2]), ([1.1, 1.75], [-1.5, 4.7])], fine: 1.0)
        both { for (x, y): (Float, Float) in [(0.5, 3.2)] { bar([x + 0.9, y], [x - 2.0, y], 0.2, nil, .white, ink: 0.45, fine: 0.8) }; bar([1.6, 2.1], [-2.1, 2.1], 0.5, 0.3, .haze, ink: 0.4, fine: 1.2) }
        wings([-4.0, 0.7, -5.6, 2.75, -6.5, 2.75, -6.4, 0.7], .haze, ink: 0.9, bevel: 0.06, fine: 3)
        fill(whole([7.5, 0, 6.6, 0.22, 5.2, 0.46, 3.0, 0.66, 0, 0.86, -3.5, 0.80, -5.6, 0.62, -5.6, 0.62]), .haze, ink: 1.05, dome: 1.7, tall: 0.5, stands: 2, fine: 9)
        fill(whole([-5.5, 0.58, -5.5, 0.58, -6.7, 0.42, -6.7, 0.42]), .engine, ink: 0.8, glow: 0.8, dome: 1.0, fine: 1.4)
        fill(whole([-3.0, 0.04, -5.2, 0.10, -6.2, 0.04]), .haze, ink: 0.8, tall: 0.6, fine: 1.4); box(-5.7, -5.1, -0.10, 0.10, .badge, ink: 0, glow: 1.4, fine: 0.8)
        canopy(whole([5.0, 0.05, 4.4, 0.34, 3.2, 0.40, 2.0, 0.22, 1.6, 0.05], smooth: 3), fine: 1.6); line([[3.9, -0.36], [3.9, 0.36]], .haze, ink: 0.3, wide: 0.06, fine: 0.7)
        both { fill([[-0.4, 2.7], [-0.75, 3.15], [-2.3, 3.0], [-2.3, 2.55]], .badge, ink: 0, glow: 0.8, fine: 1.0) }
        line([[7.5, 0], [8.1, 0]], .iron, ink: 0.7, wide: 0.05, fine: 0.8)
    }

    func strikeJet() {
        // Straight wings hung with stores, two engines high behind them, a fin at each end of the tail, the gun in the nose.
        wings([1.4, 0.6, 1.3, 3.2, 0.7, 8.2, 0.3, 8.75, -0.7, 8.75, -1.2, 8.2, -1.6, 3.2, -1.7, 0.6], .haze, bevel: 0.16)
        seams([([-0.75, 0.8], [-0.7, 4.8]), ([-0.7, 4.8], [-0.45, 8.2]), ([-0.7, 4.8], [-1.45, 4.8])], fine: 1.2)
        both { for y: Float in [2.4, 3.5, 4.7, 5.9] { bar([1.9, y], [-0.6, y], 0.32, 0.18, y < 4 ? .olive : .white, ink: 0.45, fine: 0.9) }; fill(smoothed([[1.9, 2.35], [1.6, 2.65], [-1.0, 2.6], [-1.6, 2.35], [-1.0, 2.1], [1.6, 2.05]], 2), .haze, ink: 0.5, dome: 1.4, fine: 1.1) }
        bands(-1.25, 0.85, 6.9, 0.8)
        wings([-6.0, 0.2, -6.1, 2.75, -7.5, 2.75, -7.7, 0.2], .haze, ink: 0.85, bevel: 0.08, fine: 3)
        fill(whole([8.0, 0, 7.6, 0.30, 6.2, 0.55, 3, 0.66, -2, 0.62, -6, 0.40, -7.9, 0.12]), .haze, ink: 1.05, dome: 1.8, tall: 0.6, stands: 2.4, fine: 9)
        both {
            fill(smoothed([[-2.0, 1.02], [-2.1, 1.72], [-3.6, 1.92], [-5.3, 1.65], [-5.3, 1.05], [-3.6, 0.72]], 3), .haze, ink: 0.95, dome: 1.6, tall: 0.6, stands: 2.6, fine: 2.4)
            fill(oval(-2.12, 1.36, 0.10, 0.34, 14), .hole, ink: 0.5, fine: 0.8); fill([[-5.2, 1.08], [-5.2, 1.62], [-5.75, 1.52], [-5.75, 1.18]], .engine, ink: 0.7, glow: 0.8, fine: 1.4)
            fill([[-5.7, 2.70], [-6.6, 2.62], [-8.0, 2.66], [-8.0, 2.82], [-6.6, 2.86]], .badge, ink: 0.8, glow: 0.6, tall: 0.6, fine: 1.4)
        }
        bar([7.6, -0.05], [8.7, -0.05], 0.28, nil, .barrel, ink: 1.2, glow: 0.8, fine: 1.4)
        canopy(whole([6.1, 0.06, 5.6, 0.34, 4.4, 0.42, 3.4, 0.28, 3.0, 0.06], smooth: 3), frames: [5.2], fine: 1.6)
    }

    func strategicBomber() {
        // Swept wings from high on a long body, eight engines in pairs under them.
        both { for (x, y): (Float, Float) in [(9.4, 9.6), (1.2, 18.0)] {
            for d: Float in [-0.62, 0.62] { bar([x + 1.6, y + d], [x - 2.6, y + d], 1.15, 0.85, .haze, ink: 0.8, fine: 3.5); fill(oval(x + 1.6, y + d, 0.18, 0.5, 14), .hole, ink: 0.5, fine: 1.4); fill(oval(x - 2.7, y + d, 0.3, 0.36, 12), .engine, ink: 0, glow: 1.0, fine: 1.4) }
            bar([x - 0.5, y], [x - 3.8, y - 0.1], 0.35, nil, .haze, ink: 0.4, fine: 1.4)
        } }
        wings([13.6, 1.6, 10.8, 3.6, -7.4, 27.4, -8.6, 28.2, -10.4, 28.2, -10.2, 26.8, -0.6, 12.0, 1.6, 5.0, 1.0, 1.6], .haze, bevel: 0.45)
        seams([([3.2, 5.0], [0.6, 12.0]), ([0.6, 12.0], [-9.6, 27.4]), ([10.0, 3.8], [-7.6, 26.6]), ([5.8, 9.2], [1.0, 9.0]), ([-1.2, 18.2], [-4.9, 18.8])], fine: 2.6)
        both { bar([-6.6, 24.2], [-10.6, 24.2], 0.7, 0.3, .haze, ink: 0.4, fine: 2); fill([[-2.05, 20.6], [-3.35, 22.3], [-7.3, 22.4], [-6.2, 20.7]], .badge, ink: 0, glow: 0.8, fine: 3) }
        wings([-15.4, 0.6, -20.4, 7.3, -22.4, 7.9, -23.0, 7.6, -21.6, 0.6], .haze, ink: 0.9, bevel: 0.25, fine: 6)
        fill(whole([24.2, 0, 23.4, 0.8, 21.0, 1.45, 17, 1.62, -8, 1.62, -16, 1.3, -22.5, 0.6, -24.2, 0.2], smooth: 2), .haze, ink: 1.1, dome: 1.9, tall: 1.0, stands: 3, fine: 9)
        line([[19, 0], [-14, 0]], .dark, ink: 0.15, wide: 0.08, fine: 0.7); for x: Float in [14, 8, 2, -4, -10] { line([[x, -1.4], [x, 1.4]], .dark, ink: 0.15, wide: 0.06, fine: 0.9) }
        canopy(whole([22.3, 0.3, 21.7, 1.0, 20.7, 1.2, 20.7, 1.2]), frames: [21.6], fine: 2.4); line([[22.4, 0], [20.7, 0]], .haze, ink: 0.3, wide: 0.12, fine: 0.8)
        fill(whole([-13.8, 0.10, -18.5, 0.32, -23.2, 0.25, -23.6, 0.08]), .haze, ink: 0.9, tall: 1.6, fine: 3); box(-21.8, -20.0, -0.32, 0.32, .badge, ink: 0, glow: 1.2, fine: 2.4)
        box(5.0, 7.0, -1.45, 1.45, .badge, ink: 0, glow: 0.6, fine: 3)
    }

    func gunship() {
        let x0: Float = 1.3
        // Stub wings with their pods and missiles; the tail boom, its rotor, its stabiliser.
        fill(whole([1.5, 0.3, 1.35, 2.35, 0.55, 2.45, 0.35, 0.3]), .green, ink: 0.8, bevel: 0.05, stands: 2, fine: 2.6)
        both { bar([2.1, 1.45], [0.0, 1.45], 0.44, nil, .olive, ink: 0.7, fine: 1.4); fill(oval(2.1, 1.45, 0.07, 0.19, 12), .hole, ink: 0, glow: 1.2, fine: 0.8); for d: Float in [-0.17, 0.17] { bar([1.95, 2.2 + d], [0.2, 2.2 + d], 0.18, nil, .white, ink: 0.55, fine: 0.8) } }
        fill(whole([-1.2, 0.52, -3.0, 0.34, -8.6, 0.16, -8.9, 0.10]), .green, ink: 0.95, dome: 1.6, stands: 2, fine: 4)
        fill(whole([-8.0, 0.1, -8.1, 1.6, -8.8, 1.6, -8.9, 0.1]), .green, ink: 0.7, bevel: 0.05, stands: 2, fine: 2)
        fill(whole([-7.6, 0.05, -8.6, 0.12, -9.4, 0.04]), .badge, ink: 0.7, glow: 0.8, tall: 0.6, fine: 1.0)
        on(.roll, -8.7, 0.36) { bar([-8.7 - 1.35, 0.36], [-8.7 + 1.35, 0.36], 0.12, nil, .dark, ink: 0.4, fine: 1.2) }
        bar([-10.0, 0.38], [-7.4, 0.38], 0.10, nil, .dark, ink: 0.6, fine: 1.4, alpha: 0.7)
        fill(whole([5.4, 0.18, 5.1, 0.46, 4.0, 0.60, 2.2, 0.66, 0.4, 0.78, -1.0, 0.72, -1.8, 0.45]), .green, ink: 1.05, dome: 1.6, tall: 0.4, stands: 2.2, fine: 9)
        both { fill(smoothed([[1.5, 0.62], [1.3, 1.16], [-0.6, 1.20], [-1.3, 0.95], [-1.2, 0.60]], 3), .green, ink: 0.8, dome: 1.2, tall: 0.2, fine: 1.4); fill([[-0.7, 0.72], [-0.7, 1.10], [-1.5, 1.06], [-1.5, 0.78]], .engine, ink: 0.6, glow: 0.7, fine: 1.0) }
        canopy(whole([4.7, 0.10, 4.45, 0.36, 3.4, 0.42, 3.4, 0.42]), frames: [4.1], fine: 1.4); canopy(whole([3.25, 0.40, 3.25, 0.40, 2.1, 0.44, 1.9, 0.25]), frames: [2.7], fine: 1.4)
        on(.aim, 4.9, 0, a: 1.5) { on(.recoil, a: 0.1) { bar([4.9, 0], [6.6, 0], 0.11, nil, .barrel, ink: 1.3, fine: 1.6) }; disc(4.9, 0, 0.24, .dark, ink: 0.5, fine: 0.8) }
        both { fill(oval(5.45, 0.16, 0.14, 0.12, 12), .glass, ink: 0.4, glow: 1.6, fine: 0.7) }
        rotor(x0, 0, 7.3, blades: 4, wide: 0.42)
        disc(x0, 0, 0.32, .grey, ink: 0.5, dome: 1.2, tall: 0.3, fine: 0.9)
    }

    func liftHelicopter() {
        let x0: Float = 1.6
        fill(whole([-3.2, 0.62, -4.6, 0.42, -9.6, 0.20, -9.9, 0.12]), .olive, ink: 0.95, dome: 1.6, stands: 2.2, fine: 5)
        fill(whole([-9.0, 0.1, -9.1, 2.15, -10.2, 2.15, -10.3, 0.1]), .olive, ink: 0.8, bevel: 0.06, stands: 2.2, fine: 2.4)
        fill(whole([-8.6, 0.06, -9.8, 0.14, -10.6, 0.05]), .badge, ink: 0.7, glow: 0.8, tall: 0.6, fine: 1.2)
        on(.roll, -10.0, 0.42) { bar([-11.6, 0.42], [-8.4, 0.42], 0.14, nil, .dark, ink: 0.4, fine: 1.4) }; bar([-11.5, 0.44], [-8.5, 0.44], 0.10, nil, .dark, ink: 0.6, fine: 1.6, alpha: 0.7)
        fill(whole([6.4, 0.30, 6.0, 0.80, 4.6, 1.12, 2.0, 1.20, -2.2, 1.18, -3.6, 0.72]), .olive, ink: 1.05, dome: 1.5, tall: 0.3, stands: 2.4, fine: 9)
        // Open doors, a gunner in each, the men aboard; the stub wings with their tanks.
        both {
            box(1.4, 3.1, 0.72, 1.16, .hole, ink: 0.5, fine: 1.2); on(.aim, 2.7, 1.1, a: 0.9, phase: .pi / 2) { bar([2.7, 1.1], [3.9, 1.1], 0.08, nil, .barrel, ink: 1.0, fine: 1.2) }; man(2.5, 0.88, turn: 1.4, .tunic, helmet: .olive); man(1.75, 0.86, turn: 1.6, .tunic, helmet: .olive)
            fill([[0.6, 1.1], [0.6, 2.4], [-0.5, 2.4], [-0.5, 1.1]], .olive, ink: 0.6, bevel: 0.05, fine: 1.6); bar([2.0, 2.45], [-1.6, 2.45], 0.62, 0.40, .olive, ink: 0.7, fine: 1.6)
            fill(smoothed([[2.3, 0.18], [2.2, 0.72], [-0.6, 0.78], [-1.9, 0.62], [-1.9, 0.18]], 3), .olive, ink: 0.6, bevel: 0.08, tall: 0.4, fine: 1.6); fill([[-1.3, 0.62], [-1.3, 0.98], [-2.3, 1.05], [-2.3, 0.70]], .engine, ink: 0.6, glow: 0.7, fine: 1.2)
        }
        canopy(whole([5.95, 0.30, 5.6, 0.74, 4.6, 0.92, 4.6, 0.92]), frames: [5.4], fine: 1.8); line([[6.0, 0], [4.6, 0]], .olive, ink: 0.4, wide: 0.12, fine: 0.8)
        rotor(x0, 0, 8.2, blades: 4, wide: 0.44)
        disc(x0, 0, 0.40, .grey, ink: 0.5, dome: 1.2, tall: 0.3, fine: 1.0)
    }

    func spyDrone() {
        wings([0.85, 0.35, 0.55, 5.5, 0.40, 7.3, 0.0, 7.4, -0.25, 7.2, -0.30, 5.5, -0.45, 0.35], .white, bevel: 0.07)
        seams([([-0.15, 0.6], [-0.10, 7.0])], fine: 0.7); bands(-0.30, 0.55, 5.0, 0.8)
        both { bar([0.95, 2.0], [-0.55, 2.0], 0.17, nil, .olive, ink: 0.8, fine: 1.1); fill([[-2.7, 0.12], [-3.6, 1.9], [-4.1, 1.95], [-3.8, 0.12]], .white, ink: 0.9, bevel: 0.04, tilt: [0, -0.6], stands: 1.6, fine: 2) }
        fill(whole([4.1, 0, 3.95, 0.34, 3.2, 0.50, 2.2, 0.42, 0.8, 0.38, -2.4, 0.36, -3.7, 0.22, -3.7, 0.22], smooth: 3), .white, ink: 1.05, dome: 1.9, tall: 0.3, stands: 1.8, fine: 9)
        box(-3.4, -2.2, -0.24, 0.24, .engine, ink: 0, fine: 0.7, alpha: 0.9, for: .heat); fill(whole([-1.9, 0.12, -1.9, 0.12, -2.5, 0.16, -2.5, 0.16]), .hole, ink: 0.4, fine: 0.5)
        on(.aim, 3.35, 0) { disc(3.45, 0, 0.13, .glass, ink: 0.3, glow: 2.6, fine: 0.8) }
        box(1.1, 1.5, -0.36, 0.36, .badge, ink: 0, glow: 0.9, fine: 0.8)
        propeller(-3.95, 0, 0.95, blades: 2, spinner: 0.08)
    }

    func quadcopter() {
        // Four arms, four rotors, the battery on its back, the eye before, the charge below.
        shadow(oval(0, 0, 0.09, 0.07, 14), from: 0, to: 0)
        for s: Float in [-1, 1] { for k: Float in [-1, 1] {
            shadow([0, 0], [0.165 * s, 0.165 * k], 0.022, from: 0, to: 0); shadow(oval(0.165 * s, 0.165 * k, 0.045, 0.045, 12), from: 0, to: 0)
            bar([0.02 * s, 0.02 * k], [0.165 * s, 0.165 * k], 0.026, nil, .dark, ink: 1.0, fine: 9)
            disc(0.165 * s, 0.165 * k, 0.020, .iron, ink: 0.6, glow: 0.8, fine: 0.1)
            let r: Float = 0.105, x = 0.165 * s, y = 0.165 * k
            disc(x, y, r, .dark, ink: 0, fine: 9, alpha: 0.16, for: .real, when: .running); line(oval(x, y, r, r, 28), ink: 0.55, fine: 9, for: .map, when: .running, closed: true)
            on(.spin, x, y, a: s * k * 1.0, phase: 0.13 * s, gone: true) { for g in (0..<5).reversed() { place(x, y, turn: -0.16 * Float(g) * s * k) {
                let faint: Float = g == 0 ? 1 : 0.28 * (1 - Float(g) / 5), when: CraftPart.When = g == 0 ? .always : .running
                fill([[-r, -0.006], [-r * 0.5, -0.012], [0, -0.005], [r * 0.5, -0.012], [r, -0.006], [r, 0.006], [r * 0.5, 0.010], [0, 0.005], [-r * 0.5, 0.010], [-r, 0.006]], .dark, ink: 0, glow: 0.8, fine: r * 0.8, alpha: faint, when: when)
            } } }
        } }
        fill(whole([0.115, 0.028, 0.095, 0.045, -0.085, 0.045, -0.11, 0.03]), .grey, ink: 1.2, bevel: 0.012, tall: 0.02, fine: 9)
        box(-0.075, 0.035, -0.028, 0.028, .dark, ink: 0.5, bevel: 0.006, tall: 0.015, fine: 0.09); box(-0.035, -0.015, -0.031, 0.031, .badge, ink: 0, glow: 1.6, fine: 0.06)
        disc(0.105, 0, 0.014, .glass, ink: 0, glow: 3.4, fine: 0.10); box(-0.06, 0.02, -0.018, 0.018, .engine, ink: 0, fine: 0.05, for: .heat)
    }

    func loiterer() {
        // A cropped delta with a fin at each tip, and a propeller that pushes.
        fill(whole([1.75, 0.0, 1.45, 0.15, 1.05, 0.24, -1.15, 1.22, -1.60, 1.24, -1.60, 1.24]), .white, ink: 1.1, bevel: 0.05, tilt: .zero, stands: 0.4, fine: 9)
        fill(whole([1.72, 0.0, 1.4, 0.14, 0.4, 0.24, -1.4, 0.20, -1.65, 0.14]), .white, ink: 0.6, dome: 1.5, tall: 0.1, fine: 1.4)
        both { fill([[-1.0, 1.20], [-1.35, 1.17], [-1.72, 1.19], [-1.72, 1.27], [-1.35, 1.28]], .badge, ink: 0.6, glow: 0.9, tall: 0.3, fine: 0.8); line([[-1.32, 0.3], [-1.32, 1.1]], .dark, ink: 0.35, wide: 0.02, fine: 0.4); fill([[0.15, 0.55], [-0.15, 0.68], [-1.15, 0.68], [-1.15, 0.55]], .badge, ink: 0, glow: 0.6, fine: 0.5) }
        disc(1.3, 0, 0.06, .dark, ink: 0, fine: 0.2)
        fill(whole([-1.25, 0.12, -1.25, 0.12, -1.75, 0.09, -1.75, 0.09]), .engine, ink: 0.7, glow: 0.6, tall: 0.1, fine: 0.8)
        propeller(-1.85, 0, 0.42, blades: 2, spinner: 0.04)
    }

    func missile() {
        flame(-2.4, 0, 3.4, 0.34)
        both { fill([[-1.6, 0.12], [-2.05, 0.72], [-2.45, 0.72], [-2.45, 0.12]], .grey, ink: 0.9, stands: 0, fine: 1.4); fill([[0.7, 0.12], [0.35, 0.52], [0.05, 0.52], [0.05, 0.12]], .grey, ink: 0.7, stands: 0, fine: 1.2) }
        fill(whole([2.5, 0, 2.15, 0.10, 1.7, 0.165, -2.4, 0.165, -2.4, 0.165]), .white, ink: 1.2, dome: 1.8, stands: 0, fine: 9)
        box(1.1, 1.35, -0.165, 0.165, .badge, ink: 0, glow: 1.4, fine: 0.5); line([[1.75, -0.16], [1.75, 0.16]], .dark, ink: 0.3, wide: 0.04, fine: 0.3)
    }
}
