import Foundation
import simd

/// A tick of the war in the air.
extension Skies {
    func tick(_ c: Command) {
        s.ticks += 1
        puffs.removeAll(keepingCapacity: true)
        if !s.posted { post(c); s.posted = true }
        for i in s.flyers.indices { s.flyers[i].was = s.flyers[i].now }
        // Engines go by the onlooker's clock. While the battle's is let run fast, as the armies march up, nothing takes off, and every hour set for it waits as long.
        let early = c.tempo > 9.5 && s.flyers.isEmpty
        if early, c.time >= 0 { for k in s.due.indices { for e in s.due[k].indices { s.due[k][e] += 1 / 30 } } }
        if c.victor == nil, !early { for k in 0..<c.sides where !c.beaten[k] && (s.ticks + 5 * k) % 12 == 0 { command(c, k) } }
        for b in s.batteries.indices where s.batteries[b].alive { serve(c, b) }
        for f in s.flights.indices { conduct(c, f) }
        // Who has a missile after it, and who a fighter.
        var chased: [Int: SIMD2<Float>] = [:]
        for f in s.flyers where f.craft == .missile { if let foe = f.foe { chased[foe] = f.now.at } }
        for i in s.flyers.indices { fly(c, i, chased[s.flyers[i].id]) }
        settle(c)
        disembark(c)
    }

    // MARK: Places

    /// Where a side's flyers come from and go home to: outside the field, behind its seat.
    func base(_ c: Command, _ side: Int) -> SIMD2<Float> {
        let camp = c.field.camps[side], size = SIMD2<Float>(c.field.size)
        var p = camp.seat
        while all(p .> -110), all(p .< size + 110) { p -= camp.face * 20 }
        return p
    }
    func out(_ c: Command, _ p: SIMD2<Float>, by far: Float) -> Bool { any(p .< -far) || any(p .> SIMD2<Float>(c.field.size) + far) }
    func inside(_ c: Command, _ p: SIMD2<Float>, _ edge: Float = 5) -> SIMD2<Float> { simd_clamp(p, SIMD2(edge, edge), SIMD2<Float>(c.field.size) - edge) }
    static func unit(_ v: SIMD2<Float>, or: SIMD2<Float> = SIMD2(1, 0)) -> SIMD2<Float> { let n = simd_length(v); return n > 1e-3 ? v / n : or }
    static func right(_ v: SIMD2<Float>) -> SIMD2<Float> { SIMD2(-v.y, v.x) }

    // MARK: Flights

    /// So far behind the leader, and to his right, each flies.
    private static func slot(_ e: Flight.Errand, _ k: Int) -> SIMD2<Float> {
        switch e {
        case .cover, .strafe: return [SIMD2(0, 0), SIMD2(24, 26), SIMD2(24, -26), SIMD2(50, 52)][k % 4] + SIMD2(Float(k / 4) * 90, 0)
        case .dive: return SIMD2(Float(k) * 30, Float(k) * 22)
        case .carpet:
            let box = k / 6, own = [SIMD2<Float>(0, 0), SIMD2(34, 42), SIMD2(34, -42), SIMD2(70, 0), SIMD2(104, 42), SIMD2(104, -42)][k % 6]
            return own + SIMD2(Float(box) * 176, box % 2 == 0 ? 0 : box % 4 == 1 ? 74 : -74)
        case .drop: return SIMD2(Float(k) * 46, Float((k + 1) / 2) * (k % 2 == 0 ? 46 : -46))
        case .raid, .lob: return SIMD2(Float(k) * 44, Float(k) * 52)
        case .lift, .hunt: return SIMD2(Float(k) * 26, (Float(k) - 0.5) * 74)
        case .loiter: return SIMD2(Float(k) * 38, Float(k % 2) * 30)
        default: return .zero
        }
    }
    private func place(_ g: Flight, _ seat: Int) -> SIMD2<Float> { let o = Skies.slot(g.errand, seat), a = g.lead.ahead; return g.lead.at - a * o.x + Skies.right(a) * o.y }

    @discardableResult func launch(_ c: Command, _ side: Int, _ e: Flight.Errand, _ craft: Craft, _ many: Int, mark: SIMD2<Float>, from: SIMD2<Float>? = nil, way: SIMD2<Float>? = nil, post: SIMD2<Float>? = nil, lift: Float? = nil) -> Int {
        let base = from ?? base(c, side), to = way ?? Skies.unit(mark - base), m = Make.of(craft), id = s.next
        var lead = Pose(at: base, go: m.fast > 0 && from == nil ? to * m.pace : .zero, lift: lift ?? m.lift, head: atan2(to.y, to.x))
        lead.beat = s.dice.uniform()
        s.next += 1
        let g = Flight(id: id, side: side, errand: e, craft: craft, lead: lead, mark: mark, post: post ?? mark, way: to)
        s.flights.append(g)
        for k in 0..<many {
            var p = lead
            p.at = place(g, k)
            p.beat = s.dice.uniform() * 4
            if from != nil { p.at += SIMD2(s.dice.normal(), s.dice.normal()) * 9 }
            s.flyers.append(Flyer(id: s.next, craft: craft, side: side, flight: id, seat: k, now: p, was: p, health: m.tough, rounds: m.rounds, fuel: m.fuel * s.dice.uniform(0.9, 1.1), mark: mark, luck: s.dice.uniform()))
            s.next += 1
        }
        return id
    }

