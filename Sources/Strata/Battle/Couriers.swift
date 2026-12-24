import Metal
import simd
import StrataCore

/// The messages of any fight as they are seen and read: a rider on his way, a horn that carries, a wire, a wireless, and what they say, set beside whoever sends it and then, if it is
/// an order, beside whoever gets it (Shaders/Battle/Dispatch.metal, whose Trace this mirrors). It is told of them after every tick; it holds back what there is no room to read.
final class Couriers {
    /// A stroke of light from `a` to `b`, so many pixels of a point's quarter wide at `b` and at `a`.
    struct Trace {
        enum Kind: UInt32 { case body, dust, line }
        var a: SIMD2<Float>, b: SIMD2<Float>, ink: SIMD4<Float>, wide: Float, tip: Float, kind: UInt32, spare: UInt32 = 0
    }
    /// A place that is to stay clear of words, and how far round it.
    struct Shy { let at: SIMD2<Float>, reach: Float }
    /// Words where they stand on the field, and for how long, in the onlooker's seconds.
    private struct Caption { var at: SIMD2<Float>, half: SIMD2<Float>, anchor: SIMD2<Float>, born: Float, until: Float }
    /// A message that is being read.
    private struct Note { let id: Int, side: Int, words: String, weight: Int; var first: Caption, second: Caption?, once: Bool }

    private let letters: Lettering, inks: [SIMD4<Float>], size: SIMD2<Float>
    /// How many of a side's messages are read at once, and all sides' together.
    private let each: Int, most = 4
    /// Where somebody else's words stand.
    private var kept: [Caption] = []
    private var dispatches: [Dispatch] = [], notes: [Note] = [], waiting: [(d: Dispatch, since: Float)] = [], last: Int?, now: Float = 0, said: [(words: String, side: Int, at: Float)] = []

    /// `size`: of the field, in units.
    init(_ device: MTLDevice, _ era: Era, inks: [SIMD4<Float>], size: SIMD2<Float>) {
        (letters, self.inks, self.size, each) = (Lettering(device, era), inks, size, inks.count > 2 ? 1 : 2)
    }

    // For how long words stand, how long they take to come and to go, and how long one may wait for room, in the onlooker's seconds.
    private static let coming: Float = 0.3, going: Float = 0.5
    /// How long a side has said nothing before it tells of what is only routine, and before the same is said again.
    private static let quiet: Float = 12, again: Float = 60
    private static func patience(_ weight: Int) -> Float { weight >= 4 ? 5 : 1.6 }
    private static func stands(_ words: String) -> Float { 3.7 + 0.035 * Float(words.count) }
    /// How high words are, in points: what matters most is a little larger.
    private static func height(_ weight: Int) -> Float { weight >= 6 ? 13 : 11.5 }

