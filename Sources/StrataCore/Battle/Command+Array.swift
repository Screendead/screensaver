import Foundation
import simd

extension Era {
    /// Whether its armies fight in close order, drawn up in blocks: before there was powder.
    var close: Bool { self == .bronze || self == .antiquity || self == .medieval }
}
extension Drill {
    var elephant: Bool { craft == Craft.elephant.rawValue }
}

/// Armies in close order. They are drawn up in solid blocks with lanes between them, every man in a block looking the same way; the blocks go forward together and
/// keep their places until the lines meet; then each goes for whoever stands before it, and whoever waited behind goes in where the line gives way.
extension Command {
    /// Whether two armies in close order meet in the open.
    var arrayed: Bool { era.close && afield }
    /// Open ground between a block and the next beside it, and between one line of them and the next.
    static let lane = SIMD2<Float>(16, 13)
    /// How much faster than at their usual pace they go on while the enemy is far.
    static let quick: Float = 1.6
    /// How a sort of troops stands in the array.
    func ordered(_ u: Unit) -> Shape { u.arm == .foot ? .block : u.arm == .rangers || u.arm == .raiders ? .loose : .line }

    /// Draws a side up as it is to stand, once each corps has its ground: no block on another, none on ground that cannot be stood on, and each as near as may be to where
    /// its marshal wanted it. Elephants stand before all the others, with room between them.
    func array(_ s: Staff) {
        let camp = field.camps[s.side], face = camp.face, right = SIMD2(-face.y, face.x), cell: Float = 8, wide = 224, tall = 224, size = SIMD2<Float>(field.size)
        var taken = [Bool](repeating: false, count: wide * tall)
        /// The middle of the camp's front is in the middle of the map; x to the right, y to the rear.
        let origin = camp.at + face * camp.depth * 0.42
        func within(_ p: SIMD2<Float>) -> SIMD2<Float> { let d = p - origin; return SIMD2(simd_dot(d, right), -simd_dot(d, face)) }
        func place(_ q: SIMD2<Float>) -> SIMD2<Float> { origin + right * q.x - face * q.y }
        /// Whether a block whose front's middle is at `q` has the ground to itself; and takes it.
        func room(_ q: SIMD2<Float>, _ half: Float, _ deep: Float, take: Bool = false) -> Bool {
            let x0 = Int(((q.x - half) / cell).rounded(.down)) + wide / 2, x1 = Int(((q.x + half) / cell).rounded(.up)) + wide / 2, y0 = Int((q.y / cell).rounded(.down)) + tall / 4, y1 = Int(((q.y + deep) / cell).rounded(.up)) + tall / 4
            guard x0 >= 0, y0 >= 0, x1 < wide, y1 < tall else { return take }
            if take { for y in y0..<y1 { for x in x0..<x1 { taken[y * wide + x] = true } }; return true }
            for y in y0..<y1 { for x in x0..<x1 where taken[y * wide + x] { return false } }
            for v in [Float(0), 0.5, 1] { for u in [Float(-1), -0.5, 0, 0.5, 1] {
                let p = place(q + SIMD2(u * half, v * deep))
                guard all(p .> 14), all(p .< size - 14), field.going[field.index(p)] > 0.3 else { return false }
                // Nobody draws up on another army's ground.
                for o in 0..<sides where o != s.side && simd_distance(p, seats[o].at) < simd_distance(p, seats[s.side].at) + 100 { return false }
            } }
            return true
        }
        let mine = units.indices.filter { units[$0].side == s.side && units[$0].arm != .rangers && units[$0].arm != .raiders }
        let beasts = mine.filter { units[$0].drill.elephant }, bows = mine.filter { units[$0].arm == .rifles || bombard($0) }
        // What stands in front, from the front: chariots, bowmen and bombards, foot, engines, horse; and within each whoever his marshal had foremost.
        func row(_ i: Int) -> Int { units[i].drill.chariot ? 0 : units[i].arm == .foot ? 2 : units[i].arm == .horse ? 4 : bows.contains(i) ? 1 : 3 }
        let foremost = Dictionary(uniqueKeysWithValues: mine.map { ($0, within(units[$0].station)) })
        let order = mine.filter { !units[$0].drill.elephant }.sorted { (s.deeps($0, units), row($0), foremost[$0]!.y, $0) < (s.deeps($1, units), row($1), foremost[$1]!.y, $1) }
        for i in order { units[i].shape = ordered(units[i]) }
        // The sectors of the corps are kept apart by the ground each asked for; only what lies on something else moves. An army too large for its ground closes up its
        // lanes, so that nobody stands on anybody.
        var drawn: [SIMD2<Float>] = [], crammed = Int.max
        for lane in [Command.lane, Command.lane * 0.5, SIMD2(3, 3)] where crammed > 0 {
            taken = [Bool](repeating: false, count: wide * tall)
            var spots: [SIMD2<Float>] = [], without = 0
            for i in order {
                let e = units[i].extent, half = e.y + lane.x / 2, deep = e.x + lane.y, want = foremost[i]!
                var best = Float.infinity, chosen: SIMD2<Float>?
                // Rather further back than aside, and only forward if there is no other ground.
                for n in 0..<220 {
                    let back = n % 2 == 0 ? n / 2 : -(n + 1) / 2, y = want.y + Float(back) * cell, far = Float(back) * cell * (back < 0 ? -2.5 : 1.3)
                    guard Float(n / 2) * cell * 1.3 < best else { break }
                    for k in 0..<220 {
                        let x = want.x + Float(k % 2 == 0 ? k / 2 : -(k + 1) / 2) * cell, cost = far + abs(x - want.x)
                        guard cost < best else { if k % 2 == 0 { break }; continue }
                        if room(SIMD2(x, y), half, deep) { (best, chosen) = (cost, SIMD2(x, y)); break }
                    }
                }
                if chosen == nil { without += 1 }
                let q = chosen ?? want
                _ = room(q, half, deep, take: true)
                spots.append(q)
            }
            if without < crammed { (drawn, crammed) = (spots, without) }
        }
        for (i, q) in zip(order, drawn) { station(i, place(q), face, now: true) }
        for (n, i) in beasts.enumerated() {
            units[i].shape = .line
            let x = ((Float(n) + 0.5) / Float(beasts.count) - 0.5) * camp.width * 0.9
            station(i, place(SIMD2(x, -46)), face, now: true)
        }
        // From here on a corps goes as it stands.
        for c in s.corps.indices where !s.corps[c].units.isEmpty {
            (s.corps[c].face, s.corps[c].heading) = (face, face)
            for i in s.corps[c].units where units[i].arm != .rangers {
                let d = units[i].post - s.corps[c].standard
                units[i].berth = SIMD2(simd_dot(d, right), -simd_dot(d, face))
            }
            s.corps[c].drawn = true
        }
    }
    private func bombard(_ i: Int) -> Bool { units[i].drill.craft == Craft.bombard.rawValue }

