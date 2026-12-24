import Foundation
import simd

/// What has already been told of, so that nobody says it twice; and what the messages of a battle are numbered by.
struct Heard: Codable {
    /// Numbers for messages, up or down.
    var last = 0
    /// Of each unit, whether it has said that it has met the enemy, is beset, is cut off: a bit each, while it is so.
    var units: [UInt8] = []
    /// Who held each place when it was last looked at, and when it was last spoken of.
    var holders: [Int] = [], places: [Float] = []
    /// When each thing was last said, by side, corps and thing.
    var said: [Int: Float] = [:]
}

/// The last map that riders' ways were found on.
struct Rides { var tick = -1, side = -1, hub = SIMD2<Float>(), far: [Float] = [] }

/// Who tells whom what. An order counts when it comes; a report only tells whoever looks on what whoever sends it has seen.
extension Command {
    /// How word goes from a general to his marshals, and from a marshal to his captains, in each age.
    package static func manner(_ era: Era, small: Bool) -> Dispatch.Manner {
        switch era {
        case .bronze: return .runner
        case .antiquity, .medieval, .powder: return small ? .runner : .rider
        case .greatWar: return small ? .runner : .wire
        case .worldWar: return small ? .runner : .radio
        case .jets, .drones: return .radio
        }
    }
    private func ticks(_ seconds: Float) -> Int { max(Int((seconds * tempo).rounded()), 1) }
    /// Seconds of battle in so many of whoever looks on.
    private func slow(_ seconds: Float) -> Float { seconds * tempo / 30 }
    /// Which of the ways to say something is a side's own: the same thing is always said the same, so that nobody reads it twice as if it were new.
    private func pick(_ side: Int) -> Int { Int(seed % 1000) + side }
    private func staff(_ side: Int) -> Staff { staffs[side] }
    /// What the places of the field are called.
    package var names: [String] { field.places.indices.map { places.name($0).name } }
    func chief(_ side: Int) -> Int? { officers.firstIndex { $0.side == side && $0.rank == 0 && $0.alive } }

    /// A message sets out: numbered, and by a way that keeps to the roads, if a man carries it from one officer to another. Where nobody looks on, nobody writes any.
    @discardableResult func send(_ d: Dispatch) -> Int {
        heard.last += 1
        guard !mute else { return heard.last }
        var d = d
        d.id = heard.last
        d.whom = d.whom ?? officers.indices.first { officers[$0].side == d.side && officers[$0].at == d.to }
        dispatches.append(d)
        return d.id
    }
    /// The same, found its way and its time by itself.
    @discardableResult func send(_ words: String = "", weight: Int = 1, side: Int, rank: Int, up: Bool = false, from: SIMD2<Float>, to: SIMD2<Float>, by manner: Dispatch.Manner? = nil) -> (id: Int, comes: Int) {
        let small = rank == 1 && !up || rank == 2, manner = manner ?? Command.manner(era, small: small), way = small || mute || !(manner.ridden || manner == .wire) ? [] : ride(side, from, to, up: up)
        // On the staff's table a road is somewhat longer than a bird's flight.
        let far = way.isEmpty ? simd_distance(from, to) * (small || !manner.ridden ? 1 : 1.25) : zip(way, way.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }, comes = ticks + ticks(manner.takes(far, small: small))
        return (send(Dispatch(from: from, to: to, side: side, rank: rank, up: up, sent: ticks, comes: comes, manner: manner, words: words, weight: weight, way: way)), comes)
    }

