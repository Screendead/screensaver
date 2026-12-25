import Foundation
import simd

extension Armada {
    /// Everything that fires does so when it bears.
    mutating func gunnery(_ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        for i in ships.indices where fights(i) && ships[i].under < 1.5 {
            let rig = rigs[Int(ships[i].rig)]
            ships[i].load -= dt
            for k in 0..<rig.guns.count {
                let g = rig.guns[k]
                switch g.kind {
                case .broadside: broadside(i, rig, g, sea, rigs)
                case .arrows: if ships[i].load[k] <= 0 { arrows(i, k, g, sea) }
                case .turret, .quick: shell(i, k, rig, g, sea, rigs, dt, main: k == 0)
                case .torpedo: if ships[i].load[k] <= 0, ships[i].stock > 0 { torpedo(i, k, rig, g, sea, rigs) }
                case .flak: if ships[i].load[k] <= 0 { flak(i, k, g, sea) }
                case .shield: if ships[i].load[k] <= 0 { intercept(i, k, g, sea) }
                case .missile: if ships[i].load[k] <= 0, ships[i].stock > 0 { launch(i, k, rig, g, sea, rigs) }
                }
            }
        }
    }

    private mutating func arrows(_ i: Int, _ k: Int, _ g: Gun, _ sea: Sea) {
        ships[i].load[k] = 0.4
        guard ships[i].crew > 0.25, let t = nearest(i, g.range) else { return }
        let a = ships[i], e = ships[t], far = simd_distance(a.at, e.at), rig = rigs(i)
        ships[i].load[k] = g.load * dice.uniform(0.8, 1.25)
        let many = dream ? 1 : g.shots
        for s in 0..<many {
            let from = a.at + heading(a.head) * rig.long * dice.uniform(-0.35, 0.35), flight = far / g.speed + 0.25
            let to = e.at + heading(e.head) * (e.speed * flight + rigs(t).long * dice.uniform(-0.42, 0.42)) + SIMD2(dice.normal(), dice.normal()) * g.spread * far / g.range
            let late = Float(s) / Float(many) * 0.5
            shots.append(Shot(from: from, to: to, born: clock + late, lands: clock + late + flight, power: g.power * a.crew * (dream ? Float(g.shots) : 1), side: a.side, kind: .arrows, by: Int16(i)))
        }
        if (n + i) % 5 == 0 { hear(.arrows, a.at, sea, 0.3, 20) }
    }
    @inline(__always) private func rigs(_ i: Int) -> Rig { rig(i) }

    /// Whether a friend stands in the way.
    private func masked(_ i: Int, _ to: SIMD2<Float>, _ rigs: [Rig]) -> Bool {
        let from = ships[i].at, d = to - from, far = simd_length(d), u = d / max(far, 1)
        for j in ships.indices where j != i && ships[j].side == ships[i].side && afloat(j) {
            let o = ships[j].at - from, x = simd_dot(o, u)
            if x > 0, x < far, abs(simd_dot(o, leftOf(u))) < rigs[Int(ships[j].rig)].long * 0.38 { return true }
        }
        return false
    }

    /// A whole side of guns, that go off one after another from the bow aft.
    private mutating func broadside(_ i: Int, _ rig: Rig, _ g: Gun, _ sea: Sea, _ rigs: [Rig]) {
        guard ships[i].crew > 0.2 else { return }
        for (k, side) in [(0, Float(1)), (1, Float(-1))] where ships[i].load[k] <= 0 {
            ships[i].load[k] = 0.5
            let a = ships[i], way = heading(a.head), out = leftOf(way) * side
            var best = g.range, found: Int?
            for j in ships.indices where ships[j].side != a.side && fights(j) {
                let d = ships[j].at - a.at, far = simd_length(d)
                if far < best, simd_dot(d, out) > 0.80 * far { (best, found) = (far, j) }
            }
            // It holds its fire until it is worth a broadside, but not for ever.
            guard let t = found, best < g.range * 0.86 || a.found > 2, !masked(i, ships[t].at, rigs) else { ships[i].found += 0.5; continue }
            let e = ships[t]
            ships[i].found = 0
            ships[i].heat = 1
            ships[i].aim = bearing(out)
            ships[i].load[k] = g.load * dice.uniform(0.85, 1.2) / (0.45 + 0.55 * min(a.crew, 1))
            let many = dream ? 3 : g.shots, worth = g.power * Float(g.shots) / Float(many)
            for s in 0..<many {
                let x = 0.42 - 0.84 * Float(s) / Float(max(many - 1, 1)), late = Float(s) / Float(many) * 1.5 + dice.uniform(0, 0.08), from = a.at + way * (x * rig.long + a.speed * late) + out * rig.wide * 0.5
                // A shot along the whole length of her does the most harm.
                let flight = best / g.speed + 0.1, to = e.at + heading(e.head) * (e.speed * (late + flight) + rigs[Int(e.rig)].long * dice.uniform(-0.45, 0.45)) + SIMD2(dice.normal(), dice.normal()) * g.spread * (0.4 + best / g.range)
                shots.append(Shot(from: from, to: to + simd_normalize(to - from) * dice.uniform(0, 5), born: clock + late, lands: clock + late + flight, power: worth, side: a.side, kind: .broadside, by: Int16(i)))
                if !dream {
                    bang(.muzzle, from, 11, side: Int(a.side), way: out, late: late / haste)
                    puffs[puff] = Puff(at: from + out * 3, drift: out * dice.uniform(11, 19) + way * a.speed * haste * 0.5, born: time + late / haste, life: dice.uniform(16, 30), size: dice.uniform(7, 11), kind: Puff.Kind.powder.rawValue)
                    puff = (puff + 1) % puffs.count
                }
            }
            hear(.cannon, a.at, sea, 0.9, Float(g.shots))
        }
    }

