import simd
import StrataCore

// At sea. Bows point along +x, so starboard is +y.
extension Pen {
    // Of oar and sail.

    /// A hull from its half outline, with a rail all round, and its deck inside it.
    private func hull(_ half: [Float], _ made: Made, deck: Made, rail: Float, high: Float, smooth: Int = 4, planks: Float = 0.35, ink: Float = 1.1) {
        let o = whole(half, smooth: smooth)
        shadow(o, to: high)
        fill(o, made, ink: ink, bevel: rail * 0.6, tilt: .zero, fine: 99)
        let inner = o.map { p -> Spot in Spot(p.x * (1 - rail / abs(half[0])), p.y == 0 ? 0 : (abs(p.y) - min(rail, abs(p.y))) * (p.y < 0 ? -1 : 1)) }
        fill(inner, deck, ink: 0.35, fine: 4)
        if planks > 0 {
            let w = inner.map { $0.y }.max()!, n = Int(2 * w / planks)
            for i in 1..<max(n, 2) {
                let y = -w + 2 * w * Float(i) / Float(n), on = inner.indices.compactMap { k -> Float? in let a = inner[k], b = inner[(k + 1) % inner.count]; return (a.y - y) * (b.y - y) < 0 ? a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y) : nil }
                if let a = on.min(), let b = on.max(), b - a > 1 { line([[a, y], [b, y]], .dark, wide: 0.03, fine: planks * 0.6, for: .day, alpha: 0.35) }
            }
        }
    }
    /// A square sail that bellies forward from its yard, over what is below it and shading it. It is braced round to where the wind goes, as far as its shrouds let it.
    private func sail(_ x: Float, _ wide: Float, belly: Float, from low: Float, to high: Float, stripes: Bool = false, ink: Float = 0.9) {
        let n = 12, back = (0...n).map { i -> Spot in let t = Float(i) / Float(n) * 2 - 1; return [x - 0.02 * wide * (1 - t * t), t * wide / 2] }, front = (0...n).reversed().map { i -> Spot in let t = Float(i) / Float(n) * 2 - 1; return [x + belly * (1 - t * t * t * t) * 0.98 + 0.04, t * wide / 2 * (0.90 + 0.06 * t * t)] }
        let o = back + front
        fall(o, from: low, to: high)
        fill(o, .canvas, ink: ink, fine: wide * 0.55, slopes: back.map { [-0.3, $0.y / wide * 0.4] } + front.map { [0.95, $0.y / wide * 0.8] })
        if stripes { for k in 0..<4 { let t = (Float(k) + 0.5) / 4 * 2 - 1, d: Float = 0.11; fill([[x, (t - d) * wide / 2], [x, (t + d) * wide / 2], [x + belly * (1 - pow(t + d, 4)), (t + d) * wide / 2 * 0.95], [x + belly * (1 - pow(t - d, 4)), (t - d) * wide / 2 * 0.95]], .cloth, ink: 0, glow: 0.55, fine: wide * 0.35, slopes: [[-0.2, 0], [-0.2, 0], [0.9, 0], [0.9, 0]]) } }
        // The seams of its cloths, and the yard it hangs from.
        for i in 1..<9 { let t = Float(i) / 9 * 2 - 1; line([[x, t * wide / 2], [x + belly * (1 - t * t * t * t) * 0.96, t * wide / 2 * 0.94]], .rope, wide: 0.05, fine: wide / 24, for: .day, alpha: 0.5) }
        bar([x - 0.12, -wide / 2 - 0.4], [x - 0.12, wide / 2 + 0.4], max(wide * 0.022, 0.16), nil, .oak, ink: 0.7, fine: wide * 0.2)
    }
    private func mast(_ x: Float, _ y: Float = 0, _ r: Float, top: Float) { disc(x, y, r * 3.2, .oak, ink: 0.4, bevel: r * 0.5, fine: r * 5); disc(x, y, r, .plank, ink: 0.5, glow: 0.8, dome: 1.5, fine: r * 3) }
    /// Streaming from a masthead or a staff.
    private func streamer(_ x: Float, _ y: Float, _ long: Float, _ wide: Float) {
let l = long * 0.8, w = wide * 0.55
        on(.sway, x, y, a: 0.14, gone: true) { fill(smoothed([[x, y - w * 0.5], [x, y - w * 0.5], [x - l * 0.35, y - w * 0.85], [x - l * 0.7, y - w * 0.2], [x - l, y - w * 0.55], [x - l, y - w * 0.55], [x - l * 0.86, y + w * 0.05], [x - l * 0.86, y + w * 0.05], [x - l, y + w * 0.45], [x - l, y + w * 0.45], [x - l * 0.7, y + w * 0.65], [x - l * 0.35, y + w * 0.05], [x, y + w * 0.5], [x, y + w * 0.5]], 3), .badge, ink: 0, glow: 1.6, tall: 1.5, fine: wide * 2) }
    }
    /// Oars in a row down either side: a stroke of all of them to every beat.
    private func oars(_ n: Int, from x0: Float, to x1: Float, at y: Float, long: Float, lean: Float = 0, phase: Float = 0, ink: Float = 0.55, fine: Float) {
        both { for i in 0..<n {
            let x = x0 + (x1 - x0) * Float(i) / Float(n - 1)
            on(.oar, x, y, a: 0.42, phase: phase + 0.012 * Float(i % 3), wreck: (0.9 * Float(i % 5 - 2) / 2, 0, 0)) {
                bar([x, y - 0.3], [x + lean, y + long], 0.10, 0.08, .plank, ink: ink, fine: fine)
                fill([[x + lean - 0.05, y + long - 0.75], [x + lean + 0.05, y + long - 0.75], [x + lean + 0.13, y + long + 0.12], [x + lean - 0.13, y + long + 0.12]], .plank, ink: 0, glow: ink, fine: fine * 0.6)
            }
        } }
    }

    func galley() {
        // The ram, just awash; the oars, two banks to be seen of three; the outrigger they are pulled from.
        fill(whole([19.0, 0.10, 18.7, 0.34, 17.6, 0.30, 16.2, 0.55, 16.2, 0.55]), .bronze, ink: 1.0, glow: 0.9, bevel: 0.1, fine: 3)
        oars(27, from: -12.3, to: 12.2, at: 2.45, long: 3.9, lean: -0.5, phase: 0.0, ink: 0.42, fine: 5)
        oars(26, from: -11.8, to: 11.7, at: 2.45, long: 3.2, lean: -0.4, phase: 0.04, ink: 0.22, fine: 0.7)
        hull([18.2, 0, 17.0, 0.50, 14.6, 1.25, 11.0, 1.85, 4, 2.15, -6, 2.15, -12.5, 1.80, -16.2, 1.0, -18.0, 0.35, -18.5, 0], .tarred, deck: .oak, rail: 0.22, high: 2.0, planks: 0.3)
        both {
            fill([[13.2, 1.6], [12.6, 2.72], [-12.6, 2.72], [-13.4, 1.6]], .oak, ink: 0.85, bevel: 0.10, fine: 2.4)
            line([[12.5, 2.55], [-12.5, 2.55]], .badge, ink: 0.8, wide: 0.18, fine: 1.1)
            for i in 0..<34 { disc(12.2 - 0.74 * Float(i), 2.22, 0.05, .bronze, ink: 0, fine: 0.1) }
            // Those who row, on their benches either side of the gangway.
            for i in 0..<27 { let x = 11.6 - 0.90 * Float(i); line([[x + 0.22, 0.75], [x + 0.10, 1.75]], .plank, wide: 0.16, fine: 0.4, for: .real); fill(oval(x, 1.0, 0.17, 0.25, 10), .crew, ink: 0, glow: 0.35, dome: 1.5, fine: 0.32); fill(oval(x - 0.1, 1.55, 0.17, 0.25, 10), .crew, ink: 0, glow: 0.35, dome: 1.5, fine: 0.32); disc(x + 0.03, 1.0, 0.10, .mane, ink: 0, dome: 2, fine: 0.16, for: .real) }
            // The eye it sees by.
            fill(oval(15.4, 0.72, 0.62, 0.24, 16), .white, ink: 0.5, glow: 1.2, fine: 0.9); disc(15.5, 0.74, 0.15, .badge, ink: 0, glow: 0, fine: 0.3)
        }
        box(-13.5, 14.2, -0.62, 0.62, .plank, ink: 0.7, bevel: 0.05, tall: 0.6, fine: 2)
        hatch(38, from: ([-13.5, -0.6], [14.2, -0.6]), to: ([-13.5, 0.6], [14.2, 0.6]), fine: 0.4)
        fill(whole([16.8, 0, 15.8, 0.62, 13.6, 1.05, 13.6, 1.05]), .plank, ink: 0.5, bevel: 0.05, tall: 0.4, fine: 1.8)
        fill(whole([-12.8, 1.30, -12.8, 1.30, -15.6, 0.95, -16.6, 0.55, -16.6, 0.55]), .plank, ink: 0.6, bevel: 0.05, tall: 0.5, fine: 1.8)
        for (i, x) in ([13.8, 11.0, 8.4, 5.1, 2.0, -1.6, -4.5, -8.2, -11.4] as [Float]).enumerated() { man(x, i % 2 == 0 ? 0.24 : -0.26, turn: i % 2 == 0 ? 0.4 : -0.5, helmet: .bronze) }
        both { on(.swing, -14.6, 1.3, a: 0.05) { bar([-14.4, 1.35], [-16.7, 2.35], 0.16, 0.42, .plank, ink: 0.7, fine: 1.5) } }
        // The captain's awning, and the stern curled up over it.
        box(-15.4, -13.6, -0.75, 0.75, .cloth, ink: 0.8, glow: 0.35, bevel: 0.18, tall: 1.2, fine: 1.8)
        fill(smoothed([[-16.6, -0.22], [-18.4, -0.55], [-19.0, -0.1], [-18.6, 0.40], [-17.9, 0.22], [-16.6, 0.22]], 3), .bronze, ink: 0.8, bevel: 0.08, tall: 1.5, fine: 1.6)
        streamer(-16.9, 0, 2.6, 0.7)
    }

    func longship() {
        oars(15, from: -8.2, to: 8.6, at: 2.0, long: 3.6, lean: -0.4, ink: 0.5, fine: 4)
        hull([14.0, 0, 12.4, 0.62, 9.0, 1.65, 4.0, 2.35, -4.0, 2.35, -9.0, 1.65, -12.4, 0.62, -14.0, 0], .oak, deck: .plank, rail: 0.16, high: 1.3, planks: 0.32)
        both {
            for k in 1..<4 { let s = 1 - 0.028 * Float(k); line(smoothed([[13.2 * s, 0.35 * s], [9.0 * s, 1.62 * s], [4.0, 2.32 * s], [-4.0, 2.32 * s], [-9.0 * s, 1.62 * s], [-13.2 * s, 0.35 * s]], 5, closed: false), .dark, wide: 0.03, fine: 0.1, for: .day, alpha: 0.6) }
            for i in 0..<14 { let x = 7.4 - 1.13 * Float(i); on(.fixed, x, 2.3, gone: true) { disc(x, 2.36 - 0.0085 * x * x, 0.46, i % 2 == 0 ? .badge : .straw, ink: 0.55, glow: i % 2 == 0 ? 0.8 : 0, bevel: 0.07, tall: 0.1, fine: 2.0); disc(x, 2.36 - 0.0085 * x * x, 0.13, .iron, ink: 0, dome: 1.6, fine: 0.25) } }
            for i in 0..<14 { man(6.9 - 1.13 * Float(i), 1.15 - 0.004 * Float((i - 7) * (i - 7)), turn: .pi, i % 3 == 0 ? .tunic : .leather, helmet: i % 2 == 0 ? .iron : .mane) }
        }
        for i in 0..<15 { let x = 8.0 - 1.13 * Float(i); line([[x, -1.5], [x, 1.5]], .oak, wide: 0.20, fine: 0.4, for: .real) }
        // The dragon at either end.
        fill(smoothed([[13.4, -0.16], [15.0, -0.20], [15.7, -0.34], [16.3, -0.12], [16.4, 0.10], [15.7, 0.32], [15.0, 0.20], [13.4, 0.16]], 3), .oak, ink: 0.9, bevel: 0.08, tall: 1.2, fine: 1.2)
        fill(smoothed([[-13.4, -0.14], [-14.9, -0.22], [-15.4, 0.1], [-14.7, 0.34], [-14.4, 0.12], [-13.4, 0.14]], 3), .oak, ink: 0.8, bevel: 0.06, tall: 1.2, fine: 1.0)
        man(-11.2, 0.1); bar([-10.9, 1.05], [-12.7, 1.75], 0.13, 0.4, .oak, ink: 0.6, fine: 1.2)
        on(.fixed, 0.3, 0, wreck: (0.7, -1.5, 1.8)) {
            both { line([[-5.5, 1.4], [0.2, 0]], .rope, ink: 0.18, wide: 0.05, fine: 0.8) }
            on(.aim, 0.3, 0, a: 0.9) { sail(0.3, 10.5, belly: 1.9, from: 3, to: 10, stripes: true, ink: 1.0) }
            mast(0.0, 0, 0.17, top: 10)
            streamer(0, 0, 2.2, 0.6)
        }
    }

    private func castle(_ x0: Float, _ x1: Float, _ w: Float, tall: Float, merlons n: Int) {
        box(x0, x1, -w, w, .oak, ink: 1.0, bevel: 0.05, tall: tall, fine: 3); box(x0 + 0.35, x1 - 0.35, -w + 0.35, w - 0.35, .plank, ink: 0.3, fine: 1.4)
        hatch(Int(2 * w / 0.4), from: ([x0 + 0.4, -w + 0.4], [x0 + 0.4, w - 0.4]), to: ([x1 - 0.4, -w + 0.4], [x1 - 0.4, w - 0.4]), fine: 0.25)
        for i in 0..<n { let x = x0 + (x1 - x0) * (Float(i) + 0.2) / Float(n), d = (x1 - x0) / Float(n) * 0.6; both { box(x, x + d, w - 0.32, w, i % 2 == 0 ? .badge : .oak, ink: 0.45, glow: i % 2 == 0 ? 0.6 : 0.15, tall: 0.5, fine: 0.8) } }
        for i in 0..<4 { let y = -w + 2 * w * (Float(i) + 0.2) / 4, d = w * 0.3; for x in [x0, x1 - 0.32] { box(x, x + 0.32, y, y + d, i % 2 == 0 ? .oak : .badge, ink: 0.45, glow: i % 2 == 0 ? 0.15 : 0.6, tall: 0.5, fine: 0.8) } }
    }

    func cog() {
        bar([10.5, 0], [15.0, 0], 0.32, 0.18, .oak, ink: 0.7, fine: 1.5)
        hull([12.4, 0, 11.2, 1.15, 8.0, 2.95, 3.5, 3.75, -4.0, 3.75, -8.5, 3.1, -11.2, 1.7, -11.9, 0.6, -11.9, 0], .oak, deck: .plank, rail: 0.28, high: 3.2, planks: 0.38)
        both { for k in 0..<3 { let y = 3.62 - 0.02 * Float(k); for x: Float in [-6, -2.5, 1, 4.5] { bar([x + 0.5 * Float(k), y - 0.1], [x + 0.5 * Float(k), y + 0.35], 0.2, nil, .oak, ink: 0, fine: 0.4) } } }
        box(1.7, 4.3, -1.1, 1.1, .oak, ink: 0.6, bevel: 0.06, tall: 0.3, fine: 1.6); hatch(5, from: ([1.8, -1], [1.8, 1]), to: ([4.2, -1], [4.2, 1]), .dark, wide: 0.12, fine: 0.4)
        castle(7.0, 10.2, 1.75, tall: 2.0, merlons: 4); castle(-11.2, -6.0, 2.35, tall: 2.4, merlons: 6)
        for (x, y): (Float, Float) in [(9.0, 0.9), (8.2, -0.8), (9.2, -0.2), (-7.2, 1.3), (-8.4, -1.2), (-9.8, 0.4), (-7.3, -0.3)] { man(x, y, turn: y * 0.6, helmet: .iron) }
        for (x, y): (Float, Float) in [(5.6, 2.2), (5.0, -2.5), (-2.6, 2.6), (-3.4, -2.2), (0.6, 2.7), (-4.8, 0.7)] { man(x, y, turn: y, .leather) }
        bar([-11.6, 0], [-13.0, 0], 0.22, 0.30, .oak, ink: 0.7, fine: 1.2)
        on(.fixed, -0.6, 0, wreck: (0.8, -1, 2.5)) {
            both { line([[-6.0, 2.5], [-0.6, 0]], .rope, ink: 0.18, wide: 0.05, fine: 0.8); for k: Float in [-0.8, 0, 0.8] { line([[-1.6 + k, 3.6], [-0.6, 0]], .rope, ink: 0.18, wide: 0.05, fine: 0.7) } }
            on(.aim, -0.6, 0, a: 0.9) { sail(-0.3, 12.5, belly: 2.6, from: 4, to: 15, stripes: true, ink: 1.05) }
            disc(-0.6, 0, 0.85, .oak, ink: 0.7, bevel: 0.15, tall: 0.6, fine: 1.4)
            man(-0.6, 0.1, helmet: .iron)
            streamer(-0.8, 0, 3.6, 0.9)
        }
        streamer(-11.0, 0, 2.4, 0.8)
    }

    /// A ship with three square-rigged masts and guns along its sides: half its outline, its beam, how many ports a side and how many rows of them, and where its masts stand, fore, main and mizzen.
    private func rigged(_ half: [Float], beam b: Float, high: Float, guns: Int, rows: Int, ports: (Float, Float), masts: [Float], sails: [Float], waist: (Float, Float), quarter: Float, poop: Float?, stripe: Made) {
        let bow = half[0]
        // Bowsprit and jib-boom, the headsails on them.
        bar([bow - 2.5, 0], [bow + b * 0.85, 0], b * 0.05, b * 0.022, .oak, ink: 0.9, fine: 3)
        both { for r in 0..<rows { for i in 0..<guns {
            let x = ports.0 + (ports.1 - ports.0) * (Float(i) + (r % 2 == 0 ? 0 : 0.5)) / Float(guns), y = b / 2 * (1 - 0.35 * pow(abs(x / bow), 6))
            on(.fixed, x, y) { bar([x, y - 0.8], [x, y + 1.0 - 0.28 * Float(r)], 0.34, 0.26, .barrel, ink: 0.7, fine: 1.4) }
        } } }
        hull(half, .tarred, deck: .teak, rail: b * 0.035, high: high, planks: 0.42)
        both { line(smoothed([[bow * 0.80, b * 0.36], [bow * 0.55, b * 0.462], [0, b * 0.482], [-bow * 0.55, b * 0.462], [-bow * 0.86, b * 0.37]], 6, closed: false), stripe, ink: 0, wide: b * 0.022, fine: 0.4) }
        // The waist, open to the gun deck between its gangways, with the boats on their beams.
        let (w0, w1) = waist, w = b * 0.27
        box(w0, w1, -w, w, .oak, ink: 0.55, fine: 3); box(w0 + 0.2, w1 - 0.2, -w + 0.2, w - 0.2, .dark, ink: 0, fine: 2, alpha: 0.6)
        for i in 0..<6 { let x = w0 + (w1 - w0) * (Float(i) + 0.5) / 6; bar([x, -w], [x, w], 0.32, nil, .oak, ink: 0.3, fine: 1.0) }
        both { boat((w0 + w1) / 2, w * 0.42, (w1 - w0) * 0.36, w * 0.34); for i in 0..<5 { let x = w0 + (w1 - w0) * (Float(i) + 0.5) / 5; bar([x, w + 0.15], [x, b * 0.47], 0.36, 0.28, .barrel, ink: 0.35, fine: 0.8); box(x - 0.3, x + 0.3, w + 0.05, w + 0.75, .oak, fine: 0.7) } }
        // Capstan, gratings, companionways, the wheel.
        for x in [w1 + 1.6, w0 - 2.6] { box(x - 0.8, x + 0.8, -0.9, 0.9, .oak, ink: 0.35, bevel: 0.05, tall: 0.2, fine: 1.4); hatch(5, from: ([x - 0.75, -0.8], [x - 0.75, 0.8]), to: ([x + 0.75, -0.8], [x + 0.75, 0.8]), .hole, wide: 0.12, fine: 0.35) }
        let tail = -bow, qx = quarter
        fill(whole([qx, b * 0.45, qx, b * 0.45, tail * 0.80, b * 0.40, tail * 0.955, b * 0.31, tail * 0.955, b * 0.31]), .teak, ink: 0.6, bevel: 0.10, tall: 1.4, fine: 3)
        hatch(Int(b / 0.55), from: ([qx - 0.3, -b * 0.36], [qx - 0.3, b * 0.36]), to: ([tail * 0.93, -b * 0.30], [tail * 0.93, b * 0.30]), fine: 0.4)
        if let p = poop { fill(whole([p, b * 0.40, p, b * 0.40, tail * 0.955, b * 0.31, tail * 0.955, b * 0.31]), .teak, ink: 0.6, bevel: 0.10, tall: 1.6, fine: 3) }
        bar([qx - 1.6, -0.75], [qx - 1.6, 0.75], 0.22, nil, .oak, ink: 0.5, aloft: (0.6, 0.6), fine: 1.2)
        // The gallery at the stern, its lanterns, its colours.
        fill(whole([tail * 0.95, b * 0.33, tail * 0.95, b * 0.33, tail * 1.0, b * 0.29, tail * 1.0, b * 0.29]), stripe, ink: 0.8, glow: 0.3, bevel: 0.15, fine: 2)
        for y: Float in [-b * 0.2, 0, b * 0.2] { disc(tail * 1.0, y, 0.32, .lamp, ink: 0.3, glow: 1.4, dome: 1.4, fine: 1.0) }
        var dice = StrataCore.Dice(UInt32(guns * 10 + rows), 8)
        for _ in 0..<(guns * 2) { let x = dice.uniform(tail * 0.85, bow * 0.78), y = dice.uniform(-0.36, 0.36) * b; if x < w0 - 0.5 || x > w1 + 0.5 || abs(y) > w + 0.4 { man(x, y, turn: dice.uniform(-3, 3)) } }
        // The masts: shrouds down to the sides, then three sails on each, the higher the smaller.
        for (k, x) in masts.enumerated() {
            on(.fixed, x, 0, wreck: (k == 1 ? 1.1 : k == 0 ? -0.7 : 0.5, -2 + 2 * Float(k), k == 1 ? b * 0.4 : -b * 0.2), gone: k == 2) {
                both { for j in 0..<5 { line([[x - 0.5 - 0.75 * Float(j), b * 0.475], [x, 0.2]], .rope, ink: 0.13, wide: 0.07, fine: 0.9) } }
                let wide = sails[k]
                on(.aim, x, 0, a: 0.85) {
                    sail(x + 0.6, wide, belly: wide * 0.15, from: 5, to: 5 + wide * 0.42, ink: 0.75)
                    sail(x + 0.2, wide * 0.78, belly: wide * 0.13, from: 6 + wide * 0.42, to: 6 + wide * 0.92, ink: 0.85)
                    sail(x - 0.2, wide * 0.52, belly: wide * 0.085, from: 7 + wide * 0.92, to: 7 + wide * 1.2, ink: 0.95)
                }
                mast(x - 0.35, 0, b * 0.026, top: 40)
                if k == 1 { streamer(x - 0.4, 0, b * 0.75, b * 0.07) }
            }
        }
        // The spanker, along the ship behind the mizzen, and two jibs before the foremast.
        let m = masts[2]
        on(.aim, m, 0, a: 0.35) { on(.fixed, m, 0, gone: true) { fore([m - 0.4, 0], [m - 0.4 - b * 0.95, 0], bulge: b * 0.10, to: 14) } }
        on(.aim, bow, 0, a: 0.2) { on(.fixed, bow, 0, gone: true) { fore([bow + b * 0.80, 0], [masts[0] + 1.6, 0], bulge: b * 0.09, to: 12); fore([bow + b * 0.45, 0], [masts[0] + 0.9, 0], bulge: b * 0.07, to: 10) } }
        streamer(tail * 1.0, 0, b * 0.6, b * 0.20)
    }
    /// A sail set along the ship, from its luff to its clew, full to one side.
    private func fore(_ a: Spot, _ c: Spot, bulge: Float, to high: Float) {
        let n = 8, o = (0...n).map { i -> Spot in let t = Float(i) / Float(n), p = simd_mix(a, c, Spot(repeating: t)); return p + Spot(0, bulge * 4 * t * (1 - t) * (0.6 + 0.4 * t)) } + (0...n).reversed().map { i -> Spot in let t = Float(i) / Float(n); return simd_mix(a, c, Spot(repeating: t)) + Spot(0, bulge * 1.2 * t * (1 - t) - 0.10) }
        fall(o, from: 2, to: high)
        fill(o, .canvas, ink: 0.7, tilt: [0, 1.0], fine: 2.4)
    }
    private func boat(_ x: Float, _ y: Float, _ a: Float, _ b: Float) {
        fill(smoothed([[x + a, y], [x + a, y], [x + a * 0.6, y + b * 0.75], [x - a * 0.4, y + b], [x - a, y + b * 0.7], [x - a, y + b * 0.7], [x - a, y - b * 0.7], [x - a, y - b * 0.7], [x - a * 0.4, y - b], [x + a * 0.6, y - b * 0.75]], 3), .white, ink: 0.55, bevel: b * 0.12, tall: 0.5, fine: b * 2)
        fill(smoothed([[x + a * 0.84, y], [x + a * 0.84, y], [x + a * 0.5, y + b * 0.58], [x - a * 0.4, y + b * 0.78], [x - a * 0.9, y + b * 0.5], [x - a * 0.9, y - b * 0.5], [x - a * 0.4, y - b * 0.78], [x + a * 0.5, y - b * 0.58]], 3), .oak, fine: b * 1.4)
        for t: Float in [-0.55, -0.1, 0.35] { line([[x + a * t, y - b * 0.7], [x + a * t, y + b * 0.7]], .plank, wide: b * 0.2, fine: b * 0.5, for: .real) }
    }

    func galleon() {
        // The beak before the bows.
        fill(whole([24.6, 0.15, 23.5, 0.55, 18.0, 1.9, 18.0, 1.9]), .oak, ink: 0.8, bevel: 0.12, stands: 3, fine: 3)
        rigged([19.0, 0, 18.2, 2.2, 16.0, 4.0, 10.0, 5.3, 0, 5.5, -9.0, 5.0, -15.0, 4.1, -19.0, 3.0, -19.0, 3.0, -19.0, 0], beam: 11, high: 5, guns: 9, rows: 2, ports: (-13, 12), masts: [11.5, 0.8, -10.5], sails: [15, 18.5, 11], waist: (3.4, 9.4), quarter: -3.6, poop: -11.8, stripe: .badge)
    }
    func frigate() {
        rigged([23.0, 0, 22.4, 1.8, 20.5, 3.7, 16.0, 5.3, 8.0, 6.0, -8.0, 6.0, -17.0, 5.2, -23.0, 3.7, -23.0, 3.7, -23.0, 0], beam: 12, high: 5.5, guns: 14, rows: 1, ports: (-18, 17), masts: [14.0, -0.5, -14.0], sails: [19.5, 22.5, 15], waist: (2.4, 11.0), quarter: -4.6, poop: nil, stripe: .white)
    }
    func shipOfTheLine() {
        rigged([28.0, 0, 27.3, 2.7, 25.0, 5.2, 19.5, 7.2, 10.0, 7.9, -10.0, 7.9, -21.0, 6.9, -28.0, 5.0, -28.0, 5.0, -28.0, 0], beam: 15.8, high: 8, guns: 16, rows: 3, ports: (-22, 21), masts: [17.0, -0.5, -17.0], sails: [24.5, 28.5, 19], waist: (2.8, 13.0), quarter: -5.0, poop: -18.6, stripe: .straw)
    }

    // Of steel.

    /// A turret with so many guns side by side. rest: which way it lies when it cannot bear, 0 ahead or .pi astern.
    private func turret(_ x: Float, _ y: Float = 0, _ size: Float, guns: Int, long: Float, bore: Float, rest: Float = 0, arc: Float = 2.45, _ made: Made = .navy, tall: Float? = nil, flat: Bool = false) {
        if size > 5 { mark(x, y, size * 0.42, fine: size * 2.6) }
        disc(x, y, size * 0.52, made, ink: 0.35, tall: size * 0.12, fine: size * 0.5)
        on(.aim, x, y, a: arc, phase: rest, wreck: (0.35, 0, size * 0.12)) { place(x, y) {
            on(.recoil, a: long * 0.10) { for i in 0..<guns {
                let g = (Float(i) - Float(guns - 1) / 2) * min(size * 0.27, bore * 4)
                bar([size * 0.3, g], [size * 0.55 + long * 0.45, g], bore * 1.7, bore * 1.4, .barrel, ink: 0.6, aloft: (size * 0.12, size * 0.15), fine: size * 0.8)
                bar([size * 0.55 + long * 0.45, g], [size * 0.55 + long, g], bore * 1.2, bore, .barrel, ink: 1.05, aloft: (size * 0.15, size * 0.2), fine: size * 2.6)
                line([[size * 0.55 + long, g - bore * 0.5], [size * 0.55 + long, g + bore * 0.5]], .hole, ink: 2.0, wide: bore * 0.4, fine: size * 0.35)
            } }
            let w = flat ? size * 0.36 : size * 0.44 + size * 0.05 * Float(guns - 1)
            fill(whole([size * 0.62, w * 0.62, size * 0.62, w * 0.62, size * 0.30, w, -size * 0.45, w, -size * 0.66, w * 0.6, -size * 0.66, w * 0.6]), made, ink: 1.0, bevel: size * 0.05, tall: tall ?? size * 0.28, fine: size * 2.6)
            fill(whole([size * 0.62, w * 0.62, size * 0.62, w * 0.62, size * 0.30, w, size * 0.22, w * 0.55, size * 0.22, w * 0.55]), made, ink: 0.2, tilt: [0.8, 0], fine: size * 0.35)
            if size > 5 { both { box(-size * 0.42, -size * 0.30, w * 0.92, w * 1.25, made, ink: 0.3, fine: size * 0.2) }; line([[-size * 0.60, -w * 0.55], [-size * 0.60, w * 0.55]], .badge, ink: 0.9, wide: size * 0.07, fine: size * 0.35) }
        } }
    }
    private func funnel(_ x: Float, _ y: Float = 0, _ a: Float, _ b: Float, tall: Float) {
        fill(oval(x, y, a, b, 26), .navy, ink: 0.95, bevel: min(a, b) * 0.14, tall: tall, fine: b * 2)
        fill(oval(x, y, a * 0.78, b * 0.74, 22), .engine, ink: 0.6, glow: 0.7, fine: b * 3.2)
        line([[x - a * 0.7, y], [x + a * 0.7, y]], .iron, wide: b * 0.12, fine: b * 0.5, for: .real)
        line([[x, y - b * 0.7], [x, y + b * 0.7]], .iron, wide: b * 0.12, fine: b * 0.5, for: .real)
    }
    /// Small guns in an open tub.
    private func tub(_ x: Float, _ y: Float, _ r: Float, rest: Float, barrels: Int = 2, _ made: Made = .navy) {
        disc(x, y, r, made, ink: 0.45, bevel: r * 0.14, tall: r * 0.5, fine: r * 2); disc(x, y, r * 0.78, .deck, ink: 0, fine: r)
        on(.aim, x, y, a: 1.5, phase: rest) { place(x, y) {
            for i in 0..<barrels { let g = (Float(i) - Float(barrels - 1) / 2) * r * 0.42; bar([0, g], [r * 1.35, g], r * 0.14, nil, .barrel, ink: 0.7, aloft: (r * 0.3, r * 0.3), fine: r * 0.7) }
            box(-r * 0.4, r * 0.25, -r * 0.42, r * 0.42, made, ink: 0.35, tall: r * 0.3, fine: r * 0.8)
        } }
    }
    /// A storey: rounded at the corners, on what is below it.
    private func deckhouse(_ x0: Float, _ x1: Float, _ w: Float, tall: Float, _ made: Made = .navy, nose: Float = 0.3, ink: Float = 0.7) {
        let d = min(w, x1 - x0) * nose
        fill(whole([x1, w - d, x1 - d, w, x0 + d, w, x0, w - d]), made, ink: ink, bevel: min(w, x1 - x0) * 0.04, tall: tall, fine: min(w * 2, x1 - x0) * 0.8)
    }
    private func steelHull(_ half: [Float], deck: Made, high: Float, smooth: Int = 5) {
        let o = whole(half, smooth: smooth)
        shadow(o, to: high)
        fill(o, .navy, ink: 1.15, bevel: 0.5, fine: 99)
        let w = (half.enumerated().filter { $0.offset % 2 == 1 }.map(\.element).max()!), k = 1 - 0.55 / w
        let inner = o.map { Spot($0.x * (1 - 1.1 / half[0]), $0.y * k) }
        fill(inner, deck, ink: 0.25, fine: 8)
        // Planks or plates.
        for i in 1..<9 { let y = w * k * (Float(i) / 4.5 - 1), on = inner.indices.compactMap { j -> Float? in let a = inner[j], b = inner[(j + 1) % inner.count]; return (a.y - y) * (b.y - y) < 0 ? a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y) : nil }; if let a = on.min(), let b = on.max() { line([[a + 1, y], [b - 1, y]], .dark, wide: 0.10, fine: 0.5, for: .day, alpha: 0.35) } }
    }
    /// Anchors, chains, capstans, the breakwater; and its house's bands across the deck, by which its own aircraft know it.
    private func foredeck(_ bow: Float, _ w: Float, bands: [(Float, Float)]) {
        both { line([[bow * 0.93, w * 0.06], [bow * 0.80, w * 0.14], [bow * 0.74, w * 0.16]], .iron, ink: 0.3, wide: 0.35, fine: 1.2); disc(bow * 0.74, w * 0.17, w * 0.065, .iron, ink: 0.4, dome: 1, tall: 0.4, fine: w * 0.15) }
        line([[bow * 0.64, -w * 0.62], [bow * 0.69, 0], [bow * 0.64, w * 0.62]], .navy, ink: 0.4, wide: 0.4, fine: w * 0.2)
        for (x, half) in bands { for k: Float in [0, 1] { box(x - 1.1 * w * 0.12 - k * w * 0.30, x + 1.1 * w * 0.12 - k * w * 0.30, -half, half, .badge, ink: 0, glow: 0.75, fine: w * 0.3) } }
    }

    func dreadnought() {
        // Net booms folded along the sides, and the secondary guns in their casemates.
        steelHull([80, 0, 77, 2.2, 66, 6.2, 48, 10.2, 25, 12.3, -20, 12.5, -48, 11.2, -66, 8.4, -76, 4.4, -80, 0], deck: .teak, high: 7)
        foredeck(80, 12.5, bands: [(56, 7.4), (-68, 6.4)])
        both {
            for i in 0..<9 { let x = -44 + 11 * Float(i); bar([x, 12.0 - 0.0004 * x * x], [x + 9, 12.0 - 0.0004 * (x + 9) * (x + 9)], 0.35, nil, .iron, ink: 0.18, fine: 1.4) }
            for x: Float in [30, 22, 14, -14, -22, -30] { on(.aim, x, 9.6, a: 1.2, phase: .pi / 2) { bar([x, 9.6], [x + 6.2, 9.6], 0.6, 0.4, .barrel, ink: 0.7, aloft: (0.6, 0.6), fine: 2.6) }; box(x - 2, x + 2, 6.8, 9.9, .navy, ink: 0.4, bevel: 0.2, tall: 0.6, fine: 3) }
        }
        deckhouse(-34, 36, 7.4, tall: 2.6, nose: 0.35)
        box(-32, 34, -6.4, 6.4, .teak, ink: 0, fine: 4, alpha: 0.8)
        turret(58 - 6, 0, 9, guns: 2, long: 11, bore: 0.9); turret(38, 0, 9, guns: 2, long: 11, bore: 0.9, tall: 5)
        turret(-4, 0, 9, guns: 2, long: 10, bore: 0.9, rest: .pi / 2, arc: 1.1)
        turret(-40, 0, 9, guns: 2, long: 11, bore: 0.9, rest: .pi, tall: 5); turret(-56, 0, 9, guns: 2, long: 11, bore: 0.9, rest: .pi)
        // Conning tower, bridge, a tripod with its fighting top; the funnels; the boats between them.
        deckhouse(25, 32, 4.2, tall: 3); deckhouse(22, 27, 6.6, tall: 2.4); fill(whole([26.6, 5.8, 26.6, 5.8, 25.6, 6.0, 25.6, 6.0]), .glass, fine: 1.2)
        funnel(14, 0, 3.6, 2.5, tall: 8); funnel(-17, 0, 3.2, 2.4, tall: 8)
        both { boat(4.6, 4.6, 4.2, 1.2); boat(-13, 5.4, 4.6, 1.3); boat(-24, 4.6, 4.0, 1.2); disc(9.5, 5.2, 1.0, .navy, ink: 0.4, dome: 0.6, tall: 1, fine: 1.8) }
        both { bar([20, 0], [12.5, 3.4], 0.55, nil, .iron, ink: 0.35, aloft: (8, 1), fine: 2) }
        disc(20.5, 0, 2.3, .navy, ink: 0.8, bevel: 0.3, tall: 7, fine: 4); disc(20.5, 0, 1.0, .steel, ink: 0.5, glow: 0.8, dome: 1, tall: 1, fine: 1.8)
        disc(-27, 0, 1.9, .navy, ink: 0.7, bevel: 0.3, tall: 7, fine: 3.4)
        streamer(-78, 0, 9, 3)
    }

    func battleship() {
        steelHull([125.5, 0, 119, 2.2, 100, 5.4, 70, 11.0, 35, 16.2, 0, 18, -40, 17.6, -80, 14.4, -108, 10.0, -122, 6.6, -125.5, 3.2, -125.5, 0], deck: .teak, high: 9)
        foredeck(125.5, 16, bands: [(96, 4.6), (-112, 7.0)])
        deckhouse(-46, 42, 11.5, tall: 3, nose: 0.4); deckhouse(-34, 34, 8.6, tall: 3, nose: 0.4)
        turret(68, 0, 15, guns: 3, long: 16, bore: 1.3); turret(46, 0, 15, guns: 3, long: 16, bore: 1.3, tall: 7); turret(-64, 0, 15, guns: 3, long: 16, bore: 1.3, rest: .pi)
        both { for x: Float in [26, 13, 0, -13, -26] { turret(x, 11.8, 5.4, guns: 2, long: 4.4, bore: 0.5, rest: .pi / 2, arc: 1.4, tall: 1.6) } }
        both { for (x, y, r): (Float, Float, Float) in [(34, 7.6, 1.9), (-38, 7.2, 1.9), (6.5, 7.4, 1.7), (-7, 7.4, 1.7), (-48, 9.6, 1.9), (85, 4.2, 1.7), (-84, 9.6, 1.9), (-96, 7.6, 1.7)] { tub(x, y, r, rest: .pi / 2, barrels: 4) } }
        // The tower, its bridges, its directors; two funnels; the after control.
        deckhouse(18, 32, 5.6, tall: 6); deckhouse(20, 29, 4.0, tall: 5); fill(whole([28.7, 2.8, 28.7, 2.8, 27.4, 3.6, 27.4, 3.6]), .glass, fine: 1.4)
        on(.aim, 24, 0) { disc(24, 0, 2.4, .navy, ink: 0.7, bevel: 0.3, tall: 5, fine: 4); bar([24.6, -4.4], [24.6, 4.4], 1.1, nil, .steel, ink: 0.7, aloft: (2, 2), fine: 2.6) }
        funnel(9, 0, 4.4, 3.0, tall: 8); funnel(-14, 0, 4.4, 3.0, tall: 8)
        deckhouse(-32, -23, 4.6, tall: 5); on(.aim, -28, 0, a: 2.6, phase: .pi) { disc(-28, 0, 2.0, .navy, ink: 0.6, bevel: 0.3, tall: 4, fine: 3.4); bar([-27.5, -3.6], [-27.5, 3.6], 0.9, nil, .steel, ink: 0.6, aloft: (2, 2), fine: 2.2) }
        both { boat(-3, 5.6, 4.4, 1.4) }
        // Two catapults on the quarterdeck, a seaplane on one of them, the crane.
        both { on(.fixed, -104, 6.4) { bar([-94, 6.2], [-113, 6.2], 1.5, nil, .iron, ink: 0.6, aloft: (1, 1), fine: 2.6) } }
        place(-103, 6.2, turn: .pi) { seaplane() }
        bar([-122, 0], [-113.5, 0], 0.9, 0.5, .steel, ink: 0.6, aloft: (1, 5), fine: 2.4)
        streamer(-122, 0, 12, 4)
    }
    private func seaplane() {
        fill(smoothed([[4.2, 0], [3.4, 0.7], [0, 0.75], [-4.4, 0.25], [-4.4, -0.25], [0, -0.75], [3.4, -0.7]], 3), .silver, ink: 0.5, dome: 1.6, tall: 1.4, fine: 2)
        fill(whole([2.0, 0.4, 1.9, 5.6, 1.2, 6.2, 0.2, 6.0, 0.1, 0.4]), .silver, ink: 0.7, bevel: 0.2, tall: 1.2, fine: 2.6)
        fill(whole([-3.4, 0.2, -3.5, 1.9, -4.4, 1.9, -4.4, 0.2]), .silver, ink: 0.4, bevel: 0.1, tall: 0.6, fine: 1.6)
        both { fill([[1.8, 4.2], [1.8, 5.2], [0.3, 5.2], [0.3, 4.2]], .badge, ink: 0, glow: 0.8, fine: 1.2) }
    }

    func cruiser() {
        steelHull([92.5, 0, 88, 1.5, 74, 4.0, 50, 7.4, 20, 9.4, -30, 9.5, -62, 8.0, -82, 5.6, -91, 3.0, -92.5, 0], deck: .teak, high: 7)
        foredeck(92.5, 9.5, bands: [(74, 3.4), (-84, 4.2)])
        deckhouse(-40, 36, 6.4, tall: 2.6, nose: 0.4)
        turret(56, 0, 9.5, guns: 3, long: 9.5, bore: 0.7); turret(41, 0, 9.5, guns: 3, long: 9.5, bore: 0.7, tall: 4.6); turret(-52, 0, 9.5, guns: 3, long: 9.5, bore: 0.7, rest: .pi)
        both { for x: Float in [20, 8, -4, -30] { turret(x, 6.6, 3.8, guns: 2, long: 3.2, bore: 0.35, rest: .pi / 2, arc: 1.4, tall: 1.2) }; for (x, y): (Float, Float) in [(30, 4.8), (-37, 4.6), (-13, 6.8), (-66, 5.4)] { tub(x, y, 1.4, rest: .pi / 2, barrels: 4) } }
        deckhouse(20, 31, 4.4, tall: 5); deckhouse(22, 29, 3.0, tall: 4); fill(whole([28.7, 2.1, 28.7, 2.1, 27.6, 2.7, 27.6, 2.7]), .glass, fine: 1.2)
        on(.aim, 24.5, 0) { disc(24.5, 0, 1.6, .navy, ink: 0.7, bevel: 0.2, tall: 4, fine: 2.8); bar([24.8, -2.8], [24.8, 2.8], 0.8, nil, .steel, ink: 0.6, fine: 1.8) }
        funnel(9.5, 0, 3.4, 2.3, tall: 7); funnel(-8, 0, 3.4, 2.3, tall: 7)
        both { boat(1, 3.9, 3.0, 0.95); bar([-14.5, 4.6], [-28, 4.6], 1.2, nil, .iron, ink: 0.5, aloft: (1, 1), fine: 2.2) }
        place(-21, -4.6, turn: -.pi / 2 + 0.2, scale: 0.8) { seaplane() }
        deckhouse(-38, -31, 3.0, tall: 3.4); disc(-34, 0, 1.4, .navy, ink: 0.6, bevel: 0.2, tall: 3, fine: 2.4)
        streamer(-90, 0, 8, 2.6)
    }

    func destroyer() {
        steelHull([57.5, 0, 54, 1.1, 44, 2.8, 28, 4.8, 8, 5.9, -20, 5.9, -42, 5.0, -54, 3.4, -57.5, 2.0, -57.5, 0], deck: .deck, high: 4.5)
        foredeck(57.5, 6, bands: [(49, 1.7), (-49.5, 3.1)])
        deckhouse(-33, 26, 3.0, tall: 2.2, nose: 0.4)
        turret(38, 0, 5.2, guns: 1, long: 4.6, bore: 0.42); turret(29.5, 0, 5.2, guns: 1, long: 4.6, bore: 0.42, tall: 2.8)
        turret(-22, 0, 5.2, guns: 1, long: 4.6, bore: 0.42, rest: .pi, tall: 2.8); turret(-31, 0, 5.2, guns: 1, long: 4.6, bore: 0.42, rest: .pi, tall: 2.8); turret(-39.5, 0, 5.2, guns: 1, long: 4.6, bore: 0.42, rest: .pi)
        deckhouse(17, 25, 3.4, tall: 3); deckhouse(18, 23, 2.4, tall: 2.6); fill(whole([22.8, 1.7, 22.8, 1.7, 21.9, 2.2, 21.9, 2.2]), .glass, fine: 1.0)
        on(.aim, 19.6, 0) { disc(19.6, 0, 1.1, .navy, ink: 0.6, bevel: 0.15, tall: 2.6, fine: 2); bar([19.8, -1.8], [19.8, 1.8], 0.5, nil, .steel, ink: 0.5, fine: 1.2) }
        funnel(11, 0, 2.3, 1.5, tall: 5); funnel(-2, 0, 2.3, 1.5, tall: 5)
        // Five torpedo tubes on a turntable, twice.
        for x: Float in [4.6, -9.4] { on(.aim, x, 0, a: 1.2, phase: .pi / 2, wreck: (0.6, 0, 0)) {
            disc(x, 0, 1.6, .navy, ink: 0.4, tall: 0.8, fine: 2)
            for i in 0..<5 { let y = (Float(i) - 2) * 0.66; bar([x - 3.6, y], [x + 3.6, y], 0.58, nil, .steel, ink: 0.55, aloft: (0.6, 0.6), fine: 1.6); fill(oval(x + 3.6, y, 0.16, 0.26, 10), .red, ink: 0, glow: 1.2, fine: 0.8) }
        } }
        both { for (x, y): (Float, Float) in [(14, 4.0), (-15.6, 3.9), (0.8, 4.4)] { tub(x, y, 1.15, rest: .pi / 2) }; boat(8.5, 4.5, 2.6, 0.7) }
        // Depth charges on their rails astern.
        both { line([[-48, 2.2], [-57, 1.8]], .iron, ink: 0.3, wide: 1.0, fine: 1.2); for i in 0..<9 { bar([-48.6 - 0.95 * Float(i), 1.75 - 0.04 * Float(i)], [-48.6 - 0.95 * Float(i), 2.6 - 0.04 * Float(i)], 0.7, nil, .grey, ink: 0.3, fine: 0.8) } }
        streamer(-56, 0, 6, 2)
    }

    func torpedoBoat() {
        let o = whole([12.5, 0, 11.6, 0.8, 9.0, 1.9, 4.0, 2.75, -4.0, 2.9, -12.3, 2.6, -12.3, 2.6], smooth: 4)
        shadow(o, to: 1.6)
        fill(o, .grey, ink: 1.1, bevel: 0.18, fine: 99)
        fill(o.map { Spot($0.x * 0.965, $0.y * 0.92) }, .deck, ink: 0.3, fine: 3)
        box(8.0, 8.7, -1.6, 1.6, .badge, ink: 0, glow: 0.8, fine: 1.0)
        deckhouse(-1.4, 4.8, 1.55, tall: 1.0, .grey, nose: 0.4, ink: 0.8); fill(whole([1.6, 1.25, 1.6, 1.25, -1.2, 1.35, -1.2, 1.35]), .dark, ink: 0.5, fine: 1.4)
        fill(whole([2.1, 1.0, 2.1, 1.0, 1.6, 1.2, 1.6, 1.2]), .glass, ink: 0.4, fine: 0.7)
        man(0.7, 0.4); man(0.6, -0.5); man(-0.6, 0.7)
        // Two tubes a side, splayed outward.
        both { for (x, t): (Float, Float) in [(2.6, 0.14), (-6.6, 0.14)] { place(x, 2.28, turn: t) { bar([-2.9, 0], [2.9, 0], 0.62, nil, .steel, ink: 0.9, aloft: (0.4, 0.4), fine: 1.6); fill(oval(2.9, 0, 0.18, 0.28, 12), .red, ink: 0, glow: 1.6, fine: 0.7) } } }
        tub(-3.6, 0, 0.85, rest: 0, .grey); tub(6.6, 0, 0.75, rest: 0, .grey)
        both { fill([[-8.0, 0.35], [-8.0, 1.15], [-11.6, 1.15], [-11.6, 0.35]], .engine, ink: 0.5, bevel: 0.08, tall: 0.3, fine: 1.2) }
        streamer(-0.9, 0, 2.0, 0.6)
    }

    func submarine() {
        // The pressure hull just under the casing, half awash; the casing with its slots.
        let o = whole([36.5, 0, 34, 0.95, 27, 2.0, 14, 3.1, -8, 3.4, -22, 2.7, -31, 1.4, -36.5, 0.25], smooth: 4)
        shadow(o, to: 1.2)
        both { fill([[28.5, 1.4], [27.5, 3.9], [25.7, 3.9], [25.4, 1.6]], .grey, ink: 0.6, bevel: 0.1, fine: 2.4); fill([[-28.5, 1.4], [-29.5, 4.0], [-31.6, 4.0], [-31.4, 1.2]], .grey, ink: 0.6, bevel: 0.1, fine: 2.4) }
        fill(o, .grey, ink: 1.15, dome: 2.0, fine: 99)
        fill(whole([35, 0, 32, 0.75, 22, 1.35, 6, 1.75, -10, 1.75, -24, 1.15, -34, 0.2], smooth: 4), .dark, ink: 0.6, bevel: 0.12, tall: 0.6, fine: 3)
        both { for i in 0..<30 { let x = 29 - 1.9 * Float(i); box(x, x + 0.9, 0.55, 0.72, .hole, ink: 0, fine: 0.35) } }
        hatch(40, from: ([29, -0.4], [-30, -0.4]), to: ([29, 0.4], [-30, 0.4]), .oak, wide: 0.5, fine: 0.8, alpha: 0.5)
        box(17, 18, -1.35, 1.35, .badge, ink: 0, glow: 0.8, fine: 1.4)
        // The gun before the tower; the tower, its periscopes, its watch, the railed platform behind.
        turret(9.6, 0, 2.4, guns: 1, long: 3.8, bore: 0.24, .grey, tall: 0.8, flat: true)
        mark(0, 0, 2.2, fine: 6)
        fill(smoothed([[4.6, 0], [3.8, 1.05], [0.6, 1.5], [-2.6, 1.3], [-6.4, 0.95], [-6.4, 0.95], [-6.4, -0.95], [-6.4, -0.95], [-2.6, -1.3], [0.6, -1.5], [3.8, -1.05]], 3), .grey, ink: 1.0, bevel: 0.15, tall: 3, fine: 3)
        fill(smoothed([[3.9, 0], [3.1, 0.75], [0.6, 1.15], [-1.8, 0.95], [-1.8, 0.95], [-1.8, -0.95], [-1.8, -0.95], [0.6, -1.15], [3.1, -0.75]], 3), .hole, ink: 0.4, fine: 1.8)
        disc(0.2, 0, 0.32, .steel, ink: 0.5, glow: 1.4, dome: 1, tall: 2.5, fine: 0.9); disc(-0.9, 0, 0.26, .steel, ink: 0.5, glow: 1.4, dome: 1, tall: 2.5, fine: 0.9)
        man(2.6, 0.2); man(1.3, -0.6, turn: -1.2); man(1.1, 0.7, turn: 1.4)
        tub(-4.4, 0, 0.8, rest: .pi, .grey)
        box(-12.5, -9, -0.4, 0.4, .engine, ink: 0, fine: 0.8, alpha: 0.8, for: .heat)
        streamer(-6.2, 0, 2.2, 0.7)
    }

    func carrier() {
        steelHull([125, 0, 119, 3.4, 100, 8.6, 70, 12, -90, 12.5, -115, 9.5, -125, 5, -125, 0], deck: .deck, high: 6)
        both { for x: Float in [78, 66, 54, -20, -34, -48, -84, -96] { tub(x, 14.6, 2.3, rest: .pi / 2, barrels: 4) }; for x: Float in [92, -62, -73] { turret(x, 14.2, 4.4, guns: 1, long: 4, bore: 0.45, rest: .pi / 2, arc: 1.4) } }
        // The flight deck over all of it.
        let deck: [Spot] = [[121, -10], [123, -7], [123, 7], [121, 10], [104, 13.2], [-96, 14.6], [-119, 12.4], [-123, 8], [-123, -8], [-119, -12.4], [-96, -14.6], [104, -13.2]]
        fall(deck, from: 0, to: 14)
        shadow(deck, from: 0, to: 18)
        fill(deck, .teak, ink: 1.2, bevel: 0.6, fine: 99)
        hatch(80, from: ([120, -10], [-120, -10]), to: ([120, 10], [-120, 10]), wide: 0.10, fine: 0.9, alpha: 0.3)
        hatch(16, from: ([118, -12], [118, 12]), to: ([-118, -12], [-118, 12]), wide: 0.08, fine: 0.5, alpha: 0.3)
        deckLines(from: -112, to: 116, dash: 7)
        both { line([[116, 9.4], [-116, 10.4]], .white, ink: 0.35, wide: 0.45, fine: 3) }
        for x: Float in [70, 2, -68] { fill([[x - 7.2, -6.8], [x + 7.2, -6.8], [x + 7.2, 6.8], [x - 7.2, 6.8]], .deck, ink: 0.7, fine: 16); line([[x - 7.2, 0], [x + 7.2, 0]], .white, ink: 0.3, wide: 0.3, fine: 3) }
        for i in 0..<9 { let x = -112 + 6.4 * Float(i); line([[x, -11.6], [x, 11.6]], .steel, ink: 0.3, wide: 0.16, fine: 3, alpha: 0.8) }
        line([[-46, -12.6], [-46, 12.6]], .iron, ink: 0.35, wide: 0.5, fine: 3)
        for y: Float in [-4.6, 4.6] { line([[118, y], [84, y]], .iron, ink: 0.4, wide: 0.35, fine: 3) }
        for k: Float in [0, 1] { box(108 - 4 * k, 110 - 4 * k, -9.8, 9.8, .badge, ink: 0, glow: 0.8, fine: 3) }
        // The island, to starboard.
        deckhouse2(6, 44, 11.0, 16.6, tall: 5); deckhouse2(24, 40, 11.8, 15.8, tall: 5); deckhouse2(29, 38, 12.4, 15.2, tall: 4)
        fill(oval(16, 13.8, 6.2, 2.0, 26), .navy, ink: 0.9, bevel: 0.3, tall: 6, fine: 4); for x: Float in [12.8, 16, 19.2] { fill(oval(x, 13.8, 1.25, 1.35, 16), .engine, ink: 0.4, glow: 0.7, fine: 2.4) }
        on(.spin, 32, 13.8, a: 0.22) { bar([32, 11.2], [32, 16.4], 0.9, nil, .steel, ink: 0.8, aloft: (4, 4), fine: 2.4) }
        turret(50, 13.6, 5, guns: 2, long: 4.2, bore: 0.45, tall: 2.4); turret(1, 13.6, 5, guns: 2, long: 4.2, bore: 0.45, rest: .pi, tall: 2.4)
        streamer(24, 13.8, 8, 2.4)
    }
    private func deckhouse2(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, tall: Float, _ made: Made = .navy) {
        let d = min(y1 - y0, x1 - x0) * 0.22
        fill([[x0 + d, y0], [x1 - d, y0], [x1, y0 + d], [x1, y1 - d], [x1 - d, y1], [x0 + d, y1], [x0, y1 - d], [x0, y0 + d]], made, ink: 0.8, bevel: (y1 - y0) * 0.05, tall: tall, fine: (y1 - y0) * 2)
    }
    private func deckLines(from a: Float, to b: Float, dash: Float) { var x = a; while x < b { box(x, min(x + dash * 0.6, b), -0.28, 0.28, .white, ink: 0, glow: 0.6, fine: 9); x += dash } }

    func supercarrier() {
        // Hull and sponsons, then the great deck with its angled runway, bow to the right, landing from astern.
        steelHull([166, 0, 160, 4, 140, 11, 100, 18, -120, 20, -160, 17, -166, 10, -166, 0], deck: .deck, high: 8)
        let deck: [Spot] = [[164, -11], [165, 12], [150, 17], [120, 22], [96, 24], [84, 32], [-28, 36], [-66, 38], [-110, 36], [-122, 28], [-160, 22], [-163, -22], [-140, -26], [-122, -34], [-60, -40], [40, -41], [92, -35], [122, -20]]
        fall(deck, from: 0, to: 20)
        shadow(deck, from: 0, to: 22)
        fill(deck, .tarmac, ink: 1.25, bevel: 0.8, fine: 99)
        // Landing area: from the round-down over the port bow.
        let turn: Float = -0.157
        place(-150, 0, turn: turn) {
            for (y, end): (Float, Float) in [(-12.5, 176), (12.5, 214)] { line([[-8, y], [end, y]], .white, ink: 0.5, wide: 0.6, fine: 20) }
            var x: Float = -4; while x < 196 { box(x, x + 9, -0.5, 0.5, .lamp, ink: 0, glow: 0.55, fine: 3.4); x += 16 }
            for i in 0..<4 { line([[48 + 11 * Float(i), -15], [48 + 11 * Float(i), 15]], .steel, ink: 0.45, wide: 0.3, fine: 4) }
            for y: Float in [-9, -6, 6, 9] { box(-7, 5, y - 0.6, y + 0.6, .white, ink: 0, glow: 0.4, fine: 2.5) }
        }
        // Four catapults, their blast plates; four lifts; the bands of its house.
        for (x, y, t): (Float, Float, Float) in [(112, -5, -0.04), (112, 9.5, 0.02), (28, -27, -0.10), (20, -36, -0.07)] { place(x, y, turn: t) {
            line([[-45, 0], [47, 0]], .iron, ink: 0.55, wide: 0.7, fine: 4); line([[-45, 0], [47, 0]], .hole, wide: 0.22, fine: 0.8, for: .day)
            box(-55, -51, -4.2, 4.2, .steel, ink: 0.5, fine: 5)
        } }
        for (x, y): (Float, Float) in [(58, 27.5), (24, 30), (-88, 31.5), (-84, -31.5)] { box(x - 12, x + 12, y - 6.8, y + 6.8, .deck, ink: 0.7, bevel: 0.3, fine: 9) }
        line([[150, 14], [96, 19.5], [80, 21], [-96, 24]], .red, ink: 0.3, wide: 0.45, fine: 3); line([[150, -14], [120, -15]], .red, ink: 0.3, wide: 0.45, fine: 3)
        for k: Float in [0, 1] { box(153 - 5.5 * k, 156 - 5.5 * k, -10.5, 11.5, .badge, ink: 0, glow: 0.8, fine: 4) }
        // The island, its masts, its radars.
        deckhouse2(-52, -18, 24.5, 34, tall: 9); deckhouse2(-46, -22, 25.8, 33, tall: 7); deckhouse2(-36, -24, 26.8, 32, tall: 5)
        fill([[-22.4, 26.4], [-21.6, 26.4], [-21.6, 32.4], [-22.4, 32.4]], .glass, ink: 0.4, fine: 1.4)
        disc(-43, 29.4, 2.6, .white, ink: 0.6, dome: 1.4, tall: 4, fine: 4); disc(-37.5, 30.6, 1.5, .white, ink: 0.5, dome: 1.4, tall: 4, fine: 2.6)
        on(.spin, -30, 29.4, a: 0.18) { bar([-30, 25.4], [-30, 33.4], 1.6, nil, .steel, ink: 0.9, aloft: (6, 6), fine: 3.4) }
        for (x, y): (Float, Float) in [(-126, 29.5), (-126, -34.5), (103, 26), (103, -32.5)] { tub(x, y, 2.6, rest: y > 0 ? .pi / 2 : -.pi / 2, barrels: 1) }
        // Its aircraft, wing by wing along the edges.
        aboard {
            for i in 0..<6 { place(116 - 17 * Float(i), 15.5 + 0.5 * Float(i), turn: -2.45) { jet() } }
            for i in 0..<4 { place(-104 - 14 * Float(i), 17.5 - Float(i), turn: -2.5) { jet() } }
            for i in 0..<4 { place(-108 - 13 * Float(i), -15.5 + 1.5 * Float(i), turn: 2.5) { jet() } }
            place(-66, 30, turn: -1.9) { gunship() }; place(3, 23, turn: -2.6) { strikeJet() }
        }
        streamer(-30, 29.4, 12, 3.4)
    }

    func landingCraft() {
        let o: [Spot] = [[4.6, -1.62], [4.6, 1.62], [-4.9, 1.65], [-5.5, 1.35], [-5.5, -1.35], [-4.9, -1.65]]
        shadow(o, to: 1.6)
        // The ramp it lets down; the well full of men; the coxswain astern.
        box(4.5, 5.7, -1.15, 1.15, .grey, ink: 0.8, tilt: [0.8, 0], fine: 2); hatch(5, from: ([4.55, -1.1], [4.55, 1.1]), to: ([5.65, -1.1], [5.65, 1.1]), .dark, wide: 0.05, fine: 0.25)
        fill(o, .grey, ink: 1.1, bevel: 0.08, fine: 99)
        box(-2.3, 4.5, -1.32, 1.32, .plank, ink: 0.5, fine: 2.2); hatch(9, from: ([-2.3, -1.3], [-2.3, 1.3]), to: ([4.5, -1.3], [4.5, 1.3]), fine: 0.3)
        for i in 0..<10 { for j in 0..<3 { man(3.9 - 0.64 * Float(i) + 0.1 * Float(j), -0.85 + 0.85 * Float(j), turn: 0.12 * Float((i * 3 + j) % 5 - 2), .tunic, helmet: .olive) } }
        box(-4.6, -2.6, -0.75, 0.75, .engine, ink: 0.5, bevel: 0.05, tall: 0.4, fine: 1.4); box(-3.4, -2.4, 0.80, 1.45, .hole, ink: 0.4, fine: 0.9); man(-2.95, 1.12, .tunic, helmet: .olive)
        both { on(.aim, -4.5, 1.1) { bar([-4.6, 1.1], [-3.2, 1.1], 0.07, nil, .barrel, ink: 0.8, aloft: (0.4, 0.4), fine: 1.0) }; line([[3.8, 1.52], [1.0, 1.54]], .badge, ink: 0.9, wide: 0.14, fine: 0.9) }
        streamer(-5.3, 0, 1.4, 0.5)
    }

    private func pad(_ x: Float, _ r: Float) {
        line(oval(x, 0, r, r, 36), .white, ink: 0.55, wide: 0.35, fine: r * 1.6, closed: true)
        for y: Float in [-r * 0.28, r * 0.28] { line([[x - r * 0.42, y], [x + r * 0.42, y]], .white, ink: 0.5, wide: 0.5, fine: 3) }
        line([[x, -r * 0.28], [x, r * 0.28]], .white, ink: 0.5, wide: 0.5, fine: 3)
    }
    private func cells(_ x: Float, _ n: (Int, Int), _ d: Float) {
        let (a, b) = (Float(n.0) * d / 2, Float(n.1) * d / 2)
        box(x - a - 0.4, x + a + 0.4, -b - 0.4, b + 0.4, .deck, ink: 0.7, bevel: 0.1, tall: 0.4, fine: 4)
        for i in 0..<n.0 { for j in 0..<n.1 { box(x - a + d * Float(i) + d * 0.12, x - a + d * Float(i) + d * 0.88, -b + d * Float(j) + d * 0.12, -b + d * Float(j) + d * 0.88, .navy, ink: 0.35, fine: d * 1.1) } }
    }

    func missileDestroyer() {
        steelHull([77.5, 0, 73, 2.2, 60, 5.2, 42, 8.2, 15, 9.9, -40, 9.8, -65, 8.8, -77.5, 7.6, -77.5, 7.6, -77.5, 0], deck: .deck, high: 7)
        foredeck(77.5, 10, bands: [(66, 2.8)])
        turret(51, 0, 5.4, guns: 1, long: 6.6, bore: 0.45)
        cells(38, (4, 8), 1.35)
        // The deckhouse with its flat radar faces, bridge, mast; two pairs of stacks; the hangars; the pad.
        fill(whole([31.5, 3.2, 27.5, 7.4, 10, 8.2, 8, 6.6]), .navy, ink: 0.95, bevel: 0.5, tall: 6, fine: 9); fill(whole([29.4, 2.4, 26.2, 5.8, 14, 6.4, 13, 5.0]), .navy, ink: 0.6, bevel: 0.3, tall: 4, fine: 7)
        fill(whole([29.0, 2.2, 26.2, 5.4, 25.2, 5.2, 27.9, 2.0]), .glass, ink: 0.4, fine: 2)
        both { fill([[30.2, 3.6], [28.2, 6.4], [27.2, 5.7], [29.3, 3.0]], .steel, ink: 0.5, glow: 0.4, tilt: [0.8, 0.8], fine: 2.6) }
        disc(20.5, 0, 1.9, .white, ink: 0.6, dome: 1.3, tall: 3, fine: 3); both { bar([18, 0], [14, 3.4], 0.5, nil, .iron, ink: 0.4, fine: 2) }; bar([18.4, 0], [13.6, 0], 0.7, 0.4, .iron, ink: 0.6, aloft: (5, 9), fine: 2)
        on(.spin, 17.6, 0, a: 0.3) { bar([17.6, -2.0], [17.6, 2.0], 0.6, nil, .steel, ink: 0.7, aloft: (4, 4), fine: 1.8) }
        deckhouse(-4, 7, 6.2, tall: 3); both { fill(oval(2.4, 2.6, 2.0, 1.3, 18), .engine, ink: 0.7, glow: 0.6, tall: 2, fine: 2.6) }
        both { for k: Float in [0, 1] { place(-7.6 - 1.5 * k, 4.8, turn: .pi / 2 + 0.1) { for j in 0..<2 { bar([-2.4, 0.55 * Float(j)], [2.4, 0.55 * Float(j)], 0.5, nil, .grey, ink: 0.5, aloft: (0.6, 0.6), fine: 1.4) } } } }
        deckhouse(-26, -12, 6.6, tall: 4); both { fill(oval(-16, 2.8, 2.0, 1.3, 18), .engine, ink: 0.7, glow: 0.6, tall: 2, fine: 2.6) }; cells(-32, (4, 8), 1.2)
        deckhouse(-46, -37, 7.8, tall: 4); disc(-41, 0, 1.5, .white, ink: 0.5, dome: 1.3, tall: 2, fine: 2.6); on(.aim, -44, 4.6, a: 2.4, phase: .pi) { disc(-44, 4.6, 1.0, .white, ink: 0.5, dome: 1.2, tall: 1, fine: 1.8); bar([-44, 4.6], [-41.8, 4.6], 0.4, nil, .barrel, ink: 0.7, fine: 1.4) }
        both { box(-46.1, -45.4, 1.0, 6.6, .dark, ink: 0.4, fine: 2); boat(12, 9.0, 3.0, 0.8) }
        pad(-61, 6.4)
        box(-75.6, -73.4, -7.0, 7.0, .badge, ink: 0, glow: 0.8, fine: 3)
        streamer(-74, 0, 6, 2)
    }

    func corvette() {
        steelHull([45, 0, 41, 1.6, 31, 3.9, 16, 5.7, -20, 6.0, -38, 5.6, -45, 5.0, -45, 5.0, -45, 0], deck: .deck, high: 5)
        foredeck(45, 6, bands: [(37, 1.8)])
        turret(26, 0, 3.8, guns: 1, long: 4.2, bore: 0.32); cells(20, (2, 4), 1.1)
        fill(whole([15.5, 1.4, 11.5, 4.6, -2, 5.3, -4, 4.4]), .navy, ink: 0.95, bevel: 0.45, tall: 4.5, fine: 7); fill(whole([13.2, 1.2, 10.4, 3.4, 3, 3.8, 1.8, 2.6]), .navy, ink: 0.6, bevel: 0.3, tall: 3, fine: 5)
        fill(whole([13.0, 1.0, 10.4, 3.1, 9.6, 2.9, 12.1, 0.9]), .glass, ink: 0.4, fine: 1.6)
        disc(6, 0, 1.4, .white, ink: 0.6, dome: 1.3, tall: 3, fine: 2.4); on(.spin, 2.2, 0, a: 0.3) { bar([2.2, -1.5], [2.2, 1.5], 0.5, nil, .steel, ink: 0.7, aloft: (4, 4), fine: 1.6) }
        // Eight missiles amidships, crosswise.
        for i in 0..<4 { let x = -6.4 - 1.25 * Float(i); on(.fixed, x, 0) { bar([x, i % 2 == 0 ? -4.0 : -3.2], [x, i % 2 == 0 ? 3.2 : 4.0], 1.0, nil, .grey, ink: 0.75, aloft: (0.8, 0.8), fine: 2.2) } }
        deckhouse(-24, -13, 4.6, tall: 3.4); fill(oval(-15.4, 0, 1.6, 1.8, 18), .engine, ink: 0.7, glow: 0.6, tall: 1.5, fine: 2.4)
        on(.aim, -21, 0, a: 2.5, phase: .pi) { disc(-21, 0, 0.95, .white, ink: 0.5, dome: 1.2, tall: 1, fine: 1.8); bar([-21, 0], [-18.8, 0], 0.36, nil, .barrel, ink: 0.7, fine: 1.4) }
        both { boat(-10, 5.0, 2.4, 0.6) }
        pad(-34, 4.4)
        box(-44, -42.4, -4.6, 4.6, .badge, ink: 0, glow: 0.8, fine: 2.4)
        streamer(-43, 0, 4, 1.4)
    }

    func seaDrone() {
        let o = whole([2.75, 0, 2.3, 0.28, 1.2, 0.58, -0.6, 0.72, -2.6, 0.62, -2.6, 0.62], smooth: 4)
        shadow(o, to: 0.4)
        fill(o, .dark, ink: 1.2, dome: 1.1, fine: 99)
        fill(whole([1.5, 0.12, 1.2, 0.30, -0.2, 0.36, -0.2, 0.36]), .grey, ink: 0.6, bevel: 0.05, tall: 0.1, fine: 0.8)
        box(-2.2, -0.7, -0.38, 0.38, .engine, ink: 0.5, bevel: 0.05, fine: 0.8)
        box(1.7, 1.95, -0.26, 0.26, .badge, ink: 0, glow: 1.2, fine: 0.5)
        disc(0.2, 0, 0.15, .grey, ink: 0.6, dome: 1.3, tall: 0.6, fine: 0.5); on(.aim, 0.2, 0) { disc(0.31, 0, 0.055, .glass, ink: 0, glow: 3.2, fine: 0.4) }
        disc(-0.45, 0, 0.21, .white, ink: 0.6, dome: 1.3, tall: 0.3, fine: 0.5); disc(-1.2, 0.2, 0.04, .iron, ink: 0.3, fine: 0.1)
        fill(whole([-2.55, 0.22, -2.55, 0.22, -2.85, 0.16, -2.85, 0.16]), .iron, ink: 0.4, fine: 0.5)
    }

    func dinghy() {
        // A tube bent round a hard floor; the outboard.
        let o = whole([2.5, 0, 2.2, 0.62, 1.5, 0.98, 0, 1.08, -2.2, 1.06, -2.5, 0.90, -2.5, 0.90, -2.5, 0.60, -2.5, 0.60], smooth: 4)
        shadow(o, to: 0.6)
        fill(o, .rubber, ink: 1.1, dome: 1.0, fine: 99)
        fill(whole([1.75, 0, 1.5, 0.42, 1.0, 0.60, -2.1, 0.62, -2.1, 0.62], smooth: 3), .grey, ink: 0.5, fine: 1.4)
        box(-1.9, -1.55, -0.6, 0.6, .plank, ink: 0, fine: 0.4)
        both { for i in 0..<3 { let x = 0.95 - 0.95 * Float(i); on(.fixed, x, 0.6) { man(x, 0.68, turn: 0.35, .dark, helmet: .dark); bar([x + 0.05, 0.62], [x + 0.75, 0.85], 0.05, nil, .iron, ink: 0.6, fine: 0.5) } } }
        man(-1.72, 0.1, .dark, helmet: .dark)
        both { line([[1.2, 0.98], [0.2, 1.05]], .badge, ink: 0.9, wide: 0.10, fine: 0.6) }
        fill(whole([-2.35, 0.20, -2.35, 0.20, -2.95, 0.17, -3.0, 0.12]), .engine, ink: 0.7, bevel: 0.05, tall: 0.3, fine: 0.6)
    }
}
