import Foundation
import simd

/// What has already been told of, so that nobody says it twice; and what the messages of a battle are numbered by.
struct Heard: Codable {
    /// Numbers for messages, up or down.
    var last = 0
    /// Of each unit, whether it has said that it has met the enemy, is beset, is cut off: a bit each, while it is so. Of each marshal the same of his corps, and that it fails.
    var units: [UInt8] = [], corps: [UInt8] = []
    /// Who held each place when it was last looked at, and when it was last spoken of.
    var holders: [Int] = [], places: [Float] = []
    /// Of the building that is being taken: the how manyth it is, what has been told of it, a bit each, and how many rooms they have had at most.
    var house = 0, told = 0, rooms = 0
    /// When each thing was last said, by side and thing.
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
    @discardableResult func send(side: Int, rank: Int, up: Bool = false, from: SIMD2<Float>, to: SIMD2<Float>, by manner: Dispatch.Manner? = nil) -> (id: Int, comes: Int) {
        let small = rank == 1 && !up || rank == 2, manner = manner ?? Command.manner(era, small: small), way = small || mute || !(manner.ridden || manner == .wire) ? [] : ride(side, from, to, up: up)
        // On the staff's table a road is somewhat longer than a bird's flight.
        let far = way.isEmpty ? simd_distance(from, to) * (small || !manner.ridden ? 1 : 1.25) : zip(way, way.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }, comes = ticks + ticks(manner.takes(far, small: small))
        return (send(Dispatch(from: from, to: to, side: side, rank: rank, up: up, sent: ticks, comes: comes, manner: manner, way: way)), comes)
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
    func bid(_ s: Staff, _ c: Int, legs: [Leg]? = nil, plan: SIMD8<Float>? = nil) {
        guard let g = chief(s.side) else { return }
        // Before the battle he tells them himself.
        guard time > 0 else { if let plan { s.corps[c].plan = plan }; if let legs { (s.corps[c].legs, s.corps[c].leg, s.corps[c].sent) = (legs, 0, false) }; return }
        carry(s, c, Errand(id: 0, comes: 0, legs: legs, plan: plan), from: officers[g].at)
    }
    private func carry(_ s: Staff, _ c: Int, _ e: Errand, from: SIMD2<Float>) {
        var e = e
        // Where the wire is shot through somebody has to run.
        let d = send(side: s.side, rank: 0, from: from, to: officers[s.corps[c].marshal].at, by: e.tries > 1 && Command.manner(era, small: false) == .wire ? .runner : nil)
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
                        carry(s, c, next, from: officers[g].at)
                        if !mute { unheard(s, c) }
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

    // MARK: Places

    /// Where something is, as whoever looks on sees it: at a place that has a name, or by it, or in that part of the field. North is up. Trenches have only their parts.
    func whereabouts(_ p: SIMD2<Float>) -> Spot { dugIn ? part(p) : places.near(p, 110).flatMap { $0.dull ? nil : $0 } ?? places.near(p, 200, plain: false)?.by ?? part(p) }
    func part(_ p: SIMD2<Float>) -> Spot {
        let size = SIMD2<Float>(field.size), x = p / size - 0.5
        guard max(abs(x.x) * size.x / size.y, abs(x.y)) > 0.14 else { return Spot("the middle", "in", loose: true) }
        // Between two armies who face each other across the picture, what tells one place from another is how far up it is.
        let d = field.camps[min(1, sides - 1)].at - field.camps[0].at, wide = sides == 2 ? abs(d.x) < abs(d.y) : abs(x.x) * size.x > abs(x.y) * size.y
        if sides == 2, abs(wide ? x.x : x.y) < 0.12 { return Spot("the middle", "in", loose: true) }
        return Spot(wide ? (x.x < 0 ? "the west" : "the east") : x.y < 0 ? "the north" : "the south", "in", loose: true)
    }

    /// The general's new orders go out to whoever is told something new.
    func proclaim(_ s: Staff, _ new: Choice) {
        let told = s.corps.indices.filter { $0 < new.legs.count && !new.legs[$0].isEmpty && new.legs[$0] != bidden(s.corps[$0]) }.sorted { leads(s, new, $0) > leads(s, new, $1) }
        for c in told { bid(s, c, legs: new.legs[c]) }
        if !mute, let c = told.first { answer(s, new, c) }
    }
    /// How much a plan turns on what a corps is told.
    private func leads(_ s: Staff, _ new: Choice, _ c: Int) -> Float {
        let around = new.idea?.kind == .hook || new.idea?.kind == .pincers
        return (s.corps[c].phantom ? 0 : 1) * max(s.corps[c].strength, 0.1) * (around && new.legs[c].contains { $0.kind == .flank } ? 10 : new.legs[c].contains { $0.kind == .strike } ? 3 : 1)
    }
}
