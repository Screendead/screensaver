import Foundation
import simd

// What each kind of fight has for the gunner to look at.
extension Command {
    /// Near enough for men to be men, and as much of the field as a clash takes up: less of it in a street, more where a waste lies between two trenches.
    package var gunner: Gunner { Gunner(over: SIMD2<Float>(field.size), across: campaign == nil ? 0.26 : streets ? 0.22 : 0.27) }
    /// What there is to look at. `marks`: of each unit, how many men it had when this was last asked, and how fast it has been losing them; `dt` and `ahead`: seconds of battle since then,
    /// and those that it looks ahead.
    package func heats(_ gunner: inout Gunner, dt: Float, ahead: Float) -> [Gunner.Heat] {
        let n = units.count
        // By night, the fires of whoever has the word.
        if time < 0, let eve { return units.filter { $0.side == min(eve.spoken, sides - 1) && !$0.phantom }.map { Gunner.Heat($0.report.at, soon: 0.02 * $0.report.men) } }
        if gunner.marks.count != n { gunner.marks = units.map { SIMD2($0.report.men, 0) } }
        var heats: [Gunner.Heat] = [], there: [(i: Int, at: SIMD2<Float>, pace: Float, reach: Float)] = []
        for i in 0..<n {
            let u = units[i], m = gunner.marks[i], fell = max(m.x - u.report.men, 0) / max(dt, 0.01)
            gunner.marks[i] = SIMD2(u.report.men, m.y + (fell - m.y) * min(dt / 1.5, 1))
            guard !u.phantom, !u.aboard else { continue }
            // Whoever falls or strikes just now, and whoever is shot at.
            let now = u.drill.worth * (u.report.men * u.report.engaged + 3 * gunner.marks[i].y)
            if now > 0 { heats.append(Gunner.Heat(u.report.at, now: now)) }
            // A tank that fires, and whatever it fires at, is worth more than a line of riflemen who lie before each other.
            if u.drill.tank || u.arm == .guns && u.drill.long > 0, u.report.men >= 1, !u.holdsFire, let t = u.target, units[t].fights {
                let much = (u.drill.tank ? 0.3 : 0.06) * u.drill.worth * u.report.men
                heats += [Gunner.Heat(u.report.at, now: much), Gunner.Heat(units[t].report.at, now: much)]
            }
            // Two lines that face each other from their trenches, or out of windows, are not about to meet.
            if u.report.men >= 1, campaign == nil || !u.way.isEmpty { there.append((i, u.report.at, u.way.isEmpty ? 4 : pace(u), u.arm == .guns ? 30 : max(34, u.drill.range * 0.55))) }
        }
        // Whose way leads him to the enemy, and how soon he will be at grips with him.
        for a in there {
            let u = units[a.i]
            var soonest = Float.infinity, by = SIMD2<Float>()
            for b in there where units[b.i].side != u.side {
                let o = b.at - a.at, far = simd_length(o), to = o / max(far, 1), mine = u.way.first.map { max(simd_dot(simd_normalize($0 - a.at + 1e-3), to), 0) } ?? 0, his = units[b.i].way.first.map { max(-simd_dot(simd_normalize($0 - b.at + 1e-3), to), 0) } ?? 0
                let t = max(far - max(a.reach, b.reach), 0) / (a.pace * (0.15 + mine) + b.pace * (0.15 + his) + 1)
                if t < soonest { (soonest, by) = (t, to * min(far / 2, a.pace * mine * min(t, ahead) + 0.35 * max(a.reach, b.reach))) }
            }
            let soon = exp(-soonest / max(ahead, 0.1)) * (u.charges ? 1.4 : 1)
            if soon > 0.01 { heats.append(Gunner.Heat(a.at + by, soon: (u.drill.tank ? 0.15 : 0.035) * u.drill.worth * u.report.men * soon * soon)) }
        }
        return heats + stage(ahead)
    }
    /// What command knows of a storm, or of an attack from trenches or upon a house, before it begins.
    private func stage(_ ahead: Float) -> [Gunner.Heat] {
        if let a = campaign?.attack {
            // More and more as it comes on; but as long as there is fighting where the last one was it is not left for a trench where nothing stirs yet. Once it is on, the men tell where.
            let from = streets ? a.lifts : a.opens, soon = (a.over != nil ? 20 : time > a.lifts + 2 * ahead ? 80 : 400 * exp(-max(from - time, 0) / (0.2 * ahead))) + 4
            if let scene { return [Gunner.Heat(scene, soon: soon)] }
            // From before its first shell: the trench it is after, and what lies before that.
            let goal = a.plan.how == .counter ? a.plan.side : 1 - a.plan.side, y = middle(a.plan.sector), p = place(goal, 0, y), q = place(1 - goal, 0, y)
            return [Gunner.Heat(p + (q - p) * 0.22, soon: soon)]
        }
        guard let siege = besieging, let hold = field.stronghold else { return [] }
        var heats: [Gunner.Heat] = []
        // While the days go by, the engines and the wall they batter.
        for e in siege.engines where time - e.loosed < 3 && e.burnt == nil {
            heats.append(Gunner.Heat(e.at, soon: 6))
            if e.aim >= 0, works.indices.contains(e.aim) { heats.append(Gunner.Heat((works[e.aim].a + works[e.aim].b) / 2, soon: 14)) }
        }
        if time > Siege.dawn - 4 * ahead, siege.leaving == nil {
            // Until he is there that is what matters; from then on it is told from the men.
            let last = siege.storms.last, s = hold.stretches[(last?.storm ?? siege.storm).site], comes = last.map { $0.over == nil && time < $0.from + 2 * ahead } ?? true
            heats.append(Gunner.Heat(s.mid + s.out * 12, soon: comes ? 250 : 60))
        }
        return heats
    }
}

