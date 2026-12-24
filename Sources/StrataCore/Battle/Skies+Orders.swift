import Foundation
import simd

/// What a general has in the air, and how he spends it: so many sorties of each kind, not all at once.
extension Skies {
    /// `first` and `every` in seconds of the battle.
    struct Sortie { var craft: Craft, many: Int, first: Float, every: Float, times: Int }
    static func book(_ e: Era) -> [Flight.Errand: Sortie] {
        switch e {
        case .greatWar:
            return [.watch: Sortie(craft: .balloon, many: 1, first: 0, every: 14, times: 6), .cover: Sortie(craft: .biplane, many: 2, first: 4, every: 10, times: 20),
                    .spot: Sortie(craft: .biplane, many: 1, first: 2, every: 17, times: 12), .strafe: Sortie(craft: .biplane, many: 2, first: 11, every: 14, times: 14)]
        case .worldWar:
            return [.cover: Sortie(craft: .fighter, many: 4, first: 3, every: 12, times: 17), .dive: Sortie(craft: .diveBomber, many: 5, first: 9, every: 27, times: 7),
                    .carpet: Sortie(craft: .heavyBomber, many: 24, first: 16, every: 75, times: 2), .strafe: Sortie(craft: .fighter, many: 2, first: 24, every: 31, times: 6),
                    .drop: Sortie(craft: .transport, many: 3, first: 12, every: 60, times: 2)]
        case .jets:
            return [.cover: Sortie(craft: .jet, many: 2, first: 4, every: 12, times: 18), .raid: Sortie(craft: .strikeJet, many: 2, first: 7, every: 8, times: 26),
                    .hunt: Sortie(craft: .gunship, many: 3, first: 5, every: 13, times: 16), .lift: Sortie(craft: .liftHelicopter, many: 2, first: 12, every: 40, times: 2),
                    .carpet: Sortie(craft: .strategicBomber, many: 1, first: 34, every: 90, times: 2)]
        case .drones:
            return [.spy: Sortie(craft: .spyDrone, many: 1, first: 0, every: 6, times: 18), .swarm: Sortie(craft: .quadcopter, many: 9, first: 5, every: 3.2, times: 90),
                    .loiter: Sortie(craft: .loiterer, many: 3, first: 9, every: 11, times: 22), .guards: Sortie(craft: .quadcopter, many: 4, first: 3, every: 9, times: 26),
                    .lob: Sortie(craft: .strikeJet, many: 2, first: 20, every: 45, times: 4)]
        default: return [:]
        }
    }
    /// How many of a kind of flight a side keeps up at once.
    private static func most(_ e: Flight.Errand) -> Int { switch e { case .watch, .spy, .cover, .hunt, .raid, .loiter, .guards: return 2; case .swarm: return 5; default: return 1 } }
    /// What shoots at them from the ground, for each side.
    static func shield(_ e: Era) -> [Shield.Kind] {
        switch e {
        case .greatWar: return [.archie, .archie, .archie]
        case .worldWar: return Array(repeating: .archie, count: 7)
        case .jets: return [.missiles, .archie, .missiles, .archie, .missiles]
        case .drones: return [.jammer, .archie, .jammer, .missiles, .archie, .jammer]
        default: return []
        }
    }

    /// Where the enemy is thickest about a place, clear of one's own, as far as that side knows; his guns, if `guns` and there are any.
    func thick(_ c: Command, _ side: Int, near p: SIMD2<Float>, within r: Float, guns: Bool) -> SIMD2<Float>? {
        guard let st = c.staffs.first(where: { $0.side == side }) else { return nil }
        var best: Float = 0.25, to: SIMD2<Float>?
        for j in c.units.indices where c.units[j].side != side && c.units[j].report.men >= 1 {
            let g = st.sightings[j]
            guard g.strength > 0, c.time - g.time < 14, simd_distance_squared(g.at, p) < r * r else { continue }
            let m = st.chart.read(g.at), v = m[2] - 1.7 * m[0] + (guns && c.units[j].arm == .guns ? 1.2 : 0)
            if v > best { (best, to) = (v, g.at) }
        }
        return to
    }

