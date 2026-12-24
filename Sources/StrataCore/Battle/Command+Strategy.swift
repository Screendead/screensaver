import Foundation
import simd

/// How much the generals think. None: every marshal goes where his own judgement sends him. Rash: a plan by temper alone, and no second thoughts. Quick: such a
/// plan, but he watches what comes of it. Full: a council of war first, and then the same.
package enum Wit { case none, rash, quick, full, old }

/// A general's second thoughts, worked out on another thread. They are heard at a set moment, however long they took, so that a battle is
/// always the same battle.
final class Thought {
    let due: Float
    private let made = DispatchGroup()
    private var found: Choice?
    init(due: Float, _ think: @escaping () -> Choice?) {
        self.due = due
        DispatchQueue.global(qos: .userInitiated).async(group: made) { self.found = think() }
    }
    init(due: Float, was: Choice?) { (self.due, found) = (due, was) }
    var choice: Choice? { made.wait(); return found }
}

extension Command { nonisolated(unsafe) package static var tally: [String: Int] = [:]; static let lock = NSLock() }
/// From a general's plan to where each corps goes, and what he makes of the war as it goes on.
extension Command {
    private func counter(_ side: Int, _ c: Int, at: SIMD2<Float>, strength: Float, horse: Bool, show: Bool) -> Counter {
        Counter(side: side, corps: c, at: at, square: field.ways.footing(at), strength: strength, horse: horse, show: show)
    }
    /// The armies as they stand in their camps before anyone has a plan, for all generals to think about.
    private func parade() -> [Counter] {
        staffs.flatMap { s -> [Counter] in
            let camp = field.camps[s.side], right = SIMD2(-camp.face.y, camp.face.x), foot = s.corps.indices.filter { !s.corps[$0].horse && !s.corps[$0].phantom }, wings = s.corps.indices.filter { s.corps[$0].horse }
            return s.corps.indices.compactMap { c in
                let k = s.corps[c]
                guard !k.units.isEmpty else { return nil }
                let x: Float = k.phantom ? 0 : k.horse ? (wings.count < 2 ? 0 : wings.first == c ? -0.44 : 0.44) : (Float(foot.firstIndex(of: c)!) + 0.5) / Float(foot.count) - 0.5
                return counter(s.side, c, at: camp.at + right * x * camp.width, strength: k.units.reduce(Float(0)) { $0 + Float(units[$1].men) * units[$1].arm.worth / 500 }, horse: k.horse, show: k.phantom)
            }
        }
    }

    /// The generals make their plans, and each corps gets its orders.
    func plan(_ wits: [Wit], men: Int) {
        guard let council else { return }
        let all = parade(), tempers = houses.map(Temper.init)
        echelon(all)
        var choices = council.whims(all, tempers, &dice)
        if wits.contains(.full) || wits.contains(.old) {
            let (field, houses, minds, lie, atlas) = (field, houses, staffs.map(\.minds), lie, atlas)
            let weighed = council.openings(all, tempers, &dice) { orders, luck in
                Command(field: field, houses: houses, minds: minds, men: men, seed: luck, units: nil, lie: lie, router: Router(field.ways), wits: houses.map { _ in .none }, atlas: atlas, orders: orders).outcome(after: 60)
            }
            choices = zip(wits, zip(choices, weighed)).map { $0 == .full || $0 == .old ? $1.1 : $1.0 }
        }
        for (s, choice) in zip(staffs, choices) where wits[s.side] != .none {
            take(s, choice)
            s.old = wits[s.side] == .old
            if wits[s.side] != .rash { s.ponders = 5 + 5 * Float(s.side) / Float(sides) }
        }
    }
    private func take(_ s: Staff, _ choice: Choice) {
        s.idea = choice.idea
        for c in s.corps.indices { s.corps[c].legs = c < choice.legs.count ? choice.legs[c] : [] }
    }
    private func echelon(_ all: [Counter]) { for s in staffs { let front = council!.front(s.side, all); for c in s.corps.indices { s.corps[c].deep = !front.contains(c) } } }
    /// Orders given from outside, for a battle that is only imagined.
    func obey(_ orders: [[[Leg]]]) {
        echelon(parade())
        for (s, legs) in zip(staffs, orders) { take(s, Choice(idea: nil, legs: legs, value: 0)) }
    }

    /// Fights on by the staff's reckoning for so many seconds: what each side has made of it by then, against the best of the others.
    func outcome(after seconds: Float) -> SIMD4<Float> {
        let r = Reckoning(self), end = time + seconds
        while time < end, victor == nil { r.tick() }
        var left = SIMD4<Float>(), out = SIMD4<Float>()
        for s in 0..<sides { left[s] = standing(s) + 0.2 * holds(s) - 0.4 * seats[s].threat }
        for s in 0..<sides { out[s] = left[s] - ((0..<sides).filter { $0 != s }.map { left[$0] }.max() ?? 0) }
        return out
    }

