import Foundation
import simd

extension Duty {
    /// Who goes first on his own side: the great ships and those in convoy; who is quick, and has the sea to himself, goes round.
    fileprivate var right: Int {
        switch self {
        case .line, .carriers: return 3
        case .wing, .reserve: return 2
        case .screen, .strike, .hunters: return 1
        case .scouts, .fire: return 0
        }
    }
}

/// Ships keep clear of each other by their helms and their engines alone; and those who cannot, run into each other.
extension Armada {
    /// The speed she comes to, heading so and driven so hard: by what is left to drive her, and by the wind if she sails.
    static func makes(_ a: Ship, _ rig: Rig, _ head: Float, _ pace: Float, _ blows: SIMD2<Float>) -> Float {
        if a.lame { return 0 }
        var wish = pace * rig.speed * (0.25 + 0.75 * a.drive)
        if rig.drive == .sail {
            let c = simd_dot(heading(head), blows)
            wish *= c < -0.62 ? 0.18 : c < -0.3 ? 0.62 : c < 0.75 ? 1 : 0.88
        }
        if a.under > 0.5 { wish *= 0.7 }
        // Alight from end to end she goes nowhere.
        if a.fire > 0.75, rig.drive != .screw, rig.bomb == 0 { wish = 0 }
        // Every rag of sail, every man at the oars.
        if a.state == .runs { wish *= rig.drive == .screw ? 1.15 : 1.5 }
        return wish
    }
    /// How fast her helm can turn her, in radians a second.
    static func turns(_ a: Ship, _ rig: Rig, _ speed: Float) -> Float { (abs(speed) / (rig.turn * rig.long) + (a.held < 0 ? rig.pivot * a.drive : 0)) * (rig.drive == .sail ? 1.1 : 1) }

    // How far ahead a captain reckons: so many steps of so many seconds.
    private static let step: Float = 0.4, steps = 26
    /// Where she will be, and which way she will point, step by step, if she steers so.
    private static func reckon(_ a: Ship, _ rig: Rig, _ course: Float, _ pace: Float, _ blows: SIMD2<Float>, _ out: inout [SIMD4<Float>], from: Int, _ count: Int) {
        var at = a.at, head = a.head, speed = a.speed
        for k in 0..<count {
            let d = turn(head, course), w = turns(a, rig, speed) * step, helm = min(max(d * 2.4, -1), 1)
            head += min(max(d, -w), w)
            let wish = makes(a, rig, head, pace, blows) * (1 - 0.3 * abs(helm)), h = heading(head)
            speed += (wish - speed) * min(step / (wish < speed ? rig.gather * 1.3 : rig.gather), 1)
            at += h * speed * step
            out[from + k] = SIMD4(at.x, at.y, h.x, h.y)
        }
    }
    /// Somebody to keep clear of: where his reckoned way lies, how near is too near, and for how many steps he is reckoned with.
    private struct Other { let from: Int, half: Float, room: Float, margin: Float, reach: Float, until: Int }
    /// How near a way comes to those of others: 0 clear of all, 1 for each it touches, more for each it runs into; what is still far off counts for less.
    private static func danger(_ mine: [SIMD4<Float>], _ half: Float, _ others: [Other], _ ways: [SIMD4<Float>], _ count: Int) -> Float {
        var sum: Float = 0
        for o in others {
            var worst: Float = 0
            for k in 0..<min(o.until, count) {
                let a = mine[k], b = ways[o.from + k], p = SIMD2(a.x, a.y), q = SIMD2(b.x, b.y)
                guard simd_distance_squared(p, q) < o.reach * o.reach else { continue }
                let gap = simd_length(between(p, SIMD2(a.z, a.w) * half, q, SIMD2(b.z, b.w) * o.half).0) - o.room
                guard gap < o.margin else { continue }
                let x = 1 - gap / o.margin
                worst = max(worst, min(x * x, 4) * (1 - 0.5 * Float(k) / Float(count)))
            }
            sum += worst
        }
        return sum
    }