    /// Where a flight goes as a whole.
    private func conduct(_ c: Command, _ k: Int) {
        var g = s.flights[k]
        defer { s.flights[k] = g }
        let m = Make.of(g.craft), dt = Skies.dt
        g.clock += dt
        func circle(_ about: SIMD2<Float>, _ r: Float, _ flat: Float = 1, _ hand: Float = 1) {
            // A place a little ahead of where it is on its round.
            let d = g.lead.at - about, a = Skies.right(g.way), x = simd_dot(d, a), y = simd_dot(d, g.way) / flat
            let on = atan2(y, x) + hand * max(0.5, m.pace * 1.1 / r)
            g.lead.wing(to: about + a * cos(on) * r + g.way * sin(on) * r * flat, pace: m.pace, lift: m.lift, m)
        }
        let hand: Float = g.id % 2 == 0 ? 1 : -1
        switch g.errand {
        case .cover: circle(g.mark, g.craft == .jet ? 400 : g.craft == .fighter ? 175 : 120, 0.75, hand)
        case .spot: circle(g.mark, 100, 1, hand)
        case .spy: circle(g.mark, 230, 0.42, hand)
        case .loiter: circle(g.mark, 120, 1, hand)
        case .carpet, .raid, .drop: g.lead.wing(to: g.lead.at + g.way * 400, pace: m.pace, lift: m.lift, m)
        case .dive:
            // Round behind the mark's far side it has nothing to look for.
            g.lead.wing(to: simd_dot(g.mark - g.lead.at, g.way) > 0 ? g.mark : g.lead.at + g.way * 300, pace: m.pace, lift: m.lift, m)
        case .strafe:
            // Down along the line, round, and back along it.
            let start = g.mark - g.way * 170
            if g.stage % 2 == 0 {
                g.lead.wing(to: start, pace: m.pace, lift: m.lift, m)
                if simd_distance(g.lead.at, start) < 60 { g.stage += 1; g.clock = 0 }
            } else {
                g.lead.wing(to: g.mark + g.way * 260, pace: m.pace * 1.15, lift: 24, m)
                if simd_dot(g.lead.at - g.mark, g.way) > 130 { g.stage += 1; g.way = -g.way }
            }
        case .lob:
            if g.stage == 0 {
                g.lead.wing(to: g.post, pace: m.pace, lift: 60, m)
                if simd_distance(g.lead.at, g.post) < 60 || simd_dot(g.post - g.lead.at, g.way) < 0 { g.stage = 1 }
            } else { g.lead.wing(to: base(c, g.side), pace: m.pace, lift: 90, m) }
        case .watch, .hunt, .lift, .swarm, .guards: break
        }
    }

    // MARK: Flyers

    private func fly(_ c: Command, _ i: Int, _ missile: SIMD2<Float>?) {
        var f = s.flyers[i]
        let m = f.make, dt = Skies.dt
        f.clock += dt
        f.fuel -= dt
        if c.beaten[f.side], f.flies, f.craft != .balloon { f.state = .home; f.foe = nil }
        if let k = s.flights.firstIndex(where: { $0.id == f.flight }), f.state != .fall, f.state != .home, f.state != .stray {
            var g = s.flights[k]
            if f.state == .fight { fight(c, &f, g) } else { serve(c, &f, &g) }
            s.flights[k] = g
        } else if f.craft == .missile { chase(c, &f) } else {
            switch f.state {
            case .fall: down(c, &f)
            case .stray: stray(c, &f)
            default:
                let to = base(c, f.side), off = Skies.unit(to - f.now.at) * 300
                if f.craft == .gunship || f.craft == .liftHelicopter || f.craft == .quadcopter { f.now.hover(to: f.now.at + off, pace: m.pace * 1.1, lift: m.lift, look: nil, m) }
                else { f.now.wing(to: f.now.at + off, pace: m.pace * 1.1, lift: m.lift, m) }
            }
        }
        // Whoever has a missile after him breaks, and throws fire behind him.
        if let missile, f.flies, f.craft != .quadcopter {
            let near = simd_distance(missile, f.now.at)
            if near < 300, f.craft != .biplane, f.craft != .heavyBomber, s.ticks % 2 == 0 {
                for x in [-1, 1] as [Float] { puffs.append(Puff(kind: .flare, a: f.now.at, b: f.now.go * 0.35 + Skies.right(f.now.ahead) * x * 46, lift: SIMD2(repeating: f.now.lift), side: f.side)) }
            }
            if near < 340, m.fast > 200 { f.now.head = Skies.turn(f.now.head + (f.id % 2 == 0 ? 1 : -1) * m.turn * 0.8 * dt) }
        }
        if f.flies { shoot(c, up: &f) }
        if f.flies, f.fuel < 0, f.state != .home { f.state = .home; f.foe = nil }
        s.flyers[i] = f
        if f.health <= 0, f.state != .fall, f.state != .gone { fell(i) }
    }
    /// It is done for.
    private func fell(_ i: Int) {
        guard s.flyers[i].state != .fall else { return }
        (s.flyers[i].state, s.flyers[i].clock, s.flyers[i].foe) = (.fall, 0, nil)
        let f = s.flyers[i]
        if f.craft == .missile { return }
        s.spent[f.side] += purse.craft[f.craft] ?? 0
        puffs.append(Puff(kind: .pop, a: f.now.at, b: f.now.go, lift: SIMD2(repeating: f.now.lift), side: f.side, size: f.craft == .quadcopter ? 4 : f.craft == .heavyBomber || f.craft == .strategicBomber ? 15 : 10, when: 0.5))
        // Whoever can jumps.
        if [.biplane, .fighter, .diveBomber, .balloon].contains(f.craft), f.luck < 0.7, f.now.lift > 60 { chutes(from: f, 1) }
        if f.craft == .heavyBomber || f.craft == .transport { chutes(from: f, 2 + Int(f.luck * 4)) }
    }
    func hurt(_ i: Int, _ by: Float) {
        guard s.flyers[i].flies else { return }
        s.flyers[i].health -= by
        if s.flyers[i].health <= 0 { fell(i) }
    }
    private func chutes(from f: Flyer, _ n: Int) {
        for k in 0..<n {
            let last = 9 + 7 * s.dice.uniform(), to = f.now.at + f.now.go * 0.5 + SIMD2(s.dice.normal(), s.dice.normal()) * 22 + SIMD2(6, 4) * last * 0.4
            s.drops.append(Drop(kind: .chute, from: f.now.at + f.now.ahead * Float(k) * 9, to: to, lift: f.now.lift, born: s.ticks + 3 + 4 * k, lands: s.ticks + 3 + 4 * k + Int(last / Skies.dt), size: 0, side: f.side))
        }
    }

