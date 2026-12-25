import Foundation
import simd

// The leader's council: the ways in he can think of, each played through in his head, and the one he settles on.
extension Mission {
    private func compass(_ v: SIMD2<Float>) -> String { abs(v.x) > abs(v.y) ? (v.x > 0 ? "EAST" : "WEST") : v.y > 0 ? "SOUTH" : "NORTH" }

    /// The ways in that a leader would think of, for a team of this size at this place.
    package func options(_ site: Site) -> [Gambit] {
        let team = people.reduce(0) { $0 + ($1.side == 0 ? 1 : 0) }, squads = max((team - (team >= 12 && !site.perches.isEmpty ? 2 : 0)) / 4, 1)
        // The lights can go out if there is a team to spare two men for the mains: one that does not go for the thing itself.
        func dark(_ entries: [Entry]) -> Bool { site.mains != nil && entries.contains { $0.job != .strike } }
        func nearest(_ p: SIMD2<Float>) -> Int { site.ways.indices.min { simd_distance(site.ways[$0], p) < simd_distance(site.ways[$1], p) }! }
        guard site.goal >= 0 else {
            // In the open: one party to the thing itself and the others about it, all by one way or by two.
            return [("ONE WAY IN", false), ("FROM TWO SIDES", true)].filter { !$0.1 || (site.ways.count > 1 && squads > 1) }.map { name, split in
                Gambit(name: name, entries: (0..<squads).map { k in
                    let a = Float(k) * 2.2 + 0.5
                    return Entry(kind: .open, stack: site.near(site.prize + SIMD2(cos(a), sin(a)) * (k == 0 ? 3 : 11), room: -1), from: split ? k % 2 : 0, name: k == 0 ? (aim == .demolish ? "CHARGES" : "IN") : "COVER", job: k == 0 ? .strike : .contain,
                                 watch: site.prize + SIMD2(cos(a), sin(a)) * 30)
                }, cut: squads > 1 && site.mains != nil)
            }
        }
        // The house: every room that can be reached from the one the team wants without going out of doors, and how many doors off it is.
        var hops = [Int](repeating: 99, count: site.rooms.count), wave = [site.goal]
        hops[site.goal] = 0
        while !wave.isEmpty { let r = wave.removeFirst(); for d in site.rooms[r].doors { let o = site.doors[d].other(r); if o >= 0, hops[o] == 99 { hops[o] = hops[r] + 1; wave.append(o) } } }
        func by(door d: Int) -> Entry {
            let door = site.doors[d], r = max(door.a, door.b), out = door.through * (door.b == r ? -1 : 1)
            return Entry(kind: .door, door: d, room: r, stack: site.near(door.at + out * 1.2, room: -1), from: nearest(door.at), name: compass(out) + " DOOR")
        }
        // An edge of a room's outside, of the kind asked for: a window to climb through, or a wall to blow a hole in.
        func by(_ kind: Entry.Kind, within: Int) -> Entry? {
            // Never a charge on the wall of the room itself: it would kill those it is laid for.
            for r in site.rooms.indices.sorted(by: { (hops[$0], $0) < (hops[$1], $1) }) where hops[r] <= within && hops[r] > 0 && site.rooms[r].use != .corridor {
                let b = site.rooms[r].box
                var found: [(Int, SIMD2<Float>)] = []
                for y in b.y0..<b.y1 { for x in b.x0..<b.x1 {
                    for (e, o, out) in [(y * site.w + x, y * site.w + x - site.w, SIMD2<Float>(0, -1)), (y * site.w + x + site.w, y * site.w + x + site.w, SIMD2(0, 1))] where (y == b.y0 && out.y < 0) || (y == b.y1 - 1 && out.y > 0) {
                        if site.north[e] == (kind == .window ? Site.Edge.window : Site.Edge.wall), site.room[o] < 0, site.free(o), site.block[y * site.w + x] == 0 { found.append((e * 2, out)) }
                    }
                    for (e, o, out) in [(y * site.w + x, y * site.w + x - 1, SIMD2<Float>(-1, 0)), (y * site.w + x + 1, y * site.w + x + 1, SIMD2(1, 0))] where (x == b.x0 && out.x < 0) || (x == b.x1 - 1 && out.x > 0) {
                        if site.west[e] == (kind == .window ? Site.Edge.window : Site.Edge.wall), site.room[o] < 0, site.free(o), site.block[y * site.w + x] == 0 { found.append((e * 2 + 1, out)) }
                    }
                } }
                guard !found.isEmpty else { continue }
                let (e, out) = found[found.count / 2], c = e / 2, at = SIMD2(Float(c % site.w), Float(c / site.w)) + (e & 1 == 0 ? SIMD2(0.5, 0) : SIMD2(0, 0.5))
                return Entry(kind: kind, edge: e, room: r, stack: site.near(at + out * 1.2, room: -1), from: nearest(at), name: compass(out) + (kind == .window ? " WINDOW" : " WALL"))
            }
            return nil
        }
        let outer = site.doors.indices.filter { (site.doors[$0].a < 0 || site.doors[$0].b < 0) && hops[max(site.doors[$0].a, site.doors[$0].b)] < 99 }.sorted { (hops[max(site.doors[$0].a, site.doors[$0].b)], $0) < (hops[max(site.doors[$1].a, site.doors[$1].b)], $1) }
        guard let first = outer.first else { return [] }
        let far = outer.max { simd_distance(site.doors[$0].at, site.doors[first].at) < simd_distance(site.doors[$1].at, site.doors[first].at) }!
        // Whoever does not go for the room itself holds the way in, waits behind it, or keeps the rest of the garrison where it is: before the door of its
        // quarters, if they stand apart, else before the gate that help would come by.
        var hold = by(door: first), reserve = by(door: first)
        (hold.job, hold.name, reserve.job, reserve.name) = (.hold, "HOLD THE WAY IN", .reserve, "RESERVE")
        // Neither stands at the door with those who are to go through it first: one a few steps back from it, the other farther still.
        let back = simd_normalize(site.ways[hold.from] - hold.stack + 1e-3)
        (hold.stack, reserve.stack) = (site.near(hold.stack + back * 5, room: -1), site.near(reserve.stack + back * 10, room: -1))
        let quarters = site.doors.first { ($0.a < 0 || $0.b < 0) && hops[max($0.a, $0.b)] == 99 && site.rooms[max($0.a, $0.b)].use == .barracks }
        let other = site.doors[far], watch = quarters.map { $0.at + $0.through * ($0.a < 0 ? -1 : 1) } ?? (site.road.count > 1 ? site.road[1] : other.at + other.through * (other.a < 0 ? -1.2 : 1.2))
        var spot = site.near(watch + simd_normalize(site.ways[0] - watch) * 10, room: -1)
        for k in 0..<16 {
            let a = Float(k) * 0.3927, p = watch + SIMD2(cos(a), sin(a)) * 11
            if site.within(p), site.roomAt(p) < 0, site.free(site.cell(p)), site.clear(p, watch, site.north, site.west), simd_distance(p, site.ways[0]) < simd_distance(spot, site.ways[0]) || !site.clear(spot, watch, site.north, site.west) { spot = p }
        }
        let contain = Entry(kind: .open, stack: spot, from: nearest(spot), name: quarters != nil ? "CONTAIN THE BARRACKS" : site.road.count > 1 ? "COVER THE GATE" : "COVER THE BACK", job: .contain, watch: watch)
        func plan(_ name: String, _ a: Entry, _ b: Entry?) -> Gambit {
            let entries = (0..<squads).map { $0 == 0 ? a : $0 == 1 ? b ?? hold : $0 == 2 ? contain : $0 == 3 && b != nil ? hold : reserve }
            return Gambit(name: name, entries: entries, cut: dark(entries))
        }
        var out = [plan("ONE DOOR", by(door: first), nil)]
        if far != first, squads > 1 { out.append(plan("TWO DOORS", by(door: first), by(door: far))) }
        if let wall = by(.wall, within: 1) { out.append(plan("THE WALL", wall, squads > 1 ? by(door: first) : nil)) }
        if let window = by(.window, within: 2) { out.append(plan("A WINDOW", window, squads > 1 ? by(door: first) : nil)) }
        if kit.air, let stairs = site.rooms.indices.first(where: { site.rooms[$0].use == .stairs && hops[$0] < 99 }) {
            out.append(plan("THE ROOF", Entry(kind: .roof, room: stairs, stack: site.rooms[stairs].box.mid, name: "ROOF"), squads > 1 ? by(door: first) : nil))
        }
        return out
    }

