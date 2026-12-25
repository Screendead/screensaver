import Foundation
import Strata
import StrataCore
import simd

/// Whether anybody dithers: units of an army that turn, or step, one way in a tick and back in the next, or stop and go by turns, as no body of men would. From --from on, for --secs seconds of battle.
func twitch() {
    let t = theatre()
    t.run(to: a.from)
    guard let battle = t.fight as? Battle else { print("only armies"); return }
    let n = battle.command.units.count, ticks = Int(a.secs * 30), start = battle.n
    var was = battle.command.units.map { ($0.at, $0.face) }, last = [(SIMD2<Float>, Float)](repeating: (.zero, 0), count: n), turns = [Int](repeating: 0, count: n), steps = turns, halts = turns, live = 0
    for k in 1...ticks {
        autoreleasepool { _ = t.run(to: (Double(start + k) - 0.5) / 30) }
        let units = battle.command.units
        live = units.filter { $0.fights }.count
        for i in 0..<n where units[i].fights {
            let step = units[i].at - was[i].0, turn = atan2(was[i].1.x * units[i].face.y - was[i].1.y * units[i].face.x, simd_dot(was[i].1, units[i].face))
            if turn * last[i].1 < 0, min(abs(turn), abs(last[i].1)) > 0.01 { turns[i] += 1 }
            if simd_dot(step, last[i].0) < 0, min(simd_length(step), simd_length(last[i].0)) > 0.1 { steps[i] += 1 }
            if max(simd_length(step), simd_length(last[i].0)) > 0.3, min(simd_length(step), simd_length(last[i].0)) < 0.03 { halts[i] += 1 }
            (last[i], was[i]) = ((step, turn), (units[i].at, units[i].face))
        }
    }
    func said(_ what: String, _ all: [Int]) {
        let worst = all.indices.sorted { all[$0] > all[$1] }.prefix(6).map { "\($0) (\(battle.command.units[$0].arm), \(battle.command.units[$0].shape)) \(all[$0])" }
        print(String(format: "%@: %d of %d units more than twice a second, %.2f times a second for each; most: %@", what, all.filter { Double($0) > 2 * a.secs }.count, live, Double(all.reduce(0, +)) / a.secs / Double(max(live, 1)), worst.joined(separator: ", ")))
    }
    said("turn back", turns); said("step back", steps); said("stop and go", halts)
}
