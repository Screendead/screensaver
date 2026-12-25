import Foundation
import simd

/// What everybody in a siege does, second by second. Nothing here knows which plan is wise: it carries out the one the council chose (Siege+Council.swift),
/// on the field and on the staff's table alike.
extension Command {
    private var hold: Stronghold { field.stronghold! }
    private func turned(_ way: SIMD2<Float>, _ a: Float) -> SIMD2<Float> { SIMD2(way.x * cos(a) - way.y * sin(a), way.x * sin(a) + way.y * cos(a)) }
    private func before(_ far: Float, _ round: Float) -> SIMD2<Float> { simd_clamp(hold.at + turned(hold.out, round) * far, SIMD2(12, 12), SIMD2<Float>(field.size) - 12) }
    private func round(_ p: SIMD2<Float>) -> Float { let o = p - hold.at; return atan2(simd_dot(o, SIMD2(-hold.out.y, hold.out.x)), simd_dot(o, hold.out)) }
    private func foot(_ piece: Int, _ far: Float) -> SIMD2<Float> {
        let w = works[piece], way = simd_normalize(w.b - w.a + SIMD2(1e-4, 0))
        return (w.a + w.b) / 2 + SIMD2(-way.y, way.x) * far
    }
    private func middle(_ s: Stronghold.Stretch) -> Int { s.gate ?? s.works.lowerBound + s.works.count / 2 }
    /// Whether a place lies within a ring of wall: behind the stretch it is nearest to.
    private func within(_ p: SIMD2<Float>, _ ring: [Stronghold.Stretch]) -> Bool {
        let s = ring.min { simd_distance_squared($0.mid, p) < simd_distance_squared($1.mid, p) }!
        return simd_dot(p - s.mid, s.out) < -6
    }
    func inside(_ p: SIMD2<Float>) -> Bool { Stronghold.off(p, hold.corners) < -6 }
    /// Where a stretch can be got through, if anywhere: a piece of it that is down, its gate open or broken in, a ladder or a bridge on it.
    func way(through s: Stronghold.Stretch) -> Int? {
        if let k = s.works.first(where: { works[$0].fallen || works[$0].kind == .gate && works[$0].open }) { return k }
        return besieging?.ladders.first { s.works.contains($0.y) && works[$0.x].carries }?.y
    }
    private func strength(_ side: Int, near p: SIMD2<Float>, _ far: Float) -> Float {
        var sum: Float = 0
        for u in units where u.side == side && u.fights && simd_distance_squared(u.report.at, p) < far * far { sum += u.strength }
        return sum
    }
    private func nearest(_ s: Staff, _ p: SIMD2<Float>, within far: Float, where ok: (Known) -> Bool = { _ in true }) -> Known? {
        s.known.filter { time - $0.time < 6 && simd_distance($0.at, p) < far && ok($0) }.min { simd_distance_squared($0.at, p) < simd_distance_squared($1.at, p) }
    }
    /// Sends a unit to a place by the straight way, to look one way there.
    private func send(_ i: Int, _ p: SIMD2<Float>, look: SIMD2<Float>? = nil, _ shape: Shape? = nil) {
        let far = simd_distance(units[i].at, p)
        units[i].way = far > 5 ? [p] : []
        if let look { units[i].look = look }
        units[i].shape = shape ?? (far > 110 ? .column : units[i].arm == .rifles ? .line : .block)
        units[i].charges = false
    }
    /// And by the ways of the field to where its corps is bound.
    /// `straight`: where the ways know none, as at the foot of a wall, straight there.
    private func march(_ s: Staff, _ c: Int, _ i: Int, to goal: SIMD2<Float>, aside: SIMD2<Float> = .zero, straight: Bool = false) {
        if simd_distance(s.corps[c].objective, goal) > 3 || found[s.side * 64 + c] != turnings { s.corps[c].objective = goal; found[s.side * 64 + c] = turnings; router.distances(to: goal, into: s.far[c]) }
        let far = s.far[c][field.ways.footing(units[i].at)]
        guard far < .infinity else { units[i].way = straight ? [goal] : []; return }
        units[i].way = far < 34 ? (simd_distance(units[i].at, goal + aside) > 6 ? [goal + aside] : []) : router.way(from: units[i].at, down: s.far[c], reach: 130)
        units[i].shape = far > 150 ? .column : .block
        units[i].charges = false
    }
    private func fall(on i: Int, _ foe: Known) {
        let far = simd_distance(foe.at, units[i].report.at)
        units[i].way = units[i].report.engaged > 0.04 ? [] : [foe.at]
        (units[i].look, units[i].charges, units[i].shape) = (simd_normalize(foe.at - units[i].report.at + SIMD2(1e-3, 0)), far < 110, units[i].arm == .horse ? .wedge : .block)
    }