    /// Where along its camp's front a corps should begin, from -1 to 1 of half its width, and whether in the second line: near the way it is to take.
    func berth(_ s: Staff, _ c: Int) -> (across: Float, behind: Bool)? {
        guard let first = s.corps[c].legs.first, let last = s.corps[c].legs.last else { return nil }
        let camp = field.camps[s.side], right = SIMD2(-camp.face.y, camp.face.x), wide = max(camp.width / 2, 1)
        let to = atlas!.spots[Int(first.spot)]
        return (min(max(simd_dot(to - camp.at, right) / wide, -0.9), 0.9), first.kind == .reserve || last.kind == .reserve)
    }

    /// A marshal carries out what he was told: on to the next spot once he has come to the last and it is time, and back if that is what was meant.
    func direct(_ s: Staff, _ c: Int) {
        let k = s.corps[c]
        guard let atlas, !k.legs.isEmpty, k.strength > 0 || k.phantom else { marshal(s, c); return }
        let pouring = pours(k), at = pouring ? k.at : k.there ? k.objective : k.standard, square = field.ways.footing(at), leg = k.legs[k.leg]
        var on = !k.sent
        if k.leg + 1 < k.legs.count, time >= k.legs[k.leg + 1].wait {
            let spot = atlas.spots[Int(leg.spot)], far = atlas.far[Int(leg.spot)][square], next = atlas.far[Int(k.legs[k.leg + 1].spot)]
            let come = far < (pouring ? 230 : 180) || next[square] < next[field.ways.footing(spot)] - 30
            switch leg.kind {
            case .lure, .feint: if k.engaged > 0.03 || k.nerve < 0.85 || k.phantom && nearest(s, k.at) < 150 { s.corps[c].leg += 1; on = true }
            // Who stood waiting does not first walk to where he might have waited.
            case .hold, .reserve: s.corps[c].leg += 1; on = true
            default: if come { s.corps[c].leg += 1; on = true }
            }
        }
        // The hour has struck: what stood in line now pours forward.
        if pours(s.corps[c]) != pouring { on = true }
        instruct(s, c)
        // Those behind close up as the front melts away.
        if !on, !pouring, !k.there || k.engaged > 0.01, Int(time / 4) != Int((time - 1.2) / 4) { close(s, c) }
        guard on else { return }
        s.corps[c].sent = true
        send(s, c)
    }
    /// Every unit that still stands takes the place nearest its own among those the corps has left, front ones first.
    private func close(_ s: Staff, _ c: Int) {
        let k = s.corps[c], right = SIMD2(-k.face.y, k.face.x)
        for arm in [Arm.foot, .horse, .rifles] {
            let mine = k.units.filter { units[$0].arm == arm && units[$0].report.men >= 1 && !units[$0].phantom }
            guard mine.count > 1 else { continue }
            let all = k.units.filter { units[$0].arm == arm }, places = all.map { (units[$0].berth, units[$0].post, units[$0].facing) }.sorted { $0.0.y < $1.0.y }.prefix(mine.count)
            var free = mine
            for p in places {
                let there = k.standard + right * p.0.x - k.face * p.0.y, i = free.indices.min { simd_distance_squared(units[free[$0]].at, there) < simd_distance_squared(units[free[$1]].at, there) }!, u = free.remove(at: i)
                (units[u].berth, units[u].post, units[u].facing) = p
            }
        }
    }
    private func nearest(_ s: Staff, _ p: SIMD2<Float>) -> Float { s.known.map { simd_distance($0.at, p) }.min() ?? .infinity }

    /// The corps sets out for the spot its present order names, beside any others that go there.
    private func send(_ s: Staff, _ c: Int) {
        let k = s.corps[c], leg = k.legs[k.leg], spot = atlas!.spots[Int(leg.spot)]
        let ahead = k.leg + 1 < k.legs.count ? atlas!.spots[Int(k.legs[k.leg + 1].spot)] : nil
        // It looks where the enemy is, or is to be expected.
        var look = SIMD2<Float>()
        for g in s.known { let d = g.at - spot, far = max(simd_length(d), 30); if far < 420 { look += d / far * g.strength / (1 + far * far / 32000) } }
        let to = simd_length(look) > 0.15 ? look : (ahead ?? s.foesAt) - spot, face = simd_length(to) > 1e-3 ? simd_normalize(to) : k.face
        if pours(k) {
            (s.corps[c].objective, s.corps[c].face, s.corps[c].there, s.corps[c].wary) = (spot, face, false, leg.kind == .flank)
            if leg.kind == .flank { stealthily(s, to: spot, into: s.far[c]) } else { s.far[c].update(from: atlas!.far[Int(leg.spot)], count: field.ways.stand.count) }
            for i in k.units where units[i].report.men >= 1 { signals.append(Signal(from: officers[k.marshal].at, to: units[i].report.at, side: s.side, rank: 1)) }
            return
        }
        // To hold, and to wait, is to stand where one stands, if that is near enough.
        var at = spot
        if leg.kind != .flank, leg.kind != .feint, simd_distance(k.standard, spot) < 320 { at = k.standard }
        at = field.ways.stand[field.ways.footing(simd_clamp(at, SIMD2(40, 40), SIMD2<Float>(field.size) - 40))]
        march(s, c, to: at, face: face, most: atlas!.breadth[Int(leg.spot)], reach: leg.kind == .hold || leg.kind == .lure ? 54 : 16, wary: leg.kind == .flank)
    }

