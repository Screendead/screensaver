import Foundation
import simd

/// How a sheet of glass breaks and heals. It is `height` high, whatever the picture's size. A crack is a smooth curve, held as a chain of short
/// pieces. It runs from the border, an older crack or a blow, turns to meet whatever it comes near square on, and stops there, as stress cannot
/// cross a gap. Few run far and most hardly at all. Melt runs in along the oldest, and what has set is whole again.
package struct Cracks {
    package static let height = 1117.0
    /// Ticks a second.
    package static let rate = 120
    /// The most pieces there can be; the first is none.
    package static let most = 16384
    /// How long a crack goes on splitting light while the melt closes it, and how long a piece still glows once it is full.
    package static let closing = 0.5, cooling = 5.3
    private static let never = 1e9
    /// The squares that standing pieces are looked up by, and the longest a piece can be.
    private static let square = 16.0, longest = 8.0

    /// The numbers in pairs are those at `a` and at `b`, and go on from one piece of a crack to the next without a step.
    package struct Piece {
        package var a = SIMD2<Float>(), b = SIMD2<Float>()
        package var born = 0.0
        /// When the melt reaches either end.
        package var full = SIMD2(Cracks.never, Cracks.never)
        /// Which way the crack runs; how far its face leans sideways on its way through the plate; and how wide it stands open.
        package var heading = SIMD2<Float>(), lean = SIMD2<Float>(), open = SIMD2<Float>()
        /// Between its faces, in nanometres; the angle between them; and the spacing of the rib marks on them in thousandths of a millimetre, or none.
        package var gap: Float = 0, wedge: Float = 0, pitch: Float = 0
        /// How far along the cracks it is from where the first of them began; and how hard it was struck.
        package var along: Float = 0, force: Float = 0
        /// `lean` and `open` as they are away from a tip, which pinches both.
        fileprivate var slant = SIMD2<Float>(), wide = SIMD2<Float>()
        /// All that melts together; the crack it is a piece of, and the piece before it; the blow it came from, or 0.
        package var tree: Int32 = 0, arm: Int32 = 0
        var back: Int32 = 0, kin: Int32 = 0
        fileprivate var next: Int32 = 0, before: Int32 = 0
        package var live = false
        /// Still in the way of others.
        var stands = false
        var length: Double { Double(simd_distance(a, b)) }
        package var melting: Bool { full.x < Cracks.never }
    }
    private struct Tree { var born = 0.0, far = 0.0, melted = Cracks.never, done = 0.0, pour = 0.0, phase = 0.0, wedge = 0.0, pitch = 0.0, tips: Int32 = 0, pieces: Int32 = 0, live = false }

    /// What a crack is, as it runs.
    private enum Kind { static let radial: UInt8 = 0, runner: UInt8 = 1, chord: UInt8 = 2, chip: UInt8 = 3, craze: UInt8 = 4, crush: UInt8 = 5 }
    private struct Tip {
        var at: SIMD2<Double>, way: Double
        /// How far it has come, and how far from where its tree began; how far it still goes, and how fast.
        var s = 0.0, along: Double, left: Double, speed: Double, run = 0.0, force: Double
        /// Slow curves of four lengths, one on another.
        var lengths = SIMD4<Double>(repeating: 1), swings = SIMD4<Double>(), phases = SIMD4<Double>()
        /// A turn it is taking at once, and one that it takes over `over` units; and the curve it keeps to.
        var turn = 0.0, bend = 0.0, over = 90.0, curve = 0.0
        /// Where it next forks, how many times its arms still can, and where it next kinks.
        var fork = Cracks.never, forks: Int32 = 0, kink = Cracks.never
        /// Its face: how far it leans, over what lengths, and what is left of the lean it set out with.
        var leans = 0.0, tilts = SIMD4<Double>(100, 0, 35, 0), rest = 0.0, bold = false
        /// How wide it opens where it began, and far from there, and how soon it narrows.
        var wide = SIMD2(1.0, 1.0), narrows = 100.0
        /// How near a crack it feels, and one it does not: the one it left.
        var feels = 45.0, from: Int32 = 0, drawn = 0.0
        /// It creeps until then, if it does; and how fast.
        var rests = 0.0, creep = 0.0, restless = false
        /// It stays within so far of there, if it is tied.
        var hub = SIMD2<Double>(), leash = 0.0
        var tree: Int32, arm: Int32, last: Int32 = 0, kin: Int32 = 0, kind: UInt8

        func wander(_ s: Double) -> Double { (swings * simd.sin(s / lengths + phases)).sum() }
        func slant(_ s: Double) -> Double {
            let g = 0.75 * Foundation.sin(s / tilts.x + tilts.y) + 0.5 * Foundation.sin(s / tilts.z + tilts.w)
            return leans * g * (bold ? 1 : abs(g)) * (kind == Kind.radial ? 1 - exp(-s / 70) : 1) + rest * exp(-s / 35)
        }
        func opens(_ s: Double) -> Double { wide.y + (wide.x - wide.y) * exp(-s / narrows) }
    }
    /// What is still to come of a blow, or of a patch of crazing.
    private struct Due { var time: Double, at: SIMD2<Double>, r: Double, side = 1.0, arm: Int32 = 0, tree: Int32 = 0, kin: Int32 = 0, kind: UInt8 }

    package let width: Double
    /// Ticks since the beginning.
    package private(set) var n = 0
    package private(set) var pieces = [Piece](repeating: Piece(), count: Cracks.most)
    private var trees = [Tree](repeating: Tree(), count: 1024), tips: [Tip] = [], dues: [Due] = []
    /// The first standing piece in each square, by its middle.
    private var squares: [Int32], across: Int, down: Int
    private var dice: Dice, from = 1, arms: Int32 = 0, kin: Int32 = 0
    /// How much crack there is that no melt has been sent into.
    private var open = 0.0
    private var small = 0.5, big = 2.0, aim: SIMD2<Double>?
    /// Where the last few blows fell, and when (z).
    package private(set) var blows: [SIMD3<Double>] = []
    /// The sheet against one as wide as a laptop's.
    private let breadth: Double

    /// `aspect`: the width over the height of the widest picture taken of it.
    package init(seed: UInt32, aspect: Double) {
        width = (Cracks.height * aspect).rounded()
        across = Int(width / Cracks.square) + 1
        down = Int(Cracks.height / Cracks.square) + 1
        squares = [Int32](repeating: 0, count: across * down)
        dice = Dice(seed, 7919)
        breadth = width / 1728
    }

    package var time: Double { Double(n) / Double(Cracks.rate) }

    // MARK: Chance

    private mutating func span(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(dice.uniform()) }
    private mutating func chance(_ p: Double) -> Bool { Double(dice.uniform()) < p }
    private mutating func side() -> Double { chance(0.5) ? 1 : -1 }
    /// Many short ones and a few very long: a power law, as the sizes of all that breaks.
    private mutating func law(_ least: Double, _ steep: Double, _ most: Double) -> Double { min(least * pow(max(Double(dice.uniform()), 1e-6), -1 / steep), most) }

    // MARK: What stands where

    private func square(_ p: SIMD2<Double>) -> Int {
        let i = min(max(Int(p.x / Cracks.square), 0), across - 1), j = min(max(Int(p.y / Cracks.square), 0), down - 1)
        return j * across + i
    }
    private func middle(_ p: Piece) -> Int { square(SIMD2<Double>((p.a + p.b) / 2)) }
    private mutating func stand(_ i: Int32) {
        let c = middle(pieces[Int(i)]), first = squares[c]
        pieces[Int(i)].next = first
        pieces[Int(i)].before = 0
        if first != 0 { pieces[Int(first)].before = i }
        squares[c] = i
        pieces[Int(i)].stands = true
    }
    private mutating func fall(_ i: Int32) {
        let p = pieces[Int(i)]
        if p.before != 0 { pieces[Int(p.before)].next = p.next } else { squares[middle(p)] = p.next }
        if p.next != 0 { pieces[Int(p.next)].before = p.before }
        pieces[Int(i)].stands = false
    }
    /// Every standing piece that could have a part within `r` of a box.
    @inline(__always) private func near(_ lo: SIMD2<Double>, _ hi: SIMD2<Double>, _ r: Double, _ work: (Int32, UnsafePointer<Piece>) -> Void) {
        let m = r + Cracks.longest / 2, k = Cracks.square
        let x0 = max(Int((lo.x - m) / k), 0), x1 = min(Int((hi.x + m) / k), across - 1), y0 = max(Int((lo.y - m) / k), 0), y1 = min(Int((hi.y + m) / k), down - 1)
        guard x0 <= x1, y0 <= y1 else { return }
        pieces.withUnsafeBufferPointer { p in
            for y in y0...y1 { for x in x0...x1 {
                var i = squares[y * across + x]
                while i != 0 { let q = p.baseAddress! + Int(i); work(i, q); i = q.pointee.next }
            } }
        }
    }
    /// The first piece on the way from `p` to `q`, and how much of the way there is to it. Not `last`, nor what only touches `p`.
    private func first(_ p: SIMD2<Double>, _ q: SIMD2<Double>, last: Int32 = 0, but arm: Int32 = 0) -> (part: Double, id: Int32)? {
        let d = q - p, l = simd_length(d)
        var best = 1.0, id: Int32 = 0
        near(simd_min(p, q), simd_max(p, q), 0) { i, o in
            if i == last || arm != 0 && o.pointee.arm == arm { return }
            let a = SIMD2<Double>(o.pointee.a), e = SIMD2<Double>(o.pointee.b) - a, f = a - p, x = d.x * e.y - d.y * e.x
            if abs(x) < 1e-9 { return }
            let t = (f.x * e.y - f.y * e.x) / x, v = (f.x * d.y - f.y * d.x) / x
            if t * l > 0.02, t <= best, v >= -1e-3, v <= 1.001 { (best, id) = (t, i) }
        }
        return id == 0 ? nil : (best, id)
    }
    private func inside(_ p: SIMD2<Double>, _ margin: Double = 0) -> Bool { p.x > -margin && p.y > -margin && p.x < width + margin && p.y < Cracks.height + margin }
    /// How far one can go from `p` before there is a crack, or the border.
    private func reach(_ p: SIMD2<Double>, _ way: Double) -> Double {
        let d = SIMD2(cos(way), sin(way)) * 14
        var q = p, r = 0.0
        while r < 1500, inside(q + d) {
            if let m = first(q, q + d) { return r + 14 * m.part }
            q += d
            r += 14
        }
        return r
    }
    /// How many of the squares' pieces do not stand, or stand elsewhere, and how many standing ones no square has.
    var stale: Int {
        var found = 0, wrong = 0
        for (c, f) in squares.enumerated() { var i = f; while i != 0 { let p = pieces[Int(i)]; found += 1; if !p.stands || !p.live || middle(p) != c { wrong += 1 }; i = p.next } }
        return wrong + abs(found - pieces.lazy.filter(\.stands).count)
    }

    // MARK: Breaking

    private mutating func flaw() -> Int32? {
        guard let i = trees.firstIndex(where: { !$0.live }) else { return nil }
        trees[i] = Tree(born: time, pour: span(60, 150), phase: span(0, 2 * .pi), wedge: span(0.1, 0.34) * side(), pitch: chance(0.25) ? span(1.3, 3.2) : 0, live: true)
        return Int32(i)
    }
    /// A crack about to run, with its own slow curves and a face that leans its own way.
    private mutating func tip(_ kind: UInt8, _ at: SIMD2<Double>, _ way: Double, tree: Int32, along: Double = 0, left: Double, speed: Double, force: Double, wild: Double = 1, wide: (Double, Double), narrows: Double = 100) -> Tip {
        arms &+= 1
        var t = Tip(at: at, way: way, along: along, left: left, speed: speed, force: force, tree: tree, arm: arms, kind: kind)
        t.lengths = SIMD4(span(22, 45), span(70, 150), span(220, 420), span(600, 1100))
        t.swings = SIMD4(0.022 * span(0.2, 1), 0.07 * span(0.1, 1), 0.2 * span(0.1, 1), 0.34 * span(0.1, 1)) * wild
        t.phases = SIMD4(span(0, 2 * .pi), span(0, 2 * .pi), span(0, 2 * .pi), span(0, 2 * .pi))
        // Most stand nearly upright; the face of a few slants, and shows for hundreds of units.
        t.bold = chance(0.18)
        t.leans = (t.bold ? span(12, 20) : span(0.8, 5)) * side()
        t.tilts = t.bold ? SIMD4(span(120, 300), span(0, 2 * .pi), span(50, 110), span(0, 2 * .pi)) : SIMD4(span(60, 190), span(0, 2 * .pi), span(24, 60), span(0, 2 * .pi))
        (t.wide, t.narrows) = (SIMD2(wide.0, wide.1), narrows)
        return t
    }
    private mutating func launch(_ t: Tip) {
        trees[Int(t.tree)].tips += 1
        tips.append(t)
    }

    /// Which way it is drawn by what lies ahead: as a crack nears a free face it turns to meet it square.
    private func drawn(_ t: Tip) -> (to: Double, by: Double) {
        guard t.feels > 0, t.drawn < (t.kind == Kind.radial ? 0.5 : 0.9) else { return (0, 0) }
        let d = SIMD2(cos(t.way), sin(t.way)), p = t.at
        var best = t.feels, to = SIMD2<Double>()
        near(p, p, t.feels) { _, o in
            if o.pointee.arm == t.arm || o.pointee.arm == t.from || t.kin != 0 && o.pointee.kin == t.kin && t.kind == Kind.radial { return }
            let a = SIMD2<Double>(o.pointee.a), e = SIMD2<Double>(o.pointee.b) - a, u = a + e * min(max(simd_dot(p - a, e) / max(simd_length_squared(e), 1e-9), 0), 1) - p, l = simd_length(u)
            if l < best, simd_dot(u, d) > 0.12 * l { (best, to) = (l, u) }
        }
        guard best < t.feels else { return (0, 0) }
        return (atan2(d.x * to.y - d.y * to.x, simd_dot(d, to)), 1.4 * (1 - best / t.feels) / (best + 1.5))
    }

    /// One piece further; false once it has met something, and `t.run` less by how far it went.
    private mutating func grow(_ t: inout Tip) -> Bool {
        let pull = drawn(t), bends = abs(pull.to * pull.by) + abs(t.curve) + abs(t.turn) / 5 + abs(t.bend) / t.over
        let most = t.kind == Kind.crush ? 2.6 : t.kind == Kind.craze ? 5 : t.rests > 0 ? 3 : 7.5
        let h = min(max(0.13 / max(bends, 1e-6), 2.2), most, max(t.left, 1.5))
        let quick = t.turn * (1 - exp(-h / 5)), slow = t.bend * (1 - exp(-h / t.over))
        t.turn -= quick
        t.bend -= slow
        let pulled = pull.to * (1 - exp(-h * pull.by))
        t.drawn += abs(pulled)
        let by = pulled + t.curve * h + quick + slow + t.wander(t.s + h) - t.wander(t.s)
        var to = t.at + SIMD2(cos(t.way + by / 2), sin(t.way + by / 2)) * h, part = 1.0, met = false
        if let m = first(t.at, to, last: t.last) { (part, met) = (m.part, true) }
        // At the border it is out of the picture before it stops.
        if !inside(to, 2), !met { met = true }
        to = t.at + (to - t.at) * part
        t.left -= h
        t.run -= h
        guard put(&t, to, h * part, by) else { return false }
        return !met && t.left > 0 || !met && t.restless
    }
    private mutating func put(_ t: inout Tip, _ to: SIMD2<Double>, _ h: Double, _ by: Double) -> Bool {
        // The next free one after the last, so that whoever still names a piece long gone does not take a new one for it.
        var id = from, tries = 0
        while pieces[id].live { id = id % (Cracks.most - 1) + 1; tries += 1; if tries == Cracks.most { return false } }
        from = id % (Cracks.most - 1) + 1
        let tree = trees[Int(t.tree)]
        var p = Piece(a: SIMD2<Float>(t.at), b: SIMD2<Float>(to), born: time - max(t.run, 0) / max(t.speed, 1))
        p.heading = SIMD2(Float(t.way), Float(t.way + by))
        p.slant = SIMD2(Float(t.slant(t.s)), Float(t.slant(t.s + h)))
        p.wide = SIMD2(Float(t.opens(t.s)), Float(t.opens(t.s + h)))
        p.wedge = Float(tree.wedge * sin(t.along * 0.006 + tree.phase * 2))
        (p.pitch, p.along, p.force) = (Float(tree.pitch), Float(t.along), Float(t.force))
        (p.tree, p.arm, p.back, p.kin, p.live) = (t.tree, t.arm, t.last, t.kin, true)
        pieces[id] = p
        stand(Int32(id))
        open += h
        trees[Int(t.tree)].pieces += 1
        trees[Int(t.tree)].far = max(tree.far, t.along + h)
        (t.at, t.way, t.last) = (to, t.way + by, Int32(id))
        t.s += h
        t.along += h
        return true
    }
    /// A crack is closed at its tip, and opens behind it as a parabola does; one that has broken through is open to its end.
    private mutating func pinch(_ t: Tip, through: Bool) {
        let over = min(130, max(8, 0.5 * t.s))
        var i = Int(t.last)
        while i != 0, pieces[i].live, pieces[i].arm == t.arm {
            let p = pieces[i], b = t.along - Double(p.along) - p.length, k = SIMD2(Float(min(max((b + p.length) / over, 0), 1).squareRoot()), Float(min(max(b / over, 0), 1).squareRoot()))
            let j = through ? SIMD2<Float>(1, 1) : k
            pieces[i].open = j == SIMD2(1, 1) ? p.wide : 0.2 + (p.wide - 0.2) * j
            pieces[i].lean = p.slant * j
            let w = (pieces[i].open.x + pieces[i].open.y) / 2
            pieces[i].gap = min(150 + 1050 * (w - 0.2) / 2.3, 1200)
            // Beyond that all is as open as it will be, but for what was still pinched when the tip was here.
            if b > 130, p.open == p.wide { break }
            i = Int(p.back)
        }
    }

    /// Runs a tip on; false once it is done.
    private mutating func run(_ t: inout Tip) -> Bool {
        if t.rests > 0 {
            t.run += t.creep / Double(Cracks.rate)
            if time >= t.rests {
                // It has crept for long enough: it breaks on, or stays where it is for good.
                if chance(0.3) { return false }
                if chance(0.7) { (t.rests, t.restless, t.left, t.run) = (0, false, law(40, 0.85, 1600), 0) } else { t.rests = time + span(1, 4) }
            }
        } else { t.run += t.speed / Double(Cracks.rate) }
        let was = t.last
        var goes = true
        while t.run > 0 {
            goes = grow(&t)
            if !goes { break }
            if t.leash > 0, simd_distance(t.at, t.hub) > t.leash * (0.8 + 0.25 * sin(3 * atan2(t.at.y - t.hub.y, t.at.x - t.hub.x) + t.leash)) { goes = false; t.left = 0; break }
            if t.s > t.kink { (t.turn, t.kink) = (t.turn + span(0.1, 0.4) * side(), t.s + span(900, 5000)) }
            if t.s > t.fork { forks(&t) }
        }
        if t.last != was || !goes { pinch(t, through: !goes && t.left > 0) }
        if goes { return true }
        // A runner that stops short of anything can go on creeping.
        if t.kind == Kind.runner || t.kind == Kind.radial && t.s > 60, t.left <= 0, inside(t.at), chance(t.kind == Kind.runner ? 0.75 : 0.25) {
            (t.rests, t.creep, t.restless, t.run) = (time + span(0.6, 5), span(5, 40), true, 0)
            return true
        }
        return false
    }
    /// It parts at a narrow angle, and the arms bend back until they run nearly side by side. Just before, its face has grown rough and thrown off barbs.
    private mutating func forks(_ t: inout Tip) {
        t.fork = Cracks.never
        guard t.forks > 0 else { return }
        t.forks -= 1
        let s = side(), wide = span(0.26, 0.6), mine = span(0.12, 0.42)
        var arm = tip(t.kind, t.at, t.way + s * wide, tree: t.tree, along: t.along, left: chance(0.6) ? t.left : law(50, 0.9, 900), speed: t.speed * span(0.8, 1), force: t.force * 0.9, wild: 0.7, wide: (t.opens(t.s) * 0.85, t.wide.y * 0.85), narrows: t.narrows)
        (arm.kin, arm.from, arm.feels, arm.forks) = (t.kin, t.arm, t.feels, t.forks)
        (arm.bend, arm.over) = (-s * wide * span(0.4, 0.75), span(50, 130))
        arm.rest = t.slant(t.s) - arm.slant(0)
        (t.turn, t.bend, t.over) = (-s * mine, s * mine * span(0.4, 0.75), span(50, 130))
        // The faster it goes, the sooner it parts again.
        if t.forks > 0, chance(0.7) { t.fork = t.s + law(45, 1.3, 400) }
        if t.forks > 0, chance(0.7) { arm.fork = law(45, 1.3, 400) }
        launch(arm)
        var i = Int(t.last)
        for _ in 0..<dice.below(4) {
            guard i != 0, pieces[i].live, pieces[i].arm == t.arm else { break }
            var barb = tip(Kind.crush, SIMD2<Double>(pieces[i].a), Double(pieces[i].heading.x) + side() * span(0.3, 0.6), tree: t.tree, along: Double(pieces[i].along), left: law(3, 1.5, 14), speed: 1500, force: t.force * 0.7, wide: (0.5, 0.4))
            (barb.kin, barb.from, barb.feels) = (t.kin, t.arm, 0)
            launch(barb)
            i = Int(pieces[i].back)
        }
    }

    /// A crack that starts by itself: square off an old one or the border, into one of the wider panes. `far`: it runs right through, and forks.
    private mutating func runner(far: Bool) {
        var best: (score: Double, r: Double, at: SIMD2<Double>, way: Double, from: Int32)?
        for _ in 0..<(chance(0.3) ? 3 : 12) {
            var at: SIMD2<Double>, way: Double, from: Int32 = 0
            if !far, chance(0.6), let i = some() {
                at = SIMD2<Double>((pieces[i].a + pieces[i].b) / 2)
                (way, from) = (Double(pieces[i].heading.x + pieces[i].heading.y) / 2 + side() * .pi / 2 + span(-0.15, 0.15), pieces[i].arm)
            } else {
                let u = span(0.04, 0.96), long = chance(width / (width + Cracks.height))
                switch (long, chance(0.5)) {
                case (true, true): (at, way) = (SIMD2(u * width, 0), .pi / 2)
                case (true, false): (at, way) = (SIMD2(u * width, Cracks.height), -.pi / 2)
                case (false, true): (at, way) = (SIMD2(0, u * Cracks.height), 0)
                case (false, false): (at, way) = (SIMD2(width, u * Cracks.height), .pi)
                }
                way += span(-0.1, 0.1)
                // Cracks that start side by side at the border make a comb.
                if any(at, 95) { continue }
            }
            // Where a blow is about to fall the sheet is left whole.
            if let aim, simd_distance(at + SIMD2(cos(way), sin(way)) * 60, aim) < 300 { continue }
            let r = reach(at, way), score = r * span(0.5, 1)
            if r > 16, score > best?.score ?? 0 { best = (score, r, at, way, from) }
        }
        guard let best, let tree = flaw() else { return }
        let w = far ? span(0.9, 1.5) : span(0.35, 1.2)
        var t = tip(Kind.runner, best.at, best.way, tree: tree, left: far ? 5000 : law(35, 0.85, 2000), speed: span(2500, 5000), force: far ? 1.15 : min(1, 0.35 + best.r / 900), wild: span(0.6, 1.5), wide: (w, w * 0.8), narrows: 300)
        (t.from, t.feels) = (best.from, span(9, 30))
        // Square off the edge, and soon on a way of its own.
        (t.bend, t.over) = (span(-0.6, 0.6), span(50, 220))
        t.kink = law(500, 0.8, 9000)
        if far { (t.forks, t.fork) = (Int32(1 + dice.below(3)), span(140, 600)) } else if chance(0.12) { (t.forks, t.fork) = (1, span(80, 300)) }
        launch(t)
    }
    /// Whether any crack stands within `r` of a place.
    private func any(_ at: SIMD2<Double>, _ r: Double) -> Bool {
        var found = false
        near(at, at, r) { _, p in if !found { found = simd_distance(SIMD2<Double>(p.pointee.a), at) < r } }
        return found
    }
    /// Any standing piece that no melt is on its way to.
    private mutating func some(near at: SIMD2<Double>? = nil, _ r: Double = 0) -> Int? {
        for _ in 0..<(at == nil ? 60 : 24) {
            if let at {
                let p = at + SIMD2(span(-r, r), span(-r, r))
                var i = squares[square(p)], k = dice.below(12), last: Int32 = 0
                while i != 0 { last = i; if k == 0 { break }; k -= 1; i = pieces[Int(i)].next }
                if last != 0, !pieces[Int(last)].melting, simd_distance(SIMD2<Double>(pieces[Int(last)].a), at) < r { return Int(last) }
            } else {
                let i = 1 + dice.below(Cracks.most - 1)
                if pieces[i].live, pieces[i].stands, !pieces[i].melting { return i }
            }
        }
        return nil
    }
    /// A chip: a short bow that leaves a crack and comes back to it.
    private mutating func chip(_ i: Int, _ size: Double) {
        let p = pieces[i], s = side(), back = chance(0.5), a = span(0.14, 0.42), early = span(0.15, 0.65)
        let way = Double(p.heading.x) + (back ? .pi : 0) + s * a
        var t = tip(Kind.chip, SIMD2<Double>((p.a + p.b) / 2), way, tree: p.tree, along: Double(p.along), left: 1.7 * size * a / sin(a), speed: 2500, force: Double(p.force) * 0.7, wild: 0.6, wide: (0.6, 0.5))
        // It turns back sooner at one end than at the other.
        (t.curve, t.bend, t.over, t.feels, t.kin) = (-s * 2 * sin(a) * (1 - early) / size, -s * 2 * a * early, size * 0.25, 0, p.kin)
        launch(t)
    }
    /// A crack straight across a shard, from one side to the other.
    private mutating func snap() {
        for _ in 0..<10 {
            guard let i = some() else { return }
            let p = pieces[i], at = SIMD2<Double>((p.a + p.b) / 2), way = Double(p.heading.x) + side() * .pi / 2, r = reach(at, way)
            guard r > 8, r < 150, let tree = flaw() else { continue }
            var t = tip(Kind.runner, at, way + span(-0.2, 0.2), tree: tree, left: r * 2, speed: 3500, force: 0.6, wide: (0.7, 0.7))
            (t.from, t.feels) = (p.arm, min(45, r * 0.7))
            launch(t)
            return
        }
    }
    private mutating func craze() {
        guard let i = some(), let tree = flaw() else { return }
        let at = SIMD2<Double>(pieces[i].a), r = law(12, 1.6, 45)
        for _ in 0..<Int(min(8 + r * r / 26, 130)) { dues.append(Due(time: time + span(0, 0.5), at: at, r: r, tree: tree, kind: Kind.craze)) }
        trees[Int(tree)].tips += 1
        dues.append(Due(time: time + 0.51, at: at, r: 0, tree: tree, kind: Kind.craze))
    }

    /// A small stone's: a few short legs, and hardly a chord.
    private mutating func peck() {
        guard let tree = flaw() else { return }
        let at = SIMD2(span(0.05, 0.95) * width, span(0.05, 0.95) * Cracks.height), count = 5 + dice.below(8), turn = span(0, 2 * .pi)
        if let aim, simd_distance(at, aim) < 260 { return }
        kin &+= 1
        for i in 0..<count {
            let way = turn + (Double(i) + span(-0.35, 0.35)) * 2 * .pi / Double(count)
            var t = tip(Kind.radial, at + SIMD2(cos(way), sin(way)) * span(1, 3), way, tree: tree, along: 2, left: law(9, 1, 240), speed: 2500, force: 0.8, wide: (1.1, 0.45), narrows: 14)
            (t.kin, t.feels) = (kin, 16)
            launch(t)
            if chance(0.6) { dues.append(Due(time: time + 0.05, at: at, r: span(5, 22), side: side(), arm: t.arm, tree: tree, kin: kin, kind: Kind.chord)) }
        }
        for _ in 0..<6 { dues.append(Due(time: time + 0.03, at: at, r: 4, tree: tree, kin: kin, kind: Kind.crush)) }
    }
    /// A blow: a crushed heart, cracks out from it of which few run far, and between those that stand side by side broken chords.
    private mutating func strike(_ at: SIMD2<Double>) {
        guard let heart = flaw() else { return }
        kin &+= 1
        blows = blows.suffix(3) + [SIMD3(at, time)]
        let count = 26 + dice.below(26), crushed = span(6, 13), oval = span(0.65, 1), axis = span(0, .pi)
        trees[Int(heart)].wedge = copysign(span(0.2, 0.36), trees[Int(heart)].wedge)
        var ways: [Double] = [], a = span(0, 2 * .pi)
        let gaps = (0..<count).map { _ in 0.18 - log(max(Double(dice.uniform()), 1e-4)) }, all = gaps.reduce(0, +)
        for g in gaps { ways.append(a); a += g / all * 2 * .pi }
        // The few that run far, and now and then two of them side by side with a long thin wedge between.
        var far = Set<Int>(), want = 7 + dice.below(7), tries = 0
        while far.count < want, tries < 120 {
            tries += 1
            let i = dice.below(count), lonely = far.allSatisfy { abs(remainder(ways[$0] - ways[i], 2 * .pi)) > 0.3 }
            if lonely || chance(0.12) { far.insert(i) }
        }
        want = far.count
        for (i, way) in ways.enumerated() {
            let d = SIMD2(cos(way), sin(way)), squash = 1 - (1 - oval) * abs(sin(way - axis)), long = far.contains(i)
            guard let tree = long ? flaw() : heart else { continue }
            let left = long ? (chance(0.5) ? 5000 : law(140, 1.1, 900)) : law(crushed * 2, 0.95, 330)
            // They do not all come from one point: the heart is crushed before they run.
            let off = SIMD2(span(-1, 1), span(-1, 1)) * crushed * 0.4
            var t = tip(Kind.radial, at + off + d * crushed * span(0.2, 0.9) * squash, way + span(-0.08, 0.08), tree: tree, along: crushed, left: left, speed: long ? span(4500, 7000) : span(2200, 4000), force: long ? 1.3 : span(0.7, 1.1),
                        wild: long ? span(0.7, 1.7) : 1, wide: (long ? span(1.4, 2.5) : span(0.8, 1.7), long ? span(0.6, 1.1) : 0.45), narrows: long ? span(40, 160) : 25)
            (t.kin, t.feels) = (kin, 15)
            if long, chance(0.75) { (t.forks, t.fork) = (Int32(1 + dice.below(3)), span(60, 420)) }
            launch(t)
            // Each sector has chords of its own, at distances that grow as they go.
            let brittle = chance(0.3) ? 0.12 : span(0.45, 1)
            var r = crushed + span(3, 12)
            while r < 620 {
                let p = brittle * (r < 60 ? 1 : r < 130 ? 0.75 : r < 300 ? 0.5 : 0.3)
                if chance(p) { dues.append(Due(time: time + r / 5200 + span(0.02, 0.09), at: at, r: r, side: side(), arm: t.arm, tree: tree, kin: kin, kind: Kind.chord)) }
                r *= r < 90 ? span(1.14, 1.6) : span(1.22, 1.95)
            }
        }
        // What lies close about it breaks again, the closer the smaller.
        for _ in 0..<(70 + dice.below(90)) { dues.append(Due(time: time + span(0.03, 0.14), at: at, r: crushed + law(8, 0.9, 260), tree: heart, kin: kin, kind: Kind.runner)) }
        for _ in 0..<(18 + dice.below(26)) { dues.append(Due(time: time + span(0.008, 0.05), at: at, r: crushed * span(0.7, 1.7), tree: heart, kin: kin, kind: Kind.crush)) }
        for _ in 0..<(1 + dice.below(4)) { dues.append(Due(time: time + span(0.09, 0.22), at: at, r: law(30, 1, 300), tree: heart, kin: kin, kind: Kind.chip)) }
    }
    private mutating func come(_ d: Due) {
        switch d.kind {
        case Kind.chord: chord(d)
        case Kind.runner:
            guard let i = some(near: d.at, d.r) else { return }
            let p = pieces[i], start = SIMD2<Double>((p.a + p.b) / 2), r = simd_distance(start, d.at)
            guard r > d.r * 0.5 else { return }
            var t = tip(Kind.chord, start, Double(p.heading.x) + side() * .pi / 2 + span(-0.5, 0.5), tree: p.tree, along: Double(p.along), left: max(r * 0.8, 6), speed: 2500, force: 0.9, wild: 1.5, wide: (0.4 + exp(-r / 50), 0.4 + 0.6 * exp(-r / 50)))
            (t.kin, t.from, t.feels, t.curve) = (d.kin, p.arm, min(r * 0.2, 14), span(-0.3, 0.3) / r)
            launch(t)
        case Kind.chip: if let i = some(near: d.at, d.r) { chip(i, law(9, 1.2, 90)) }
        case Kind.craze:
            if d.r == 0 { trees[Int(d.tree)].tips -= 1; return }
            guard let i = some(near: d.at, d.r) else { return }
            let p = pieces[i]
            var t = tip(Kind.craze, SIMD2<Double>((p.a + p.b) / 2), Double(p.heading.x) + side() * .pi / 2 + span(-0.45, 0.45), tree: d.tree, along: simd_distance(SIMD2<Double>(p.a), d.at), left: 3 * d.r, speed: span(60, 600), force: 0.25, wild: 2, wide: (0.36, 0.3))
            (t.hub, t.leash, t.from, t.feels, t.curve) = (d.at, d.r, p.arm, 5, span(-0.02, 0.02))
            // Crazing is a net: none of it hangs loose.
            if t.leash > simd_distance(t.at, t.hub) + reach(t.at, t.way) { launch(t) }
        default:
            let u = span(0, 2 * .pi), at = d.at + SIMD2(cos(u), sin(u)) * d.r * Double(dice.uniform()).squareRoot()
            var t = tip(Kind.crush, at, span(0, 2 * .pi), tree: d.tree, along: simd_distance(at, d.at), left: law(4, 1.6, 16), speed: 1200, force: 1.2, wide: (span(0.6, 2), 0.7), narrows: 20)
            (t.kin, t.feels, t.curve) = (d.kin, 0, span(-0.06, 0.06))
            launch(t)
        }
    }
    /// From one crack of a blow to the next, about as far out all the way: if there is a next.
    private mutating func chord(_ d: Due) {
        guard let i = pieces.firstIndex(where: { $0.arm == d.arm && $0.live && $0.stands && !$0.melting && simd_distance(SIMD2<Double>($0.b), d.at) >= d.r }) else { return }
        let p = pieces[i], start = SIMD2<Double>((p.a + p.b) / 2), o = start - d.at, r = simd_length(o), step = min(6, r * 0.3) / r * d.side
        guard r < d.r + 9 else { return }
        var q = start, a = atan2(o.y, o.x), far = 0.0, meets = false
        while far < min(r, 330), !meets {
            a += step
            let next = d.at + SIMD2(cos(a), sin(a)) * r
            if let m = first(q, next, but: d.arm) { (meets, far) = (true, far + abs(step) * r * m.part) } else { far += abs(step) * r }
            q = next
        }
        if !meets && !chance(0.12) || far < 2.5 { return }
        let square = Double(p.heading.x + p.heading.y) / 2 + d.side * .pi / 2
        var t = tip(Kind.chord, start, square + span(-0.22, 0.22), tree: p.tree, along: Double(p.along), left: meets ? far * 1.7 + 6 : far * span(0.2, 0.5), speed: span(2000, 4000), force: 0.9, wild: 1.2,
                    wide: (0.45 + 1.1 * exp(-r / 60), 0.45 + 0.9 * exp(-r / 60)))
        (t.kin, t.from, t.feels, t.curve) = (d.kin, d.arm, min(10, far * 0.28), d.side * span(0, 0.8) / r)
        launch(t)
    }

    /// Two that run side by side take the load off each other: the one behind dies.
    private mutating func shade() {
        for i in tips.indices where tips[i].kind == Kind.runner {
            let d = SIMD2(cos(tips[i].way), sin(tips[i].way))
            for j in tips.indices where j != i && tips[j].arm != tips[i].arm && tips[j].kind <= Kind.runner && !(tips[i].kin != 0 && tips[i].kin == tips[j].kin) {
                let o = tips[j].at - tips[i].at, l = simd_length(o)
                if l > 90 || tips[i].from == tips[j].arm && tips[i].s < 160 || tips[j].from == tips[i].arm && tips[j].s < 160 || cos(tips[i].way - tips[j].way) < 0.75 { continue }
                if simd_dot(o, d) > 10 { (tips[i].left, tips[i].rests) = (min(tips[i].left, 25), tips[i].rests > 0 ? time : 0) }
            }
        }
    }

    // MARK: Healing

    /// It runs in from where the cracks began and takes every fork as it comes, or back from the end of each crack, at its own time and speed.
    private mutating func melt(_ tree: Int) {
        let pour = trees[tree].pour, back = trees[tree].far > 90 && chance(0.7)
        (trees[tree].melted, trees[tree].done) = (time, time)
        var ends: [Int32: (far: Double, start: Double, pour: Double)] = [:]
        if back {
            for p in pieces where p.live && p.tree == tree && !p.melting { ends[p.arm, default: (0, 0, 0)].far = max(ends[p.arm]?.far ?? 0, Double(p.along) + p.length) }
            for arm in ends.keys.sorted() { (ends[arm]!.start, ends[arm]!.pour) = (time + span(0, 2.5), pour * span(0.7, 1.4)) }
        }
        for i in pieces.indices where pieces[i].live && pieces[i].tree == tree && !pieces[i].melting {
            let a = Double(pieces[i].along), b = a + pieces[i].length
            if let e = ends[pieces[i].arm] { pieces[i].full = SIMD2(e.start + (e.far - a) / e.pour, e.start + max(e.far - b, 0) / e.pour) } else { pieces[i].full = SIMD2(time + a / pour, time + b / pour) }
            trees[tree].done = max(trees[tree].done, pieces[i].full.max())
            open -= pieces[i].length
        }
        tips.removeAll { $0.tree == tree }
        trees[tree].tips = 0
    }

    package mutating func tick() {
        n += 1
        let t = time
        if !dues.isEmpty {
            let now = dues.filter { $0.time <= t }
            dues.removeAll { $0.time <= t }
            for d in now where trees[Int(d.tree)].live && trees[Int(d.tree)].melted > t { come(d) }
        }
        shade()
        // A crack that forks adds to the end.
        var i = 0
        while i < tips.count {
            var tip = tips[i]
            if run(&tip) { tips[i] = tip; i += 1 } else { trees[Int(tip.tree)].tips -= 1; tips.remove(at: i) }
        }

        // A quarter of them a tick.
        for i in stride(from: n % 4, to: Cracks.most, by: 4) where pieces[i].live {
            let full = pieces[i].full.max()
            if pieces[i].stands, t >= full + Cracks.closing { fall(Int32(i)) }
            if t >= full + Cracks.cooling {
                pieces[i].live = false
                trees[Int(pieces[i].tree)].pieces -= 1
            }
        }
        for i in trees.indices where trees[i].live && trees[i].pieces == 0 && trees[i].tips == 0 && t > trees[i].born + 1 { trees[i].live = false }

        if n % 12 == 0 { heal(t) }
        if t > small {
            small = t + min(-log(max(Double(dice.uniform()), 1e-4)) * 1.2 + 0.25, 4) / breadth
            switch Double(dice.uniform()) {
            case ..<0.5: runner(far: false)
            case ..<0.68: snap()
            case ..<0.74: if let i = some() { chip(i, law(9, 1.1, 110)) }
            case ..<0.86: runner(far: false)
            case ..<0.88: craze()
            case ..<0.95: peck()
            default: for i in tips.indices where tips[i].rests > 0 { tips[i].rests = t; break }
            }
        }
        // Before a blow the oldest cracks about where it will fall are healed, so that it has a sheet to run through.
        if aim == nil, t > big - 6 {
            let at = clearest(), about = Set(pieces.lazy.filter { $0.live && !$0.melting && simd_distance(SIMD2<Double>($0.a), at) < 170 }.map(\.tree))
            aim = at
            for i in about.sorted() where trees[Int(i)].melted > t { trees[Int(i)].pour = max(trees[Int(i)].pour, 110); melt(Int(i)) }
        }
        if let at = aim, t > big {
            aim = nil
            big = t + span(8, 14) / max(1, breadth.squareRoot())
            if chance(0.8) { strike(at) } else { runner(far: true) }
        }
    }
    private mutating func heal(_ t: Double) {
        let plenty = 26000 * breadth, full = open / plenty
        guard full > 0.6 else { return }
        let busy = trees.filter { $0.live && $0.melted < t && t < $0.done }.count
        guard Double(busy) < 16 * breadth * (full - 0.6) / 0.4 + 1 else { return }
        // Not quite the oldest first.
        var best: (age: Double, i: Int)?
        for i in trees.indices where trees[i].live && trees[i].melted > t && trees[i].pieces > 0 {
            let age = (t - trees[i].born) * span(0.75, 1)
            if age > 6, age > best?.age ?? 0, trees[i].tips == 0 || age > 18 { best = (age, i) }
        }
        if let best { melt(best.i) }
    }
    /// Of a few places, the one with the least crack about it.
    private mutating func clearest() -> SIMD2<Double> {
        var best = (score: Double.infinity, at: SIMD2<Double>())
        for _ in 0..<7 {
            let at = SIMD2(span(0.16, 0.84) * width, span(0.18, 0.82) * Cracks.height)
            var much = 0.0
            for p in pieces where p.live && !p.melting && simd_distance(SIMD2<Double>(p.a), at) < 300 { much += p.length }
            if let last = blows.last, simd_distance(SIMD2(last.x, last.y), at) < 420 { much += 4000 }
            if much < best.score { best = (much, at) }
        }
        return best.at
    }
}

