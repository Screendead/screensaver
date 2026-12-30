import Metal
import simd
import StrataCore

/// The generals' plans as they are drawn (Shaders/Battle/Plan.metal, whose records this mirrors): their roads smoothed into the sweep of an
/// arrow, those just given up as well, and who holds the ground.
final class Atlas {
    /// `was`: at the last tick but one.
    struct Point { var at: SIMD2<Float>, side: SIMD2<Float>, wasAt: SIMD2<Float>, wasSide: SIMD2<Float>, along: Float, wasAlong: Float }
    struct Sweep { var kind: UInt32, side: UInt32, great: UInt32, seed: UInt32, long: Float = 0, was: Float = 0, wide: Float, made: Float, sets: Float, ends: Float = 0, bold: Float = 0, rest: Float = 0.2 }
    struct Arrow {
        var key: Int
        var sweep: Sweep, points: MTLBuffer
        let count = Atlas.joints
        /// The road it was last given, the line it is to lie along, where it lies, and where it lay at the tick before.
        fileprivate var way: [SIMD2<Float>], to: [SIMD2<Float>]
        fileprivate(set) var line: [SIMD2<Float>], last: [SIMD2<Float>]
    }
    private static let joints = 96

    struct Citadel {
        var at: SIMD2<Float>, beat: Float = 0, threat: Float = 0, fell: Float = 0, side: UInt32
        /// Heartbeats a second.
        var haste: Float { 0.9 + 1.7 * threat }
    }
    /// As the soldiers' bursts are, but for the eye alone.
    struct Burst { var at: SIMD2<Float>, size: Float, hurt: Float = 0, born: UInt32, side: UInt32, seed: UInt32, kind: UInt32 }

