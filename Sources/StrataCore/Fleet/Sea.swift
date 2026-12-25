import Foundation
import simd

/// The water two fleets meet on, and the land about it. The same seed always makes the same sea. Places are in units of the picture, as on a field.
package final class Sea {
    package enum Lie: Int { case open, coast, strait, islands }
    package let size: SIMD2<Float>, lie: Lie
    /// How deep it is, by squares of `cell` units: 0 the shore line, 1 the deep, less than 0 land that rises.
    package let cells: SIMD2<Int>, depth: [Float]
    package static let cell: Float = 4
    /// Which way the wind blows, in units a second of whoever looks on.
    package let wind: SIMD2<Float>
    /// No ship that is afloat comes where it is shallower than this.
    package let draught: Float
    /// Where each fleet comes from, and which way it looks as it does.
    package let gates: [(at: SIMD2<Float>, face: SIMD2<Float>)]
    /// What land there is to hide behind: islands well out in the water, as middles and half breadths.
    package let isles: [(at: SIMD2<Float>, half: Float)]
    /// The islands, the capes and the shores by name, as the chart has them.
    package let labels: [Label]
    /// A coarse net of water to find ways on, and which of it is open.
    private let squares: SIMD2<Int>, free: [Bool]
    private static let square: Float = 24

    package init(seed: UInt32, size grid: SIMD2<Int>, era: Era) {
        size = SIMD2<Float>(grid)
        cells = SIMD2(Int(size.x / Sea.cell), Int(size.y / Sea.cell))
        draught = [.bronze: 0.06, .antiquity: 0.06, .medieval: 0.08, .powder: 0.14, .greatWar: 0.2, .worldWar: 0.2, .jets: 0.2, .drones: 0.14][era]!
        squares = SIMD2(Int((size.x / Sea.square).rounded(.up)), Int((size.y / Sea.square).rounded(.up)))
        var dice = Dice(seed, 71), made: (Lie, [Float], [(SIMD2<Float>, Float)])?
        let lies: [Lie] = switch era {
        case .bronze, .antiquity: [.strait, .coast, .islands, .strait]
        case .medieval: [.coast, .strait, .coast]
        case .powder: [.coast, .open, .islands, .open]
        case .greatWar: [.open, .coast, .open]
        case .worldWar: [.islands, .open, .islands]
        case .jets: [.coast, .islands]
        case .drones: [.coast, .strait]
        }
        let s = size
        // Lines of ships come on side by side with each other, all others head on.
        let lines = era == .powder || era == .greatWar, tilt = lines ? dice.uniform(0.15, 0.21) * (dice.uniform() < 0.5 ? 1 : -1) : dice.uniform(-0.13, 0.13)
        let gates = lines ? [(at: SIMD2(0, s.y * (0.5 + tilt)), face: SIMD2(1, 0)), (at: SIMD2(s.x, s.y * (0.5 - tilt)), face: SIMD2(-1, 0))] : [(at: SIMD2(0, s.y * (0.5 + tilt)), face: simd_normalize(SIMD2(s.x, -2 * tilt * s.y))), (at: SIMD2(s.x, s.y * (0.5 - tilt)), face: simd_normalize(SIMD2(-s.x, 2 * tilt * s.y)))]
        // A sea that no fleet could cross is made again.
        for k in 0..<12 {
            let lie = k > 8 ? .open : lies[dice.below(lies.count)], (depth, isles) = Sea.make(lie, size, cells, lines, ranks: [.bronze, .antiquity, .medieval].contains(era), &dice)
            let free = Sea.open(depth, cells, squares, draught)
            made = (lie, depth, isles)
            if Sea.reaches(free, squares, gates.map(\.at)) { break }
        }
        (lie, depth, isles) = (made!.0, made!.1, made!.2.map { (at: $0.0, half: $0.1) })
        free = Sea.open(depth, cells, squares, draught)
        self.gates = gates
        labels = Sea.chart(size, cells, depth, isles)
        // Sails want it across the way they come, or one fleet could never close.
        let across = Float.pi * (dice.uniform() < 0.5 ? 0.5 : -0.5) + dice.uniform(-0.6, 0.6), a = era == .powder || era == .medieval ? across : dice.uniform(0, 2 * .pi)
        wind = SIMD2(cos(a), sin(a)) * dice.uniform(5, 9)
    }

    private static func make(_ lie: Lie, _ size: SIMD2<Float>, _ cells: SIMD2<Int>, _ lines: Bool, ranks: Bool, _ dice: inout Dice) -> ([Float], [(SIMD2<Float>, Float)]) {
        let salt = UInt32(truncatingIfNeeded: dice.bits()), rough = Noise(seed: salt), wide = Noise(seed: salt &+ 1), banks = Noise(seed: salt &+ 2)
        var shores: [(edge: Int, out: Float)] = [], isles: [(at: SIMD2<Float>, half: SIMD2<Float>, turn: Float)] = []
        let first = dice.uniform() < 0.5 ? 0 : 1
        switch lie {
        case .open: if dice.uniform() < 0.6 { shores.append((first, dice.uniform(-60, 20))) }
        case .coast: shores.append((first, lines ? dice.uniform(10, 70) : dice.uniform(90, 170)))
        case .strait: shores = [(0, dice.uniform(60, 130)), (1, dice.uniform(60, 130))]
        case .islands: if dice.uniform() < 0.5 { shores.append((first, dice.uniform(-20, 60))) }
        }
        let many = lie == .islands ? 3 + dice.below(3) : lie == .open ? 1 + dice.below(2) : 1
        for _ in 0..<(many * 12) where isles.count < many {
            // Ranks as wide as the sea neither muster round an island nor row over one: there they lie half way, and to the sides.
            let r = dice.uniform(34, lie == .islands ? (ranks ? 70 : 95) : 60), at = SIMD2((ranks ? dice.uniform(0.36, 0.64) : dice.uniform(0.24, 0.76)) * size.x, dice.uniform(0.1, 0.9) * size.y)
            // The middle is left to those who fight for it.
            guard abs(at.y / size.y - 0.5) > (lines ? 0.36 : ranks ? 0.3 : lie == .islands ? 0.16 : 0.24), isles.allSatisfy({ simd_distance($0.at, at) > ($0.half.x + r) * 1.5 + 90 }) else { continue }
            isles.append((at, SIMD2(r, r * dice.uniform(0.45, 0.85)), dice.uniform(0, .pi)))
        }
        var depth = [Float](repeating: 0, count: cells.x * cells.y)
        for y in 0..<cells.y { for x in 0..<cells.x {
            let p = (SIMD2(Float(x), Float(y)) + 0.5) * cell
            let warp = p + SIMD2(rough.fractal(p / 150, 3), rough.fractal(p / 150 + 40, 3)) * 34
            // How far it is to the nearest shore, as if each ran straight or round.
            var far: Float = 420
            for s in shores {
                let edge = s.edge == 0 ? warp.y : size.y - warp.y, bay = s.out + wide.fractal(SIMD2(warp.x / 330 + Float(s.edge) * 9, 3), 3) * 150
                far = min(far, edge - bay)
            }
            for i in isles {
                let d = warp - i.at, q = SIMD2(d.x * cos(i.turn) + d.y * sin(i.turn), d.y * cos(i.turn) - d.x * sin(i.turn)) / i.half
                far = min(far, (simd_length(q) - 1) * i.half.y * 1.15)
            }
            // A shelf, then the fall to the deep; and banks out at sea that never quite come up.
            let shelf = far > 0 ? 0.30 * swell(0, 60, far) + 0.70 * swell(50, 230, far) : far / 90
            depth[y * cells.x + x] = far > 0 ? max(shelf * (1 - 0.62 * swell(0.22, 0.5, banks.fractal(p / 260, 3))) + 0.05 * rough.fractal(p / 46, 3) * swell(0, 0.2, shelf), 0.002)
                                             : shelf * (1 + 0.8 * rough.fractal(p / 60, 4))
        } }
        return (depth, isles.map { ($0.at, max($0.half.x, $0.half.y)) })
    }
    private static func chart(_ size: SIMD2<Float>, _ cells: SIMD2<Int>, _ depth: [Float], _ isles: [(at: SIMD2<Float>, half: Float)]) -> [Label] {
        let names = Gazetteer.told(isles.map { Spot(joined(cells, depth, $0) ? "cape" : "island", "by") }, isles.map(\.at), size)
        var all = zip(names, isles).map { Label($0.name, at: $1.at, half: SIMD2(repeating: $1.half * 0.8)) }
        for (name, south) in [("the north shore", false), ("the south shore", true)] {
            // How far the land comes out at each place along the edge; its name stands where there is room for it.
            func land(_ x: Int) -> Int { (0..<cells.y / 3).first { depth[(south ? cells.y - 1 - $0 : $0) * cells.x + x] >= 0 } ?? cells.y / 3 }
            let out = (0..<cells.x).map(land), at = (cells.x / 5..<cells.x * 4 / 5).max { a, b in
                func room(_ x: Int) -> Int { out[(x - 24)...(x + 24)].min()! }
                return room(a) < room(b)
            }!
            guard out.filter({ $0 > 0 }).count * 3 > cells.x, case let deep = max(Float(out[at]) * cell / 2, 20) else { continue }
            all.append(Label(name, at: SIMD2(Float(at) * cell, south ? size.y - deep : deep)))
        }
        return all
    }
    /// Whether an island has grown together with a shore: then its land runs on along the edge of the picture for longer than it is broad itself.
    private static func joined(_ cells: SIMD2<Int>, _ depth: [Float], _ isle: (at: SIMD2<Float>, half: Float)) -> Bool {
        func off(_ i: Int) -> Float { simd_distance((SIMD2(Float(i % cells.x), Float(i / cells.x)) + 0.5) * cell, isle.at) }
        guard let from = depth.indices.filter({ depth[$0] < 0 && off($0) < isle.half }).min(by: { off($0) < off($1) }) else { return false }
        var seen = [Bool](repeating: false, count: depth.count), next = [from], edge = 0
        seen[from] = true
        while let i = next.popLast() {
            let x = i % cells.x, y = i / cells.x
            if x == 0 || y == 0 || x == cells.x - 1 || y == cells.y - 1 { edge += 1 }
            for (a, b) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where a >= 0 && b >= 0 && a < cells.x && b < cells.y && depth[b * cells.x + a] < 0 && !seen[b * cells.x + a] {
                seen[b * cells.x + a] = true
                next.append(b * cells.x + a)
            }
        }
        return Float(edge) * cell > isle.half * 2.4
    }
    /// What lies by a place on the water, if anything does that has a name: an island, a cape, or a shore.
    func near(_ p: SIMD2<Float>) -> Spot? {
        if let k = isles.indices.filter({ simd_distance(isles[$0].at, p) < isles[$0].half + 90 }).min(by: { simd_distance(isles[$0].at, p) < simd_distance(isles[$1].at, p) }) { return Spot(labels[k].name, labels[k].name.hasSuffix("cape") ? "off" : "by") }
        return labels.dropFirst(isles.count).first { l in stride(from: Float(0), through: 110, by: 10).contains { depth(at: SIMD2(p.x, min(max(p.y + (l.name == "the south shore" ? $0 : -$0), 0), size.y))) < 0 } }.map { Spot($0.name, "off") }
    }
    private static func open(_ depth: [Float], _ cells: SIMD2<Int>, _ squares: SIMD2<Int>, _ draught: Float) -> [Bool] {
        let k = Int(square / cell)
        return (0..<squares.x * squares.y).map { i in
            let x = i % squares.x * k, y = i / squares.x * k
            for b in stride(from: y, to: min(y + k, cells.y), by: 2) { for a in stride(from: x, to: min(x + k, cells.x), by: 2) where depth[b * cells.x + a] < draught * 1.3 { return false } }
            return true
        }
    }
    private static func reaches(_ free: [Bool], _ squares: SIMD2<Int>, _ ends: [SIMD2<Float>]) -> Bool {
        let from = ends.map { min(max(Int($0.x / square), 0), squares.x - 1) + min(max(Int($0.y / square), 0), squares.y - 1) * squares.x }
        guard free[from[0]], free[from[1]] else { return false }
        var seen = [Bool](repeating: false, count: free.count), next = [from[0]]
        seen[from[0]] = true
        while let i = next.popLast() {
            if i == from[1] { return true }
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let x = i % squares.x + dx, y = i / squares.x + dy, j = y * squares.x + x
                if x >= 0, y >= 0, x < squares.x, y < squares.y, free[j], !seen[j] { seen[j] = true; next.append(j) }
            }
        }
        return false
    }

    /// Off the picture the sea goes on as it is at its edge.
    @inline(__always) package func depth(at p: SIMD2<Float>) -> Float {
        let q = simd_clamp(p / Sea.cell - 0.5, SIMD2(0, 0), SIMD2(Float(cells.x) - 1.001, Float(cells.y) - 1.001)), x = Int(q.x), y = Int(q.y), f = q - SIMD2(Float(x), Float(y)), i = y * cells.x + x
        let a = depth[i] + (depth[i + 1] - depth[i]) * f.x, b = depth[i + cells.x] + (depth[i + cells.x + 1] - depth[i + cells.x]) * f.x
        return a + (b - a) * f.y
    }
    /// Which way it gets deeper.
    package func seaward(_ p: SIMD2<Float>) -> SIMD2<Float> {
        let r: Float = 14, d = SIMD2(depth(at: p + SIMD2(r, 0)) - depth(at: p - SIMD2(r, 0)), depth(at: p + SIMD2(0, r)) - depth(at: p - SIMD2(0, r)))
        return simd_length(d) > 1e-5 ? simd_normalize(d) : SIMD2(0, 0)
    }
    /// Whether land lies between two places.
    package func hides(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        let n = Int(simd_distance(a, b) / 14)
        guard n > 1 else { return false }
        for i in 1..<n where depth(at: a + (b - a) * (Float(i) / Float(n))) < -0.1 { return true }
        return false
    }
    func clear(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        let n = max(Int(simd_distance(a, b) / 10), 1)
        for i in 0...n where depth(at: a + (b - a) * (Float(i) / Float(n))) < draught * 1.3 { return false }
        return true
    }
    /// A way from one place to another through water that is deep enough, with no more corners than it needs; the straight line if there is none.
    package func way(_ from: SIMD2<Float>, _ to: SIMD2<Float>) -> [SIMD2<Float>] {
        if clear(from, to) { return [from, to] }
        func index(_ p: SIMD2<Float>) -> Int { min(max(Int(p.x / Sea.square), 0), squares.x - 1) + min(max(Int(p.y / Sea.square), 0), squares.y - 1) * squares.x }
        func middle(_ i: Int) -> SIMD2<Float> { (SIMD2(Float(i % squares.x), Float(i / squares.x)) + 0.5) * Sea.square }
        let start = index(to), end = index(from)
        var cost = [Float](repeating: .infinity, count: free.count), via = [Int](repeating: -1, count: free.count), heap: [(Float, Int)] = []
        func sooner(_ a: (Float, Int), _ b: (Float, Int)) -> Bool { a.0 < b.0 || a.0 == b.0 && a.1 < b.1 }
        func push(_ e: (Float, Int)) {
            heap.append(e)
            var i = heap.count - 1
            while i > 0, sooner(heap[i], heap[(i - 1) / 2]) { heap.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 }
        }
        func pop() -> Int {
            let top = heap[0].1
            heap.swapAt(0, heap.count - 1)
            heap.removeLast()
            var i = 0
            while true {
                var k = i
                for c in [2 * i + 1, 2 * i + 2] where c < heap.count && sooner(heap[c], heap[k]) { k = c }
                guard k != i else { return top }
                heap.swapAt(i, k)
                i = k
            }
        }
        cost[start] = 0
        push((0, start))
        while !heap.isEmpty {
            let i = pop()
            if i == end { break }
            for dy in -1...1 { for dx in -1...1 where dx != 0 || dy != 0 {
                let x = i % squares.x + dx, y = i / squares.x + dy
                guard x >= 0, y >= 0, x < squares.x, y < squares.y else { continue }
                let j = y * squares.x + x, step = cost[i] + (dx != 0 && dy != 0 ? 1.41 : 1) * (free[j] || j == end ? 1 : 30)
                if step < cost[j] - 1e-4 { cost[j] = step; via[j] = i; push((step + simd_distance(middle(j), middle(end)) / Sea.square, j)) }
            } }
        }
        guard cost[end] < .infinity else { return [from, to] }
        var path = [from], i = via[end]
        while i >= 0, i != start { path.append(middle(i)); i = via[i] }
        path.append(to)
        var out = [from], at = 0
        while at < path.count - 1 {
            var k = path.count - 1
            while k > at + 1, !clear(path[at], path[k]) { k -= 1 }
            out.append(path[k])
            at = k
        }
        return out
    }
    /// From where to where, up and down through a place, the water is deep enough for ships side by side.
    func shores(_ p: SIMD2<Float>) -> (Float, Float) {
        var from = p.y, to = p.y
        while from > 34, depth(at: SIMD2(p.x, from - 8)) > draught * 1.8 { from -= 8 }
        while to < size.y - 34, depth(at: SIMD2(p.x, to + 8)) > draught * 1.8 { to += 8 }
        return (from, to)
    }
    package func inside(_ p: SIMD2<Float>, _ margin: Float = 0) -> Bool { p.x > margin && p.y > margin && p.x < size.x - margin && p.y < size.y - margin }
}
