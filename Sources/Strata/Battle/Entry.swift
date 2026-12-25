import Metal
import simd
import StrataCore

/// The going in, as only a camera sees it (Shaders/Battle/Entry.metal): the ropes under a helicopter and the men who come down them onto the roof, until they are under it;
/// the hole that was blown in a wall, what it threw across the street, and the smoke out of it. The fight knows none of this: it is told from what the fight does know.
final class Entry {
    struct Man { var at: SIMD2<Float>, along: SIMD2<Float>, swing: Float, pose: Float, runs: Float, high: Float, size: Float, there: Float, side: UInt32, seed: UInt32 }
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle, larger: Float) {
        let c = battle.command
        guard let o = c.objective, let setting = c.field.setting, setting.buildings.indices.contains(o.house) else { return }
        var look = look, larger = larger
        let inks = c.houses.map(\.ink) + Array(repeating: SIMD4<Float>(0.1, 0.1, 0.12, 1), count: 4), b = setting.buildings[o.house], works = c.works, part = look.part / battle.pace
        let stands = works.indices.contains(setting.first + o.house) ? works[setting.first + o.house].stands : 1, up = b.roof == .church || b.roof == .cellar ? 0 : b.height * (0.25 + 0.75 * stands)
        func lean(_ p: SIMD2<Float>, _ high: Float) -> SIMD2<Float> { p + (p - look.center) * high / (1.8 * look.span.x) }
        func bind(_ vertex: String, _ fragment: String, _ bytes: UnsafeRawBufferPointer, points: Bool = false) {
            e.setRenderPipelineState(gpu.shape(vertex, fragment, Board.light, points: points))
            e.setVertexBuffer(gpu.device.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count), offset: 0, index: 0)
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
            inks.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
            e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        }
        func strips(_ n: Int) { e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: n) }

        if let p = o.breach, let blown = o.blown, blown > 0 {
            let along = abs(simd_dot(p - o.at, o.way)) > o.half.x - 1 ? o.way * (simd_dot(p - o.at, o.way) < 0 ? -1 : 1) : o.front * (simd_dot(p - o.at, o.front) < 0 ? -1 : 1), age = blown + part
            [SIMD4(p.x, p.y, atan2(along.y, along.x), age)].withUnsafeBytes { bind("entryHoleVertex", "entryHoleFragment", $0) }
            strips(1)
            // What still comes out of it: thick at first, and the wind has it.
            var wind = c.field.wind
            let thick = simd_smoothstep(0, 0.5, age) * (0.35 + 0.65 * exp(-age / 9)), puffs = (0..<3).map { k -> Flares.Gas in
                let x = Float(k) * 0.5
                return Flares.Gas(at: p + along * (3 + 5 * x) + wind * (2.2 * age + 9 * x) * min(age / 6, 1), wide: 9 + 7 * x + min(age, 20) * 0.6, thick: -thick * (1 - 0.3 * x))
            }
            puffs.withUnsafeBytes { bind("gasVertex", "gasFragment", $0) }
            e.setFragmentBytes(&wind, length: 8, index: 1)
            strips(puffs.count)
        }

        guard let hung = o.hangs, let q = c.above(after: look.part / Float(Battle.rate)), q.lift > 20 else { return }
        let hangs = hung + part, aside = SIMD2(-q.head.y, q.head.x), ropes = (0..<4).map { r -> (top: SIMD2<Float>, foot: SIMD2<Float>) in
            let off = q.head * (r < 2 ? 4.2 : 7.8) + aside * (r % 2 == 0 ? 3.3 : -3.3)
            return (q.at + off, q.at + off * 1.45 + aside * (r % 2 == 0 ? 2.0 : -2.0))
        }
        // They go under by its stair head, if it has one.
        let flat = b.roof == .flat || b.roof == .tower, tone = b.tone, box = b.half * (SIMD2((tone * 7).truncatingRemainder(dividingBy: 1), (tone * 13).truncatingRemainder(dividingBy: 1)) - 0.5) * 0.7
        let hatch = flat ? b.at + b.way * box.x + SIMD2(-b.way.y, b.way.x) * box.y : o.rooms.isEmpty ? o.at : o.rooms[min(o.rooms.count * 3 / 4, o.rooms.count - 1)].at
        var men: [Man] = [], roped: [Man] = [], g = 0
        for party in o.down { for j in 0..<party.men {
            defer { g += 1 }
            let rope = ropes[g % 4], foot = rope.foot + SIMD2(Float(g * 7 % 5) - 2, Float(g * 3 % 5) - 2) * 0.5, way = hatch - foot, far = max(simd_length(way), 1)
            let run = far / 10, slide: Float = 1.4, gone = hangs + party.under + 0.45 * Float(j), start = max(0.15 + 0.8 * Float(g / 4), gone - run - slide - 0.6 - 0.3 * Float(j)), t = hangs - start
            guard t > 0 else { continue }
            let waits = max(gone - start - slide - run, 0.25), seed = UInt32(g * 13 + 5), side = UInt32(o.side)
            if t < slide {
                let x = t / slide
                roped.append(Man(at: lean(simd_mix(rope.top, rope.foot, SIMD2(repeating: x)), up * x) , along: simd_normalize(rope.top - q.at), swing: 0, pose: 0, runs: 0, high: 0, size: 1.25 - 0.25 * x, there: min(t * 6, 1), side: side, seed: seed))
            } else if t < slide + waits {
                men.append(Man(at: foot, along: way / far, swing: 0, pose: 1, runs: 0, high: up, size: 1, there: 1, side: side, seed: seed))
            } else {
                let r = (t - slide - waits) / run
                guard r < 1 else { continue }
                men.append(Man(at: foot + way * r, along: way / far, swing: 0.33 * sin(r * far * 0.4 * 4.4 + Float(g)), pose: 0, runs: 1, high: up, size: 1, there: min((1 - r) * run * 5, 1), side: side, seed: seed))
            }
        } }
        // The ropes, each with the line of its shadow on the roof.
        let out = simd_smoothstep(0, 0.4, hangs) * (1 - simd_smoothstep(8.6, 9.2, hangs)), fall = look.sunward * 5
        var lines: [Fronts.Span] = []
        for r in ropes {
            lines.append(Fronts.Span(a: lean(r.foot, up) + fall * 0.2, b: lean(r.foot, up) + fall, width: 0.16, from: 1, stands: out, kind: 0))
            lines.append(Fronts.Span(a: r.top, b: lean(r.foot, up), width: 0.14, stands: out, kind: 0))
        }
        var coat = Fronts.Coat(units: 0, points: 0, layer: 0)
        lines.withUnsafeBytes { bind("spanVertex", "entryRopeFragment", $0) }
        e.setVertexBytes(&coat, length: 16, index: 3)
        strips(lines.count)
        if !men.isEmpty {
            men.withUnsafeBytes { bind("entryShadeVertex", "entryShadeFragment", $0) }
            e.setVertexBytes(&larger, length: 4, index: 3)
            strips(men.count)
        }
        for list in [men, roped] where !list.isEmpty {
            list.withUnsafeBytes { bind("entryManVertex", "trooperFragment", $0, points: true) }
            e.setVertexBytes(&larger, length: 4, index: 3)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: list.count)
        }
    }
}
