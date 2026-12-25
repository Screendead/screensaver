import simd

extension Era {
    /// What an army that means to hold makes of its ground overnight: what its line stands behind, what it plants before that against whoever rides or drives at it,
    /// and what its guns or engines are put in.
    var digs: (line: Work.Kind, before: Work.Kind, guns: Work.Kind) {
        switch self {
        case .bronze, .antiquity, .medieval: return (.parapet, .stakes, .barricade)
        case .powder: return (.parapet, .stakes, .pit)
        case .greatWar, .worldWar, .jets, .drones: return (.trench, .wire, .pit)
        }
    }
    /// Whether its foot fights scattered, by sections and teams, and digs in so.
    var scattered: Bool { self == .worldWar || self == .jets || self == .drones }
    /// Whether its camps burn fires and its columns carry torches, or it keeps dark for fear of what flies.
    package var lit: Bool {
        switch self {
        case .bronze, .antiquity, .medieval, .powder, .greatWar: return true
        case .worldWar, .jets, .drones: return false
        }
    }
}

/// What a general's plan has his army make ready before the day, beside drawing up: it is the same whether the army does it through the night or stands so from the first.
extension Command {
    /// Whoever is to go round marches by night and lies hidden half way; the guns go up to the best height near their line, all of them before the sector that is to be
    /// broken through, and are dug in; whoever is to hold raises works before his first line. By night these are only begun: the men raise them when they have come.
    func dispose(_ s: Staff) {
        let done = time >= 0, digs = era.digs, massed = arrayed ? nil : s.idea.flatMap { i -> SIMD2<Float>? in
            guard i.kind == .through, let atlas, case let ways = atlas.approaches(of: s.side, to: i.foe), !ways.isEmpty else { return nil }
            return atlas.spots[ways[min(i.main, ways.count - 1)].near]
        }
        func dig(_ kind: Work.Kind, _ i: Int, at: SIMD2<Float>, half: Float, width: Float, turned: Float = 0) {
            let f = units[i].front, right = SIMD2(-f.y, f.x) * cos(turned) + f * sin(turned), work = raise(Work(kind, from: at - right * half, to: at + right * half, width: width, side: s.side, stands: done ? 1 : 0))
            if !done { eve?.digs.append(Eve.Dig(work: work, unit: i)) }
        }
        var batteries: [SIMD2<Float>] = []
        for c in s.corps.indices where !s.corps[c].units.isEmpty && !s.corps[c].phantom {
            let k = s.corps[c]
            // Where the day's battle was passed as it is, whoever goes round lies up half way. Elsewhere he begins behind his own line, and goes when the others are busy.
            if k.legs.first?.kind == .flank { if era.passed { lurk(s, c) }; continue }
            // Bowmen who stand before the line plant their stakes, whatever the army is to do; and bombards stay beside them.
            if era == .medieval, afield { for i in k.units where units[i].arm == .rifles && !k.deep { dig(.stakes, i, at: units[i].station + units[i].front * 9, half: units[i].extent.y + 2, width: 4) } }
            for i in k.units where units[i].arm == .guns {
                // The highest ground about, not far before the line, on which no other battery stands.
                let u = units[i], from = massed.map { $0 - u.front * 30 } ?? u.station, reach: Float = massed == nil ? 90 : 190, wide = 2 * u.extent.y + 10
                var best = -Float.infinity, spot = u.station
                for ring in 0..<(arrayed ? 1 : 5) { for turn in 0..<(ring == 0 ? 1 : 12) {
                    let a = Float(turn) / 12 * 2 * .pi + Float(ring), p = from + SIMD2(cos(a), sin(a)) * reach * Float(ring) / 4
                    guard all(p .> 20), all(p .< SIMD2<Float>(field.size) - 20), field.going[field.index(p)] > 0.4, simd_dot(p - u.station, u.front) < 40 || massed != nil else { continue }
                    let v = field.height(at: p) - 0.12 * simd_distance(p, u.station) - batteries.reduce(Float(0)) { $0 + (simd_distance($1, p) < wide ? 100 : 0) }
                    if v > best { (best, spot) = (v, p) }
                } }
                batteries.append(spot)
                station(i, spot, u.front, now: true)
                // A battery stands behind one work, or each gun in a pit of its own, open to the rear.
                let pits = era.scattered ? max(u.men, 1) : 1, right = SIMD2(-u.front.y, u.front.x)
                for j in 0..<pits { dig(digs.guns, i, at: units[i].station - u.front * 2 + right * ((Float(j) + 0.5) / Float(pits) * 2 - 1) * u.extent.y, half: pits > 1 ? 4.5 : u.extent.y + 3, width: 8, turned: era.scattered ? -.pi / 2 : 0) }
            }
            guard k.legs.first.map({ $0.kind == .hold || $0.kind == .lure }) ?? false else { continue }
            for i in k.units where units[i].berth.y < 1 && (units[i].arm == .foot || units[i].arm == .rifles) {
                let u = units[i]
                if era.scattered {
                    // Nobody digs a line in a night who fights by the section: scrapes for a few men each, none quite beside or square to the next.
                    let many = max(Int(u.extent.y / 10), 1), right = SIMD2(-u.front.y, u.front.x)
                    for j in 0..<many {
                        let across = ((Float(j) + 0.5) / Float(many) * 2 - 1) * u.extent.y, on = Float((i * 5 + j * 3) % 7) * 1.5
                        dig(digs.line, i, at: u.station + u.front * (2 + on) + right * across, half: 4, width: 3, turned: (Float((i * 7 + j * 5) % 9) / 8 - 0.5) * 0.9)
                    }
                    continue
                }
                dig(digs.line, i, at: u.station + u.front * 5, half: u.extent.y + 2, width: 3)
                dig(digs.before, i, at: u.station + u.front * 15, half: u.extent.y + 2, width: 4)
            }
        }
    }

