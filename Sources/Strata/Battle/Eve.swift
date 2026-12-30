import Metal
import simd
import StrataCore

/// The night before a battle as it is laid on the picture (Shaders/Battle/Eve.metal, whose records this mirrors): the dark, in which what no scout has
/// seen lies darker; the fires of the camps; the torches of those who march; the scouts; and the plans that each general weighs.
final class Night {
    /// The field, and the battle's clock, in seconds; `over`: 1 if what is drawn lies over the men.
    struct Hour { var size: SIMD2<Float>, now: Float, over: Float = 0 }
    /// Of each unit: when it left its fires, by the battle's clock; whether it carries torches; and how much of its light it has while others are looked at.
    struct Fate { var left: Float, torch: Float, light: Float }

    /// One of the depths it is laid at.
    final class Part: Layer {
        let night: Night, depth: Depth
        init(_ night: Night, _ depth: Depth) { (self.night, self.depth) = (night, depth) }
        func tick(_ p: Pass, _ battle: Battle) { if depth == .ground { night.tick(battle) } }
        func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) { if depth == .chart { chart(e, gpu, look, battle, into: Board.light) } else { night.draw(e, gpu, look, battle, depth) } }
        func chart(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle, into format: MTLPixelFormat) { if depth == .chart { night.chart(e, gpu, look, battle, into: format) } }
    }
    var parts: [any Layer] { [Part(self, .ground), Part(self, .men), Part(self, .chart)] }
    /// The units' camps, as posts; every fire, as its unit and its number there; and what has become of each unit.
    private let camps: MTLBuffer, fires: MTLBuffer, fates: MTLBuffer, count: Int
    /// Of each of the staff's squares, the moment of the battle's clock at which somebody's scouts first saw it.
    private let opens: MTLTexture
    private let teller: Teller

    init(_ battle: Battle, with teller: Teller) {
        self.teller = teller
        let c = battle.command, eve = c.eve!, device = battle.lab.gpu.device
        func filled<T>(_ values: [T]) -> MTLBuffer { values.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: max($0.count, 16))! } }
        camps = filled(c.camps)
        let all = eve.bivouacs.enumerated().flatMap { u, b in (0..<b.fires).map { SIMD2(UInt32(u), UInt32($0)) } }
        (fires, count) = (filled(all), all.count)
        fates = battle.lab.buffer(c.units.count * MemoryLayout<Fate>.stride, shared: true)
        let squares = c.field.ways.squares, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: squares.x, height: squares.y, mipmapped: false)
        opens = device.makeTexture(descriptor: d)!
        eve.opens.withUnsafeBytes { opens.replace(region: MTLRegionMake2D(0, 0, squares.x, squares.y), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: squares.x * 4) }
        tick(battle)
    }

    private func tick(_ battle: Battle) {
        let c = battle.command
        guard let eve = c.eve else { return }
        let f = fates.contents().bindMemory(to: Fate.self, capacity: c.units.count)
        for i in c.units.indices { f[i] = Fate(left: eve.left[i], torch: eve.dark[i] ? 0 : 1, light: c.telling.light(c.units[i].side, at: battle.seconds)) }
    }

    /// The plans lie over the men and their fires by night, and under them by day.
    private func chart(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle, into format: MTLPixelFormat) {
        let now = battle.command.time + (look.part - 1) / Float(Battle.rate)
        guard now < 1 else { return }
        if now < 0 { battle.havoc.atlas?.draw(e, gpu, look, inks: battle.lit(look), great: true, into: format) }
        teller.lay(marks(battle, now, look), e, gpu, look, into: format)
    }
    private func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle, _ depth: Depth) {
        var look = look, hour = Hour(size: SIMD2<Float>(battle.command.field.size), now: battle.command.time + (look.part - 1) / Float(Battle.rate), over: depth == .men ? 1 : 0)
        // The sun is up, and the last of the night has gone from the field.
        guard hour.now < 1 else { return }
        e.setRenderPipelineState(gpu.shape("wholeVertex", "eveDarkFragment", Board.light, .veil))
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 0)
        e.setFragmentBytes(&hour, length: MemoryLayout<Hour>.stride, index: 1)
        e.setFragmentTexture(opens, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        guard depth == .men else { return }
        for (vertex, buffers, points) in [("eveFireVertex", [camps, fires, fates], count), ("eveTorchVertex", [battle.men, battle.latest, fates], battle.count)] {
            e.setRenderPipelineState(gpu.shape(vertex, "speckFragment", Board.light, points: true))
            e.setVertexBuffers(buffers, offsets: [0, 0, 0], range: 0..<3)
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 3)
            e.setVertexBytes(&hour, length: MemoryLayout<Hour>.stride, index: 4)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: points)
        }
    }

    /// The scouts on their way out and home, and the men of the plan that is being weighed.
    private func marks(_ battle: Battle, _ now: Float, _ look: Look) -> [Teller.Stroke] {
        let c = battle.command
        guard let eve = c.eve, look.dawn >= 1 else { return [] }
        let inks = c.houses.map { SIMD3($0.ink.x, $0.ink.y, $0.ink.z) }, over = eve.hours.begins(0)
        var out: [Teller.Stroke] = []
        // A party of scouts: a bright point, with the way it has come behind it.
        for s in eve.scouts where now > s.sets && now < over + 3 {
            let last = s.way.count - 1, q = min((now - s.sets) * Eve.gallop / Eve.joint, Float(last)), j = min(Int(q), last - 1), at = simd_mix(s.way[j], s.way[j + 1], SIMD2(repeating: q - Float(j))), fade = min((over + 3 - now) / 3, 1)
            for k in 0..<j where k % 2 == 0 { out.append(Teller.Stroke(s.way[k], s.way[k + 1], inks[s.side] * 0.8 * fade, wide: 0.7)) }
            out.append(Teller.Stroke(at - SIMD2(2.6, 0), at + SIMD2(2.6, 0), simd_mix(inks[s.side], SIMD3(repeating: 1), SIMD3(repeating: 0.4)) * 3.6 * fade, wide: 4))
        }
        // The body that is to carry the plan out goes up its arrow as far as it got on the table: there it is broken and scattered, or it goes on through the head.
        for k in eve.sketches where now > k.goes && now < k.struck + 1.5 {
            guard let arrow = battle.havoc.atlas?.arrows.first(where: { $0.key == k.body.key }) else { continue }
            let line = arrow.line, n = Float(line.count - 1), long: Float = arrow.sweep.long, wide: Float = arrow.sweep.wide, ink = simd_mix(inks[k.side], SIMD3(repeating: 1), SIMD3(repeating: 0.25))
            let age: Float = (now - k.goes) / 2, runs: Float = 1.5, ends: Float = k.broke ? k.got : 1
            var dice = StrataCore.Dice(UInt32(k.body.key), 5)
            for _ in 0..<420 {
                let back = dice.uniform() * dice.uniform(0.4, 1) * 120, aside = dice.uniform(-1, 1), u = dice.uniform(), v = dice.uniform(-1, 1)
                // He sets out from the tail, and comes to where it ends a little after the first of them.
                let goes: Float = long * ends + (k.broke ? 0 : 130), s: Float = min(age / runs, 1.3) * goes - back, stops: Float = long * ends - (k.broke ? 0.35 * back : 0)
                guard s > 0, k.broke || s < long else { continue }
                let x: Float = min(s, stops) / long * n, j = min(Int(x), Int(n) - 1), at = simd_mix(line[j], line[j + 1], SIMD2(repeating: x - Float(j)))
                let d = simd_normalize(line[j + 1] - line[j] + SIMD2<Float>(1e-4, 0)), side = SIMD2(-d.y, d.x)
                let half: Float = wide * (1 - 0.6 * pow(min(x / n, 1), 0.75)) * 0.72, broken: Float = max(age - runs * 1.05 - 0.15 * u, 0)
                guard broken < 0.9 || !k.broke else { continue }
                // Beaten, they run back and to every side.
                let run: SIMD2<Float> = side * (v * 60) - d * (20 + 50 * u), flies: SIMD2<Float> = k.broke ? run * (broken * (1.6 - broken)) : .zero, p: SIMD2<Float> = at + side * (aside * half) + flies
                let light: Float = k.broke && broken > 0 ? 2.2 * (1 - broken / 0.9) : 3.2
                out.append(Teller.Stroke(p, p + d * 1.8, ink * light, wide: 1.1))
            }
            // Where they broke.
            if k.broke, case let x = (age - runs) / 0.5, x > 0, x < 1 {
                let j = min(Int(k.got * n), line.count - 1)
                for r in 0..<14 { let a = Float(r) / 14 * 2 * .pi, o = SIMD2(cos(a), sin(a)); out.append(Teller.Stroke(line[j] + o * (6 + 34 * x), line[j] + o * (6 + 34 * x + 12 * (1 - x)), SIMD3(repeating: 3.6) * (1 - x), wide: 1.2)) }
            }
        }
        return out
    }
}