    /// Whether she can get out of anybody's way.
    @inline(__always) func steers(_ i: Int) -> Bool { (afloat(i) || prize(i)) && !ships[i].lame && ships[i].held < 0 && ships[i].back <= 0 && (ships[i].speed > 1 || ships[i].drives > 0.05) }
    /// Whether it is for one to keep clear of the other: if the other cannot; then by what they are there for, by weight, and by the rule of the road.
    private func gives(_ i: Int, _ j: Int, _ rigs: [Rig]) -> Bool {
        guard steers(j) else { return true }
        let a = ships[i], b = ships[j], mine = squads[Int(a.squad)].duty.right, his = squads[Int(b.squad)].duty.right
        if mine != his { return mine < his }
        let heavy = Armada.weight(rigs[Int(a.rig)]) / Armada.weight(rigs[Int(b.rig)])
        if heavy > 2 || heavy < 0.5 { return heavy < 1 }
        let d = b.at - a.at, way = heading(a.head), same = simd_dot(way, heading(b.head))
        // Going one way, whoever is behind; bow to bow, both; else whoever has the other on his right hand.
        return same > 0.7 ? simd_dot(d, way) > 0 : same < -0.7 || simd_dot(d, leftOf(way)) < 0
    }

    /// Nobody runs his friends down, nor a wreck. Every captain reckons where he and those about him will be a little later, and steers the course nearest his own that keeps him clear of them.
    mutating func keepClear(_ mesh: Mesh, _ sea: Sea, _ rigs: [Rig]) {
        let blows = simd_normalize(sea.wind), up = bearing(-sea.wind), lined = era == .powder || era == .greatWar
        var ways = [SIMD4<Float>](repeating: .zero, count: ships.count * Armada.steps), known = [Bool](repeating: false, count: ships.count), mine = [SIMD4<Float>](repeating: .zero, count: Armada.steps)
        var near: [Int] = [], others: [Other] = []
        for i in ships.indices where (n + i) % 3 == 0 {
            let a = ships[i], rig = rigs[Int(a.rig)], squad = squads[Int(a.squad)]
            guard afloat(i) || prize(i), a.held < 0, a.back <= 0, a.under < 0.5 else { (ships[i].sheer, ships[i].ease, ships[i].least) = (0, 1, 0); continue }
            // As long as it takes to come round, and a little more.
            let secs = 3.2 + 1.6 / max(Armada.turns(a, rig, max(a.speed, rig.speed * 0.5)), 0.05), count = min(max(Int(secs / Armada.step), 8), Armada.steps), ahead = Float(count) * Armada.step
            let hull = (rig.long - rig.wide) * 0.5, closes = rig.ram > 0 || rig.boards || rig.bomb > 0
            others.removeAll(keepingCapacity: true)
            mesh.near(a.at, rig.long * 0.5 + (a.speed + 24) * ahead, &near)
            for j in near where j != i && solid(j) {
                let b = ships[j], other = rigs[Int(b.rig)], mate = b.squad == a.squad && !squad.loose, foe = b.side != a.side && afloat(j)
                // Who fights hull to hull goes in among his enemies, but not where two already lie fast to each other; and a boat full of powder is not dodged but shot at.
                if foe, closes ? b.held < 0 && !b.lame || a.target == Int32(j) : other.bomb > 0 { continue }
                let from = squads[Int(b.squad)]
                // The line keeps its way whoever is not of it.
                if lined, !foe, steers(j), squad.duty == .line, from.duty == .scouts || from.duty == .fire { continue }
                let oars: Float = rig.drive == .oars && other.drive == .oars ? 1 : 0.5, room = (rig.wide + other.wide) * oars, reach = (rig.long + other.long) * 0.5
                guard simd_distance(b.at, a.at) < reach + (abs(a.speed) + abs(b.speed) + 6) * ahead else { continue }
                // Boats on their last run go in side by side.
                var margin = rig.bomb > 0 && other.bomb > 0 && squad.loose ? 0.6 : mate && steers(j) ? 1 + room * 0.25 : 2 + room * 0.5 + min(0.15 * abs(a.speed), 4)
                // A wide berth for a ship on fire: hers may be the next deck it falls on.
                if b.fire > 0.3 { margin += rig.wide * 1.2 * b.fire }
                if !known[j] {
                    known[j] = true
                    let goes = steers(j)
                    Armada.reckon(b, other, goes ? b.course + b.sheer : b.head, goes ? b.drives : b.back > 0 ? -0.35 : 0, blows, &ways, from: j * Armada.steps, Armada.steps)
                }
                others.append(Other(from: j * Armada.steps, half: (other.long - other.wide) * 0.5, room: room, margin: margin, reach: reach + margin + room, until: gives(i, j, rigs) ? count : count / 3))
            }
            func price(_ sheer: Float, _ pace: Float, _ mine: inout [SIMD4<Float>]) -> Float {
                Armada.reckon(a, rig, a.course + sheer, pace, blows, &mine, from: 0, count)
                return Armada.danger(mine, hull, others, ways, count)
            }
            guard !others.isEmpty, price(0, a.pace, &mine) > 0 else { (ships[i].sheer, ships[i].ease, ships[i].least) = (0, 1, 0); continue }
            // In line ahead he eases her sooner than he leaves the line.
            let stiff: Float = squad.form == .ahead && !squad.loose && squad.lead != i ? 0.7 : 0.28
            var best: Float = 1e9
            // Whoever is under way may ease her or go astern; whoever lies still in somebody's way gets under way.
            for (ease, least) in a.pace < 0.4 ? [(Float(1), Float(0)), (1, 0.6), (1, 1)] : rig.drive == .sail ? [(1, 0), (0.55, 0), (0.1, 0)] : [(1, 0), (0.55, 0), (0.1, 0), (-0.35, 0)] {
                for sheer in [Float(0), -0.22, 0.22, -0.45, 0.45, -0.8, 0.8, -1.25, 1.25, -1.8, 1.8] {
                    // To the right if it is all one; and he does not change his mind for nothing.
                    var cost = stiff * abs(sheer) + 0.2 * (1 - ease) + 0.1 * least + (sheer > 0 ? 0.03 : 0) + 0.07 * abs(sheer - a.sheer) + 0.05 * abs(ease - a.ease)
                    if rig.drive == .sail, abs(turn(up, a.course + sheer)) < 0.95 { cost += 1.5 }
                    guard cost < best else { continue }
                    cost += price(sheer, least > 0 ? max(a.pace, least) : a.pace * ease, &mine)
                    guard cost < best else { continue }
                    for k in [count / 3, count * 2 / 3, count - 1] where sea.depth(at: SIMD2(mine[k].x, mine[k].y)) < sea.draught * 1.4 { cost += 0.8 }
                    if cost < best { (best, ships[i].sheer, ships[i].ease, ships[i].least) = (cost, sheer, ease, least) }
                }
            }
        }
    }

