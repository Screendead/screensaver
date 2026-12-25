import Metal
import simd
import StrataCore

/// What the places of a fight are called, written on its map, and a small compass in the corner of it: for whoever hears a general speak of the west hill and looks for it. They stay
/// where they are for the whole fight, dim; and what is named in the words on the screen has the light of the house that says them for as long as they stand. There is one for each fight.
final class Names {
    /// Of the picture, in points of a 1728-point screen.
    struct Box {
        var low: SIMD2<Float>, high: SIMD2<Float>
        init(_ low: SIMD2<Float>, _ high: SIMD2<Float>) { (self.low, self.high) = (low, high) }
        func grown(_ by: Float) -> Box { Box(low - by, high + by) }
        /// How deep one lies in the other; below 0, how far apart they are.
        func overlap(_ o: Box) -> Float { (simd_min(high, o.high) - simd_max(low, o.low)).min() }
        func holds(_ p: SIMD2<Float>) -> Bool { all(p .> low) && all(p .< high) }
    }
    /// What is not written over: the compass, and the table of numbers.
    static func corners(_ high: Float) -> [Box] { [Box(SIMD2(1728 - 128, 0), SIMD2(1728, 138)), Box(SIMD2(0, high - 200), SIMD2(340, high))] }

    /// Where a name stands: from the nearest edge of its place, so many points to its middle; and whether a hair leads there.
    private struct Put { var edge = SIMD2<Float>(), off = SIMD2<Float>(), hair = false }
    private static let size: Float = 19, dim = SIMD4<Float>(0.24, 0.25, 0.28, 0.9)
    private let letters: Lettering, labels: [Label], rooms: [SIMD2<Float>], busy: [SIMD3<Float>], seats: [SIMD2<Float>], views: (Double) -> [(SIMD2<Double>, Double)]
    private var puts: [Double: [Put]] = [:], read: [String: (labels: [Int], points: [Int])] = [:]

    init(_ device: MTLDevice, _ era: Era, _ labels: [Label], busy: [SIMD3<Float>], seats: [SIMD2<Float>], views: @escaping (Double) -> [(SIMD2<Double>, Double)]) {
        (letters, self.labels, self.busy, self.seats, self.views) = (Lettering(device, era, sizes: [Names.size]), labels, busy, seats, views)
        rooms = labels.map { [letters] in SIMD2(letters.room($0.written, size: Names.size).x, 22) }
    }
    private struct View {
        let corner: SIMD2<Float>, unit: Float, high: Float
        init(_ middle: SIMD2<Float>, _ span: SIMD2<Float>) { (corner, unit, high) = (middle - span / 2, span.x / 1728, 1728 * span.y / span.x) }
        func points(_ p: SIMD2<Float>) -> SIMD2<Float> { (p - corner) / unit }
        func units(_ p: SIMD2<Float>) -> SIMD2<Float> { corner + p * unit }
    }
    func box(_ low: SIMD2<Float>, _ high: SIMD2<Float>, _ look: Look) -> Box { let v = View(look.center, look.span); return Box(v.points(low), v.points(high)) }
    private func box(_ i: Int, _ p: Put, _ v: View) -> Box { let m = v.points(p.edge) + p.off; return Box(m - rooms[i] / 2, m + rooms[i] / 2) }