    /// What a side's flyers see: where from, how far, and how well through leaves.
    func eyes(_ side: Int) -> [(at: SIMD2<Float>, sight: Float, close: Float)] {
        s.flyers.compactMap { f in
            guard f.side == side, f.flies else { return nil }
            switch f.craft {
            case .balloon: return f.now.lift > 60 ? (f.now.at, 400, 70) : nil
            case .biplane: return (f.now.at, 250, 60)
            case .fighter, .diveBomber: return (f.now.at, 150, 0)
            case .spyDrone: return (f.now.at, 380, 230)
            case .quadcopter: return (f.now.at, 110, 70)
            case .loiterer: return (f.now.at, 190, 110)
            case .gunship: return (f.now.at, f.now.lift > 32 ? 300 : 90, 80)
            default: return nil
            }
        }
    }

    /// Every second and a half the general's airman looks at what he has, what the plan wants, and who is calling.
    func command(_ c: Command, _ side: Int) {
        guard let st = c.staffs.first(where: { $0.side == side }) else { return }
        listen(c, st)
        let book = Skies.book(c.era), blow = blow(c, side)
        for e in Flight.Errand.allCases {
            guard let b = book[e], s.left[side][e.rawValue] > 0, c.time >= s.due[side][e.rawValue], s.flights.reduce(0, { $0 + ($1.side == side && $1.errand == e ? 1 : 0) }) < Skies.most(e) else { continue }
            answered = nil
            guard send(c, st, e, b, blow) else { s.due[side][e.rawValue] = c.time + 3; continue }
            if let k = answered { promise(c, st, k, b.craft) }
            s.left[side][e.rawValue] -= 1
            s.due[side][e.rawValue] = c.time + b.every * s.dice.uniform(0.8, 1.2)
        }
    }
    /// Where the plan means to break through, and when; and what the general wants first: the ground there beaten, their guns, or help for whoever calls.
    func blow(_ c: Command, _ side: Int) -> (at: SIMD2<Float>, hour: Float, first: Want) {
        guard let leg = s.orders[side].first, let atlas = c.atlas, Int(leg.spot) < atlas.spots.count else {
            let st = c.staffs.first { $0.side == side }
            return (st.map { ($0.at + $0.foesAt * 2) / 3 } ?? SIMD2<Float>(c.field.size) / 2, 0, .breach)
        }
        return (atlas.spots[Int(leg.spot)], leg.wait, Want(leg.kind))
    }
    enum Want: Int, CaseIterable, Codable {
        case breach, guns, calls
        init(_ k: Scheme.Kind) { self = k == .flank ? .guns : k == .hold ? .calls : .breach }
        var kind: Scheme.Kind { switch self { case .breach: return .strike; case .guns: return .flank; case .calls: return .hold } }
        var words: String { switch self { case .breach: return "the air on the breach"; case .guns: return "the air on their guns"; case .calls: return "the air for whoever calls" } }
    }