    /// On its flight's errand.
    private func serve(_ c: Command, _ f: inout Flyer, _ g: inout Flight) {
        let m = f.make, dt = Skies.dt
        func form(_ hard: Float = 1.3) {
            let slot = place(g, f.seat), behind = simd_dot(slot - f.now.at, g.lead.ahead)
            f.now.wing(to: slot + g.lead.go * 0.9, pace: min(max(g.lead.pace + behind * 0.8, m.pace * 0.7), m.fast), lift: g.lead.lift + Float(f.seat % 3) * 4, m, hard: hard)
        }
        switch g.errand {
        case .watch:
            let danger = s.flyers.contains { $0.side != f.side && $0.flies && simd_distance_squared($0.now.at, f.now.at) < 330 * 330 }
            f.now.rise(danger || c.beaten[f.side] ? 4 : m.lift * (1 + 0.04 * sin(f.clock * 0.7)), m)
            // It rides head to the wind on its cable.
            let lean = (c.field.wind * 62 + SIMD2(sin(f.clock * 0.31 + f.luck * 9), cos(f.clock * 0.23)) * 5) * min(f.now.lift / 130, 1)
            f.now.go = (g.post + lean - f.now.at) * 0.6
            f.now.at += f.now.go * dt
            let wind = atan2(-c.field.wind.y, -c.field.wind.x) + 0.12 * sin(f.clock * 0.4)
            f.now.head = Skies.turn(f.now.head + Skies.turn(wind - f.now.head) * 0.05)
            if f.now.lift > 90, Int(f.clock / dt) % 72 == 40, let to = thick(c, f.side, near: f.now.at, within: 420, guns: true) { barrage(c, f.side, to, 2) }
        case .spot:
            form()
            if Int(f.clock / dt) % 26 == 0, simd_distance(f.now.at, g.mark) < 190 {
                if let to = thick(c, f.side, near: g.mark, within: 200, guns: true) { g.mark += (to - g.mark) * 0.5; barrage(c, f.side, to, 3) } else if let to = thick(c, f.side, near: g.mark, within: 700, guns: true) { g.mark = to }
            }
            if engage(c, f, 200) { (f.foe, f.state, f.clock) = (nearest(f, 200), .fight, 0) }
        case .cover:
            form()
            if (s.ticks + f.id) % 4 == 0, let foe = nearest(f, f.craft == .jet ? 620 : f.craft == .fighter ? 400 : 300) { (f.foe, f.state, f.clock) = (foe, .fight, 0) }
        case .strafe:
            form()
            if g.stage % 2 == 1, g.lead.lift < 70, c.victor == nil {
                let at = f.now.at + f.now.ahead * 95
                if c.units.contains(where: { $0.side != f.side && $0.report.men >= 1 && !$0.phantom && simd_distance_squared($0.report.at, at) < 60 * 60 }), f.rounds > 0 {
                    f.rounds -= 1
                    let to = inside(c, at + SIMD2(s.dice.normal(), s.dice.normal()) * 7)
                    puffs.append(Puff(kind: .tracer, a: f.now.at + f.now.ahead * 8, b: to, lift: SIMD2(f.now.lift, 0), side: f.side))
                    puffs.append(Puff(kind: .graze, a: to, b: f.now.ahead * 40, side: f.side, when: 0.6))
                    if s.ticks % 2 == 0 { c.strikes.append(Strike(from: to, to: to, delay: 0.1, size: 4, side: f.side, kind: .shell)) }
                }
            }
            if g.stage >= 4 || f.rounds == 0 { f.state = .home }
        case .dive: dive(c, &f, g)
        case .carpet:
            form(1)
            // A whole box lets go together, and each box a little further on than the one before, just as that has done: so the carpet rolls on without a break.
            let box = Float(f.seat / 6), back = Skies.slot(.carpet, f.seat).x - box * 176, along = simd_dot(f.now.at + f.now.ahead * back - g.mark, g.way) + f.now.pace * Drops.fall(f.now.lift) * 0.72
            let start = f.craft == .strategicBomber ? -170 : -100 + box * 74
            if along > start, f.rounds > 0, c.victor == nil, Int(f.clock / dt) % (f.craft == .strategicBomber ? 1 : 4) == f.seat % (f.craft == .strategicBomber ? 1 : 4) {
                f.rounds -= 1
                bomb(c, &f, size: f.craft == .strategicBomber ? 17 : 15, stray: 11)
            }
            if out(c, f.now.at, by: 140), simd_dot(f.now.at - g.mark, g.way) > 0 { f.state = .home; f.fuel = -99 }
        case .raid:
            form(0.6)
            let to = simd_dot(g.mark - f.now.at, g.way), fall = Drops.fall(f.now.lift)
            if f.rounds > 0, to < f.now.pace * fall * 0.75 + 75, c.victor == nil {
                for n in 0..<2 where f.rounds > 0 { f.rounds -= 1; bomb(c, &f, size: 17, stray: 6, when: Float(n) / 2) }
            }
            if to < -130 { f.state = .home }
        case .lob:
            form(0.8)
            if g.stage == 1, f.rounds > 0, c.victor == nil {
                f.rounds = 0
                s.spent[f.side] += purse.guided
                let from = f.now.at, to = inside(c, g.mark + SIMD2(s.dice.normal(), s.dice.normal()) * 16), last = 4.2 + 0.5 * Float(f.seat)
                s.drops.append(Drop(kind: .glide, from: from, to: to, lift: 90, born: s.ticks, lands: s.ticks + Int(last / dt), size: 24, side: f.side))
                c.strikes.append(Strike(from: to, to: to, delay: Float(Int(last / dt)) / 30, size: 24, side: f.side, kind: .mine))
                f.state = .home
            }
        case .drop: form(); lower(c, &f, &g)
        case .lift: ferry(c, &f, &g)
        case .hunt: hunt(c, &f, g)
        case .spy:
            form()
            if (s.ticks + f.id) % 90 == 0, let to = thick(c, f.side, near: g.mark, within: 900, guns: false) { g.mark += (to - g.mark) * 0.5 }
            if (s.ticks + f.id) % 40 == 0, let to = thick(c, f.side, near: f.now.at, within: 330, guns: true) { barrage(c, f.side, to, 2) }
        case .swarm: search(c, &f, g)
        case .loiter:
            if f.state == .run { plunge(c, &f, size: 18) } else {
                form()
                if f.clock > 4 + 3 * f.luck, (s.ticks + f.id) % 9 == 0, c.victor == nil, let (to, prey) = shown(c, f, 280) { (f.mark, f.prey, f.state, f.clock) = (to, prey, .run, 0) }
            }
        case .guards:
            let a = f.clock * 0.5 + Float(f.seat) * 1.6
            f.now.hover(to: g.mark + SIMD2(cos(a), sin(a)) * (46 + 22 * f.luck), pace: m.pace, lift: m.lift + 14, look: nil, m)
            if (s.ticks + f.id) % 5 == 0, let foe = nearest(f, 300) { (f.foe, f.state, f.clock) = (foe, .fight, 0) }
        }
    }

