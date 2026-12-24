import Metal
import simd
import StrataCore

/// What flies over a battle, as it is drawn (Shaders/Battle/Skies.metal, whose records this mirrors). The aircraft themselves are Pieces; here are their fire, their
/// trails, what falls from them and what bursts about them. Each of those is thrown once, and what it looks like follows from its age.
final class SkiesLayer: Layer {
    /// A line from a to b, or something that goes that way. `lift`: how high it is at each. `born` and `life` in the onlooker's seconds; `size` in points of a line.
    struct Wisp {
        enum Kind: UInt32 { case tracer, contrail, smoke, plume, flare, graze, dust }
        var a = SIMD2<Float>(), b = SIMD2<Float>(), lift = SIMD2<Float>(), born: Float = 0, life: Float = 0, size: Float = 1, kind: UInt32 = 0, side: UInt32 = 0, seed: UInt32 = 0
    }
    /// A flak burst hanging in the air.
    struct Tuft { var at = SIMD2<Float>(), wind = SIMD2<Float>(), lift: Float = 0, born: Float = 0, size: Float = 0, side: UInt32 = 0, seed: UInt32 = 0, spare: UInt32 = 0 }
    /// A bomb or a parachute, as far down as it is. `down`: 0 as it is let go, 1 on the ground.
    struct Fall { var at: SIMD2<Float>, head: SIMD2<Float>, lift: Float, down: Float, size: Float, kind: UInt32, side: UInt32, seed: UInt32 }
    static let wisps = 16384, tufts = 1024, pops = 128

    let depth = Depth.air
    /// Rings of the last that were thrown; the count of each lies at the end of its buffer, so that they are put away together.
    private let lines: MTLBuffer, bursts: MTLBuffer, fires: MTLBuffer
    var living: [MTLResource] { [lines, bursts, fires] }

    init(_ lab: Lab) {
        lines = lab.buffer((SkiesLayer.wisps + 1) * MemoryLayout<Wisp>.stride, shared: true)
        bursts = lab.buffer((SkiesLayer.tufts + 1) * MemoryLayout<Tuft>.stride, shared: true)
        fires = lab.buffer((SkiesLayer.pops + 1) * MemoryLayout<Atlas.Burst>.stride, shared: true)
        for b in [lines, bursts, fires] { memset(b.contents(), 0, b.length) }
    }
    private func throwIn<T>(_ v: T, _ b: MTLBuffer, _ most: Int) {
        let n = b.contents().advanced(by: most * MemoryLayout<T>.stride).assumingMemoryBound(to: UInt32.self)
        b.contents().bindMemory(to: T.self, capacity: most)[Int(n.pointee) % most] = v
        n.pointee &+= 1
    }
    private var thrown: UInt32 { lines.contents().advanced(by: SkiesLayer.wisps * MemoryLayout<Wisp>.stride).load(as: UInt32.self) }

