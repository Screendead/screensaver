import Foundation
import simd

// House-to-house fighting, by the same rules as the trenches: the city is quiet but for one block. Mortars drop on it, or two tanks come up the street and shoot its houses in,
// or sappers blow one of them up; then squads run across from the block next to it, a few at a time, and take it house by house. A block that has fallen is where the next
// attack may set out from.
extension Campaign {
    /// Both armies in their halves of the city: a garrison to every block, and those who are sent from one attack to the next.
    static func quarters(_ field: Field, _ sides: Int, seed: UInt32) -> (Campaign, [([Unit], [(units: Range<Int>, horse: Bool, phantom: Bool)])]) {
        let set = field.setting!, era = field.engagement.era, size = SIMD2<Float>(field.size), mid = size / 2
        var d = Dice(seed, 83)
        // Who has a block to begin with goes by which side of the middle it lies on; those that nobody looks at belong to nobody.
        let owners = set.blocks.map { b -> Int in
            guard b.houses.count > 3, b.middle.x > 40, b.middle.y > 30, b.middle.x < size.x - 40, b.middle.y < size.y - 30 else { return -1 }
            return simd_dot(b.middle - mid, field.camps[0].face) < 0 ? 0 : 1
        }
        /// Across a street from each other.
        let near = set.blocks.indices.map { a in set.blocks.indices.filter { b in a != b && owners[a] >= 0 && owners[b] >= 0 && Setting.gap(set.blocks[a].corners, set.blocks[b].corners) < 82 } }
        // What nobody can walk to over streets alone is no part of it: the far bank, and what lies behind the railway.
        var town: Set<Int> = [], open = [set.blocks.indices.filter { owners[$0] >= 0 }.min { simd_distance(set.blocks[$0].middle, mid) < simd_distance(set.blocks[$1].middle, mid) }!]
        while let b = open.popLast() { if town.insert(b).inserted { open += near[b] } }
        var c = Campaign(held: [[owners.enumerated().map { town.contains($0) ? $1 : -1 }]], most: 9 + d.below(2)), out: [([Unit], [(units: Range<Int>, horse: Bool, phantom: Bool)])] = []
        c.near = near.enumerated().map { town.contains($0) ? $1.filter(town.contains) : [] }
        for s in 0..<sides {
            var units: [Unit] = [], parts: [(units: Range<Int>, horse: Bool, phantom: Bool)] = []
            func raise(_ arm: Arm, _ men: Int, _ corps: Int, _ role: Role, _ block: Int, _ house: Int) {
                guard let troop = era.troop(arm) else { return }
                units.append(Unit(side: s, corps: corps, troop: troop, men: men, first: 0, at: .zero, face: SIMD2(1, 0), shape: arm == .horse ? .line : .block))
                c.tasks.append(Task(role: role, sector: block, of: s, line: house, x: 0, back: 0))
            }
            let face = field.camps[s].face, mine = c.held[0][0].indices.filter { c.held[0][0][$0] == s }.sorted { simd_dot(set.blocks[$0].middle, face) > simd_dot(set.blocks[$1].middle, face) }
            for b in mine { for h in set.homes(b).sorted(by: { simd_dot(set.buildings[$0].at, face) > simd_dot(set.buildings[$1].at, face) }).prefix(4) { raise(.foot, 9, 0, .front, b, h) } }
            parts.append((0..<units.count, false, false))
            let first = units.count, rear = mine.suffix(max(mine.count * 2 / 3, 1)).flatMap { b in set.homes(b).map { (b, $0) } }
            for n in 0..<44 { let (b, h) = rear[n * 7 % rear.count]; raise(.foot, 9, 1, .reserve, b, h) }
            for n in 0..<4 { raise(.horse, 1, 1, .reserve, -1 - n, -1) }
            parts.append((first..<units.count, false, false))
            out.append((units, parts))
        }
        return (c, out)
    }
}

extension Setting {
    /// The houses of a block that are worth fighting for, sheds left out.
    func homes(_ block: Int) -> [Int] { blocks[block].houses.filter { buildings[$0].height > 9.5 } }
    /// How far apart two pieces of ground lie.
    static func gap(_ a: [SIMD2<Float>], _ b: [SIMD2<Float>]) -> Float {
        func off(_ p: SIMD2<Float>, _ l: [SIMD2<Float>]) -> Float { l.indices.reduce(Float.infinity) { let a = l[$1], ab = l[($1 + 1) % l.count] - a; return min($0, simd_distance(p, a + ab * min(max(simd_dot(p - a, ab) / max(simd_length_squared(ab), 1e-3), 0), 1))) } }
        return min(a.reduce(Float.infinity) { min($0, off($1, b)) }, b.reduce(Float.infinity) { min($0, off($1, a)) })
    }
}