    /// Beside its place, where least lies under it, in every view the place is seen in; none over another, a seat, a corner or the edge.
    private func laid(_ shape: Double) -> [Put] {
        if let p = puts[shape] { return p }
        let views = views(shape).map { View(SIMD2<Float>($0.0), SIMD2(Float($0.1), Float($0.1 / shape))) }, seen = views.map { v in busy.map { SIMD3(v.points(SIMD2($0.x, $0.y)), $0.z) }.filter { $0.x > 0 && $0.y > 0 && $0.x < 1728 && $0.y < v.high } }
        var out = [Put](repeating: Put(), count: labels.count), done: [Int] = []
        let ways: [SIMD2<Float>] = [SIMD2(1, 0), SIMD2(-1, 0), SIMD2(0, -1), SIMD2(0, 1), SIMD2(0.7, -0.7), SIMD2(-0.7, -0.7), SIMD2(0.7, 0.7), SIMD2(-0.7, 0.7)]
        // Those that have least choice first: what is written on its place moves last.
        for i in labels.indices.sorted(by: { (labels[$0].half == .zero ? 1 : 0, $0) < (labels[$1].half == .zero ? 1 : 0, $1) }) {
            let l = labels[i], on = l.half == .zero
            var tried: [(Put, Float)] = []
            if on { tried.append((Put(edge: l.at), 0)) }
            let gaps: [Float] = on ? [30, 60, 100, 150] : [9, 30, 55, 85, 120, 160]
            for gap in gaps { for (k, w) in ways.enumerated() {
                let side: SIMD2<Float> = on ? .zero : SIMD2(w.x.sign(0.1), w.y.sign(0.1)) * rooms[i] / 2
                tried.append((Put(edge: l.at + w * l.half, off: w * gap + side, hair: !on && gap > 20), gap * 0.12 + Float(k) * 0.2))
            } }
            var best = Float.infinity
            for (p, far) in tried {
                var cost = far
                for (v, busy) in zip(views, seen) {
                    let at = v.points(l.at), b = box(i, p, v)
                    guard at.x > 0, at.y > 0, at.x < 1728, at.y < v.high else { continue }
                    if b.low.x < 14 || b.low.y < 10 || b.high.x > 1714 || b.high.y > v.high - 10 { cost += 3000 }
                    for o in Names.corners(v.high) where b.overlap(o) > 0 { cost += 3000 }
                    for o in done where b.overlap(box(o, out[o], v).grown(9)) > 0 { cost += 1000 }
                    for s in seats { let s = v.points(s); if b.overlap(Box(s - 30, s + 30)) > 0 { cost += 1000 } }
                    // Nor over another place.
                    for (o, other) in labels.enumerated() where o != i && other.half != .zero { let m = v.points(other.at), h = other.half / v.unit; if b.overlap(Box(m - h, m + h)) > 0 { cost += 30 } }
                    let room = b.grown(5)
                    for s in busy where room.holds(SIMD2(s.x, s.y)) { cost += s.z }
                }
                if cost < best { (best, out[i]) = (cost, p) }
            }
            done.append(i)
        }
        if puts.count > 8 { puts = [:] }
        puts[shape] = out
        return out
    }
    /// Where names stand, on a picture of the field's own shape, for the words to keep clear of (Teller's `busy`).
    func taken(_ size: SIMD2<Float>) -> [SIMD3<Float>] {
        let shape = Double(size.x / size.y), puts = laid(shape)
        return views(shape).flatMap { m, across in
            let v = View(SIMD2<Float>(m), SIMD2(Float(across), Float(across / shape)))
            return labels.indices.flatMap { i -> [SIMD3<Float>] in
                let b = box(i, puts[i], v), m = v.points(labels[i].at), h = labels[i].half / v.unit
                func over(_ b: Box, _ rows: ClosedRange<Int>, _ much: Float) -> [SIMD3<Float>] { rows.flatMap { y in (0...4).map { x in SIMD3((b.low + (b.high - b.low) * SIMD2(Float(x) / 4, Float(y) / 4)) * size.x / 1728, much) } } }
                // And a house that fills half the picture is what the words are about.
                return over(b, 2...2, 12) + (h.max() > 100 ? over(Box(m - h, m + h), 0...4, 20) : [])
            }
        }
    }