    /// A rider's way: along the roads if there are any, and round whatever he has heard of the enemy. All ways of a side in one tick begin or end with its general, so
    /// they are found on one map.
    private func ride(_ side: Int, _ from: SIMD2<Float>, _ to: SIMD2<Float>, up: Bool) -> [SIMD2<Float>] {
        let ways = field.ways, n = ways.stand.count, hub = up ? to : from
        if rides.tick != ticks || rides.side != side || rides.hub != hub {
            let chart = staff(side).chart
            if rides.far.count != n { rides.far = Array(repeating: 0, count: n) }
            withUnsafeTemporaryAllocation(of: Float.self, capacity: n) { dread in
                for q in 0..<n { dread[q] = roads[q] ? 0 : 0.8 }
                for q in 0..<n where ways.stand[q].x >= 0 { let foes = chart.read(ways.stand[q])[2]; if foes > 0.15 { dread[q] += min(foes, 2) * 6 } }
                rides.far.withUnsafeMutableBufferPointer { router.distances(to: hub, into: $0.baseAddress!, dread: dread.baseAddress!) }
            }
            (rides.tick, rides.side, rides.hub) = (ticks, side, hub)
        }
        var way = [up ? from : to]
        rides.far.withUnsafeBufferPointer { far in
            var s = ways.footing(way[0])
            while far[s] > 0, way.count < 300, case let q = ways.onward(s, far.baseAddress!), q != s { s = q; way.append(ways.stand[s]) }
        }
        way.append(hub)
        guard way.count > 3 else { return [from, to] }
        // A horse does not turn corners on the spot.
        for _ in 0..<5 {
            var last = way[0]
            for i in 1..<(way.count - 1) { let here = way[i]; way[i] = 0.25 * last + 0.5 * here + 0.25 * way[i + 1]; last = here }
        }
        return up ? way : way.reversed()
    }
    /// Which squares of the staff's map have a road through them.
    static func roads(_ field: Field) -> [Bool] {
        var out = [Bool](repeating: false, count: field.ways.stand.count)
        for s in field.strokes where s.kind == .road || s.kind == .bridge || s.kind == .ford {
            let n = max(Int(simd_distance(s.a, s.b) / 8), 1)
            for k in 0...n { out[field.ways.square(simd_mix(s.a, s.b, SIMD2(repeating: Float(k) / Float(n))))] = true }
        }
        return out
    }

    // MARK: Orders

    /// The general tells a marshal what his corps is to do, or how he sees things. It counts when it comes. `side`'s general must be alive.
    func bid(_ s: Staff, _ c: Int, legs: [Leg]? = nil, plan: SIMD8<Float>? = nil, _ word: Word? = nil, weight: Int = 1) {
        guard let g = chief(s.side) else { return }
        // Before the battle he tells them himself.
        guard time > 0 else { if let plan { s.corps[c].plan = plan }; if let legs { (s.corps[c].legs, s.corps[c].leg, s.corps[c].sent) = (legs, 0, false) }; return }
        carry(s, c, Errand(id: 0, comes: 0, legs: legs, plan: plan, words: word?.said(era, pick(s.side)) ?? "", weight: weight), from: officers[g].at)
    }
    private func carry(_ s: Staff, _ c: Int, _ e: Errand, from: SIMD2<Float>) {
        var e = e
        // Where the wire is shot through somebody has to run.
        let d = send(e.words, weight: e.weight, side: s.side, rank: 0, from: from, to: officers[s.corps[c].marshal].at, by: e.tries > 1 && Command.manner(era, small: false) == .wire ? .runner : nil)
        (e.id, e.comes, e.lost) = (d.id, d.comes, false)
        // Whoever is cut off is hard to come by, on the table too, where nobody rides.
        if mute { let k = s.corps[c]; if k.strength > 0, k.units.reduce(Float(0), { $0 + (units[$1].lost ? units[$1].strength : 0) }) > 0.5 * k.strength { e.comes += ticks(8) } }
        s.corps[c].mail.append(e)
    }
    /// What the general believes a corps is doing: what he last told it.
    func bidden(_ k: Corps) -> [Leg] { k.mail.last { $0.legs != nil }?.legs ?? k.ahead }