    /// How wide a corps stands, and how deep.
    private func footprint(_ s: Staff, _ c: Int, most: Float = .infinity) -> SIMD2<Float> {
        var area: Float = 0
        for i in s.corps[c].units where units[i].report.men >= 1 { let e = units[i].extent; area += (e.x + Command.space) * (2 * e.y + Command.space) }
        // How wide it stands for its depth is the fourth of its orders.
        let wide = min(max((area * 1.8 * exp(0.6 * s.corps[c].orders[3])).squareRoot(), 150), 560, most)
        return SIMD2(wide, area / wide * 1.15)
    }

    /// The ways to a place that keep out of the enemy's sight, as far as anyone knows where he is.
    private func stealthily(_ s: Staff, to at: SIMD2<Float>, into far: UnsafeMutablePointer<Float>) {
        let n = field.ways.stand.count
        withUnsafeTemporaryAllocation(of: Float.self, capacity: n) { dread in
            for q in 0..<n {
                let p = SIMD2(Float(q % lie.squares.x) + 0.5, Float(q / lie.squares.x) + 0.5) * Float(Field.square), v = s.chart.read(p)
                dread[q] = min(1.2 * v[3] / 4 + 1.5 * v[2], 4) * (1 - 0.6 * lie.cover[q])
            }
            router.distances(to: at, into: far, dread: dread.baseAddress!)
        }
    }

    /// Sends a corps to a place, to draw up there facing one way. `wary`: by a way where the enemy does not see it, if there is one.
    func march(_ s: Staff, _ c: Int, to at: SIMD2<Float>, face: SIMD2<Float>, most: Float = .infinity, reach: Float, wary: Bool = false) {
        let k = s.corps[c], wide = footprint(s, c, most: most).x, f = front(s, c, at, face, wide, reach: reach)
        (s.corps[c].objective, s.corps[c].face, s.corps[c].wide, s.corps[c].there, s.corps[c].wary) = (at, face, wide, false, wary)
        if wary { stealthily(s, to: at, into: s.far[c]) } else { router.distances(to: at, into: s.far[c]) }
        // How far back it can stand there before it comes to the edge of the field.
        var room: Float = 0
        while case let p = at - face * room, p.x > 14, p.y > 14, p.x < Float(field.size.x) - 14, p.y < Float(field.size.y) - 14 { room += 10 }
        arrange(s, c, on: f, room: room)
        for i in k.units where units[i].report.men >= 1 { signals.append(Signal(from: officers[k.marshal].at, to: units[i].report.at, side: s.side, rank: 1)) }
    }

    /// What a general believes: his own corps as they are, and the enemy's where they were last seen, as strong as they looked then.
    private func belief(_ s: Staff) -> (all: [Counter], as: Kept) {
        var k = snapshot(thoughts: false), all: [Counter] = []
        for o in staffs where !beaten[o.side] {
            for c in o.corps.indices {
                let corps = o.corps[c]
                if o.side == s.side {
                    guard corps.strength > 0.3 || corps.phantom && corps.units.contains(where: { units[$0].report.men >= 1 }) else { continue }
                    var me = counter(s.side, c, at: corps.strength > 0 ? corps.at : corps.standard, strength: corps.strength, horse: corps.horse, show: corps.phantom)
                    me.busy = corps.engaged > 0.05
                    me.spent = me.busy && (corps.nerve < 0.75 || corps.strength < 0.5 * corps.whole)
                    all.append(me)
                    continue
                }
                var at = SIMD2<Float>(), weight: Float = 0, strength: Float = 0
                for j in corps.units {
                    // He takes them all for what they look like. Whom he has never seen he puts where their line should be.
                    let g = s.sightings[j], seen = g.time > -999, was = units[j], full = Float(was.men) * was.arm.worth / 500, now = g.empty ? 0 : seen ? g.strength : full
                    k.units[j].report = Report(men: now * 500 / was.arm.worth, at: seen ? g.at : was.report.at)
                    if seen { k.units[j].at += g.at - was.middle }
                    k.units[j].phantom = false
                    strength += now
                    at += k.units[j].report.at * (now + 0.01)
                    weight += now + 0.01
                }
                if strength > 0.4 { all.append(counter(o.side, c, at: at / weight, strength: strength, horse: corps.horse, show: false)) }
            }
        }
        return (all, k)
    }