extension Command {
    private var set: Setting { field.setting! }
    private func owner(_ b: Int) -> Int { campaign!.held[0][0][b] }
    /// The block an attack sets out from: of those of its own across the street, the one it has most to do with.
    private func base(_ p: Campaign.Plan) -> Int {
        let to = set.blocks[p.sector].middle, back = field.camps[p.side].seat
        return campaign!.near[p.sector].filter { owner($0) == p.side }.min { simd_distance(set.blocks[$0].middle, to) + 0.2 * simd_distance(set.blocks[$0].middle, back) < simd_distance(set.blocks[$1].middle, to) + 0.2 * simd_distance(set.blocks[$1].middle, back) } ?? p.sector
    }
    /// Its houses, nearest first from a place.
    private func homes(_ b: Int, from p: SIMD2<Float>) -> [Int] { set.homes(b).sorted { simd_distance_squared(set.buildings[$0].at, p) < simd_distance_squared(set.buildings[$1].at, p) } }
    /// Where a tank may stand in the street before a block: `n` of two.
    private func street(_ p: Campaign.Plan, _ n: Int) -> SIMD2<Float> {
        let b = set.blocks[p.sector], a = set.blocks[base(p)], to = simd_normalize(b.middle - a.middle + 1e-3), side = SIMD2(-to.y, to.x)
        func edge(_ l: [SIMD2<Float>], _ w: SIMD2<Float>) -> Float { l.reduce(-Float.infinity) { max($0, simd_dot($1, w)) } }
        let x = (edge(a.corners, to) - edge(b.corners, -to)) / 2, m = (a.middle + b.middle) / 2
        return m + to * (x - simd_dot(m, to)) + side * (n == 0 ? -34 : 34)
    }
    func lodging(_ t: Campaign.Task) -> SIMD2<Float> { t.line >= 0 ? set.buildings[t.line].at : field.camps[t.of].seat + field.camps[t.of].along * (Float(-1 - t.sector) - 1.5) * 34 + field.camps[t.of].face * 46 }

    func cityOptions(_ side: Int) -> [Campaign.Plan] {
        let c = campaign!, tanks = c.tasks.indices.filter { units[$0].side == side && units[$0].arm == .horse && units[$0].fights }.count
        return c.held[0][0].indices.filter { c.held[0][0][$0] == 1 - side && c.near[$0].contains { c.held[0][0][$0] == side } }.flatMap { b in [Campaign.How.short, .long, .tanks].filter { $0 != .tanks || tanks > 1 }.map { Campaign.Plan(side: side, sector: b, how: $0) } }
    }

    /// Three squads at a time to the houses over against the block, and two tanks to the street before it.
    func cityForm(_ p: Campaign.Plan) -> (waves: [[Int]], tanks: [Int]) {
        let from = base(p), to = set.blocks[p.sector].middle, posts = homes(from, from: to), at = set.blocks[from].middle
        func ready(_ arm: Arm) -> [Int] {
            units.indices.filter { units[$0].side == p.side && units[$0].arm == arm && [.reserve, .spent].contains(campaign!.tasks[$0].role) && units[$0].report.men > 0.5 * Float(units[$0].men) }
                .sorted { simd_distance_squared(units[$0].report.at, at) < simd_distance_squared(units[$1].report.at, at) }
        }
        let foot = Array(ready(.foot).prefix(9)), tanks = p.how == .tanks ? Array(ready(.horse).prefix(2)) : []
        for (n, i) in foot.enumerated() { campaign!.tasks[i] = Campaign.Task(role: .storm, sector: p.sector, of: p.side, line: posts[n % posts.count], x: 0, back: Float(n / 3)); units[i].station = lodging(campaign!.tasks[i]) }
        for (n, i) in tanks.enumerated() { campaign!.tasks[i] = Campaign.Task(role: .storm, sector: p.sector, of: p.side, line: -1, x: 0, back: 0); units[i].station = street(p, n) }
        if !imagined {
            router.distances(to: at, into: staffs[p.side].far[1])
            if let i = tanks.first { drives.distances(to: units[i].station, into: staffs[p.side].far[0]) }
        }
        return (stride(from: 0, to: foot.count, by: 3).map { Array(foot[$0..<min($0 + 3, foot.count)]) }, tanks)
    }

