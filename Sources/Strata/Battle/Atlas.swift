import Metal
import simd
import StrataCore

/// The generals' plans as they are drawn (Shaders/Battle/Plan.metal, whose records this mirrors): their roads smoothed into the sweep of an
/// arrow, those just given up as well, and who holds the ground.
final class Atlas {
    struct Point { var at: SIMD2<Float>, side: SIMD2<Float>, along: Float, spare: Float = 0 }
    struct Sweep { var kind: UInt32, side: UInt32, long: Float, wide: Float, made: Float, sets: Float, ends: Float = 0, done: Float, seed: Float }
    struct Arrow { let points: MTLBuffer, count: Int, body: Body; var sweep: Sweep }
    /// Corps that go the same way to do the same thing: one arrow, along the road of the hindmost. share: of the arrow's weight and of its road, each corps's.
    struct Body { var lead: Scheme.Move, corps: [(move: Int, share: Float, road: Float)] }

    struct Citadel {
        var at: SIMD2<Float>, beat: Float = 0, threat: Float = 0, fell: Float = 0, side: UInt32
        /// Heartbeats a second.
        var haste: Float { 0.9 + 1.7 * threat }
    }
    /// As the soldiers' bursts are, but for the eye alone.
    struct Burst { var at: SIMD2<Float>, size: Float, hurt: Float = 0, born: UInt32, side: UInt32, seed: UInt32, kind: UInt32 }

    private(set) var arrows: [Arrow] = [], citadels: [Citadel], ruins: [Burst] = []
    /// Of each unit, 0 to 1: how much it has on its hands.
    private(set) var stir: [Float]
    /// Who held each square at the last tick and the one before.
    private(set) var held: [SIMD4<Float>], before: [SIMD4<Float>]
    let squares: SIMD2<Int>
    private let device: MTLDevice
    /// When each side made the plan that is drawn, and when it was beaten.
    private var made: [Float?], fell: [Float?]

    init(_ device: MTLDevice, _ command: Command) {
        self.device = device
        (squares, held, before) = (command.sway.size, command.sway.held, command.sway.held)
        citadels = command.seats.enumerated().map { Citadel(at: $1.at, side: UInt32($0)) }
        stir = Array(repeating: 0, count: command.units.count)
        made = Array(repeating: nil, count: command.sides)
        fell = made
    }

    /// What fell in this tick, if a seat did. Times are the onlooker's from here on, `slow` of his seconds to one of battle.
    func tick(_ c: Command, _ n: UInt32, pace: Float) -> Burst? {
        let now = Float(n - 1) / pace, slow = Float(Battle.rate) / pace
        var fall: Burst?
        arrows.removeAll { $0.sweep.ends > 0 && now - $0.sweep.ends > 1.6 }
        for s in 0..<c.sides {
            let over = c.beaten[s] || c.victor != nil
            if c.beaten[s] || c.seats[s].fell != nil, fell[s] == nil {
                fell[s] = made[s] == nil ? now - 100 : now
                citadels[s].fell = max(fell[s]!, 0.01)
                if made[s] != nil {
                    let winner = c.sides == 2 ? 1 - s : c.victor ?? s
                    ruins.append(Burst(at: c.seats[s].at, size: 46, born: n, side: UInt32(winner), seed: UInt32(s) + 77, kind: 2))
                    fall = ruins.last
                }
            }
            citadels[s].at = c.seats[s].at
            citadels[s].threat += (c.seats[s].threat - citadels[s].threat) * 0.1
            citadels[s].beat += citadels[s].haste / pace
            if over || made[s] != c.schemes[s].made {
                for i in arrows.indices where arrows[i].sweep.side == s && arrows[i].sweep.ends == 0 { arrows[i].sweep.ends = now }
                if !over {
                    let bodies = Atlas.bodies(c.schemes[s].moves), lanes = Atlas.lanes(bodies.map(\.lead))
                    arrows += bodies.indices.compactMap { arrow(s, $0, bodies[$0], lanes[$0], c.schemes[s].made * slow, slow) }
                }
                made[s] = c.schemes[s].made
            }
        }
        for i in arrows.indices where arrows[i].sweep.ends == 0 {
            let moves = c.schemes[Int(arrows[i].sweep.side)].moves
            let done = arrows[i].body.corps.reduce(Float(0)) { $0 + (moves.indices.contains($1.move) ? $1.share * (1 - (1 - moves[$1.move].done) * $1.road) : 0) }
            arrows[i].sweep.done += (done - arrows[i].sweep.done) * 0.06
        }
        for (i, u) in c.units.enumerated() {
            let busy: Float = u.report.engaged > 0.02 ? 1 : u.charges ? 0.8 : u.target != nil ? 0.45 : 0
            stir[i] += (busy - stir[i]) * (busy > stir[i] ? 0.15 : 0.04)
        }
        before = held
        held = c.sway.held
        // Whoever is beaten loses his land from his seat outwards.
        for s in 0..<c.sides {
            guard let f = fell[s] else { continue }
            let gone = (now - f) * 420
            for i in held.indices {
                let far = simd_distance((SIMD2<Float>(SIMD2(i % squares.x, i / squares.x)) + 0.5) * 32, c.seats[s].at)
                held[i][s] *= min(max((far - gone) / 90, 0), 1)
            }
        }
        return fall
    }

    /// The plans are drawn afresh, one after another, as the light comes up on a battle that has already begun.
    func unveil(at time: Float) { for i in arrows.indices { arrows[i].sweep.made = time + 0.6 + 0.12 * Float(i % 8) } }