    /// A word from whoever commands a side to each of his marshals, and what is told of it, if anything is.
    func bid(_ side: Int, _ word: Word? = nil, weight: Int = 7) {
        guard !imagined, let chief = officers.first(where: { $0.side == side && $0.rank == 0 && $0.alive }) else { return }
        for o in officers where o.side == side && o.rank == 1 && o.alive { send(side: side, rank: 0, from: chief.at, to: o.at) }
        if let word { news(side, word, at: side == 0 ? hold.stretches[besieging!.storm.site].mid : hold.at, weight: weight) }
    }
    /// What goes on by itself: the digging, the engines, the mine, the gates, and how it ends.
    func leaguer(_ dt: Float) {
        guard var siege = besieging, victor == nil else { return }
        let was = time - dt, whole = Int(time) != Int(was)
        // Men dig by day and by night, as long as nobody is at their throats.
        if time < Siege.dawn + 2 { for d in siege.digs where time > d.from && works[d.work].stands < 1 { works[d.work].stands = max(works[d.work].stands, min((time - d.from) / (d.to - d.from), 1)) } }
        if siege.began == nil, time >= Siege.dawn {
            siege.began = time; bid(0, .dawn, weight: 8); bid(1, .walls, weight: 8)
            siege.keepers = keepers(siege)
            siege.storms = [Siege.Try(storm: siege.storm, from: time, men: fit(siege, 0))]
            // The day begins with every heavy engine at once.
            for e in siege.engines.indices where siege.engines[e].weight > 1.5 { siege.engines[e].next = time }
        }
        // A stone does its work when it comes down.
        for e in siege.engines.indices where siege.engines[e].lands >= 0 && time >= siege.engines[e].lands {
            if siege.engines[e].aim >= 0 { wear(siege.engines[e].aim, siege.engines[e].weight) }
            siege.engines[e].lands = -1
        }

        // The engines: the heavy ones batter where he means to get in, but leave the last of it for the morning of the storm; the light ones go for whoever shows himself.
        let site = hold.stretches[siege.storm.site], gate = siege.storm.way == .ram ? site.gate : nil
        for e in siege.engines.indices where time >= siege.engines[e].next && siege.leaving == nil {
            var g = siege.engines[e]
            let crew = units[g.crew]
            g.next = time + g.every * (0.8 + 0.4 * dice.uniform())
            guard g.burnt == nil, crew.report.men >= 0.3 * Float(crew.men), time > 0.6 * Siege.day, sun(siege) > 0 || time > Siege.dusk else { siege.engines[e] = g; continue }
            var to: SIMD2<Float>?
            // Never where his own men are.
            func clear(_ p: SIMD2<Float>) -> Bool { siege.began == nil || !units.contains { $0.side == 0 && $0.fights && simd_distance($0.report.at, p) < 24 + $0.report.spread } }
            // With the outer wall won, the heavy ones are turned on the gate of the inner ward.
            if g.weight > 1.5, siege.yielded != nil, let inner = hold.inner.compactMap(\.gate).first(where: { works[$0].bars }) { if clear(foot(inner, 0)) { (g.aim, to) = (inner, foot(inner, 0)) } }
            else if g.weight > 1.5, siege.storm.way == .breach || siege.storm.way == .ram {
                // One piece of the wall is down by the second evening; the one beside it he only shakes, and brings down at daybreak: so they cannot wall up
                // in a night what he means to go in by.
                let pieces = gate.map { [$0] } ?? [middle(site) + 1, middle(site), middle(site) - 1].filter(site.works.contains), down = pieces.filter { works[$0].fallen }.count
                // What is in the air counts as landed, or the wall would be down before the morning.
                let coming = { (k: Int) in siege.engines.reduce(Float(0)) { $0 + ($1.lands >= 0 && $1.aim == k ? $1.weight : 0) } / self.works[k].worth.tough }
                if let aim = pieces.first(where: { !works[$0].fallen }), clear(foot(aim, 0)), down < 2, siege.began != nil || gate == nil && down == 0 && pieces.count > 1 || works[aim].stands - coming(aim) > (gate == nil ? 0.46 : 0.64) {
                    (g.aim, to) = (aim, foot(aim, 0))
                    // Those within see where he batters, and throw up a barricade behind it while there is time.
                    if siege.barred == nil, works[aim].stands < 0.85 {
                        let along = simd_normalize(works[aim].b - works[aim].a + SIMD2(1e-3, 0)) * 34
                        siege.barred = raise(Work(.barricade, from: foot(aim, -22) - along, to: foot(aim, -22) + along, width: 4, side: 1, stands: 0))
                        siege.digs.append(Siege.Dig(work: siege.barred!, from: time, to: time + 0.9 * Siege.day))
                    }
                }
            }
            if to == nil, let foe = nearest(staffs[0], g.at, within: 330, where: { [self] in units[$0.unit].report.engaged < 0.3 && siege.tasks[$0.unit].role != .reserve && clear($0.at) && (siege.began == nil || simd_distance($0.at, hold.at) < hold.reach + 12) }) { (g.aim, to) = (-1, foe.at) }
            if let to {
                // By day, before the storm, only now and then at the men on the wall.
                if siege.began == nil, g.aim < 0 { g.next = time + 2.5 * g.every }
                let far = simd_distance(to, g.at), stray = SIMD2(dice.normal(), dice.normal()) * (2 + 0.012 * far)
                strikes.append(Strike(from: g.at, to: to + stray, delay: max(far / 110, 0.4), size: g.burst, side: 0, kind: .shell))
                (g.loosed, g.shots, g.head, g.lands) = (time, g.shots + 1, simd_normalize(to - g.at), time + max(far / 110, 0.4))
            }
            siege.engines[e] = g
        }
        // The mine is sprung as the storm begins: one in four has been found, or fails.
        if let began = siege.began, time >= began + 0.6, !siege.sprung, siege.storm.way == .mine {
            siege.sprung = true
            let k = siege.storm.site, n = hold.stretches.count
            if dice.uniform() < 0.75 {
                // Under the corner tower, where there is one, and the wall on either hand of it; or under the middle of the wall.
                let tower = hold.towers[k] ?? hold.towers[(k + 1) % n], corner = hold.towers[k] != nil ? k : (k + 1) % n, mid = middle(site)
                let down = tower.map { [$0, hold.stretches[corner].works.lowerBound, hold.stretches[(corner + n - 1) % n].works.upperBound - 1] } ?? [mid - 1, mid, mid + 1].filter(site.works.contains)
                // The tower goes first, and the wall on either hand after it, a moment apart.
                for (n, w) in down.enumerated() { siege.doomed.append(SIMD2(w, ticks + 5 * n)) }
                let at = tower.map { works[$0].a } ?? foot(mid, 0)
                strikes.append(Strike(from: at, to: at, delay: 0.1, size: 26, side: 0, kind: .mine))
                siege.falls.append(Siege.Fall(at: at, way: SIMD2(1, 0), half: 30, tick: ticks, mine: true, quiet: false))
            } else {
                // Found, or failed: then it is ladders, where they stand.
                siege.storm.way = .escalade
                siege.storms[0].storm.way = .escalade
                bid(0, .dud, weight: 9)
            }
        }
        for d in siege.doomed where d.y <= ticks { works[d.x].stands = 0 }
        siege.doomed.removeAll { $0.y <= ticks }
        // What comes down comes down in a cloud, on whoever stood on it.
        for k in hold.stretches.flatMap({ Array($0.works) }) + hold.inner.flatMap({ Array($0.works) }) where works[k].fallen && !siege.down.contains(k) {
            siege.down.append(k)
            siege.falls.append(Siege.Fall(at: (works[k].a + works[k].b) / 2, way: simd_normalize(works[k].b - works[k].a + SIMD2(1e-3, 0)), half: simd_distance(works[k].a, works[k].b) / 2, tick: ticks, mine: false,
                                          quiet: siege.sprung && time < (siege.began ?? 0) + 3))
            if !siege.sprung || time > (siege.began ?? 0) + 5 { strikes.append(Strike(from: foot(k, 0), to: foot(k, 0), delay: 0.05, size: 15, side: 0, kind: .shell)) }
        }

        if whole {
            // A gate is hacked at by whoever stands before it, a ram does it far faster; a ladder is thrown down by those above while few are on it.
            for s in hold.stretches + hold.inner { if let g = s.gate, works[g].bars {
                var hands: Float = 0
                for (i, u) in units.enumerated() where u.side == 0 && u.fights && simd_distance(u.report.at, foot(g, 0)) < 15 + u.report.spread { hands += (siege.tasks[i].role == .ram ? 9 : 0.5) * u.report.men / 100 }
                if hands > 0 { wear(g, hands * 2.2) }
            } }
            for (k, l) in siege.ladders.enumerated() where works[l.x].stands > 0 && works[l.x].width < 8 {
                let top = foot(l.y, -6), up = strength(1, near: top, 34), under = strength(0, near: foot(l.y, 12), 34)
                // The more there are above, and the fewer below, the sooner it is down again.
                if up > 0.03, !units.contains(where: { $0.side == 0 && $0.fights && inside($0.report.at) && simd_distance($0.report.at, top) < 46 }) { if dice.uniform() < 0.34 * up / (up + 0.2 * under) { (works[l.x].stands, siege.dropped[k]) = (0, time) } }
            }
            // And whoever is at the foot of a wall that is still manned has stones, pots and fire on his head.
            for (i, u) in units.enumerated() where u.side == 1 && u.report.men >= 8 && (siege.tasks[i].role == .wall || siege.tasks[i].role == .keep && siege.tasks[i].site > 0) {
                guard let foe = units.filter({ $0.side == 0 && $0.fights && simd_distance($0.report.at, u.report.at) < 30 + $0.extent.y && inside($0.report.at) == false }).min(by: { simd_distance_squared($0.report.at, u.report.at) < simd_distance_squared($1.report.at, u.report.at) }),
                      siege.tasks[i].role == .wall ? Stronghold.off(u.report.at, hold.corners) < 0 : within(u.report.at, hold.inner), dice.uniform() < 0.8 * siege.walls else { continue }
                let to = u.report.at + simd_normalize(foe.report.at - u.report.at) * min(simd_distance(foe.report.at, u.report.at), 15) + SIMD2(dice.normal(), dice.normal()) * 3
                strikes.append(Strike(from: u.report.at, to: to, delay: 0.3, size: 4.2, side: 1, kind: .shell))
            }
            // What towers are for: whoever comes up a ladder, over a belfry's bridge or into a breach is shot at from both sides, for as long as the walls on
            // either hand of it are manned; and has oil and stones on his head at its foot.
            if siege.yielded == nil, siege.began != nil {
                let ups = siege.ladders.filter { works[$0.x].stands > 0 }.map(\.y) + siege.down.filter { k in hold.stretches.contains { $0.works.contains(k) } }
                for piece in ups {
                    let manned = strength(1, near: foot(piece, -6), 70)
                    guard manned > 0.02, strength(0, near: foot(piece, 10), 40) > 0.01 else { continue }
                    let along = simd_normalize(works[piece].b - works[piece].a + SIMD2(1e-3, 0))
                    for hand in [Float(-1), 1] where dice.uniform() < min(siege.walls * 0.5, 1) {
                        strikes.append(Strike(from: foot(piece, -2) + along * hand * 30, to: foot(piece, 9) + SIMD2(dice.normal(), dice.normal()) * 5, delay: 0.35, size: 5.5, side: 1, kind: .shell))
                    }
                }
            }
            // The inner gate stands open for the garrison's own until the enemy is before it, or the last of them are in.
            if let g = hold.inner.compactMap(\.gate).first, !works[g].fallen {
                let near = strength(0, near: foot(g, 0), 40) > 0.05, left = units.contains { $0.side == 1 && $0.fights && !within($0.report.at, hold.inner) && simd_distance($0.report.at, hold.ward) < hold.close + 90 }
                works[g].open = !near && (siege.yielded.map { left && time - $0 < 9 } ?? true)
            }
            // The besieged give up the outer wall when too few are left on it, or too many are over it.
            if siege.yielded == nil, siege.began != nil {
                var over: Float = 0, own: Float = 0
                for u in units {
                    if u.side == 0, u.fights, inside(u.report.at) { over += u.strength }
                    if u.side == 1, u.fights, !within(u.report.at, hold.inner) { own += u.strength }
                }
                if !siege.thrown, siege.leaving == nil, over > 0.3 && keepers(siege) < siege.stand.yield * siege.keepers || over > 1.4 * own + 1 { siege.yielded = time; bid(1, .keep, weight: 8) }
            }
            // The keep is taken from within its own ward, not from before it.
            if !units.contains(where: { $0.side == 0 && $0.fights && within($0.report.at, hold.inner) }) { seats[1].threat = 0 }
            if let since = siege.leaving { if time > since + Siege.going { besieging = siege; award(to: 1); return } }
            else if !judge(&siege) {
                besieging = siege
                // On the table it is over with that.
                if imagined { award(to: 1); return }
                siege.leaving = time
            }
            // The place is his once the gate of the keep is in and he is in it.
            if let g = hold.inner.compactMap(\.gate).first, works[g].fallen, siege.lodged, strength(0, near: foot(g, 0), 36) > 0.25 { besieging = siege; award(to: 0); return }
            // And the place is his when those left in it are too few to hold anything against those who are in.
            var holding: Float = 0, garrison: Float = 0, entered: Float = 0
            for u in units where !u.phantom { if u.side == 1 { holding += u.report.men; garrison += Float(u.men) } else if inside(u.report.at) { entered += u.report.men } }
            if siege.yielded != nil, holding < 0.12 * garrison, entered > 6 * holding {
                besieging = siege
                award(to: 0)
                return
            }
        }
        for i in units.indices { (units[i].cut, units[i].beset) = (0, 0) }
        besieging = siege
    }
    private func sun(_ s: Siege) -> Float { s.sun(time) }
    private func keepers(_ s: Siege) -> Float {
        var sum: Float = 0
        for (i, u) in units.enumerated() where u.side == 1 && (s.tasks[i].role == .wall || s.tasks[i].role == .reserve) { sum += u.report.men }
        return sum
    }
    func hemmed(_ i: Int) -> Bool { besieging != nil && units[i].side == 1 && !beaten[1] && besieging!.tasks[i].role != .sally }
    /// How many of a division are still in hand.
    private func fit(_ s: Siege, _ division: Int) -> Float {
        var sum: Float = 0
        for (i, u) in units.enumerated() where u.side == 0 && s.tasks[i].role == .storm && s.tasks[i].site == division { sum += u.report.men }
        return sum
    }