    /// Guns that turn: they find the range salvo by salvo, and lose it when the enemy turns or smoke comes between.
    private mutating func shell(_ i: Int, _ k: Int, _ rig: Rig, _ g: Gun, _ sea: Sea, _ rigs: [Rig], _ dt: Float, main: Bool) {
        if main || (n + i) % 10 == 0 {
            var t = Int(ships[i].target)
            if t < 0 || !fights(t) || ships[t].under > 0.5 || ships[t].side == ships[i].side || (n + i) % 60 == 0 || simd_distance(ships[t].at, ships[i].at) > g.range {
                var best: Float = 1e9, found = -1
                for j in ships.indices where ships[j].side != ships[i].side && fights(j) && ships[j].seen > 0.25 && ships[j].under < 0.5 {
                    let d = simd_distance(ships[j].at, ships[i].at)
                    guard d < g.range else { continue }
                    // Great guns are for great ships; and a line shares its enemies out.
                    let score = d * (g.kind == .turret && rigs[Int(ships[j].rig)].worth < 0.5 ? 2.4 : 1) + (t == j ? -90 : 0) + 34 * abs(Float(ships[j].berth) - Float(ships[i].berth))
                    if score < best, !sea.hides(ships[i].at, ships[j].at) { (best, found) = (score, j) }
                }
                if found != t { ships[i].found = 0 }
                t = found
                ships[i].target = Int32(t)
            }
        }
        let t = Int(ships[i].target)
        guard t >= 0, fights(t) else {
            if main { ships[i].aim += min(max(turn(ships[i].aim, ships[i].head), -0.3 * dt), 0.3 * dt) }
            return
        }
        let a = ships[i], e = ships[t], d = e.at - a.at, far = simd_length(d), want = bearing(d), off = turn(a.aim, want)
        ships[i].aim += min(max(off, -0.5 * dt), 0.5 * dt)
        guard ships[i].load[k] <= 0, far < g.range, abs(off) < 0.08 else { return }
        if screened(a.at, e.at) { ships[i].load[k] = 1; ships[i].found = max(a.found - 0.3, 0); return }
        // End on only half of them bear.
        let bears = abs(simd_dot(heading(a.head), d / max(far, 1))), many = max(Int((Float(g.shots) * (bears > 0.88 ? 0.5 : 1)).rounded()), 1)
        ships[i].load[k] = g.load * dice.uniform(0.9, 1.15)
        ships[i].found += 1
        ships[i].heat = 1
        let found = a.found, u = d / max(far, 1), flight = far / g.speed + 0.2, off_ = g.spread * (0.3 + 0.7 * far / g.range), long = dice.normal() * off_ * 0.9 / (1 + found * 0.7), wide = dice.normal() * off_ * 0.35 / (1 + found * 0.7)
        let lead = e.at + heading(e.head) * e.speed * flight
        for s in 0..<many {
            let to = lead + u * (long + dice.normal() * max(off_ * 0.33, 7)) + leftOf(u) * (wide + dice.normal() * max(off_ * 0.13, 4)), late = Float(s) * (g.kind == .turret ? 0.05 : 0.12)
            let from = a.at + heading(a.head) * (rig.long * (0.36 - 0.72 * Float(s) / Float(max(many - 1, 1)))) * (many > 1 ? 0.8 : 0) + heading(a.aim) * rig.wide * 0.8
            shots.append(Shot(from: from, to: to, born: clock + late, lands: clock + late + flight, power: g.power, side: a.side, kind: g.kind, by: Int16(i)))
            bang(.muzzle, from, g.kind == .turret ? 13 : 5, side: Int(a.side), way: heading(ships[i].aim), late: late / haste)
            if g.kind == .turret, !dream { smoke(.cordite, from + heading(a.aim) * 5, dice.uniform(6, 9), life: dice.uniform(5, 9), drift: heading(a.aim) * dice.uniform(8, 16)) }
        }
        hear(g.kind == .turret ? .gun : .cannon, a.at, sea, g.kind == .turret ? 1 : 0.4, Float(many))
    }
    /// Whether a bank of smoke lies between.
    func screened(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        let d = b - a, l = max(simd_length_squared(d), 1), hour = hour
        for s in screens {
            let old = hour - s.born, r = 9 + min(old, 14) * 0.9, x = min(max(simd_dot(s.at - a, d) / l, 0), 1)
            if x > 0.03, x < 0.97, simd_distance_squared(s.at, a + d * x) < r * r { return true }
        }
        return false
    }