    /// Marshals who have the worst of it ask for help, and get it when it comes.
    private func listen(_ c: Command, _ st: Staff) {
        s.calls[st.side].removeAll { c.time - $0.heard > 16 }
        for k in st.corps.indices where st.corps[k].engaged > 0.06 && (st.corps[k].nerve < 0.86 || st.corps[k].strength < 0.6 * st.corps[k].whole) && !s.calls[st.side].contains(where: { $0.corps == k }) {
            guard s.calls[st.side].count < 3, s.dice.uniform() < 0.35, let to = thick(c, st.side, near: st.corps[k].at + st.corps[k].face * 60, within: 230, guns: false) else { continue }
            let late = s.dice.uniform(2.5, 7)
            s.calls[st.side].append(Call(at: to, corps: k, heard: c.time + late))
            // He asks without words on the map; what is said there is the answer, if there is one (promise).
            if let g = c.chief(st.side) { c.send(side: st.side, rank: 0, up: true, from: c.officers[st.corps[k].marshal].at, to: c.officers[g].at) }
        }
    }
    private func call(_ c: Command, _ side: Int) -> Call? {
        guard let k = s.calls[side].firstIndex(where: { c.time >= $0.heard }) else { return nil }
        return s.calls[side].remove(at: k)
    }
    /// The general tells the marshal who called what is on its way to him, and against whom: seldom, and only when it has been sent.
    private func promise(_ c: Command, _ st: Staff, _ call: Call, _ craft: Craft) {
        guard c.time > s.told[st.side] + 40, call.corps < st.corps.count, let g = c.chief(st.side), c.officers[st.corps[call.corps].marshal].alive else { return }
        // Whoever stands thickest where he asked for it is the reason.
        var tanks: Float = 0, guns: Float = 0, foot: Float = 0
        for u in c.units where u.side != st.side && u.fights && simd_distance_squared(u.report.at, call.at) < 110 * 110 { if u.drill.armour > 1.5 { tanks += u.strength } else if u.arm == .guns { guns += u.strength } else { foot += u.strength } }
        guard max(tanks, guns, foot) > 0 else { return }
        let who = tanks >= max(guns, foot) ? "TANKS" : guns >= foot ? "GUNS" : "INFANTRY"
        let what = switch craft { case .biplane: "AEROPLANES"; case .diveBomber: "DIVE BOMBERS"; case .fighter: "FIGHTERS"; case .gunship: "GUNSHIPS"; case .quadcopter: "DRONES"; default: "JETS" }
        s.told[st.side] = c.time
        c.send("\(what) COMING FOR THE \(who) ON YOUR FRONT", weight: 2, side: st.side, rank: 0, from: c.officers[g].at, to: c.officers[st.corps[call.corps].marshal].at)
    }

    /// What to go for on the ground: whoever calls first, if that is what they are for; the sector of the blow; anything at all.
    private func target(_ c: Command, _ st: Staff, _ guns: Bool, _ blow: (at: SIMD2<Float>, hour: Float, first: Want)) -> SIMD2<Float>? {
        if blow.first == .calls || s.dice.uniform() < 0.4, let k = call(c, st.side) { answered = k; return k.at }
        if blow.first == .guns || blow.first == .breach && guns && s.dice.uniform() < 0.4, let at = thick(c, st.side, near: st.foesAt, within: 700, guns: true) { return at }
        return thick(c, st.side, near: blow.at, within: 330, guns: guns) ?? thick(c, st.side, near: (st.at + st.foesAt * 2) / 3, within: 800, guns: guns)
    }

