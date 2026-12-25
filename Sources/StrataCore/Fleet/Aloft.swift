import Foundation
import simd

/// Aircraft that take off together, for one errand.
struct Sortie: Codable {
    enum Errand: UInt8, Codable { case patrol, strike, search, hunt }
    let side: Int, errand: Errand, home: Int
    /// How many are still on deck, of which kinds; when the next goes, and when those aloft set out.
    var fighters: Int, bombers: Int, torpedoes: Int, next: Float, leaves: Float
    var to: SIMD2<Float>, target = -1, sent = 0
    /// The bend of the way they are to go by, until they are round it.
    var via: SIMD2<Float>?
}

extension Armada {
    private static let deck: Float = 0.32
    /// What each kind flies at, and how fast it turns.
    private func pace(_ k: Runner.Kind) -> (Float, Float) {
        switch k {
        case .fighter: return (era == .jets ? 84 : 62, 1.9)
        case .bomber: return (50, 1.2)
        case .torpedoBomber: return (45, 1.1)
        case .jet: return (78, 1.2)
        case .helicopter: return (30, 1.6)
        case .spy: return (era == .worldWar ? 54 : 34, 1.0)
        case .missile: return (72, 1.5)
        case .interceptor: return (165, 7)
        default: return (25, 0)
        }
    }
    mutating func send(_ s: Sortie) { sorties.append(s) }

    /// All that flies or runs under water.
    mutating func fly(_ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        for k in sorties.indices where sorties[k].fighters + sorties[k].bombers + sorties[k].torpedoes > 0 && sorties[k].next <= clock {
            let s = sorties[k], h = s.home
            guard afloat(h), ships[h].hull > 0.3 * rig(h).hull, ships[h].fire < 0.6, s.errand == .search || s.errand == .hunt || ships[h].wing > 0 else { (sorties[k].fighters, sorties[k].bombers, sorties[k].torpedoes) = (0, 0, 0); continue }
            let kind: Runner.Kind = s.errand == .search ? .spy : s.errand == .hunt ? .helicopter : s.fighters > 0 ? .fighter : s.bombers > 0 ? (era == .jets ? .jet : .bomber) : .torpedoBomber
            if s.fighters > 0 { sorties[k].fighters -= 1 } else if s.bombers > 0 { sorties[k].bombers -= 1 } else { sorties[k].torpedoes -= 1 }
            sorties[k].next = clock + Armada.deck
            if s.errand != .search, s.errand != .hunt { ships[h].wing -= 1 }
            let a = ships[h]
            run(Runner(kind: kind, side: UInt8(s.side), phase: .climbs, group: UInt8(k % 256), at: a.at + heading(a.head) * rig(h).long * 0.4, was: a.at, head: a.head, speed: 16, from: Int16(h), target: Int16(s.target), to: s.to,
                       left: s.errand == .patrol ? 95 : s.errand == .hunt ? 9999 : 130, born: clock, start: a.at, seed: UInt16(s.sent)))
            sorties[k].sent += 1
            if s.sent % 4 == 0 { hear(era == .jets ? .jet : era == .drones ? .drone : .propeller, a.at, sea, 0.5) }
        }
        // The first of each errand still in the air leads it.
        var leads = [Int](repeating: -1, count: 256)
        for (j, r) in runners.enumerated() where r.kind.rawValue >= Runner.Kind.fighter.rawValue && leads[Int(r.group)] < 0 { leads[Int(r.group)] = j }
        for j in runners.indices where runners[j].kind != .none {
            runners[j].was = runners[j].at
            runners[j].headed = runners[j].head
            guard runners[j].born <= clock else { continue }
            runners[j].left -= dt
            switch runners[j].kind {
            case .torpedo: swims(j, sea, rigs, dt)
            case .missile: homes(j, sea, rigs, dt)
            case .interceptor: chases(j, sea, dt)
            default: wings(j, leads, sea, rigs, dt)
            }
        }
    }
    private mutating func on(_ j: Int, _ way: Float?, _ dt: Float, _ share: Float = 1) {
        let (fast, turns) = pace(runners[j].kind)
        runners[j].speed += (fast * share - runners[j].speed) * min(dt * 1.6, 1)
        if let way { runners[j].head += min(max(turn(runners[j].head, way), -turns * dt), turns * dt) }
        runners[j].at += heading(runners[j].head) * runners[j].speed * dt
        runners[j].trail += runners[j].speed * dt
    }