    private mutating func torpedo(_ i: Int, _ k: Int, _ rig: Rig, _ g: Gun, _ sea: Sea, _ rigs: [Rig]) {
        ships[i].load[k] = 0.6
        let a = ships[i]
        guard squads[Int(a.squad)].order.act == .dash || squads[Int(a.squad)].duty == .hunters || rig.dives || era == .worldWar else { return }
        var best = g.range, found: Int?
        for j in ships.indices where ships[j].side != a.side && fights(j) && rigs[Int(ships[j].rig)].worth > 0.3 { let d = simd_distance(ships[j].at, a.at); if d < best { (best, found) = (d, j) } }
        guard let t = found else { return }
        let e = ships[t], to = e.at + heading(e.head) * e.speed * best / g.speed, way = bearing(to - a.at)
        ships[i].load[k] = g.load
        ships[i].stock -= 1
        ships[i].heat = max(a.heat, 0.4)
        for s in 0..<g.shots {
            run(Runner(kind: .torpedo, side: a.side, phase: .goes, at: a.at, was: a.at, head: way + (Float(s) - Float(g.shots - 1) / 2) * g.spread, speed: g.speed, from: Int16(i), target: Int16(t), left: g.range * 1.25 / g.speed, born: clock + Float(s) * 0.4, start: a.at, seed: UInt16(dice.below(60000))))
        }
        hear(.splash, a.at, sea, 0.4)
    }
    /// A torpedo or a missile, an aircraft: it takes the first empty place there is.
    @discardableResult mutating func run(_ r: Runner) -> Int {
        if let k = runners.firstIndex(where: { $0.kind == .none }) { runners[k] = r; return k }
        runners.append(r)
        return runners.count - 1
    }

    private mutating func flak(_ i: Int, _ k: Int, _ g: Gun, _ sea: Sea) {
        ships[i].load[k] = g.load
        let a = ships[i]
        var best = g.range, found: Int?
        for (j, r) in runners.enumerated() where r.kind != .none && r.side != a.side && r.kind != .torpedo && r.kind != .interceptor && r.phase != .climbs && (era != .drones || r.kind == .missile) { let d = simd_distance(r.at, a.at); if d < best { (best, found) = (d, j) } }
        // Close to, the same guns are for boats.
        if found == nil, era == .drones || era == .jets {
            guard let t = nearest(i, g.range * 0.95), rig(t).bomb > 0 else { return }
            ships[i].heat = max(a.heat, 0.7)
            let e = ships[t], hit = dice.uniform() < g.power * max(beat / g.load, 1) * (1.3 - simd_distance(e.at, a.at) / g.range)
            tracer(a, e.at + SIMD2(dice.normal(), dice.normal()) * (hit ? 1 : g.spread), g)
            if hit { ships[t].hull -= 0.05 }
            if (n + i) % 4 == 0 { hear(.automatic, a.at, sea, 0.5) }
            return
        }
        guard let j = found else { return }
        let r = runners[j], fast = r.kind == .missile
        ships[i].heat = max(a.heat, 0.5)
        if era == .worldWar {
            bang(.flak, r.at + heading(r.head) * r.speed * 0.15 + SIMD2(dice.normal(), dice.normal()) * g.spread, 5)
            if (n + i) % 3 == 0 { hear(.gun, a.at, sea, 0.3) }
        } else { tracer(a, r.at + SIMD2(dice.normal(), dice.normal()) * g.spread, g); if (n + i) % 4 == 0 { hear(.automatic, a.at, sea, 0.5) } }
        if dice.uniform() < g.power * max(beat / g.load, 1) * (fast ? 0.8 : 1) * (1.2 - best / g.range) { fell(j, sea) }
    }
    private mutating func tracer(_ a: Ship, _ to: SIMD2<Float>, _ g: Gun) {
        if !dream { shots.append(Shot(from: a.at, to: to, born: clock, lands: clock + simd_distance(a.at, to) / g.speed, power: 0, side: a.side, kind: .flak, by: -1)) }
    }
    /// Something that flew is no more.
    mutating func fell(_ j: Int, _ sea: Sea) {
        let r = runners[j]
        bang(r.kind == .missile ? .burst : .hit, r.at, r.kind == .missile ? 7 : 6, side: Int(r.side), way: heading(r.head))
        if r.kind != .missile, r.kind != .spy {
            for k in 0..<4 { smoke(.fire, r.at + heading(r.head) * Float(k) * 3, 2.5 + Float(k) * 0.5, life: 6) }
            bang(.splash, r.at + heading(r.head) * 12, 6, late: 0.5)
            admirals[Int(r.side)].downed += 1
        }
        runners[j].kind = .none
    }