    /// One sortie, if there is anything for it.
    private func send(_ c: Command, _ st: Staff, _ e: Flight.Errand, _ b: Sortie, _ blow: (at: SIMD2<Float>, hour: Float, first: Want)) -> Bool {
        let side = st.side, home = base(c, side), camp = c.field.camps[side], own = st.at, foe = st.foesAt, to = Skies.unit(foe - own, or: camp.face)
        func target(_ guns: Bool) -> SIMD2<Float>? { self.target(c, st, guns, blow) }
        switch e {
        case .watch:
            let n = s.flights.filter { $0.side == side && $0.errand == .watch }
            let x: Float = n.isEmpty ? (s.dice.uniform() < 0.5 ? -1 : 1) : n[0].stage == 1 ? -1 : 1
            var at = camp.at + camp.along * x * camp.width * 0.27 - camp.face * 60
            at = c.field.ways.stand[c.field.ways.footing(inside(c, at, 60))]
            launch(c, side, e, b.craft, 1, mark: at, from: at, way: camp.face, post: at, lift: 2)
            s.flights[s.flights.count - 1].stage = x > 0 ? 1 : 0
            s.flyers[s.flyers.count - 1].now.at = at
        case .cover:
            // Over the troops that are to break through, or over the thick of it.
            launch(c, side, e, b.craft, b.many, mark: inside(c, simd_mix(own, blow.at, SIMD2(repeating: 0.7)) + SIMD2(s.dice.normal(), s.dice.normal()) * 60, 120))
        case .spot, .spy:
            guard let at = thick(c, side, near: foe, within: 1200, guns: true) ?? Optional(foe) else { return false }
            launch(c, side, e, b.craft, b.many, mark: inside(c, e == .spy ? at - to * 110 + Skies.right(to) * (s.flights.contains { $0.side == side && $0.errand == .spy && simd_dot($0.mark - at, Skies.right(to)) > 0 } ? -230 : 230) : at, 90))
        case .strafe:
            guard let at = target(false) else { return false }
            // Along their line, not across it.
            launch(c, side, e, b.craft, b.many, mark: at, way: Skies.right(to) * (s.dice.uniform() < 0.5 ? -1 : 1))
        case .dive:
            guard let at = target(true) else { return false }
            launch(c, side, e, b.craft, b.many, mark: at)
        case .raid:
            guard let at = target(true) else { return false }
            launch(c, side, e, b.craft, b.many, mark: at)
        case .carpet:
            // Before the blow falls, and where; and not on whoever is to strike it.
            guard c.time > blow.hour - 8, let at = thick(c, side, near: blow.at + to * 70, within: 380, guns: false) else { return false }
            launch(c, side, e, b.craft, b.many, mark: at + to * 60, way: Skies.unit(at - home))
        case .hunt:
            guard let at = target(false) else { return false }
            launch(c, side, e, b.craft, b.many, mark: at, post: mask(c, at, own))
        case .loiter:
            guard let at = thick(c, side, near: foe, within: 900, guns: true) else { return false }
            launch(c, side, e, b.craft, b.many, mark: inside(c, at - to * 60, 60))
        case .swarm:
            guard let at = target(false) else { return false }
            // They go up from behind their own front, by hand.
            let near = c.units.indices.filter { c.units[$0].side == side && c.units[$0].report.men >= 1 && !c.units[$0].phantom && simd_distance(c.units[$0].report.at, at) > 170 }.min { simd_distance_squared(c.units[$0].report.at, at) < simd_distance_squared(c.units[$1].report.at, at) }
            launch(c, side, e, b.craft, b.many, mark: at, from: near.map { c.units[$0].report.at } ?? own, lift: 0)
        case .guards:
            let mine = s.batteries.filter { $0.side == side && $0.alive }
            guard !mine.isEmpty, case let at = mine[s.dice.below(mine.count)].at else { return false }
            launch(c, side, e, b.craft, b.many, mark: at, from: at, lift: 0)
        case .lob:
            guard let at = target(false) else { return false }
            launch(c, side, e, b.craft, b.many, mark: at, post: inside(c, home + (at - home) * 0.3, 40))
        case .drop, .lift:
            guard let u = c.units.indices.first(where: { c.units[$0].side == side && c.units[$0].aboard && !taken($0) }), let at = landing(c, st, e == .lift) else { return false }
            launch(c, side, e, b.craft, b.many, mark: at)
            s.flights[s.flights.count - 1].cargo = u
        }
        return true
    }
    private func taken(_ u: Int) -> Bool { s.flights.contains { $0.cargo == u } || s.landings.contains { $0.unit == u } }

    /// Where a gunship can hang and not be seen: a rifle shot from its prey, behind a rise or trees, near its own.
    private func mask(_ c: Command, _ at: SIMD2<Float>, _ own: SIMD2<Float>) -> SIMD2<Float> {
        let back = Skies.unit(own - at)
        var best = -Float.infinity, post = at + back * 300
        for a in -4...4 { for r in [250, 310, 370] as [Float] {
            let x = Float(a) * 0.26, p = at + SIMD2(back.x * cos(x) - back.y * sin(x), back.x * sin(x) + back.y * cos(x)) * r
            guard !out(c, p, by: -20) else { continue }
            let ridge = (1...4).map { c.field.height(at: simd_mix(p, at, SIMD2(repeating: Float($0) * 0.12))) }.max()! - c.field.height(at: p)
            let v = min(ridge, 25) / 10 + 1.5 * c.lie.cover[c.lie.square(simd_mix(p, at, SIMD2(repeating: 0.1)))] - abs(x) * 0.5
            if v > best { (best, post) = (v, p) }
        } }
        return post
    }
}

