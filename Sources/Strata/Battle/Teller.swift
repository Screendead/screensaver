import Metal
import simd
import StrataCore

/// What is told of any fight as it is seen (StrataCore's Telling): every house has one place for words, beside its general's standard, and nothing is ever written anywhere else. There
/// is one for each fight, whichever displays look on. The rest of the traffic between those who command is there as what it is, small dim points on their ways.
final class Teller {
    /// A flat stroke from a to b on the map, in an ink whose fourth part is how many points of line it is across (Shaders/Battle/Eve.metal's EveStroke).
    struct Stroke {
        var a: SIMD2<Float>, b: SIMD2<Float>, ink: SIMD4<Float>
        init(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ ink: SIMD3<Float>, wide: Float) { (self.a, self.b, self.ink) = (a, b, SIMD4(ink, wide)) }
    }
    /// Where a house's words begin: the corner of them nearest the edge of the field, and which way they run from there: -1 to the right, 1 to the left, 0 both ways. It is a place on
    /// the picture, where it stays however closely the field is looked at.
    struct Place { var at: SIMD2<Float>, hang: Float }

    private let letters: Lettering, inks: [SIMD4<Float>], names: [String], size: SIMD2<Float>
    private(set) var places: [Place]
    let map: Names
    /// How high the words of each voice are, in points of a 1728-point screen, and how bright; and where each line of a place stands, from its upper edge.
    private static func pen(_ v: Telling.Line.Voice) -> (size: Float, light: Float) {
        switch v { case .name: return (40, 3.4); case .men: return (27, 1.5); case .hears: return (25, 1.15); case .says: return (30, 3.2); case .odds: return (30, 2.2); case .but: return (27, 2.6); case .news: return (30, 2.6) }
    }
    private static let sizes: [Float] = [21, 25, 27, 30, 40]
    private static let rows: [Float] = [48, 88, 130, 171], head: Float = 14, high: Float = 190

    /// `size`: of the field, in units. `seats`: where each house's general has his standard. `busy`: where there is something to see, and how much. `wide`: how far the longest words run, in points. `labels`: the places that are named, and
    /// `views`: how the map is seen, on a picture of some shape, when they are to be read.
    init(_ device: MTLDevice, _ era: Era, inks: [SIMD4<Float>], names: [String], size: SIMD2<Float>, seats: [SIMD2<Float>], busy: [SIMD3<Float>], wide: Float = 470, labels: [Label], views: @escaping (Double) -> [(SIMD2<Double>, Double)]) {
        (letters, self.inks, self.names, self.size) = (Lettering(device, era, sizes: Teller.sizes), inks, names, size)
        map = Names(device, era, labels, busy: busy, seats: seats, views: views)
        let busy = busy + map.taken(size)
        let scale = size.x / 1728, wide = wide * scale, high = Teller.high * scale
        places = []
        for (k, s) in seats.enumerated() {
            // Away from the edge he stands at, above his standard or below it: wherever least is covered.
            let x = s.x / size.x, hang: Float = x < 0.36 ? -1 : x > 0.64 ? 1 : 0
            var best = Float.infinity, place = Place(at: s, hang: hang)
            func hits(_ x: Float, _ y: Float) -> Bool { Names.corners(size.y / scale).contains { $0.overlap(Names.Box(SIMD2(x, y), SIMD2(x + wide / scale, y + Teller.high))) > 0 } }
            for off in [46, 80, 120, 165, 215] as [Float] { for y in [s.y - off * scale - high, s.y + off * scale] {
                let at = SIMD2(hang == 0 ? min(max(s.x, wide / 2 + 20 * scale), size.x - wide / 2 - 20 * scale) : hang < 0 ? max(s.x - 40 * scale, 30 * scale) : min(s.x + 40 * scale, size.x - 30 * scale), min(max(y, 16 * scale), size.y - high - 16 * scale))
                let left = at.x - wide * (hang + 1) / 2
                var cost = off * 0.03 + abs(at.y - y) + (hits(left / scale, at.y / scale) ? 2000 : 0)
                let middle = SIMD2(left + wide / 2, at.y + high / 2)
                for b in busy where all(abs(SIMD2(b.x, b.y) - middle) .< SIMD2(wide, high) / 2 + 16 * scale) { cost += b.z }
                for (o, other) in seats.enumerated() where o != k { let d = simd_max(abs(other - middle) - SIMD2(wide, high) / 2, .zero); if simd_length(d) < 40 * scale { cost += 200 } }
                if cost < best { (best, place) = (cost, Place(at: at, hang: hang)) }
            } }
            places.append(place)
        }
    }