    private mutating func intercept(_ i: Int, _ k: Int, _ g: Gun, _ sea: Sea) {
        ships[i].load[k] = 0.25
        let a = ships[i]
        // One at each, or two while there are plenty: a fleet's ships tell each other which they take.
        var best = g.range, found: Int?
        for (j, r) in runners.enumerated() where r.kind != .none && r.side != a.side && (r.kind == .missile || r.kind == .jet || r.kind == .spy || r.kind == .helicopter) {
            let d = simd_distance(r.at, a.at)
            guard d < best, !runners.contains(where: { $0.kind == .interceptor && $0.side == a.side && Int($0.target) == j }) else { continue }
            (best, found) = (d, j)
        }
        guard let j = found else { return }
        ships[i].load[k] = g.load * dice.uniform(0.8, 1.3)
        ships[i].heat = 1
        run(Runner(kind: .interceptor, side: a.side, phase: .goes, at: a.at, was: a.at, head: bearing(runners[j].at - a.at) + dice.uniform(-0.5, 0.5), speed: g.speed * 0.4, from: Int16(i), target: Int16(j), left: 5, born: clock, start: a.at, seed: UInt16(dice.below(60000))))
        bang(.launch, a.at, 6, side: Int(a.side))
        hear(.launch, a.at, sea, 0.6)
    }
    private mutating func launch(_ i: Int, _ k: Int, _ rig: Rig, _ g: Gun, _ sea: Sea, _ rigs: [Rig]) {
        ships[i].load[k] = 0.8
        let a = ships[i], me = admirals[Int(a.side)]
        guard me.fires <= clock, a.under < 1.5 else { return }
        // What it has seen is what it can shoot at: the most dear first, and not all of them at the same one.
        var best: Float = 0, found: Int?
        for j in ships.indices where ships[j].side != a.side && fights(j) && ships[j].heard >= 0 && clock - ships[j].heard < 14 && rigs[Int(ships[j].rig)].bomb == 0 && ships[j].under < 0.5 {
            guard simd_distance(ships[j].known, a.at) < g.range else { continue }
            guard !overdone(j, a.side) else { continue }
            let score = rigs[Int(ships[j].rig)].worth * (0.6 + 0.8 * dice.uniform())
            if score > best { (best, found) = (score, j) }
        }
        guard let t = found else { return }
        ships[i].load[k] = g.load * dice.uniform(0.9, 1.2)
        ships[i].stock -= 1
        ships[i].heat = 1
        for s in 0..<g.shots {
            let way = bearing(ships[t].known - a.at) + (Float(s) - Float(g.shots - 1) / 2) * 0.5 + dice.uniform(-0.15, 0.15)
            run(Runner(kind: .missile, side: a.side, phase: .climbs, at: a.at, was: a.at, head: way, speed: 12, from: Int16(i), target: Int16(t), to: ships[t].known, left: g.range * 1.5 / g.speed, born: clock + Float(s) * 0.5, start: a.at, seed: UInt16(dice.below(60000))))
            bang(.launch, a.at, 9, side: Int(a.side), late: Float(s) * 0.5 / haste)
        }
        hear(.launch, a.at, sea, 0.9, Float(g.shots))
    }