    func tick(_ p: Pass, _ battle: Battle) {
        guard let skies = battle.command.skies else { return }
        let now = battle.seconds, dt = Skies.dt
        func wisp(_ k: Wisp.Kind, _ a: SIMD2<Float>, _ b: SIMD2<Float>, lift: SIMD2<Float> = .zero, at when: Float = 0, life: Float, size: Float, side: Int) {
            throwIn(Wisp(a: a, b: b, lift: lift, born: now + when * dt, life: life, size: size, kind: k.rawValue, side: UInt32(side), seed: thrown), lines, SkiesLayer.wisps)
        }
        for q in skies.puffs {
            switch q.kind {
            case .tracer:
                let far = simd_distance(q.a, q.b), aside = simd_normalize(SIMD2(q.a.y - q.b.y, q.b.x - q.a.x) + 1e-3)
                for k in 0..<(q.size < 1 ? 2 : 3) { wisp(.tracer, q.a + aside * Float(k - 1) * 1.2, q.b + aside * Float(k - 1) * 3, lift: q.lift, at: Float(k) / 3, life: max(far / 900, 0.09), size: 0.55 * max(q.size, 0.75), side: q.side) }
            case .tuft: throwIn(Tuft(at: q.a, wind: q.b, lift: q.lift.x, born: now + q.when * dt, size: q.size * 7, side: UInt32(q.side), seed: thrown &+ UInt32(skies.ticks)), bursts, SkiesLayer.tufts); wisp(.graze, q.a, .zero, lift: q.lift, at: q.when, life: 0.2, size: 0.5, side: q.side)
            case .flare: wisp(.flare, q.a, q.b, lift: q.lift, life: 1.5, size: 1.25, side: q.side)
            case .graze: for k in 0..<3 { wisp(.graze, q.a, q.b, at: q.when + Float(k) / 5, life: 0.28, size: 0.5, side: q.side) }
            case .dust: for k in 0..<5 { wisp(.dust, q.a, q.b, at: Float(k) / 5, life: 1.1, size: 0.8 * q.size, side: q.side) }
            case .lost: for k in 0..<6 { wisp(.dust, q.a, .zero, at: Float(k) / 6, life: 0.7, size: 0.7, side: q.side) }
            case .pop: throwIn(Atlas.Burst(at: q.a, size: q.size, born: UInt32(battle.n), side: UInt32(q.side), seed: thrown & 1023, kind: 3), fires, SkiesLayer.pops)
            case .plume: break
            }
        }
        // What each leaves behind it as it goes.
        for f in skies.flyers {
            let far = simd_distance(f.was.at, f.now.at)
            func behind(_ k: Wisp.Kind, _ aside: Float, back: Float, life: Float, size: Float, steps: Int) {
                for n in 0..<steps {
                    let t = Float(n) / Float(steps), a = Pose.between(f.was, f.now, t), b = Pose.between(f.was, f.now, t + 1 / Float(steps))
                    func tail(_ p: Pose) -> SIMD2<Float> { p.at - p.ahead * back + SIMD2(-p.ahead.y, p.ahead.x) * aside }
                    wisp(k, tail(a), tail(b), lift: SIMD2(a.lift, b.lift), at: t, life: life, size: size, side: f.side)
                }
            }
            let bend = min(max(Int(far / 14), 1), 4)
            switch f.craft {
            case .missile: behind(.plume, 0, back: 5, life: 1.9, size: 1.15, steps: bend)
            case _ where f.state == .fall: behind(.smoke, 0, back: 3, life: f.craft == .quadcopter ? 0.8 : 3.2, size: f.craft == .heavyBomber || f.craft == .balloon ? 2.6 : 1.5, steps: max(bend, 2))
            case .heavyBomber: for x in [-1, 1] as [Float] { behind(.contrail, x * 9, back: 9, life: 5.5, size: 0.75, steps: 1) }
            case .strategicBomber: for x in [-1, 1] as [Float] { behind(.contrail, x * 14, back: 24, life: 9, size: 0.95, steps: 1) }
            case .jet: for x in [-1, 1] as [Float] { behind(.contrail, x * 2.4, back: 13, life: 1.6, size: 0.6, steps: bend) }
            case .strikeJet: behind(.contrail, 0, back: 14, life: 0.55, size: 0.6, steps: bend)
            default: if f.harm > 0.55, f.craft != .quadcopter { behind(.smoke, 0, back: 4, life: 1.6, size: 0.9, steps: 1) }
            }
        }
    }

    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {
        guard let skies = battle.command.skies else { return }
        let inks = battle.command.houses.map(\.ink)
        func strips(_ vertex: String, _ fragment: String, _ b: MTLBuffer, _ n: Int) {
            var look = look
            e.setRenderPipelineState(gpu.shape(vertex, fragment, Board.light))
            e.setVertexBuffer(b, offset: 0, index: 0)
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
            inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
            e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: n)
        }
        func list<T>(_ vertex: String, _ fragment: String, _ v: [T]) {
            guard !v.isEmpty, let b = v.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
            strips(vertex, fragment, b, v.count)
        }
        strips("tuftVertex", "tuftFragment", bursts, SkiesLayer.tufts)
        strips("wispVertex", "strokeFragment", lines, SkiesLayer.wisps)
        list("wispVertex", "strokeFragment", skies.flyers.filter { $0.craft == .balloon && $0.state != .fall }.map { f in
            let p = Pose.between(f.was, f.now, look.part)
            return Wisp(a: f.mark, b: p.at, lift: SIMD2(0, p.lift), born: look.time, life: 0, size: 0.4, kind: 99, side: UInt32(f.side))
        })
        let falls = falls(skies, look)
        // By daylight all shadows were gathered before (shade).
        let day = look.optic == Optic.satellite.number
        if !day { list("fallShadeVertex", "fallFragment", falls) }
        Pieces.draw(e, gpu, skies.pieces(look.part), look, inks, shadows: !day)
        list("fallVertex", "fallFragment", falls)
        strips("blastVertex", look.optic == Optic.strategic.number ? "blastFragment" : "craterFragment", fires, SkiesLayer.pops)
    }
    private func falls(_ skies: Skies, _ look: Look) -> [Fall] {
        skies.drops.compactMap { d -> Fall? in
            let x = (Float(skies.ticks - 1 - d.born) + look.part) / Float(d.lands - d.born)
            guard x > 0, x < 1 else { return nil }
            // A bomb falls faster and faster and goes on more and more slowly; a parachute sinks.
            let chute = d.kind == .chute, down = chute ? x : x * x, on = chute ? x : 1 - (1 - x) * (1 - x) * 0.5 - (1 - x) * 0.5, way = d.to - d.from, long = simd_length(way)
            return Fall(at: d.from + way * on, head: long > 1 ? way / long : SIMD2(0, 1), lift: d.lift * (1 - down), down: x, size: d.size, kind: UInt32(d.kind.rawValue), side: UInt32(d.side), seed: UInt32(truncatingIfNeeded: d.born &* 31 &+ Int(d.to.x * 8)))
        }
    }
    func shade(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {
        guard let skies = battle.command.skies else { return }
        Pieces.shade(e, gpu, skies.pieces(look.part), look)
        let falls = falls(skies, look), inks = battle.command.houses.map(\.ink)
        guard !falls.isEmpty, let b = falls.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
        var look = look
        e.setRenderPipelineState(gpu.shape("fallShadeVertex", "fallUmbraFragment", .r8Unorm, .most))
        e.setVertexBuffer(b, offset: 0, index: 0)
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: falls.count)
    }
}