// Those who come by air.
extension Skies {
    /// Saboteurs come so, in the ages that can: they wait behind their own seat, aboard.
    func embark(_ c: Command) {
        guard Skies.book(c.era)[.drop] != nil || Skies.book(c.era)[.lift] != nil else { return }
        for k in 0..<c.sides { for i in c.units.indices.filter({ c.units[$0].side == k && c.units[$0].arm == .raiders }).prefix(2) {
            c.units[i].aboard = true
        } }
        wait(c)
        for i in c.units.indices where c.units[i].aboard { c.units[i].report.at = c.units[i].at }
    }
    /// Whoever is aboard and not yet let out stays there, whatever others are told.
    private func wait(_ c: Command) {
        for i in c.units.indices where c.units[i].aboard && !s.landings.contains(where: { $0.unit == i }) { (c.units[i].at, c.units[i].way) = (inside(c, base(c, c.units[i].side), 12), []) }
    }
    /// Firm ground behind the enemy's line, or round his flank, with nobody near who is known of.
    private func landing(_ c: Command, _ st: Staff, _ flank: Bool) -> SIMD2<Float>? {
        guard let foe = c.staffs.filter({ $0.side != st.side && !c.beaten[$0.side] }).min(by: { simd_distance($0.at, st.at) < simd_distance($1.at, st.at) }) else { return nil }
        let to = Skies.unit(st.foesAt - st.at), across = Skies.right(to), seat = c.seats[foe.side].at
        var best = -Float.infinity, spot: SIMD2<Float>?
        for x in -5...5 { for y in 0...3 {
            let p = inside(c, simd_mix(st.foesAt, seat, SIMD2(repeating: flank ? 0 : 0.3 * Float(y))) + across * Float(x) * 85 + to * (flank ? Float(y) * 40 - 20 : 0), 60), q = c.field.ways.stand[c.field.ways.footing(p)]
            guard simd_distance(p, q) < 40 else { continue }
            let near = c.units.reduce(Float.infinity) { $1.side != st.side && $1.heads >= 3 && $1.fights && $1.seenBy & (1 << UInt8(st.side)) != 0 ? min($0, simd_distance($1.report.at, q)) : $0 }
            let v = min(near, 190) / 100 - c.lie.cover[c.lie.square(q)] - simd_distance(q, st.foesAt) / 900
            if near > 85, v > best { (best, spot) = (v, q) }
        } }
        return spot
    }
    /// Transports let their men out over the place in a long string.
    func lower(_ c: Command, _ f: inout Flyer, _ g: inout Flight) {
        let along = simd_dot(f.now.at - g.mark, g.way)
        if g.stage == 0, along > -190 || f.health < 0.5, let u = g.cargo {
            g.stage = 1
            c.units[u].at = g.mark
            s.landings.append(Landing(unit: u, tick: s.ticks + 88))
        }
        if g.stage == 1, let u = g.cargo, along < 190, s.ticks % 2 == f.seat % 2, c.victor == nil, f.rounds > -max(c.units[u].men, 18) / 3 {
            f.rounds -= 1
            let last = 88 + s.dice.below(20), spread = c.units[u].extent
            s.drops.append(Drop(kind: .chute, from: f.now.at, to: inside(c, g.mark + SIMD2(s.dice.normal(), s.dice.normal()) * max(spread.y, 26) * 0.7), lift: f.now.lift, born: s.ticks, lands: s.ticks + last, size: 0, side: f.side))
        }
        if along > 260 { f.state = .home }
    }
    /// Helicopters set theirs down behind the hill and are off again.
    func ferry(_ c: Command, _ f: inout Flyer, _ g: inout Flight) {
        let m = f.make, down = g.mark + Skies.right(g.way) * (Float(f.seat) - 0.5) * 78, far = simd_distance(f.now.at, down)
        f.now.hover(to: f.clock < 0 ? f.now.at : down, pace: m.pace, lift: far < 60 ? 2 : m.lift, look: far < 90 ? f.now.at + g.way * 50 : nil, m)
        wash(c, f)
        if far < 12, f.now.lift < 7 {
            f.rounds -= 1
            if f.rounds == -8, let u = g.cargo, c.units[u].aboard, !s.landings.contains(where: { $0.unit == u }) { c.units[u].at = g.mark; s.landings.append(Landing(unit: u, tick: s.ticks + 3)) }
            if f.rounds < -24 { f.state = .home }
        }
    }
    /// Whoever is down is a unit like any other; and those whose carrier did not get there are down where it left them.
    func disembark(_ c: Command) {
        let now = s.ticks
        for l in s.landings where l.tick <= now { c.units[l.unit].aboard = false }
        s.landings.removeAll { $0.tick <= now }
        wait(c)
    }
}

