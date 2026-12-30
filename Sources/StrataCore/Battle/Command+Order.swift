import Foundation
import simd

/// The ground a body of men stands on, as a rectangle: its middle, the way its files run, and half as long and half as wide.
struct Plot {
    var at: SIMD2<Float>, ahead: SIMD2<Float>, half: SIMD2<Float>
    var aside: SIMD2<Float> { SIMD2(-ahead.y, ahead.x) }
    var area: Float { 4 * half.x * half.y }
    /// Whether anybody has to keep off it, and how far its middle is from its corners.
    var kept = true, reach: Float = 0
    /// How far it is from another, below nothing where they lie on each other, and the shortest way out of that one.
    @inline(__always) func off(_ o: Plot) -> (gap: Float, way: SIMD2<Float>) {
        let d = at - o.at, c = abs(simd_dot(ahead, o.ahead)), s = max(1 - c * c, 0).squareRoot()
        var gap = -Float.infinity, way = ahead
        @inline(__always) func along(_ axis: SIMD2<Float>, _ room: Float) { let x = simd_dot(d, axis), g = abs(x) - room; if g > gap { (gap, way) = (g, x < 0 ? -axis : axis) } }
        along(o.ahead, o.half.x + c * half.x + s * half.y)
        along(o.aside, o.half.y + s * half.x + c * half.y)
        along(ahead, half.x + c * o.half.x + s * o.half.y)
        along(aside, half.y + s * o.half.x + c * o.half.y)
        return (gap, way)
    }
    func holds(_ p: SIMD2<Float>) -> Bool { let d = p - at; return abs(simd_dot(d, ahead)) < half.x && abs(simd_dot(d, aside)) < half.y }
}

/// Marching order: no formed body of men walks through another of its own side.
extension Command {
    /// Whether a unit keeps its ranks, and others of its side have to keep off its ground: whoever is in open order lets them through, and so do guns that
    /// stand, with their intervals between them.
    func formed(_ i: Int) -> Bool {
        let u = units.baseAddress! + i
        return u.pointee.report.men >= 1 && !u.pointee.phantom && !u.pointee.aboard && u.pointee.shape != .loose && !(u.pointee.arm == .guns && u.pointee.way.first == nil)
    }
    /// The point of a column's own way so far behind its front.
    private func trodden(_ i: Int, _ back: Float) -> SIMD2<Float> {
        let q = min(max(back / Command.apart, 0), Float(Command.trail) - 1.01), k = Int(q), first = i * Command.trail
        return simd_mix(trails[first + k], trails[first + k + 1], SIMD2(repeating: q - Float(k)))
    }
    /// The ground its men are drawn up on, as the workbench measures it: about where they report to be, and a column's piece by piece along its way.
    fileprivate func grounds(_ i: Int) -> [Plot] {
        let u = units[i], e = u.extent
        guard u.shape == .column else { return [Plot(at: u.report.at, ahead: u.face, half: SIMD2(e.x / 2, e.y))] }
        let n = max(Int((e.x / 18).rounded()), 1), long = e.x / Float(n), off = u.report.at - trodden(i, e.x / 2)
        return (0..<n).map { k in
            let a = trodden(i, Float(k) * long), b = trodden(i, Float(k + 1) * long), d = a - b, far = simd_length(d)
            return Plot(at: (a + b) / 2 + off, ahead: far > 0.1 ? d / far : u.face, half: SIMD2(long / 2, e.y))
        }
    }

    // MARK: Right of way