/// The batteries that shoot at them, and what is left of those that came down.
final class ShieldLayer: Layer {
    let depth = Depth.men
    func shade(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {
        if let skies = battle.command.skies { Pieces.shade(e, gpu, pieces(skies, look, battle.engagement.era), look) }
    }
    private func pieces(_ skies: Skies, _ look: Look, _ era: Era) -> [Piece] {
        var all: [Piece] = skies.wrecks.map { w in
            let age = (Float(skies.ticks - w.born) + look.part) * Skies.dt, m = skies.drawn(w.craft, 0), last = Float(Skies.lies(w.craft)) * Skies.dt
            return Piece(w.craft, side: w.side, at: w.at, head: SIMD2(cos(w.head), sin(w.head)), scale: m * 0.8 * (1 - simd_smoothstep(last - 6, last, age)), heat: 1.6 * exp(-age / 14), harm: 1)
        }
        all += skies.batteries.map { b in
            Piece(b.craft(era), side: b.side, at: b.at, head: b.aim, aim: b.aim, scale: 1.25, heat: b.heat, harm: b.alive ? 0 : 1)
        }
        return all
    }
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) {
        guard let skies = battle.command.skies else { return }
        let inks = battle.command.houses.map(\.ink)
        Pieces.draw(e, gpu, pieces(skies, look, battle.engagement.era), look, inks, shadows: look.optic != Optic.satellite.number)
        // Over what the small ones hunt hangs a net.
        let nets = skies.batteries.filter(\.netted).map { SIMD4($0.at.x, $0.at.y, Float($0.side), Float($0.host)) }
        guard !nets.isEmpty else { return }
        var look = look
        e.setRenderPipelineState(gpu.shape("netVertex", "netFragment", Board.light))
        e.setVertexBytes(nets, length: nets.count * 16, index: 0)
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: nets.count)
    }
}

extension Skies {
    /// Everything in the air as it is `part` of the way through the tick.
    func pieces(_ part: Float) -> [Piece] {
        flyers.compactMap { f in
            guard f.state != .gone else { return nil }
            let p = Pose.between(f.was, f.now, part), looks = f.craft == .gunship && f.state == .run ? simd_normalize(f.mark - p.at + 1e-3) : p.ahead
            return Piece(f.craft, side: f.side, at: p.at, head: p.ahead, aim: looks, lift: p.lift, scale: drawn(f.craft, p.lift), heat: heat(f), beat: p.beat, harm: f.harm)
        }
    }
    /// How many times its size it is drawn: what is higher is nearer to whoever looks on, and what goes up from the hand is small at first.
    func drawn(_ c: Craft, _ lift: Float) -> Float {
        let own = scale(c) * (0.84 + 0.0007 * min(lift, 500))
        return c == .quadcopter ? own * min(0.35 + lift / 24, 1) : c == .balloon ? own * min(0.6 + lift / 90, 1) : own
    }
}
