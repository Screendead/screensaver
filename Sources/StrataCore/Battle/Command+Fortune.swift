import simd

extension Era {
    /// The battle of the age of powder is as it was watched and passed, to the bit. What armies and their generals do beyond it, they do in the other ages.
    var passed: Bool { self == .powder }
}

/// How a side's day goes, beside who is still alive: when each of its corps gave way; when it stopped attacking; when its retreat was sounded, and which corps covers
/// that; when it went after an enemy who is leaving; and what it has tried and will not try again.
struct Fortune: Codable {
    /// What a corps was told, whenever that was.
    struct Told: Codable, Equatable {
        var corps: Int, legs: [Leg]
        init(_ corps: Int, _ legs: [Leg]) { (self.corps, self.legs) = (corps, legs.map { Leg(spot: $0.spot, kind: $0.kind) }) }
    }
    var gave: [Float?], spent: Float? = nil, retreat: Float? = nil, rearguard: Int? = nil, pursues: Float? = nil
    var failed: [Idea] = [], told: [Told] = []
}

/// Armies that break and leave as armies do, in the open field of any age but powder's: a wing that has lost too many, or is taken in the flank, gives way, and the
/// rout spreads to whoever stood beside it; an army that has lost a third stops attacking; the one that is worse off sounds the retreat and goes, corps by corps from
/// the rear, behind a rearguard; and whoever is left on the field goes after it and stands in its camp.
extension Command {
    /// Whether this is such a battle.
    var mortal: Bool { !fortunes.isEmpty }
    /// Whether a unit's men run: its side is beaten, or its corps has given way.
    package func runs(_ i: Int) -> Bool {
        let u = units[i]
        guard !beaten[u.side], mortal else { return beaten[u.side] }
        let f = fortunes[u.side]
        return f.gave.indices.contains(u.corps) && u.arm != .raiders ? f.gave[u.corps] != nil : f.retreat != nil && f.gave.allSatisfy { $0 != nil }
    }
    /// Whether a place is another army's ground: in or about its camp, or nearer to what it fights to keep than to one's own.
    func foreign(_ side: Int, _ p: SIMD2<Float>, about: Float = 200) -> Bool {
        (0..<sides).contains { $0 != side && (field.camps[$0].off(p) < about || simd_distance_squared(p, seats[$0].at) < simd_distance_squared(p, seats[side].at)) }
    }

    /// What a general hears, and what he says to it, where he need not think it over.
    private func herald(_ side: Int, _ hears: Word, _ says: Word?, at: SIMD2<Float>, weight: Int) {
        guard !mute, staffed else { return }
        telling.tell(Telling.News(side: side, words: hears.said(era), says: says?.said(era), at: simd_clamp(at, SIMD2(64, 64), SIMD2<Float>(field.size) - 64), weight: weight, stale: clock + 12), to: { [self] s in officers.first { $0.side == s && $0.rank == 0 }?.at ?? seats[s].at }, now: clock)
    }

    /// The spot of the atlas nearest a place: to be told to hold it is, for whoever is near, to stand where he stands.
    private func spot(near p: SIMD2<Float>) -> Int32 {
        guard let atlas else { return 0 }
        return Int32(atlas.spots.indices.min { simd_distance_squared(atlas.spots[$0], p) < simd_distance_squared(atlas.spots[$1], p) } ?? 0)
    }