    /// `under`: the words that stand on the picture, to which a name gives way, and how far each is there. `now`: the same places, by all that they are called at this moment.
    func draw(_ now: [Label], _ told: Telling, inks: [SIMD4<Float>], under words: [(Box, Float)], light: Float, _ e: MTLRenderCommandEncoder, _ gpu: GPU, _ look: Look, by teller: Teller, into format: MTLPixelFormat) {
        let v = View(look.center, look.span), puts = laid(Double((look.out.x / look.out.y * 1000).rounded() / 1000))
        var lit = [SIMD4<Float>](repeating: .zero, count: labels.count), shown = [SIMD4<Float>](repeating: .zero, count: 9)
        for l in told.lines where look.time > l.born && look.time < l.gone + 0.4 {
            let much = min((look.time - l.born) / 0.4, (l.gone + 0.4 - look.time) / 0.4, 1), key = "\(l.side) \(now.firstIndex { $0.also.contains("the wall") } ?? -1) \(l.words)"
            let named = read[key] ?? { let n = Label.named(in: l.words, by: l.side, among: now, about: told.marks.last { $0.side == l.side }?.at); return (n.labels, n.points) }()
            if read.count > 60 { read = [:] }
            read[key] = named
            for i in named.labels where much > lit[i].w { lit[i] = SIMD4(inks[l.side].x, inks[l.side].y, inks[l.side].z, much) }
            for i in named.points where much > shown[i].w { shown[i] = SIMD4(inks[l.side].x, inks[l.side].y, inks[l.side].z, much) }
        }
        /// Quiet, or in the ink of whoever speaks of it; `w`, how many times that.
        func ink(_ s: SIMD4<Float>, _ bright: Float) -> SIMD4<Float> { simd_mix(Names.dim, SIMD4(s.x, s.y, s.z, bright), SIMD4(repeating: s.w)) }
        func flat(_ i: SIMD4<Float>, _ much: Float) -> SIMD3<Float> { simd_mix(SIMD3(i.x, i.y, i.z), SIMD3(repeating: 1), SIMD3(repeating: 0.18)) * i.w * much }
        var strokes: [Teller.Stroke] = [], over: [(Box, Float)] = words + Names.corners(v.high).map { ($0, 1) }
        for i in labels.indices {
            let b = box(i, puts[i], v), m = (b.low + b.high) / 2
            guard b.high.x > 0, b.low.x < 1728, b.high.y > 0, b.low.y < v.high else { continue }
            // Whole on the picture, or not there; and it gives way as others come near.
            var there = simd_smoothstep(0, 10, min(b.low.x, b.low.y, 1728 - b.high.x, v.high - b.high.y))
            for (o, much) in over { there *= 1 - much * simd_smoothstep(-6, 3, b.overlap(o)) }
            over.append((b, there))
            guard there > 0.01 else { continue }
            let ink = ink(lit[i], 2.6), edge = v.points(puts[i].edge)
            letters.write(labels[i].written, at: v.units(m), ink: SIMD4(ink.x, ink.y, ink.z, 1), size: Names.size, light: ink.w * light * there)
            if puts[i].hair {
                // From the side of the name that looks at its place.
                let from = simd_clamp(edge, b.low - SIMD2(5, -4), b.high + SIMD2(5, -4)), way = edge - from, far = simd_length(way)
                if far > 6 { strokes.append(Teller.Stroke(v.units(from), v.units(edge), flat(ink, light * there * 0.8), wide: 0.6)) }
            }
            if labels[i].half != .zero { strokes.append(Teller.Stroke(v.units(edge - SIMD2(1.5, 0)), v.units(edge + SIMD2(1.5, 0)), flat(ink, light * there), wide: 2.4)) }
        }
        strokes += compass(v, look, light) { ink(shown[$0], 2.8) } flat: { flat($0, $1) } lit: { shown[$0].w }
        teller.lay(strokes, e, gpu, look, into: format)
        letters.draw(e, gpu, look, into: format)
    }
    /// North is the top of the picture.
    private static let rose = SIMD2<Float>(1728 - 62, 76)
    /// A ring, a mark at each of its eight points, and a hand to the north; whichever is spoken of has a broad one.
    private func compass(_ v: View, _ look: Look, _ light: Float, ink: (Int) -> SIMD4<Float>, flat: (SIMD4<Float>, Float) -> SIMD3<Float>, lit: (Int) -> Float) -> [Teller.Stroke] {
        let quiet = flat(Names.dim, light), r: Float = 27
        func way(_ k: Float) -> SIMD2<Float> { SIMD2(sin(k * .pi / 4), -cos(k * .pi / 4)) }
        func stroke(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ ink: SIMD3<Float>, _ wide: Float) -> Teller.Stroke { Teller.Stroke(v.units(Names.rose + a), v.units(Names.rose + b), ink, wide: wide) }
        // The map is left out behind it, as it is behind words.
        var out = [stroke(SIMD2(-40, -8), SIMD2(40, -8), .zero, 104 * (look.out.x / 1728) / look.line)]
        out += (0..<48).map { stroke(way(Float($0) / 6) * r, way(Float($0 + 1) / 6) * r, quiet, 1) }
        for k in 0..<8 { out.append(stroke(way(Float(k)) * (k % 2 == 0 ? r - 7 : r - 4), way(Float(k)) * r, quiet, 1)) }
        out.append(stroke(.zero, way(0) * (r - 7), quiet, 1))
        // Drawn, since not every age's capital can be read by whoever knows another's.
        for (a, b) in [(SIMD2<Float>(-5, -37), SIMD2<Float>(-5, -51)), (SIMD2(-5, -51), SIMD2(5, -37)), (SIMD2(5, -37), SIMD2(5, -51))] { out.append(stroke(a, b, lit(0) > 0 ? flat(ink(0), light) : quiet, 1.4)) }
        for k in 0..<8 where lit(k) > 0 { out.append(stroke(way(Float(k)) * 5, way(Float(k)) * (r + 6), flat(ink(k), light * lit(k)), 3)) }
        if lit(8) > 0 { out.append(stroke(SIMD2(-4, 0), SIMD2(4, 0), flat(ink(8), light * lit(8)), 6.4)) }
        return out
    }
}
private extension Float {
    /// Which way it points, if it is more than `least`: -1, 0 or 1.
    func sign(_ least: Float) -> Float { self > least ? 1 : self < -least ? -1 : 0 }
}