    private mutating func swims(_ j: Int, _ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        let r = runners[j]
        runners[j].at += heading(r.head) * r.speed * dt
        if r.left <= 0 || sea.depth(at: r.at) < 0.06 { runners[j].kind = .none; return }
        guard clock - r.born > 1.2 else { return }
        for i in ships.indices where ships[i].state != .gone && Int(r.from) != i && ships[i].side != r.side && ships[i].under < 0.5 {
            let d = runners[j].at - ships[i].at, rig = rigs[Int(ships[i].rig)], h = heading(ships[i].head)
            guard abs(simd_dot(d, h)) < rig.long * 0.5, abs(simd_dot(d, leftOf(h))) < rig.wide * 0.5 + r.speed * dt else { continue }
            ships[i].hull -= 0.5 * dice.uniform(0.6, 1.3)
            ships[i].drive *= 0.6
            bang(.plume, runners[j].at, 21, side: Int(r.side))
            admirals[Int(r.side)].hits += 1
            hear(.bomb, runners[j].at, sea, 0.9)
            runners[j].kind = .none
            return
        }
    }

    private mutating func homes(_ j: Int, _ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        let r = runners[j]
        if r.phase == .climbs, clock - r.born > 0.9 { runners[j].phase = .goes }
        var to = r.to
        let t = Int(r.target)
        if t >= 0, afloat(t), clock - ships[t].heard < 3 || simd_distance(ships[t].at, r.at) < 120 {
            to = ships[t].at
            runners[j].to = to
            let far = simd_distance(to, r.at)
            if far < 75, r.armed {
                // Chaff, decoys and jamming have one chance at it.
                runners[j].armed = false
                bang(.flak, ships[t].at + leftOf(heading(ships[t].head)) * (dice.uniform() < 0.5 ? 1 : -1) * dice.uniform(14, 24), 7)
                if dice.uniform() < 0.24 { runners[j].target = -1; runners[j].to = r.at + heading(r.head + dice.uniform(-0.6, 0.6)) * 200; runners[j].left = 1.8 }
            }
            if far < max(rigs[Int(ships[t].rig)].wide * 0.6, 6) {
                ships[t].hull -= 0.34 * dice.uniform(0.7, 1.35)
                ships[t].fire = min(ships[t].fire + 0.35, 1)
                ships[t].drive *= 0.75
                bang(.burst, r.at, 15, side: Int(r.side), way: heading(r.head))
                bang(.magazine, r.at, 15, side: Int(r.side))
                hear(.bomb, r.at, sea, 1)
                runners[j].kind = .none
                return
            }
        } else if simd_distance(to, r.at) < 90 {
            // Nobody there any more: on it goes, and falls.
            (runners[j].target, runners[j].to, runners[j].left) = (-1, r.at + heading(r.head) * 400, min(r.left, 2.4))
        }
        if r.left <= 0 { bang(.splash, r.at, 8); runners[j].kind = .none; return }
        on(j, r.phase == .climbs ? nil : bearing(to - r.at) + 0.10 * sin(clock * 1.1 + Float(r.seed % 7)), dt, r.phase == .climbs ? 0.5 : 1)
        if !dream { smoke(.steam, runners[j].at - heading(r.head) * 3, 1.7, life: 4.5, drift: heading(r.head) * runners[j].speed * dt / Armada.reach) }
    }
    private mutating func chases(_ j: Int, _ sea: Sea, _ dt: Float) {
        let r = runners[j], t = Int(r.target)
        guard r.left > 0, t >= 0, t < runners.count, runners[t].kind != .none, runners[t].side != r.side else { runners[j].kind = .none; bang(.flak, r.at, 3); return }
        let e = runners[t], d = e.at + heading(e.head) * e.speed * simd_distance(e.at, r.at) / 190 - r.at
        on(j, bearing(d), dt)
        if !dream { smoke(.steam, runners[j].at, 1.2, life: 2.6, drift: heading(r.head) * runners[j].speed * dt / Armada.reach) }
        if simd_distance(runners[j].at, e.at) < 9 {
            runners[j].kind = .none
            if dice.uniform() < 0.62 { fell(t, sea) } else { bang(.flak, r.at, 6) }
        }
    }