    func cityOrder(_ i: Int, _ a: Campaign.Attack) {
        let t = campaign!.tasks[i], u = units[i], here = u.report.at, mine = a.plan.side == u.side, live = a.over == nil && time >= a.opens, s = staffs[u.side]
        (units[i].seenBy, units[i].foe, units[i].charges, units[i].holdsFire, units[i].target) = (3, 0, false, true, nil)
        func go(_ p: SIMD2<Float>, _ near: Float = 6) { let d = p - here, far = simd_length(d); units[i].way = far < near ? [] : [p + d / max(far, 1) * u.extent.x / 2]; if far > near { units[i].look = d / far } }
        func foe(_ reach: Float) -> Int? {
            var best = reach * reach, at: Int?
            for j in units.indices where units[j].side != u.side && units[j].report.men >= 1 && units[j].arm != .horse && campaign!.tasks[j].sector == a.plan.sector && campaign!.tasks[j].role == (mine ? .front : .storm) {
                let d = simd_distance_squared(units[j].report.at, here)
                if d < best { (best, at) = (d, j) }
            }
            return at
        }
        if u.arm == .horse {
            let far = simd_distance(here, u.station)
            guard t.role == .storm else { units[i].way = []; return }
            if far > 16 { units[i].way = imagined ? [u.station] : far < 70 ? [u.station] : drives.ways.down(from: here, s.far[0], reach: 160); if let n = units[i].way.first { units[i].look = simd_normalize(n - here + 0.01) } } else { units[i].way = [] }
            if live, far < 60, let j = foe(260) { (units[i].target, units[i].holdsFire) = (j, false); if far < 16 { units[i].look = simd_normalize(units[j].report.at - here + 0.01) } }
            return
        }
        switch t.role {
        case .storm where a.over == nil && time >= a.lifts + t.back * 1.8 * Campaign.second:
            if let j = foe(48) { (units[i].target, units[i].holdsFire, units[i].way, units[i].charges, units[i].look) = (j, false, [units[j].report.at], true, simd_normalize(units[j].report.at - here + 0.01)); return }
            go(lodging(t))
        case .storm:
            // Up to the block they are to start from by the streets, and then each to his house.
            if simd_distance(here, u.station) < 110 || imagined { go(u.station) } else { units[i].way = router.way(from: here, down: s.far[1], reach: 120); if let n = units[i].way.first { units[i].look = simd_normalize(n - here + 0.01) } }
        case .front where live && !mine && t.sector == a.plan.sector:
            go(lodging(t))
            if let j = foe(230) {
                let far = simd_distance(units[j].report.at, here)
                (units[i].target, units[i].holdsFire, units[i].look) = (j, false, simd_normalize(units[j].report.at - here + 0.01))
                if far < 30 { (units[i].way, units[i].charges) = ([units[j].report.at], true) }
            }
        default: go(lodging(t))
        }
    }

