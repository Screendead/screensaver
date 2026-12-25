import simd

/// Those who hold a place: who stands where, who goes where, and why. Everybody has a post. Whoever is nearest goes where they come over, and stays until that is done; the next moves up into his
/// place; the rest keep theirs, for the enemy might come elsewhere. When the wall is lost they go back through the gate of the inner ward, one company covering another, and man its wall.
extension Command {
    /// A place where they come over, or are about to: the piece of wall, the way it looks, and how strong they are there.
    private struct Press { var piece: Int, stretch: Int, at: SIMD2<Float>, out: SIMD2<Float>, foes: Float }

    /// Where the company stands that is to be at hand behind a stretch.
    func second(behind stretch: Int) -> (at: SIMD2<Float>, out: SIMD2<Float>) {
        let y = hold.yards[yard(by: hold.stretches[stretch].mid)], other = y.rear == nil ? hold.yards.first { $0.rear != nil } ?? y : y
        return (other.rear ?? y.at, other.out)
    }
    private func yard(by p: SIMD2<Float>) -> Int { hold.yards.indices.min { simd_distance_squared(hold.yards[$0].at, p) < simd_distance_squared(hold.yards[$1].at, p) }! }
    /// Where each party of those who carry has its heap.
    func stack(_ k: Int) -> SIMD2<Float> { let o = hold.square.out; return hold.store + o * (Float(k / 2) - 0.5) * 22 + SIMD2(-o.y, o.x) * (Float(k % 2) - 0.5) * 22 }

    private func presses(_ siege: Siege) -> [Press] {
        func comes(_ i: Int) -> Bool {
            guard units[i].side == 0, units[i].fights else { return false }
            switch siege.tasks[i].role { case .storm: return siege.tasks[i].step == 2; case .ladder, .belfry, .ram: return (1..<9).contains(siege.tasks[i].step); default: return false }
        }
        let coming = units.indices.filter(comes)
        guard !coming.isEmpty else { return [] }
        let ladders = Set(zip(siege.ladders, siege.dropped).filter { $1 < 0 }.map { Int($0.0.y) } + coming.filter { siege.tasks[$0].role == .ladder || siege.tasks[$0].role == .belfry }.map { siege.tasks[$0].mark })
        let rams = coming.filter { siege.tasks[$0].role == .ram }
        var all: [Press] = []
        for (n, s) in hold.stretches.enumerated() { for k in s.works where works[k].fallen || ladders.contains(k) || k == s.gate && (!works[k].bars || rams.contains { simd_distance(units[$0].report.at, foot(k, 30)) < 100 }) {
            let foes = coming.reduce(Float(0)) { $0 + (simd_distance(units[$1].report.at, foot(k, 24)) < 150 ? units[$1].strength : 0) }
            if foes > 0.02 { all.append(Press(piece: k, stretch: n, at: foot(k, 0), out: s.out, foes: foes)) }
        } }
        // The worst first, and what lies close to that is the same.
        return all.sorted { ($0.foes, $1.piece) > ($1.foes, $0.piece) }.reduce(into: []) { out, p in if !out.contains(where: { simd_distance($0.at, p.at) < 75 }) { out.append(p) } }
    }

    /// Tells a unit where it is to stand from now on: it goes when it has heard so.
    private func tell(_ i: Int, _ siege: inout Siege, to: SIMD2<Float>, face: SIMD2<Float>) {
        var hears: Float = 1
        if !imagined, let g = chief(1) { hears = min(Float(send(side: 1, rank: 0, from: officers[g].at, to: units[i].report.at).comes - ticks) / 30, 2) }
        (siege.tasks[i].to, siege.tasks[i].face, siege.tasks[i].since) = (to, face, time + hears)
    }
    /// Where a company stands that is sent to where they come over: before it, to either side of that, and behind, wherever there is room and nobody else is.
    private func place(_ p: Press, _ i: Int, beside others: [SIMD2<Float>]) -> SIMD2<Float> {
        let e = units[i].extent, along = SIMD2(-p.out.y, p.out.x) * (2 * e.y + 6), back = p.out * (e.x + 8), first = p.at - p.out * (28 + e.x / 2)
        let spots = [first, first + along, first - along, first - back, first - back + along, first - back - along, first - 2 * back]
        return spots.first { q in
            Stronghold.off(q, hold.corners) < -12 && !within(q, hold.inner) && field.wall(between: first, q) == 0 && others.allSatisfy { abs(simd_dot(q - $0, along)) > 0.8 * simd_length_squared(along) || abs(simd_dot(q - $0, p.out)) > 0.8 * e.x }
        } ?? first
    }