// On the staff's table.
extension Skies {
    /// The row of a plan's orders that is the air's, behind any number of corps: where, what for and when.
    static let row = 15
    func heed(_ side: Int, _ legs: [[Leg]]) { if legs.count > Skies.row, !legs[Skies.row].isEmpty { s.orders[side] = legs[Skies.row] } }

    /// `dt` seconds of the war in the air as a staff counts it: each sortie comes down at its hour on what it was sent for, less those who do not get through.
    /// So many blows, each so wide: what the same flight lets go over the field, a few bombs taken as one.
    func reckon(_ c: Command, _ dt: Float) {
        let book = Skies.book(c.era)
        for st in c.staffs where !c.beaten[st.side] {
            let side = st.side, blow = blow(c, side)
            for e in Flight.Errand.allCases {
                guard let b = book[e], s.left[side][e.rawValue] > 0, c.time >= s.due[side][e.rawValue] else { continue }
                let (n, size, stray, guns): (Float, Float, Float, Bool)
                switch e {
                case .carpet: (n, size, stray, guns) = b.craft == .strategicBomber ? (4, 47, 60, false) : (9, 40, 85, false)
                case .dive: (n, size, stray, guns) = (3, 20, 26, true)
                case .strafe: (n, size, stray, guns) = (2, 9, 40, false)
                case .raid: (n, size, stray, guns) = (2, 20, 34, true)
                case .hunt: (n, size, stray, guns) = (3, 16, 26, false)
                case .swarm: (n, size, stray, guns) = (3, 7, 60, false)
                case .loiter: (n, size, stray, guns) = (2, 13, 14, true)
                case .lob: (n, size, stray, guns) = (2, 30, 14, false)
                case .spot: (n, size, stray, guns) = (10, 14, 60, true)
                default: continue
                }
                guard e != .carpet || c.time > blow.hour - 8 else { continue }
                s.due[side][e.rawValue] = c.time + b.every
                guard let to = e == .carpet ? thick(c, side, near: blow.at, within: 380, guns: false) : target(c, st, guns, blow) else { continue }
                s.left[side][e.rawValue] -= 1
                // Half of what is meant for one place falls where nobody is any more.
                let shield = Float(s.batteries.isEmpty ? Skies.shield(c.era).count : s.batteries.filter { $0.side != side && $0.alive }.count), through = 0.85 - 0.03 * shield
                for _ in 0..<max(Int(n * through + s.dice.uniform()), 1) {
                    let at = inside(c, to + SIMD2(s.dice.normal(), s.dice.normal()) * stray)
                    c.strikes.append(Strike(from: at, to: at, delay: 0, size: size, side: side, kind: e == .dive || e == .lob ? .mine : e == .hunt || e == .swarm || e == .loiter ? .rocket : .shell))
                }
            }
        }
    }
}