    /// Strokes of somebody's own, to be laid under the words.
    func lay(_ strokes: [Stroke], _ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, into format: MTLPixelFormat = Board.light) {
        guard !strokes.isEmpty, let b = strokes.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else { return }
        var look = look
        e.setRenderPipelineState(gpu.shape("eveStrokeVertex", "strokeFragment", format))
        e.setVertexBuffer(b, offset: 0, index: 0)
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: strokes.count)
    }

    /// `now`: the onlooker's seconds. `standards`: where each house's general is. `labels`: as they were when this was made, but for what else they are called just now.
    func draw(_ told: Telling, _ dispatches: [Dispatch], standards: [SIMD2<Float>?], labels: [Label], _ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, into format: MTLPixelFormat = Board.light) {
        let now = look.time, shown = simd_smoothstep(0.35, 0.7, look.dawn) * (1 - simd_smoothstep(0.2, 0.45, look.dusk)), tick = Float(look.n) - 1 + look.part, unit = look.span.x / look.out.x * look.line, scale = look.span.x / 1728
        letters.ready(for: look)
        guard shown > 0 else { return }
        var out: [Stroke] = [], plates: [Stroke] = [], over: [Stroke] = []
        func ink(_ s: Int, _ light: Float) -> SIMD3<Float> { SIMD3(inks[s].x, inks[s].y, inks[s].z) * light * shown }
        for d in dispatches where tick > Float(d.sent) && d.lost == nil && tick < Float(d.comes) {
            let s = d.gone(tick), far = max(simd_distance(d.from, d.to), 1), small = d.rank == 1 && !d.up || d.rank == 2, at = d.place(s), back = d.place(max(s - 3 * unit / far, 0))
            out.append(Stroke(back, at, ink(d.side, small ? 0.5 : 0.9) * told.light(d.side, at: now), wide: small ? 0.9 : 1.4))
        }
        for m in told.marks where now > m.born && now < m.gone {
            // One ring, drawn once round the place.
            let part = min((now - m.born) / 0.7, 1), n = 72, fade = min((m.gone - now) / 0.5, 1)
            func p(_ k: Int) -> SIMD2<Float> { let a = Float(k) / Float(n) * 2 * .pi - .pi / 2; return m.at + SIMD2(cos(a), sin(a)) * m.reach }
            for k in 0..<Int(Float(n) * part) { out.append(Stroke(p(k), p(k + 1), ink(m.side, 3.2 * fade), wide: 1.7)) }
        }
        // The one bright point, and the way it has come.
        for p in told.passages where now > p.sent && now < p.gone {
            let steps = max(Int(Atlas.long(p.way) / (6 * scale)), 2), line = Atlas.even(p.way, steps + 1), ends = p.lost ?? p.comes
            let q = min((min(now, ends) - p.sent) / max(p.comes - p.sent, 0.1), 1) * Float(steps), j = min(Int(q), steps - 1), at = simd_mix(line[j], line[j + 1], SIMD2(repeating: q - Float(j))), fade = min(p.gone - now, 1)
            for k in 0..<j { out.append(Stroke(line[k], line[k + 1], ink(p.side, 1.5 * fade), wide: 0.8)) }
            out.append(Stroke(line[j], at, ink(p.side, 1.5 * fade), wide: 0.8))
            if let lost = p.lost {
                // He is struck down.
                let x = (now - lost) / 1.2
                if x < 1 { for k in 0..<4 { let a = Float(k) * .pi / 2 + .pi / 4, o = SIMD2(cos(a), sin(a)) * unit; out.append(Stroke(at + o * (4 + 12 * x), at + o * (4 + 12 * x + 7 * (1 - x)), SIMD3(repeating: 4 * (1 - x) * shown), wide: 1.3)) } }
            } else if now < p.comes + 0.4 { out.append(Stroke(at - SIMD2(3.4 * unit, 0), at + SIMD2(3.4 * unit, 0), simd_mix(ink(p.side, 4), SIMD3(repeating: 4 * shown), SIMD3(repeating: 0.5)), wide: 5.4)) }
        }
        var words: [(Names.Box, Float)] = []
        for s in places.indices {
            let own = told.lines.filter { $0.side == s && now > $0.born && now < $0.gone + 0.4 }
            guard !own.isEmpty else { continue }
            let place = Place(at: look.center + (places[s].at / size - 0.5) * look.span, hang: places[s].hang)
            // A hair from the words to whoever they belong to.
            if let to = standards[s] {
                let below = to.y > place.at.y, from = SIMD2(simd_clamp(to.x, place.at.x - 200 * scale, place.at.x + 200 * scale), place.at.y + (below ? Teller.high * scale : -4 * scale)), way = to - from, far = simd_length(way), most = own.map { min(($0.gone + 0.4 - now) / 0.4, (now - $0.born) / 0.4, 1) }.max()!
                if far > 20 * scale { out.append(Stroke(from, to - way / far * 16 * scale, ink(s, 0.9 * most), wide: 0.6)) }
            }
            // Whose words they are, small, over them.
            if !own.contains(where: { $0.voice == .name }) {
                let much = own.map { min(($0.gone + 0.4 - now) / 0.4, (now - $0.born) / 0.3, 1) }.max()!, y = place.at.y + Teller.head * scale, wide = letters.room(names[s], size: 21).x * scale, from = place.at.x - wide * (place.hang + 1) / 2
                plates.append(Stroke(SIMD2(from - 9 * scale, y), SIMD2(from + wide + 9 * scale, y), .zero, wide: 30 * scale / unit))
                letters.write(names[s], at: SIMD2(place.at.x, y), ink: inks[s], size: 21, light: 1.3 * shown * much, hang: SIMD2(place.hang, 0))
            }
            for l in own {
                let pen = Teller.pen(l.voice), at = SIMD2(place.at.x, place.at.y + (Teller.rows[min(l.row, 3)] - (own.contains { $0.voice == .name } ? 28 : 0)) * scale), come = (now - l.born) / (0.25 + 0.018 * Float(l.words.count)), gone = (now - l.gone) / 0.4
                let wide = letters.room(l.words, size: pen.size).x * scale, from = at.x - wide * (place.hang + 1) / 2
                // The map is left out behind them, or they could not be read for all that there is on it.
                if come > 0 { words.append((map.box(SIMD2(from, at.y - 16 * scale), SIMD2(from + wide, at.y + 16 * scale), look), min(1, come * 2, 1 - max(gone, 0)))) }
                if come > 0, gone < 0.7 { plates.append(Stroke(SIMD2(from - 9 * scale, at.y), SIMD2(from - 9 * scale + (wide + 18 * scale) * min(come * 1.3, 1), at.y), .zero, wide: 43 * scale / unit)) }
                let left: Float = l.struck.map { now > $0 ? 0.45 : 1 } ?? 1
                letters.write(l.words, at: at, ink: inks[s], size: pen.size, much: min(come, 1) + max(gone, 0), light: pen.light * shown * left, hang: SIMD2(place.hang, 0))
                if let struck = l.struck, now > struck {
                    over.append(Stroke(SIMD2(from - 6 * scale, at.y), SIMD2(from - 6 * scale + (wide + 12 * scale) * min((now - struck) / 0.25, 1), at.y), ink(s, 3 * (1 - max(gone, 0))), wide: 1.8))
                }
            }
        }
        if look.optic == Optic.strategic.number { map.draw(labels, told, inks: inks, under: words, light: shown, e, gpu, look, by: self, into: format) }
        lay(out, e, gpu, look, into: format)
        lay(plates, e, gpu, look, into: format)
        lay(over, e, gpu, look, into: format)
        letters.draw(e, gpu, look, into: format)
    }
}

