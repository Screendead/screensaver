import Foundation
import simd

/// How a sheet of glass breaks and heals. It is `height` high, whatever the picture's size. A crack is a chain of short straight pieces that
/// runs from a flaw, forks, and stops at the first open crack it meets, as stress cannot cross a gap: so the sheet divides into cells within
/// cells. Melt runs in along the oldest, and what has set is whole again.
package struct Cracks {
    package static let height = 1117.0
    /// The most pieces there can be; the first is none. A photon names the last it met in 14 bits (Flight.metal).
    package static let most = 16384
    /// How far the melt runs in a second, and how long a piece still glows once it is full.
    package static let pour = 110.0, cooling = 5.3
    /// How long a crack goes on splitting light while the melt closes it.
    package static let closing = 0.5
    private static let step = 7.0, pace = 250.0, cell = 3.0, never = 1e9

    package struct Piece {
        package var a = SIMD2<Float>(), b = SIMD2<Float>()
        package var born = 0.0
        /// When the melt reaches either end.
        package var full = SIMD2(Cracks.never, Cracks.never)
        /// Between its faces, in nanometres; the angle between them; and the spacing of the rib marks on them in thousandths of a millimetre, or none.
        package var gap: Float = 0, wedge: Float = 0, pitch: Float = 0
        /// How far along the crack it is, from the flaw; and how hard it was struck.
        package var along: Float = 0, force: Float = 0
        fileprivate var tree: Int32 = 0
        package var live = false
        /// Still in the way of others.
        fileprivate var stands = false
        fileprivate var length: Double { Double(simd_distance(a, b)) }
        package var melting: Bool { full.x < Cracks.never }
    }
    /// All that grew from one flaw.
    private struct Tree { var born = 0.0, phase = 0.0, wedge = 0.0, pitch = 0.0, far = 0.0, melted = Cracks.never, tips: Int32 = 0, pieces: Int32 = 0, live = false }
    private struct Tip {
        var at: SIMD2<Double>, way: Double, force: Double, along: Double, left: Double, kink: Double
        /// It runs through whatever it meets this far from the blow.
        var pierce: Double
        var run = 0.0, tree: Int32, own: SIMD4<Int32>
    }
    private struct Ring { var due: Double, at: SIMD2<Double>, r: Double, tree: Int32 }

    package let width: Double
    /// Ticks since the beginning, sixty a second.
    package private(set) var n = 0
    package private(set) var pieces = [Piece](repeating: Piece(), count: Cracks.most)
    private var trees = [Tree](repeating: Tree(), count: 1024), tips: [Tip] = [], rings: [Ring] = []
    private var grid: [Int32], across: Int, down: Int
    private var dice: Dice, blow = 6.0, aim: SIMD2<Double>?
    /// Where the last few blows fell, and when (z).
    package private(set) var blows: [SIMD3<Double>] = []
    /// How much of the sheet is cracked at a time: the length of all of it.
    private let plenty: Double

    /// `aspect`: the width over the height of the widest picture taken of it.
    package init(seed: UInt32, aspect: Double) {
        width = (Cracks.height * aspect).rounded()
        across = Int(width / Cracks.cell) + 3
        down = Int(Cracks.height / Cracks.cell) + 3
        grid = [Int32](repeating: 0, count: across * down)
        dice = Dice(seed, 7919)
        plenty = 40000 * width * Cracks.height / (1728 * 1117)
    }

    package var time: Double { Double(n) / 60 }

    // MARK: The ground

    private func cell(_ p: SIMD2<Double>) -> Int? {
        let i = Int((p.x / Cracks.cell).rounded(.down)) + 1, j = Int((p.y / Cracks.cell).rounded(.down)) + 1
        return i < 0 || j < 0 || i >= across || j >= down ? nil : j * across + i
    }
    private func inside(_ p: SIMD2<Double>, _ margin: Double = 0) -> Bool { p.x > -margin && p.y > -margin && p.x < width + margin && p.y < Cracks.height + margin }
    /// The cells a piece runs through.
    private func each(_ p: Piece, _ work: (Int) -> Void) {
        let a = SIMD2<Double>(p.a), b = SIMD2<Double>(p.b), k = max(Int((p.length / 1.5).rounded(.up)), 1)
        for i in 0...k { if let c = cell(a + (b - a) * (Double(i) / Double(k))) { work(c) } }
    }
    /// How far one can go from `p` before there is a crack, or the border.
    private func reach(_ p: SIMD2<Double>, _ way: Double, but: Int32) -> Double {
        let d = SIMD2(cos(way), sin(way)) * 3
        var q = p + d * 3, k = 0
        while k < 500, inside(q), let c = cell(q), grid[c] == 0 || grid[c] == but { q += d; k += 1 }
        return Double(k) * 3
    }

    /// Squares of the ground still taken by a piece that no longer stands there.
    var stale: Int { grid.filter { $0 != 0 && !(pieces[Int($0)].live && pieces[Int($0)].stands) }.count }

    // MARK: Breaking

    private var from = 1
    private mutating func put(_ tree: Int32, _ a: SIMD2<Double>, _ b: SIMD2<Double>, _ along: Double, _ force: Double) -> Int32? {
        // The next free one after the last, so that a photon that still names a piece long gone does not take a new one for it.
        var id = from, tries = 0
        while pieces[id].live { id = id % (Cracks.most - 1) + 1; tries += 1; if tries == Cracks.most { return nil } }
        from = id % (Cracks.most - 1) + 1
        let t = trees[Int(tree)]
        var p = Piece(a: SIMD2<Float>(a), b: SIMD2<Float>(b), born: time)
        p.gap = Float(160 + 900 * min(1, force) * (0.75 + 0.25 * sin(along * 0.013 + t.phase)))
        p.wedge = Float(t.wedge * sin(along * 0.006 + t.phase * 2))
        (p.pitch, p.along, p.force, p.tree, p.live, p.stands) = (Float(t.pitch), Float(along), Float(force), tree, true, true)
        pieces[id] = p
        var mine: [Int] = []
        each(p) { if grid[$0] == 0 { mine.append($0) } }
        for c in mine { grid[c] = Int32(id) }
        trees[Int(tree)].pieces += 1
        trees[Int(tree)].far = max(t.far, along + p.length)
        return Int32(id)
    }
    private mutating func start(_ tree: Int32, _ at: SIMD2<Double>, _ way: Double, _ force: Double, _ along: Double, from: Int32, pierce: Double = 0) {
        trees[Int(tree)].tips += 1
        let left = force >= 1 ? 4000 : 60 + 1500 * force * force * dice.span(0.5, 1.5)
        tips.append(Tip(at: at, way: way, force: force, along: along, left: left, kink: dice.span(30, 140), pierce: pierce, tree: tree, own: SIMD4(from, 0, 0, 0)))
    }
    private mutating func flaw(ribs: Double = 0.4) -> Int32? {
        guard let i = trees.firstIndex(where: { !$0.live }) else { return nil }
        trees[i] = Tree(born: time, phase: dice.span(0, 2 * .pi), wedge: dice.span(0.1, 0.34) * (Double(dice.uniform()) < 0.5 ? -1 : 1), pitch: Double(dice.uniform()) < ribs ? dice.span(1.3, 3.2) : 0, live: true)
        return Int32(i)
    }

    /// The next crack starts square off an old one, where the widest unbroken piece is; or from the border.
    private mutating func divide() {
        var best: (r: Double, at: SIMD2<Double>, way: Double, from: Int32)?
        let old = pieces.indices.filter { pieces[$0].live && !pieces[$0].melting }
        for _ in 0..<26 {
            var at: SIMD2<Double>, way: Double, from: Int32 = 0
            if !old.isEmpty, Double(dice.uniform()) < 0.86 {
                let i = old[min(Int(Double(dice.uniform()) * Double(old.count)), old.count - 1)], a = SIMD2<Double>(pieces[i].a), b = SIMD2<Double>(pieces[i].b)
                at = (a + b) / 2
                way = atan2(b.y - a.y, b.x - a.x) + (Double(dice.uniform()) < 0.5 ? 0.5 : -0.5) * .pi + dice.span(-0.3, 0.3)
                from = Int32(i)
            } else {
                let u = Double(dice.uniform())
                switch Int(Double(dice.uniform()) * 4) {
                case 0: (at, way) = (SIMD2(u * width, 1), .pi / 2)
                case 1: (at, way) = (SIMD2(u * width, Cracks.height - 1), -.pi / 2)
                case 2: (at, way) = (SIMD2(1, u * Cracks.height), 0)
                default: (at, way) = (SIMD2(width - 1, u * Cracks.height), .pi)
                }
                way += dice.span(-0.6, 0.6)
            }
            // Where a blow is about to fall the sheet is left whole.
            if let aim, simd_distance(at + SIMD2(cos(way), sin(way)) * 40, aim) < 380 { continue }
            let r = reach(at, way, but: from) * dice.span(0.7, 1)
            if r > best?.r ?? 16 { best = (r, at, way, from) }
        }
        guard let best, let tree = flaw() else { return }
        start(tree, best.at, best.way, min(1, 0.35 + best.r / 700), 0, from: best.from)
    }

    /// A blow: long cracks out from one point, then rings of short ones between them.
    private mutating func strike(_ at: SIMD2<Double>) {
        guard let tree = flaw(ribs: 0.6) else { return }
        trees[Int(tree)].wedge = copysign(dice.span(0.2, 0.36), trees[Int(tree)].wedge)
        let k = Int(dice.span(11, 17).rounded()), turn = dice.span(0, 2 * .pi), power = 1.3
        for i in 0..<k {
            start(tree, at, turn + (Double(i) + dice.span(-0.3, 0.3)) * 2 * .pi / Double(k), power * (i == 0 ? 1 : dice.span(0.55, 1)), 0, from: 0, pierce: dice.span(120, 420))
        }
        blows = blows.suffix(3) + [SIMD3(at, time)]
        for r in [18.0, 34, 58, 92, 140, 205, 290] { rings.append(Ring(due: time + r / Cracks.pace + 0.12, at: at, r: r * dice.span(0.85, 1.15), tree: tree)) }
    }
    private mutating func close(_ ring: Ring) {
        for i in pieces.indices where pieces[i].live && pieces[i].tree == ring.tree {
            let a = SIMD2<Double>(pieces[i].a) - ring.at, b = SIMD2<Double>(pieces[i].b) - ring.at
            guard (simd_length(a) - ring.r) * (simd_length(b) - ring.r) <= 0, Double(dice.uniform()) >= 0.25 else { continue }
            start(ring.tree, ring.at + (a + b) / 2, atan2(a.y, a.x) + .pi / 2 + dice.span(0.02, 0.2), 0.5, Double(pieces[i].along), from: Int32(i))
        }
    }

    /// Runs a tip on; false once it has stopped.
    private mutating func run(_ t: inout Tip) -> Bool {
        t.run += Cracks.pace / 60 * (0.55 + 0.45 * min(1, t.force))
        while t.run >= Cracks.step {
            t.run -= Cracks.step
            t.left -= Cracks.step
            t.kink -= Cracks.step
            if t.kink < 0 {
                t.way += dice.span(0.05, 0.24) * (Double(dice.uniform()) < 0.5 ? -1 : 1)
                t.kink = dice.span(30, 170)
            }
            // Straight, with a grain.
            let way = t.way + dice.span(-0.13, 0.13), d = SIMD2(cos(way), sin(way)) * Cracks.step
            var to = t.at + d, met = false
            for k in 1...3 where t.along >= t.pierce && !met {
                guard let c = cell(t.at + d * (Double(k) / 3)), grid[c] != 0, !(t.own.x == grid[c] || t.own.y == grid[c] || t.own.z == grid[c] || t.own.w == grid[c]) else { continue }
                let o = pieces[Int(grid[c])]
                if o.tree == t.tree && t.along < 16 { continue }
                // It ends on the very crack that stops it.
                let e = SIMD2<Double>(o.b - o.a), f = SIMD2<Double>(o.a) - t.at
                let across: Double = d.x * e.y - d.y * e.x, over: Double = f.x * e.y - f.y * e.x
                let v = abs(across) > 1e-6 ? over / across : -1
                to = t.at + d * (v > 0 && v < 1.6 ? v : Double(k) / 3)
                met = true
            }
            guard let id = put(t.tree, t.at, to, t.along, t.force) else { return false }
            t.own = SIMD4(id, t.own.x, t.own.y, t.own.z)
            t.at = to
            t.along += Cracks.step
            t.force *= 0.9975
            if met || t.left < 0 || !inside(to, 4) { return false }
            if Double(dice.uniform()) < 0.05 * t.force + 0.02 {
                let s = Double(dice.uniform()) < 0.5 ? -1.0 : 1, f = t.force * dice.span(0.3, 0.85)
                if f > 0.06 { start(t.tree, to, t.way + s * dice.span(0.45, 1.05), f, t.along, from: id) }
                t.way -= s * 0.06
                t.force *= 0.95
            }
        }
        return true
    }

    // MARK: Healing

    private mutating func melt(_ tree: Int) {
        trees[tree].melted = time
        for i in pieces.indices where pieces[i].live && pieces[i].tree == tree && !pieces[i].melting {
            let a = Double(pieces[i].along)
            pieces[i].full = SIMD2(time + a / Cracks.pour, time + (a + pieces[i].length) / Cracks.pour)
        }
    }

    package mutating func tick() {
        n += 1
        let t = time
        for r in rings where r.due <= t { close(r) }
        rings.removeAll { $0.due <= t }
        // A crack that forks adds to the end, and what it adds runs from the next tick on.
        var going: [Tip] = []
        for var tip in tips.indices.map({ tips[$0] }) {
            let before = tips.count
            if run(&tip) { going.append(tip) } else { trees[Int(tip.tree)].tips -= 1 }
            going += tips[before...]
            tips.removeSubrange(before...)
        }
        tips = going

        var open = 0.0
        for i in pieces.indices where pieces[i].live {
            let p = pieces[i], full = max(p.full.x, p.full.y)
            if !p.melting { open += p.length }
            if p.stands, t >= full + Cracks.closing {
                pieces[i].stands = false
                var mine: [Int] = []
                each(p) { if grid[$0] == Int32(i) { mine.append($0) } }
                for c in mine { grid[c] = 0 }
            }
            if t >= full + Cracks.cooling {
                pieces[i].live = false
                trees[Int(p.tree)].pieces -= 1
            }
        }
        for i in trees.indices where trees[i].live && trees[i].pieces == 0 && trees[i].tips == 0 && t > trees[i].born + 1 { trees[i].live = false }

        // About half a minute from breaking to whole again: the oldest that has stopped running heals first.
        if open > plenty * 0.62 {
            let busy = trees.lazy.filter { $0.live && $0.melted < t && t < $0.melted + $0.far / Cracks.pour }.count
            if busy < (open > plenty ? 9 : 6), let old = trees.indices.filter({ trees[$0].live && trees[$0].tips == 0 && trees[$0].melted > t && t - trees[$0].born > 7 }).min(by: { trees[$0].born < trees[$1].born }) { melt(old) }
        }
        if open < plenty * 0.97, tips.count < 26, Double(dice.uniform()) < 14.0 / 60 { divide() }

        // Before a blow a pool of melt spreads from where it will fall, so that the star has a whole sheet to run through.
        if aim == nil, t > blow - 5 {
            let at = SIMD2(dice.span(0.24, 0.76) * width, dice.span(0.26, 0.74) * Cracks.height)
            aim = at
            for i in pieces.indices where pieces[i].live && !pieces[i].melting {
                let a = simd_distance(SIMD2<Double>(pieces[i].a), at), b = simd_distance(SIMD2<Double>(pieces[i].b), at)
                if a < 340 { pieces[i].full = SIMD2(t + a / 90, t + b / 90) }
            }
        }
        if let at = aim, t > blow {
            strike(at)
            aim = nil
            blow = t + dice.span(12, 17)
        }
    }
}

