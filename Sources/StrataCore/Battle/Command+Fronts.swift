import Foundation
import simd

/// How war is waged from trenches, and in streets.
extension Command {
    /// Whether both sides have dug themselves in, in lines one behind the other.
    var dugIn: Bool { field.setting?.trace.isEmpty == false }
    /// Whether they fight in a city.
    var streets: Bool { field.setting?.trace.isEmpty == true }

    /// Whether a unit has left its house for the assault: whoever looks on should see it.
    package func over(_ i: Int) -> Bool {
        let u = units[i]
        return streets && !u.way.isEmpty && u.corps < staffs[u.side].corps.count && pours(staffs[u.side].corps[u.corps])
    }

    /// Ticks a second whoever looks on should see just now; nil where a battle has no say in it. In trenches a man crosses in twenty seconds what took him two minutes, and the first streets of a city go by fast.
    package var cadence: Float? { dugIn ? Campaign.cadence : streets ? 8 + 10 * (1 - swell(4, 18, time)) : nil }
    /// How high the sun stands over trenches, or a city: 1 at noon, 0 on the horizon. The last attacks upon trenches are made by night.
    package var light: Float? {
        guard field.setting != nil else { return nil }
        return dugIn ? max(0.9 * sin(.pi * (time + 14) / 185), -0.3) : 0.16 + 0.6 * (1 - exp(-time / 80))
    }
    // MARK: Who holds what

    /// Houses go to whoever is in them. A few of them are looked at in every tick, so that all are once a second.
    func occupy() {
        let every = 30, n = ticks % every
        for i in stride(from: n, to: works.count, by: every) where works[i].kind == .house {
            let w = works[i], p = (w.a + w.b) / 2
            var there = SIMD4<Float>()
            for u in units where u.fights && u.arm != .guns {
                let near = 16 + u.report.spread
                if abs(u.report.at.x - p.x) < near, abs(u.report.at.y - p.y) < near, simd_distance_squared(u.report.at, p) < near * near { there[u.side] += u.strength }
            }
            let most = there.max()
            if most > 0.03, most > 0.75 * there.sum(), let k = (0..<4).first(where: { there[$0] == most }), k != w.side { works[i].side = k }
        }
    }

}

/// Gas let out of cylinders: it goes with the wind, spreads and thins. It asks nobody whose he is.
package struct Cloud: Codable { package var at: SIMD2<Float>, wide: Float, born: Float
    /// How thick it still is, 0 to 1.
    package func thick(at time: Float) -> Float { let x = (time - born) / Cloud.lasts; return max(min((time - born) / 1.5, 1) * (1 - x), 0) }
    static let lasts: Float = 22
}
extension Command {
    /// How fast the wind carries it, in units a second: somewhat ahead of the men.
    package static let gale: Float = 46
    func drift(_ dt: Float) {
        for i in clouds.indices { clouds[i].at += field.wind * Command.gale * dt; clouds[i].wide += 1.5 * dt }
        clouds.removeAll { time - $0.born > Cloud.lasts }
    }
}

extension Field {
    /// Where whatever drives can go in a city: not where nobody can, nor where there was a house before the battle, whatever has become of it since.
    package var driven: [Bool] {
        var open = (bare.isEmpty ? going : bare).map { $0 > 0 }
        for b in setting?.buildings ?? [] {
            let r = simd_length(b.half) + 2, low = simd_max((b.at - r) / 2, .zero), high = simd_min((b.at + r) / 2, SIMD2<Float>(grid &- 1)), across = SIMD2(-b.way.y, b.way.x)
            guard low.x <= high.x, low.y <= high.y else { continue }
            for y in Int(low.y)...Int(high.y) { for x in Int(low.x)...Int(high.x) {
                let o = (SIMD2(Float(x), Float(y)) + 0.5) * 2 - b.at
                if abs(simd_dot(o, b.way)) <= b.half.x, abs(simd_dot(o, across)) <= b.half.y { open[y * grid.x + x] = false }
            } }
        }
        return open
    }
    /// Whether no house stands between two places, but for the one that either is in.
    package func unwalled(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        guard !built.isEmpty else { return true }
        let far = simd_distance(a, b), way = (b - a) / max(far, 0.01)
        var x: Float = 16
        while x < far - 16 { if built[index(a + way * x)].x > 140 { return false }; x += 7 }
        return true
    }
}

