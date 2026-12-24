import Foundation
import simd

// The leader's council: the ways in he can think of, each played through in his head, and the one he settles on.
extension Mission {
    private func compass(_ v: SIMD2<Float>) -> String { abs(v.x) > abs(v.y) ? (v.x > 0 ? "EAST" : "WEST") : v.y > 0 ? "SOUTH" : "NORTH" }

    /// The ways in that a leader would think of, for a team of this size at this place.
    package func options(_ site: Site) -> [Gambit] {
        let team = people.reduce(0) { $0 + ($1.side == 0 ? 1 : 0) }, squads = max((team - (team >= 12 && !site.perches.isEmpty ? 2 : 0)) / 4, 1), cut = site.mains != nil
        func nearest(_ p: SIMD2<Float>) -> Int { site.ways.indices.min { simd_distance(site.ways[$0], p) < simd_distance(site.ways[$1], p) }! }
        guard site.goal >= 0 else {
            // In the open: one party to the thing itself and the others about it, all by one way or by two.
            return [("ONE WAY IN", false), ("FROM TWO SIDES", true)].filter { !$0.1 || (site.ways.count > 1 && squads > 1) }.map { name, split in
                Gambit(name: name, entries: (0..<squads).map { k in
                    let a = Float(k) * 2.2 + 0.5
                    return Entry(kind: .open, stack: site.near(site.prize + SIMD2(cos(a), sin(a)) * (k == 0 ? 3 : 11), room: -1), from: split ? k % 2 : 0, name: k == 0 ? (aim == .demolish ? "CHARGES" : "IN") : "COVER")
                }, cut: cut)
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
            for r in site.rooms.indices.sorted(by: { (hops[$0], $0) < (hops[$1], $1) }) where hops[r] <= within && site.rooms[r].use != .corridor {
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
        var out = [Gambit(name: "ONE DOOR", entries: (0..<squads).map { _ in by(door: first) }, cut: cut)]
        if far != first, squads > 1 { out.append(Gambit(name: "TWO DOORS", entries: (0..<squads).map { by(door: $0 % 2 == 0 ? first : far) }, cut: cut)) }
        if let wall = by(.wall, within: 1) { out.append(Gambit(name: "THE WALL", entries: (0..<squads).map { $0 == 0 ? wall : by(door: $0 % 2 == 1 ? first : far) }, cut: cut)) }
        if let window = by(.window, within: 2) { out.append(Gambit(name: "A WINDOW", entries: (0..<squads).map { $0 == 0 ? window : by(door: $0 % 2 == 1 ? first : far) }, cut: cut)) }
        if kit.air, let stairs = site.rooms.indices.first(where: { site.rooms[$0].use == .stairs && hops[$0] < 99 }) {
            let roof = Entry(kind: .roof, room: stairs, stack: site.rooms[stairs].box.mid, name: "ROOF")
            out.append(Gambit(name: "THE ROOF", entries: (0..<squads).map { $0 == 0 ? roof : by(door: $0 % 2 == 1 ? first : far) }, cut: cut))
        }
        return out
    }

    /// The raid as its leader believes it to be: of the guards the survey did not find he reckons with every other one, wherever they may be.
    private func believed(_ scheme: Gambit, luck: UInt32) -> Mission {
        var m = self
        (m.schemes, m.chosen, m.dice, m.dreamt) = ([scheme], 0, Dice(luck, 79), true)
        (m.n, m.phase) = (Mission.sets - 4, .council)
        for i in m.people.indices where m.people[i].side == 1 { if m.people[i].spotted < Mission.survey { m.people[i].known = true } else if m.dice.uniform() < 0.5 { m.people[i].mode = .gone } }
        return m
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