    /// A raid as it begins: the place, and the plan. Nobody sets out on one whose best way in has less than an even chance, or would cost a third of the team: the place
    /// is then made again from the seed, twice at most (each costs a council), and if none of them will do, the best of them is what there is.
    package static func begin(seed: UInt32, grid: SIMD2<Int>, _ e: Engagement, place: Int? = nil, plays: Int = 8, threads: Int = 4) -> (Site, Mission) {
        var best: (Site, Mission, Float)?
        for attempt in 0..<3 {
            let site = Site.make(seed: seed, grid: grid, e, place: place, attempt: attempt)
            var m = Mission(site, e, seed: seed)
            m.attempt = attempt
            m.council(site, plays: plays, threads: threads)
            let odds = m.schemes.isEmpty ? 0 : m.schemes[m.chosen].odds, cost = m.schemes.isEmpty ? 1 : m.schemes[m.chosen].cost
            if odds >= 0.5, cost < 1 / 3 { return (site, m) }
            if best.map({ odds - cost > $0.2 }) ?? true { best = (site, m, odds - cost) }
        }
        return (best!.0, best!.1)
    }

    /// The raid as its leader believes it to be. He has been told how many they are, so he reckons with every one of them, also those the survey did not find.
    private func believed(_ scheme: Gambit, luck: UInt32) -> Mission {
        var m = self
        (m.schemes, m.chosen, m.dice, m.dreamt) = ([scheme], 0, Dice(luck, 79), true)
        (m.n, m.phase) = (Mission.sets - 4, .council)
        for i in m.people.indices where m.people[i].side == 1 { if m.people[i].spotted < Mission.survey { m.people[i].known = true } }
        return m
    }
    /// Thinks again, in the middle of it: each of the `choices` played on from here for a minute and a half, a few times over, with what he knows and other luck.
    /// Which is best. Each choice on a thread of its own, and all of it in well under the three seconds he is given.
    package func pondered(_ site: Site, plays: Int = 3) -> Int {
        let team = Float(people.reduce(0) { $0 + ($1.side == 0 ? 1 : 0) }), base = self, choices = choices
        let scores = UnsafeMutablePointer<Float>.allocate(capacity: choices.count)
        defer { scores.deallocate() }
        DispatchQueue.concurrentPerform(iterations: choices.count) { c in
            var score: Float = 0
            for p in 0..<plays {
                var m = base
                (m.dreamt, m.wonders, m.dice) = (true, nil, Dice(site.seed &* 131 &+ UInt32(base.n) &+ UInt32(c * 17 + p), 83))
                for i in m.people.indices where m.people[i].side == 1 && !m.people[i].known && m.dice.uniform() < 0.5 { m.people[i].mode = .gone }
                m.act(site, choices[c])
                while m.victor == nil, m.n < base.n + 2700 { m.tick(site, step: 4) }
                // What is not yet over counts for what it has got so far.
                score += (m.victor == 0 ? 1 : m.victor == nil && m.secured != nil ? 0.6 : 0) - 0.4 * Float(m.people.reduce(0) { $0 + ($1.side == 0 && $1.mode == .down ? 1 : 0) }) / team
            }
            scores[c] = score
        }
        return choices.indices.max { (scores[$0], -$0) < (scores[$1], -$1) } ?? 0
    }