extension Armada {
    /// What there is to look at in a fight at sea, as Command.heats has it for one on land.
    package func heats(ahead: Float) -> [Gunner.Heat] {
        var heats: [Gunner.Heat] = []
        for b in bangs where time - b.born < 5 && time >= b.born {
            let much: Float = switch Bang.Kind(rawValue: b.kind) { case .magazine: 12; case .burst: 6; case .ram: 5; case .hit: 3; case .melee: 2; case .muzzle, .arrows, .launch: 0.6; case .flak: 0.3; default: 0 }
            if much > 0 { heats.append(Gunner.Heat(b.at, now: much)) }
        }
        func way(_ s: Ship) -> SIMD2<Float> { SIMD2(cos(s.head), sin(s.head)) * s.speed }
        for (i, s) in ships.enumerated() where fights(i) {
            var soonest = Float.infinity, by = SIMD2<Float>()
            for (j, o) in ships.enumerated() where o.side != s.side && fights(j) {
                let d = o.at - s.at, far = simd_length(d), to = d / max(far, 1), t = max(far - 40, 0) / max(simd_dot(way(s) - way(o), to), 2)
                if t < soonest { (soonest, by) = (t, to * min(far / 2, 60)) }
            }
            heats.append(Gunner.Heat(s.at + by, soon: rig(i).worth * (0.02 + exp(-2 * soonest / ahead)) + (s.fire > 0.1 ? 0.5 : 0)))
        }
        // Whatever is on its way to a ship is looked for where it will strike.
        for r in runners where [.missile, .torpedo, .bomber, .torpedoBomber, .jet].contains(r.kind) && r.phase != .returns && ships.indices.contains(Int(r.target)) {
            let s = ships[Int(r.target)]
            guard s.side != r.side else { continue }
            heats.append(Gunner.Heat(s.at, soon: 6 * exp(-simd_distance(r.at, s.at) / max(r.speed, 10) / (ahead * 0.4))))
        }
        return heats
    }
}

extension Mission {
    /// And in a raid: shots and what goes off; before that wherever somebody is about to go in, and whoever leads there.
    package func heats(_ site: Site) -> [Gunner.Heat] {
        var heats = [Gunner.Heat(prize, soon: secured == nil ? 0.5 : 0.1)]
        for s in shots where n - s.born < 60 { heats += [Gunner.Heat(s.from, now: 0.5), Gunner.Heat(s.to, now: s.hit ? 2 : 0.7)] }
        for b in bangs where n - b.born < 60 { heats.append(Gunner.Heat(b.at, now: [2, 5, 9, 0][Int(b.kind.rawValue)])) }
        for e in elements {
            guard let lead = e.men.first(where: { people[$0].able }).map({ people[$0].at }) else { continue }
            let strikes: Float = e.entry.job == .strike ? 2 : 1
            switch e.task {
            case .stacks, .waits: heats.append(Gunner.Heat(e.entry.stack, soon: 1.5 * strikes))
            case .enters, .clears, .chases: heats.append(Gunner.Heat(lead, soon: 2 * strikes))
            case .creeps, .secures, .leaves: heats.append(Gunner.Heat(lead, soon: strikes))
            case .lands, .watches, .holds: heats.append(Gunner.Heat(lead, soon: 0.2))
            }
        }
        return heats
    }
}