    /// A corps that has been drawn up goes as it stands to where it is sent, beside any other that goes there too, and turns there to the way it is to look.
    func wheel(_ s: Staff, _ c: Int, on f: Front) -> Float {
        let mine = s.corps[c].units.filter { units[$0].report.men >= 1 }
        func half(_ c: Int) -> Float { s.corps[c].units.reduce(Float(30)) { max($0, units[$1].report.men >= 1 && !units[$1].drill.elephant ? abs(units[$1].berth.x) + units[$1].extent.y : 0) } }
        // An army in close order keeps its front as it was drawn up, unless the enemy is elsewhere altogether.
        let front = field.camps[s.side].face, face = simd_dot(f.face, front) > 0.6 ? front : f.face, right = SIMD2(-face.y, face.x), own = half(c)
        var aside: Float = 0, centre = f.centre
        for o in s.corps.indices where o != c && s.corps[o].drawn && !s.corps[o].phantom && s.corps[o].strength > 0 && simd_distance(s.corps[o].objective, f.centre) < 220 {
            let apart = own + half(o) + Command.lane.x, now = simd_dot(s.corps[c].at - s.corps[o].at, right), side: Float = now == 0 ? (c < o ? -1 : 1) : now < 0 ? -1 : 1, x = simd_dot(f.centre - s.corps[o].objective, right) * side
            if x < apart { aside += side * (apart - x) * 0.5 }
        }
        // Whoever is sent to strike goes to where he is to strike; to stand where one stands is for those who hold.
        let leg = s.corps[c].legs.indices.contains(s.corps[c].leg) ? s.corps[c].legs[s.corps[c].leg] : nil, strikes = s.corps[c].relieves == nil && leg.map { $0.kind == .strike && time >= $0.wait } ?? false
        if strikes, let atlas { centre = atlas.spots[Int(leg!.spot)] }
        if strikes || abs(aside) > 12 {
            centre = field.ways.stand[field.ways.footing(simd_clamp(centre + right * min(max(aside, -170), 170), SIMD2(40, 40), SIMD2<Float>(field.size) - 40))]
            if s.corps[c].wary { stealthily(s, to: centre, into: s.far[c]) } else { router.distances(to: centre, into: s.far[c]) }
        }
        (s.corps[c].face, s.corps[c].objective) = (face, centre)
        var back: Float = 0
        for i in mine {
            station(i, centre + right * units[i].berth.x - face * units[i].berth.y, face, now: false)
            back = max(back, units[i].berth.y + units[i].extent.x)
        }
        return back
    }

