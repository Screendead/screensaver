import Foundation
import Strata
import StrataCore
import simd

// What each sort of troops of an age does to each other, soldier against soldier, and what the staff's table must count them for to come to the same.

private let standing: (Troop) -> Shape = { t in t.drill.knows >> Shape.line.rawValue & 1 == 1 ? t.arm == .horse && t.drill.long == 0 ? .wedge : .line : .loose }
/// One trial: who strikes or shoots whom, how far apart, and what part of each had fallen after how long, as the soldiers had it.
private struct Trying: Codable { let x: Int, y: Int, fire: Bool, apart: Float; var secs: Float = 0, lost = SIMD2<Float>() }
private func trials(_ era: Era) -> [Trying] {
    let all = era.troops
    func reach(_ t: Troop) -> Float { min(max(t.drill.range * 0.5, 70), 340) }
    return all.indices.filter { all[$0].drill.range > 0 }.flatMap { x in all.indices.map { Trying(x: x, y: $0, fire: true, apart: reach(all[x])) } }
        + all.indices.flatMap { x in all.indices.filter { $0 >= x && !(all[x].drill.range > 400 && all[$0].drill.range > 400) }.map { Trying(x: x, y: $0, fire: false, apart: 110) } }
}
/// Whoever fires stands and fires at one who only stands there; or both go for each other and nobody fires.
private func act(_ c: Command, _ u: [Int], _ t: Trying) {
    for i in u { c.units[i].holdsFire = !(t.fire && i == u[0]) }
    if t.fire { c.units[u[0]].target = c.units[u[1]].report.men >= 1 ? u[1] : nil } else { assault(c, u[0], u[1], within: 200); assault(c, u[1], u[0], within: 200) }
}
private let lasts: Float = 24

/// The soldiers' part (GPU), into a file.
func fit() {
    let era = a.era ?? .powder, all = era.troops
    var list = trials(era)
    for from in stride(from: 0, to: list.count, by: 24) {
        let some = Array(from..<min(from + 24, list.count)), lanes = Lanes(some.count, wide: 960, high: 336)
        for k in some {
            let t = list[k]
            lanes.add("\(k)") { s, at in
                [s.add(0, all[t.x], standing(all[t.x]), at - SIMD2(t.apart / 2, 0), east), s.add(1, all[t.y], standing(all[t.y]), at + SIMD2(t.apart / 2, 0), west)]
            } act: { c, u, _ in act(c, u, t) }
        }
        // Whatever becomes of the rest, neither side is ever beaten.
        for _ in 0..<4 { lanes.add("") { s, at in (0..<2).map { s.add($0, Arm.foot, .loose, at + SIMD2($0 == 0 ? -400 : 400, 0), $0 == 0 ? east : west) } } act: { c, u, _ in for i in u { c.units[i].holdsFire = true } } }
        var over = [Bool](repeating: false, count: some.count * 3), last = [(Float, SIMD2<Float>)](repeating: (0, .zero), count: some.count * 3)
        lanes.run(lasts) { i, _, u, time in
            guard i < over.count, !over[i] else { return }
            let lost = SIMD2(1 - (u[0].report.men + u[0].report.broken) / Float(u[0].men), 1 - (u[1].report.men + u[1].report.broken) / Float(u[1].men))
            last[i] = (time, lost)
            over[i] = lost.max() > 0.5 || u.contains { $0.report.broken > $0.report.men }
        }
        for (n, k) in some.enumerated() { for j in 0..<3 { list[k].secs += last[n * 3 + j].0 / 3; list[k].lost += last[n * 3 + j].1 / 3 } }
    }
    if a.marks { for t in list { print(String(format: "%@ %@ %@: %.0f s, lost %.0f%% and %.0f%%", all[t.x].name, t.fire ? "fire on" : "against", all[t.y].name, t.secs, 100 * t.lost.x, 100 * t.lost.y)) } }
    try! JSONEncoder().encode(list).write(to: URL(fileURLWithPath: a.file))
}