    /// Once a second, whoever commands within looks where they come, and sends one company at the most.
    func dispose(_ siege: inout Siege) {
        if siege.yielded != nil { withdraw(&siege); return }
        // Nobody is sent on within twenty of the onlooker's seconds.
        let patience = 20 * siege.pace(time) / 30, all = units.indices.filter { units[$0].side == 1 && siege.tasks[$0].role == .reserve && units[$0].report.men >= 0.3 * Float(units[$0].men) }
        // He sees where the wall is battered.
        if siege.barred != nil, siege.began == nil, let i = all.first(where: { siege.tasks[$0].site < 0 }), case let y = second(behind: siege.storm.site), siege.tasks[i].to != y.at { tell(i, &siege, to: y.at, face: y.out) }
        // Two in five of them keep their posts, whatever happens elsewhere.
        let at = presses(siege), most = max(all.count * 3 / 5, 2)
        func holds(_ i: Int, _ p: Press) -> Bool { siege.tasks[i].step == 1 && simd_distance(siege.tasks[i].to!, p.at) < 110 }
        let free = all.filter { i in time > siege.tasks[i].since + patience && !at.contains { holds(i, $0) } }
        func nearest(_ p: SIMD2<Float>, _ of: [Int]) -> Int? { of.min { simd_distance_squared(units[$0].report.at, p) < simd_distance_squared(units[$1].report.at, p) } }
        for p in at {
            let there = all.filter { holds($0, p) }
            guard there.isEmpty || there.count < most && there.reduce(Float(0), { $0 + units[$1].strength }) < 0.7 * p.foes, let i = nearest(p.at, free) else { continue }
            tell(i, &siege, to: place(p, i, beside: all.filter { $0 != i }.map { siege.tasks[$0].to! }), face: p.out)
            (siege.tasks[i].step, siege.tasks[i].site) = (1, -2)
            if there.isEmpty, fresh(1, 40 + p.stretch, every: 60) { news(1, .press("\(compass(p.stretch)) \(p.piece == hold.stretches[p.stretch].gate ? "gate" : "wall")"), at: p.at, weight: 8) }
            return
        }
        // Enough have gone: the next moves up into the place of whoever went first.
        for p in at {
            let y = yard(by: p.at)
            guard !all.contains(where: { siege.tasks[$0].step == 0 && siege.tasks[$0].site == y }), let i = nearest(hold.yards[y].at, free.filter { i in siege.tasks[i].step == 0 && !at.contains { siege.tasks[i].site == yard(by: $0.at) } }) else { continue }
            tell(i, &siege, to: hold.yards[y].at, face: hold.yards[y].out)
            siege.tasks[i].site = y
            return
        }
    }
    /// The wall is lost: each of them gets a stretch of the inner wall, those nearest to its gate the furthest from it, so that they do not stand in each other's way.
    private func withdraw(_ siege: inout Siege) {
        let out = units.indices.filter { i in units[i].side == 1 && units[i].fights && siege.tasks[i].step < 2 && [.wall, .reserve, .work].contains(siege.tasks[i].role) || siege.tasks[i].role == .sally && siege.tasks[i].to == nil && units[i].fights && inside(units[i].report.at) }
        guard !out.isEmpty, let gate = hold.inner.first(where: { $0.gate != nil }) else { return }
        let order = hold.inner.indices.sorted { simd_dot(hold.inner[$0].out, gate.out) < simd_dot(hold.inner[$1].out, gate.out) }
        for (n, i) in out.sorted(by: { simd_distance_squared(units[$0].report.at, gate.mid) < simd_distance_squared(units[$1].report.at, gate.mid) }).enumerated() {
            let s = hold.inner[order[n % order.count]]
            (siege.tasks[i].step, siege.tasks[i].to, siege.tasks[i].face, siege.tasks[i].since) = (2, s.mid - s.out * (18 + 14 * Float(min(n / order.count, 2))), s.out, time)
        }
    }