// MARK: In streets
extension Command {
    /// Before it begins: every squad in a house, and whatever drives in a street, nose to tail.
    func billet(_ s: Staff) {
        guard let atlas, let ways = atlas.streets, let foe = staffs.first(where: { $0.side != s.side })?.side else { return }
        var taken: [SIMD2<Float>] = []
        for i in units.indices where units[i].side == s.side {
            let u = units[i]
            if u.arm == .horse {
                let far = atlas.byStreet[foe], long = 0.5 * Float(u.men) * u.drill.gap
                let free = ways.stand.filter { p in p.x >= 0 && !taken.contains { simd_distance_squared($0, p) < (long + 26) * (long + 26) } }
                guard let p = free.min(by: { simd_distance_squared($0, u.at) < simd_distance_squared($1, u.at) }), let next = ways.down(from: p, far, reach: 40).last else { continue }
                taken.append(p)
                units[i].shape = .column
                station(i, p, simd_normalize(next - p + 1e-3), now: true)
            } else if u.arm != .guns { station(i, house(near: u.at, for: i, s), field.camps[s.side].face, now: true) }
        }
        gather(s)
    }
    /// From house to house. A squad goes to the next house on its way while others cover it, and from there looks for the next; one that sees an enemy close by goes in after him;
    /// one that is fired on stays behind its walls and fires back. Machine guns and missiles take a window and keep the street; whatever drives keeps to the streets, and behind those
    /// who go on foot.
    func prowl(_ s: Staff, _ c: Int, _ i: Int) {
        let u = units[i], k = c < s.corps.count ? s.corps[c] : s.corps[0], here = u.report.at
        var foe = -1, close = Float.infinity, beside: Float = .infinity
        for g in s.known where time - g.time < 6 && units[g.unit].report.men >= 1 { let far = simd_distance(g.at, here); if far < close { close = far; foe = g.unit } }
        for f in s.own where f.unit != i && units[f.unit].arm == .foot { beside = min(beside, simd_distance_squared(f.at, here)) }
        let at = foe >= 0 ? s.sightings[foe].at : .zero, to = foe >= 0 ? simd_normalize(at - here + 0.01) : u.front, pouring = pours(k), rides = u.arm == .horse
        (units[i].foe, units[i].holdsFire, units[i].charges) = (.infinity, false, false)
        units[i].look = close < 700 ? to : u.front
        units[i].shape = rides ? .column : u.drill.knows(.loose) ? .loose : u.drill.knows(.line) ? .line : u.shape
        guard u.arm != .guns || u.drill.range < 1000 else { units[i].way = simd_distance(u.at, u.station) > 20 ? [u.station] : []; return }
        // He has come where he was going, or it is time to look round again.
        let there = u.way.isEmpty, spot = Int(k.legs.isEmpty ? Int32(s.side) : k.legs[k.leg].spot)
        if rides {
            // No further ahead of the foot than a street's width when the enemy is near; and those who have him before their gun stand and fire.
            let sees = u.target != nil && close < u.drill.range * 0.8
            guard !sees, pouring || !there, close > 330 || beside < 130 * 130 else { units[i].way = []; return }
            guard let ways = atlas?.streets, let far = atlas?.byStreet[spot], pouring || simd_distance(u.at, u.station) > 60 else { units[i].way = []; return }
            units[i].way = ways.down(from: u.at, far, reach: 190)
            // Nose to tail: whoever comes up behind others of his own waits for them.
            if let next = units[i].way.first, s.own.contains(where: { f in f.unit != i && units[f.unit].arm == .horse && simd_distance_squared(f.at, here) < 62 * 62 && simd_dot(f.at - here, next - here) > 0.5 * simd_distance(f.at, here) * simd_distance(next, here) && far[ways.footing(f.at)] < far[ways.footing(here)] - 8 }) { units[i].way = [] }
            if let next = units[i].way.first { units[i].look = close < 500 ? to : simd_normalize(next - u.at + 0.01) }
            return
        }
        // Into the house next door, if they are in it.
        if close < 58, u.arm != .rifles, u.report.nerve > 0.45 { units[i].way = [at]; units[i].charges = true; return }
        guard there || simd_distance(u.at, here) > 60 else { return }
        if !pouring {
            units[i].way = simd_distance(u.at, house(near: u.station, for: i, s)) > 9 ? [house(near: u.station, for: i, s)] : []
            return
        }
        // Half of them move while the others cover them; and nobody moves whom the enemy has well in sight, unless he is close enough to be stormed.
        let turn = close > 420 || (Int(time / 2.6) + i) % 2 == 0, pinned = u.target != nil && (u.report.nerve < 0.7 || u.arm == .rifles)
        // Where there is no wall to stand behind nobody stops.
        guard field.bared(here) > 0.8 || turn && (!pinned || (i * 7 + Int(time / 5)) % 4 == 0) else { return }
        let route = router.way(from: here, down: s.far[c], reach: close < 300 ? 60 : 120)
        guard let next = route.last else { return }
        units[i].way = [house(near: next, for: i, s)]
    }
    /// The best house within reach of a place for a squad to go to: near, still standing, and not full; or the place itself.
    private func house(near p: SIMD2<Float>, for i: Int, _ s: Staff) -> SIMD2<Float> {
        let set = field.setting!
        var best: Float = 74, at = p
        for (n, b) in set.buildings.enumerated() where abs(b.at.x - p.x) < 80 && abs(b.at.y - p.y) < 80 {
            var cost = simd_distance(b.at, p) + (works[set.first + n].stands < 0.4 ? 22 : 0)
            for f in s.own where f.unit != i && simd_distance_squared(units[f.unit].way.last ?? units[f.unit].at, b.at) < 18 * 18 { cost += 26 }
            if cost < best { (best, at) = (cost, b.at) }
        }
        return at
    }
}
extension Ways {
    /// The next few places from `p` down a map of distances.
    func down(from p: SIMD2<Float>, _ far: UnsafePointer<Float>, reach: Float) -> Route {
        var q = footing(p), route = Route(), gone: Float = 0, at = p
        while gone < reach, far[q] > 0, case let next = onward(q, far), next != q { q = next; gone += simd_distance(at, stand[q]); at = stand[q]; route.append(at) }
        return route
    }
}

