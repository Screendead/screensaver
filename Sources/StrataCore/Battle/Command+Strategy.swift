import Foundation
import simd

/// How much the generals think. None: every marshal goes where his own judgement sends him. Rash: a plan by temper alone, and no second thoughts. Quick: such a
/// plan, but he watches what comes of it. Full: a council of war first, and then the same.
package enum Wit: Int, Codable { case none, rash, quick, full }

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
    var ready: Bool { made.wait(timeout: .now()) == .success }
}

/// From a general's plan to where each corps goes, and what he makes of the war as it goes on.
extension Command {
    private func counter(_ side: Int, _ c: Int, at: SIMD2<Float>, strength: Float, horse: Bool, show: Bool) -> Counter {
        Counter(side: side, corps: c, at: at, square: field.ways.footing(at), strength: strength, horse: horse, show: show)
    }
    /// The armies as they stand in their camps before anyone has a plan, for all generals to think about.
    func parade() -> [Counter] {
        staffs.flatMap { s -> [Counter] in
            let camp = field.camps[s.side], right = SIMD2(-camp.face.y, camp.face.x), foot = s.corps.indices.filter { !s.corps[$0].horse && !s.corps[$0].phantom }, wings = s.corps.indices.filter { s.corps[$0].horse }
            return s.corps.indices.compactMap { c in
                let k = s.corps[c]
                guard !k.units.isEmpty else { return nil }
                let x: Float = k.phantom ? 0 : k.horse ? (wings.count < 2 ? 0 : wings.first == c ? -0.44 : 0.44) : (Float(foot.firstIndex(of: c)!) + 0.5) / Float(foot.count) - 0.5
                return counter(s.side, c, at: camp.at + right * x * camp.width, strength: k.units.reduce(Float(0)) { $0 + Float(units[$1].men) * units[$1].drill.worth / 500 }, horse: k.horse, show: k.phantom)
            }
        }
    }