    private mutating func wings(_ j: Int, _ leads: [Int], _ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        let r = runners[j], g = Int(r.group), s = sorties.indices.contains(g) ? sorties[g] : sorties[0], lead = leads[g], home = Int(r.from), base = ships[home].at
        // Who has fuel for the way home and no more turns back; who has no deck to go to comes down in the sea.
        if r.left < 0 {
            if r.kind != .spy || era == .worldWar { bang(.splash, r.at, 6); admirals[Int(r.side)].downed += 1 }
            runners[j].kind = .none
            return
        }
        let slot = Int(r.seed), wing = SIMD2(-Float((slot + 1) / 2 % 5) * 7 - Float(slot / 10) * 9, Float((slot + 1) / 2 % 5) * 7 * (slot % 2 == 0 ? 1 : -1) + Float(slot / 10 % 3 - 1) * 3)
        switch r.phase {
        case .climbs:
            on(j, nil, dt)
            if clock - r.born > 1.3 { runners[j].phase = s.errand == .patrol || s.errand == .hunt ? .circles : s.errand == .search ? .goes : .forms }
        case .forms:
            let a = clock * 1.1 + Float(slot) * 0.23
            on(j, bearing(base + heading(a) * (34 + Float(slot % 3) * 9) - r.at), dt, 0.8)
            if clock > s.leaves { runners[j].phase = .goes }
        case .circles:
            if s.errand == .hunt { dips(j, sea, rigs, dt); return }
            if let e = prey(j, 190) { duel(j, e, sea, dt); return }
            // Round and round the ships it guards.
            let a = bearing(r.at - base), reach: Float = 78 + Float(slot % 4) * 13
            on(j, bearing(base + heading(a + 0.5) * reach - r.at), dt, 0.85)
            if r.left < 25 { runners[j].phase = .returns }
        case .goes:
            if s.errand == .search { searches(j, sea, dt); return }
            if r.kind == .fighter, let e = prey(j, 75) { duel(j, e, sea, dt); return }
            if j == lead || lead < 0 {
                if let v = s.via {
                    if simd_distance(v, r.at) < 70 || simd_dot(v - r.at, s.to - v) < 0 { sorties[g].via = nil } else { on(j, bearing(v - r.at), dt, 0.92); return }
                }
                // It makes for where they were last seen, and corrects itself as more is known.
                var to = s.to
                if s.target >= 0, clock - ships[s.target].heard < 20 { to = ships[s.target].known; sorties[g].to = to }
                on(j, bearing(to - r.at), dt, 0.92)
                if simd_distance(to, r.at) < (r.kind == .jet || s.fighters < 0 ? 235 : 135) {
                    if find(j, r.at, era == .jets ? 330 : 210) != nil { for k in runners.indices where runners[k].kind.rawValue >= Runner.Kind.fighter.rawValue && Int(runners[k].group) == g && runners[k].phase == .goes { runners[k].phase = .attacks; runners[k].target = Int16(find(k, r.at, era == .jets ? 330 : 210, k % 3) ?? -1) } }
                    else if simd_distance(to, r.at) < 20 {
                        // Empty sea: a wider look round, then home.
                        if r.left < 60 { runners[j].phase = .returns } else { sorties[g].to = r.at + heading(r.head + 1.4) * 170; sorties[g].target = -1 }
                    }
                }
            } else {
                let l = runners[lead], spot = l.at + heading(l.head) * wing.x + leftOf(heading(l.head)) * wing.y, off = spot - r.at
                if l.phase == .returns { runners[j].phase = .returns }
                on(j, simd_length(off) > 26 ? bearing(off) : bearing(heading(l.head) * 22 + off), dt, min(max(0.92 + simd_dot(off, heading(l.head)) * 0.02, 0.7), 1.25))
            }
        case .attacks:
            if r.kind == .fighter { if let e = prey(j, 130) { duel(j, e, sea, dt) } else { let a = clock * 1.3 + Float(slot); on(j, bearing(s.to + heading(a) * 60 - r.at), dt); if r.left < 70 { runners[j].phase = .returns } }; return }
            let t = Int(r.target)
            guard t >= 0, afloat(t), r.armed else { if r.armed, let e = find(j, r.at, 260) { runners[j].target = Int16(e) } else { runners[j].phase = .returns }; on(j, nil, dt); return }
            let e = ships[t], its = heading(e.head), far = simd_distance(e.at, r.at)
            switch r.kind {
            case .bomber:
                on(j, bearing(e.at + its * e.speed * far / 50 - r.at), dt, far < 60 ? 1.35 : 1)
                if far < 9 {
                    runners[j].armed = false
                    // The dive is straight down; most bombs still fall beside a ship that turns.
                    if dice.uniform() < 0.34 + 0.14 * (1 - min(e.speed / rigs[Int(e.rig)].speed, 1)) {
                        ships[t].hull -= 0.17 * dice.uniform(0.6, 1.4)
                        ships[t].fire = min(ships[t].fire + 0.24, 1)
                        bang(.burst, e.at + its * dice.uniform(-0.3, 0.3) * rigs[Int(e.rig)].long, 11, side: Int(r.side))
                        hear(.bomb, e.at, sea, 0.8)
                        // A deck full of armed aircraft is the worst place for one.
                        if ships[t].wing > 6, dice.uniform() < 0.18 { ships[t].hull -= 0.35; ships[t].fire = 1; ships[t].wing /= 3; bang(.magazine, e.at, 34, side: Int(e.side)) }
                    } else { bang(.splash, e.at + SIMD2(dice.normal(), dice.normal()) * 13, 14, side: Int(r.side)); hear(.splash, e.at, sea, 0.6) }
                }
            case .torpedoBomber:
                // Low, from abeam, and close.
                let side: Float = simd_dot(r.at - e.at, leftOf(its)) > 0 ? 1 : -1, stand = e.at + leftOf(its) * side * 100 + its * 30, abeam = abs(simd_dot(simd_normalize(r.at - e.at + SIMD2(1e-3, 0)), leftOf(its))) > 0.7
                on(j, bearing((abeam || far > 170 && far < 100 ? e.at + its * e.speed * far / 26 : stand) - r.at), dt, 0.85)
                if abeam, far < 78, abs(turn(r.head, bearing(e.at - r.at))) < 0.5 {
                    runners[j].armed = false
                    run(Runner(kind: .torpedo, side: r.side, phase: .goes, at: r.at, was: r.at, head: bearing(e.at + its * e.speed * far / 27 - r.at), speed: 27, from: r.from, target: r.target, left: 5.5, born: clock, start: r.at))
                    bang(.splash, r.at, 4)
                }
            default:
                on(j, bearing(e.at - r.at), dt)
                if far < 215, r.armed {
                    runners[j].armed = false
                    for k in 0..<2 { run(Runner(kind: .missile, side: r.side, phase: .climbs, at: r.at, was: r.at, head: r.head + (k == 0 ? 0.25 : -0.25), speed: 90, from: r.from, target: r.target, to: e.at, left: 7, born: clock + Float(k) * 0.3, start: r.at, seed: UInt16(k))) }
                    hear(.launch, r.at, sea, 0.7)
                }
            }
        case .returns:
            // Its own deck, or any other of its side's.
            var deck = home
            if !afloat(home) || ships[home].fire > 0.6 { deck = ships.indices.first { ships[$0].side == r.side && rigs[Int(ships[$0].rig)].wing > 0 && fights($0) } ?? home }
            runners[j].from = Int16(deck)
            on(j, bearing(ships[deck].at - r.at), dt, simd_distance(ships[deck].at, r.at) < 60 ? 0.6 : 1)
            if simd_distance(ships[deck].at, r.at) < 9, afloat(deck) { runners[j].kind = .none; ships[deck].wing += 1 }
        }
    }
    /// The dearest enemy ship within reach of a place, or the next to it.
    private func find(_ j: Int, _ at: SIMD2<Float>, _ reach: Float, _ skip: Int = 0) -> Int? {
        let rigs = navy.rigs, missiles = runners[j].kind == .jet, all = ships.indices.filter { ships[$0].side != runners[j].side && fights($0) && !(missiles && overdone($0, runners[j].side)) && ships[$0].under < 0.5 && simd_distance(ships[$0].at, at) < reach }.sorted { (-rigs[Int(ships[$0].rig)].worth, $0) < (-rigs[Int(ships[$1].rig)].worth, $1) }
        return all.isEmpty ? nil : all[min(skip, all.count - 1)]
    }
    private func prey(_ j: Int, _ reach: Float) -> Int? {
        var best = reach, found: Int?
        for (k, r) in runners.enumerated() where r.side != runners[j].side && r.kind.rawValue >= Runner.Kind.fighter.rawValue && r.phase != .climbs { let d = simd_distance(r.at, runners[j].at); if d < best { (best, found) = (d, k) } }
        return found
    }
    /// One aircraft after another.
    private mutating func duel(_ j: Int, _ e: Int, _ sea: Sea, _ dt: Float) {
        let r = runners[j], t = runners[e], far = simd_distance(r.at, t.at)
        on(j, bearing(t.at + heading(t.head) * t.speed * far / 90 - r.at), dt, 1.05)
        if era == .jets {
            if far < 120, dice.uniform() < dt * 0.5 { run(Runner(kind: .interceptor, side: r.side, phase: .goes, at: r.at, was: r.at, head: r.head, speed: 100, from: r.from, target: Int16(e), left: 2.6, born: clock, start: r.at)) }
        } else if far < 15, abs(turn(r.head, bearing(t.at - r.at))) < 0.6 {
            if !dream, (n + j) % 5 == 0 { shots.append(Shot(from: r.at, to: t.at + SIMD2(dice.normal(), dice.normal()) * 3, born: clock, lands: clock + 0.08, power: 0, side: r.side, kind: .flak, by: -1)) }
            if dice.uniform() < dt * (t.kind == .fighter ? 0.45 : 0.75) { fell(e, sea) }
        }
        if r.left < 30 { runners[j].phase = .returns }
    }
    /// Out along a bearing of its own, and back.
    private mutating func searches(_ j: Int, _ sea: Sea, _ dt: Float) {
        let r = runners[j]
        if era == .worldWar, simd_distance(r.to, r.at) < 30 || !sea.inside(r.at, 8) { runners[j].phase = .returns }
        if era != .worldWar, simd_distance(r.to, r.at) < 70 {
            // It stays, and goes round whatever it has found.
            let a = bearing(r.at - r.to)
            on(j, bearing(r.to + heading(a + 0.6) * 60 - r.at), dt, 0.8)
            if let e = nearest(Int(r.from), 9999), simd_distance(ships[e].at, r.to) < 260 { runners[j].to += (ships[e].at - r.to) * min(dt * 0.2, 1) }
            return
        }
        on(j, bearing(r.to - r.at), dt)
    }
    /// A helicopter listens under water at one place after another, and drops on what it hears.
    private mutating func dips(_ j: Int, _ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        let r = runners[j], base = ships[Int(r.from)]
        guard afloat(Int(r.from)) else { runners[j].left = min(r.left, 8); on(j, nil, dt); return }
        if let u = ships.indices.first(where: { ships[$0].side != r.side && fights($0) && ships[$0].under > 0.5 && simd_distance(ships[$0].at, r.at) < 80 }) {
            let far = simd_distance(ships[u].at, r.at)
            ships[u].seen = 1
            (ships[u].known, ships[u].heard) = (ships[u].at, clock)
            on(j, bearing(ships[u].at - r.at), dt, far < 12 ? 0.2 : 0.9)
            if far < 12, dice.uniform() < dt * 0.5 { ships[u].hull -= 0.16; bang(.plume, ships[u].at + SIMD2(dice.normal(), dice.normal()) * 6, 12, side: Int(r.side)); hear(.bomb, r.at, sea, 0.6) }
            return
        }
        let stop = Int(clock / 11) &+ Int(r.seed) * 5, a = Float((stop &* 7919 &+ j &* 31) % 360) * .pi / 180, spot = base.at + heading(a) * (70 + Float((stop &* 104_729) % 60)), far = simd_distance(spot, r.at)
        on(j, far > 6 ? bearing(spot - r.at) : nil, dt, min(far / 30, 0.9))
    }
}