    /// How it goes with whoever is going in. One division makes one try. It has got in to stay when they give up the wall; it is thrown back when more than a third of it is
    /// gone, or when no way in is left to it. Then the trumpet calls it to its trench, and a while later he is heard: another try, with a fresh division, or none. False once
    /// he gives it up.
    private func judge(_ siege: inout Siege) -> Bool {
        guard let now = siege.storms.last else { return true }
        let k = siege.storms.count - 1
        // Night only ends what has not ended by itself; whoever is in by then sees it through.
        if time > max(Siege.dawn + Siege.last, siege.lodged ? min(siege.storms[k].over! + 40, Siege.dawn + Siege.last + Siege.through - 2) : 0) { bid(0, .nightfall, weight: 9); return false }
        if siege.lodged {
            // In, but not through: he is spent when the most of those who were still fresh when the wall was won are gone.
            let left = (0..<3).reduce(Float(0)) { $0 + fit(siege, $1) }
            if left < Siege.spent * now.left { bid(0, .drawOff, weight: 9); return false }
            return true
        }
        guard let due = siege.due else {
            let since = time - now.from
            guard since > 2 else { return true }
            var end: Siege.Try.End?
            // Three in five of it are in, and nobody near by can put them out again.
            var into: Float = 0, at = SIMD2<Float>()
            for (i, u) in units.enumerated() where siege.tasks[i].role == .storm && u.fights && inside(u.report.at) { into += u.strength; at += u.report.at * u.strength }
            let holds = into * 500 > 0.6 * fit(siege, k) && since > 6 && into > 2 * strength(1, near: at / max(into, 0.01), 120)
            if siege.yielded != nil || holds { end = .lodged } else if fit(siege, k) < siege.bears * now.men { end = .broken }
            else if since > 22, since > 30 || hold.stretches.allSatisfy({ way(through: $0) == nil }) {
                let some = units.enumerated().contains { i, u in u.side == 0 && siege.tasks[i].role == .storm && u.fights && inside(u.report.at) }
                if !some { end = .shut }
            }
            guard let end else { return true }
            (siege.storms[k].end, siege.storms[k].over, siege.storms[k].left) = (end, time, (0..<3).reduce(Float(0)) { $0 + fit(siege, $1) })
            guard end != .lodged else { return true }
            // The trumpet: back to the trench. What they climbed by is thrown down or burnt after them, and the gap is barred again.
            bid(0, .repulsed(now.storm.way, end), weight: 9)
            for i in units.indices where units[i].side == 0 && siege.tasks[i].role == .storm && siege.tasks[i].site == k { siege.tasks[i].step = 9 }
            for (k, l) in siege.ladders.enumerated() where siege.dropped[k] < 0 {
                works[l.x].stands = 0
                siege.dropped[k] = time
                if works[l.x].width > 8 { fire(works[l.x].a) }
            }
            for i in units.indices where siege.tasks[i].role == .belfry && siege.tasks[i].step > 1 || siege.tasks[i].role == .ram && siege.tasks[i].step < 9 && units[i].report.men < 0.45 * Float(units[i].men) { siege.tasks[i].step = 9; if siege.tasks[i].role == .ram { burn(i, &siege) } }
            if let b = siege.barred { siege.digs.append(Siege.Dig(work: b, from: time, to: time + 8)) }
            siege.due = time + 5
            if !imagined { besieging = siege; rethinks = Moot(reconsider()) }
            return true
        }
        guard time >= due else { return true }
        besieging = siege
        let verdict = imagined ? offhand() : siege.verdict ?? rethinks!.verdict
        (rethinks, siege.verdict, siege.due) = (nil, nil, nil)
        guard let next = verdict.storm else { bid(0, .leave(verdict.why), weight: 9); return false }
        if !imagined { bid(0, .retry(verdict.why, next.way, compass(next.site)), weight: 9) }
        besieging = siege
        again(next)
        siege = besieging!
        return true
    }
    /// What burns goes up at once and then for a while: seen, and heard.
    private func fire(_ p: SIMD2<Float>) {
        strikes.append(Strike(from: p, to: p, delay: 0.1, size: 11, side: 1, kind: .magazine))
        for k in 1...4 { strikes.append(Strike(from: p, to: p + SIMD2(dice.normal(), dice.normal()) * 3, delay: 0.5 * Float(k), size: 5, side: 1, kind: .shell)) }
    }
    private func burn(_ i: Int, _ siege: inout Siege) {
        let to = simd_normalize(units[i].face + SIMD2(1e-4, 0)), p = units[i].report.at + to * 6
        siege.wrecks.append(Siege.Wreck(craft: .ram, at: p, head: to, since: time))
        fire(p)
    }
    /// The next division makes ready where it is to go in: once it lies in the trench there, it goes.
    func again(_ next: Siege.Storm) {
        guard var siege = besieging else { return }
        let k = siege.storms.count, there = before(front(next.site) + 66, round(hold.stretches[next.site].mid))
        (siege.storm, siege.due, siege.verdict) = (next, nil, nil)
        var far: Float = 0, n: Float = 0
        for i in units.indices where units[i].side == 0 {
            switch siege.tasks[i].role {
            case .storm: if siege.tasks[i].site == k, units[i].fights { far += simd_distance(units[i].report.at, there); n += 1; siege.tasks[i].step = 0 }
            // Whoever is left of those who carry has fetched new ladders.
            case .ladder: if units[i].report.men > 25 { (siege.tasks[i].step, siege.tasks[i].mark, siege.tasks[i].site) = (0, -1, 0) }
            case .ram: if siege.tasks[i].step < 9 { siege.tasks[i].step = 0 }
            default: break
            }
        }
        siege.storms.append(Siege.Try(storm: next, from: time + min(max(far / max(n, 1) / 27, 5), 12), men: fit(siege, k)))
        besieging = siege
    }