    /// After a tick, the `n`th. `now`: the onlooker's seconds at the last tick but one. `crowd`: how much there is to see at a place.
    func tick(_ all: [Dispatch], n: Int, now: Float, shy: [Shy] = [], crowd: (SIMD2<Float>) -> Float = { _ in 0 }) {
        self.now = now
        // Words that were being read when a fight was put away are not read again.
        let new = last.map { l in all.filter { $0.id > l } } ?? all.filter { n - $0.sent < 2 }
        last = max(last ?? 0, all.map(\.id).max() ?? 0)
        dispatches = all
        waiting += new.filter { !$0.words.isEmpty }.map { ($0, now) }
        waiting.removeAll { now - $0.since > Couriers.patience($0.d.weight) }
        // What matters less is not said twice while something that matters more waits.
        notes.removeAll { x in x.second == nil && now > x.first.until + Couriers.going && waiting.contains { $0.d.side == x.side && $0.d.weight > x.weight + 1 } }
        for i in notes.indices {
            guard notes[i].second == nil, !notes[i].once, now >= notes[i].first.until, !waiting.contains(where: { $0.d.side == notes[i].side && $0.d.weight > notes[i].weight + 1 }), let d = all.first(where: { $0.id == notes[i].id }), d.lost == nil, n >= d.comes else { continue }
            notes[i].second = place(notes[i].words, notes[i].weight, d.to, shy, crowd)
        }
        notes.removeAll { x in
            if let s = x.second { return now > s.until + Couriers.going }
            // One whose rider is taken is over when it has been read once.
            guard now > x.first.until + Couriers.going else { return false }
            return x.once || all.first { $0.id == x.id }.map { $0.lost != nil } ?? true
        }
        said.removeAll { now - $0.at > Couriers.again }
        // What matters most comes first. What matters less has to make room for it, once it has been read.
        waiting.sort { ($0.d.weight, -$0.d.id) > ($1.d.weight, -$1.d.id) }
        var left: [(d: Dispatch, since: Float)] = []
        for w in waiting {
            let own = notes.filter { $0.side == w.d.side }
            // One thing is told once, by whoever tells it first; an order is another side's own, whatever its words.
            if said.contains(where: { $0.words == w.d.words && ($0.side == w.d.side || w.d.up) }) { continue }
            if w.d.weight <= 3, said.contains(where: { $0.side == w.d.side && now - $0.at < Couriers.quiet }) { continue }
            if own.count < each, notes.count < most {
                said.append((w.d.words, w.d.side, now))
                // Where it had to wait until it came, it is read there.
                let came = n >= w.d.comes && !w.d.up
                notes.append(Note(id: w.d.id, side: w.d.side, words: w.d.words, weight: w.d.weight, first: place(w.d.words, w.d.weight, came ? w.d.to : w.d.from, shy, crowd), second: nil, once: came || w.d.up))
            } else {
                left.append(w)
                if let i = notes.indices.filter({ notes[$0].side == w.d.side && notes[$0].weight + 1 < w.d.weight }).min(by: { notes[$0].weight < notes[$1].weight }) {
                    // It still has its time where it stands, and is not said again.
                    if let s = notes[i].second { notes[i].second!.until = min(s.until, max(now, s.born + 3.5 + Couriers.coming)) }
                }
            }
        }
        waiting = left
    }

    /// Whatever words stand on the picture now.
    private var taken: [Caption] { (notes.map { $0.second ?? $0.first } + kept).filter { $0.until + Couriers.going > now } }
    /// Room for somebody else's words, `half` as wide and as high as this: whichever of `spots`, the best first, costs least, where nobody's words are covered if there is one.
    /// It is kept free `until` then.
    func keep(_ half: SIMD2<Float>, among spots: [SIMD2<Float>], until: Float, cost: (SIMD2<Float>) -> Float) -> SIMD2<Float> {
        kept.removeAll { $0.until + Couriers.going < now }
        let others = taken
        func price(_ p: SIMD2<Float>) -> Float {
            let over = simd_max(abs(p - size / 2) + half + 14 - size / 2, .zero)
            return cost(p) + 40 * (over.x + over.y) + others.reduce(0) { let o = half + $1.half + 6 - abs(p - $1.at); return o.x > 0 && o.y > 0 ? $0 + 4000 : $0 }
        }
        let at = spots.map { ($0, price($0)) }.min { $0.1 < $1.1 }!.0
        kept.append(Caption(at: at, half: half, anchor: at, born: now, until: until))
        return at
    }