    /// The riders ride on; whoever comes is heard, whoever meets the enemy is not.
    func deliver(_ s: Staff) {
        if !mute { perils(s) }
        for c in s.corps.indices where !s.corps[c].mail.isEmpty {
            for e in s.corps[c].mail where ticks >= e.comes {
                if e.lost {
                    // He hears nothing back, and after a while he sends another, if it still stands.
                    guard ticks >= e.comes + ticks(4) else { continue }
                    s.corps[c].mail.removeAll { $0.id == e.id }
                    if e.legs != nil, e.tries < 4, !s.corps[c].mail.contains(where: { $0.legs != nil }), s.corps[c].strength > 0, let g = chief(s.side) {
                        var next = e
                        next.tries += 1
                        if e.tries == 1, !e.words.isEmpty { (next.words, next.weight) = ("AGAIN: " + e.words, max(e.weight, 5)) }
                        carry(s, c, next, from: officers[g].at)
                    }
                    continue
                }
                // There must be somebody to tell.
                guard officers[s.corps[c].marshal].alive else { continue }
                s.corps[c].mail.removeAll { $0.id == e.id }
                if let p = e.plan { s.corps[c].plan = p }
                if let legs = e.legs, e.id > s.corps[c].heard {
                    (s.corps[c].legs, s.corps[c].leg, s.corps[c].sent, s.corps[c].heard) = (legs, 0, false, e.id)
                    if !mute { sketch() }
                }
            }
        }
    }
    /// A rider who runs into the enemy is taken, and a wire that shells fall on is cut.
    private func perils(_ s: Staff) {
        for i in dispatches.indices where dispatches[i].side == s.side && dispatches[i].comes > ticks { if let o = dispatches[i].whom, officers[o].alive { dispatches[i].to = officers[o].at } }
        for i in dispatches.indices where dispatches[i].side == s.side && dispatches[i].lost == nil && dispatches[i].comes > ticks && dispatches[i].rank < 2 {
            let d = dispatches[i]
            var gone = false
            if d.manner.ridden, d.rank == 0 || d.up {
                let at = d.place(d.gone(Float(ticks)))
                var foe = false, friend = false
                for j in units.indices {
                    let near = simd_distance_squared(units[j].report.at, at)
                    guard near < 40 * 40, units[j].report.men >= 12, !units[j].phantom else { continue }
                    if units[j].side == s.side { friend = true; break } else if near < 26 * 26, !beaten[units[j].side] { foe = true }
                }
                gone = foe && !friend
            } else if d.manner == .wire {
                guard (ticks &* 31 &+ d.id &* 17) % 29 == 0 else { continue }
                let shelled = units.indices.filter { units[$0].side != s.side && units[$0].arm == .guns && units[$0].report.men >= 3 }.compactMap { units[$0].target.map { units[$0].report.at } } + strikes.filter { $0.side != s.side }.map(\.to)
                gone = shelled.contains { p in stride(from: Float(0.1), through: 0.9, by: 0.1).contains { simd_distance_squared(d.place($0), p) < 34 * 34 } }
            }
            guard gone else { continue }
            dispatches[i].lost = ticks
            for c in s.corps.indices { for k in s.corps[c].mail.indices where s.corps[c].mail[k].id == d.id { s.corps[c].mail[k].lost = true } }
        }
    }

    /// A marshal tells every captain of his corps; for an assault he has it sounded instead, where there is something to sound it with.
    func pass(_ s: Staff, _ c: Int, sounded: Bool = false) {
        guard !mute, officers[s.corps[c].marshal].alive else { return }
        let from = officers[s.corps[c].marshal].at, k = s.corps[c], all = k.units.filter { units[$0].report.men >= 1 }
        guard !all.isEmpty else { return }
        if sounded, Command.manner(era, small: true) != .radio {
            // As far as the farthest of them.
            let far = all.max { simd_distance(units[$0].report.at, from) < simd_distance(units[$1].report.at, from) }!
            send(side: s.side, rank: 1, from: from, to: units[far].report.at, by: .signal)
        } else { for i in all { send(side: s.side, rank: 1, from: from, to: units[i].report.at) } }
    }