    /// One side's orders.
    /// A trial may say how hard the walls hit back.
    package func fortify(_ walls: Float) { besieging?.walls = walls }
    /// What a siege adds to the din of a tick, beside what its men and the bursts say for themselves: an engine let go, a wall or a mine going, and the cheer at
    /// it, the ram on the gate. Loud and few.
    package func besieged(_ d: inout Din) {
        guard let siege = besieging else { return }
        let size = SIMD2<Float>(field.size), tick: Float = 1 / 30
        for g in siege.engines where time - g.loosed < tick * 0.5 && g.weight > 1.5 {
            switch g.craft {
            case .bombard: d.add(.cannon, at: g.at / size, moment: 0)
            case .mortar: d.add(.mortar, at: g.at / size, moment: 0)
            default: d.add(.catapult, at: g.at / size, power: g.craft == .trebuchet ? 1 : 0.7, moment: 0)
            }
        }
        for f in siege.falls where f.tick == ticks && !f.quiet {
            d.add(f.mine ? .magazine : .crash, at: f.at / size, many: 3, moment: 0)
            // Those who are to go in see it come down.
            if let u = units.indices.first(where: { units[$0].report.men >= 1 && siege.tasks[$0].role == .storm }) { d.add(.shout, at: units[u].report.at / size, many: 400) }
        }
        // The trumpet that calls them back.
        if siege.thrown, let over = siege.storms.last?.over, time - over < tick * 0.5 { d.add(.trumpet, at: before(hold.reach + 72, round(hold.stretches[siege.storm.site].mid)) / size, whose: 0, moment: 0) }
        if Int(time / 1.6) != Int((time - tick) / 1.6), let r = units.indices.first(where: { siege.tasks[$0].role == .ram && units[$0].report.men >= 20 }) {
            for s in hold.stretches + hold.inner { if let gate = s.gate, works[gate].bars, simd_distance(units[r].report.at, foot(gate, 0)) < 19 { d.add(.crash, at: foot(gate, 0) / size, power: 0.6, moment: 0) } }
        }
    }

