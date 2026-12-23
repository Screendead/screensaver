import Foundation
import simd

/// A battle played through unit by unit, as a staff does on a table: the same command, but the men are only numbers. It says what the
/// soldiers on the GPU would report, near enough to learn from, thousands of times faster.
final class Reckoning {
    /// What the table of odds is made of; fitted to duels between real units.
    struct Odds {
        var melee: Float = 0.30, flank: Float = 1.0, charge: Float = 0.9, high: Float = 0.02
        var hit: Float = 0.30, shell: Float = 9, fear: Float = 2.4, calm: Float = 0.05, dread: Float = 0.10, panic: Float = 0.22, rally: Float = 0.02
    }
    static let versus: [[Float]] = [[1.0, 1.3, 1.7, 1.5, 1.2, 1.0], [0.8, 1.0, 0.7, 1.0, 1.0, 1.0], [0.8, 1.7, 1.0, 2.0, 1.6, 1.4],
                                    [0.5, 0.5, 0.5, 0.5, 0.5, 0.5], [0.8, 1.0, 0.6, 1.4, 1.0, 1.0], [1.0, 1.5, 0.9, 3.0, 1.3, 1.0]]

    let command: Command
    var odds = Odds()
    private(set) var reports: [Report]
    private var lost: [Float], speed: [Float]
    /// Seconds between looks at the table.
    static let step: Float = 0.5

    init(_ command: Command) {
        self.command = command
        reports = command.units.map(\.report)
        lost = Array(repeating: 0, count: reports.count)
        speed = lost
    }
    /// With the men as another reckoning has them.
    init(_ command: Command, like other: Reckoning) {
        self.command = command
        (reports, lost, speed) = (other.reports, other.lost, other.speed)
    }