    // MARK: Against each other

    /// The nearest it may go for, whom not too many are after already.
    private func nearest(_ f: Flyer, _ reach: Float) -> Int? {
        var best = reach, found: Int?
        for o in s.flyers where o.side != f.side && o.flies && o.id != f.id {
            if f.craft == .quadcopter ? [.jet, .strikeJet].contains(o.craft) : [.quadcopter, .loiterer].contains(o.craft) { continue }
            if o.craft == .balloon, o.now.lift < 30 { continue }
            if o.state == .home, o.craft != .heavyBomber { continue }
            let far = simd_distance(o.now.at, f.now.at) * (o.craft == .heavyBomber || o.craft == .balloon || o.craft == .diveBomber ? 0.8 : 1)
            guard far < best else { continue }
            let most = o.craft == .heavyBomber ? 3 : f.craft == .quadcopter ? 1 : 2
            if s.flyers.reduce(0, { $0 + ($1.foe == o.id && $1.side == f.side && $1.craft == f.craft ? 1 : 0) }) >= most { continue }
            (best, found) = (far, o.id)
        }
        return found
    }
    private func engage(_ c: Command, _ f: Flyer, _ reach: Float) -> Bool { (s.ticks + f.id) % 6 == 0 && f.rounds > 0 && nearest(f, reach) != nil }

    /// Two who mean to get behind one another.
    private func fight(_ c: Command, _ f: inout Flyer, _ g: Flight) {
        let m = f.make
        guard let k = f.foe.flatMap(index), s.flyers[k].flies, f.clock < 26 else { (f.state, f.foe, f.clock) = (.form, nil, 0); if f.rounds <= 0 { f.state = .home }; return }
        let o = s.flyers[k], d = o.now.at - f.now.at, far = simd_length(d), to = d / max(far, 0.1), nose = simd_dot(to, f.now.ahead)
        if f.craft == .quadcopter {
            // A small one has nothing to shoot with but itself.
            f.now.hover(to: o.now.at + o.now.go * min(far / 120, 1), pace: m.fast, lift: o.now.lift, look: o.now.at, m)
            if far < 13, abs(f.now.lift - o.now.lift) < 22 { f.health = 0; hurt(k, o.craft == .spyDrone || o.craft == .strikeJet ? 0.6 : 1); puffs.append(Puff(kind: .pop, a: o.now.at, b: .zero, lift: SIMD2(repeating: o.now.lift), side: f.side, size: 5)) }
            return
        }
        if f.craft == .jet {
            f.now.wing(to: o.now.at + o.now.go * min(far / 460, 0.8), pace: f.rounds > 0 ? m.pace : m.fast, lift: o.now.lift, m, hard: 1)
            if f.rounds > 0, far > 90, far < 480, nose > 0.86, f.clock > 0.6 { f.rounds -= 1; f.clock = -1.6; missile(at: o.id, from: f.now, side: f.side, sure: 0.35) }
            if f.rounds == 0, f.clock > -0.9 { (f.state, f.foe) = (.home, nil) }
            return
        }
        // Who has him on his tail turns as hard as he can; the other turns after him.
        let tail = o.foe == f.id && simd_dot(-to, o.now.ahead) > 0.75 && far < 150, big = o.craft == .heavyBomber || o.craft == .transport
        if tail {
            let way = f.luck < 0.5 ? 1 : -1 as Float
            f.now.wing(to: f.now.at + (Skies.right(f.now.ahead) * way + f.now.ahead * 0.2) * 200, pace: m.pace * 0.9, lift: 90 + 110 * f.luck, m, hard: 1.35)
        } else {
            // Bombers are taken in passes, from one side and then the other.
            let aim = big && far < 60 ? f.now.at + f.now.ahead * 260 : o.now.at + o.now.go * min(far / 420, 0.6)
            f.now.wing(to: aim, pace: min(m.fast, max(m.pace, o.now.pace * 1.1)), lift: o.now.lift + (big ? 16 : 0), m, hard: 1.1 + 0.25 * f.luck)
        }
        if far < 125, far > 12, nose > 0.985, f.rounds > 0, abs(f.now.lift - o.now.lift) < 70 {
            f.rounds -= 1
            puffs.append(Puff(kind: .tracer, a: f.now.at + f.now.ahead * 6, b: o.now.at + o.now.go * 0.12 + SIMD2(s.dice.normal(), s.dice.normal()) * 5, lift: SIMD2(f.now.lift, o.now.lift), side: f.side))
            if s.dice.uniform() < (big ? 0.6 : 0.3) { hurt(k, s.dice.uniform(0.12, 0.3)) }
        }
        if f.rounds <= 0 { (f.state, f.foe) = (.home, nil) }
        // He keeps to the field he was sent to.
        if simd_distance(f.now.at, g.mark) > 760 || out(c, f.now.at, by: 60) { (f.state, f.foe) = (.form, nil) }
    }