    /// A second of every side's fortunes. `parts`: what part of its strength each has in hand. True for a side that has left the field.
    func fate(_ parts: [Float]) -> [Bool] {
        var gone = [Bool](repeating: false, count: sides)
        for s in staffs where !beaten[s.side] {
            let side = s.side, lost = 1 - parts[side], best = (0..<sides).filter { $0 != side && !beaten[$0] }.map { parts[$0] }.max() ?? 0
            var f = fortunes[side]
            func stands() -> [Int] { s.corps.indices.filter { f.gave[$0] == nil && !s.corps[$0].phantom } }
            for c in s.corps.indices where f.gave[c] == nil {
                let k = s.corps[c], leaving = f.retreat != nil
                // Nobody is left of it; and men who are none are nobody once the army goes.
                guard !k.units.isEmpty, k.phantom ? !leaving : k.strength > 0.05 else { f.gave[c] = time; continue }
                if k.phantom { continue }
                var turned: Float = 0
                for i in k.units where units[i].fights && (units[i].beset > 2 || units[i].lost) { turned += units[i].strength }
                let beside = s.corps.indices.contains { o in o != c && !s.corps[o].phantom && simd_distance_squared(s.corps[o].at, k.at) < 340 * 340 && f.gave[o].map { time - $0 > 1 && time - $0 < 15 } ?? false }
                let part = k.strength / max(k.whole, 0.1)
                let breaks = part < (leaving ? 0.8 : 0.7) && k.engaged > 0.03 || k.nerve < (leaving ? 0.6 : 0.5) || turned > 0.45 * k.strength || beside && k.engaged > 0.03 && part < 0.85
                // Whoever is to leave has left when he is back on his own ground, or has had the time; the rearguard goes when nobody else is left before it.
                let home = leaving && (c == f.rearguard ? stands().count <= 1 : field.camps[side].off(k.at) < 30 || simd_distance(k.at, seats[side].at) < 220 || time > f.retreat! + 20)
                guard breaks || home else { continue }
                f.gave[c] = time
                if !leaving { herald(side, .spent(whereabouts(k.at)), nil, at: k.at, weight: 7) }
            }
            let standing = stands().filter { s.corps[$0].strength > 0.05 }, whole = s.corps.reduce(Float(0)) { $0 + ($1.phantom ? 0 : $1.whole) }
            let given = s.corps.indices.reduce(Float(0)) { $0 + (f.gave[$1] != nil && !s.corps[$1].phantom ? s.corps[$1].whole : 0) }
            // A third gone: no further.
            if f.spent == nil, f.retreat == nil, lost > 0.33 {
                f.spent = time
                (s.thought, s.ponders) = (nil, .infinity)
                if parts[side] >= best - 0.04, will[side] > 0, given <= 0.45 * whole {
                    for c in standing { bid(s, c, legs: [Leg(spot: spot(near: s.corps[c].at), kind: .hold)]) }
                    herald(side, .weak, .halt, at: s.at, weight: 8)
                }
            }
            // Whoever is the worse off for it goes, and so does whoever has stood a while without being the better; and whoever has lost two fifths, or half his corps.
            if f.retreat == nil, will[side] <= 0 || given > 0.45 * whole || f.spent.map({ parts[side] < best - 0.04 || time > $0 + 8 && parts[side] <= best }) ?? false {
                func worth(_ c: Int) -> Float { s.corps[c].strength * s.corps[c].nerve * (s.corps[c].horse ? 0.5 : 1) }
                (f.retreat, f.spent, f.rearguard) = (time, f.spent ?? time, standing.max { worth($0) < worth($1) })
                (s.thought, s.ponders) = (nil, .infinity)
                for c in standing { bid(s, c, legs: [Leg(spot: c == f.rearguard ? spot(near: s.corps[c].at) : Int32(side), kind: .hold)]) }
                herald(side, .lost, .retreat, at: s.at, weight: 9)
                // Whoever stays goes after them: horse to ride them down, the rest to stand in their camp.
                for o in staffs where o.side != side && !beaten[o.side] && fortunes[o.side].retreat == nil && fortunes[o.side].pursues == nil && o.idea?.foe ?? side == side {
                    fortunes[o.side].pursues = time
                    (o.thought, o.ponders) = (nil, .infinity)
                    for c in o.corps.indices where fortunes[o.side].gave[c] == nil && !o.corps[c].units.isEmpty && !o.corps[c].phantom && o.corps[c].strength > 0.05 { bid(o, c, legs: [Leg(spot: Int32(side), kind: .strike)]) }
                    herald(o.side, .fleeing, .pursue, at: s.at, weight: 9)
                }
            }
            fortunes[side] = f
            // It has left the field when the last of it has turned to go, and few of those who run are still to be seen.
            if f.retreat != nil, f.gave.allSatisfy({ $0 != nil }) {
                var running: Float = 0
                for u in units where u.side == side && !u.phantom { running += u.report.broken * u.drill.worth }
                if running < 0.06 * began[side] || time > (f.gave.compactMap { $0 }.max() ?? time) + 12 { gone[side] = true }
            }
        }
        return gone
    }

    /// A corps on its way round that finds as many before it as it has itself does not ride into them: it stands where it is and keeps them busy, and its general,
    /// who hears of it, thinks again. True if it has done so.
    func screens(_ s: Staff, _ c: Int) -> Bool {
        let k = s.corps[c]
        guard mortal, !k.phantom, k.strength > 0, k.legs[k.leg].kind == .flank, let atlas else { return false }
        var foes: Float = 0, at = SIMD2<Float>()
        let ahead = atlas.spots[Int(k.legs[k.leg].spot)]
        for g in s.known where time - g.time < 8 && min(simd_distance_squared(g.at, k.at), simd_distance_squared(g.at, ahead)) < 280 * 280 { foes += g.strength; at += g.at * g.strength }
        guard foes > 0.8 * k.strength else { return false }
        let near = k.legs.filter { $0.kind == .flank }.min { simd_distance_squared(atlas.spots[Int($0.spot)], k.at) < simd_distance_squared(atlas.spots[Int($1.spot)], k.at) }!.spot
        (s.corps[c].legs, s.corps[c].leg, s.corps[c].sent, s.corps[c].mail) = ([Leg(spot: near, kind: .hold)], 0, false, [])
        if let idea = s.idea { fortunes[s.side].failed.append(idea) }
        (s.turned, s.ponders) = (time - 100, min(s.ponders, time))
        herald(s.side, .solid(whereabouts(at / foes)), .screen, at: at / foes, weight: 8)
        return true
    }
}