    private static func bodies(_ moves: [Scheme.Move]) -> [Body] {
        func long(_ m: Scheme.Move) -> Float { zip(m.way, m.way.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } }
        var bodies: [Body] = []
        for i in moves.indices.sorted(by: { long(moves[$0]) > long(moves[$1]) }) where moves[i].way.count > 1 {
            let m = moves[i]
            // Most of the shorter road lies along the longer one, and both come to much the same place.
            let k = bodies.firstIndex { b in
                b.lead.kind == m.kind && simd_distance(b.lead.way.last!, m.way.last!) < 110
                    && m.way.filter { p in b.lead.way.contains { simd_distance_squared($0, p) < 45 * 45 } }.count * 2 > m.way.count
            }
            guard let k else { bodies.append(Body(lead: m, corps: [(i, m.weight, 1)])); continue }
            bodies[k].corps.append((i, m.weight, min(long(m) / max(long(bodies[k].lead), 1), 1)))
            bodies[k].lead.weight += m.weight
            bodies[k].lead.sets = min(bodies[k].lead.sets, m.sets)
        }
        for k in bodies.indices { for j in bodies[k].corps.indices { bodies[k].corps[j].share /= max(bodies[k].lead.weight, 1e-3) } }
        return bodies
    }
    /// Arrows on one road are drawn side by side, in the order they set out from: how far to the side of it each goes, in units.
    private static func lanes(_ moves: [Scheme.Move]) -> [Float] {
        let go = moves.indices.filter { moves[$0].way.count > 1 && ![.hold, .reserve].contains(moves[$0].kind) }
        guard go.count > 1 else { return moves.map { _ in 0 } }
        let way = go.reduce(SIMD2<Float>()) { $0 + moves[$1].way.last! - moves[$1].way[0] }, left = SIMD2(-way.y, way.x)
        var lanes = moves.map { _ in Float(0) }
        for (k, i) in go.sorted(by: { simd_dot(moves[$0].way[0], left) < simd_dot(moves[$1].way[0], left) }).enumerated() { lanes[i] = (Float(k) - Float(go.count - 1) / 2) * 24 }
        return lanes
    }

    private func arrow(_ side: Int, _ i: Int, _ body: Body, _ lane: Float, _ made: Float, _ slow: Float) -> Arrow? {
        let m = body.lead
        guard var road = Atlas.smooth(m.way, lane) else { return nil }
        // It points at a seat, and does not lie on it.
        if m.kind != .hold, m.kind != .reserve { while road.count > 8, citadels.contains(where: { simd_distance($0.at, road.last!) < 30 }) { road.removeLast() } }
        let strong = max(m.weight, 0.5).squareRoot(), end = road.last!, ahead = simd_normalize(end - road[max(road.count - 8, 0)])
        var wide = 3.4 * strong
        switch m.kind {
        case .hold:
            // Along the line that is to be held, the enemy on its left.
            let across = SIMD2(ahead.y, -ahead.x), half = 14 + 9 * strong
            road = (0...16).map { let x = Float($0) / 8 - 1; return end + across * x * half - ahead * x * x * half * 0.18 }
        case .reserve:
            let r = 8 + 2.6 * strong
            road = (0...48).map { let a = Float($0) / 48 * 2 * .pi; return end + SIMD2(cos(a), sin(a)) * r }
        case .lure:
            // Its tail comes round from behind.
            let to = simd_normalize(road[min(7, road.count - 1)] - road[0]), left = SIMD2(-to.y, to.x), r = 24 + 2 * wide
            road = (1...14).reversed().map { let a = Float($0) / 14 * .pi * 1.05; return road[0] + left * r * (1 - cos(a)) - to * r * sin(a) } + road
        default: break
        }
        wide = min(wide, 26)
        var points: [Point] = [], along: Float = 0
        for i in road.indices {
            if i > 0 { along += simd_distance(road[i - 1], road[i]) }
            var d = road[min(i + 1, road.count - 1)] - road[max(i - 1, 0)]
            if m.kind == .reserve { let o = road[i] - end; d = SIMD2(o.y, -o.x) }
            let t = simd_length(d) > 1e-3 ? simd_normalize(d) : SIMD2(1, 0)
            points.append(Point(at: road[i], side: SIMD2(-t.y, t.x), along: along))
        }
        guard along > 20, let b = points.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return nil }
        return Arrow(points: b, count: points.count, body: body, sweep: Sweep(kind: m.kind.rawValue, side: UInt32(side), long: along, wide: wide, made: max(made, 0.5) + 0.12 * Float(i % 8),
                                                                               sets: m.sets * slow, done: 0, seed: Float(side * 64 + i)))
    }
    /// The road in even steps of 6 units, its ends where they were and every corner drawn out into a curve.
    private static func smooth(_ way: [SIMD2<Float>], _ lane: Float) -> [SIMD2<Float>]? {
        guard way.count > 1 else { return nil }
        var road = [way[0]], left: Float = 6
        for (a, b) in zip(way, way.dropFirst()) {
            let far = simd_distance(a, b)
            var at = left
            while at <= far { road.append(simd_mix(a, b, SIMD2(repeating: at / far))); at += 6 }
            left = at - far
        }
        guard road.count > 3 else { return nil }
        for _ in 0..<180 {
            var last = road[0]
            for i in 1..<(road.count - 1) { let here = road[i]; road[i] = 0.25 * last + 0.5 * here + 0.25 * road[i + 1]; last = here }
        }
        return road.indices.map { i in
            let d = road[min(i + 1, road.count - 1)] - road[max(i - 1, 0)], x = Float(i) / Float(road.count - 1)
            return simd_length(d) > 1e-3 ? road[i] + simd_normalize(SIMD2(-d.y, d.x)) * lane * sin(min(x * 2.4, 0.82 * .pi)) : road[i]
        }
    }
}