    func missile(at foe: Int, from p: Pose, side: Int, sure: Float) {
        var m = p
        (m.beat, m.climb) = (0, 0)
        if m.pace < 60 { m.go = m.ahead * 90 }
        s.spent[side] += purse.dart
        s.flyers.append(Flyer(id: s.next, craft: .missile, side: side, flight: -1, seat: 0, now: m, was: m, state: .run, rounds: 0, fuel: 4.2, foe: foe, luck: s.dice.uniform() < sure ? 1 : 0))
        s.next += 1
        puffs.append(Puff(kind: .lost, a: p.at, b: p.ahead, lift: SIMD2(repeating: p.lift), side: side))
    }
    private func chase(_ c: Command, _ f: inout Flyer) {
        let m = f.make
        guard let k = f.foe.flatMap(index), s.flyers[k].flies else {
            f.foe = nil
            f.now.wing(to: f.now.at + f.now.ahead * 100, pace: m.pace, lift: f.now.lift, m)
            return
        }
        let o = s.flyers[k], far = simd_distance(o.now.at, f.now.at)
        // One that is to miss goes for the fire behind him in the end.
        let aim = o.now.at + o.now.go * min(far / 500, 1) + (f.luck > 0 || far > 170 ? .zero : -o.now.ahead * 46)
        f.now.wing(to: aim, pace: m.fast, lift: o.now.lift, m, hard: f.clock < 0.3 ? 0.4 : 1.4)
        if far < 40 || far < 75 && simd_dot(o.now.at - f.now.at, f.now.ahead) < 0 {
            if f.luck > 0 { hurt(k, o.craft == .strategicBomber ? 1.6 : 1.4) }
            puffs.append(Puff(kind: .pop, a: f.luck > 0 ? o.now.at : f.now.at, b: .zero, lift: SIMD2(repeating: o.now.lift), side: f.side, size: 7))
            (f.fuel, f.foe) = (-9, nil)
        }
    }

    /// Whoever comes low enough is shot at by everybody, and bombers have gunners of their own.
    private func shoot(_ c: Command, up f: inout Flyer) {
        if f.craft == .heavyBomber, (s.ticks + f.id) % 3 == 0, let o = s.flyers.first(where: { $0.side != f.side && $0.flies && $0.craft == .fighter && simd_distance_squared($0.now.at, f.now.at) < 120 * 120 }), let k = index(o.id) {
            puffs.append(Puff(kind: .tracer, a: f.now.at, b: o.now.at + SIMD2(s.dice.normal(), s.dice.normal()) * 8, lift: SIMD2(f.now.lift, o.now.lift), side: f.side))
            if s.dice.uniform() < 0.06 { hurt(k, 0.35) }
        }
        let small = f.craft == .quadcopter || f.craft == .loiterer
        guard f.now.lift < 78, (s.ticks + f.id) % (small ? 5 : 2) == 0, c.victor == nil, f.craft != .balloon || f.now.lift > 20 else { return }
        var near: Float = 150 * 150, who: Int?
        for i in c.units.indices where c.units[i].side != f.side && c.units[i].heads >= 2 && !c.units[i].phantom {
            let d = simd_distance_squared(c.units[i].report.at, f.now.at)
            if d < near { (near, who) = (d, i) }
        }
        guard let who, !c.beaten[c.units[who].side] else { return }
        let u = c.units[who], from = u.report.at + SIMD2(s.dice.normal(), s.dice.normal()) * min(u.report.spread, 30) * 0.6
        puffs.append(Puff(kind: .tracer, a: from, b: f.now.at + f.now.go * 0.1 + SIMD2(s.dice.normal(), s.dice.normal()) * 7, lift: SIMD2(0, f.now.lift), side: u.side, size: 0.6))
        if s.dice.uniform() < (small ? 0.012 : 0.045) { f.health -= small ? 1 : s.dice.uniform(0.08, 0.3) * (150 - near.squareRoot() * 0.5) / 150 }
    }

    // MARK: What becomes of it

    private func down(_ c: Command, _ f: inout Flyer) {
        let dt = Skies.dt, big = f.craft == .heavyBomber || f.craft == .strategicBomber || f.craft == .transport, spin: Float = f.craft == .balloon ? 0 : big ? 0.35 : 1.4 + 2.2 * f.luck
        if f.craft == .missile { f.fuel = -9; return }
        f.now.head = Skies.turn(f.now.head + (f.id % 2 == 0 ? spin : -spin) * min(f.clock * 0.7, 1) * dt)
        let pace = max(f.now.pace * (big ? 0.992 : 0.985), f.craft == .balloon ? 0 : 22), was = f.now.go
        f.now.go = f.craft == .balloon ? c.field.wind * 9 : f.now.go * 0.5 + f.now.ahead * pace * 0.5
        f.now.at += (was + f.now.go) / 2 * dt
        let climb = f.now.climb
        f.now.climb = max(f.now.climb - (f.craft == .balloon ? 22 : big ? 34 : 60) * dt, f.craft == .balloon ? -34 : -170)
        f.now.lift = max(f.now.lift + (climb + f.now.climb) / 2 * dt, 0)
        f.now.beat += f.make.beat * 0.3 * dt
    }
    private func stray(_ c: Command, _ f: inout Flyer) {
        let a = f.luck * 40 + f.clock * (1.5 + 3 * f.luck)
        f.now.hover(to: f.now.at + SIMD2(cos(a), sin(a * 1.3)) * 60, pace: 34, lift: max(f.now.lift - 6, 0), look: nil, f.make)
        if f.now.lift < 5 || f.clock > 5 { f.health = 0 }
    }

    /// The end of a tick: what comes down, who is out of it.
    private func settle(_ c: Command) {
        for d in s.drops where d.lands == s.ticks && d.kind != .chute {
            for b in s.batteries.indices where s.batteries[b].alive && s.batteries[b].side != d.side && simd_distance(s.batteries[b].at, d.to) < d.size * 1.2 { lose(b) }
        }
        let now = s.ticks
        s.drops.removeAll { $0.lands <= now }
        for f in s.flyers where f.state == .fall && f.now.lift <= 0 && f.craft != .missile {
            let small = f.craft == .quadcopter || f.craft == .loiterer || f.craft == .spyDrone
            if !small, !out(c, f.now.at, by: -6) { let at = f.now.at; c.strikes.append(Strike(from: at, to: at, delay: 0.07, size: f.craft == .heavyBomber ? 20 : f.craft == .balloon ? 9 : 12, side: 1 - min(f.side, 1), kind: .magazine)) }
            if !out(c, f.now.at, by: 0), f.craft != .balloon { s.wrecks.append(Wreck(craft: f.craft, side: f.side, at: f.now.at, head: f.now.head, born: s.ticks)) }
        }
        s.wrecks.removeAll { now - $0.born > Skies.lies($0.craft) }
        s.flyers.removeAll { f in f.state == .gone || (f.state == .fall ? f.now.lift <= 0 : f.craft == .missile ? f.fuel < 0 : f.state == .home && out(c, f.now.at, by: 90)) }
        let up = Set(s.flyers.map(\.flight))
        s.flights.removeAll { !up.contains($0.id) }
    }