// Putting it away and taking it up again, exactly as it was.
extension Cracks {
    private static let version: Int64 = 2
    /// Plain numbers, as they lie in memory: read back only by the program that wrote them, or one with the same version.
    package var kept: Data {
        var d = Data()
        func add<T>(_ v: [T]) { withUnsafeBytes(of: Int64(v.count)) { d.append(contentsOf: $0) }; v.withUnsafeBytes { d.append(contentsOf: $0) } }
        add([Cracks.version, Int64(MemoryLayout<Piece>.stride), Int64(MemoryLayout<Tree>.stride), Int64(MemoryLayout<Tip>.stride), Int64(MemoryLayout<Due>.stride)])
        add([width]); add([n, from]); add([arms, kin]); add([dice]); add([open, small, big]); add([aim ?? SIMD2(-1, -1)])
        add(blows); add(pieces); add(trees); add(tips); add(dues); add(squares)
        return d
    }
    package init?(_ d: Data) {
        var at = d.startIndex
        func read<T>(_: T.Type, _ count: Int? = nil) -> [T]? {
            guard d.endIndex - at >= 8 else { return nil }
            let k = Int(d.subdata(in: at..<at + 8).withUnsafeBytes { $0.loadUnaligned(as: Int64.self) }), size = MemoryLayout<T>.stride
            at += 8
            guard k >= 0, k == count ?? k, k <= (d.endIndex - at) / size else { return nil }
            defer { at += k * size }
            return d.subdata(in: at..<at + k * size).withUnsafeBytes { raw in (0..<k).map { raw.loadUnaligned(fromByteOffset: $0 * size, as: T.self) } }
        }
        guard read(Int64.self, 5) == [Cracks.version, Int64(MemoryLayout<Piece>.stride), Int64(MemoryLayout<Tree>.stride), Int64(MemoryLayout<Tip>.stride), Int64(MemoryLayout<Due>.stride)],
              let w = read(Double.self, 1)?[0], w >= 100, w < 20000, let count = read(Int.self, 2), let names = read(Int32.self, 2), let dice = read(Dice.self, 1)?[0], let times = read(Double.self, 3),
              let aim = read(SIMD2<Double>.self, 1)?[0] else { return nil }
        self.init(seed: 0, aspect: w / Cracks.height)
        guard let blows = read(SIMD3<Double>.self), let pieces = read(Piece.self, Cracks.most), let trees = read(Tree.self, trees.count), let tips = read(Tip.self), let dues = read(Due.self),
              let squares = read(Int32.self, squares.count) else { return nil }
        (n, from, arms, kin, self.dice, open, small, big, self.aim) = (count[0], count[1], names[0], names[1], dice, times[0], times[1], times[2], aim.x < 0 ? nil : aim)
        (self.blows, self.pieces, self.trees, self.tips, self.dues, self.squares) = (blows, pieces, trees, tips, dues, squares)
    }
}