// Putting it away and taking it up again, exactly as it was.
extension Cracks {
    private static let version: Int64 = 1
    /// Plain numbers, as they lie in memory: read back only by the program that wrote them, or one with the same version.
    package var kept: Data {
        var d = Data()
        func add<T>(_ v: [T]) { withUnsafeBytes(of: Int64(v.count)) { d.append(contentsOf: $0) }; v.withUnsafeBytes { d.append(contentsOf: $0) } }
        add([Cracks.version, Int64(MemoryLayout<Piece>.stride), Int64(MemoryLayout<Tree>.stride), Int64(MemoryLayout<Tip>.stride), Int64(MemoryLayout<Ring>.stride)])
        add([width]); add([n, from]); add([dice]); add([blow]); add([aim ?? SIMD2(-1, -1)])
        add(blows); add(pieces); add(trees); add(tips); add(rings); add(grid)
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
        guard read(Int64.self, 5) == [Cracks.version, Int64(MemoryLayout<Piece>.stride), Int64(MemoryLayout<Tree>.stride), Int64(MemoryLayout<Tip>.stride), Int64(MemoryLayout<Ring>.stride)],
              let w = read(Double.self, 1)?[0], w >= 100, w < 20000, let count = read(Int.self, 2), let dice = read(Dice.self, 1)?[0], let blow = read(Double.self, 1)?[0], let aim = read(SIMD2<Double>.self, 1)?[0] else { return nil }
        self.init(seed: 0, aspect: w / Cracks.height)
        guard let blows = read(SIMD3<Double>.self), let pieces = read(Piece.self, Cracks.most), let trees = read(Tree.self, trees.count), let tips = read(Tip.self), let rings = read(Ring.self), let grid = read(Int32.self, grid.count) else { return nil }
        (n, from, self.dice, self.blow, self.aim) = (count[0], count[1], dice, blow, aim.x < 0 ? nil : aim)
        (self.blows, self.pieces, self.trees, self.tips, self.rings, self.grid) = (blows, pieces, trees, tips, rings, grid)
    }
}