    // MARK: Blows

    /// One bomb leaves it, and falls a little behind it.
    private func bomb(_ c: Command, _ f: inout Flyer, size: Float, stray: Float, when: Float = 0) {
        let last = Drops.fall(f.now.lift), ticks = max(Int(last / Skies.dt), 2), from = f.now.at + f.now.go * Skies.dt * when
        let to = from + f.now.go * last * 0.72 + SIMD2(s.dice.normal(), s.dice.normal()) * stray
        guard !out(c, to, by: -5) else { return }
        s.spent[f.side] += purse.bomb
        s.drops.append(Drop(kind: .bomb, from: from, to: to, lift: f.now.lift, born: s.ticks, lands: s.ticks + ticks, size: size, side: f.side))
        c.strikes.append(Strike(from: to, to: to, delay: (Float(ticks) + 0.5) / 30, size: size, side: f.side, kind: .shell))
        warn(c, to, f.side, 60)
    }
    /// A side's own guns, told by one who can see where they fall.
    private func barrage(_ c: Command, _ side: Int, _ to: SIMD2<Float>, _ n: Int) {
        guard c.victor == nil, let from = c.units.filter({ $0.side == side && $0.arm == .guns && $0.report.men >= 1 }).min(by: { simd_distance_squared($0.report.at, to) < simd_distance_squared($1.report.at, to) })?.report.at else { return }
        for _ in 0..<n { c.strikes.append(Strike(from: from + SIMD2(s.dice.normal(), s.dice.normal()) * 12, to: inside(c, to + SIMD2(s.dice.normal(), s.dice.normal()) * 20), delay: simd_distance(from, to) / 700 + s.dice.uniform(0, 0.4), size: 8, side: side, kind: .shell)) }
    }
    /// Men who see it coming scatter, and remember it.
    func warn(_ c: Command, _ at: SIMD2<Float>, _ by: Int, _ reach: Float) {
        for i in c.units.indices where c.units[i].side != by && c.units[i].report.men >= 1 && simd_distance_squared(c.units[i].report.at, at) < reach * reach {
            (c.units[i].scared, c.units[i].wary) = (1.8, min(c.units[i].wary + 0.04, 1))
        }
    }

    private func dive(_ c: Command, _ f: inout Flyer, _ g: Flight) {
        let m = f.make, dt = Skies.dt
        switch f.state {
        case .form:
            f.now.wing(to: place(g, f.seat) + g.lead.go * 0.9, pace: min(max(g.lead.pace + simd_dot(place(g, f.seat) - f.now.at, g.lead.ahead) * 0.8, m.pace * 0.7), m.fast), lift: m.lift, m, hard: 1.3)
            // One after another each comes over the mark, and tips.
            if simd_distance(f.now.at, g.mark) < 78 || simd_dot(g.mark - f.now.at, f.now.ahead) < 20 && simd_distance(f.now.at, g.mark) < 240 {
                (f.state, f.clock) = (.dive, 0)
                f.mark = inside(c, thick(c, f.side, near: g.mark, within: 130, guns: true) ?? g.mark)
            }
        case .dive:
            // Seen from above it all but stands still, and shrinks.
            f.now.wing(to: f.mark, pace: 52, lift: 30, m, hard: 2.6)
            f.now.climb = max(f.now.climb - 150 * dt, -135)
            if simd_distance(f.now.at, f.mark) < 90 { warn(c, f.mark, f.side, 90) }
            if f.now.lift < 72 {
                if f.rounds > 0, c.victor == nil {
                    f.rounds = 0
                    let to = inside(c, f.mark + SIMD2(s.dice.normal(), s.dice.normal()) * 9)
                    s.spent[f.side] += purse.bomb
                    s.drops.append(Drop(kind: .bomb, from: f.now.at, to: to, lift: f.now.lift, born: s.ticks, lands: s.ticks + 4, size: 22, side: f.side))
                    c.strikes.append(Strike(from: to, to: to, delay: 4.5 / 30, size: 22, side: f.side, kind: .mine))
                }
                (f.state, f.clock) = (.pull, 0)
            }
        default:
            f.now.wing(to: f.now.at + f.now.ahead * 200, pace: m.fast, lift: 38, m)
            if f.clock > 1.6 { f.state = .home }
        }
    }

    /// Two or three of them hang where nobody sees them, rise, fire, and slide away behind the same hill.
    private func hunt(_ c: Command, _ f: inout Flyer, _ g: Flight) {
        let m = f.make, dt = Skies.dt, aside = Skies.right(g.way), side = (Float(f.seat) - 0.5) * 92, slide = 60 * sin(Float(6 - f.rounds / 2) * 2.1 + Float(f.seat)), post = inside(c, g.post + aside * (side + slide), 20)
        switch f.state {
        case .form:
            let far = simd_distance(f.now.at, post)
            f.now.hover(to: post, pace: m.pace, lift: far > 130 ? m.lift : 13, look: far > 90 ? nil : g.mark, m)
            if far < 14, f.clock > 2.2 + 1.5 * f.luck { (f.state, f.clock) = (.run, 0) }
        case .run:
            f.now.hover(to: post, pace: 20, lift: 48, look: f.mark, m)
            if f.clock < dt * 1.5 || s.ticks % 8 == 0 { if let to = thick(c, f.side, near: g.mark, within: 230, guns: false) { f.mark = to } }
            if f.now.lift > 38, f.clock > 1.2, Int(f.clock / dt) % 4 == 0, f.rounds > 0, c.victor == nil, simd_distance(f.now.at, f.mark) < 460 {
                f.rounds -= 1
                let to = inside(c, f.mark + SIMD2(s.dice.normal(), s.dice.normal()) * 11), from = f.now.at + Skies.right(f.now.ahead) * (f.rounds % 2 == 0 ? 9 : -9)
                c.strikes.append(Strike(from: from, to: to, delay: max(simd_distance(from, to) / 900, 0.24), size: 13, side: f.side, kind: .rocket))
                warn(c, to, f.side, 60)
                if f.rounds % 2 == 0 { (f.state, f.clock) = (.form, 0) }
            }
            if f.clock > 6 { (f.state, f.clock) = (.form, 0) }
        default: f.state = .home
        }
        if f.rounds <= 0, f.clock > 0.8 { f.state = .home }
        wash(c, f)
    }
    /// What a rotor low down does to the ground.
    func wash(_ c: Command, _ f: Flyer) {
        if f.now.lift < 30, s.ticks % 2 == 0, !out(c, f.now.at, by: 0) { puffs.append(Puff(kind: .dust, a: f.now.at, b: c.field.wind, side: f.side, size: 1 - f.now.lift / 34)) }
    }

