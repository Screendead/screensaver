import Foundation
import QuartzCore
import StrataCore
import simd

/// Each battle fought three times: straight through, again, and put away and taken up on the way. All that it is lives on the CPU, so its digests say whether it stays the same.
private func same(_ era: Era, _ seed: UInt32, away: Double) -> Bool {
    let sea = Sea(seed: seed, size: SIMD2(1728, 1120), era: era)
    func fought(away: Double?) -> [UInt64] {
        var f = Armada(sea, era: era, seed: seed, houses: ["A", "B"]), out: [UInt64] = []
        for n in 1...(30 * 150) {
            f.step(sea)
            if let away, n == Int(away * 30) { f.hush(); f = try! PropertyListDecoder().decode(Armada.self, from: PropertyListEncoder().encode(f)) }
            if n % 750 == 0 { out.append(f.likeness) }
        }
        return out
    }
    let one = fought(away: nil), other = [fought(away: nil), fought(away: away), fought(away: 6)], fine = Set(one).count == one.count && other.allSatisfy { $0 == one }
    print("\(era.rawValue) seed \(seed): \(fine ? "the same battle" : "NOT THE SAME") " + one.map { String(format: "%016llx", $0) }.joined(separator: " "))
    return fine
}
/// How naval battles go when nobody looks.
func fleets() {
    if let away = a.away { exit((a.era.map { [$0] } ?? Era.allCases).map { same($0, a.seed, away: away) }.allSatisfy { $0 } ? 0 : 1) }

    let eras = a.era.map { [$0] } ?? Era.allCases, grid = SIMD2(1728, 1120)
    for era in eras {
        var wins = [0, 0], first = 0, lengths: [Double] = [], plans: [String: (Int, Int)] = [:]
        for k in 0..<a.count {
            let seed = a.seed + UInt32(k), sea = Sea(seed: seed, size: grid, era: era), start = CACurrentMediaTime()
            var f = Armada(sea, era: era, seed: seed, houses: ["A", "B"]), met = -1.0, slow = 0.0, over = -1.0
            while f.n < 30 * 60 * 8, over < 0 {
                // On the screen a council has its seconds; here it is waited for, and its time is not the tick's.
                f.hush()
                let t = CACurrentMediaTime()
                f.step(sea)
                slow = max(slow, CACurrentMediaTime() - t)
                if met < 0, f.met != nil { met = Double(f.time) }
                if f.victor != nil { over = Double(f.time) }
                if a.marks, f.n % 300 == 0 { print(String(format: "    %4.0f s  haste %.2f gap %5.0f  %.2f %.2f  %@ | %@", f.time, f.haste, f.gap, f.strength(0) / f.admirals[0].began, f.strength(1) / f.admirals[1].began, f.admirals[0].plan, f.admirals[1].plan)) }
            }
            if a.marks { for s in f.squads { print("      \(s.side) \(s.name): " + s.ships.map { String(format: "%.2f/%.2f%@", f.ships[$0].hull, f.ships[$0].crew, String("\(f.ships[$0].state)".prefix(2))) }.joined(separator: " ")) } }
            func lost(_ s: Int) -> String { let all = f.ships.filter { Int($0.first) == s }; return "\(all.count) ships: \(all.filter { $0.state == .sinks || $0.state == .gone }.count) gone \(all.filter { $0.state == .struck }.count) struck" }
            print(String(format: "%@ seed %3d %@: met %.0f s, over %.0f s (won by %@), %@ | %@; %@ against %@; %.2f ms a tick, worst %.1f", era.rawValue, seed, "\(sea.lie)", met, over, f.victor.map { "\($0)" } ?? "nobody", lost(0), lost(1), f.admirals[0].plan, f.admirals[1].plan,
                         (CACurrentMediaTime() - start) * 1000 / Double(f.n), slow * 1000))
            if let v = f.victor { wins[v] += 1; if f.ships.first(where: { Int($0.first) == v })?.rig == 0 { first += 1 }; for s in 0..<2 { plans[f.admirals[s].plan, default: (0, 0)].0 += s == v ? 1 : 0; plans[f.admirals[s].plan, default: (0, 0)].1 += 1 } }
            lengths.append(over)
        }
        print("\(era.rawValue): \(wins)" + (era == .drones ? " (the convoy \(first))" : "") + " lengths \(lengths.map { Int($0) }) " + plans.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.0)/\($0.value.1)" }.joined(separator: ", "))
    }
}