/// The staff's part, no GPU: finds the odds under which its table loses as many as the soldiers did, and prints what it still gets wrong; writes the source that has them.
func fitted() {
    var text = ""
    for era in Era.allCases where era != .powder {
        let path = a.rival + "/\(era.rawValue).json"
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)), let list = try? JSONDecoder().decode([Trying].self, from: data) else {
            if let old = Age.fitted[era] { text += line(era, old) }
            continue
        }
        let all = era.troops
        var odds = [Float](repeating: 1, count: 512)
        var worst: [(Float, String)] = []
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: list.count) { k in
            let t = list[k], xy = (t.fire ? 256 : 0) + 16 * t.x + t.y, yx = 16 * t.y + t.x
            var mine = SIMD2<Float>(1, 1), got = SIMD2<Float>()
            // Its trials touch no odds but its own.
            func tryOut() -> SIMD2<Float> {
                var units = [t.x, t.y].enumerated().map { s, k in StrataCore.Unit(side: s, corps: 0, troop: all[k], men: Int(all[k].drill.men), first: 0, at: SIMD2(512 + (s == 0 ? -1 : 1) * t.apart / 2, 256), face: s == 0 ? east : west, shape: standing(all[k])) }
                for i in 0..<2 { units[i].at += units[i].face * units[i].extent.x / 2; units[i].look = units[i].face; units[i].report.at = units[i].middle }
                var o = [Float](repeating: 1, count: 512)
                o[yx] = mine.y
                o[xy] = mine.x
                let c = Command(field: Field(flat: SIMD2(1024, 512), era), houses: Array(League().houses.prefix(2)), men: 0, seed: 1, units: units), r = Reckoning(c, odds: o)
                c.staffed = false
                while c.time < t.secs, !r.reports.contains(where: { $0.broken > $0.men || $0.men < 1 }) { act(c, [0, 1], t); r.tick() }
                return SIMD2(1 - (r.reports[0].men + r.reports[0].broken) / Float(units[0].men), 1 - (r.reports[1].men + r.reports[1].broken) / Float(units[1].men))
            }
            for _ in 0..<18 {
                got = tryOut()
                func better(_ o: Float, _ real: Float, _ has: Float) -> Float { min(max(o * pow((real + 0.004) / (has + 0.004), 0.8), 0.001), 200) }
                mine.x = better(mine.x, t.lost.y, got.y)
                if !t.fire, t.x != t.y { mine.y = better(mine.y, t.lost.x, got.x) } else if !t.fire { mine.x = better(mine.x, (t.lost.x + t.lost.y) / 2, (got.x + got.y) / 2); mine.y = mine.x }
            }
            lock.lock()
            odds[xy] = mine.x
            if !t.fire { odds[yx] = mine.y }
            worst.append((abs(got.y - t.lost.y) + (t.fire ? 0 : abs(got.x - t.lost.x)), String(format: "%@ %@ %@: soldiers %.0f %.0f, table %.0f %.0f, odds %.2f %.2f", all[t.x].name, t.fire ? "fire on" : "against", all[t.y].name, 100 * t.lost.x, 100 * t.lost.y, 100 * got.x, 100 * got.y, mine.x, mine.y)))
            lock.unlock()
        }
        print("\(era.title), the table's worst:")
        for w in worst.sorted(by: { $0.0 > $1.0 }).prefix(a.marks ? 999 : 6) { print("  " + w.1) }
        text += line(era, odds)
    }
    guard !a.file.isEmpty else { return }
    try! """
        extension Age {
            /// What each sort's blows, and from 256 on its shots, count for on the staff's table, so that it comes to what the soldiers' own duels came to. Written by the
            /// workbench: `fit` for each age, then `fitted`.
            package static let fitted: [Era: [Float]] = [
        \(text)    ]
        }

        """.write(toFile: a.file, atomically: true, encoding: .utf8)
}
private func line(_ era: Era, _ odds: [Float]) -> String {
    let n = era.troops.count
    func rows(_ from: Int) -> String { "[" + (0..<n).map { y in "[" + (0..<n).map { String(format: "%.3g", odds[from + 16 * y + $0]) }.joined(separator: ", ") + "]" }.joined(separator: ", ") + "]" }
    return "        .\(era.rawValue): square(\(rows(0))) + square(\(rows(256))),\n"
}