    /// One of many looks for something worth its while, hangs over it, and goes down on it.
    private func search(_ c: Command, _ f: inout Flyer, _ g: Flight) {
        let m = f.make
        if f.state == .run { plunge(c, &f, size: 10.5); return }
        // Each has a stretch of its own, and goes over it in short darts.
        let beat = Int((f.clock + f.luck * 3) / 1.7), a = Float((beat &* 7 &+ f.id &* 13) % 16) * .pi / 8, r = 40 + 120 * abs(sin(Float(beat &* 5 &+ f.id)))
        let far = simd_distance(f.now.at, g.mark)
        f.now.hover(to: far > 260 ? g.mark + SIMD2(cos(Float(f.id)), sin(Float(f.id))) * 120 : g.mark + SIMD2(cos(a), sin(a)) * r, pace: far > 260 ? m.pace * 1.5 : m.pace, lift: m.lift * (0.8 + 0.5 * f.luck), look: nil, m)
        if far < 300, f.clock > 5 + 16 * f.luck, (s.ticks + f.id) % 7 == 0, c.victor == nil, let (to, prey) = shown(c, f, 200) { (f.mark, f.prey, f.state, f.clock) = (to, prey, .run, 0) }
        // The enemy's jammers take the sense out of it.
        for b in s.batteries where b.alive && b.kind == .jammer && b.side != f.side && simd_distance_squared(b.at, f.now.at) < b.reach * b.reach && s.dice.uniform() < 0.008 { (f.state, f.clock) = (.stray, 0) }
    }
    /// Hangs over its prey for a moment, then goes down on it with all it has.
    private func plunge(_ c: Command, _ f: inout Flyer, size: Float) {
        let m = f.make, quad = f.craft == .quadcopter
        if let p = f.prey, c.units[p].report.men >= 1 { let u = c.units[p]; f.mark += (Skies.one(of: u, f.id) - f.mark) * 0.25 }
        let far = simd_distance(f.now.at, f.mark)
        if quad, f.clock < 0.9 { f.now.hover(to: f.mark + SIMD2(cos(f.luck * 40), sin(f.luck * 40)) * 34, pace: m.pace, lift: m.lift, look: f.mark, m); return }
        if quad { f.now.hover(to: f.mark + Skies.unit(f.mark - f.now.at) * 20, pace: m.fast, lift: far < 60 ? 0 : 26, look: f.mark, m) } else { f.now.wing(to: f.mark, pace: far < 180 ? m.fast : m.pace * 1.4, lift: min(far * 0.7, m.lift), m, hard: 2) }
        warn(c, f.mark, f.side, 24)
        if far < (quad ? 11 : 22) || f.clock > 7 {
            let to = inside(c, far < 40 ? f.mark : f.now.at)
            s.spent[f.side] += purse.craft[f.craft] ?? 0
            // A net takes most of those that come for what lies under it.
            if quad, f.luck < 0.65, s.batteries.contains(where: { $0.netted && $0.alive && $0.side != f.side && simd_distance($0.at, to) < 15 }) { (f.state, f.foe) = (.gone, nil); puffs.append(Puff(kind: .lost, a: to, b: .zero, side: f.side)); return }
            if c.victor == nil { c.strikes.append(Strike(from: to, to: to, delay: 0.07, size: size, side: f.side, kind: .rocket)) }
            for b in s.batteries.indices where s.batteries[b].alive && s.batteries[b].side != f.side && simd_distance(s.batteries[b].at, to) < 14 { lose(b) }
            (f.state, f.foe) = (.gone, nil)
        }
    }
    /// One man of a unit, or one of its vehicles: where he ought to stand, about the middle of those who are left.
    static func one(of u: Unit, _ id: Int) -> SIMD2<Float> {
        guard u.drill.long > 0, u.shape != .column else { return u.report.at + scatter(id) * min(u.report.spread, 26) }
        let n = max(Int(u.report.men), 1), files = max(Int(u.order(Float(n)).files), 1), k = id % n, row = k / files, wide = min(n - row * files, files)
        return u.report.at + right(u.face) * (Float(k % files) - Float(wide - 1) / 2) * u.drill.gap - u.face * (Float(row) - Float((n - 1) / files) / 2) * u.drill.gap
    }
    static func scatter(_ id: Int) -> SIMD2<Float> { let a = Float(id &* 37 % 64) / 64 * 2 * .pi, r = (Float(id &* 23 % 29) / 29).squareRoot(); return SIMD2(cos(a), sin(a)) * r }
    /// Something that shows itself to it: guns and batteries before others, who stands in the open before who lies under trees.
    private func shown(_ c: Command, _ f: Flyer, _ reach: Float) -> (SIMD2<Float>, Int?)? {
        for b in s.batteries where b.alive && b.side != f.side && b.heat > 0.2 && simd_distance(b.at, f.now.at) < reach && f.luck < 0.35 { return (b.at, nil) }
        var best: Float = 0.12, found: Int?
        for i in c.units.indices where c.units[i].side != f.side && c.units[i].seenBy & (1 << UInt8(f.side)) != 0 && c.units[i].report.men >= 1 && !c.units[i].phantom {
            let u = c.units[i], far = simd_distance(u.report.at, f.now.at)
            guard far < reach else { continue }
            let luck = Float((i &* 31 &+ f.id &* 17) % 97) / 97
            let worth = (u.drill.armour > 1.5 ? 3 : u.arm == .guns ? 2.2 : 1) * (0.3 + luck) * (1.2 - far / reach) * (1 - 0.7 * c.field.cover[c.field.index(u.report.at)]) * (u.report.engaged > 0.05 ? 0.4 : 1)
            if worth > best { (best, found) = (worth, i) }
        }
        return found.map { (Skies.one(of: c.units[$0], f.id), $0) }
    }

