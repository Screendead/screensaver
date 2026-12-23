import Metal
import simd

typealias Point = SIMD2<Double>

private func ramp(_ x: Double, _ a: Double, _ b: Double) -> Double { min(max((x - a) / (b - a), 0), 1) }
/// Starts and ends with no speed and no acceleration.
private func ease(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * x * (x * (x * 6 - 15) + 10) }

/// One look at the whole world: blocks of 4x4 grid cells (see Survey.metal), and the bodies in them.
struct Sight {
    static let block = 4
    struct Block { var matter: UInt8, dense: UInt8, firing: UInt8, food: UInt8, hx: UInt8, hy: UInt8, spare: UInt16 }
    struct Body {
        var at = Point(), area = 0.0            // grid cells
        var long = 0.0, short = 0.0             // half-axes of the ellipse with the same spread
        var nuclei = 0, hue = Point()
        var stir = 0.0                          // how much it flashes and changes shape, over the last few seconds
        var age = 0.0                           // seconds its places have held matter, at most 20
        var first = 0
    }
    let w: Int, h: Int, blocks: [Block]
    /// Each block's body, as an index into `bodies`, or -1.
    let label: [Int32]
    private(set) var bodies: [Body] = [], food = 0.0
    private var stir: [Float], age: [Float]

    init(_ blocks: [Block], _ w: Int, _ h: Int, before: Sight?) {
        self.w = w; self.h = h; self.blocks = blocks
        label = Sight.label(w, h) { blocks[$0].matter > 45 }
        let hearts = Sight.label(w, h) { blocks[$0].dense > 51 }
        stir = before?.stir ?? [Float](repeating: 0, count: w * h)
        age = before?.age ?? stir
        if let old = before?.blocks {
            for i in 0..<(w * h) {
                let a = Float(old[i].matter), b = Float(blocks[i].matter)
                stir[i] += 0.15 * (abs(b - a) + abs(b * Float(blocks[i].firing) - a * Float(old[i].firing)) / 255 - stir[i])
                age[i] = label[i] < 0 ? 0 : min(age[i] + 0.5, 20)
            }
        }
        var sum: [(n: Double, m: Double, p: Point, xx: Double, xy: Double, yy: Double, stir: Double, age: Double, hue: Point)] = []
        var seen = Set<Int64>()
        for y in 0..<h { for x in 0..<w {
            let i = y * w + x, b = blocks[i]
            food += Double(b.food)
            let l = Int(label[i])
            if l < 0 { continue }
            if l == bodies.count { bodies.append(Body(first: i)); sum.append((0, 0, Point(), 0, 0, 0, 0, 0, Point())) }
            let o = bodies[l].first, m = Double(b.matter)
            let dx = Double(Sight.nearest(x - o % w, w)), dy = Double(Sight.nearest(y - o / w, h))
            sum[l].n += 1; sum[l].m += m
            sum[l].p += m * Point(dx, dy)
            sum[l].xx += m * dx * dx; sum[l].xy += m * dx * dy; sum[l].yy += m * dy * dy
            sum[l].stir += Double(stir[i]); sum[l].age += Double(age[i])
            sum[l].hue += m * (Point(Double(b.hx), Double(b.hy)) / 127.5 - 1)
            if hearts[i] >= 0, seen.insert(Int64(l) << 32 | Int64(hearts[i])).inserted { bodies[l].nuclei += 1 }
        } }
        food /= Double(w * h)
        let side = Double(Sight.block)
        for l in bodies.indices {
            let s = sum[l], c = s.p / s.m, o = bodies[l].first
            let xx = s.xx / s.m - c.x * c.x + 1.0 / 12, yy = s.yy / s.m - c.y * c.y + 1.0 / 12, xy = s.xy / s.m - c.x * c.y
            let mid = (xx + yy) / 2, off = ((xx - yy) * (xx - yy) / 4 + xy * xy).squareRoot()
            bodies[l].at = (Point(Double(o % w), Double(o / w)) + c + 0.5) * side
            bodies[l].area = s.n * side * side
            bodies[l].long = 2 * side * (mid + off).squareRoot()
            bodies[l].short = 2 * side * max(mid - off, 1.0 / 12).squareRoot()
            bodies[l].stir = s.stir / s.m
            bodies[l].age = s.age / s.n
            bodies[l].hue = s.hue / s.m
        }
    }

    static func nearest(_ d: Int, _ n: Int) -> Int { let r = ((d % n) + n) % n; return r > n / 2 ? r - n : r }