    // MARK: What orders say

    /// Which part of the front a spot of the general's map lies in, or the place it is at.
    private func spot(_ s: Staff, _ spot: Int, _ foe: Int) -> Spot {
        guard let atlas else { return whereabouts(s, field.camps[s.side].at, own: true) }
        if let p = places.near(atlas.spots[spot], 95) { return p }
        let ways = atlas.approaches(of: s.side, to: foe)
        if let k = ways.firstIndex(where: { [$0.near, $0.gate, $0.beyond].contains(spot) }) {
            return ways.count == 1 ? Spot("THE MIDDLE", "IN", loose: true) : k == 0 ? Spot("THE LEFT", "ON", loose: true) : k == ways.count - 1 ? Spot("THE RIGHT", "ON", loose: true) : Spot("THE CENTRE", "IN", loose: true)
        }
        return whereabouts(s, atlas.spots[spot], own: true)
    }
    /// Where something is, as one of `s`'s would say it who wants to be understood: his own, or the enemy.
    func whereabouts(_ s: Staff, _ p: SIMD2<Float>, own: Bool = false) -> Spot {
        if let near = places.near(p, 110) { return near }
        for o in 0..<sides where simd_distance(p, seats[o].at) < 150 { return o == s.side ? Spot("OUR CAMP", "BY", loose: true) : Spot("THEIR CAMP", "BY", loose: true) }
        if field.cover[field.index(simd_clamp(p, .zero, SIMD2<Float>(field.size) - 1))] > 0.4 { return Spot("THE WOOD", "IN") }
        let camp = field.camps[s.side], x = simd_dot(p - s.at, SIMD2(-camp.face.y, camp.face.x))
        if lie.prominence[lie.square(p)] > 7 { return Spot("THE HEIGHTS", "ON") }
        let which = x < -170 ? "LEFT" : x > 170 ? "RIGHT" : "CENTRE"
        return Spot((own ? "THE " : "OUR ") + which, which != "CENTRE" ? "ON" : own ? "IN" : "BEFORE", loose: true)
    }
    /// What a corps is told, in words: from the orders themselves, so that it is what will be done. `idea`: if this is the corps the general's whole plan turns on.
    func word(_ s: Staff, _ c: Int, _ legs: [Leg], idea: Idea? = nil) -> Word? {
        guard let atlas, let first = legs.first, let last = legs.last else { return nil }
        let foe = idea?.foe ?? s.idea?.foe ?? (0..<sides).first { $0 != s.side && !beaten[$0] } ?? s.side
        // To his own seat, all the way: the enemy is behind him, or he is to stand by it.
        if Int(last.spot) == s.side {
            let line = simd_distance(s.at, seats[s.side].at)
            return s.known.contains { !units[$0.unit].phantom && simd_distance($0.at, seats[s.side].at) < 0.7 * line } ? .behind : .home
        }
        if legs.contains(where: { $0.kind == .flank }) {
            // His own left is the enemy's right.
            let spots = legs.filter { $0.kind == .flank }.map { Int($0.spot) }, left = atlas.round(true, of: s.side, to: foe).map { w in spots.contains { [w.near, w.gate, w.beyond].contains($0) } } ?? false
            return idea?.kind == .pincers ? .pincers(left: !left) : .round(left: !left)
        }
        let strikes = legs.filter { $0.kind == .strike }, on = strikes.first.map { spot(s, Int($0.spot), foe) }
        switch first.kind {
        case .hold where strikes.isEmpty, .hold where first.kind == last.kind: return .hold(spot(s, Int(first.spot), foe), last: s.strength < 0.72 * s.foes)
        case .hold: return .draw(on!)
        case .reserve: return .wait(spot(s, Int(first.spot), foe))
        case .feint: return .show(spot(s, Int(first.spot), foe))
        case .lure: return .lure(spot(s, Int(first.spot), foe))
        case .strike:
            if legs.count == 1, Int(first.spot) < sides { return .seat }
            if first.wait > time + 1.5 { return .later(on!) }
            if idea?.kind == .storm { return .storm }
            return idea?.kind == .oblique ? .roll(on!) : .strike(on!)
        case .flank: return nil
        }
    }