    /// Whether armies march in order here: in the open field by day, and before a fortress. Trenches and a city have orders of their own.
    var keepsOrder: Bool { staffed && time >= 0 && campaign == nil }
    /// The ground each unit keeps others off, as things stand.
    func survey() {
        if plots.count != units.count { plots = Array(repeating: Plot(at: .zero, ahead: SIMD2(1, 0), half: .zero), count: units.count) }
        for i in units.indices { plots[i] = plot(i) }
    }
    func plot(_ i: Int) -> Plot {
        let u = units.baseAddress! + i, e = u.pointee.extent
        var p = Plot(at: u.pointee.at - u.pointee.face * e.x / 2, ahead: u.pointee.face, half: SIMD2(e.x / 2, e.y))
        if u.pointee.shape == .column {
            let tail = trodden(i, e.x), d = u.pointee.at - tail, far = simd_length(d)
            if far > 1 { (p.at, p.ahead, p.half.x) = ((u.pointee.at + tail) / 2, d / far, far / 2) }
        }
        // Whoever is locked in a fight is where his men have got to.
        if u.pointee.report.engaged > 0.04 || simd_distance_squared(u.pointee.report.at, p.at) > 900 { p.at = u.pointee.report.at }
        // Horse that sallies does not wait for foot to make way.
        p.kept = formed(i) && !broken(i) && besieging?.tasks[i].role != .sally
        // In the ditch and in the gap there is no going round anybody: whoever storms presses on there, and so he does where he has been held up for long.
        if let t = besieging?.tasks[i], u.pointee.side == 0, t.role == .storm, t.step == 2, (-25..<80).contains(Stronghold.off(u.pointee.at, hold.corners)) || u.pointee.held > 4 { p.kept = false }
        p.reach = simd_length(p.half)
        return p
    }
    /// The ground a unit needs to go where it goes: a column's head, as the rest goes where that has been, or all of it.
    private func tread(_ i: Int) -> Plot {
        let u = units.baseAddress! + i, e = u.pointee.extent, long = u.pointee.shape == .column ? min(e.x / 2, 14) : e.x / 2
        return Plot(at: u.pointee.at - u.pointee.face * long, ahead: u.pointee.face, half: SIMD2(long, e.y), kept: true, reach: (long * long + e.y * e.y).squareRoot())
    }
    /// Whether one unit gives way to another: whoever marches to whoever stands or fights, whoever is behind to whoever is before him, and otherwise the later to the earlier.
    private func gives(_ i: Int, to j: Int) -> Bool {
        let u = units.baseAddress! + i, v = units.baseAddress! + j
        if u.pointee.report.engaged > 0.04 { return false }
        if v.pointee.report.engaged > 0.04 { return true }
        guard let goes = u.pointee.way.first else { return v.pointee.way.first == nil && i > j }
        guard let comes = v.pointee.way.first else { return true }
        let d = plots[j].at - plots[i].at, before = simd_dot(d, goes - u.pointee.at) > 0, behind = simd_dot(d, comes - v.pointee.at) < 0
        return before == behind ? i > j : before
    }
    /// Whether a unit goes in for another that is spent, and may go through it: it is upon the enemy, and the other has had enough of him.
    private func relieves(_ i: Int, _ j: Int) -> Bool {
        let u = units.baseAddress! + i, v = units.baseAddress! + j
        return u.pointee.charges && u.pointee.foe < 150 && v.pointee.report.engaged > 0.04 && (v.pointee.report.men < 0.8 * Float(v.pointee.men) || v.pointee.report.nerve < 0.9)
    }
    /// The next stretch of a corps that pushes on, from where one of it stands: beside the others, not in their tracks; nil where the ground does not let him.
    func abreast(_ k: Corps, _ here: SIMD2<Float>) -> Route? {
        guard keepsOrder, pours(k), k.stride != .zero, open(here, here + k.stride) else { return nil }
        return [here + k.stride]
    }
    /// Whether a unit that marches any distance does so in column. Lines one behind the other go forward as they stand; to a flank they go by files, or they would sweep over each other.
    func files(_ u: Unit, _ k: Corps, _ go: SIMD2<Float>) -> Bool {
        let far = simd_length(go)
        return !keepsOrder || u.arm == .guns || far > 1 && simd_dot(go, k.face) < (u.shape == .column ? 0.8 : 0.7) * far
    }
    /// How a unit stands for the sake of others of its own, once its captain has said how he would have it. A line that has been held up behind others closes into a block, for which there is
    /// room between them; and bowmen and musketeers who stand in the way of their own foot or horse open their ranks to let them through, and close them again behind them.
    /// `was`: how it stood until now. Nobody changes that where there is no room for it.
    func fit(_ i: Int, was: Shape) {
        let u = units.baseAddress! + i
        defer { plots[i] = plot(i) }
        if u.pointee.arm == .foot || u.pointee.arm == .horse, u.pointee.shape == .line, u.pointee.drill.knows(.block) {
            if u.pointee.held > 1.5 { u.pointee.narrow = time + 9 }
            if u.pointee.narrow > time { u.pointee.shape = .block }
        }
        if u.pointee.shape != was, u.pointee.shape != .loose, was != .loose, u.pointee.foe > 130 {
            let new = plot(i), old = plots[i]
            for k in 0..<8 where u.pointee.beside[k] >= 0 {
                let j = Int(u.pointee.beside[k])
                guard plots[j].kept, simd_distance(plots[j].at, new.at) < plots[j].reach + new.reach, case let gap = new.off(plots[j]).gap, gap < -3, gap < old.off(plots[j]).gap - 2 else { continue }
                u.pointee.shape = was
                break
            }
        }
        guard u.pointee.arm == .rifles, u.pointee.shape == .line, u.pointee.drill.knows(.loose) else { return }
        if u.pointee.opens < time {
            let comes = (0..<8).contains { k in
                let j = Int(u.pointee.beside[k])
                guard j >= 0, plots[j].kept, units[j].arm == .foot || units[j].arm == .horse, units[j].report.engaged <= 0.04, let next = units[j].way.first else { return false }
                return simd_dot(next - units[j].at, plots[i].at - plots[j].at) > 0 && plots[j].off(plots[i]).gap < 36
            }
            u.pointee.opens = comes ? time + 4.5 : 0
        }
        if u.pointee.opens > 0 { u.pointee.shape = .loose }
    }
    /// Two of a sort in one corps, each on its way through the other to a place in the same line, take each other's.
    @discardableResult private func exchange(_ i: Int, _ j: Int) -> Bool {
        let u = units.baseAddress! + i, v = units.baseAddress! + j
        guard u.pointee.troop == v.pointee.troop, u.pointee.corps == v.pointee.corps, u.pointee.side == v.pointee.side, !u.pointee.phantom, !v.pointee.phantom else { return false }
        func far(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { simd_distance_squared(a, b) }
        let now = far(u.pointee.at, u.pointee.post) + far(v.pointee.at, v.pointee.post), then = far(u.pointee.at, v.pointee.post) + far(v.pointee.at, u.pointee.post)
        guard then + 200 < now else { return false }
        (u.pointee.post, v.pointee.post) = (v.pointee.post, u.pointee.post)
        (u.pointee.facing, v.pointee.facing) = (v.pointee.facing, u.pointee.facing)
        (u.pointee.berth, v.pointee.berth) = (v.pointee.berth, u.pointee.berth)
        (u.pointee.station, v.pointee.station) = (v.pointee.station, u.pointee.station)
        (u.pointee.front, v.pointee.front) = (v.pointee.front, u.pointee.front)
        return true
    }
    /// Hands the places of a corps out so that no two of a sort cross on the way to them.
    func sort(_ s: Staff, _ c: Int) {
        let mine = s.corps[c].units.filter { units[$0].report.men >= 1 }
        for _ in 0..<4 {
            var any = false
            for (k, i) in mine.enumerated() { for j in mine[(k + 1)...] where exchange(i, j) { any = true } }
            if !any { return }
        }
    }

    /// Looks some seconds ahead along the way: who will be in it then, and whether to go round him on one side or the other, or wait till he has passed. What is decided holds until the next look,
    /// and is not lightly changed then.
    func steer(_ i: Int, _ dt: Float) {
        let u = units.baseAddress! + i
        u.pointee.eyes -= dt
        guard let next = u.pointee.way.first, u.pointee.report.engaged <= 0.04 else { (u.pointee.veer, u.pointee.held, u.pointee.waits) = (0, 0, false); return }
        guard u.pointee.eyes <= 0 else { return }
        u.pointee.eyes = imagined ? 1 : 0.6
        let go = next - u.pointee.at, far = simd_length(go), v = max(pace(u.pointee) * field.going[field.index(u.pointee.at)], 4)
        guard far > 4 else { (u.pointee.veer, u.pointee.waits) = (0, false); return }
        let own = tread(i), ahead = go / far, reach = min(far, max(150, 3 * v)), T = reach / v, shifts = shifts(u)
        // Who matters: whoever is near enough to meet, and is not already where this one is going, for then it stops beside him.
        var who: (SIMD8<Int32>, Int) = (SIMD8(repeating: -1), 0)
        for k in 0..<8 where u.pointee.beside[k] >= 0 {
            let j = Int(u.pointee.beside[k])
            guard plots[j].kept, simd_distance(plots[j].at, own.at) < own.reach + plots[j].reach + reach + simd_length(units[j].moved) * T, gives(i, to: j) || units[j].moved == .zero, !relieves(i, j) else { continue }
            who.0[who.1] = Int32(j)
            who.1 += 1
        }
        /// How soon one going that way would run into somebody, as a part of how far he looks; 1 for not at all. And into whom.
        func clear(_ way: SIMD2<Float>) -> (Float, Int) {
            var soon: Float = 1, whom = -1
            let steps = besieging == nil ? 6 : 12
            for k in 0..<who.1 {
                let j = Int(who.0[k]), drift = units[j].moved
                let was = own.off(plots[j]).gap
                for n in 1...steps {
                    let part = Float(n) / Float(steps)
                    guard part < soon else { break }
                    var p = own, q = plots[j]
                    let t = part * T
                    p.at = u.pointee.at + way * (v * t) - (shifts ? u.pointee.face : way) * own.half.x
                    if !shifts { p.ahead = way }
                    q.at += drift * t
                    let gap = p.off(q).gap
                    if gap < min(was, 0) - 1 { (soon, whom) = (part, j); break }
                }
            }
            return (soon, whom)
        }
        let straight = clear(ahead)
        guard straight.0 < 1 else { (u.pointee.veer, u.pointee.waits) = (0, false); return }
        if besieging == nil, !pours(staffs[u.pointee.side].corps[u.pointee.corps]), exchange(i, straight.1) { u.pointee.way = [u.pointee.station]; units[straight.1].way = [units[straight.1].station]; u.pointee.veer = 0; return }
        // At the end of his way he comes up beside or behind whoever stands there.
        if far < own.reach + plots[straight.1].reach, units[straight.1].way.first == nil, far < 90 { (u.pointee.veer, u.pointee.waits) = (0, false); return }
        // To wait costs the more the longer he has waited, and nothing is to be had by waiting for somebody who stands.
        var best = (units[straight.1].moved == .zero ? 2.4 : 1.5) + 0.25 * u.pointee.held, veer: Float = 0, waits = true
        for a in [0, 0.35, -0.35, 0.75, -0.75, 1.2, -1.2, 1.7, -1.7] as [Float] {
            let way = SIMD2(ahead.x * cos(a) - ahead.y * sin(a), ahead.x * sin(a) + ahead.y * cos(a)), c = a == 0 ? straight.0 : clear(way).0
            guard field.going[field.index(u.pointee.at + way * min(reach, 40))] > 0, field.going[field.index(u.pointee.at + way * min(reach, 80))] > 0 else { continue }
            let cost = 0.6 * abs(a) + 2.5 * (1 - c) + 0.45 * abs(a - u.pointee.veer)
            if cost < best { (best, veer, waits) = (cost, a, false) }
        }
        (u.pointee.veer, u.pointee.waits) = (veer, waits)
    }
    /// Whether a unit only shifts its ground, and keeps its front as it does.
    func shifts(_ u: UnsafePointer<Unit>) -> Bool { u.pointee.shape != .column && !u.pointee.charges && u.pointee.way.last.map { simd_distance($0, u.pointee.at) < 130 } ?? true }

    /// The step a unit takes, no further than the others leave it room for; and whoever has got onto another's ground makes his way off it.
    /// `wish`: how far it would have gone.
    func keep(_ i: Int, _ from: SIMD2<Float>, _ was: SIMD2<Float>, _ wish: Float, _ dt: Float) {
        let u = units.baseAddress! + i
        guard plots[i].kept, !u.pointee.flees else { return }
        let meant = u.pointee.at - from
        // Nor does a line turn where it would sweep over them.
        if u.pointee.shape != .column, simd_dot(was, u.pointee.face) < 0.99995 {
            let e = u.pointee.extent
            func turned(_ face: SIMD2<Float>) -> Plot { Plot(at: from - face * e.x / 2, ahead: face, half: SIMD2(e.x / 2, e.y)) }
            let old = turned(was), new = turned(u.pointee.face), reach = simd_length(old.half)
            for k in 0..<8 where u.pointee.beside[k] >= 0 {
                let p = plots[Int(u.pointee.beside[k])]
                guard p.kept, simd_distance(p.at, new.at) < p.reach + reach, case let gap = new.off(p).gap, gap < -2, gap < old.off(p).gap - 0.05 else { continue }
                u.pointee.face = was
                break
            }
        }
        var step = meant, own = tread(i)
        own.at += from - u.pointee.at
        // It slows as it comes up to them, and then goes as they go: nobody stops and starts behind another.
        let ease = 0.5 * u.pointee.drill.pace * dt, soft = 1 - exp(-6 * dt)
        for pass in 0..<2 { for k in 0..<8 where u.pointee.beside[k] >= 0 {
            let j = Int(u.pointee.beside[k])
            guard plots[j].kept, simd_distance_squared(plots[j].at, own.at) < (own.reach + plots[j].reach + 40) * (own.reach + plots[j].reach + 40), !relieves(i, j) else { continue }
            let (gap, way) = own.off(plots[j]), into = -simd_dot(step, way), room = max((gap + 1) * soft - simd_dot(units[j].moved, way) * dt, 0)
            if into > room { if pass == 0 { step += way * (into - room) } else if into > room + 0.5 { step = .zero } }
            if pass == 0, gap < -1, u.pointee.report.engaged <= 0.04, gives(i, to: j) { step += way * min((-1 - gap) * soft, ease) }
        } }
        if step != meant {
            let to = simd_clamp(from + step, SIMD2(4, 4), SIMD2<Float>(field.size) - 4)
            u.pointee.at = field.going[field.index(to)] > 0 ? to : from
        }
        let far = simd_length(meant)
        u.pointee.held = wish > 0.01 && simd_dot(u.pointee.at - from, meant) < 0.3 * wish * far || u.pointee.waits ? min(u.pointee.held + dt, 20) : max(u.pointee.held - dt, 0)
    }
}

/// For the workbench: for how many seconds of a battle two formed units of one side lay across each other by more than a fifth of the smaller one's ground, while at least one of
/// them was on the march; by what they were about, and where it was worst.
package struct Crossings {
    package enum Cause: String, CaseIterable {
        case fight = "going in through those who fight", stand = "through those of its corps who stand", march = "of one corps, both on the march", others = "through another corps that stands", ways = "corps whose ways cross"
    }
    package private(set) var seconds: [Cause: Float] = [:], sides = [Float](repeating: 0, count: 4), spots: [(time: Float, seconds: Float, at: SIMD2<Float>, a: Int, b: Int, cause: Cause)] = []
    private var last: [SIMD2<Float>] = [], then: Float = -.infinity, open: [SIMD2<Int32>: Int] = [:]
    package init() {}
    package var all: Float { seconds.values.reduce(0, +) }

    /// Looks at the field every half second.
    package mutating func look(_ c: Command) {
        guard c.time >= then + 0.49, c.time >= 0 else { return }
        let dt = min(c.time - then, 0.5)
        let was = last
        (last, then) = (c.units.map(\.report.at), c.time)
        guard was.count == last.count else { return }
        let live = c.units.indices.filter { c.formed($0) && !c.broken($0) }, ground = live.map { c.grounds($0) }, reach = live.map { let e = c.units[$0].extent; return simd_length(SIMD2(e.x / 2, e.y)) }
        for (m, i) in live.enumerated() {
            for n in (m + 1)..<max(live.count, m + 1) {
                let j = live[n], u = c.units[i], v = c.units[j]
                guard u.side == v.side, simd_distance(last[i], last[j]) < reach[m] + reach[n] else { continue }
                let goes = simd_distance(last[i], was[i]) > 4 * dt && u.report.engaged <= 0.04, comes = simd_distance(last[j], was[j]) > 4 * dt && v.report.engaged <= 0.04
                guard goes || comes else { continue }
                func size(_ k: Int) -> Float { ground[k].reduce(Float(0)) { $0 + $1.area } }
                let (small, large) = size(m) < size(n) ? (m, n) : (n, m)
                var on = 0, points = 0
                for p in ground[small] { for y in 0..<8 { for x in 0..<8 {
                    let along = p.half.x * (Float(x) / 3.5 - 1), across = p.half.y * (Float(y) / 3.5 - 1), q: SIMD2<Float> = p.at + p.ahead * along + p.aside * across
                    points += 1
                    if ground[large].contains(where: { $0.holds(q) }) { on += 1 }
                } } }
                let key = SIMD2(Int32(i), Int32(j))
                guard on * 5 > points else { continue }
                let both = goes && comes, cause: Cause
                if u.report.engaged > 0.04 || v.report.engaged > 0.04 { cause = .fight } else if u.corps == v.corps { cause = both ? .march : .stand } else { cause = both ? .ways : .others }
                seconds[cause, default: 0] += dt
                sides[u.side] += dt
                if let k = open[key], c.time - spots[k].time - spots[k].seconds < 2 { spots[k].seconds += dt } else { open[key] = spots.count; spots.append((c.time, dt, last[i], i, j, cause)) }
            }
        }
    }
    package var words: String {
        String(format: "%.0f pair-seconds of formed units across each other (%.0f of side 0, %.0f of side 1)", all, sides[0], sides[1]) + (seconds.isEmpty ? "" : ": ") + Cause.allCases.compactMap { c in seconds[c].map { String(format: "%.0f \(c.rawValue)", $0) } }.joined(separator: ", ")
    }
    /// The longest of them.
    package func worst(_ n: Int) -> [String] {
        spots.sorted { $0.seconds > $1.seconds }.prefix(n).map { String(format: "from %.0f s for %.1f s at %.0f,%.0f: units %d and %d, ", $0.time, $0.seconds, $0.at.x, $0.at.y, $0.a, $0.b) + $0.cause.rawValue }
    }
}