    /// What one of them does, second by second.
    func serve(_ s: Staff, _ i: Int, _ t: inout Siege.Task, _ siege: Siege, _ foe: Known?) {
        let here = units[i].report.at
        if siege.yielded != nil, t.step >= 2 { retire(s, i, &t, siege, foe); return }
        guard t.role != .wall, let to = t.to else { return }
        if t.role == .work { labour(s, i, &t, siege); return }
        // Nobody runs after an enemy who is not at his own post.
        if let foe, inside(foe.at), inside(here), simd_distance(foe.at, to) < 85 { fall(on: i, foe); return }
        if time >= t.since { walk(s, i, to: to, look: t.face!, runs: t.step == 1) }
    }
    /// To a place, straight there if no wall stands between, and in good order all the way.
    private func walk(_ s: Staff, _ i: Int, to: SIMD2<Float>, look: SIMD2<Float>, runs: Bool = false) {
        let u = units[i], front = to + look * u.extent.x / 2
        (units[i].look, units[i].shape, units[i].charges, units[i].gait) = (look, .block, false, runs ? 0.5 * (u.drill.pace + u.drill.rush) : 0)
        if simd_distance(u.at, front) < 4 || u.way.isEmpty && simd_distance(u.report.at, to) < 14 { units[i].way = [] }
        else if field.wall(between: u.at, front) == 0 { units[i].way = [front] }
        else { march(s, u.corps, i, to: front); units[i].shape = .block }
    }
    /// Back into the inner ward. Of two companies that go the same way, the one behind stands until the other has come past it.
    private func retire(_ s: Staff, _ i: Int, _ t: inout Siege.Task, _ siege: Siege, _ foe: Known?) {
        let here = units[i].report.at, gate = hold.inner.first { $0.gate != nil }!
        if within(here, hold.inner) {
            t.step = 3
            if let foe, within(foe.at, hold.inner) { fall(on: i, foe) } else { walk(s, i, to: t.to!, look: t.face!) }
            return
        }
        let far = simd_distance(here, gate.mid)
        guard !works[gate.gate!].bars else {
            // Nobody is let in any more: with their backs to each other, where they are.
            (units[i].way, units[i].gait, units[i].charges) = ([], 0, false)
            units[i].shape = units[i].arm == .foot ? .ring : .block
            return
        }
        if t.role == .sally, let foe { fall(on: i, foe); return }
        let covers = t.role == .reserve && foe != nil && units.indices.contains { j in
            j != i && siege.tasks[j].role == .reserve && siege.tasks[j].step == 2 && units[j].fights && simd_distance(units[j].report.at, gate.mid) > far + 24 && simd_distance(units[j].report.at, here) < 120
        }
        if covers, let foe { if simd_distance(foe.at, here) < 60 { fall(on: i, foe) } else { (units[i].way, units[i].look) = ([], simd_normalize(foe.at - here + SIMD2(1e-3, 0))) } }
        else { walk(s, i, to: t.to!, look: t.face!, runs: true) }
    }
    /// Those who build are behind the breach for as long as there is something to build there. Those who carry go from the store to the wall that needs it, put down what they have, and go back for more.
    private func labour(_ s: Staff, _ i: Int, _ t: inout Siege.Task, _ siege: Siege) {
        let here = units[i].report.at, home = stack(t.site), look = hold.square.out
        if t.site == 0 {
            if let b = siege.barred, siege.digs.contains(where: { $0.work == b && time >= $0.from && time < $0.to }) {
                let w = works[b], at = (w.a + w.b) / 2, in_ = simd_normalize(hold.at - at + SIMD2(1e-3, 0))
                (t.to, t.face) = (at + in_ * 9, -in_)
            } else { (t.to, t.face) = (home, look) }
        } else if time >= t.since, simd_distance(here, t.to!) < 14 {
            // As long as it takes to put it down, or to pick it up.
            t.since = time + 4 * siege.pace(time) / 30
            if t.step == 0 {
                let gate = hold.stretches.indices.filter { hold.stretches[$0].gate != nil }.max { simd_dot(hold.stretches[$0].out, hold.out) < simd_dot(hold.stretches[$1].out, hold.out) }
                let wants = ([siege.began != nil || siege.barred != nil ? siege.storm.site : siege.stand.behind] + [gate].compactMap { $0 }), k = hold.stretches[wants[t.site % wants.count]]
                (t.step, t.to, t.face) = (1, k.mid - k.out * 20 + SIMD2(-k.out.y, k.out.x) * k.long * (t.site < 3 ? 0.4 : -0.4), k.out)
            } else { (t.step, t.to, t.face) = (0, home, look) }
        }
        // Not into the enemy's arms.
        if let foe = nearest(s, t.to!, within: 60, where: { [self] in inside($0.at) }), foe.strength > 0.1 { (t.step, t.to, t.face) = (0, home, look) }
        if time >= t.since { walk(s, i, to: t.to!, look: t.face!) }
    }
}
