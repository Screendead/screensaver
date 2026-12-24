import Metal
import simd
import StrataCore

/// The night before a battle as it is laid on the picture (Shaders/Battle/Eve.metal, whose records this mirrors): the dark, in which what no scout has
/// seen lies darker; the fires of the camps; the torches of those who march.
final class Night {
    /// The field, and the battle's clock, in seconds; `over`: 1 if what is drawn lies over the men.
    struct Hour { var size: SIMD2<Float>, now: Float, over: Float = 0 }
    /// Of each unit: when it left its fires, by the battle's clock, and whether it carries torches.
    struct Fate { var left: Float, torch: Float }

    /// One of the depths it is laid at.
    final class Part: Layer {
        let night: Night, depth: Depth
        init(_ night: Night, _ depth: Depth) { (self.night, self.depth) = (night, depth) }
        func tick(_ p: Pass, _ battle: Battle) { if depth == .ground { night.tick(battle) } }
        func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) { night.draw(e, gpu, look, battle, depth) }
    }
    var parts: [any Layer] { [Part(self, .ground), Part(self, .men), Part(self, .chart)] }
    /// A flat stroke from a to b on the map, in an ink whose fourth part is how many points of line it is across.
    struct Stroke {
        var a: SIMD2<Float>, b: SIMD2<Float>, ink: SIMD4<Float>
        init(a: SIMD2<Float>, b: SIMD2<Float>, ink: SIMD3<Float>, wide: Float) { (self.a, self.b, self.ink) = (a, b, SIMD4(ink, wide)) }
    }

    /// The units' camps, as posts; every fire, as its unit and its number there; and what has become of each unit.
    private let camps: MTLBuffer, fires: MTLBuffer, fates: MTLBuffer, count: Int
    /// Of each of the staff's squares, the moment of the battle's clock at which somebody's scouts first saw it.
    private let opens: MTLTexture
    private let letters: Lettering
    /// Whoever else writes on the map, and where the name of each plan stands, by its number: found as it is laid down, and kept.
    private let couriers: Couriers
    private var names: [Int: SIMD2<Float>] = [:]
    private static let height: Float = 10

    init(_ battle: Battle, among couriers: Couriers) {
        self.couriers = couriers
        let c = battle.command, eve = c.eve!, device = battle.lab.gpu.device
        func filled<T>(_ values: [T]) -> MTLBuffer { values.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: max($0.count, 16))! } }
        camps = filled(c.camps)
        let all = eve.bivouacs.enumerated().flatMap { u, b in (0..<b.fires).map { SIMD2(UInt32(u), UInt32($0)) } }
        (fires, count) = (filled(all), all.count)
        fates = battle.lab.buffer(c.units.count * MemoryLayout<Fate>.stride, shared: true)
        let squares = c.field.ways.squares, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: squares.x, height: squares.y, mipmapped: false)
        (opens, letters) = (device.makeTexture(descriptor: d)!, Lettering(device, c.era))
        eve.opens.withUnsafeBytes { opens.replace(region: MTLRegionMake2D(0, 0, squares.x, squares.y), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: squares.x * 4) }
        tick(battle)
    }

    private func tick(_ battle: Battle) {
        let c = battle.command
        guard let eve = c.eve else { return }
        let f = fates.contents().bindMemory(to: Fate.self, capacity: c.units.count)
        for i in c.units.indices { f[i] = Fate(left: eve.left[i], torch: eve.dark[i] ? 0 : 1) }
        for (i, k) in eve.sketches.enumerated() where !k.words.isEmpty && names[i] == nil && c.time >= k.laid {
            let half = letters.room(k.words, size: Night.height) / 2 * Float(c.field.size.x) / 1728, lines = eve.sketches.filter { $0.laid <= k.laid && $0.struck > k.laid }.flatMap(\.way)
            // Beside its arrow, near the tail rather than the head, and clear of all the arrows there are.
            names[i] = couriers.keep(half, among: Night.beside(k.way, half), until: battle.seen(at: min(k.struck, Eve.heard + 4) + 1.6)) { p in
                12 * lines.reduce(Float(0)) { all(abs($1 - p) .< half + 6) ? $0 + 1 : $0 }
            }
        }
    }
    /// The places beside a way for something `half` as wide and as high as this, from its tail on.
    private static func beside(_ way: [SIMD2<Float>], _ half: SIMD2<Float>) -> [SIMD2<Float>] {
        let n = way.count - 1
        return (2...16).flatMap { k -> [SIMD2<Float>] in
            let j = min(max(n * k / 20, 1), n), along = simd_normalize(way[min(j + 1, n)] - way[j - 1] + SIMD2(1e-4, 0)), side = SIMD2(-along.y, along.x)
            let off = side * (11 + simd_dot(abs(side), half))
            return [way[j] + off, way[j] - off]
        }
    }

    private func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle, _ depth: Depth) {
        var look = look, hour = Hour(size: SIMD2<Float>(battle.command.field.size), now: battle.command.time + (look.part - 1) / Float(Battle.rate), over: depth == .men ? 1 : 0)
        // The sun is up, and the last of the night has gone from the field.
        guard hour.now < 1 else { return }
        if depth == .chart {
            let marks = marks(battle.command, hour.now)
            guard !marks.isEmpty, let b = marks.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
            e.setRenderPipelineState(gpu.shape("eveStrokeVertex", "strokeFragment", Board.light))
            e.setVertexBuffer(b, offset: 0, index: 0)
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: marks.count)
            letters.draw(e, gpu, look)
            return
        }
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

    /// What the night writes on the map at a moment of the battle's clock: what the scouts have found, and the plans each general weighs.
    private func marks(_ c: Command, _ now: Float) -> [Stroke] {
        guard let eve = c.eve else { return [] }
        let inks = c.houses.map { SIMD3($0.ink.x, $0.ink.y, $0.ink.z) }
        var out: [Stroke] = []
        func ring(_ at: SIMD2<Float>, _ reach: Float, _ ink: SIMD3<Float>, part: Float, every: Int = 1) {
            let n = max(Int(reach * 0.5), 12)
            for k in 0..<Int(Float(n) * part) where k % every == 0 {
                let a = Float(k) / Float(n) * 2 * .pi, b = Float(k + 1) / Float(n) * 2 * .pi
                out.append(Stroke(a: at + SIMD2(cos(a), sin(a)) * reach, b: at + SIMD2(cos(b), sin(b)) * reach, ink: ink, wide: 0.4))
            }
        }
        // What they found: each camp of the enemy's marked in their own general's ink, as the word of it comes home.
        for f in eve.finds where now > f.since {
            ring(f.at, 11, inks[f.side] * 1.5, part: min((now - f.since) / 1.5, 1))
            out.append(Stroke(a: f.at - SIMD2(2, 0), b: f.at + SIMD2(2, 0), ink: inks[f.side] * 1.5, wide: 3))
        }
        // A plan: drawn from its tail to its head; then the body that was to carry it out goes up it as far as it got on the table, and is seen to break
        // there, or not; then it is struck out and fades. The one that is taken stays until the general's arrow has been drawn over it.
        for (i, k) in eve.sketches.enumerated() where now > k.laid {
            let age = now - k.laid, n = k.way.count - 1, ink = inks[k.side], gone = k.struck.isFinite ? (now - k.struck) / 1.6 : (now - Eve.heard - 3) / 3
            guard gone < 1 else { continue }
            let fade = 1 - max(gone, 0), drawn = min(age / 2.2, 1), went = min(max((age - 2.6) / 2.2, 0), 1) * k.got, half: Float = 5
            // Its two sides, a little way short of its head.
            func aside(_ j: Int) -> SIMD2<Float> { let d = simd_normalize(k.way[min(j + 1, n)] - k.way[max(j - 1, 0)] + SIMD2(1e-4, 0)); return SIMD2(-d.y, d.x) * half }
            let neck = max(n - 3, 1)
            for j in 0..<min(Int(Float(n) * drawn), neck) where !k.secret || j % 2 == 0 {
                let x = Float(j) / Float(n)
                for e: Float in [-1, 1] { out.append(Stroke(a: k.way[j] + aside(j) * e, b: k.way[j + 1] + aside(j + 1) * e, ink: ink * (x < went ? 2.6 : 1.1) * fade, wide: x < went ? 1.1 : 0.8)) }
            }
            if drawn >= 1 { for e: Float in [-1, 1] {
                out.append(Stroke(a: k.way[neck] + aside(neck) * e, b: k.way[neck] + aside(neck) * e * 2.4, ink: ink * 1.1 * fade, wide: 0.8))
                out.append(Stroke(a: k.way[neck] + aside(neck) * e * 2.4, b: k.way[n], ink: ink * 1.1 * fade, wide: 0.8))
            } }
            // Where its body stood at the end of that battle: a bright bead on the way there, and a cross where it broke.
            if went > 0 {
                let q = went * Float(n), j = min(Int(q), n - 1), at = simd_mix(k.way[j], k.way[j + 1], SIMD2(repeating: q - Float(j)))
                if went < k.got { out.append(Stroke(a: at - SIMD2(2.5, 0), b: at + SIMD2(2.5, 0), ink: ink * 4 * fade, wide: 4)) }
                else if k.broke { for e: Float in [-1, 1] { out.append(Stroke(a: at + SIMD2(-9, -9 * e), b: at + SIMD2(9, 9 * e), ink: SIMD3(repeating: 2.6) * fade, wide: 1)) } }
                else { ring(at, 8, ink * 2.6 * fade, part: 1) }
            }
            // What it is, written as it is laid down and taken away as it goes.
            if let at = names[i] { letters.write(k.words, at: at, ink: c.houses[k.side].ink, size: Night.height, much: gone > 0 ? 1 + gone : min(age / 1.6, 1), light: 1.8) }
            // Struck out: a stroke across its middle.
            if gone > -0.5, k.struck.isFinite {
                let mid = k.way[n / 2], along = simd_normalize(k.way[min(n / 2 + 2, n)] - k.way[max(n / 2 - 2, 0)] + SIMD2(1e-4, 0)), across = SIMD2(-along.y, along.x)
                out.append(Stroke(a: mid - (across + along) * 14, b: mid + (across + along) * 14, ink: ink * 2 * fade, wide: 0.9))
            }
        }
        return out
    }
}