    /// Connected places, joined across the wrap and numbered in reading order.
    private static func label(_ w: Int, _ h: Int, _ on: (Int) -> Bool) -> [Int32] {
        var parent = (0..<Int32(w * h)).map { on(Int($0)) ? $0 : -1 }
        func root(_ i: Int32) -> Int32 {
            var i = i
            while parent[Int(i)] != i { parent[Int(i)] = parent[Int(parent[Int(i)])]; i = parent[Int(i)] }
            return i
        }
        for y in 0..<h { for x in 0..<w where parent[y * w + x] >= 0 {
            for j in [y * w + (x + 1) % w, (y + 1) % h * w + x] where parent[j] >= 0 {
                let a = root(Int32(y * w + x)), b = root(Int32(j))
                if a != b { parent[Int(max(a, b))] = min(a, b) }
            }
        } }
        var names = [Int32](repeating: -1, count: w * h), n: Int32 = 0
        return (0..<(w * h)).map { i in
            if parent[i] < 0 { return -1 }
            let r = Int(root(Int32(i)))
            if names[r] < 0 { names[r] = n; n += 1 }
            return names[r]
        }
    }

    func index(_ p: Point) -> Int {
        let x = Int((p.x / Double(Sight.block)).rounded(.down)) % w, y = Int((p.y / Double(Sight.block)).rounded(.down)) % h
        return (y < 0 ? y + h : y) * w + (x < 0 ? x + w : x)
    }
    /// A framing sampled on a 20x13 lattice: `f` gets the place in the picture (-0.5...0.5) and the block there.
    func scan(_ c: Point, _ span: Point, _ f: (Point, Int) -> Void) {
        for j in 0..<13 { for i in 0..<20 {
            let q = Point((Double(i) + 0.5) / 20 - 0.5, (Double(j) + 0.5) / 13 - 0.5)
            f(q, index(c + q * span))
        } }
    }
    func cover(_ c: Point, _ span: Point) -> Double {
        var n = 0.0
        scan(c, span) { _, i in if label[i] >= 0 { n += 1 } }
        return n / 260
    }
    /// How much of the ring from `a` to `b` round a place is matter.
    func ring(_ c: Point, _ a: Double, _ b: Double) -> Double {
        var n = 0.0
        for r in 0..<4 { for k in 0..<20 {
            let t = Double(k) * 0.314159, d = a + (b - a) * Double(r) / 3
            if label[index(c + d * Point(cos(t), sin(t)))] >= 0 { n += 1 }
        } }
        return n / 80
    }
}

/// Someone patient at the microscope: finds a story, moves in, follows it, and now and then pulls back to the whole world.
/// Knows nothing of the GPU, and lives in ticks of a sixtieth of a second, so a clip at any speed shows the path the screen shows.
final class Operator {
    enum Kind: String { case giant, pulse, dividing, hunter, border, crowd, lone, around, world }

    struct Shot {
        var kind: Kind, span: Double, offset = Point(), hold: Double
        var at: Point                           // the subject, unwrapped
        var area = 0.0, size = 0.0, reach = 0.0 // its size when chosen, and its size and half-length lately
        var blocks: [Int] = []                  // where it was at the last look
        var creep = 0.0, born = 0               // the slow push in or out, as a power of e a second
        var goal = Point(), chain = [Point](repeating: Point(), count: 4)
        var dull = 0, empty = false             // looks in a row with nothing to stay for; nearly all water

        init(_ kind: Kind, at: Point, span: Double, hold: Double = 0, body: Sight.Body? = nil) {
            self.kind = kind; self.span = span; self.hold = hold; self.at = at
            reach = body?.long ?? 0; area = body?.area ?? 0; size = area
            settle()
        }
        mutating func settle() { goal = at - offset * span; chain = chain.map { _ in goal } }
        var center: Point { chain[3] }
    }

    /// Below this span the whole world is two moves away: one to a middling view first.
    static let close = 200.0
    /// The fastest any corner of the picture may move, in picture widths a second, and the longest a move may take.
    static let fastest = 0.125, longest = 14.0

    let grid: Point, aspect: Double
    private(set) var shot: Shot, look: Sight
    private(set) var center = Point(), span = 0.0
    private var next: Shot?, moveStart = 0, moveLength = 0.0, landed = 0
    private var state: UInt64, past: [(Kind, Point)] = [], sinceWorld = 0, patience = 5
    var onShot: ((Int, Shot, Double) -> Void)?

