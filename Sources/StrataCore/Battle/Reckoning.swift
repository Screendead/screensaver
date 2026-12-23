import Foundation
import simd

/// A battle played through unit by unit, as a staff does on a table: the same command, but the men are only numbers. It says what the
/// soldiers on the GPU would report, near enough to learn from, thousands of times faster. Its numbers are fitted to what real units do to
/// each other: `duel` and `reckon` in the workbench print the two side by side.
package final class Reckoning {
    /// How an arm's blows tell on another's: rows the one that strikes, columns the one struck, in the order of Arm.
    private static let versus: [[Float]] = [[1.0, 0.85, 0.6, 1.5, 1.2, 1.0], [0.6, 1.0, 0.5, 1.0, 1.0, 1.0], [2.2, 1.8, 0.65, 2.0, 1.6, 1.4],
                                            [0.5, 0.5, 0.5, 0.5, 0.5, 0.5], [0.8, 1.0, 0.6, 1.4, 1.0, 1.0], [0.6, 1.2, 0.9, 2.0, 1.3, 1.0]]
    /// Seconds between looks at the table.
    package static let step: Float = 0.5

    package let command: Command
    package private(set) var reports: [Report]
    private var speed: [Float]

    package init(_ command: Command) {
        self.command = command
        reports = command.units.map(\.report)
        speed = Array(repeating: 0, count: reports.count)
    }

    /// How a unit stands, as those who strike it find it.
    private struct Body {
        /// `guise`: the side it is taken for.
        var side: Int, guise: Int, arm: Int, shape: Shape, phantom: Bool, face: SIMD2<Float>, wide: Float, deep: Float, reach: Float
        /// Men it kills a second along each unit of front, of those whose health is 1.
        var edge: Float, health: Float, fierce: Bool
    }

    /// Half a second of battle.
    package func tick() {
        command.advance(by: Reckoning.step, reports)
        let units = command.units, dt = Reckoning.step, n = units.count, field = command.field
        let body = units.map { u -> Body in
            let e = u.extent, d = u.drill, gap = u.order(max(u.report.men, 1)).gap
            return Body(side: u.side, guise: u.charges ? u.side : u.colours, arm: Int(u.arm.rawValue), shape: u.shape, phantom: u.phantom, face: u.face, wide: 2 * e.y, deep: e.x, reach: (e.y * e.y + 0.25 * e.x * e.x).squareRoot(),
                        edge: 107 * d.blow / (d.beat * gap), health: d.health, fierce: u.charges)
        }
        reports.withUnsafeMutableBufferPointer { r in speed.withUnsafeMutableBufferPointer { speed in body.withUnsafeBufferPointer { body in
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
                        if far < near { press[i] += (1 - far / near) * r[j].men / 500; press[j] += (1 - far / near) * r[i].men / 500 }
                    }
                }
                // Hand to hand.
                for i in 0..<n where r[i].men >= 1 {
                    // No one strikes a man he takes for one of his own.
                    for j in (i + 1)..<n where body[j].side != body[i].side && r[j].men >= 1 && body[j].guise != body[i].side && body[i].guise != body[j].side {
                        let d = r[j].at - r[i].at, far = simd_length(d)
                        guard far < body[i].reach + body[j].reach + 40 else { continue }
                        // How far each reaches towards the other, which depends on how it stands to him.
                        func reach(_ b: Body) -> Float { let along = far > 0.1 ? abs(simd_dot(b.face, d / far)) : 1; return (along * b.deep + (1 - along * along).squareRoot() * b.wide) / 2 }
                        let gap = far - reach(body[i]) - reach(body[j])
                        if gap < room[i] { (room[i], wayX[i], wayY[i]) = (gap, d.x / max(far, 0.1), d.y / max(far, 0.1)) }
                        if gap < room[j] { (room[j], wayX[j], wayY[j]) = (gap, -d.x / max(far, 0.1), -d.y / max(far, 0.1)) }
                        guard gap < 3 else { continue }
                        // A phantom is gone at a touch.
                        if body[i].phantom || body[j].phantom { if body[i].phantom { lost[i] = 1e6 }; if body[j].phantom { lost[j] = 1e6 }; continue }
                        let to = far > 0.1 ? d / far : body[i].face
                        func side(_ b: Body) -> Float { let along = abs(simd_dot(b.face, to)); return along * b.wide + (1 - along) * b.deep }
                        let front = min(side(body[i]), side(body[j])) + 6
                        // Lines that only meet fence with their front ranks; it takes a charge on one side or the other to close.
                        let close: Float = body[i].fierce || body[j].fierce ? 1 : 0.2
                        // `way`: from the one who strikes to the one struck.
                        func strike(_ x: Int, _ y: Int, _ way: SIMD2<Float>, _ high: Float) {
                            let a = body[x], b = body[y], behind = simd_dot(b.face, way), ring = b.shape == .ring, horse = a.arm == 2 && b.arm != 2, pikes = b.arm == 2 && a.arm < 2
                            var kills = close * high * front / (1 + press[x]) * a.edge * Reckoning.versus[a.arm][b.arm] / b.health
                            // A ring is death to horse, and horse nothing to a ring.
                            if horse, ring { kills *= 0.15 }
                            if pikes, a.shape == .ring { kills *= 4.3 }
                            if !ring, behind > -0.5 { kills *= horse ? 1.6 : 0.8 }
                            if horse { ridden[y] += kills * dt } else { lost[y] += kills * dt }
                            // Men struck from the side lose heart long before they lose their lives; from behind, at once. Horse loses it on pikes that look at it.
                            if !ring { fright[y] += (0.06 * min(max(behind + 1, 0), 1) + 0.05 * max(behind, 0)) * (horse ? 1.7 : 1) * dt }
                            if pikes, simd_dot(a.face, way) > 0.5 || a.shape == .ring { fright[y] += (a.shape == .line ? 0.02 : 0.055) * dt }
                            busy[y] = min(busy[y] + front / command.units[y].drill.gap * 1.7 / max(r[y].men, 1), 1)
                        }
                        let h = min(max(1 + 0.02 * (field.height(at: r[i].at) - field.height(at: r[j].at)), 0.7), 1.4)
                        strike(i, j, to, h)
                        strike(j, i, -to, 1 / h)
                    }
                }
                // Blows shake men more than bullets do: what fire takes is counted apart.
                withUnsafeTemporaryAllocation(of: Float.self, capacity: 2 * n) { fire in
                    let shot = fire.baseAddress!, shelled = shot + n
                    for i in 0..<(2 * n) { fire[i] = 0 }
                    for i in 0..<n where units[i].drill.range > 0 && r[i].men >= 1 && busy[i] == 0 && !units[i].holdsFire {
                        guard let t = units[i].target, r[t].men >= 1 else { continue }
                        let g = units[i].drill, far = simd_distance(r[t].at, r[i].at), b = body[t], loose = b.shape == .loose
                        guard far < g.range * 1.1 else { continue }
                        let moving = speed[t] > 5, sheltered = 1 - 0.6 * field.cover[field.index(r[t].at)], thick = 4.4 / (units[t].drill.gap * units[t].drill.gap)
                        if g.burst > 0 {
                            let each = 15 * exp2(-(far - 200) / 180) * (loose ? 0.32 : b.shape == .ring ? 0.75 : 1) * (moving ? 0.75 : 1) * thick * (1 + 0.8 * min(press[t], 2)) / b.health
                            shelled[t] += r[i].men * 0.068 * dt * min(each, 0.25 * r[t].men)
                        } else {
                            // Light troops pick their men; the others fire at a mass, and find little in open order.
                            let picked = units[i].arm == .rangers, hit = (picked ? 0.17 : 0.5 * (1 - 0.62 * far / g.range)) * (loose ? (picked ? 0.6 : 0.38 * 2.1 / units[t].drill.gap) : b.shape == .ring ? 0.55 : 1)
                                * (moving ? 0.75 : 1) * (b.arm == 2 ? 1.3 : 1)
                            shot[t] += r[i].men * 30 / g.load * g.shot * hit * sheltered * (1 + 0.5 * min(press[t], 2)) / b.health * dt * (b.phantom ? 9 : 1)
                        }
                    }
                    for k in command.strikes {
                        let area = Float.pi * k.size * k.size
                        for i in 0..<n where r[i].men >= 1 {
                            let half = 0.25 * (body[i].deep + body[i].wide)
                            guard simd_distance(r[i].at, k.to) < k.size + half else { continue }
                            shelled[i] += (1 - exp(-1.3 * area / (4 * half * half))) * r[i].men * (body[i].phantom ? 9 : 1)
                        }
                    }

                    // Losses, nerve, and who runs.
                    for i in 0..<n {
                        let u = units[i], all = lost[i] + ridden[i] + shot[i] + shelled[i]
                        if r[i].broken > 0 {
                            // Most of those who run come back, if there is anything to come back to.
                            let gone = min(r[i].broken * 0.05 * dt, r[i].broken)
                            r[i].broken -= gone
                            if r[i].men >= 1, !command.beaten[u.side] { r[i].men += 0.75 * gone }
                            if r[i].broken < 1 { r[i].broken = 0 }
                        }
                        guard r[i].men >= 1 else { r[i].men = 0; continue }
                        // A beaten army is gone from the field.
                        if command.beaten[u.side] { if !u.phantom { r[i].broken += r[i].men }; r[i].men = 0; continue }
                        let had = r[i].men, scale = min(1, had / max(all, 1e-6))
                        r[i].men -= min(all, had)
                        if u.phantom, all > 0 { r[i].men = 0; continue }
                        var flee: Float = 0
                        for j in 0..<n where r[j].broken > 30 && body[j].side == u.side && j != i && simd_distance_squared(r[j].at, r[i].at) < 80 * 80 { flee += r[j].broken / 500 }
                        let quiet = busy[i] == 0 && all < 0.002 * had
                        if !u.phantom { r[i].nerve = min(r[i].nerve + (quiet ? 0.08 * dt : 0) - scale * (2.0 * lost[i] + 0.7 * ridden[i] + 0.28 * shot[i] + 1.0 * shelled[i]) / had - fright[i] - 0.05 * min(flee, 2) * dt * (busy[i] > 0 ? 1 : 0.3), 1) }
                        if r[i].nerve < 0.5 {
                            let run = r[i].men * min((0.5 - max(r[i].nerve, 0)) * dt, 1)
                            r[i].men -= run
                            r[i].broken += run
                            r[i].nerve = max(r[i].nerve, 0.02)
                            if r[i].broken > r[i].men || r[i].men < 0.1 * Float(u.men) { r[i].broken += r[i].men; r[i].men = 0; continue }
                        }
                        r[i].engaged = busy[i]
                        // They go where their post is, unless someone stands in the way.
                        let to = u.middle - r[i].at, far = simd_length(to), pace = command.pace(u) * max(field.going[field.index(r[i].at)], 0.3) * 1.25 / (1 + press[i])
                        var gait = min(pace, far / dt) * (busy[i] > 0 ? 0.04 : 1)
                        if busy[i] == 0, simd_dot(to, SIMD2(wayX[i], wayY[i])) > 0.3 * far { gait = min(gait, max(room[i] - 1, 0) / dt) }
                        if far > 0.01 { r[i].at += to / far * gait * dt }
                        speed[i] = speed[i] * 0.5 + gait * 0.5
                        r[i].spread = 0.24 * (body[i].deep + body[i].wide)
                    }
                }
            }
        } } }
    }
}