    /// The generals make their plans, and each corps gets its orders.
    func plan(_ wits: [Wit], men: Int) {
        guard let counsel = counsel(wits, men: men) else { return }
        let verdict = counsel(&dice)
        for (s, all) in verdict.weighed.enumerated() { chances[s] = all.first { $0.idea == verdict.choices[s].idea }?.odds }
        adopt(verdict.choices, wits)
    }
    /// What each side's council of war comes to: a plan by temper alone, or the best of all that were tried on the table. It reads nothing that the battle
    /// changes, so it may sit on another thread while the battle goes on.
    func counsel(_ wits: [Wit], men: Int) -> ((inout Dice) -> (choices: [Choice], weighed: [[Weighed]]))? {
        guard let council else { return nil }
        let all = parade(), tempers = houses.map(Temper.init), (field, houses, minds, lie, atlas) = (field, houses, staffs.map(\.minds), lie, atlas)
        echelon(all)
        return { dice in
            let whims = council.whims(all, tempers, &dice)
            guard wits.contains(.full) else { return (whims, []) }
            let (taken, weighed) = council.openings(all, tempers, &dice) { orders, luck in
                let c = Command(field: field, houses: houses, minds: minds, men: men, seed: luck, units: nil, lie: lie, router: Router(field.ways), wits: houses.map { _ in .none }, atlas: atlas, orders: orders)
                return (c.outcome(after: 60), c.staffs.map { $0.corps.map { SIMD3($0.at.x, $0.at.y, $0.strength / max($0.whole, 0.1)) } })
            }
            return (zip(wits, zip(whims, taken)).map { $0 == .full ? $1.1 : $1.0 }, weighed.enumerated().map { wits[$0] == .full ? $1 : [] })
        }
    }
    func adopt(_ choices: [Choice], _ wits: [Wit], _ whose: [Staff]? = nil) {
        for (s, choice) in zip(whose ?? staffs, choices) where wits[s.side] != .none {
            take(s, choice)
            if wits[s.side] != .rash { s.ponders = 5 + 5 * Float(s.side) / Float(sides) }
        }
    }
    private func take(_ s: Staff, _ choice: Choice) {
        s.idea = choice.idea
        skies?.heed(s.side, choice.legs)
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
        if screens(s, c) { direct(s, c); return }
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
            if leg.kind == .flank { stealthily(s, to: spot, into: s.far[c], mounted: mortal && k.horse) } else { s.far[c].update(from: atlas!.far[Int(leg.spot)], count: field.ways.stand.count) }
            pass(s, c, sounded: leg.kind == .strike)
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
    /// `mounted`: for whoever rides or drives, to whom a wood is no way.
    func stealthily(_ s: Staff, to at: SIMD2<Float>, into far: UnsafeMutablePointer<Float>, mounted: Bool = false) {
        let n = field.ways.stand.count
        withUnsafeTemporaryAllocation(of: Float.self, capacity: n) { dread in
            // Where there are more armies than two, nobody's way to one of them leads over another's ground.
            // And nobody steals round along the edge of the field.
            let brim = SIMD2<Float>(field.size) / 10
            let others = mortal && sides > 2 ? s.idea.map { i in (0..<sides).filter { $0 != s.side && $0 != i.foe }.map { field.camps[$0] } } ?? [] : []
            for q in 0..<n {
                let p = SIMD2(Float(q % lie.squares.x) + 0.5, Float(q / lie.squares.x) + 0.5) * Float(Field.square), v = s.chart.read(p)
                dread[q] = others.contains { $0.off(p) < 220 } || mortal && (any(p .< brim) || any(p .> SIMD2<Float>(field.size) - brim)) ? 4 : min(1.2 * v[3] / 4 + 1.5 * v[2], 4) * (1 - (mounted ? 0 : 0.6) * lie.cover[q]) + (mounted ? 1.5 * lie.cover[q] : 0)
            }
            router.distances(to: at, into: far, dread: dread.baseAddress!)
        }
    }

    /// Sends a corps to a place, to draw up there facing one way. `wary`: by a way where the enemy does not see it, if there is one.
    func march(_ s: Staff, _ c: Int, to at: SIMD2<Float>, face: SIMD2<Float>, most: Float = .infinity, reach: Float, wary: Bool = false) {
        let wide = footprint(s, c, most: most).x, f = front(s, c, at, face, wide, reach: reach)
        (s.corps[c].objective, s.corps[c].face, s.corps[c].wide, s.corps[c].there, s.corps[c].wary) = (at, face, wide, false, wary)
        if wary { stealthily(s, to: at, into: s.far[c], mounted: mortal && s.corps[c].horse) } else { router.distances(to: at, into: s.far[c]) }
        // How far back it can stand there before it comes to the edge of the field.
        var room: Float = 0
        while case let p = at - face * room, p.x > 14, p.y > 14, p.x < Float(field.size.x) - 14, p.y < Float(field.size.y) - 14 { room += 10 }
        arrange(s, c, on: f, room: room)
        sort(s, c)
        pass(s, c)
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
                    let g = s.sightings[j], seen = g.time > -999, was = units[j], full = Float(was.men) * was.drill.worth / 500, now = g.empty ? 0 : seen ? g.strength : full
                    k.units[j].report = Report(men: now * 500 / was.drill.worth, at: seen ? g.at : was.report.at)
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
        // Nobody waits for a thought before it is due, only to be told of it early.
        if let t = s.thought, !mute, telling.awaits[s.side] != t.due, time >= t.due || time >= t.due - Telling.ahead * tempo / 30 && (t.ready || patient) { foretell(s, t) }
        if let t = s.thought, time >= t.due {
            s.thought = nil
            s.ponders = time + 4
            if let new = t.choice, heeds(s, new) {
                if zip(new.legs, s.corps).filter({ !$0.isEmpty && $0 != bidden($1) }).count > 1 { s.turned = time }
                // Whoever is told nothing new goes on as he was.
                proclaim(s, new)
                s.idea = new.idea
                skies?.heed(s.side, new.legs)
                schemes[s.side].made = time
                sketch()
            }
        }
        guard s.thought == nil, time >= s.ponders, officers.contains(where: { $0.side == s.side && $0.rank == 0 && $0.alive }) else { return }
        let (all, now) = belief(s), going = s.corps.map(bidden) + (skies.map { [[Leg]](repeating: [], count: Skies.row - s.corps.count) + [$0.s.orders[s.side]] } ?? []), at = time, side = s.side, idea = s.idea, temper = Temper(houses[side]), (field, lie, atlas, minds) = (field, lie, atlas, staffs.map(\.minds))
        // Whoever has another enemy on his hands than the one his plan is against makes a new plan, against that one.
        let locked = mortal && fortunes[side].lockedFor >= 4 ? fortunes[side].locked : nil
        let done = idea.map { beaten[$0.foe] } ?? true, barred = mortal ? fortunes[side].failed : []
        var dice = Dice(seed &+ UInt32(side) &* 977, UInt32(at * 10))
        let turning = at > s.turned + 25
        s.thought = Thought(due: at + 3) {
            func fight(_ orders: [[[Leg]]], _ luck: UInt32) -> SIMD4<Float> { Command(field: field, imagined: now, of: side, orders: orders, luck: luck, minds: minds, lie: lie, atlas: atlas).outcome(after: 40) }
            if let locked, var turn = council.anew(side, all, temper, at: at, only: locked, &dice, fight: fight) { turn.why = .turn; return turn }
            return done ? council.anew(side, all, temper, at: at, &dice, fight: fight) : council.again(side, all, going: going, idea: idea, at: at, turning: turning, barred: barred, &dice, fight: fight)
        }
    }

    private func told(_ s: Staff, _ new: Choice) -> [Fortune.Told] { s.corps.indices.filter { $0 < new.legs.count && !new.legs[$0].isEmpty && new.legs[$0] != bidden(s.corps[$0]) }.map { Fortune.Told($0, new.legs[$0]) } }
    /// The same, only asked: nobody is told why he thinks again if nothing will come of it.
    func heeded(_ s: Staff, _ new: Choice) -> Bool { !mortal || fortunes[s.side].spent == nil && fortunes[s.side].pursues == nil && told(s, new).contains { !fortunes[s.side].told.contains($0) } }
    /// Whether a general's second thoughts are worth giving out: not if they tell every corps what it has been told before, for that did not come off. A plan he
    /// turns away from he does not come back to.
    private func heeds(_ s: Staff, _ new: Choice) -> Bool {
        guard mortal else { return true }
        guard heeded(s, new) else { return false }
        fortunes[s.side].told += told(s, new)
        if let old = s.idea, new.idea != old { fortunes[s.side].failed.append(old) }
        return true
    }

    /// The kind of plan each side began with, for the league to remember.
    package var kinds: [Int?] { staffs.map { $0.idea?.kind.rawValue } }

    /// Words for a side's plan, for the workbench.
    package func intent(_ side: Int) -> String {
        if let b = besieging { return side == 0 ? words(b.storm) : words(b.stand) }
        guard let s = staffs.first(where: { $0.side == side }), let i = s.idea, let atlas else { return "every marshal for himself" }
        return i.words(atlas.approaches(of: side, to: i.foe).count) + (sides > 2 ? " (at \(houses[i.foe].name))" : "")
    }
}