    /// The general's new orders go out to whoever is told something new. The corps his plan turns on is told what the plan is.
    func proclaim(_ s: Staff, _ new: Choice, was: Idea?) {
        let told = s.corps.indices.filter { $0 < new.legs.count && !new.legs[$0].isEmpty && new.legs[$0] != bidden(s.corps[$0]) }
        guard !told.isEmpty else { return }
        let turned = new.idea != was, around = new.idea?.kind == .hook || new.idea?.kind == .pincers
        func leads(_ c: Int) -> Float { (s.corps[c].phantom ? 0 : 1) * max(s.corps[c].strength, 0.1) * (around && new.legs[c].contains { $0.kind == .flank } ? 10 : new.legs[c].contains { $0.kind == .strike } ? 3 : 1) }
        let head = told.max { leads($0) < leads($1) }!
        // What he has decided, and what the next man is to do about it, are worth reading; the others' orders are more of the same.
        for (n, c) in told.sorted(by: { leads($0) > leads($1) }).enumerated() { bid(s, c, legs: new.legs[c], word(s, c, new.legs[c], idea: turned && c == head ? new.idea : nil), weight: n == 0 ? (turned ? 7 : 5) : n == 1 ? 4 : 2) }
    }

    // MARK: Reports

    /// Whether this may be said again: not within `every` seconds of battle since it last was.
    private func fresh(_ side: Int, _ c: Int, _ thing: Int, every: Float) -> Bool {
        guard since(side, c, thing) >= every else { return false }
        heard.said[key(side, c, thing)] = time
        return true
    }
    private func key(_ side: Int, _ c: Int, _ thing: Int) -> Int { (side * 64 + c + 1) * 64 + thing }
    private func since(_ side: Int, _ c: Int, _ thing: Int) -> Float { heard.said[key(side, c, thing)].map { time - $0 } ?? .infinity }
    /// Somebody of a side sends to his general.
    private func report(_ s: Staff, from: SIMD2<Float>, _ word: Word, weight: Int) {
        guard let g = chief(s.side) else { return }
        send(word.said(era, pick(s.side)), weight: weight, side: s.side, rank: 0, up: true, from: from, to: officers[g].at)
    }