    /// Plays each of the ways in through, `plays` times over with other luck, coarsely but by the rules of the raid itself, and takes the one that comes off
    /// most often at the least cost. The same answer however many threads work it out.
    package mutating func council(_ site: Site, plays: Int = 8, threads: Int = 4) {
        var all = options(site)
        guard !all.isEmpty else { return }
        let jobs = all.count * plays, team = Float(people.reduce(0) { $0 + ($1.side == 0 ? 1 : 0) }), base = self, options = all
        let won = UnsafeMutablePointer<Float>.allocate(capacity: jobs), cost = UnsafeMutablePointer<Float>.allocate(capacity: jobs)
        defer { won.deallocate(); cost.deallocate() }
        let group = DispatchGroup()
        for t in 0..<threads {
            DispatchQueue.global(qos: .userInitiated).async(group: group) {
                for j in stride(from: t, to: jobs, by: threads) {
                    var m = base.believed(options[j / plays], luck: site.seed &* 31 &+ UInt32(j))
                    while m.victor == nil, m.n < Mission.sets + 9000 { m.tick(site, step: 4) }
                    won[j] = m.victor == 0 ? 1 : 0
                    cost[j] = Float(m.people.reduce(0) { $0 + ($1.side == 0 && $1.mode == .down ? 1 : 0) }) / team
                }
            }
        }
        group.wait()
        for o in all.indices { (all[o].odds, all[o].cost) = ((0..<plays).reduce(0) { $0 + won[o * plays + $1] } / Float(plays), (0..<plays).reduce(0) { $0 + cost[o * plays + $1] } / Float(plays)) }
        schemes = all
        chosen = all.indices.max { (all[$0].odds - 0.4 * all[$0].cost, -$0) < (all[$1].odds - 0.4 * all[$1].cost, -$1) }!
    }
}