    /// Horse that is to charge the enemy's front stands ready until its own foot has him busy: alone it breaks on blocks that nobody else troubles. Not for ever, and
    /// not when he comes to it; and chariots open the battle.
    func bide(_ s: Staff, _ c: Int) {
        let k = s.corps[c]
        guard arrayed, k.horse, !k.phantom, k.legs.indices.contains(k.leg), k.legs[k.leg].kind == .strike, time >= k.legs[k.leg].wait - 1, time < 45, k.engaged < 0.02,
              let first = k.units.first, !units[first].drill.chariot else { return }
        let foot = s.corps.filter { !$0.horse && !$0.phantom && $0.strength > 0.5 * $0.whole }
        guard !foot.isEmpty, !foot.contains(where: { $0.met }) else { return }
        s.corps[c].legs[k.leg].wait = time + 2
    }

    /// Foot in blocks. A block keeps its place in the line, and the line goes on together; it leaves its place only for an enemy right before it, or beside one of its own
    /// who has him on his hands already.
    func block(_ s: Staff, _ c: Int, _ i: Int) {
        let u = units[i], k = s.corps[c], here = u.at
        mates(s, i)
        var foe = -1, close = Float.infinity
        for g in s.known where time - g.time < 12 && units[g.unit].report.men >= 1 && units[g.unit].arm != .rangers {
            let far = simd_distance(g.at, here)
            if far < close { (close, foe) = (far, g.unit) }
        }
        (units[i].foe, units[i].holdsFire, units[i].charges, units[i].gait) = (close, false, false, 0)
        let ringed = u.beset > 1.5 && close < 90 && u.drill.knows(.ring)
        units[i].shape = ringed ? .ring : ordered(u)
        if ringed { (units[i].way, units[i].quarry) = ([], nil); return }
        let storms = !k.legs.isEmpty && k.legs[k.leg].kind == .strike && time >= k.legs[k.leg].wait || k.relieves != nil
        // Whoever stands beside a block that is fighting goes in with it.
        let helps = close < 190 && (0..<8).contains { u.beside[$0] >= 0 && units[Int(u.beside[$0])].report.engaged > 0.05 && simd_distance_squared(units[Int(u.beside[$0])].at, here) < 110 * 110 }
        if close < (storms ? 150 : helps ? 190 : 60), let q = quarry(s, i) {
            let g = s.sightings[q], to = g.at - here, far = max(simd_length(to), 1), flank = SIMD2(-g.face.y, g.face.x), side: Float = simd_dot(here - g.at, flank) > 0 ? 1 : -1
            // Not all into the same front: whoever comes second goes round.
            let round = units.indices.contains { units[$0].quarry == q && $0 != i && units[$0].side == u.side } && far > 60 && simd_dot(g.face, -to / far) > 0.3
            let p = round ? g.at + flank * side * (units[q].extent.y + 24) - g.face * 8 : g.at
            (units[i].quarry, units[i].look) = (q, to / far)
            units[i].way = open(here, p) ? [p] : [g.at]
            units[i].charges = far < 85
            return
        }
        units[i].quarry = nil
        units[i].way = simd_distance(here, u.station) < 4 ? [] : open(here, u.station) ? [u.station] : router.way(from: here, down: s.far[c], reach: 130)
        // At a quick step until the enemy is near.
        if close > 260 { units[i].gait = u.drill.pace * Command.quick }
        units[i].look = close < 220 ? simd_normalize(s.sightings[foe].at - here + 0.01) : u.front
        if close >= 220 || simd_dot(units[i].look, u.front) > 0.6 { units[i].look = u.front }
    }