    /// How much a unit has on its hands in a siege, for whoever looks on: those the storm has called have all the light, those who wait in their lines hardly any.
    /// Nil where a siege has nothing to say of it.
    package func called(_ i: Int) -> Float? {
        guard let siege = besieging, time > Siege.dawn - 50, units[i].side == 0, siege.tasks.indices.contains(i) else { return nil }
        let u = units[i], t = siege.tasks[i]
        if siege.leaving != nil { return 0.45 }
        if u.report.engaged > 0.02 { return 1 }
        switch t.role {
        case .storm: return (2..<9).contains(t.step) ? 1 : t.site == siege.turn ? (t.step == 9 ? 0.5 : 0.25) : t.site == siege.turn + 1 && siege.began != nil ? -0.2 : -0.75
        case .ladder, .belfry, .ram: return (1..<9).contains(t.step) ? 1 : 0.3
        case .shot: return u.target != nil ? 0 : -0.6
        case .crew: return 0
        default: return -0.75
        }
    }

    func besiege(_ s: Staff, _ dt: Float) {
        guard var siege = besieging else { return }
        let was = time - dt
        func due(_ every: Float, _ phase: Int) -> Bool { let p = Float(phase) * 0.618; return ((time / every + p).rounded(.down)) != ((was / every + p).rounded(.down)) }
        let reach = hold.reach, lines = front(siege.storm.site), plan = siege.storm, site = hold.stretches[plan.site], start = siege.storms.last?.from ?? Siege.dawn, since = siege.began == nil ? -1 : time - start
        // Before where he means to get in: the middle of the stretch, or the corner the mine is under.
        let about = round(plan.way == .mine ? (hold.towers[plan.site] ?? hold.towers[(plan.site + 1) % hold.towers.count]).map { works[$0].a } ?? site.mid : site.mid)
        // Where there is a way in, that is the way: the one the plan made, or any other.
        // Up ladders they do not wait until one stands: they are at the foot of the wall when it does.
        let foremost = plan.way == .escalade && since > 0 && !siege.thrown ? siege.ladders.indices.last { siege.dropped[$0] < 0 && site.works.contains(siege.ladders[$0].y) }.map { siege.ladders[$0].y } : nil
        let open = way(through: site) ?? foremost, entry = open ?? (siege.lodged || plan.way == .escalade && siege.storms.count < 2 ? hold.stretches.lazy.compactMap { self.way(through: $0) }.first : nil), inner = hold.inner.compactMap { way(through: $0) }.first
        // How much comes at each stretch, for the besieged to tell where they are wanted.
        let alarm: [Float] = s.side == 0 ? [] : hold.stretches.map { k in strength(0, near: k.mid + k.out * 30, 85) * (way(through: k) != nil ? 4 : 1) }
        var ladder = 0, party = 0, column = [0, 0, 0], shot = 0, spare = 0
        for i in units.indices where units[i].side == s.side {
            var t = siege.tasks[i]
            let u = units[i], c = u.corps
            defer {
                siege.tasks[i] = t
                // A column that turns about waits for its own tail.
                if s.side == 1, units[i].shape == .column { units[i].shape = t.role == .sally ? .wedge : .block }
                // The garrison holds the edge of its walls: only those who sally go beyond it.
                if s.side == 1, t.role != .sally, let to = units[i].way.last, !inside(to) { units[i].way = []; units[i].charges = false }
            }
            switch t.role {
            case .ladder: ladder += 1; party += 1
            case .belfry, .ram: party += 1
            case .storm: column[t.site] += 1
            case .shot: shot += 1
            case .reserve: spare += 1
            default: break
            }
            guard u.report.men >= 1 else { continue }
            if u.drill.range > 0, due(0.5, i) { aim(s, i) }
            guard due(1, i) else { continue }
            // He gives it up: out of the lines and away, the way they came, and nobody is left standing.
            if s.side == 0, siege.leaving != nil {
                var goal = hold.at
                while firmly(goal + hold.out * 24) || simd_distance(goal, hold.at) < reach + 260 { goal += hold.out * 24; if goal.x < 20 || goal.y < 20 || goal.x > Float(field.size.x) - 20 || goal.y > Float(field.size.y) - 20 { break } }
                goal = simd_clamp(goal, SIMD2(14, 14), SIMD2<Float>(field.size) - 14)
                march(s, c, i, to: goal, straight: true)
                units[i].way.append(goal)
                (units[i].shape, units[i].charges, units[i].target, units[i].gait) = (.block, false, nil, 0)
                continue
            }
            // Whoever is behind a wall from him is none of his business.
            let here = u.report.at, foe = nearest(s, here, within: u.arm == .horse ? 200 : 105) { [self] in (inside($0.at) == inside(here) || units[i].report.engaged > 0.05) && field.wall(between: here, $0.at) == 0 }
            switch t.role {
            // Without.
            case .shot:
                // From the camp to the first parallel when it is dug, and to the second under the walls.
                let n = shot - 1, x = Float((n + 1) / 2) * (n % 2 == 0 ? 1 : -1), far = time > 2.55 * Siege.day ? lines + 64 : lines + 150
                if time > 1.3 * Siege.day { send(i, before(far + 4, about + x * (far > lines + 100 ? 62 : 58) / far), look: -turned(hold.out, about + x * 60 / far)) }
            case .storm:
                let n = column[t.site] - 1, x = Float((n + 1) / 2) * (n % 2 == 0 ? 1 : -1)
                if u.report.men < 0.5 * Float(u.men) || t.step == 9 {
                    // Back at a run to the trench they came from, and from there to their camp.
                    let runs = siege.storms.last?.over.map { time - $0 < 9 } ?? false
                    t.step = 9
                    units[i].gait = runs ? u.drill.rush : 0
                    send(i, before(lines + (runs ? 72 + Float(n / 3) * 24 : 270), about + x * (runs ? 0.16 : 0.1)), runs ? .block : nil)
                    break
                }
                guard time > Siege.dawn - 30 else { break }
                // One attack at a time: a column's ranks go one after another, and a division when the one before it is in.
                let turn = siege.turn, late = siege.lodged && t.site > turn, wait: Float = n < 3 ? 0 : 3 + Float(n / 3) * 2.5
                guard let entry, siege.lodged || t.site == turn, !siege.thrown, since > wait, !late || time > siege.storms.last!.over! + wait + 2 * Float(t.site - turn) else {
                    // Nobody stands in the open under the walls. Those who go first lie in the second parallel, the rest of their division in the first; the other
                    // divisions stay in their camps, out of bowshot, until they are called.
                    // Once a storm has gone in, the next division comes up to the first parallel, to be at hand.
                    if t.step < 2, t.site == turn + 1, siege.began != nil, since > 7 { send(i, before(lines + 152, about + x * 70 / (lines + 152)), look: -turned(hold.out, about), .line) }
                    if t.step < 2, t.site == turn {
                        if n < 3 { send(i, before(lines + 66, about + Float(n - 1) * 60 / (lines + 66)), look: -turned(hold.out, about), .line) }
                        else { send(i, before(lines + 152, about + x * 70 / (lines + 152)), look: -turned(hold.out, about), .line) }
                    }
                    break
                }
                t.step = max(t.step, 2)
                if let foe, inside(here) || simd_distance(here, foot(entry, 0)) < 60 { fall(on: i, foe) }
                else if entry == foremost, way(through: site) == nil { if simd_distance(here, foot(entry, 40)) < 34 || simd_distance(here, foot(entry, 12)) < 34 { units[i].way = [foot(entry, 12)] } else { march(s, c, i, to: foot(entry, 40), straight: true) } }
                else if !inside(here) { march(s, c, i, to: foot(entry, -30)); (units[i].shape, units[i].charges) = (.block, true) }
                else if inner != nil || within(here, hold.inner) { march(s, c, i, to: hold.keep) }
                else { march(s, c, i, to: foot(middle(hold.inner.first { $0.gate != nil }!), 14)) }
                units[i].charges = units[i].charges || inside(here)
            case .ladder, .belfry:
                // Each party has a piece of wall: by the plan, where the show is made, beside the breach, or all round.
                let belfry = t.role == .belfry, k = ladder - 1
                if t.mark < 0 {
                    // Coming again elsewhere: side by side on the stretch the plan now names.
                    let pieces = site.works.filter { works[$0].kind == .wall }
                    t.mark = pieces[min(max(pieces.count / 2 + (k / 2 + 1) * (k % 2 == 0 ? 1 : -1), 0), pieces.count - 1)]
                    t.site = 0
                }
                // Where a breach, a mine or the ram is the plan, the ladders wait: they are for when that fails.
                let piece = t.mark, half = works[piece].width / 2, hour: Float = t.site == 1 ? -6 : plan.way != .escalade || siege.thrown ? .infinity : belfry ? -5 : 0
                guard time > Siege.dawn - 50 else { break }
                switch t.step {
                case 0:
                    // In the dark as far as the second parallel, and from there at a run, so that the ladders touch the wall as the day breaks.
                    send(i, hour == .infinity ? berth(party - 1) : before(lines + (belfry ? 96 : 65), round(foot(piece, 0))), .block)
                    if time > start + hour - 3 { t.step = 1 }
                case 1:
                    // By the ways of the field: round a ravelin, over the fascines.
                    march(s, c, i, to: foot(piece, half + 4), straight: true)
                    units[i].shape = .block
                    units[i].look = simd_normalize(foot(piece, 0) - here + SIMD2(1e-3, 0))
                    if simd_distance(here, foot(piece, half + 4)) < 13 {
                        t.step = 2
                        siege.dropped.append(-1)
                        siege.ladders.append(SIMD2(raise(Work(.bridge, from: foot(piece, half + 3), to: foot(piece, -half - 4), width: belfry ? 9 : 5, side: 0, stands: belfry ? 1 : 0)), piece))
                        t.since = Float(siege.ladders.count - 1)
                    }
                case 9: send(i, berth(party - 1), .block)
                default:
                    let l = siege.ladders[Int(t.since)].x
                    if siege.thrown { t.step = belfry ? 9 : 0; send(i, berth(party - 1), .block) }
                    // Thrown down, it is picked up and set to the wall again.
                    else if siege.dropped[Int(t.since)] >= 0, time - siege.dropped[Int(t.since)] < 3 { units[i].way = [] }
                    else if !works[l].carries { siege.dropped[Int(t.since)] = -1; works[l].stands = min(works[l].stands + 0.5 * min(u.report.men / 40, 1), 1); units[i].way = [] }
                    else if let foe { fall(on: i, foe) } else if !inside(here) { units[i].way = [foot(piece, -half - 12)]; units[i].charges = true } else { units[i].way = [] }
                }
            case .ram:
                // To the gate, when the storm begins; where the gate is the plan, with it.
                guard let g = hold.stretches.filter({ $0.gate != nil }).max(by: { simd_dot($0.out, hold.out) < simd_dot($1.out, hold.out) })?.gate, t.step < 9 else { break }
                if siege.thrown || u.report.men < 0.3 * Float(u.men) { t.step = siege.thrown ? 0 : 9; if t.step == 9 { burn(i, &siege) }; send(i, berth(party - 1), .block); break }
                // In the dark as far as the ladders would lie, and from there to the gate as the day breaks.
                if plan.way == .ram, time > Siege.dawn - 50, time <= start - 4 { send(i, before(lines + 90, round(foot(g, 0))), .block); break }
                guard plan.way == .ram && time > start - 4 || siege.lodged && (!hold.moat || !works[g].bars) else { break }
                t.step = 1
                // With the outer wall won, it is brought to the gate of the inner ward.
                if siege.yielded != nil, let inner = hold.inner.compactMap(\.gate).first, works[inner].bars, entry != nil || !works[g].bars {
                    if simd_distance(here, foot(inner, works[inner].width / 2 + 5)) > 8 { march(s, c, i, to: foot(inner, works[inner].width / 2 + 5), straight: inside(here)) } else { units[i].way = [] }
                    break
                }
                if works[g].bars { send(i, foot(g, works[g].width / 2 + 5), look: simd_normalize(foot(g, 0) - here + SIMD2(1e-3, 0)), .block) }
                else if let foe { fall(on: i, foe) } else { units[i].way = inside(here) ? [] : [foot(g, -20)] }
            case .horse:
                // Whoever sallies is ridden down, once they are in the saddle, but not as far as under the walls.
                if siege.out.map({ time - $0 > 5 }) ?? false, let foe = nearest(s, here, within: 400, where: { [self] in siege.tasks[$0.unit].role == .sally && Stronghold.off($0.at, hold.corners) > 70 }) { fall(on: i, foe) } else if simd_distance(here, u.station) > 30 { send(i, u.station, look: -hold.out, .block) }
            case .crew: break

            // Within.
            case .wall:
                guard siege.yielded != nil else { break }
                if within(here, hold.inner) { units[i].way = []; units[i].look = simd_normalize(here - hold.ward + SIMD2(1e-3, 0)) } else { march(s, c, i, to: hold.keep, aside: turned(SIMD2(hold.close * 0.4, 0), Float(i))) }
            case .reserve:
                if siege.yielded != nil {
                    if within(here, hold.inner) { if let foe, within(foe.at, hold.inner) { fall(on: i, foe) } else { units[i].way = [] } } else { march(s, c, i, to: hold.keep, aside: turned(SIMD2(hold.close * 0.3, 0), Float(i))) }
                    break
                }
                if let foe, inside(foe.at), inside(here) { fall(on: i, foe); break }
                // All of them to the stretch most threatened; with nothing coming, behind the stretch the plan names.
                let most = alarm.indices.max { alarm[$0] < alarm[$1] }!, k = alarm[most] > 0.3 ? most : siege.stand.behind, near = alarm[k] > 0.3
                let to = hold.stretches[k].mid - hold.stretches[k].out * (near ? 34 : 0.42 * reach), along = SIMD2(-hold.stretches[k].out.y, hold.stretches[k].out.x) * (Float((spare - 1) % 3) - 1) * (near ? 34 : 46)
                // Three abreast, and three behind them; closer together where there is no room.
                let spot = to - hold.stretches[k].out * (spare > 3 ? 32 : 0), room = field.wall(between: to, spot + along) == 0 && inside(spot + along), aside = room ? spot + along - to : along * 0.3
                // Once there they stand.
                if simd_distance(here, to + aside) < 22 { units[i].way = []; units[i].shape = .block } else { march(s, c, i, to: to, aside: aside) }
                units[i].look = hold.stretches[k].out
            case .keep:
                if t.site == 0, let foe, within(foe.at, hold.inner) { fall(on: i, foe) } else if t.site == 0, simd_distance(here, hold.keep) > 20 { send(i, hold.keep, look: simd_normalize(hold.at - hold.ward + SIMD2(1e-3, 0)), .block) }
            case .sally:
                // Horse does not wait for foot to make way.
                units[i].foe = 0
                // Out by the gate nearest his engines, straight at them, a torch to one or two, and back before his horse has cut them off.
                let mark = siege.engines.indices.filter { siege.engines[$0].burnt == nil }.min { simd_distance_squared(siege.engines[$0].at, here) < simd_distance_squared(siege.engines[$1].at, here) }
                guard let door = hold.stretches.filter({ $0.gate != nil && !works[$0.gate!].fallen }).max(by: { simd_dot($0.out, hold.out) < simd_dot($1.out, hold.out) }), let g = door.gate else { units[i].way = []; break }
                let goes = siege.stand.sally == 1 && mark != nil && time > 28 && time < 36
                switch t.step {
                case 0:
                    // They gather behind it at dusk.
                    guard goes, inside(here), simd_distance(here, foot(g, -34)) < 40 else { if siege.stand.sally == 1, mark != nil, time > 18, time < 36 { march(s, c, i, to: foot(g, -34)) }; break }
                    (t.step, t.since, works[g].open, siege.out) = (1, time, true, time)
                    bid(1, .sally(compass(hold.stretches.firstIndex { $0.gate == g }!)))
                    if let b = hold.bridge, hold.stretches.contains(where: { $0.gate == g && $0.works.contains(g) }), simd_distance(works[b].a, foot(g, 0)) < 40 { (works[b].stands, works[b].open) = (1, true) }
                case 1:
                    if inside(here) { march(s, c, i, to: foot(g, 34)) }
                    else if siege.began != nil, let foe = nearest(s, here, within: 240, where: { [self] in !inside($0.at) }) { fall(on: i, foe) }
                    else if let mark {
                        let e = siege.engines[mark].at
                        march(s, c, i, to: e, straight: true)
                        units[i].way = [e]
                        (units[i].shape, units[i].charges) = (.wedge, true)
                        if simd_distance(here, e) < 34 {
                            siege.engines[mark].burnt = time
                            fire(e)
                            if !imagined, siege.engines.filter { $0.burnt != nil }.count == 1 { bid(1, .powder, weight: 7) }
                        }
                    }
                    if time > t.since + 18 || siege.engines.filter { $0.burnt != nil }.count > 1 || u.report.men < 0.5 * Float(u.men) || mark == nil { t.step = 2 }
                case 2:
                    march(s, c, i, to: foot(g, -30))
                    units[i].charges = true
                    if inside(here) || time > t.since + 30 { (t.step, works[g].open, siege.out) = (3, false, nil); if let b = hold.bridge, hold.moat, simd_distance(works[b].a, foot(g, 0)) < 40 { (works[b].stands, works[b].open) = (0, false) } }
                default: units[i].way = inside(here) ? [] : units[i].way
                }
            }
        }
        besieging = siege
    }