    /// What makes the way for them: seen from far off, and one thing after another.
    func cityShell(_ a: Campaign.Attack, _ dt: Float) {
        let after = (time - a.lifts) / Campaign.second, from = set.blocks[base(a.plan)].middle
        func due(_ every: Float) -> Bool { let e = every * Campaign.second, x = time - a.opens; return Int(x / e) != Int((x - dt) / e) }
        func bring(_ h: Int, down by: Float) { let w = set.first + h; works[w].stands = max(works[w].stands - by, 0.04) }
        let front = homes(a.plan.sector, from: from)
        switch a.plan.how {
        case .tanks:
            guard after < 14, due(1.3) else { return }
            let n = Int((time - a.opens) / (1.3 * Campaign.second)), i = a.tanks[n % max(a.tanks.count, 1)]
            guard units[i].report.men >= 1, simd_distance(units[i].report.at, units[i].station) < 60 else { return }
            let left = front.prefix(5).filter { works[set.first + $0].side != a.plan.side && works[set.first + $0].stands > 0.1 }
            guard let h = left.min(by: { simd_distance_squared(set.buildings[$0].at, units[i].report.at) < simd_distance_squared(set.buildings[$1].at, units[i].report.at) }) else { return }
            strikes.append(Strike(from: units[i].report.at, to: set.buildings[h].at, delay: 0.12, size: 12, side: a.plan.side, kind: .shell))
            bring(h, down: 0.45)
        case .long:
            // One house, and then the way is open.
            guard time >= a.lifts, time - dt < a.lifts, let h = front.first else { return }
            strikes.append(Strike(from: set.buildings[h].at, to: set.buildings[h].at, delay: 0.05, size: 34, side: a.plan.side, kind: .mine))
            bring(h, down: 1)
        default:
            guard after < 0, due(0.55) else { return }
            let h = front.prefix(6).randomElement()!, p = set.buildings[h].at + SIMD2(dice.uniform(-9, 9), dice.uniform(-9, 9)), back = from - simd_normalize(set.blocks[a.plan.sector].middle - from + 1e-3) * 230
            strikes.append(Strike(from: back + SIMD2(dice.uniform(-20, 20), dice.uniform(-20, 20)), to: p, delay: 0.7, size: dice.uniform(8, 11), side: a.plan.side, kind: .shell))
            bring(h, down: 0.16)
        }
    }

    /// Every house to whoever is in it alone; and whoever has taken one goes for the next.
    func cityJudge(_ a: Campaign.Attack) {
        let side = a.plan.side, all = set.homes(a.plan.sector), storm = a.waves.joined().filter { units[$0].fights }, hold = units.indices.filter { units[$0].side != side && units[$0].fights && campaign!.tasks[$0].role == .front && campaign!.tasks[$0].sector == a.plan.sector }
        for h in all {
            let b = set.buildings[h], r = 13 + max(b.half.x, b.half.y)
            func there(_ list: [Int]) -> Float { list.reduce(0) { $0 + (simd_distance(units[$1].report.at, b.at) < r ? units[$1].report.men : 0) } }
            let ours = there(storm), theirs = there(hold)
            if ours > 0.9, theirs < 0.3 * ours { works[set.first + h].side = side } else if theirs > 0.9, ours < 0.3 * theirs { works[set.first + h].side = 1 - side }
        }
        let left = all.filter { works[set.first + $0].side != side }, over = (time - a.lifts) / Campaign.second
        for i in storm where time >= a.lifts + campaign!.tasks[i].back * 1.8 * Campaign.second {
            let now = campaign!.tasks[i].line
            guard !left.contains(now) else { continue }
            func others(_ h: Int) -> Float { Float(storm.filter { $0 != i && campaign!.tasks[$0].line == h }.count) }
            if let next = left.min(by: { simd_distance(set.buildings[$0].at, units[i].report.at) + 60 * others($0) < simd_distance(set.buildings[$1].at, units[i].report.at) + 60 * others($1) }) { campaign!.tasks[i].line = next }
        }
        let coming = storm.reduce(Float(0)) { $0 + units[$1].report.men }, against = hold.reduce(Float(0)) { $0 + units[$1].report.men }
        if coming < 0.2 * a.men { cityFinish(a, taken: false) } else if left.isEmpty || against < 1 && left.count * 3 < all.count { cityFinish(a, taken: true) } else if over > 30 { cityFinish(a, taken: left.count * 2 < all.count) }
    }
    private func cityFinish(_ a: Campaign.Attack, taken: Bool) {
        let side = a.plan.side, foe = 1 - side, b = a.plan.sector, winner = taken ? side : foe
        for h in set.blocks[b].houses { works[set.first + h].side = winner }
        campaign!.held[0][0][b] = winner
        (campaign!.attack!.over, campaign!.attack!.taken) = (time, taken)
        let ahead = homes(b, from: field.camps[1 - winner].seat), storm = a.waves.joined().filter { units[$0].fights }.sorted { units[$0].report.men > units[$1].report.men }, start = homes(base(a.plan), from: set.blocks[b].middle)
        for (n, i) in storm.enumerated() {
            // Whoever took it stays in it.
            campaign!.tasks[i] = taken ? Campaign.Task(role: n < 4 ? .front : .reserve, sector: b, of: side, line: ahead[n % ahead.count], x: 0, back: 0) : Campaign.Task(role: .spent, sector: b, of: side, line: start.isEmpty ? ahead[0] : start[n % start.count], x: 0, back: 0)
        }
        for i in a.tanks { campaign!.tasks[i].role = .spent }
        // Whoever is driven out goes to the next block that is still theirs.
        if taken, let to = campaign!.held[0][0].indices.filter({ owner($0) == foe }).min(by: { simd_distance(set.blocks[$0].middle, set.blocks[b].middle) < simd_distance(set.blocks[$1].middle, set.blocks[b].middle) }) {
            for i in units.indices where units[i].side == foe && campaign!.tasks[i].sector == b && campaign!.tasks[i].role == .front { campaign!.tasks[i] = Campaign.Task(role: .spent, sector: to, of: foe, line: homes(to, from: set.blocks[b].middle)[i % set.homes(to).count], x: 0, back: 0) }
        } else if let more = units.indices.filter({ units[$0].side == foe && units[$0].arm == .foot && [.reserve, .spent].contains(campaign!.tasks[$0].role) && units[$0].fights }).min(by: { simd_distance(units[$0].report.at, set.blocks[b].middle) < simd_distance(units[$1].report.at, set.blocks[b].middle) }) {
            campaign!.tasks[more] = Campaign.Task(role: .front, sector: b, of: foe, line: ahead[1 % ahead.count], x: 0, back: 0)
        }
        guard !imagined else { return }
        if let g = chief(side) { send(side: side, rank: 0, up: true, from: officers[staffs[side].corps[1].marshal].at, to: officers[g].at) }
        let ground = (0..<2).map { s in campaign!.held[0][0].filter { $0 == s }.count }
        if campaign!.count >= campaign!.most || cityOptions(foe).isEmpty { award(to: ground[0] != ground[1] ? (ground[0] > ground[1] ? 0 : 1) : standing(0) > standing(1) ? 0 : 1) }
    }