    /// Bowmen and bombards. They stand before the line, behind their stakes if they have any, and shoot; when the enemy's foot is upon them they go back through the lanes.
    func volley(_ s: Staff, _ c: Int, _ i: Int) {
        let u = units[i], here = u.at, face = u.front, guns = u.drill.long > 0
        mates(s, i)
        var foe = -1, close = Float.infinity
        for g in s.known where time - g.time < 12 && units[g.unit].report.men >= 1 {
            let far = simd_distance(g.at, here)
            if far < close { (close, foe) = (far, g.unit) }
        }
        (units[i].foe, units[i].quarry, units[i].charges, units[i].holdsFire, units[i].gait, units[i].shape) = (close, nil, false, false, 0, .line)
        let to = foe >= 0 ? simd_normalize(s.sightings[foe].at - here + 0.01) : face
        units[i].look = close < u.drill.range && simd_dot(to, face) < 0.7 ? to : face
        if close > 260 { units[i].gait = u.drill.pace * Command.quick }
        if !guns, foe >= 0, close < 75, units[foe].arm == .foot, !broken(foe), case let back = here - to * 120, open(here, back) {
            units[i].way = [back]
            units[i].gait = u.drill.rush
            return
        }
        // Whoever has somebody to shoot at stands still to do it, until the line has gone past him.
        let away = u.station - here, behind = simd_dot(away, face)
        guard u.target == nil || !guns && behind > 60 else { units[i].way = []; return }
        // Nor does he go where others of his sort already stand and shoot.
        if (0..<8).contains(where: { let j = Int(u.beside[$0]); return j >= 0 && units[j].arm == .rifles && units[j].target != nil && simd_distance(units[j].at, u.station) < 45 }) { units[i].way = []; return }
        units[i].way = simd_length(away) < 5 ? [] : open(here, u.station) ? [u.station] : router.way(from: here, down: s.far[c], reach: 130)
    }