    /// Whether enough is on its way to a ship already: what would sink it, and three more for those that are shot down.
    func overdone(_ j: Int, _ side: UInt8) -> Bool {
        var coming = 0
        for r in runners where r.kind == .missile && r.side == side && Int(r.target) == j { coming += 1 }
        return coming >= Int((max(ships[j].hull, 0) / 0.3).rounded(.up)) + 3
    }
    /// What was fired comes down.
    mutating func land(_ sea: Sea, _ rigs: [Rig]) {
        var k = 0
        while k < shots.count {
            let s = shots[k]
            guard s.lands <= clock else { k += 1; continue }
            shots.swapAt(k, shots.count - 1)
            shots.removeLast()
            if s.kind == .flak { continue }
            var hit: Int?
            for j in ships.indices where ships[j].side != s.side && ships[j].state != .gone && ships[j].under < 0.5 {
                let d = s.to - ships[j].at, r = rigs[Int(ships[j].rig)]
                guard abs(d.x) < r.long, abs(d.y) < r.long else { continue }
                let h = heading(ships[j].head)
                if abs(simd_dot(d, h)) < r.long * 0.5, abs(simd_dot(d, leftOf(h))) < r.wide * 0.5 + (s.kind == .turret ? 1.5 : 2.5) { hit = j; break }
            }
            guard let j = hit else {
                switch s.kind {
                case .turret: bang(.splash, s.to, 17, side: Int(s.side)); hear(.splash, s.to, sea, 0.6)
                case .quick: bang(.splash, s.to, 7, side: Int(s.side))
                case .broadside: bang(.splash, s.to, 5, side: Int(s.side))
                default: break
                }
                continue
            }
            guard afloat(j) else { bang(.hit, s.to, 4, side: Int(s.side)); continue }
            let rake = s.kind == .broadside && abs(simd_dot(simd_normalize(s.to - s.from), heading(ships[j].head))) > 0.8 ? Float(2) : 1, p = s.power * rake * dice.uniform(0.6, 1.4)
            switch s.kind {
            case .arrows:
                ships[j].crew -= p
                if (n + j) % 3 == 0 { bang(.arrows, s.to, 2, side: Int(s.side)) }
                if dice.uniform() < 0.0035 * Float(dream ? 5 : 1), era == .bronze { ships[j].fire = max(ships[j].fire, 0.12) }
            case .broadside:
                ships[j].hull -= p * 0.6
                ships[j].crew -= p * 0.75
                ships[j].drive = max(ships[j].drive - p * 0.8 * dice.uniform(), 0)
                if dice.uniform() < 0.004 { ships[j].fire = max(ships[j].fire, 0.1) }
                bang(.hit, s.to, 5, side: Int(s.side), way: simd_normalize(s.to - s.from))
                hear(.crash, s.to, sea, 0.35)
            default:
                ships[j].hull -= p
                ships[j].drive = max(ships[j].drive - p * 0.6 * dice.uniform(), 0.15)
                ships[j].crew -= p * 0.3
                if dice.uniform() < (s.kind == .turret ? 0.3 : 0.08) { ships[j].fire = min(ships[j].fire + 0.16, 1) }
                bang(.burst, s.to, s.kind == .turret ? 11 : 5, side: Int(s.side), way: simd_normalize(s.to - s.from))
                // Now and then one finds the magazine.
                if s.kind == .turret, dice.uniform() < (rigs[Int(ships[j].rig)].hull < 1 ? 0.028 : 0.009) { blows(j, sea) } else { hear(.blast, s.to, sea, s.kind == .turret ? 0.7 : 0.3) }
            }
        }
    }
    /// All its powder at once.
    mutating func blows(_ j: Int, _ sea: Sea) {
        ships[j].hull = -1
        ships[j].fire = 1
        ships[j].state = .sinks
        ships[j].held = -1
        let r = rig(j)
        bang(.magazine, ships[j].at, max(r.long * 1.3, 44), side: Int(ships[j].side))
        for k in 0..<26 { let a = Float(k) / 26 * 2 * .pi + dice.uniform(), d = heading(a) * dice.uniform(0.1, 0.8) * r.long; smoke(.coal, ships[j].at + d * 0.5, dice.uniform(12, 22), life: dice.uniform(18, 30), drift: d * 0.35) }
        for i in ships.indices where i != j && afloat(i) && simd_distance(ships[i].at, ships[j].at) < r.long * 1.3 { ships[i].fire = min(ships[i].fire + 0.2, 1); ships[i].hull -= 0.12 }
        hear(.bomb, ships[j].at, sea, 1)
    }
    /// A boat full of explosive, or one all on fire, has come to where it was sent.
    mutating func burst(_ x: Int, _ y: Int, _ sea: Sea) {
        let b = rig(x).bomb, at = ships[x].at + heading(ships[x].head) * rig(x).long * 0.5
        ships[x].state = .sinks
        if rig(x).drive == .sail {
            // A fireship grapples and burns.
            ships[x].fire = 1
            ships[y].fire = max(ships[y].fire, 0.45)
            bang(.burst, at, 20, side: Int(ships[x].side))
        } else {
            ships[x].gone = 0.8
            ships[y].hull -= b * dice.uniform(0.7, 1.3)
            ships[y].fire = min(ships[y].fire + 0.25, 1)
            ships[y].drive *= 0.7
            bang(.plume, at, 24, side: Int(ships[x].side))
            bang(.burst, at, 15, side: Int(ships[x].side))
        }
        hear(.bomb, at, sea, 0.9)
    }