    /// Where words are set so that they can be read: close to whoever they belong to, on the field, over nobody else's words, and not where there is most to see.
    private func place(_ words: String, _ weight: Int, _ anchor: SIMD2<Float>, _ shy: [Shy], _ crowd: (SIMD2<Float>) -> Float) -> Caption {
        let half = letters.room(words, size: Couriers.height(weight)) / 2 * size.x / 1728 + 4, taken = taken
        var best = Float.infinity, at = anchor
        for far in [1, 1.7, 2.6, 3.8] as [Float] {
            // Under him, above his standard, and to either side of him.
            for (k, way) in ([[0, 1], [0, -1], [1, 0.3], [-1, 0.3], [1, 1], [-1, 1], [1, -1], [-1, -1]] as [SIMD2<Float>]).enumerated() {
                let gap = SIMD2<Float>(way.x == 0 ? 0 : 20, way.y < 0 ? 32 : 9) * far, p = anchor + way * (gap + half * SIMD2(way.y.magnitude == 1 && way.x != 0 ? 0.7 : 1, 1))
                var cost = 26 * (far - 1) + Float(k) * 3
                let over = simd_max(abs(p - size / 2) + half + 8 - size / 2, .zero)
                cost += 40 * (over.x + over.y)
                for t in taken { let o = half + t.half + 6 - abs(p - t.at); if o.x > 0, o.y > 0 { cost += 4000 } }
                for s in shy { let d = simd_length(simd_max(abs(s.at - p) - half, .zero)); if d < s.reach { cost += 400 * (1 - d / s.reach) + 90 } }
                for x in [-0.8, 0, 0.8] as [Float] { cost += 9 * crowd(p + SIMD2(x * half.x, 0)) }
                if cost < best { best = cost; at = p }
            }
        }
        // Well inside the picture, whatever else.
        at = simd_clamp(at, half + 14, size - half - 14)
        return Caption(at: at, half: half, anchor: anchor, born: now, until: now + Couriers.coming + Couriers.stands(words))
    }

