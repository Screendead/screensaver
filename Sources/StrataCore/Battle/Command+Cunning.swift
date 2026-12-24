import Foundation
import simd

/// Subterfuge, and what goes off without a gun: saboteurs in the enemy's colours, mines under the places he must pass, and rockets.
extension Command {
    func cunning(_ s: Staff, _ dt: Float) {
        // In trenches sappers and raiders go by the hour of the assault (Command+Fronts.swift).
        if dugIn { return }
        // Before powder nothing goes off.
        let powder = era.number >= Era.powder.number
        for k in s.raids.indices where !imagined && Int((time + Float(k)) / 2.5) != Int((time - dt + Float(k)) / 2.5) { raid(s, k) }
        for k in s.mines.indices where powder && !s.mines[k].spent {
            // Sappers count heads; phantoms have heads.
            var foes: Float = 0, friends: Float = 0
            for u in units where simd_distance(u.report.at, s.mines[k].at) < 34 { if u.side == s.side { friends += u.heads } else { foes += u.heads } }
            if foes > 260, friends < 60 {
                s.mines[k].spent = true
                strikes.append(Strike(from: s.mines[k].at, to: s.mines[k].at, delay: 0.1, size: era.number > Era.greatWar.number ? 18 : 46, side: s.side, kind: .mine))
            }
        }
        if powder, time > s.rockets { salvo(s) }
    }

    /// Rockets come down where the enemy is believed to be thickest.
    private func salvo(_ s: Staff) {
        s.rockets = time + dice.uniform(60, 100)
        var best: Float = 1.2, target: SIMD2<Float>?
        for g in s.sightings where g.strength > 0 && time - g.time < 6 { let m = s.chart.read(g.at); if m[2] - 1.5 * m[0] > best { (best, target) = (m[2] - 1.5 * m[0], g.at) } }
        guard let target, let battery = units.first(where: { $0.side == s.side && $0.arm == .guns && $0.report.men >= 2 }) else { return }
        for _ in 0..<(field.size.x > 1200 ? 22 : 8) {
            let to = simd_clamp(target + SIMD2(dice.normal(), dice.normal()) * 34, SIMD2(4, 4), SIMD2<Float>(field.size) - 4)
            strikes.append(Strike(from: battery.report.at + SIMD2(dice.normal(), dice.normal()) * 14, to: to, delay: dice.uniform(0.43, 0.96), size: 10, side: s.side, kind: .rocket))
        }
    }

    /// A few men go round the enemy's strength and in among his guns or up to his marshals, in his own colours for the last of the way.
    private func raid(_ s: Staff, _ k: Int) {
        let i = s.raids[k].unit, u = units[i], here = u.report.at
        guard u.heads >= 3, !u.aboard else { return }
        if s.raids[k].struck {
            // The deed done, they sell themselves dearly.
            units[i].colours = u.side
            units[i].charges = true
            if let foe = units.indices.filter({ units[$0].side != u.side && units[$0].report.men >= 1 }).min(by: { simd_distance(units[$0].report.at, here) < simd_distance(units[$1].report.at, here) }) {
                units[i].way = [units[foe].report.at]
            }
            return
        }
        let liking = s.minds.trait(10)
        var best = Float.infinity
        (s.raids[k].officer, s.raids[k].battery) = (nil, nil)
        for j in units.indices where units[j].arm == .guns && s.sightings[j].strength > 0 && units[j].heads >= 3 {
            let cost = simd_distance(s.sightings[j].at, here) * (1 - 0.4 * liking)
            if cost < best { best = cost; (s.raids[k].officer, s.raids[k].battery) = (nil, j) }
        }
        // An officer is found by his men: where they have been seen lately, he is not far.
        for o in officers.indices where officers[o].side != s.side && officers[o].alive && !beaten[officers[o].side]
            && s.known.contains(where: { time - $0.time < 30 && units[$0.unit].side == officers[o].side && simd_distance($0.at, officers[o].at) < 120 }) {
            let cost = simd_distance(officers[o].at, here) * (1 + 0.4 * liking) * (officers[o].rank == 0 ? 0.8 : 1)
            if cost < best { best = cost; (s.raids[k].officer, s.raids[k].battery) = (o, nil) }
        }
        guard let to = s.raids[k].officer.map({ officers[$0].at }) ?? s.raids[k].battery.map({ s.sightings[$0].at }) else { return }
        if simd_distance(to, here) < 17 {
            s.raids[k].struck = true
            if let b = s.raids[k].battery {
                strikes.append(Strike(from: here, to: units[b].report.at, delay: 0.8, size: era.number < Era.powder.number ? 12 : 38, side: s.side, kind: era.number < Era.powder.number ? .rocket : .magazine))
            } else if let o = s.raids[k].officer {
                fall(o)
                strikes.append(Strike(from: here, to: to, delay: 0.2, size: era.number < Era.powder.number ? 7 : 14, side: s.side, kind: era.number < Era.powder.number ? .rocket : .magazine))
            }
            return
        }
        let n = field.ways.stand.count
        withUnsafeTemporaryAllocation(of: Float.self, capacity: 2 * n) { m in
            let far = m.baseAddress!, dread = far + n
            for q in 0..<n {
                let p = SIMD2(Float(q % lie.squares.x) + 0.5, Float(q / lie.squares.x) + 0.5) * Float(Field.square), v = s.chart.read(p)
                dread[q] = 2.5 * v[2] + 0.6 * v[0]
            }
            router.distances(to: to, into: far, dread: dread)
            units[i].way = router.way(from: here, down: far, reach: 90)
        }
        let close = units.indices.contains { units[$0].side != u.side && units[$0].report.men >= 1 && simd_distance(units[$0].report.at, here) < 210 }
        if close, u.colours == u.side, u.report.engaged < 0.02, let foe = staffs.filter({ $0.side != s.side && !beaten[$0.side] }).min(by: { simd_distance($0.at, here) < simd_distance($1.at, here) }) {
            units[i].colours = foe.side
        }
        units[i].shape = .loose
        units[i].charges = false
    }
}