    /// Elephants. They open the battle: straight at the enemy's line in front of them, through it and out behind, and round for another; whoever has none left before him
    /// goes for the next. When they have had enough they make for home, past the ends of their own line and not through it.
    func trample(_ s: Staff, _ c: Int, _ i: Int) {
        let u = units[i], here = u.at
        mates(s, i)
        (units[i].holdsFire, units[i].gait, units[i].shape) = (false, 0, .line)
        if broken(i) {
            let camp = field.camps[s.side], right = SIMD2(-camp.face.y, camp.face.x), side: Float = simd_dot(here - camp.at, right) < 0 ? -1 : 1
            (units[i].charges, units[i].quarry) = (false, nil)
            units[i].way = [firm(camp.at + right * side * camp.width * 0.62), firm(seats[s.side].at + right * side * 90)]
            return
        }
        // Once in, they go on through.
        if u.charges, let on = u.way.first, simd_distance(on, here) > 20 { return }
        var best: Float = 900, foe = -1, close = Float.infinity
        for g in s.known where time - g.time < 25 && units[g.unit].report.men >= 1 && g.arm != .rangers {
            let to = g.at - here, far = simd_length(to)
            close = min(close, far)
            var cost = far - (g.arm == .foot || g.arm == .rifles ? 60 : 0) - 0.35 * simd_dot(to, u.face) + (g.unit == u.quarry ? 60 : 0)
            for f in s.own where f.unit != i && units[f.unit].quarry == g.unit { cost += 130 }
            if cost < best { (best, foe) = (cost, g.unit) }
        }
        units[i].foe = close
        guard foe >= 0, time > 2 else { units[i].way = simd_distance(here, u.post) < 8 ? [] : [u.post]; units[i].look = u.facing; return }
        let at = s.sightings[foe].at, to = simd_normalize(at - here + 0.01), through = at + to * 90
        units[i].quarry = foe
        units[i].look = to
        units[i].charges = simd_distance(at, here) < 210
        units[i].way = !open(here, at) ? router.way(from: here, down: s.far[c], reach: 130) : open(at, through) ? [at, through] : [at]
    }
}

// MARK: Reserves
extension Command {
    /// A corps that waits goes in where the line beside it buckles: straight behind those who give way, and past them at whoever drives them back.
    func relieve(_ s: Staff, _ c: Int) {
        let k = s.corps[c]
        func buckles(_ o: Int) -> Bool { let b = s.corps[o]; return !b.phantom && !b.horse && b.strength > 0 && b.engaged > 0.02 && (b.nerve < 0.86 || b.strength < 0.76 * b.whole) }
        if let o = k.relieves {
            // Until those are gone whom it went in for, or nobody is left to fight there.
            guard s.corps[o].strength > 0.1 * s.corps[o].whole, s.corps[o].engaged > 0.005 || k.engaged > 0.005 else { s.corps[c].relieves = nil; return }
            if k.engaged < 0.03, k.there { support(s, c, o) }
            return
        }
        guard time > 4, !k.phantom, k.strength > 0.5 * k.whole, k.engaged < 0.01, !k.legs.isEmpty, k.legs[k.leg].kind == .reserve || k.legs[k.leg].kind == .hold || time < k.legs[k.leg].wait else { return }
        // Whoever has an enemy before him has enough to do.
        guard !s.known.contains(where: { time - $0.time < 10 && simd_distance_squared($0.at, k.at) < 170 * 170 && $0.arm != .rangers }) else { return }
        let near = s.corps.indices.filter { o in o != c && buckles(o) && !s.corps.contains { $0.relieves == o } && simd_distance(s.corps[o].at, k.at) < 620 }.min { simd_distance(s.corps[$0].at, k.at) < simd_distance(s.corps[$1].at, k.at) }
        guard let near else { return }
        s.corps[c].relieves = near
        support(s, c, near)
    }
    private func support(_ s: Staff, _ c: Int, _ o: Int) {
        let b = s.corps[o], foe = s.known.filter { time - $0.time < 10 }.min { simd_distance_squared($0.at, b.at) < simd_distance_squared($1.at, b.at) }
        guard let foe else { return }
        let to = simd_normalize(foe.at - s.corps[c].at + 0.01)
        march(s, c, to: field.ways.stand[field.ways.footing(foe.at - to * 30)], face: to, reach: 16)
    }
}