/// The same for a mass battle, laid over everything on its map.
final class Told: Layer {
    let depth = Depth.chart, teller: Teller

    init(_ battle: Battle) {
        let c = battle.command
        var camps = (c.eve?.bivouacs.map(\.at) ?? c.units.map(\.at)).map { SIMD3($0, 0.1) }
        // A garrison stands where it stands for days.
        if c.besieging != nil { camps += c.units.filter { $0.side == 1 }.flatMap { u in (-2...2).map { SIMD3(u.at - u.look * u.extent.x / 2 + SIMD2(-u.look.y, u.look.x) * u.extent.y * Float($0) / 2, 2) } } }
        teller = Teller(battle.lab.gpu.device, battle.engagement.era, inks: c.houses.map(\.ink), names: c.houses.map(\.name), size: SIMD2<Float>(c.field.size), seats: c.seats.map(\.at), busy: camps + c.thoroughfares.map { SIMD3($0, 1) } + c.battlegrounds.map { SIMD3($0, 3) }, wide: c.scenes.isEmpty ? 470 : 900, labels: c.labels) { [unowned battle] shape in
            // A siege is seen whole and then from near; a city house by house.
            let field = SIMD2<Double>(SIMD2<Float>(battle.command.field.size)), whole = (field / 2, min(field.x, field.y * shape) * 0.985)
            if battle.command.besieging != nil { return [battle.framed(1, shape: shape, nearest: true)!, whole] }
            return battle.command.scenes.map { Glide.view($0, shape, field) } + [whole]
        }
    }
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) { chart(e, gpu, look, battle, into: Board.light) }
    func chart(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle, into format: MTLPixelFormat) {
        let c = battle.command, all = battle.havoc.officers(look.part)
        teller.draw(c.telling, c.dispatches, standards: c.houses.indices.map { s in all.first { $0.side == s && $0.rank == 0 }?.at }, labels: c.labels, e, gpu, look, into: format)
    }
}