    /// The block that is the next to be fought for, as soon as it is about to be.
    package var quarter: SIMD2<Float>? {
        guard streets, let a = campaign?.attack, time >= a.opens - 2.5 * Campaign.second else { return nil }
        return simd_mix(set.blocks[base(a.plan)].middle, set.blocks[a.plan.sector].middle, SIMD2(repeating: 0.6))
    }
    /// The houses to look at: how brightly each is drawn, by what goes on in its block.
    package func lit(_ block: Int) -> Float {
        guard let a = campaign?.attack, a.over == nil, time >= a.opens - 1 else { return 0 }
        return block == a.plan.sector ? 1 : block == base(a.plan) ? 0.3 : 0
    }
    /// From the middle of one block to the middle of the next.
    func cityPoint(_ a: Campaign.Attack) -> [SIMD2<Float>] {
        // As far as the first of its houses.
        let from = set.blocks[base(a.plan)].middle, to = simd_mix(from, set.blocks[a.plan.sector].middle, SIMD2(repeating: 0.8))
        return stride(from: Float(0), through: 1, by: 0.05).map { simd_mix(from, to, SIMD2(repeating: $0)) }
    }
    var cityAccount: String? {
        guard let a = campaign?.attack else { return nil }
        let homes = set.homes(a.plan.sector), men = a.waves.joined().reduce(Float(0)) { $0 + units[$1].report.men }, foes = units.indices.filter { units[$0].side != a.plan.side && campaign!.tasks[$0].role == .front && campaign!.tasks[$0].sector == a.plan.sector }.reduce(Float(0)) { $0 + units[$1].report.men }
        let to = set.blocks[a.plan.sector].middle, far = a.waves.joined().filter { units[$0].fights }.map { simd_distance(units[$0].report.at, to) }.sorted()
        return String(format: "%d of %d: %@ on block %d, %@  %@  %.0f s since the way was open, %.0f of %.0f men, from %.0f to %.0f off; %.0f in it", campaign!.count, campaign!.most, houses[a.plan.side].name, a.plan.sector, "\(a.plan.how)", homes.map { works[set.first + $0].side == a.plan.side ? "#" : "." }.joined(), (time - a.lifts) / Campaign.second, men, a.men, far.first ?? 0, far.last ?? 0, foes)
            + (a.over == nil ? "" : a.taken ? "; taken" : "; thrown back") + "; blocks " + (0..<2).map { s in "\(campaign!.held[0][0].filter { $0 == s }.count)" }.joined(separator: ":")
    }
}
