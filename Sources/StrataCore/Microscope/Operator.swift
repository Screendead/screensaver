import simd

/// Someone patient at the microscope: finds a story, moves in, follows it, and now and then pulls back to the whole world.
/// Knows nothing of the GPU, and lives in ticks of a sixtieth of a second, so a clip at any speed shows the path the screen shows.
package final class Operator {
    package enum Kind: String { case giant, pulse, dividing, hunter, border, crowd, lone, around, world }

    package struct Shot {
        package var kind: Kind, span: Double, offset = Point(), hold: Double
        package var at: Point                           // the subject, unwrapped
        package var area = 0.0, size = 0.0, reach = 0.0 // its size when chosen, and its size and half-length lately
        package var blocks: [Int] = []                  // where it was at the last look
        package var creep = 0.0, born = 0               // the slow push in or out, as a power of e a second
        package var goal = Point(), chain = [Point](repeating: Point(), count: 4)
        package var dull = 0, empty = false             // looks in a row with nothing to stay for; nearly all water

        init(_ kind: Kind, at: Point, span: Double, hold: Double = 0, body: Survey.Body? = nil) {
            self.kind = kind; self.span = span; self.hold = hold; self.at = at
            reach = body?.long ?? 0; area = body?.area ?? 0; size = area
            settle()
        }
        mutating func settle() { goal = at - offset * span; chain = chain.map { _ in goal } }
        var center: Point { chain[3] }
    }

    /// The fastest any corner of the picture may move, in picture widths a second, and the longest a move may take.
    static let fastest = 0.125, longest = 14.0
    /// How many times wider or closer one move can make the view, with a little to spare for a pan.
    private static let stretch = 4.6

    let grid: Point, aspect: Double, unit: Double
    package private(set) var shot: Shot, look: Survey
    package private(set) var center = Point(), span = 0.0
    private var next: Shot?, moveStart = 0, moveLength = 0.0, landed = 0
    private var state: UInt64, past: [(Kind, Point)] = [], sinceWorld = 0, patience = 5
    package var onShot: ((Int, Shot, Double) -> Void)?

    /// `usual` is how wide a view of this culture shows as much as 415 cells of the wild one do; every span scales with it.
    package init(seed: UInt32, grid: Point, aspect: Double, usual: Double, sight look: Survey, at n: Int) {
        self.grid = grid; self.aspect = aspect; self.look = look
        unit = usual / 415
        state = UInt64(seed) &* 0x9E3779B97F4A7C15 &+ 77
        shot = Shot(.border, at: grid / 2, span: usual)
        center = grid / 2; span = usual
        shot = choose(opening: true) ?? young()
        shot.hold = 13 + 5 * chance()
        shot.born = n; landed = n
        center = shot.center; span = shot.span
    }

    private func chance() -> Double {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / 9007199254740992
    }
    /// The image of a place in the wrapping world nearest to another.
    private func near(_ p: Point, _ to: Point) -> Point { let d = p - to; return to + d - grid * (d / grid).rounded(.toNearestOrAwayFromZero) }
    private func frame(_ span: Double) -> Point { Point(span, span * aspect) }

    // MARK: moving

    /// Between two framings the scale changes evenly and one point of the world keeps its place in the picture throughout.
    private static func between(_ a: (Point, Double), _ b: (Point, Double), _ e: Double) -> (Point, Double) {
        let r = log(b.1 / a.1)
        let k = abs(r) < 1e-4 ? 1 - e : (exp(r * e) - exp(r)) / (1 - exp(r))
        return (b.0 + (a.0 - b.0) * k, a.1 * exp(r * e))
    }
    /// How far the fastest corner travels from one framing to the next, in picture widths.
    static func motion(_ a: (Point, Double), _ b: (Point, Double), _ aspect: Double) -> Double {
        let zoom = b.1 / a.1 - 1, pan = (b.0 - a.0) / a.1
        return simd_length(abs(pan) + abs(zoom) * Point(0.5, 0.5 * aspect))
    }
    /// The seconds a move needs for no corner of the picture to pass `fastest`.
    private func length(_ a: (Point, Double), _ b: (Point, Double)) -> Double {
        var worst = 0.0, p = a
        for i in 1...40 {
            let q = Operator.between(a, b, ease(Double(i) / 40))
            worst = max(worst, Operator.motion(p, q, aspect) * 40)
            p = q
        }
        return worst / Operator.fastest
    }

    /// One sixtieth of a second.
    package func step(_ n: Int) {
        func follow(_ s: inout Shot) -> (Point, Double) {
            // The goal may only walk, and four lags in a row turn its corners into curves.
            let walk = 0.016 * s.span / 60, d = s.goal - s.chain[0], l = simd_length(d)
            s.chain[0] += l > walk ? d / l * walk : d
            for i in 1..<4 { s.chain[i] += (s.chain[i - 1] - s.chain[i]) / (1.5 * 60) }
            return (s.center, s.span * exp(s.creep * Double(n - s.born) / 60))
        }
        let a = follow(&shot)
        (center, span) = a
        if var to = next {
            let u = Double(n - moveStart) / 60 / moveLength, b = follow(&to)
            (center, span) = Operator.between(a, b, ease(u))
            if u >= 1 { shot = to; next = nil; landed = n } else { next = to }
        } else {
            let held = Double(n - landed) / 60
            if held > shot.hold || (held > (shot.empty ? 2 : 7) && shot.dull >= 4) { move(n) }
        }
    }

    private func move(_ n: Int) {
        // Nothing better in reach: stay a little, unless there is no reason to.
        let close = span * Operator.stretch < 0.8 * grid.x, stay = shot.kind == .world || (sinceWorld < 3 && shot.dull < 4)
        guard var to = choose(opening: false) ?? (stay ? nil : close ? around() : world()) else { shot.hold += 4; return }
        to.born = n
        moveLength = min(max(length((center, span), (to.center, to.span)), 7), Operator.longest)
        past.append((shot.kind, shot.at))
        if past.count > 4 { past.removeFirst() }
        if to.kind == .world { sinceWorld = 0; patience = 4 + Int(chance() * 3) } else { sinceWorld += 1 }
        next = to; moveStart = n
        onShot?(n, to, moveLength)
    }

    // MARK: following

    /// A new look at the world.
    package func see(_ l: Survey) {
        look = l
        track(&shot)
        if next != nil { track(&next!) }
    }

    private func track(_ s: inout Shot) {
        let cover = look.cover(s.center, frame(s.span))
        s.empty = cover < 0.055
        var dull = s.empty || cover > (s.kind == .world ? 1 : 0.5)
        defer { s.dull = dull ? s.dull + 1 : 0 }
        guard !s.blocks.isEmpty else { return }
        // Whatever stands where it stood. If that is two bodies now, the one with more in it.
        var overlap: [Int: Double] = [:]
        for i in s.blocks where look.label[i] >= 0 { overlap[Int(look.label[i]), default: 0] += 1 }
        func worth(_ l: Int) -> Double { let b = look.bodies[l]; return 1 + 0.4 * Double(min(b.nuclei, 4)) + 2 * b.stir }
        var found = overlap.max { ($0.value * worth($0.key), $0.key) < ($1.value * worth($1.key), $1.key) }?.key
        s.size += 0.2 * (Double(overlap[found ?? -1] ?? 0) * 16 - s.size)
        if found == nil || s.size < 0.3 * s.area {
            // Gone, or wasted away: whatever is worth watching close by.
            let close = look.bodies.indices.filter { look.bodies[$0].area >= 60 }.map { ($0, simd_distance(near(look.bodies[$0].at, s.at), s.at)) }
            found = close.filter { $0.1 < 0.22 * s.span }.max { look.bodies[$0.0].area / (20 + $0.1) < look.bodies[$1.0].area / (20 + $1.1) }?.0
            if let f = found { s.at = near(look.bodies[f].at, s.at); s.reach = look.bodies[f].long; s.size = look.bodies[f].area }
            dull = dull || s.size < 0.3 * s.area
        }
        guard let l = found else { dull = true; return }
        // Only what lies within its own reach counts, so touching a neighbour does not throw the aim across to it.
        let side = Double(Survey.block), r = max(1.5 * s.reach, 12), k = Int(r / side) + 1
        var m = 0.0, sum = Point(), spread = 0.0, blocks: [Int] = []
        for y in -k...k { for x in -k...k {
            let d = Point(Double(x), Double(y)) * side, i = look.index(s.at + d)
            if Int(look.label[i]) != l || simd_length(d) > r { continue }
            let w = Double(look.blocks[i].matter)
            m += w; sum += w * d; spread += w * simd_length_squared(d)
            blocks.append(i)
        } }
        guard m > 0 else { dull = true; return }
        let shift = sum / m, size = (2 * max(spread / m - simd_length_squared(shift), 0)).squareRoot()
        s.at += shift
        s.reach += 0.15 * (min(size, 1.3 * s.reach) - s.reach)
        s.blocks = blocks
        s.goal = s.at - s.offset * s.span
    }

    // MARK: choosing

    private func choose(opening: Bool) -> Shot? {
        let due = !opening && sinceWorld >= patience
        if due, span * Operator.stretch >= 0.8 * grid.x { return world() }
        var found: [(Shot, Double)] = []
        func add(_ kind: Kind, _ b: Survey.Body, _ span: Double, _ score: Double) {
            let lasts = opening ? 1 : 0.5 + 0.5 * ramp(b.age, 2, 9)
            if score > 0.05 { found.append((Shot(kind, at: near(b.at, center), span: unit * (opening ? min(max(span, 260), 340) : span), body: b), score * lasts)) }
        }
        for b in look.bodies where b.area >= 100 * unit * unit && b.long < 95 * unit {
            let R = b.long, area = b.area / (unit * unit), big = ramp(area, 300, 2200), lively = ramp(b.stir, 0.25, 0.6)
            let ring = look.ring(b.at, 1.3 * R + 8 * unit, 1.3 * R + 44 * unit), clear = 1 - ramp(ring, 0.02, 0.16), apart = 1 - 0.6 * ramp(ring, 0.15, 0.45)
            // Where bodies are large for their slide, a little more of what is round them.
            func fit(_ k: Double, _ a: Double, _ z: Double) -> Double { min(max(k * R / unit.squareRoot(), a), z) }
            add(.giant, b, fit(4.6, 120, 330), apart * big * (0.35 + 0.65 * ramp(Double(b.nuclei), 1, 4)) * (0.6 + 0.4 * lively))
            add(.pulse, b, fit(4.6, 110, 260), 1.1 * apart * ramp(area, 150, 1200) * lively)
            if b.nuclei >= 2, area > 200, area < 2000 { add(.dividing, b, fit(6, 110, 170), 1.1 * apart * (0.6 + 0.4 * clear) * ramp(b.long / b.short, 1.3, 2.1) * (0.6 + 0.4 * lively)) }
            add(.lone, b, fit(6.5, 120, 180), 0.6 * clear * ramp(area, 200, 700) * (0.5 + 0.5 * lively))
            if area > 300 {
                let prey = look.bodies.filter { o in
                    o.area < 0.3 * b.area && simd_dot(o.hue, b.hue) < 0.6 && simd_distance(near(o.at, b.at), b.at) < 2.5 * R + 60 * unit
                }.count
                add(.hunter, b, fit(5.5, 150, 280), 0.75 * apart * ramp(Double(prey), 5, 22) * ramp(area, 300, 1200) * (0.6 + 0.4 * lively))
            }
        }
        // Places rather than bodies.
        for y in stride(from: 24.0, to: grid.y, by: 48) { for x in stride(from: 24.0, to: grid.x, by: 48) {
            let c = near(Point(x, y), center), span = unit * (190 + 80 * chance())
            var side = [Point](repeating: Point(), count: 4), n = [Double](repeating: 0, count: 4), food = 0.0, crowd = Set<Int32>()
            look.scan(c, frame(span)) { q, i in
                food += Double(look.blocks[i].food)
                let l = look.label[i]
                if l < 0 { return }
                for k in [q.x < 0 ? 0 : 1, q.y < 0 ? 2 : 3] { side[k] += look.bodies[Int(l)].hue; n[k] += 1 }
                if look.bodies[Int(l)].area < 260 * unit * unit { crowd.insert(l) }
            }
            // Two families: the halves of the picture each of one colour, and far apart on the wheel.
            func split(_ a: Int, _ b: Int) -> Double {
                if min(n[a], n[b]) < 10 { return 0 }
                let u = side[a] / n[a], v = side[b] / n[b], lu = simd_length(u), lv = simd_length(v)
                return ramp(min(lu, lv), 0.45, 0.85) * ramp(-simd_dot(u, v) / max(lu * lv, 1e-6), -0.4, 0.6)
            }
            let border = 0.5 * max(split(0, 1), split(2, 3))
            if border > 0.1 { found.append((Shot(.border, at: c, span: span), border)) }
            let fed = 0.35 * ramp(food / 260 / max(look.food, 1), 1.0, 1.7) * ramp(Double(crowd.count), 8, 24)
            if fed > 0.1 { found.append((Shot(.crowd, at: c, span: span), fed)) }
        } }
        func fresh(_ s: Shot) -> Double {
            var f = 0.8 + 0.4 * chance()
            for (i, p) in (past + [(shot.kind, shot.at)]).reversed().enumerated() {
                if p.0 == s.kind { f *= [0.3, 0.55, 0.75, 0.9, 1][min(i, 4)] }
                if simd_distance(near(p.1, s.at), s.at) < 60 * unit { f *= 0.35 }
            }
            // A move that hardly changes the scale is worth less than one that does, and close work is the heart of it.
            return opening ? f : f * (0.5 + 0.5 * ramp(abs(log(s.span / span)), 0.1, 0.6)) * (s.span < 200 * unit ? 1.6 : 1)
        }
        let ranked = found.map { ($0.0, $0.1 * fresh($0.0)) }.sorted { $0.1 > $1.1 }
        var best: (Shot, Double)?
        // The whole world is worth more than a poor shot, but not twice in a row.
        let least = sinceWorld < 3 ? 0.01 : 0.05
        for (s, value) in ranked.filter({ !due || $0.0.span * Operator.stretch > 0.86 * grid.x }).prefix(90) where value > (best?.1 ?? least) {
            var t = s
            // From the whole world, as close as one move can come: closer to what is near the middle.
            if shot.kind == .world {
                t.span = max(t.span, span / Operator.stretch)
                while length((center, span), (t.at, t.span)) > 0.9 * Operator.longest, t.span < 0.42 * grid.x { t.span *= 1.08 }
            }
            let v = value * s.span / t.span
            guard let (o, q) = compose(t) else { continue }
            t.offset = o
            t.settle()
            if !opening, length((center, span), (t.center, t.span)) > Operator.longest { continue }
            if v * q > (best?.1 ?? least) { best = (t, v * q) }
        }
        guard var s = best?.0 else { return nil }
        let (a, b): (Double, Double)
        switch s.kind {
        case .giant, .hunter: (a, b) = (22, 42)
        case .pulse: (a, b) = (18, 34)
        case .dividing, .lone, .border, .crowd, .around, .world: (a, b) = (15, 26)
        }
        s.hold = a + (b - a) * chance()
        s.creep = s.span > 270 * unit && chance() < 0.4 ? 0.002 : -0.0025
        if s.area > 0 { s.blocks = [look.index(s.at)] + look.label.indices.filter { simd_distance(near(place($0), s.at), s.at) < s.reach && look.label[$0] >= 0 } }
        return s
    }
    private func place(_ i: Int) -> Point { (Point(Double(i % look.w), Double(i / look.w)) + 0.5) * Double(Survey.block) }

    /// Where in the picture the subject sits best, and how good a picture that is: some life, some black, and the open side
    /// of the picture towards whatever else there is.
    private func compose(_ s: Shot, least: Double = 0.08) -> (Point, Double)? {
        let f = frame(s.span), lift = min(0.09, max(0.3 - s.reach / s.span, 0))
        var best: (Point, Double)?
        for oy in [0, -lift, lift] { for ox in [0, -0.13, 0.13] {
            let o = Point(ox, oy)
            var n = 0.0, rest = Point(), edge = 0.0
            look.scan(s.at - o * s.span, f) { q, i in
                if look.label[i] < 0 { return }
                n += 1
                if abs(q.x) > 0.4 || abs(q.y) > 0.38 { edge += 1 }
                rest += q - o
            }
            let cover = n / 260
            let q = ramp(cover, least, 2 * least) * (1 - ramp(cover, 0.26, 0.46)) * (1 - 0.5 * ramp(edge / 105, 0.25, 0.6))
            let lead = n > 0 ? -simd_dot(rest / n, o) * 6 : 0
            let v = q * (1 + min(max(lead, -0.2), 0.25) + (ox == 0 && oy == 0 ? 0 : 0.03))
            if v > (best?.1 ?? 0) { best = (o, v) }
        } }
        return best
    }

    /// The best middling view of a world too young to have subjects.
    private func young() -> Shot {
        var best = (shot, 0.0)
        for y in stride(from: 0.0, to: grid.y, by: 48) { for x in stride(from: 0.0, to: grid.x, by: 48) {
            var s = Shot(.border, at: Point(x, y), span: unit * 290)
            guard let (o, q) = compose(s, least: 0.02), q > best.1 else { continue }
            s.offset = o
            s.settle()
            best = (s, q)
        } }
        return best.0
    }
    /// Back a little, to see where the last subject lives.
    private func around() -> Shot {
        var s = Shot(.around, at: center, span: unit * (240 + 50 * chance()), hold: 9 + 5 * chance())
        s.creep = 0.002
        if let (o, _) = compose(s) { s.offset = o; s.settle() }
        return s
    }
    /// Straight back from where we are, until all of it is in view, or as much as one move can reach.
    private func world() -> Shot {
        var s = Shot(.world, at: center, span: grid.x * (0.9 + 0.07 * chance()), hold: 20 + 12 * chance())
        while length((center, span), (s.center, s.span)) > Operator.longest { s.span *= 0.97 }
        s.creep = -0.002
        return s
    }
}