    /// What there is to report of the last half second, by whoever has seen it.
    func tidings(_ s: Staff) {
        guard !mute else { return }
        if heard.units.count != units.count { (heard.units, heard.holders, heard.places) = (Array(repeating: 0, count: units.count), holders, Array(repeating: -100, count: holders.count)) }
        for c in s.corps.indices where !s.corps[c].phantom {
            let k = s.corps[c], marshal = officers[k.marshal]
            guard k.strength > 0.3 else { continue }
            var cut: Float = 0, beset: Float = 0
            for i in k.units where units[i].fights {
                let u = units[i], now: UInt8 = (u.report.engaged > 0.05 ? 1 : 0) | (u.beset > 2 ? 2 : 0) | (u.lost ? 4 : 0)
                if u.lost { cut += u.strength }
                if u.beset > 2 { beset += u.strength }
                // A captain sends to his marshal, without words, when it comes to blows and when things go wrong.
                if now & ~heard.units[i] != 0, marshal.alive { send(side: s.side, rank: 2, up: true, from: u.report.at, to: marshal.at) }
                heard.units[i] = now | (heard.units[i] & 1)
                if u.report.engaged <= 0.05, (time * 2 + Float(i)).truncatingRemainder(dividingBy: 40) < 0.5 { heard.units[i] &= ~1 }
            }
            guard marshal.alive else { continue }
            func tell(_ word: Word, _ thing: Int, _ weight: Int, every: Float) { if fresh(s.side, c, thing, every: every) { report(s, from: marshal.at, word, weight: weight) } }
            if cut > 0.5 * k.strength { tell(.cut, 1, 7, every: 30) }
            else if beset > 0.4 * k.strength { tell(.beset, 2, 5, every: 30) }
            else if k.engaged > 0.08, k.strength < 0.42 * k.whole {
                let waits = s.corps.contains { !$0.legs.isEmpty && !$0.phantom && $0.strength > 0.6 * $0.whole && $0.engaged < 0.02 && ($0.legs[$0.leg].kind == .reserve || $0.legs[$0.leg].kind == .hold) }
                if since(s.side, -1, 3) >= 20, fresh(s.side, c, 3, every: 60), fresh(s.side, -1, 3, every: 20) { report(s, from: marshal.at, waits ? .reserve : .failing(whereabouts(s, k.at, own: true)), weight: 4) }
            } else if k.engaged > 0.06 {
                let there = k.units.filter { units[$0].report.engaged > 0.05 }, at = there.reduce(SIMD2<Float>()) { $0 + units[$1].report.at } / Float(max(there.count, 1))
                let on = whereabouts(s, at, own: true)
                if since(s.side, c, 4) >= 1000, fresh(s.side, -1, 5, every: on.loose ? 40 : 12) { tell(.met(on), 4, 2, every: 1000) }
            }
            // Past the enemy's line, with nobody left between him and their seat.
            if let foe = s.idea?.foe, foe != s.side, !beaten[foe], k.engaged < 0.12, case let far = simd_distance(k.at, seats[foe].at), far < 0.55 * simd_distance(seats[s.side].at, seats[foe].at), far > 160,
               !s.known.contains(where: { units[$0.unit].side == foe && $0.strength > 0.25 && simd_dot($0.at - k.at, seats[foe].at - k.at) > 0 && simd_distance($0.at, k.at) < 0.8 * far }) { tell(.through(whereabouts(s, k.at, own: true)), 5, 6, every: 1000) }
        }
        let own = seats[s.side]
        if own.threat > 0.12, fresh(s.side, -1, 1, every: 25) { report(s, from: own.at, .danger, weight: 8) }
        // What each held before it came to blows is no news.
        if time < 5 { heard.holders = holders }
        for p in holders.indices where holders[p] != heard.holders[p] && time - heard.places[p] > 12 {
            // One of the two tells of it: whoever has won it, if it is what he was after, or else whoever has lost it.
            let at = field.places[p].at, won = holders[p], lost = heard.holders[p]
            guard won >= 0 else { heard.holders[p] = won; continue }
            let sought = staff(won).corps.contains { k in !k.phantom && k.legs.contains { $0.kind == .strike && simd_distance(atlas?.spots[Int($0.spot)] ?? .zero, at) < 130 } }
            guard s.side == (lost < 0 || beaten[lost] || sought ? won : lost) else { continue }
            if let u = nearest(s, at) { report(s, from: units[u].report.at, s.side == won ? .taken(places.name(p)) : .gone(places.name(p)), weight: 5) }
            (heard.holders[p], heard.places[p]) = (won, time)
        }
        sightings(s)
    }
    private func nearest(_ s: Staff, _ p: SIMD2<Float>) -> Int? {
        units.indices.filter { units[$0].side == s.side && units[$0].fights && units[$0].arm != .raiders }.min { simd_distance_squared(units[$0].report.at, p) < simd_distance_squared(units[$1].report.at, p) }
    }
    /// What a side has found that its general will want to know: guns, horse, men where he looks for none, and men who are none.
    private func sightings(_ s: Staff) {
        func seen(_ thing: Int, every: Float, weight: Int, least: Int, _ word: (Spot) -> Word, _ which: (Known) -> Bool) {
            let all = s.known.filter { time - $0.time < 1.5 && which($0) }
            guard all.count >= least, let one = all.max(by: { $0.strength < $1.strength }), let u = nearest(s, one.at) else { return }
            let some = all.filter { simd_distance($0.at, one.at) < 150 }, at = some.reduce(SIMD2<Float>()) { $0 + $1.at } / Float(some.count)
            let first = since(s.side, -1, thing) == .infinity
            guard some.count >= least, fresh(s.side, -1, thing, every: every) else { return }
            report(s, from: units[u].report.at, word(whereabouts(s, at)), weight: first ? max(weight, 4) : weight)
        }
        seen(10, every: 55, weight: 3, least: 3, Word.guns) { units[$0.unit].arm == .guns }
        seen(11, every: 55, weight: 3, least: 4, Word.horse) { units[$0.unit].arm == .horse }
        let camp = field.camps[s.side]
        // Behind his own line.
        seen(12, every: 40, weight: 5, least: 3, Word.many) { units[$0.unit].arm != .raiders && simd_dot($0.at - s.at, camp.face) < -60 }
        if let j = s.sightings.indices.first(where: { s.sightings[$0].empty && units[$0].seen && units[$0].phantom && time - s.sightings[$0].time < 3 }), let u = nearest(s, units[j].report.at), fresh(s.side, -1, 13, every: 1000) {
            report(s, from: units[u].report.at, .shadows(whereabouts(s, s.sightings[j].at)), weight: 6)
        }
    }