    /// A corps that is to go round lies up for the day on the way there: under what trees there are, half way to the enemy's flank and no nearer his ground than he would see.
    private func lurk(_ s: Staff, _ c: Int) {
        let k = s.corps[c], spots = k.legs.filter { $0.kind == .flank }.map(\.spot)
        guard let atlas, let foe = s.idea?.foe, spots.count > 1 else { return }
        let way = road(atlas, from: k.standard, by: Array(spots.prefix(2))).way, camp = field.camps[foe]
        let lairs = way.indices.filter { camp.off(way[$0]) > 240 && simd_distance(way[$0], seats[foe].at) > 400 && simd_distance(way[$0], k.standard) > 120 }
        guard let at = lairs.max(by: { lie.cover[lie.square(way[$0])] + Float($0) / Float(way.count) < lie.cover[lie.square(way[$1])] + Float($1) / Float(way.count) }) else { return }
        let lair = way[at], on = way[min(at + 3, way.count - 1)] - way[max(at - 3, 0)], face = simd_length(on) > 1 ? simd_normalize(on) : k.face, wide = min(k.wide, atlas.breadth[Int(spots[1])])
        // Whoever lies up there already lies before him.
        let back = s.corps.indices.filter { $0 < c && s.corps[$0].wary && simd_distance(s.corps[$0].objective, lair) < 60 }.flatMap { Array(s.corps[$0].units) }.reduce(Float(0)) { max($0, simd_dot(lair - units[$1].at, face) + units[$1].extent.x + 14) }
        (s.corps[c].objective, s.corps[c].face, s.corps[c].standard, s.corps[c].heading, s.corps[c].wide, s.corps[c].wary) = (lair, face, lair - face * back, face, wide, true)
        stealthily(s, to: lair, into: s.far[c])
        arrange(s, c, on: front(s, c, lair, face, wide, reach: 16), back: back, room: 420, now: true)
        for i in k.units { eve?.dark[i] = true }
    }
}