    /// Something to run into: whatever is not far under yet.
    @inline(__always) func solid(_ i: Int) -> Bool { ships[i].state != .gone && ships[i].under < 0.5 && (ships[i].state != .sinks || ships[i].gone < Armada.under) }
    /// How far a ship has gone down when others can go over her.
    package static let under: Float = 0.75
    /// What a hull weighs, beside another: as long as it is, and as deep as it is wide.
    static func weight(_ r: Rig) -> Float { r.long * r.wide * r.wide }
    /// Two hulls that touch: where, from the middle of each; which way it is from one to the other; how far each lies in the other; and how far along itself each is touched, -1 its stern, 1 its bow.
    struct Touch { let i: Int, j: Int, out: SIMD2<Float>, ri: SIMD2<Float>, rj: SIMD2<Float>, press: Float, u: Float, w: Float }

    /// They stop each other as the weight and the way of each have it, and swing each other round. How fast they closed; and what weight, seen from where they touch, was behind it.
    @discardableResult mutating func collide(_ t: Touch, _ rigs: [Rig], _ dt: Float) -> (closing: Float, behind: Float) {
        func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }
        let a = ships[t.i], b = ships[t.j], li = rigs[Int(a.rig)], lj = rigs[Int(b.rig)], hi = heading(a.head), hj = heading(b.head)
        // The water holds a hull that is pushed sideways more than one that is pushed along.
        let wi = Armada.weight(li), wj = Armada.weight(lj), mi = wi * (1 + abs(cross(hi, t.out))), mj = wj * (1 + abs(cross(hj, t.out))), si = wi * li.long * li.long * 0.12, sj = wj * lj.long * lj.long * 0.12
        // Hulls that have gone into each other work free slowly.
        let free = min(max(t.press - min(li.wide, lj.wide) * 0.15, 0) * 3, 5) * dt
        ships[t.i].at -= t.out * free * mj / (mi + mj)
        ships[t.j].at += t.out * free * mi / (mi + mj)
        let past = hj * b.speed + b.slip + leftOf(t.rj) * (turn(b.headed, b.head) / dt) - hi * a.speed - a.slip - leftOf(t.ri) * (turn(a.headed, a.head) / dt), closing = -simd_dot(past, t.out)
        guard closing > 0 else { return (0, 0) }
        let ci = cross(t.ri, t.out), cj = cross(t.rj, t.out), behind = 1 / (1 / mi + 1 / mj + ci * ci / si + cj * cj / sj)
        // Not at one blow: timber and plate give way for a moment first. What slides past rubs.
        let push = closing * behind * (1 - exp(-dt * 12)), along = leftOf(t.out), rub = min(max(simd_dot(past, along) * behind * 0.3, -push * 0.3), push * 0.3), blow = t.out * push - along * rub
        for (k, h, r, m, s, f) in [(t.i, hi, t.ri, mi, si, -blow), (t.j, hj, t.rj, mj, sj, blow)] {
            let way = simd_dot(f, h) / m
            ships[k].speed += way
            ships[k].slip += f / m - h * way
            ships[k].swing += cross(r, f) / s
        }
        return (closing, behind)
    }

    /// What it costs them: least whoever is much the heavier, and most whoever has it in her side. A bump costs nothing.
    mutating func crash(_ t: Touch, _ closing: Float, _ behind: Float, _ rigs: [Rig], _ sea: Sea) {
        let swift = rigs[0].speed, hard = closing - swift * 0.35
        guard hard > 0, clock - ships[t.i].crashed > 1 || clock - ships[t.j].crashed > 1 else { return }
        let toll = 2 * hard * hard * behind / (swift * swift), at = ships[t.i].at + t.ri, friends = ships[t.i].side == ships[t.j].side
        for (x, y, on, dir) in [(t.i, t.j, t.u, t.out), (t.j, t.i, t.w, -t.out)] {
            let rig = rigs[Int(ships[x].rig)], bow = on > 0.85 && simd_dot(heading(ships[x].head), dir) > 0.5
            // Its fuse is live from the moment the swarm is let go.
            if friends, rig.bomb > 0, rig.drive == .screw, fights(x), squads[Int(ships[x].squad)].loose { burst(x, y, sea); continue }
            let harm = toll / Armada.weight(rig) * (bow ? (rig.ram > 0 ? 0.25 : 0.6) : 1.3)
            ships[x].hull -= harm * rig.hull
            ships[x].drive = max(ships[x].drive - harm * 0.4, 0.1)
            ships[x].crashed = clock
            // Whoever went in with her bow backs out, unless what she struck is nothing to her.
            if bow, fights(x), Armada.weight(rigs[Int(ships[y].rig)]) > 0.25 * Armada.weight(rig) { ships[x].back = max(ships[x].back, 2.4) }
        }
        let size = min(rigs[Int(ships[t.i].rig)].wide, rigs[Int(ships[t.j].rig)].wide) + 4 + hard * 0.4
        bang(.ram, at, size, side: Int(ships[t.i].side), way: t.out)
        bang(.splash, at, size * 0.9)
    }

    /// The shortest way from one hull to another, each a line either way of its middle; and how far along each it starts and ends, -1 the stern and 1 the bow.
    static func between(_ a: SIMD2<Float>, _ u: SIMD2<Float>, _ b: SIMD2<Float>, _ v: SIMD2<Float>) -> (SIMD2<Float>, Float, Float) {
        let d = b - a, uu = simd_length_squared(u), vv = simd_length_squared(v), uv = simd_dot(u, v), ud = simd_dot(u, d), vd = simd_dot(v, d), det = uu * vv - uv * uv
        var s: Float = det > 1e-3 * uu * vv ? min(max((ud * vv - vd * uv) / det, -1), 1) : 0
        var t = min(max((s * uv - vd) / max(vv, 1e-3), -1), 1)
        s = min(max((ud + t * uv) / max(uu, 1e-3), -1), 1)
        t = min(max((s * uv - vd) / max(vv, 1e-3), -1), 1)
        return (d + v * t - u * s, s, t)
    }
}