    /// `part` of the way from the last tick but one to the last, over everything.
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, into format: MTLPixelFormat = Board.light) {
        let shown = simd_smoothstep(0.6, 0.9, look.dawn) * (1 - simd_smoothstep(0.2, 0.45, look.dusk))
        guard shown > 0 else { return }
        var out: [Trace] = []
        let t = Float(look.n) - 1 + look.part, unit = look.span.x / look.out.x * look.line
        for d in dispatches { trace(d, t, look, unit, shown, &out) }
        for x in notes { for c in [x.first, x.second].compactMap({ $0 }) {
            let come = (look.time - c.born) / Couriers.coming, gone = (look.time - c.until) / Couriers.going
            guard come > 0, gone < 1 else { continue }
            // A hair from the words to whoever they belong to.
            let edge = simd_clamp(c.anchor, c.at - c.half, c.at + c.half), to = c.anchor - edge, reach = simd_length(to)
            if reach > 6 { out.append(Trace(a: edge + to * min(4 * unit / reach, 0.4), b: edge + to * min(come, 1) * max(1 - 3 * unit / reach, 0.5), ink: SIMD4(SIMD3(inks[x.side].x, inks[x.side].y, inks[x.side].z), 1.3 * shown * min(1 - gone, 1)), wide: look.line * 0.45, tip: look.line * 0.45, kind: Trace.Kind.line.rawValue)) }
            letters.write(x.words, at: c.at, ink: inks[x.side], size: Couriers.height(x.weight), much: min(come, 1) + max(gone, 0), light: (x.weight >= 6 ? 3.2 : 2.4) * shown)
        } }
        if !out.isEmpty, let b = out.withUnsafeBytes({ gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) {
            var look = look
            e.setRenderPipelineState(gpu.shape("traceVertex", "strokeFragment", format))
            e.setVertexBuffer(b, offset: 0, index: 0)
            e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
            var count = UInt32(out.count)
            e.setVertexBytes(&count, length: 4, index: 2)
            // On the map there is black enough round them.
            let edged = look.optic != Optic.strategic.number
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: edged ? 2 * out.count : out.count, baseInstance: edged ? 0 : out.count)
        }
        letters.draw(e, gpu, look, into: format)
    }

    /// One message at a moment. `unit`: a quarter more than a point of the screen, in units.
    private func trace(_ d: Dispatch, _ t: Float, _ v: Look, _ unit: Float, _ shown: Float, _ out: inout [Trace]) {
        let ink = inks[d.side], ends = Float(d.lost ?? d.comes), since = (t - ends) / v.rate, s = d.gone(t), small = d.rank == 1 && !d.up || d.rank == 2
        guard t > Float(d.sent), since < 1.6 else { return }
        func add(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ wide: Float, _ tip: Float, _ light: Float, _ kind: Trace.Kind, white: Float = 0) {
            guard light > 0.01 else { return }
            let c = simd_mix(SIMD3(ink.x, ink.y, ink.z), SIMD3(repeating: 1), SIMD3(repeating: white))
            out.append(Trace(a: a, b: b, ink: SIMD4(c, light * shown), wide: wide, tip: tip, kind: kind.rawValue))
        }
        func ring(_ at: SIMD2<Float>, _ r: Float, _ wide: Float, _ light: Float) {
            guard r > 1, light > 0.01 else { return }
            // No chord is further than a quarter of a pixel from the arc.
            let n = min(max(Int(4.5 * (r * v.out.x / v.span.x).squareRoot()), 20), 180)
            func p(_ k: Int) -> SIMD2<Float> { let a = Float(k) / Float(n) * 2 * .pi; return at + SIMD2(cos(a), sin(a)) * r }
            for k in 0..<n { add(p(k), p(k + 1), wide, wide, light, .line) }
        }
        let far = d.way.isEmpty ? simd_distance(d.from, d.to) : zip(d.way, d.way.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }
        guard far > 2 else { return }
        switch d.manner {
        case .rider, .runner:
            let told = !d.words.isEmpty, pale: Float = told ? 1 : 0.6
            if small {
                if since < 0 { add(d.place(max(s - 9 * unit / far, 0)), d.place(s), v.line * 0.9, 0, 2.2, .body, white: 0.15) }
                return
            }
            // His way is dotted on the map, and lit where he has just passed: a shell leaves a streak, a rider the prints of his horse.
            let step = 6.5 * unit, long = (told ? 95 : 48) * unit, at = s * far + max(since, 0) * 60 * unit
            for k in stride(from: Int(max(at - long, 0) / step), through: Int((told && since < 0 ? far : min(at, s * far)) / step), by: 1) {
                let x = Float(k) * step, behind = at - x
                if behind < 0 { add(d.place(x / far), d.place(min((x + 1.6 * unit) / far, 1)), v.line * 0.6, v.line * 0.6, 0.55 * min((t - Float(d.sent)) / v.rate * 2, 1), .line) }
                else if behind < long, behind > 4 * unit { let y = 1 - behind / long; add(d.place(x / far), d.place(min((x + 2.6 * unit) / far, 1)), v.line * (0.8 + 0.8 * y), v.line * (0.8 + 0.8 * y), 3.6 * y * pale, .dust, white: 0.35 * y) }
            }
            if since < 0 {
                let at = d.place(s), back = d.place(max(s - 4 * unit / far, 0)), way = simd_distance(at, back) > 0.01 ? simd_normalize(at - back) : SIMD2(1, 0), half = (d.manner == .rider ? 5 : 3.6) * unit * (told ? 1 : 0.8)
                add(at + way * half, at - way * half, v.line * (d.manner == .rider ? 4.4 : 3.2) * (told ? 1 : 0.8), 0, told ? 4 : 2.8, .body, white: told ? 0.6 : 0.3)
            } else if d.lost != nil {
                // He is struck down.
                let at = d.place(s), x = since / 0.9
                if x < 1 { for k in 0..<4 { let a = Float(k) * .pi / 2 + .pi / 4, o = SIMD2(cos(a), sin(a)); add(at + o * unit * (3 + 9 * x), at + o * unit * (3 + 9 * x + 5 * (1 - x)), v.line, v.line * 0.6, 4 * (1 - x), .body, white: 0.4) } }
            } else {
                let x = since / 0.7
                if x < 1 { ring(d.to, unit * (4 + 15 * x), v.line * 0.8 * (1 - 0.5 * x), 3 * (1 - x) * pale) }
            }
        case .signal:
            // Three blasts, one after another.
            let r = min(max(simd_distance(d.from, d.to), 60), 130), x = (t - Float(d.sent)) / Float(max(d.comes - d.sent, 1))
            for k in 0..<3 { let y = x - 0.22 * Float(k); if y > 0, y < 1 { ring(d.from, r * y, v.line * 0.75, 1.7 * (1 - y) * min(y * 12, 1)) } }
        case .wire:
            let fade = min((t - Float(d.sent)) / v.rate / 0.25, 1) * (1 - max(since, 0) / 1.6), n = max(Int(far / 12), 2), whole = d.lost == nil
            let gap = whole ? 2 : 0.35 + 0.3 * Float(d.id % 7) / 6
            for k in 0..<n { let a = Float(k) / Float(n), b = Float(k + 1) / Float(n); if abs(a - gap) > 0.03 { add(d.place(a), d.place(b), v.line * 0.45, v.line * 0.45, 0.8 * fade, .line) } }
            let beat = (t - Float(d.sent)) / v.rate * 1.5
            for k in 0..<4 {
                let y = (beat + Float(k) / 4).truncatingRemainder(dividingBy: 1), x = d.up ? 1 - y : y
                if whole || x < gap { add(d.place(max(x - 5 * unit / far, 0)), d.place(min(x + 5 * unit / far, 1)), v.line * 1.5, v.line * 1.5, 3.4 * fade, .body, white: 0.4) }
            }
        case .radio:
            let age = (t - Float(d.sent)) / v.rate, lasts = Float(d.comes - d.sent) / v.rate
            if small {
                if s < 1 { add(d.place(max(s - 0.3, 0)), d.place(s), v.line * 0.6, 0, 1.6 * (1 - s), .line) }
                return
            }
            for k in 0..<4 {
                let y = age / lasts * 1.6 - 0.2 * Float(k)
                if y > 0, y < 1 {
                    ring(d.from, unit * (5 + 26 * y), v.line * 0.6, 2.2 * (1 - y))
                    add(d.place(max(y - 0.12, 0)), d.place(y), v.line * 1.1, 0, 3.4, .body, white: 0.35)
                }
                let z = y - 0.75
                if z > 0, z < 1 { ring(d.to, unit * (24 - 19 * z), v.line * 0.6, 2.2 * z) }
            }
        }
    }
}