    /// An officer has fallen: his own hear of it.
    func mourn(_ o: Int) {
        guard !mute, time > 1 else { return }
        let f = officers[o], s = staff(f.side)
        guard !beaten[f.side] else { return }
        if f.rank > 0 { report(s, from: nearest(s, f.at).map { units[$0].report.at } ?? f.at, .marshal, weight: 6) } else if let c = foremost(s) {
            send(Word.general.said(era, pick(f.side)), weight: 9, side: f.side, rank: 0, from: f.at, to: officers[s.corps[c].marshal].at)
        }
    }
    /// The strongest corps that has a marshal.
    private func foremost(_ s: Staff) -> Int? { s.corps.indices.filter { officers[s.corps[$0].marshal].alive && s.corps[$0].strength > 0.3 }.max { s.corps[$0].strength < s.corps[$1].strength } }
    /// Another has taken over from a general who fell.
    func succeed(_ o: Int) {
        guard !mute, time > 1, officers[o].rank == 0, case let s = staff(officers[o].side), let c = foremost(s) else { return }
        send(Word.command.said(era, pick(s.side)), weight: 7, side: s.side, rank: 0, from: officers[o].at, to: officers[s.corps[c].marshal].at)
    }
    /// What went off without a gun.
    func boast(_ s: Staff) {
        guard !mute else { return }
        for k in strikes where k.side == s.side {
            switch k.kind {
            case .mine: report(s, from: nearest(s, k.to).map { units[$0].report.at } ?? k.to, .sprung(whereabouts(s, k.to)), weight: 3)
            case .magazine where k.size > 20: report(s, from: nearest(s, k.to).map { units[$0].report.at } ?? k.to, .powder, weight: 5)
            case .rocket where fresh(s.side, -1, 14, every: 3): report(s, from: k.from, .rockets(whereabouts(s, k.to)), weight: 2)
            default: break
            }
        }
    }
    /// A side is beaten: whoever is left says so, and the last of all that the field is his.
    func triumph(over side: Int) {
        guard !mute, time > 1, staffed else { return }
        let left = (0..<sides).filter { !beaten[$0] }
        for w in left where w != side {
            guard let g = chief(w), let c = foremost(staff(w)) else { continue }
            send((left.count == 1 ? Word.victory : .broken(houses[side].name.uppercased())).said(era, pick(w)), weight: 10, side: w, rank: 0, from: officers[g].at, to: officers[staff(w).corps[c].marshal].at)
        }
    }
}