    /// The small marks first, so that the great arrows lie over them.
    private(set) var arrows: [Arrow] = [], citadels: [Citadel], ruins: [Burst] = []
    /// Of each unit, 0 to 1: how much it has on its hands, or in trenches is to be seen of it (Command.stirs), and how much of its light it has, all of it while the story is about it, at the last tick and the one before.
    private(set) var stir: [SIMD2<Float>], stirred: [SIMD2<Float>]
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
        stir = Array(repeating: SIMD2(0, 0.55), count: command.units.count)
        stirred = stir
        made = Array(repeating: nil, count: command.sides)
        fell = made
    }

    /// What fell in this tick, if a seat did. Times are the onlooker's from here on: `seen` says when he sees a moment of the battle's clock.
    func tick(_ c: Command, _ n: UInt32, now: Float, pace: Float, seen: (Float) -> Float) -> Burst? {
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
            // By night there is nothing on the map but the plan that is being weighed, or that has been taken; and the general's arrow is the one he drew when he took it.
            let drawn = c.time < 0 ? c.eve?.sketches.filter { $0.side == s && c.time >= $0.laid && c.time < $0.struck } ?? [] : []
            var bodies = over ? [] : c.time < 0 ? c.schemes[s].bodies.filter(\.great) : c.schemes[s].bodies
            for b in bodies where b.great && !arrows.contains(where: { $0.sweep.side == s && $0.key == b.key }) {
                if let i = arrows.firstIndex(where: { a in a.sweep.side == s && a.sweep.ends == 0 && a.sweep.kind == b.kind.rawValue && a.key >= 5000 && !bodies.contains { $0.key == a.key } }) { arrows[i].key = b.key }
            }
            if bodies.isEmpty { bodies = drawn.map(\.body) }
            for i in arrows.indices where arrows[i].sweep.side == s && arrows[i].sweep.ends == 0 && !bodies.contains(where: { $0.key == arrows[i].key }) { arrows[i].sweep.ends = now }
            for (n, b) in bodies.enumerated() {
                if let i = arrows.firstIndex(where: { $0.sweep.side == s && $0.sweep.ends == 0 && $0.key == b.key }) {
                    arrows[i].sweep.sets = seen(b.sets)
                    // Whoever has just got his orders shows it.
                    if !b.great, let p = c.telling.passages.last(where: { $0.side == s && $0.corps == b.key / 8 && now > $0.comes }) { arrows[i].sweep.bold = p.comes + 4 }
                    arrows[i].sweep.wide += (Atlas.breadth(b) - arrows[i].sweep.wide) * 0.1
                    if arrows[i].way != b.way, let to = line(b) { (arrows[i].way, arrows[i].to) = (b.way, to) }
                } else if let to = line(b), let points = points(to, to, b.kind) {
                    arrows.append(Arrow(key: b.key, sweep: Sweep(kind: b.kind.rawValue, side: UInt32(s), great: b.great ? 1 : 0, seed: UInt32(s * 64 + n), wide: Atlas.breadth(b),
                                                                 made: max(seen(b.great ? b.made : max(b.made, 0)), 0.5) + 0.12 * Float(n), sets: seen(b.sets),
                                                                 bold: drawn.first { $0.body.key == b.key }.map { $0.taken ? seen(c.eve!.hours.orders(s) + 3) : .infinity } ?? 0), points: points, way: b.way, to: to, line: to, last: to))
                }
            }
            made[s] = c.schemes[s].made
        }
        arrows.sort { $0.sweep.great < $1.sweep.great }
        // An arrow follows its troops in about a second, without a jump.
        let ease = 1 - exp(-1.3 / pace)
        for i in arrows.indices {
            arrows[i].last = arrows[i].line
            if arrows[i].sweep.ends == 0 { for k in 0..<Atlas.joints { arrows[i].line[k] += (arrows[i].to[k] - arrows[i].line[k]) * ease } }
            arrows[i].sweep.was = Atlas.long(arrows[i].last)
            arrows[i].sweep.long = Atlas.long(arrows[i].line)
            if let p = points(arrows[i].line, arrows[i].last, Scheme.Kind(rawValue: arrows[i].sweep.kind)!) { arrows[i].points = p }
        }
        stirred = stir
        let minded = c.minded
        for (i, u) in c.units.enumerated() {
            if c.campaign != nil { stir[i] += (SIMD2(c.stirs(i), 1) - stir[i]) * 0.12; continue }
            // A siege says for itself who is in its story (Siege+Orders.swift).
            let busy: Float = c.called(i) ?? (c.time < 0 && minded.contains(i) ? 1 : u.report.engaged > 0.02 ? 1 : u.charges ? 0.8 : u.target != nil ? 0.45 : 0)
            stir[i].x += (busy - stir[i].x) * (busy > stir[i].x ? 0.15 : 0.04)
            stir[i].y += ((minded.contains(i) ? 1 : c.time < 0 ? 0.8 : 0.6) - stir[i].y) * min(2.5 / pace, 1)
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

    /// Lays them on the map; `great`: only those that a whole army is about, or only the others.
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, inks: [SIMD4<Float>], great: Bool? = nil, into format: MTLPixelFormat = Board.light) {
        var look = look
        e.setRenderPipelineState(gpu.shape("planVertex", "planFragment", format))
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        for a in arrows where great == nil || (a.sweep.great == 1) == great! {
            var sweep = a.sweep
            e.setVertexBuffer(a.points, offset: 0, index: 0)
            e.setVertexBytes(&sweep, length: MemoryLayout<Sweep>.stride, index: 3)
            e.setFragmentBytes(&sweep, length: MemoryLayout<Sweep>.stride, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: a.count * 2)
        }
    }

    private static func breadth(_ b: Scheme.Body) -> Float {
        let strong = max(b.weight, 0.5).squareRoot()
        return b.slim ? 6.5 : b.great ? min(max(4 * strong, 13), 24) : min(max(2 * strong, 4.5), 8)
    }
    static func long(_ line: [SIMD2<Float>]) -> Float { zip(line, line.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } }

    /// The line a mark is drawn along.
    private func line(_ b: Scheme.Body) -> [SIMD2<Float>]? {
        let strong = max(b.weight, 0.5).squareRoot(), n = Atlas.joints - 1, at = b.way[0]
        switch b.kind {
        case .hold where b.way.count > 1:
            // Along the line that is to be held, the enemy on its left.
            let ahead = simd_normalize(b.way[1] - at + SIMD2(1e-4, 0)), across = SIMD2(ahead.y, -ahead.x), half = 14 + 9 * strong
            return (0...n).map { let x = 2 * Float($0) / Float(n) - 1; return at + across * x * half - ahead * x * x * half * 0.18 }
        case .hold, .reserve:
            let r = 8 + 2.6 * strong
            return (0...n).map { let a = Float($0) / Float(n) * 2 * .pi; return at + SIMD2(cos(a), sin(a)) * r }
        default:
            let wide = Atlas.breadth(b)
            guard var road = Atlas.smooth(b.way) else { return nil }
            // It points at a seat, and does not lie on it.
            while road.count > 8, citadels.contains(where: { simd_distance($0.at, road.last!) < 32 }) { road.removeLast() }
            // It keeps to the right, as traffic does, so that those who come the other way pass beside it.
            // Where many make for one seat they close up, each head behind the last one's shoulder.
            if b.lane > 0 { road.removeLast(min(Int(Float(b.lane) * 1.7 * wide / 6), road.count / 3)) }
            let lane = Float(b.lane), long = Float(road.count - 1) * 6
            road = road.indices.map { i in
                let d = road[min(i + 2, road.count - 1)] - road[max(i - 2, 0)], x = min(Float(i) * 6 / min(120, long * 0.6), 1)
                let aside = wide * 1.18 + 4 + lane * wide * (1.3 + 1.2 * min((long - Float(i) * 6) / 220, 1))
                return simd_length(d) > 1e-3 ? road[i] + simd_normalize(SIMD2(-d.y, d.x)) * aside * x * x * (3 - 2 * x) : road[i]
            }
            // Nowhere does it turn more sharply than its own breadth allows.
            var rounds = 0
            while rounds < 24, (1..<(road.count - 1)).contains(where: { simd_length(road[$0 + 1] - 2 * road[$0] + road[$0 - 1]) > 36 / (2.6 * wide) }) {
                Atlas.relax(&road, 60)
                // Its points crowd together where it turns back on itself, and would hide how sharp the turn is.
                road = Atlas.even(road, max(Int(Atlas.long(road) / 6), 8))
                rounds += 1
            }
            if b.kind == .lure {
                // Its tail comes round from behind.
                let to = simd_normalize(road[min(7, road.count - 1)] - road[0] + SIMD2(1e-4, 0)), left = SIMD2(-to.y, to.x), r = 12 + 2 * wide, from = road[0]
                road = (1...10).reversed().map { let a = Float($0) / 10 * .pi * 1.05; return from + left * r * (1 - cos(a)) - to * r * sin(a) } + road
            }
            return Atlas.even(road, Atlas.joints)
        }
    }
    /// The same line with so many joints, equally far apart.
    static func even(_ road: [SIMD2<Float>], _ joints: Int) -> [SIMD2<Float>] {
        let step = long(road) / Float(joints - 1)
        var out = [road[0]], gone: Float = 0
        for (a, b) in zip(road, road.dropFirst()) {
            let d = simd_distance(a, b)
            while out.count < joints - 1, case let x = Float(out.count) * step - gone, x <= d { out.append(simd_mix(a, b, SIMD2(repeating: x / max(d, 1e-6)))) }
            gone += d
        }
        while out.count < joints { out.append(road.last!) }
        return out
    }
    private func points(_ line: [SIMD2<Float>], _ last: [SIMD2<Float>], _ kind: Scheme.Kind) -> MTLBuffer? {
        Atlas.points(line, last).withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }
    }
    static func points(_ line: [SIMD2<Float>], _ last: [SIMD2<Float>]) -> [Point] {
        func sides(_ l: [SIMD2<Float>]) -> [SIMD2<Float>] {
            let ring = simd_distance(l[0], l[l.count - 1]) < 0.5, n = l.count
            return l.indices.map { i in
                let d = ring ? l[(i + 1) % (n - 1)] - l[(i + n - 2) % (n - 1)] : l[min(i + 1, n - 1)] - l[max(i - 1, 0)]
                return simd_length(d) > 1e-4 ? simd_normalize(SIMD2(-d.y, d.x)) : SIMD2(0, 1)
            }
        }
        let side = sides(line), wasSide = sides(last)
        var along: Float = 0, was: Float = 0, out: [Point] = []
        for i in line.indices {
            if i > 0 { along += simd_distance(line[i - 1], line[i]); was += simd_distance(last[i - 1], last[i]) }
            out.append(Point(at: line[i], side: side[i], wasAt: last[i], wasSide: wasSide[i], along: along, wasAlong: was))
        }
        return out
    }
    /// The road in even steps of 6 units, its ends where they were and every corner drawn out into a curve.
    static func smooth(_ way: [SIMD2<Float>]) -> [SIMD2<Float>]? {
        guard way.count > 1 else { return nil }
        var road = [way[0]], left: Float = 6
        for (a, b) in zip(way, way.dropFirst()) {
            let far = simd_distance(a, b)
            var at = left
            while at <= far { road.append(simd_mix(a, b, SIMD2(repeating: at / far))); at += 6 }
            left = at - far
        }
        guard road.count > 4 else { return nil }
        relax(&road, 120)
        return road
    }
    static func relax(_ road: inout [SIMD2<Float>], _ times: Int) {
        for _ in 0..<times {
            var last = road[0]
            for i in 1..<(road.count - 1) { let here = road[i]; road[i] = 0.25 * last + 0.5 * here + 0.25 * road[i + 1]; last = here }
        }
    }
}
