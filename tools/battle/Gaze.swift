import Foundation
import Metal
import Strata
import StrataCore
import simd

/// Whether the thermal sight looks where the fighting is, over whole fights: how much of all that is fought lies in its picture, beside the best picture of that size at each moment; for how
/// much of the time it has next to none of it while somebody fights; how often it cuts, and what was the least time it stayed anywhere. Nothing is drawn.
func gaze() {
    guard let device, let gpu = GPU(device: device, library: "Battle") else { print("no GPU, or no Battle.metallib beside me"); exit(1) }
    for action in Action.allCases where (a.action ?? action) == action { for era in action.ready where (a.era ?? era) == era { for seed in a.seed..<a.seed + UInt32(a.count == 200 ? 1 : a.count) {
        guard let t = Theatre(gpu: gpu, seed: seed, aspect: Double(a.size.x) / Double(a.size.y), wish: Wish(era: era, action: action, armies: action == .battle ? a.armies : nil), league: a.league, overrides: a.set, curtain: true) else { continue }
        let shape = Double(a.size.x) / Double(a.size.y), field = t.fight.gunner.field
        let dump = (a.bank.isEmpty ? nil : a.bank).map { Dump("\($0)/\(action.rawValue)_\(era.rawValue)_\(seed).txt", t.fight.gunner.field) }
        var seen = Tally(), last: Float?, stays: [Float] = []
        while t.fight.victor == nil, t.fight.n < t.fight.longest {
            autoreleasepool { _ = t.run(to: Double(t.fight.n + 6) / Double(Battle.rate)) }
            if let d = dump { d.write("T \(t.fight.seconds + 1 / t.fight.pace) \(6 / t.fight.pace) \(t.fight.heats.count)\n" + t.fight.heats.map { "\($0.at.x) \($0.at.y) \($0.now) \($0.soon)\n" }.joined(), to: ()) }
            let g = t.fight.gunner, now = t.fight.heats.filter { $0.now > 0 }.map { (at: $0.at, much: $0.now) }
            seen.count(now, g.view(1, shape: shape), field, 6 / t.fight.pace)
            if let c = g.came, c != last { if let last { stays.append(c - last) }; last = c }
            if a.marks { let v = g.view(1, shape: shape); print(String(format: "  %6.1f s  over %4.0f,%4.0f since %6.1f  has %3.0f%% of the best, %6.1f of %6.1f", t.fight.seconds, v.0.x, v.0.y, g.came ?? 0, 100 * seen.last.0 / max(seen.last.1, 1e-3), seen.last.0, seen.last.2)) }
        }
        print("\(action.rawValue) \(era.rawValue) \(seed)".padding(toLength: 24, withPad: " ", startingAt: 0) + seen.line + String(format: "  %.1f cuts a minute, the shortest stay %.0f s", Float(t.fight.gunner.cuts) / max(t.fight.seconds / 60, 0.1), stays.min() ?? 0))
    } } }
}

private struct Tally {
    var had: Float = 0, best: Float = 0, fought: Float = 0, blind: Float = 0, last: (Float, Float, Float) = (0, 0, 0)
    mutating func count(_ all: [(at: SIMD2<Float>, much: Float)], _ view: (SIMD2<Double>, Double), _ field: SIMD2<Float>, _ dt: Float) {
        let total = all.reduce(0) { $0 + $1.much }
        last = (0, 0, total)
        guard total > 0 else { return }
        let half = SIMD2(Float(view.1), Float(view.1) * field.y / field.x) / 2, middle = SIMD2<Float>(view.0)
        func within(_ m: SIMD2<Float>) -> Float { all.reduce(0) { $0 + (Swift.abs($1.at.x - m.x) < half.x && Swift.abs($1.at.y - m.y) < half.y ? $1.much : 0) } }
        let steps = 24, room = simd_max(field - 2 * half, .zero)
        var most: Float = 0
        for y in 0...steps { for x in 0...steps { most = max(most, within(simd_min(half, field / 2) + room * SIMD2(Float(x), Float(y)) / Float(steps))) } }
        let has = within(middle)
        last = (has, max(most, has), total)
        (had, best, fought) = (had + has * dt, best + max(most, has) * dt, fought + dt)
        if has < 0.05 * most { blind += dt }
    }
    var line: String { String(format: "%3.0f%% of the best, %3.0f%% of %4.0f s blind", 100 * had / max(best, 1e-6), 100 * blind / max(fought, 1e-6), fought) }
}

final class Dump { let f: UnsafeMutablePointer<FILE>; init(_ p: String, _ s: SIMD2<Float>) { f = fopen(p, "w"); fputs("F \(s.x) \(s.y)\n", f) }; func write(_ s: String, to: Void) { fputs(s, f) }; deinit { fclose(f) } }