/// The messages of a mass battle, laid over everything on its map.
final class Mail: Layer {
    let depth = Depth.chart, couriers: Couriers

    init(_ battle: Battle) { couriers = Couriers(battle.lab.gpu.device, battle.engagement.era, inks: battle.command.houses.map(\.ink), size: SIMD2<Float>(battle.command.field.size)) }

    func tick(_ p: Pass, _ battle: Battle) {
        let c = battle.command
        // Clear of the heads of the great arrows, of the seats, and of whoever stands under a standard.
        let heads = (battle.havoc.atlas?.heads ?? []).map { Couriers.Shy(at: $0, reach: 34) }
        let shy = heads + c.seats.map { Couriers.Shy(at: $0.at, reach: 30) } + c.officers.filter(\.alive).map { Couriers.Shy(at: $0.at - SIMD2(0, 9), reach: $0.rank == 0 ? 20 : 12) }
        // Asked for only when there are words to be set, and then a hundred times.
        var there: [SIMD3<Float>]?
        couriers.tick(c.dispatches, n: battle.n, now: battle.seconds, shy: shy) { p in
            if there == nil { there = c.units.filter(\.fights).map { SIMD3($0.report.at, $0.strength * (1 + 5 * $0.report.engaged)) } }
            return there!.reduce(Float(0)) { simd_distance_squared(SIMD2($1.x, $1.y), p) < 50 * 50 ? $0 + $1.z : $0 }
        }
    }
    func draw(_ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, _ battle: Battle) { couriers.draw(e, gpu, look) }
}