    /// Fire, water, and what they leave of a ship.
    mutating func damage(_ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        let sinks: Float = switch era { case .bronze, .antiquity: 9; case .medieval, .powder: 13; case .greatWar: 15; default: 12 }
        for i in ships.indices where ships[i].state != .gone {
            let rig = rigs[Int(ships[i].rig)]
            ships[i].heat *= exp(-dt / 5)
            if ships[i].fire > 0 {
                let men = min(ships[i].crew / rig.crew, 1)
                ships[i].fire = min(max(ships[i].fire + dt * (0.045 * ships[i].fire + 0.004 - (afloat(i) ? 0.042 * men : 0)), 0), 1)
                ships[i].hull -= ships[i].fire * 0.010 * dt * rig.hull
                ships[i].crew -= ships[i].fire * 0.006 * dt
                if era == .powder, ships[i].fire > 0.96, ships[i].state != .sinks, dice.uniform() < dt * 0.10 { blows(i, sea) }
            }
            if ships[i].state == .sinks {
                ships[i].gone += dt / (rig.bomb > 0 && rig.drive != .sail ? 1.5 : sinks * min(max(rig.long / 25, 0.3), 1))
                if rig.bomb > 0, rig.drive == .sail, ships[i].gone < 0.3 { ships[i].fire = 1 }
                if ships[i].gone >= 1 {
                    ships[i].state = .gone
                    if !dream { wrecks.append(Wreck(at: ships[i].at, head: heading(ships[i].head), born: time, side: UInt32(ships[i].first), long: rig.long)) }
                }
                continue
            }
            if ships[i].hull <= 0 {
                ships[i].state = .sinks
                ships[i].held = -1
                bang(.boil, ships[i].at, rig.long * 0.7, side: Int(ships[i].side), late: 0.5)
                if ships[i].fire > 0.3, era != .bronze, era != .antiquity { hear(.blast, ships[i].at, sea, 0.7) }
            } else if ships[i].state == .fights, ships[i].held < 0, era == .powder || era == .medieval || era == .bronze, ships[i].crew < 0.22 * rig.crew || ships[i].hull < 0.16 * rig.hull {
                // Enough: the colours come down, and nobody fires at her again.
                ships[i].state = .struck
                hear(.bell, ships[i].at, sea, 0.4)
            }
        }
    }

