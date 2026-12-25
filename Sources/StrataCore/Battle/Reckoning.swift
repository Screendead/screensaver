import Foundation
import simd

/// A battle played through unit by unit, as a staff does on a table: the same command, but the men are only numbers. It says what the
/// soldiers on the GPU would report, near enough to learn from, thousands of times faster. Its numbers are fitted to what real units do to
/// each other: `duel` and `reckon` in the workbench print the two side by side.
package final class Reckoning {
    /// Seconds between looks at the table.
    package static let step: Float = 0.5

    package let command: Command
    /// How one sort of troops tells on another here: its blows, and from 256 on its shots (Age.odds).
    private let odds: [Float]
    package private(set) var reports: [Report]
    /// How fast each was going, and how many enemies it had its hands full with, when last looked at.
    private var speed: [Float], foes: [Float]

    /// `odds`: others than its age's, to find those.
    package init(_ command: Command, odds: [Float]? = nil) {
        self.command = command
        self.odds = odds ?? command.era.age.odds
        reports = command.units.map(\.report)
        speed = Array(repeating: 0, count: reports.count)
        foes = speed
    }

    /// How a unit stands, as those who strike it find it.
    private struct Body {
        /// `guise`: the side it is taken for.
        var side: Int, guise: Int, kind: Int, arm: Arm, shape: Shape, phantom: Bool, face: SIMD2<Float>, wide: Float, deep: Float, reach: Float
        /// Men each of its men would kill in a second if all his blows fell, of those whose health is 1.
        var edge: Float, health: Float, heads: Float, fierce: Bool
    }

    /// Half a second of battle.
    package func tick() {
        command.advance(by: Reckoning.step, reports)
        let units = command.units, sting = command.sting, dt = Reckoning.step, n = units.count, field = command.field
        let body = units.map { u -> Body in
            let e = u.extent, d = u.drill
            return Body(side: u.side, guise: u.charges ? u.side : u.colours, kind: u.troop.slot, arm: u.arm, shape: u.shape, phantom: u.phantom, face: u.face, wide: 2 * e.y, deep: e.x, reach: (e.y * e.y + 0.25 * e.x * e.x).squareRoot(),
                        edge: 30 * d.blow / d.beat, health: d.health / sting, heads: d.heads, fierce: u.charges)
        }
        let split = foes
        for i in 0..<n { foes[i] = 0 }
        foes.withUnsafeMutableBufferPointer { foes in reports.withUnsafeMutableBufferPointer { r in speed.withUnsafeMutableBufferPointer { speed in body.withUnsafeBufferPointer { body in
            withUnsafeTemporaryAllocation(of: Float.self, capacity: 8 * n) { all in
                let lost = all.baseAddress!, busy = lost + n, fright = busy + n
                // How far each may go before it runs into an enemy, and which way that one lies.
                let room = fright + n, wayX = room + n, wayY = wayX + n
                // How many battalions stand in the same place as each: they cannot use their arms, and no shot misses them.
                let press = wayY + n
                // Men ridden down: horse kills faster than it frightens.
                let ridden = press + n
                for i in 0..<(8 * n) { all[i] = 0 }
                for i in 0..<n { room[i] = 1e6 }

                for i in 0..<n where r[i].men >= 1 && !body[i].phantom {
                    for j in (i + 1)..<n where body[j].side == body[i].side && r[j].men >= 1 && !body[j].phantom {
                        let near = 0.45 * (body[i].reach + body[j].reach), far = simd_distance(r[j].at, r[i].at)
                        if far < near { press[i] += (1 - far / near) * (r[j].men * body[j].heads) / 500; press[j] += (1 - far / near) * (r[i].men * body[i].heads) / 500 }
                    }
                }
                // Hand to hand.
                for i in 0..<n where r[i].men >= 1 {
                    // No one strikes a man he takes for one of his own.
                    for j in (i + 1)..<n where body[j].side != body[i].side && r[j].men >= 1 && body[j].guise != body[i].side && body[i].guise != body[j].side {
                        let d = r[j].at - r[i].at, far = simd_length(d)
                        guard far < body[i].reach + body[j].reach + 40 else { continue }
                        // Nobody strikes through a wall; over one, by a ladder, whoever climbs has the worst of it.
                        let wall = field.wall(between: r[i].at, r[j].at)
                        if wall == 2 { continue }
                        // How far each reaches towards the other, which depends on how it stands to him.
                        func reach(_ b: Body) -> Float { let along = far > 0.1 ? abs(simd_dot(b.face, d / far)) : 1; return (along * b.deep + (1 - along * along).squareRoot() * b.wide) / 2 }
                        let gap = far - reach(body[i]) - reach(body[j])
                        if gap < room[i] { (room[i], wayX[i], wayY[i]) = (gap, d.x / max(far, 0.1), d.y / max(far, 0.1)) }
                        if gap < room[j] { (room[j], wayX[j], wayY[j]) = (gap, -d.x / max(far, 0.1), -d.y / max(far, 0.1)) }
                        guard gap < 3 else { continue }
                        // A phantom is gone at a touch.
                        if body[i].phantom || body[j].phantom { if body[i].phantom { lost[i] = 1e6 }; if body[j].phantom { lost[j] = 1e6 }; continue }
                        let to = far > 0.1 ? d / far : body[i].face
                        // Ranks dissolve where bodies meet, and soon every man who can get at a foe has one; those who do not charge are slower to it.
                        func grip(_ x: Int, _ y: Int) -> Float {
                            let most = min(0.95, 1.8 * r[y].men / r[x].men) * (body[x].shape == .ring ? 0.55 : 1)
                            return min(r[x].engaged + (body[x].fierce || body[y].fierce ? 0.9 : 0.6) * dt, most)
                        }
                        foes[i] += 1
                        foes[j] += 1
                        let holds = (grip(i, j), grip(j, i))
                        // `way`: from the one who strikes to the one struck.
                        func strike(_ x: Int, _ y: Int, _ way: SIMD2<Float>, _ high: Float, _ hold: Float) {
                            let a = body[x], b = body[y], behind = simd_dot(b.face, way), ring = b.shape == .ring, horse = a.arm == .horse && b.arm != .horse, pikes = b.arm == .horse && a.arm == .foot
                            var kills = 0.34 * high * hold * r[x].men / max(split[x], 1) / (1 + press[x]) * a.edge * odds[16 * a.kind + b.kind] / b.health
                            if horse, ring { kills *= 0.1 }
                            // Stakes and wire take the weight out of a charge, and the fright with it.
                            let home = horse ? field.ridden(from: r[x].at, to: r[y].at) : 1, calm = fright[y]
                            kills *= home
                            if pikes, a.shape == .ring { kills *= 7 }
                            // A unit struck where it does not look is slow to strike back, and loses heart at once; so does horse on pikes that stand and wait for it.
                            if !ring, behind > -0.5 { kills *= 1.3 }
                            let blind = simd_dot(a.face, -way) > 0.5 && a.shape != .ring
                            if blind { kills *= 0.45 }
                            if horse { ridden[y] += kills * dt } else { lost[y] += kills * dt }
                            if r[y].engaged < 0.05, !ring { fright[y] += 0.2 * min(max(behind + 1, 0), 1) }
                            fright[y] += (0.027 * (a.arm == .horse && b.arm == .horse ? 0 : 1) + (ring || a.shape != .ring ? 0 : 0.012) + (horse && !ring ? 0.02 + (b.fierce ? 0.05 : 0) : 0) + (pikes ? (a.shape == .ring ? 0.003 : a.fierce || simd_dot(a.face, way) < 0.5 ? 0 : 0.04) : 0)) * dt
                            if home < 1 { fright[y] = calm + (fright[y] - calm) * home }
                            busy[x] = max(busy[x], hold)
                        }
                        let h = min(max(1 + 0.02 * (field.footing(at: r[i].at) - field.footing(at: r[j].at)), 0.7), 1.4)
                        let up = wall == 0 ? 1 : field.footing(at: r[i].at) >= field.footing(at: r[j].at) ? Float(2.2) : 0.4
                        strike(i, j, to, h * up, holds.0)
                        strike(j, i, -to, 1 / (h * up), holds.1)
                    }
                }
                // Blows shake men more than bullets do: what fire takes is counted apart.
                withUnsafeTemporaryAllocation(of: Float.self, capacity: 2 * n) { fire in
                    let shot = fire.baseAddress!, shelled = shot + n
                    for i in 0..<(2 * n) { fire[i] = 0 }
                    for i in 0..<n where units[i].drill.range > 0 && r[i].men >= 1 && busy[i] == 0 && !units[i].holdsFire {
                        guard let t = units[i].target, r[t].men >= 1 else { continue }
                        let powder: Float = (units[i].lost ? 0.5 : 1) * odds[256 + 16 * units[i].troop.slot + units[t].troop.slot], g = units[i].drill, far = simd_distance(r[t].at, r[i].at), b = body[t], loose = b.shape == .loose
                        guard far < g.range * 1.1 else { continue }
                        let moving = speed[t] > 5, sheltered = (1 - 0.6 * field.cover[field.index(r[t].at)]) * field.through(from: r[i].at, to: r[t].at), thick = 4.4 / (units[t].drill.gap * units[t].drill.gap)
                        // What bursts where it falls takes whoever stands about; a gun that shoots flat takes the one it is aimed at.
                        let flat = [.gun, .steered, .copter].contains(Missile(rawValue: g.missile))
                        if g.burst > 0, !flat {
                            let each = 11 * exp2(-(far - 200) / 230) * (loose ? 0.25 : b.shape == .ring ? 0.4 : 1) * (moving ? 0.65 : 1) * thick * (1 + 0.8 * min(press[t], 2)) / b.health
                            shelled[t] += powder * r[i].men * (0.068 * (130 / g.load) * g.rounds) * dt * min(each, 0.25 * r[t].men) * field.bared(r[t].at)
                            // What misses the men falls on whatever is built about them.
                            if !command.works.isEmpty { let wide = g.burst + g.stray * far; command.batter(at: r[t].at, size: wide, hurt: powder * g.shot * r[i].men * g.rounds * 30 / g.load * dt * (g.burst / wide) * (g.burst / wide)) }
                        } else {
                            // Light troops pick their men; the others fire at a mass, and find little in open order.
                            let picked = units[i].arm == .rangers, hit = (picked ? 0.22 : 0.54 * (1 - 0.62 * far / g.range)) * (loose ? (picked ? 0.55 : 0.25 * 2.1 / units[t].drill.gap) : b.shape == .ring ? 0.42 : 1)
                                * (moving ? 0.3 : 1) * (b.arm == .horse ? 1.3 : 1)
                            shot[t] += powder * r[i].men * g.rounds * 30 / g.load * g.shot * hit * sheltered * (1 + 0.5 * min(press[t], 2)) / b.health * dt * (b.phantom ? 9 : 1)
                        }
                    }
                    for k in command.strikes {
                        command.batter(at: k.to, size: k.size, hurt: k.kind == .shell ? 1.12 : 2.8)
                        let area = Float.pi * k.size * k.size
                        for i in 0..<n where r[i].men >= 1 {
                            let half = 0.25 * (body[i].deep + body[i].wide), plate = units[i].drill.armour - k.kind.pierce - (units[i].drill.long > 0 ? 0.8 : 0)
                            guard simd_distance(r[i].at, k.to) < k.size + half else { continue }
                            shelled[i] += sting * (1 - exp(-1.3 * area / (4 * half * half))) * r[i].men * (body[i].phantom ? 9 : 1) * field.bared(r[i].at) * (plate > 1.6 ? 0 : plate > 0 ? exp2(-1.7 * plate) : 1)
                        }
                    }

                    for c in command.clouds where !c.smoke { let thick = c.thick(at: command.time); for i in 0..<n where r[i].men >= 1 && simd_distance_squared(r[i].at, c.at) < c.wide * c.wide { lost[i] += 0.010 * thick * r[i].men * dt; fright[i] += 0.05 * thick * dt } }

                    // Losses, nerve, and who runs.
                    for i in 0..<n {
                        let u = units[i], all = lost[i] + ridden[i] + shot[i] + shelled[i]
                        if r[i].broken > 0 {
                            // Most of those who run come back, if there is anything to come back to.
                            let gone = min(r[i].broken * 0.05 * dt, r[i].broken)
                            r[i].broken -= gone
                            if r[i].men >= 1, !command.runs(i) { r[i].men += 0.75 * gone }
                            if r[i].broken * body[i].heads < 1 { r[i].broken = 0 }
                        }
                        guard r[i].men >= 1 else { r[i].men = 0; continue }
                        // A beaten army is gone from the field.
                        if command.runs(i) { if !u.phantom { r[i].broken += r[i].men }; r[i].men = 0; continue }
                        let had = r[i].men, scale = min(1, had / max(all, 1e-6))
                        r[i].men -= min(all, had)
                        if u.phantom, all > 0 { r[i].men = 0; continue }
                        var flee: Float = 0
                        for j in 0..<n where r[j].broken * body[j].heads > 30 && body[j].side == u.side && j != i && simd_distance_squared(r[j].at, r[i].at) < 80 * 80 { flee += r[j].broken * body[j].heads / 500 }
                        let quiet = busy[i] == 0 && all < 0.002 * had
                        if !u.phantom { r[i].nerve = min(r[i].nerve + (u.beset > 1.5 ? -0.055 * dt : u.lost ? -0.021 * dt : quiet ? 0.08 * dt : 0) - scale * (1.1 * lost[i] + 0.8 * ridden[i] + 0.28 * shot[i] + 0.9 * shelled[i]) / had - fright[i] - 0.05 * min(flee, 2) * dt * (busy[i] > 0 ? 1 : 0.3), 1) }
                        // Who fights from afar and lying down has his fill of it when enough of his unit lies still.
                        if u.drill.low < 1 { let x = min(max((0.7 - (r[i].men + r[i].broken) / Float(u.men)) / 0.4, 0), 1); r[i].nerve -= 0.09 * x * x * (3 - 2 * x) * dt }
                        if r[i].nerve < 0.5 {
                            let run = r[i].men * min((0.5 - max(r[i].nerve, 0)) * dt, 1)
                            r[i].men -= run
                            r[i].broken += run
                            r[i].nerve = max(r[i].nerve, 0.02)
                            if r[i].broken > r[i].men || r[i].men < 0.1 * Float(u.men) { r[i].broken += r[i].men; r[i].men = 0; continue }
                        }
                        r[i].engaged = busy[i]
                        // They go where their post is, unless someone stands in the way.
                        // Whoever fights hand to hand goes for an enemy close by without being told, unless he stands in a ring.
                        let joins = busy[i] == 0 && room[i] < 25 && u.drill.range == 0 && u.shape != .ring && !u.phantom && !(u.arm == .horse && u.charges)
                        let to = joins ? SIMD2(wayX[i], wayY[i]) * (room[i] + 2) : u.middle - r[i].at, far = simd_length(to), pace = (joins ? u.drill.rush : command.pace(u)) * max(field.going[field.index(r[i].at)], 0.3) * 1.25 / (1 + press[i])
                        var gait = min(pace, far / dt) * (busy[i] > 0 ? 0.04 : 1)
                        if busy[i] == 0, simd_dot(to, SIMD2(wayX[i], wayY[i])) > 0.3 * far { gait = min(gait, max(room[i] - 1, 0) / dt) }
                        if far > 0.01 { r[i].at += to / far * gait * dt }
                        speed[i] = speed[i] * 0.5 + gait * 0.5
                        r[i].spread = 0.24 * (body[i].deep + body[i].wide)
                    }
                }
            }
        } } } }
    }
}