    init(seed: UInt32, grid: Point, aspect: Double, look: Sight, at n: Int) {
        self.grid = grid; self.aspect = aspect; self.look = look
        state = UInt64(seed) &* 0x9E3779B97F4A7C15 &+ 77
        shot = Shot(.border, at: grid / 2, span: 415)
        center = grid / 2; span = 415
        shot = choose(opening: true) ?? shot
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
    func step(_ n: Int) {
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
        let close = span < Operator.close, stay = shot.kind == .world || (sinceWorld < 3 && shot.dull < 4)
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
    func see(_ l: Sight) {
        look = l
        track(&shot)
        if next != nil { track(&next!) }
    }

    private func track(_ s: inout Shot) {
        let cover = look.cover(s.center, frame(s.span))
        s.empty = cover < 0.035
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
        let side = Double(Sight.block), r = max(1.5 * s.reach, 12), k = Int(r / side) + 1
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
        if due && span > Operator.close { return world() }
        var found: [(Shot, Double)] = []
        func add(_ kind: Kind, _ b: Sight.Body, _ span: Double, _ score: Double) {
            let lasts = opening ? 1 : 0.5 + 0.5 * ramp(b.age, 2, 9)
            if score > 0.05 { found.append((Shot(kind, at: near(b.at, center), span: opening ? min(max(span, 260), 340) : span, body: b), score * lasts)) }
        }
        for b in look.bodies where b.area >= 100 && b.long < 95 {
            let R = b.long, big = ramp(b.area, 300, 2200), lively = ramp(b.stir, 0.25, 0.6)
            let ring = look.ring(b.at, 1.3 * R + 8, 1.3 * R + 44), clear = 1 - ramp(ring, 0.02, 0.16), apart = 1 - 0.6 * ramp(ring, 0.15, 0.45)
            func fit(_ k: Double, _ a: Double, _ z: Double) -> Double { min(max(k * R, a), z) }
            add(.giant, b, fit(4.6, 120, 330), apart * big * (0.35 + 0.65 * ramp(Double(b.nuclei), 1, 4)) * (0.6 + 0.4 * lively))
            add(.pulse, b, fit(4.6, 110, 260), 1.1 * apart * ramp(b.area, 150, 1200) * lively)
            if b.nuclei >= 2, b.area > 200, b.area < 2000 { add(.dividing, b, fit(6, 110, 170), 1.1 * clear * ramp(b.long / b.short, 1.3, 2.1) * (0.6 + 0.4 * lively)) }
            add(.lone, b, fit(6.5, 120, 180), 0.6 * clear * ramp(b.area, 90, 400) * (0.5 + 0.5 * lively))
            if b.area > 300 {
                let prey = look.bodies.filter { o in
                    o.area < 0.3 * b.area && simd_dot(o.hue, b.hue) < 0.6 && simd_distance(near(o.at, b.at), b.at) < 2.5 * R + 60
                }.count
                add(.hunter, b, fit(5.5, 150, 280), 0.75 * apart * ramp(Double(prey), 5, 22) * ramp(b.area, 300, 1200) * (0.6 + 0.4 * lively))
            }
        }
        // Places rather than bodies.
        for y in stride(from: 24.0, to: grid.y, by: 48) { for x in stride(from: 24.0, to: grid.x, by: 48) {
            let c = near(Point(x, y), center), span = 190 + 80 * chance()
            var side = [Point](repeating: Point(), count: 4), n = [Double](repeating: 0, count: 4), food = 0.0, crowd = Set<Int32>()
            look.scan(c, frame(span)) { q, i in
                food += Double(look.blocks[i].food)
                let l = look.label[i]
                if l < 0 { return }
                for k in [q.x < 0 ? 0 : 1, q.y < 0 ? 2 : 3] { side[k] += look.bodies[Int(l)].hue; n[k] += 1 }
                if look.bodies[Int(l)].area < 260 { crowd.insert(l) }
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
                if simd_distance(near(p.1, s.at), s.at) < 60 { f *= 0.35 }
            }
            // A move that hardly changes the scale is worth less than one that does, and close work is the heart of it.
            return opening ? f : f * (0.5 + 0.5 * ramp(abs(log(s.span / span)), 0.1, 0.6)) * (s.span < Operator.close ? 1.6 : 1)
        }
        let ranked = found.map { ($0.0, $0.1 * fresh($0.0)) }.sorted { $0.1 > $1.1 }
        var best: (Shot, Double)?
        for (s, value) in ranked.filter({ !due || $0.0.span > 215 }).prefix(90) where value > (best?.1 ?? 0.05) {
            var t = s
            // As close as one move from the whole world can come.
            if shot.kind == .world { t.span = max(t.span, 240) }
            let v = value * s.span / t.span
            guard let (o, q) = compose(t) else { continue }
            t.offset = o
            t.settle()
            if !opening, length((center, span), (t.center, t.span)) > Operator.longest { continue }
            if v * q > (best?.1 ?? 0.05) { best = (t, v * q) }
        }
        guard var s = best?.0 else { return nil }
        let (a, b): (Double, Double)
        switch s.kind {
        case .giant, .hunter: (a, b) = (22, 42)
        case .pulse: (a, b) = (18, 34)
        case .dividing, .lone, .border, .crowd, .around, .world: (a, b) = (15, 26)
        }
        s.hold = a + (b - a) * chance()
        s.creep = s.span > 300 && chance() < 0.4 ? 0.002 : -0.0025
        if s.area > 0 { s.blocks = [look.index(s.at)] + look.label.indices.filter { simd_distance(near(place($0), s.at), s.at) < s.reach && look.label[$0] >= 0 } }
        return s
    }
    private func place(_ i: Int) -> Point { (Point(Double(i % look.w), Double(i / look.w)) + 0.5) * Double(Sight.block) }

    /// Where in the picture the subject sits best, and how good a picture that is: some life, some black, and the open side
    /// of the picture towards whatever else there is.
    private func compose(_ s: Shot) -> (Point, Double)? {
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
            let q = ramp(cover, 0.04, 0.11) * (1 - ramp(cover, 0.26, 0.46)) * (1 - 0.5 * ramp(edge / 105, 0.25, 0.6))
            let lead = n > 0 ? -simd_dot(rest / n, o) * 6 : 0
            let v = q * (1 + min(max(lead, -0.2), 0.25) + (ox == 0 && oy == 0 ? 0 : 0.03))
            if v > (best?.1 ?? 0) { best = (o, v) }
        } }
        return best
    }

    /// Back a little, to see where the last subject lives.
    private func around() -> Shot {
        var s = Shot(.around, at: center, span: 240 + 50 * chance(), hold: 9 + 5 * chance())
        s.creep = 0.002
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

/// Keeps an operator in touch with a culture on the GPU without ever making a frame wait.
final class Survey {
    // A look every half second, taken in a third of a second later: long after the GPU has finished it.
    static let every = 30, lag = 20
    let c: Context, start: Int, aspect: Double, patient: Bool
    let w: Int, h: Int, map: MTLBuffer
    private(set) var hand: Operator?
    private var pending: MTLCommandBuffer?
    var onStep: ((Int, Operator) -> Void)?, onShot: ((Int, Operator.Shot, Double) -> Void)?

    /// Offline (`patient`) a look that is late is waited for, so a seed always gives the same path; live it is skipped.
    init(_ c: Context, start: Int, aspect: Double, patient: Bool) {
        self.c = c; self.start = start; self.aspect = aspect; self.patient = patient
        w = c.grid.x / Sight.block; h = c.grid.y / Sight.block
        map = c.buffer(w * h * 8, shared: true)
    }

    private func ask(_ cb: MTLCommandBuffer, _ culture: Culture) {
        culture.expose(cb)
        cb.run(c.pipeline("survey"), w, h, textures: [culture.body, culture.pigment], buffers: [map])
    }
    private func look() -> Sight {
        let n = w * h
        return Sight(Array(UnsafeBufferPointer(start: map.contents().bindMemory(to: Sight.Block.self, capacity: n), count: n)), w, h, before: hand?.look)
    }

    /// Before the culture's tick `n`.
    func tick(_ cb: MTLCommandBuffer, _ culture: Culture, _ n: Int) {
        if n < start { return }
        if let hand {
            if (n - start) % Survey.every == Survey.lag, let p = pending {
                if patient { p.waitUntilCompleted() }
                if p.status == .completed { hand.see(look()) }
                pending = nil
            }
        } else {
            c.now { ask($0, culture) }
            hand = Operator(seed: c.seed, grid: Point(Double(c.grid.x), Double(c.grid.y)), aspect: aspect, look: look(), at: n)
            hand!.onShot = onShot
            onShot?(n, hand!.shot, 0)
        }
        if (n - start) % Survey.every == 0 { ask(cb, culture); pending = cb }
        hand!.step(n)
        onStep?(n, hand!)
    }
}