    /// The plans, for whoever looks on: his great arrow from where his columns stand to where they mean to get in and on to the keep, the show he makes, and
    /// where the besieged stand and sally.
    func outline() {
        guard let siege = besieging, schemes.count > 1 else { return }
        let plan = siege.storm, site = hold.stretches[plan.site], n = hold.stretches.count, corner = hold.towers[plan.site] != nil ? plan.site : (plan.site + 1) % n
        // To the way in, or to where it is to be made: under the corner, for a mine.
        let piece = way(through: site) ?? (plan.way == .mine && hold.towers[corner] != nil ? hold.stretches[corner].works.lowerBound : middle(site))
        var mass = SIMD2<Float>(), weight: Float = 0
        for (i, u) in units.enumerated() where u.side == 0 && u.fights && siege.tasks[i].role == .storm && siege.tasks[i].step != 9 && (siege.lodged || siege.tasks[i].site == siege.turn) && inside(u.report.at) == siege.lodged { mass += u.report.at * u.strength; weight += u.strength }
        func line(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> [SIMD2<Float>] { let n = max(Int(simd_distance(a, b) / 16), 1); return (0...n).map { simd_mix(a, b, SIMD2(repeating: Float($0) / Float(n))) } }
        var his: [Scheme.Body] = []
        // Straight through the way in, so that nobody has to ask which it is, and on to the gate of the keep; once they are in, from where they are.
        let far = weight > 0 ? simd_distance(mass / weight, foot(piece, 0)) : 0, within = hold.inner.first { $0.gate != nil }.map { foot($0.gate!, 14) } ?? hold.keep
        if weight > 0.5, !siege.thrown, siege.leaving == nil, siege.lodged ? simd_distance(mass / weight, within) > 60 : far > 50 {
            let way = siege.lodged ? line(mass / weight, within) : line(foot(piece, min(far, 130)), foot(piece, -26)) + line(foot(piece, -26), within).dropFirst()
            his.append(Scheme.Body(kind: .strike, great: true, key: 1000 + siege.storms.count * 2 + (siege.lodged ? 1 : 0), way: way, weight: weight, sets: Siege.dawn, made: schemes[0].made, spots: []))
        }
        if let show = plan.show, siege.storms.count < 2 { let k = hold.stretches[show]; his.append(Scheme.Body(kind: .feint, great: false, key: 7, way: line(k.mid + k.out * 150, k.mid + k.out * 30), weight: 2, sets: Siege.dawn - 6, made: schemes[0].made, spots: [])) }
        schemes[0].bodies = beaten[0] ? [] : his
        var theirs: [Scheme.Body] = []
        if siege.yielded == nil {
            let k = hold.stretches[siege.stand.behind], at = k.mid - k.out * 0.42 * hold.reach
            theirs.append(Scheme.Body(kind: .reserve, great: false, key: 3, way: [at], weight: 3, sets: 0, made: schemes[1].made, spots: []))
            theirs.append(Scheme.Body(kind: .hold, great: false, key: 4, way: [site.mid - site.out * 16, site.mid + site.out * 8], weight: 4, sets: 0, made: schemes[1].made, spots: []))
        } else { theirs.append(Scheme.Body(kind: .hold, great: false, key: 5, way: [hold.keep, hold.keep + simd_normalize(hold.at - hold.ward + SIMD2(1e-3, 0)) * 24], weight: 4, sets: 0, made: schemes[1].made, spots: [])) }
        if siege.out != nil, let i = units.indices.first(where: { siege.tasks[$0].role == .sally }), let e = siege.engines.min(by: { simd_distance_squared($0.at, units[i].report.at) < simd_distance_squared($1.at, units[i].report.at) }), siege.tasks[i].step == 1,
           let g = hold.stretches.filter({ $0.gate != nil }).max(by: { simd_dot($0.out, hold.out) < simd_dot($1.out, hold.out) })?.gate {
            // Out through the gate that is open, and there.
            let at = units[i].report.at, way = inside(at) ? line(at, foot(g, 0)) + line(foot(g, 0), foot(g, 30)).dropFirst() + line(foot(g, 30), e.at).dropFirst() : line(at, e.at)
            theirs.append(Scheme.Body(kind: .strike, great: false, key: 6, way: way, weight: 1, sets: 0, made: schemes[1].made, spots: []))
        }
        schemes[1].bodies = beaten[1] ? [] : theirs
    }
}

extension Command {
    /// How a siege went, storm by storm: from when to when, how it ended, and what it cost the division; and what both sides had left.
    package var chronicle: String {
        guard let s = besieging else { return "" }
        func part(_ side: Int) -> String { let u = units.filter { $0.side == side }; return String(format: "%.1f of %.1fk", u.reduce(0) { $0 + $1.report.men } / 1000, Float(u.reduce(0) { $0 + $1.men }) / 1000) }
        return s.storms.map { String(format: "%@ %d %.0f-%@ %@", "\($0.storm.way)", $0.storm.site, $0.from - Siege.dawn, $0.over.map { String(Int($0 - Siege.dawn)) } ?? "", $0.end.map { "\($0)" } ?? "open") }.joined(separator: ", ")
            + "; \(s.stand.sally)\(s.stand.behind); left \(part(0)) and \(part(1)), \(s.engines.filter { $0.burnt != nil }.count) engines burnt"
    }
    /// How a siege stands, in a line, for the workbench.
    package var leaguered: String {
        guard let siege = besieging, let hold = field.stronghold else { return "" }
        let site = hold.stretches[siege.storm.site], storm = units.indices.filter { siege.tasks[$0].role == .storm && units[$0].fights }
        return String(format: "wall %@; %d ladders, %d up; %d pieces down; storm units: %d waiting, %d going, %d inside, %d spent; inner gate %.2f%@%@", site.works.map { String(format: "%.1f", works[$0].stands) }.joined(separator: " "),
                      siege.ladders.count, siege.ladders.filter { works[$0.x].carries }.count, siege.down.count, storm.filter { siege.tasks[$0].step < 2 }.count, storm.filter { siege.tasks[$0].step == 2 && !inside(units[$0].report.at) }.count,
                      storm.filter { inside(units[$0].report.at) }.count, units.indices.filter { siege.tasks[$0].role == .storm && siege.tasks[$0].step == 9 }.count,
                      hold.inner.compactMap(\.gate).first.map { works[$0].stands } ?? 0, siege.yielded != nil ? ", outer wall given up" : "", siege.out != nil ? ", sally out" : "")
    }
}