extension Command {
    /// How each corps of a side fares, for the workbench: what it has been told, how strong it still is and how far its foremost units have come towards the enemy's seat.
    package func corps(of side: Int) -> [String] {
        let s = staffs[side], camp = field.camps[side]
        return s.corps.indices.filter { !s.corps[$0].units.isEmpty }.map { c in
            let k = s.corps[c], mine = k.units.filter { units[$0].report.men >= 1 }, on = mine.map { simd_dot(units[$0].report.at - camp.at, camp.face) }.sorted()
            let told = k.legs.enumerated().map { ($0.0 == k.leg ? ">" : "") + "\($0.1.kind)@\($0.1.spot)" + ($0.1.wait > 0 ? "+\(Int($0.1.wait))" : "") }.joined(separator: " ")
            let shapes = Dictionary(grouping: mine, by: { "\(units[$0].arm)" }).mapValues(\.count).sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")
            return "\(c)\(k.horse ? "h" : "")\(k.deep ? "d" : "") \(told)\(k.relieves.map { " gone in for \($0)" } ?? "")  strength \((k.strength * 10).rounded() / 10) of \((k.whole * 10).rounded() / 10)  from \(Int(on.first ?? 0)) by \(Int(on.isEmpty ? 0 : on[on.count / 2])) to \(Int(on.last ?? 0))  charging \(mine.filter { units[$0].charges }.count)  still \(mine.filter { units[$0].way.isEmpty }.count)  \(shapes)"
        }
    }
}
