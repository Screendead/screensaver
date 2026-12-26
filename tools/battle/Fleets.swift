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
/// What nobody in his senses would do, counted.
private struct Sense {
    var ashore = 0, aground: [String: Int] = [:], parked = 0, idle: Float = 0, lost = 0, early: [Float] = [], told: Set<String> = [], ran: Float?, slow = 0
    /// Seconds for which ships went a way that was not their own, by more than a man would let pass who looks on, and the worst of it; for which hulls lay across each other.
    var shoved = 0, worst: Float = 0, across: [String: Int] = [:]
    /// Who ran into whom, of one side and of both, and how many of their own ships that cost them.
    var crashes: [String: Int] = [:], sunk = 0
    mutating func look(_ f: Armada, _ sea: Sea, tells: Bool) {
        let dt = f.clock - f.clocked
        for i in f.ships.indices where f.ships[i].state == .fights || f.ships[i].state == .runs {
            let a = f.ships[i], own = SIMD2(cos(a.head), sin(a.head)) * a.speed * dt, off = simd_length(a.at - a.was - own) * 30
            if off > 3, f.clock - a.crashed > 4, simd_length(a.slip) < 0.5 { shoved += 1; worst = max(worst, off) }
            for j in f.ships.indices where j > i && f.ships[j].state != .gone && f.ships[j].gone < Armada.under && simd_distance(f.ships[j].at, a.at) < (f.rig(i).long + f.rig(j).long) / 2 && a.under < 0.5 && f.ships[j].under < 0.5 {
                if Sense.gap(f, i, j) < -0.3 * min(f.rig(i).wide, f.rig(j).wide) { across[Sense.pair(f, i, j), default: 0] += 1; if tells, f.n % 90 == 0 { print(String(format: "    %5.1f s  across ", f.time) + Sense.pair(f, i, j) + " " + [i, j].map { k in let s = f.ships[k]; return String(format: "\(k) \(s.state) drive %.2f speed %.1f gone %.2f at %.0f,%.0f", s.drive, s.speed, s.gone, s.at.x, s.at.y) }.joined(separator: " | ")) } }
            }
        }
        for i in f.ships.indices where f.ships[i].crashed == f.clock {
            for j in f.ships.indices where j > i && f.ships[j].crashed == f.clock && Sense.gap(f, i, j) < 1.5 { crashes[Sense.pair(f, i, j), default: 0] += 1; if tells { print(String(format: "    %5.1f s  crash ", f.time) + Sense.pair(f, i, j) + String(format: " %d %d hull %.2f %.2f", i, j, f.ships[i].hull / f.rig(i).hull, f.ships[j].hull / f.rig(j).hull)) } }
            if f.ships[i].hull <= 0, !f.ships.indices.contains(where: { $0 != i && f.ships[$0].side != f.ships[i].side && f.ships[$0].crashed == f.clock && Sense.gap(f, i, $0) < 1.5 }) { sunk += 1 }
        }
        let great = f.ships.indices.filter { f.ships[$0].state == .fights && f.rig($0).worth > 0.3 }
        if f.n == 1 { ashore = f.ships.filter { sea.depth(at: $0.at) < sea.draught }.count }
        if f.n % 30 == 0 { for i in great where sea.depth(at: f.ships[i].at) < sea.draught { let q = f.squads[Int(f.ships[i].squad)]; aground["\(q.side) \(q.name)", default: 0] += 1 } }
        for l in f.telling.lines where l.born <= f.time && told.insert("\(l.side) \(l.words) \(l.born)").inserted && tells { print(String(format: "    %5.1f s  ", f.time) + (l.side == 0 ? "A" : "                                        B") + " \(l.voice): \(checked(l.words, l.side, sea.labels))") }
        // Anything in the air or in the water before the plan it belongs to has been read.
        let out = f.runners.filter { $0.kind != .none && ![.none, .spy, .helicopter, .interceptor].contains($0.kind) }.count
        if early.isEmpty, out > 0 { early.append(f.time) }
        lost = max(lost, f.runners.filter { $0.kind == .missile && $0.target >= 0 && [.sinks, .gone].contains(f.ships[Int($0.target)].state) }.count)
        guard f.n % 30 == 0, f.met != nil else { return }
        if f.era == .drones, f.admirals.allSatisfy({ $0.broken == nil }) {
            let convoy = f.squads.filter { $0.duty == .carriers }.flatMap { $0.ships }.filter { f.ships[$0].state == .fights }
            slow = convoy.allSatisfy { f.ships[$0].speed < 3 } && !convoy.isEmpty ? slow + 1 : 0
            parked = max(parked, slow)
        }
        if f.era == .bronze || f.era == .antiquity || f.era == .medieval, f.admirals.allSatisfy({ $0.broken == nil }) {
            for s in f.squads where s.left > 2 && s.duty != .scouts { if !s.ships.contains(where: { i in f.ships[i].state == .fights && f.ships.contains { $0.side != f.ships[i].side && $0.state == .fights && simd_distance($0.at, f.ships[i].at) < 260 } }) { idle += Float(s.left) } }
        }
        if ran == nil, f.ships.contains(where: { $0.state == .runs }) { ran = f.time }
    }
    static func pair(_ f: Armada, _ i: Int, _ j: Int) -> String {
        let n = [i, j].map { "\(f.rig($0).craft)" }.sorted()
        return (f.ships[i].side == f.ships[j].side ? "own " : "enemy ") + n[0] + "+" + n[1]
    }
    /// How far it is from hull to hull; less than 0, and they lie across each other.
    static func gap(_ f: Armada, _ i: Int, _ j: Int) -> Float {
        func line(_ k: Int) -> (SIMD2<Float>, SIMD2<Float>) { let s = f.ships[k], r = f.rig(k), h = SIMD2(cos(s.head), sin(s.head)) * (r.long - r.wide) / 2; return (s.at - h, s.at + h) }
        func off(_ p: SIMD2<Float>, _ l: (SIMD2<Float>, SIMD2<Float>)) -> Float { let d = l.1 - l.0, t = min(max(simd_dot(p - l.0, d) / simd_length_squared(d), 0), 1); return simd_distance(p, l.0 + d * t) }
        let a = line(i), b = line(j), d = a.1 - a.0, e = b.1 - b.0, det = d.x * e.y - d.y * e.x, o = b.0 - a.0
        let s = (o.x * e.y - o.y * e.x) / det, t = (o.x * d.y - o.y * d.x) / det, cross = abs(det) > 1e-4 && (0...1).contains(s) && (0...1).contains(t)
        return (cross ? 0 : min(off(a.0, b), off(a.1, b), off(b.0, a), off(b.1, a))) - (f.rig(i).wide + f.rig(j).wide) / 2
    }
    var said: String {
        String(format: "moved by nobody %.1f ship-seconds, at worst %.0f units a second; hull across hull %@; crashes %@, %d sunk by their own; ", Float(shoved) / 30, worst, across.isEmpty ? "never" : across.sorted { $0.key < $1.key }.map { String(format: "%@ %.1f s", $0.key, Float($0.value) / 30) }.joined(separator: ", "), crashes.isEmpty ? "none" : crashes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "), sunk) + "ashore at first \(ashore); aground \(aground.values.reduce(0, +)) ship-seconds\(aground.isEmpty ? "" : " (" + aground.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") + ")"); idle \(Int(idle)) ship-seconds" + (parked > 0 ? "; convoy still for \(parked) s" : "") + "; \(lost) missiles after the dead" + (early.first.map { String(format: "; first weapon away at %.0f s", $0) } ?? "") + (ran.map { String(format: "; first to run at %.0f s", $0) } ?? "")
    }
}
/// How naval battles go when nobody looks.
func fleets() {
    if let away = a.away { exit((a.era.map { [$0] } ?? Era.allCases).map { same($0, a.seed, away: away) }.allSatisfy { $0 } ? 0 : 1) }

    let eras = a.era.map { [$0] } ?? Era.allCases, grid = SIMD2(1728, 1120)
    for era in eras {
        var wins = [0, 0], first = 0, lengths: [Double] = [], plans: [String: (Int, Int)] = [:]
        for k in 0..<a.count {
            let seed = a.seed + UInt32(k), sea = Sea(seed: seed, size: grid, era: era), start = CACurrentMediaTime()
            var f = Armada(sea, era: era, seed: seed, houses: ["A", "B"]), sense = Sense(), met = -1.0, slow = 0.0, over = -1.0
            // As whoever looks on has it, who sees nothing of what is left out.
            var seen: Float = 0, opened: Float?, cuts: [String] = []
            while f.n < 30 * 60 * 30, over < 0 {
                // On the screen a council has its seconds; here it is waited for, and its time is not the tick's.
                f.hush()
                let t = CACurrentMediaTime()
                f.step(sea)
                slow = max(slow, CACurrentMediaTime() - t)
                if met < 0, f.met != nil { met = Double(f.time) }
                seen += f.dim.x >= 1 && f.haste != f.navy.life ? 1 / 480 : 1 / 30
                if opened == nil, let b = f.bangs.first(where: { ![.ram, .splash, .flak, .plume, .hit].contains(Armada.Bang.Kind(rawValue: $0.kind)!) }) { opened = seen; if a.marks { print(String(format: "    %.1f s  the first there is to hear: ", seen) + "\(Armada.Bang.Kind(rawValue: b.kind)!)") } }
                if f.dim.x == 0, f.dim.y > 0 { cuts.append(String(format: "%.0f", seen)) }
                if f.dim.x >= 1, f.dim.y < 1 { cuts[cuts.count - 1] += String(format: "-%.0f (%.0f s)", seen, f.time - seen) }
                if f.victor != nil { over = Double(seen) }
                sense.look(f, sea, tells: a.marks)
                if a.marks, f.n % 300 == 0 { print(String(format: "    %4.0f s  haste %.2f gap %5.0f  %.2f %.2f  %@ | %@", f.time, f.haste, f.gap, f.strength(0) / f.admirals[0].began, f.strength(1) / f.admirals[1].began, f.admirals[0].plan, f.admirals[1].plan)); if a.marks, era == .powder || era == .greatWar { print("          " + f.squads.filter { $0.left > 0 }.map { q in String(format: "%d %@ %@ %.1f", q.side, String(q.name.prefix(6)), "\(q.order.act)", q.ships.filter { f.ships[$0].state == .fights }.reduce(Float(0)) { $0 + f.ships[$1].speed } / Float(q.left)) }.joined(separator: ", ")) } }
            }
            if a.marks { for s in f.squads { print("      \(s.side) \(s.name): " + s.ships.map { String(format: "%.2f/%.2f%@", f.ships[$0].hull, f.ships[$0].crew, String("\(f.ships[$0].state)".prefix(2))) }.joined(separator: " ")) } }
            func lost(_ s: Int) -> String { let all = f.ships.filter { Int($0.first) == s }; return "\(all.count) ships: \(all.filter { $0.state == .sinks || $0.state == .gone }.count) gone \(all.filter { $0.state == .struck }.count) struck" }
            print(String(format: "%@ seed %3d %@: met %.0f s, over %.0f s (won by %@), %@ | %@; %@ against %@; %.2f ms a tick, worst %.1f", era.rawValue, seed, "\(sea.lie)", met, over, f.victor.map { "\($0)" } ?? "nobody", lost(0), lost(1), f.admirals[0].plan, f.admirals[1].plan,
                         (CACurrentMediaTime() - start) * 1000 / Double(f.n), slow * 1000))
            print("      " + sense.said)
            print("      first shots at \(opened.map { "\(Int($0))" } ?? "-") s, dark at " + (cuts.isEmpty ? "no time" : cuts.joined(separator: ", ")))
            if let v = f.victor { wins[v] += 1; if f.ships.first(where: { Int($0.first) == v })?.rig == 0 { first += 1 }; for s in 0..<2 { plans[f.admirals[s].plan, default: (0, 0)].0 += s == v ? 1 : 0; plans[f.admirals[s].plan, default: (0, 0)].1 += 1 } }
            lengths.append(over)
        }
        print("\(era.rawValue): \(wins)" + (era == .drones ? " (the convoy \(first))" : "") + " lengths \(lengths.map { Int($0) }) " + plans.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.0)/\($0.value.1)" }.joined(separator: ", "))
    }
}