    /// Half a second of battle.
    func tick() {
        command.advance(by: Reckoning.step, reports)
        let units = command.units, dt = Reckoning.step, n = units.count
        let field = command.field
        reports.withUnsafeMutableBufferPointer { r in lost.withUnsafeMutableBufferPointer { lost in speed.withUnsafeMutableBufferPointer { speed in
            withUnsafeTemporaryAllocation(of: Float.self, capacity: 2 * n) { both in
                let busy = both.baseAddress!, reach = busy + n
                for i in 0..<n { lost[i] = 0; busy[i] = 0; let e = units[i].extent; reach[i] = 0.55 * e.y + 0.3 * e.x }
                // Hand to hand.
                for i in 0..<n where r[i].men >= 1 {
                    for j in (i + 1)..<n where units[j].side != units[i].side && r[j].men >= 1 {
                        let d = r[j].at - r[i].at, far = simd_length(d)
                        guard far < reach[i] + reach[j] + 3 else { continue }
                        let a = units[i], b = units[j], ea = a.extent, eb = b.extent
                        // A phantom is gone at a touch.
                        if a.phantom || b.phantom { if a.phantom { lost[i] = 1e6 }; if b.phantom { lost[j] = 1e6 }; continue }
                        let to = far > 0.1 ? d / far : a.face, front = min(ea.y, eb.y) * 2 + 6
                        // The wider of the two laps round the other.
                        func blows(_ x: Unit, _ y: Unit, _ way: SIMD2<Float>, _ men: Float, _ v: Float, _ lap: Float) -> Float {
                            let g = x.drill, many = min(men, (front + 0.5 * max(lap, 0)) / x.order(men).gap * 1.7)
                            var b = many * g.blow * Reckoning.versus[Int(x.arm.rawValue)][Int(y.arm.rawValue)] * 30 / g.beat * odds.melee / y.drill.health
                            if y.shape != .ring { b *= 1 + odds.flank * min(max(simd_dot(y.face, way) * 1.6, 0), 1) }
                            if v > 16, !(y.arm == .foot && y.shape == .ring) { b *= 1 + odds.charge * (v - 16) / 20 * (x.shape == .wedge ? 1.3 : 1) }
                            return b
                        }
                        let h = min(max(1 + odds.high * (field.height(at: r[i].at) - field.height(at: r[j].at)), 0.7), 1.4)
                        lost[j] += blows(a, b, to, r[i].men, speed[i], 2 * (ea.y - eb.y)) * h * dt
                        lost[i] += blows(b, a, -to, r[j].men, speed[j], 2 * (eb.y - ea.y)) / h * dt
                        busy[i] = min(busy[i] + front / a.drill.gap * 1.7 / max(r[i].men, 1), 1)
                        busy[j] = min(busy[j] + front / b.drill.gap * 1.7 / max(r[j].men, 1), 1)
                    }
                }
                // Fire.
                for i in 0..<n where r[i].men >= 1 && units[i].drill.range > 0 && busy[i] == 0 && !units[i].holdsFire {
                    guard let t = units[i].target, r[t].men >= 1 else { continue }
                    let g = units[i].drill, u = units[t], far = simd_distance(r[t].at, r[i].at)
                    guard far < g.range * 1.1 else { continue }
                    let shots = r[i].men * 30 / g.load * 0.9 * dt, cover = field.cover[field.index(r[t].at)]
                    let thick: Float = u.shape == .loose ? 0.4 : u.shape == .line ? 0.85 : 1, hit = (1 - 0.6 * far / g.range) * thick * (speed[t] > 5 ? 0.75 : 1)
                    if g.burst > 0 { lost[t] += shots * odds.shell * hit * min(r[t].men / 200, 1) } else { lost[t] += shots * odds.hit * hit * g.shot / u.drill.health * (1 - 0.6 * cover) }
                }
                for k in command.strikes {
                    let area = Float.pi * k.size * k.size
                    for i in 0..<n where r[i].men >= 1 {
                        let e = units[i].extent, far = simd_distance(r[i].at, k.to), half = 0.5 * (e.x + 2 * e.y) * 0.5
                        guard far < k.size + half else { continue }
                        lost[i] += min(0.6 * area / max(4 * half * half, area) * r[i].men, r[i].men) * (units[i].phantom ? 9 : 1)
                    }
                }
                // Losses, nerve, and who runs.
                for i in 0..<n {
                    let u = units[i]
                    if r[i].broken > 0, !command.beaten[u.side] {
                        let back = min(r[i].broken * odds.rally * dt, r[i].broken)
                        r[i].broken -= back * 2
                        r[i].men += r[i].men >= 1 ? back : 0
                        if r[i].broken < 1 { r[i].broken = 0 }
                    }
                    guard r[i].men >= 1 else { r[i].men = 0; continue }
                    let gone = min(lost[i], r[i].men), part = gone / max(r[i].men, 1)
                    r[i].men -= gone
                    if u.phantom { if gone > 0 { r[i].men = 0 }; continue }
                    var flee: Float = 0
                    for j in 0..<n where r[j].broken > 30 && j != i && units[j].side == u.side && simd_distance_squared(r[j].at, r[i].at) < 80 * 80 { flee += r[j].broken / 500 }
                    r[i].nerve = min(r[i].nerve + (busy[i] == 0 && part < 0.004 ? odds.calm * dt : 0) - odds.fear * part * (busy[i] > 0 ? (u.shape == .loose ? 1.4 : 1) : 0.6) - odds.dread * min(flee, 2) * dt * (busy[i] > 0 ? 1 : 0.3), 1)
                    if r[i].nerve < 0.45 {
                        let run = r[i].men * min(odds.panic * (0.45 - max(r[i].nerve, 0)) / 0.45 * dt * 2, 1)
                        r[i].men -= run
                        r[i].broken += run
                        r[i].nerve = max(r[i].nerve, 0.02)
                        if r[i].men < 0.12 * Float(u.men) { r[i].broken += r[i].men; r[i].men = 0; continue }
                    }
                    r[i].engaged = busy[i]
                    // They go where their post is, unless someone stands in the way.
                    let to = u.middle - r[i].at, far = simd_length(to), pace = command.pace(u) * max(field.going[field.index(r[i].at)], 0.3) * 1.25
                    let gait = min(pace, far / dt) * (busy[i] > 0 ? 0.12 : 1)
                    if far > 0.01 { r[i].at += to / far * gait * dt }
                    speed[i] = speed[i] * 0.5 + gait * 0.5
                    r[i].spread = 0.3 * (u.extent.x + 2 * u.extent.y) * 0.8
                }
            }
        } } }
    }
}