    /// The general goes over it all again every few seconds, and sends a corps elsewhere if that is clearly better.
    func ponder(_ s: Staff) {
        guard let council else { return }
        if let t = s.thought, time >= t.due {
            s.thought = nil
            s.ponders = time + 4
            if let new = t.choice {
                if !imagined {
                    let home = [Leg(spot: Int32(s.side), kind: .strike)], n = zip(new.legs, s.corps).filter { !$0.isEmpty && $0 != $1.ahead }.count
                    let what = new.idea != s.idea ? "another plan: \(new.idea?.kind as Any)" : n > 1 ? "stand" : zip(new.legs, s.corps).contains { $0 != $1.ahead && $0 == home } ? "one corps home" : "one corps elsewhere"
                    Command.lock.lock(); Command.tally[what, default: 0] += 1; Command.lock.unlock()
                }
                s.idea = new.idea
                // Whoever is told nothing new goes on as he was.
                for c in s.corps.indices where c < new.legs.count && !new.legs[c].isEmpty && new.legs[c] != s.corps[c].ahead { (s.corps[c].legs, s.corps[c].leg, s.corps[c].sent) = (new.legs[c], 0, false) }
                if let g = officers.first(where: { $0.side == s.side && $0.rank == 0 }) {
                    for k in s.corps where k.strength > 0 { signals.append(Signal(from: g.at, to: officers[k.marshal].at, side: s.side, rank: 0)) }
                }
                schemes[s.side] = scheme(s)
            }
        }
        guard s.thought == nil, time >= s.ponders, officers.contains(where: { $0.side == s.side && $0.rank == 0 && $0.alive }) else { return }
        let (all, now) = belief(s), going = s.corps.map(\.ahead), at = time, side = s.side, idea = s.idea, temper = Temper(houses[side]), (field, lie, atlas, minds) = (field, lie, atlas, staffs.map(\.minds))
        let done = idea.map { beaten[$0.foe] } ?? true
        var dice = Dice(seed &+ UInt32(side) &* 977, UInt32(at * 10))
        let turning = !s.old
        s.thought = Thought(due: at + 3) {
            func fight(_ orders: [[[Leg]]], _ luck: UInt32) -> SIMD4<Float> { Command(field: field, imagined: now, orders: orders, luck: luck, minds: minds, lie: lie, atlas: atlas).outcome(after: 40) }
            return done ? council.anew(side, all, temper, at: at, &dice, fight: fight) : council.again(side, all, going: going, idea: idea, at: at, turning: turning, &dice, fight: fight)
        }
    }

    /// The plan for the eye: for each corps the road it has before it.
    func scheme(_ s: Staff) -> Scheme {
        guard let atlas else { return Scheme(moves: s.corps.map { Scheme.Move(kind: .hold, way: [$0.standard], sets: time, weight: 0) }, made: time) }
        return Scheme(moves: s.corps.map { k in
            let legs = k.ahead, from = k.strength > 0 && time > 0 ? k.at : k.standard
            var square = field.ways.footing(from), way = [from], hour = time
            for l in legs {
                hour = max(hour, l.wait)
                let next = atlas.next[Int(l.spot)]
                while case let q = Int(next[square]), q != square, way.count < 400 { square = q; way.append(field.ways.stand[q]) }
            }
            let kinds = legs.map(\.kind), kind: Scheme.Kind = kinds.contains(.flank) ? .flank : kinds.last == .strike ? .strike : kinds.first ?? .hold
            return Scheme.Move(kind: kind, way: way, sets: hour, weight: k.phantom ? 4 : k.strength)
        }, made: time)
    }

    /// The kind of plan each side began with, for the league to remember.
    package var kinds: [Int?] { staffs.map { $0.idea?.kind.rawValue } }

    /// Words for a side's plan, for the workbench.
    package func intent(_ side: Int) -> String {
        guard let s = staffs.first(where: { $0.side == side }), let i = s.idea, let atlas else { return "every marshal for himself" }
        return i.words(atlas.approaches(of: side, to: i.foe).count) + (sides > 2 ? " (at \(houses[i.foe].name))" : "")
    }
}

extension Command {
    package func doing(_ i: Int) -> String {
        let u = units[i]
        guard let s = staffs.first(where: { $0.side == u.side }), u.corps < s.corps.count else { return "-" }
        let k = s.corps[u.corps]
        guard !k.legs.isEmpty else { return "none" }
        return "\(k.legs[k.leg].kind)\(pours(k) ? " pouring" : k.there ? " there" : " going")"
    }
}