    /// A fleet that has lost too much, or what it came for, has had enough.
    mutating func judge(_ sea: Sea) {
        guard victor == nil, n % 10 == 0 || dream else { return }
        let left = (0..<2).map { strength($0) / max(admirals[$0].began, 0.01) }
        for s in 0..<2 where admirals[s].broken == nil && left[s] < 1 - navy.heart + (admirals[s].flag.map { afloat($0) } ?? true ? 0 : 0.06) && left[s] < left[1 - s] * 0.96 { breaks(s, sea) }
        if era == .drones {
            for s in 0..<2 { if let q = squads.first(where: { $0.side == s && $0.duty == .carriers }) {
                let all = Float(q.count) * navy.rigs[Int(ships[q.first].rig)].worth
                if admirals[1 - s].broken == nil, admirals[s].broken == nil {
                    if admirals[s].landed >= all * 0.5 { breaks(1 - s, sea) } else if q.left == 0, admirals[s].landed < all * 0.5 { breaks(s, sea) }
                }
            } }
        }
        // When nothing has changed for long enough, whoever is worse off draws the conclusion.
        let now = left[0] + left[1]
        if now < bled - 0.02 || met == nil && clock < 170 { (bled, still) = (now, clock) }
        if clock - still > (era == .worldWar || era == .jets ? 36 : 55), admirals.allSatisfy({ $0.broken == nil }) { breaks(left[0] < left[1] ? 0 : 1, sea) }
        // Two fleets that have no aircraft left to send, and are out of each other's reach, are done with each other.
        if era == .worldWar || era == .jets, admirals.allSatisfy({ $0.broken == nil }) {
            if (0..<2).allSatisfy({ planes($0) < 6 }), gap > 420, !runners.contains(where: { $0.kind == .missile || $0.kind == .torpedo || $0.kind.rawValue >= Runner.Kind.fighter.rawValue && $0.kind != .spy && $0.kind != .helicopter && $0.phase != .returns && $0.phase != .circles }) { spent = spent ?? clock } else { spent = nil }
            if let since = spent, clock - since > 12 { breaks(left[0] < left[1] ? 0 : 1, sea) }
        }
        // Nor does anybody fight on for ever.
        if clock > 300, admirals.allSatisfy({ $0.broken == nil }) { breaks(left[0] < left[1] ? 0 : 1, sea) }
        // It is over once they can be seen to run, and not before.
        for s in 0..<2 where victor == nil { if let b = admirals[s].broken, clock - b > (dream ? 5 : 8), dream || clock - b > 18 || clear(s) { conclude(1 - s, sea) } }
    }
    /// What a side can still send up: on decks that can be flown from, and in the air.
    func planes(_ s: Int) -> Int {
        let decks = ships.indices.filter { Int(ships[$0].side) == s && fights($0) && rig($0).wing > 0 && ships[$0].fire < 0.6 && ships[$0].hull > 0.3 * rig($0).hull }
        return decks.isEmpty ? 0 : decks.reduce(0) { $0 + Int(ships[$1].wing) } + runners.filter { Int($0.side) == s && [.fighter, .bomber, .torpedoBomber, .jet].contains($0.kind) }.count
    }
    /// `said`: he has said so already.
    mutating func breaks(_ s: Int, _ sea: Sea, said: Bool = false) {
        admirals[s].broken = clock
        held.removeAll { $0.side == s }
        // What bursts on the enemy is thrown at him to the last.
        let all = ships.indices.filter { Int(ships[$0].side) == s && fights($0) && (dream || rig($0).bomb == 0) }
        if dream { for i in all { ships[i].quits = clock } } else {
            // Those who are free go first, the flagship when she has seen it, and last those who are in the thick of it.
            let free = all.map { i -> (Int, Float) in (i, nearest(i, 9999).map { simd_distance(ships[$0].at, ships[i].at) } ?? 9999) }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }
            for (k, x) in free.enumerated() { ships[x.0].quits = clock + 1 + 7 * Float(k) / Float(max(free.count, 1)) + (ships[x.0].held >= 0 ? dice.uniform(1, 5) : 0) }
            if let f = admirals[s].flag, fights(f) { ships[f].quits = clock + 3.4 }
            if !said { proclaim(s, sea) }
        }
        // Whoever has the sea goes after them; those who fight from afar follow at their own distance.
        for q in squads.indices where squads[q].side != s && squads[q].left > 0 && [.line, .wing, .reserve].contains(squads[q].duty) && era != .drones {
            (squads[q].order, squads[q].next, squads[q].leg, squads[q].loose, squads[q].back, squads[q].idle) = (Order(act: .chase), nil, 0, false, nil, 0)
        }
    }
    /// Whether most of those who run have got away from whoever was at them.
    private func clear(_ s: Int) -> Bool {
        let run = ships.indices.filter { Int(ships[$0].side) == s && afloat($0) }
        return run.filter { nearest($0, 120) == nil }.count * 3 >= run.count * 2
    }
    /// A beaten fleet comes apart ship by ship.
    mutating func rout(_ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        guard admirals.contains(where: { $0.broken != nil }) else { return }
        for i in ships.indices where afloat(i) && clock >= ships[i].quits {
            if ships[i].held >= 0 {
                // Fast to an enemy she cannot get away.
                let j = Int(ships[i].held)
                (ships[i].held, ships[j].held, ships[j].back) = (-1, -1, 1)
                yields(i, to: j, sea)
            } else { ships[i].state = .runs }
            ships[i].quits = .infinity
        }
        // And whoever is caught up with strikes, where ships are taken; the others are let go.
        guard !dream, era == .bronze || era == .antiquity || era == .medieval || era == .powder else { return }
        for i in ships.indices where ships[i].state == .runs {
            let near = rigs[Int(ships[i].rig)].long * 1.5
            if let j = ships.indices.first(where: { ships[$0].side != ships[i].side && fights($0) && simd_distance(ships[$0].at, ships[i].at) < near }), dice.uniform() < dt * 0.12 { yields(i, to: j, sea) }
        }
    }
    private mutating func yields(_ i: Int, to j: Int, _ sea: Sea) {
        ships[i].state = .struck
        ships[i].side = ships[j].side
        hear(.bell, ships[i].at, sea, 0.4)
    }
    /// The sea is somebody's.
    mutating func conclude(_ side: Int, _ sea: Sea) {
        victor = side
        guard !dream else { return }
        let run = ships.filter { Int($0.side) != side && ($0.state == .runs || $0.state == .fights) }.map(\.at)
        report(side, from: run.isEmpty ? sea.gates[1 - side].at : run.reduce(.zero, +) / Float(run.count), "They are running. The sea is ours.", weight: 10, sea)
    }

    /// Wakes, funnel smoke and fire, and what all of it sounds like while it lasts.
    mutating func show(_ sea: Sea, _ rigs: [Rig], _ dt: Float) {
        let blow = simd_normalize(sea.wind)
        for i in ships.indices where ships[i].state != .gone {
            let a = ships[i], rig = rigs[Int(a.rig)], way = heading(a.head)
            ships[i].trail += abs(a.speed) * dt
            if ships[i].trail >= rig.long * 0.3, a.under < 1.5 {
                ships[i].trail = 0
                ships[i].mark = (a.mark + 1) % UInt16(Armada.marks)
                washes[i * Armada.marks + Int(ships[i].mark)] = Wash(at: a.at - way * rig.long * 0.42, born: clock, force: min(abs(a.speed) / rig.speed, 1.2) * (a.under > 0.5 ? 0.35 : 1))
            }
            if a.fire > 0.08, a.gone < 0.85, dice.uniform() < 0.25 + 0.5 * a.fire {
                smoke(.fire, a.at + way * dice.uniform(-0.3, 0.3) * rig.long, rig.long * (0.10 + 0.16 * a.fire), life: dice.uniform(12, 24), drift: blow * dice.uniform(0, 3))
            }
            // White water where it closes over her.
            if a.state == .sinks, a.gone < 0.98, (n + i) % 20 == 0 { bang(.boil, a.at + way * (Armada.drowned(a) - 0.5) * rig.long * (i % 2 == 1 ? -1 : 1), rig.wide * dice.uniform(0.9, 1.5) + rig.long * 0.06, side: Int(a.first)) }
            guard rig.drive == .screw, rig.long > 11, a.state != .sinks else { continue }
            // Coal, then oil: thick when they press on.
            if era == .greatWar, (n + i) % 4 == 0 { smoke(.coal, a.at + way * rig.long * 0.08, rig.long * 0.075 + 0.9, life: dice.uniform(8, 13) * (0.5 + 0.5 * a.speed / rig.speed), drift: way * a.speed * haste * 0.3) }
            if era == .worldWar, (n + i) % 11 == 0 { smoke(.exhaust, a.at, rig.long * 0.08 + 1, life: dice.uniform(4, 7), drift: way * a.speed * haste * 0.3) }
        }
        // Flotillas lay smoke across those who aim at their own great ships.
        if era == .greatWar || era == .worldWar {
            for q in squads where q.left > 0 && (q.order.act == .dash || q.duty == .strike && admirals[q.side].veils > clock) {
                for i in q.ships where fights(i) && ships[i].speed > 8 && (n + i) % 6 == 0 {
                    let at = ships[i].at - heading(ships[i].head) * rig(i).long * 0.5
                    if q.done.map({ clock - $0 < 13 }) ?? false || admirals[q.side].veils > clock { smoke(.screen, at, dice.uniform(6, 9), life: dice.uniform(24, 34)); if (n + i) % 18 == 0 { screens.append(Screen(at: at, born: hour)) } }
                }
            }
        }
        for k in screens.indices { screens[k].at += sea.wind * dt / haste * 0.55 }
        let now = time, hour = hour
        screens.removeAll { hour - $0.born > 34 }
        bangs.removeAll { now - $0.born > 9 }
        // What goes on and on is said anew in every tick.
        for s in squads where s.left > 0 {
            let rig = rigs[Int(ships[s.lead].rig)], fast = ships[s.lead].speed / rig.speed
            hear(rig.drive == .oars ? .oars : rig.drive == .sail ? .timber : .engine, s.at, sea, 0.15 + 0.35 * fast, Float(s.left))
        }
        hear(.sea, sea.size / 2, sea, 0.35)
        if rigs[0].drive == .sail { hear(.wind, sea.size / 2, sea, 0.3) }
        var fast = 0, worst: Float = 0, blaze = SIMD2<Float>()
        for s in ships { if s.held >= 0 { fast += 1 }; if s.fire > worst, s.state != .gone { (worst, blaze) = (s.fire, s.at) } }
        if worst > 0.3 { hear(.fire, blaze, sea, worst * 0.6) }
        if fast > 1, let i = ships.firstIndex(where: { $0.held >= 0 }) { hear(.crowd, ships[i].at, sea, min(0.2 + Float(fast) * 0.03, 0.8), Float(fast) * 40) }
        for k in sorties.indices.suffix(40) {
            guard let r = runners.first(where: { $0.kind.rawValue >= Runner.Kind.fighter.rawValue && Int($0.group) == k % 256 && $0.born <= clock }) else { continue }
            let kind: Din.Sound = r.kind == .helicopter ? .rotor : era == .jets ? .jet : era == .drones ? .drone : .propeller
            if !dream { din.add(kind, at: simd_clamp(r.at / sea.size, .zero, SIMD2(1, 1)), power: 0.4, many: Float(min(sorties[k].sent, 12)), whose: k + 1) }
        }
    }
}