    // MARK: From the ground

    /// Batteries stand with the guns and the reserves, where their own are thickest.
    private func post(_ c: Command) {
        for k in 0..<c.sides {
            let hosts = c.units.indices.filter { c.units[$0].side == k && c.units[$0].arm == .guns } + c.units.indices.filter { c.units[$0].side == k && c.units[$0].arm == .rifles }
            guard !hosts.isEmpty else { continue }
            for (n, kind) in Skies.shield(c.era).enumerated() {
                let host = hosts[(n &* 3 + n / hosts.count) % hosts.count], u = c.units[host], off = SIMD2(Float(n % 2 == 0 ? 26 : -26), 24 + Float(n % 3) * 7)
                s.batteries.append(Shield(kind: kind, side: k, host: host, at: inside(c, stand(u, off)), aim: u.face, off: off, netted: c.era == .drones && kind != .jammer, load: s.dice.uniform(0, 2)))
            }
        }
    }
    private func stand(_ u: Unit, _ off: SIMD2<Float>) -> SIMD2<Float> { u.report.at + Skies.right(u.face) * off.x - u.face * off.y }
    func lose(_ b: Int) {
        guard s.batteries[b].alive else { return }
        s.batteries[b].alive = false
        s.batteries[b].heat = 1
    }
    private func serve(_ c: Command, _ k: Int) {
        var b = s.batteries[k]
        defer { s.batteries[k] = b }
        let dt = Skies.dt, u = c.units[b.host]
        if c.beaten[b.side] { b.alive = false; return }
        if u.report.men < 1 { if let next = c.units.indices.filter({ c.units[$0].side == b.side && c.units[$0].report.men >= 1 && !c.units[$0].phantom && c.units[$0].arm != .raiders }).min(by: { simd_distance_squared(c.units[$0].report.at, b.at) < simd_distance_squared(c.units[$1].report.at, b.at) }) { b = Shield(kind: b.kind, side: b.side, host: next, at: b.at, aim: b.aim, off: b.off, netted: b.netted, load: b.load, heat: b.heat) } else { b.alive = false; return } }
        // It follows the unit it goes with, on ground that bears it.
        let to = inside(c, stand(c.units[b.host], b.off)) - b.at, far = simd_length(to)
        if far > 12 { let next = b.at + to / far * min(far, 7 * dt); if c.field.going[c.field.index(next)] > 0 { b.at = next } else { let round = b.at + (u.report.at - b.at) * 0.02; if c.field.going[c.field.index(round)] > 0 || far > 160 { b.at = round } } }
        if (s.ticks + k) % 16 == 0, c.units.contains(where: { $0.side != b.side && $0.heads >= 3 && !$0.phantom && simd_distance_squared($0.report.at, b.at) < 26 * 26 }) { b.alive = false; b.heat = 1; return }
        b.load -= dt
        b.heat = max(b.heat - dt * 0.12, 0)
        guard b.kind != .jammer, c.victor == nil || c.victor == b.side else { return }
        var best: Float = 0, foe: Flyer?
        for f in s.flyers where f.side != b.side && f.flies && f.craft != .quadcopter && !(b.kind == .archie && f.craft == .spyDrone) {
            let far = simd_distance(f.now.at, b.at)
            if far < b.reach, !(b.kind == .missiles && (f.now.lift < 26 || f.craft == .loiterer)) { let w = (1.2 - far / b.reach) * (f.craft == .heavyBomber || f.craft == .strategicBomber ? 1.3 : 1); if w > best { (best, foe) = (w, f) } }
        }
        guard let foe else { return }
        let d = foe.now.at + foe.now.go * 0.5 - b.at, want = Skies.unit(d)
        b.aim = Skies.unit(b.aim + want * 0.45, or: want)
        guard b.load <= 0, simd_dot(b.aim, want) > 0.9 else { return }
        if b.kind == .missiles {
            b.load = s.dice.uniform(5, 9)
            b.heat = 1
            var p = Pose(at: b.at)
            (p.head, p.go) = (atan2(want.y, want.x), want * 120)
            missile(at: foe.id, from: p, side: b.side, sure: foe.craft == .strategicBomber || foe.craft == .spyDrone ? 0.2 : 0.27)
        } else {
            b.load = s.dice.uniform(0.35, 0.75)
            s.spent[b.side] += purse.flak
            b.heat = min(b.heat + 0.25, 1)
            let last = 0.35 + foe.now.lift / 900, near = foe.now.at + foe.now.go * last + SIMD2(s.dice.normal(), s.dice.normal()) * (16 + 0.03 * foe.now.pace), slow = foe.now.pace < 90
            puffs.append(Puff(kind: .tracer, a: b.at + b.aim * 6, b: near, lift: SIMD2(4, foe.now.lift), side: b.side, size: 0.8))
            puffs.append(Puff(kind: .tuft, a: near, b: c.field.wind, lift: SIMD2(repeating: foe.now.lift), side: b.side, size: s.dice.uniform(0.8, 1.3), when: last / dt))
            if let k = index(foe.id), simd_distance(near, foe.now.at + foe.now.go * last) < (foe.craft == .heavyBomber ? 24 : 17), s.dice.uniform() < (slow ? 0.45 : 0.6) { hurt(k, s.dice.uniform(0.2, 0.55)) }
        }
    }
}

enum Drops {
    /// Seconds a bomb takes to come down from so high: longer than it would, so that whoever looks on can see it go.
    static func fall(_ lift: Float) -> Float { 0.35 + (lift / 78).squareRoot() }
}
