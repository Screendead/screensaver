import Foundation
import simd

/// The ground a battle is fought over, made from its seed alone. A unit is a point of a 1728-point screen, across and up.
package struct Field {
    /// Units across a cell of the ground's own maps, and across a square of the staff's.
    package static let cell = 2, square = 16

    package let seed: UInt32, landform: Landform
    /// What it was made for.
    package internal(set) var engagement = Engagement(Wish(era: .powder, action: .battle), seed: 0)
    package let size: SIMD2<Int>, grid: SIMD2<Int>
    /// Of each cell, row by row: how high it lies, in units; how fast men cross it, 1 on open ground and 0 where none can; trees, 0 to 1,
    /// which hide and shelter; how deep it is under water, in units.
    package var height: [Float], going: [Float], cover: [Float], water: [Float]
    /// Of each cell, in units: how far inside water it is, below 0 on land, to 64 either way; and likewise lava, empty if there is none.
    package var shore: [Float], lava: [Float] = []
    /// What is drawn on it, and what is worth holding.
    package var strokes: [Stroke] = [], trees: [Tree] = [], places: [Place] = [], streams: [Stream] = []
    /// The way the wind blows.
    package var wind = SIMD2<Float>(1, 0)
    /// Where each side draws up. There are always four, the first two farthest apart.
    package var camps: [Camp] = []
    /// What a front or a city is made of beside its works.
    package var setting: Setting?
    package var ways: Ways
    /// What men have built on it from the first. And once anything is built (Field+Built.swift): the ground's own going, and of each cell, each of 255, how much of what is
    /// shot across it the works there stop, how they shelter whoever stands in it, how they hinder horse, and how high men stand on them, of 4 units.
    package var works: [Work] = [], bare: [Float] = [], built: [SIMD4<UInt8>] = []
    /// The going as the ways over the field take it: where men can go at all, as fast as the ground alone lets them, or a bridge.
    var firm: [Float] = []
    /// The place a siege is laid to.
    package var stronghold: Stronghold?

    package struct Stroke {
        package enum Kind: UInt32 { case road, bridge, ford, wall, house, ruin }
        package var a: SIMD2<Float>, b: SIMD2<Float>, width: Float, kind: Kind
        /// How far along its road it begins.
        package var from: Float = 0
        package init(a: SIMD2<Float>, b: SIMD2<Float>, width: Float, kind: Kind, from: Float = 0) { (self.a, self.b, self.width, self.kind, self.from) = (a, b, width, kind, from) }
    }
    /// Running water, or lava, from its head down: its middle, and half its width there.
    package struct Stream { package var course: [SIMD2<Float>], half: [Float], lava = false }
    package struct Tree { package var at: SIMD2<Float>, size: Float, shade: Float }
    package struct Place {
        package enum Kind: Int { case crossing, height, town, pass }
        package var at: SIMD2<Float>, kind: Kind
        /// 0 to 1: how much it commands.
        package var worth: Float
        /// What it is called, if its kind does not say it, and how one is there.
        package var name: (String, String)?
    }
    package struct Camp {
        package var at: SIMD2<Float>, face: SIMD2<Float>
        /// Along its front and back from it.
        package var width: Float, depth: Float
        /// What the army has at its back and fights to keep: firm open ground, clear all round, as far from the enemy as the land allows.
        package var seat = SIMD2<Float>()
        /// The way its width runs.
        package var along: SIMD2<Float> { SIMD2(-face.y, face.x) }
        /// How far outside its ground a place is, below 0 inside.
        package func off(_ p: SIMD2<Float>) -> Float {
            let d = SIMD2(abs(simd_dot(p - at, along)) - width / 2, abs(simd_dot(p - at, face)) - depth / 2)
            return simd_length(simd_max(d, .zero)) + min(max(d.x, d.y), 0)
        }
    }

    package func index(_ p: SIMD2<Float>) -> Int {
        let c = simd_clamp(SIMD2(whole: p) / Field.cell, .zero, grid &- 1)
        return c.y * grid.x + c.x
    }
    /// Between the middles of four cells.
    package func height(at p: SIMD2<Float>) -> Float {
        let q = simd_clamp(p / Float(Field.cell) - 0.5, .zero, SIMD2<Float>(grid &- 1)), i = simd_min(SIMD2(whole: q), grid &- 2), f = q - SIMD2<Float>(i)
        let a = i.y * grid.x + i.x, b = a + grid.x
        return simd_mix(simd_mix(height[a], height[a + 1], f.x), simd_mix(height[b], height[b + 1], f.x), f.y)
    }
    /// Whether a shot flies straight from one place to the other, from a man's height to a man's height.
    package func clear(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        guard setting == nil || unwalled(a, b) else { return false }
        let n = Int(simd_distance(a, b) / 12), from = height(at: a) + 2, to = height(at: b) + 2
        guard n > 1 else { return true }
        return (1..<n).allSatisfy { let t = Float($0) / Float(n); return height(at: simd_mix(a, b, SIMD2(repeating: t))) < simd_mix(from, to, t) }
    }
}

package enum Landform: String, CaseIterable, Codable {
    case rivers, ranges, mesas, islands, craters, volcano, city, fortress, dunes, fjords, basalt, delta, lakes

    /// Seeds in a row go through them all before any comes again.
    package init(drawnBy seed: UInt32) {
        let all = Landform.allCases, n = UInt32(all.count)
        var d = Dice(seed / n, 5), deck = all
        for i in stride(from: deck.count - 1, to: 0, by: -1) { deck.swapAt(i, d.below(i + 1)) }
        self = deck[Int(seed % n)]
    }
    package var title: String {
        switch self {
        case .rivers: return "Braided River"
        case .ranges: return "Mountain Passes"
        case .mesas: return "Canyonlands"
        case .islands: return "Archipelago"
        case .craters: return "Crater Field"
        case .volcano: return "Caldera"
        case .city: return "Ruined City"
        case .fortress: return "Star Fort"
        case .dunes: return "Dune Sea"
        case .fjords: return "Fjords"
        case .basalt: return "Broken Plates"
        case .delta: return "Great Delta"
        case .lakes: return "Lake Country"
        }
    }
}

/// The ways over a field: from square to square of the staff's map, where a body of men can go and how long it takes them.
package struct Ways {
    package let squares: SIMD2<Int>
    /// A place to stand in each square; x is below 0 if there is none.
    package internal(set) var stand: [SIMD2<Float>]
    /// To each of the eight neighbours, as many units of open ground as take as long to cross; infinite where there is no way.
    var cost: [Float]
    /// For each square, itself if men can stand in it, or the nearest where they can.
    var near: [Int32] = []
    static let steps = [SIMD2(1, 0), SIMD2(0, 1), SIMD2(-1, 0), SIMD2(0, -1), SIMD2(1, 1), SIMD2(-1, 1), SIMD2(-1, -1), SIMD2(1, -1)]

    init(size: SIMD2<Int>, grid: SIMD2<Int>, going: [Float]) {
        let squares = size / Field.square
        self.squares = squares
        var stand = [SIMD2<Float>](repeating: SIMD2(-1, -1), count: squares.x * squares.y), cost = [Float](repeating: .infinity, count: stand.count * 8)
        going.withUnsafeBufferPointer { going in
            for s in stand.indices { stand[s] = Ways.place(s, squares, grid, going) }
            // It takes as long there as back.
            for s in stand.indices where stand[s].x >= 0 {
                for i in [0, 1, 4, 5] {
                    let o = Ways.steps[i], x = s % squares.x + o.x, y = s / squares.x + o.y
                    guard x >= 0, y >= 0, x < squares.x, y < squares.y, case let t = y * squares.x + x, stand[t].x >= 0 else { continue }
                    cost[s * 8 + i] = Ways.straight(stand[s], stand[t], grid, going)
                    cost[t * 8 + i + 2] = cost[s * 8 + i]
                }
            }
        }
        self.stand = stand
        self.cost = cost
        reach()
    }
    /// Where men stand in a square: the open cell nearest its middle, with open ground on either side of it; x below 0 if there is none.
    static func place(_ s: Int, _ squares: SIMD2<Int>, _ grid: SIMD2<Int>, _ going: UnsafeBufferPointer<Float>) -> SIMD2<Float> {
        let k = Field.square / Field.cell, o = SIMD2(s % squares.x, s / squares.x) &* k, mid = Float(k) / 2 - 0.5
        var near = Float.infinity, stand = SIMD2<Float>(-1, -1)
        for y in 0..<k { for x in 0..<k {
            let u = Float(x) - mid, v = Float(y) - mid, d = u * u + v * v, cx = o.x + x, cy = o.y + y, c = cy * grid.x + cx
            guard d < near, going[c] > 0, going[cx > 0 ? c - 1 : c] > 0, going[cx < grid.x - 1 ? c + 1 : c] > 0, going[cy > 0 ? c - grid.x : c] > 0, going[cy < grid.y - 1 ? c + grid.x : c] > 0 else { continue }
            (stand, near) = (SIMD2(Float(cx) + 0.5, Float(cy) + 0.5) * Float(Field.cell), d)
        } }
        return stand
    }
    /// What it costs to go straight from one square's stand to the next one's.
    static func straight(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ grid: SIMD2<Int>, _ going: UnsafeBufferPointer<Float>) -> Float {
        let d = simd_distance(a, b), n = max(Int(d * 0.75), 1), step = (b - a) / Float(n)
        var sum: Float = 0
        for j in 0...n {
            let p = (a + step * Float(j)) * (1 / Float(Field.cell)), g = going[min(Int(p.y), grid.y - 1) * grid.x + min(Int(p.x), grid.x - 1)]
            guard g > 0 else { return .infinity }
            sum += 1 / g
        }
        return d * sum / Float(n + 1)
    }
    /// For every square with nowhere to stand, the nearest that has.
    mutating func reach() {
        var near = stand.indices.map { stand[$0].x >= 0 ? Int32($0) : -1 }, edge = near.indices.filter { near[$0] >= 0 }
        while !edge.isEmpty {
            var next: [Int] = []
            for s in edge { for o in Ways.steps {
                let x = s % squares.x + o.x, y = s / squares.x + o.y
                guard x >= 0, y >= 0, x < squares.x, y < squares.y, near[y * squares.x + x] < 0 else { continue }
                near[y * squares.x + x] = near[s]
                next.append(y * squares.x + x)
            } }
            edge = next
        }
        self.near = near
    }

    package func square(_ p: SIMD2<Float>) -> Int {
        let c = simd_clamp(SIMD2(whole: p) / Field.square, .zero, squares &- 1)
        return c.y * squares.x + c.x
    }
    /// The nearest square to `p` that men can stand in.
    package func footing(_ p: SIMD2<Float>) -> Int { let s = square(p), n = Int(near[s]); return n < 0 ? s : n }
    /// How far each square is from the places given, the way men must go; infinite where they cannot come from. No way goes into a square that is `shut`.
    package func distances(to places: [SIMD2<Float>], shut: [Bool]? = nil) -> [Float] {
        var far = [Float](repeating: .infinity, count: stand.count), heap: [(Float, Int32)] = []
        func push(_ d: Float, _ s: Int) {
            var i = heap.count
            heap.append((d, Int32(s)))
            while i > 0, heap[(i - 1) / 2].0 > heap[i].0 { heap.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 }
        }
        for p in places { let s = footing(p); far[s] = 0; push(0, s) }
        while let (d, s32) = heap.first {
            let last = heap.removeLast(), s = Int(s32)
            if !heap.isEmpty {
                heap[0] = last
                var i = 0
                while true {
                    var c = 2 * i + 1
                    guard c < heap.count else { break }
                    if c + 1 < heap.count, heap[c + 1].0 < heap[c].0 { c += 1 }
                    guard heap[c].0 < heap[i].0 else { break }
                    heap.swapAt(i, c)
                    i = c
                }
            }
            guard d <= far[s] else { continue }
            for i in 0..<8 where cost[s * 8 + i] < .infinity {
                let o = Ways.steps[i], q = s + o.y * squares.x + o.x, e = d + cost[s * 8 + i]
                if e < far[q], shut?[q] != true { far[q] = e; push(e, q) }
            }
        }
        return far
    }
    /// The way from `p` down a map of distances to where they are nothing, as places to pass; at most `most` of them.
    package func way(from p: SIMD2<Float>, down far: [Float], most: Int = .max) -> [SIMD2<Float>] {
        var s = footing(p), way: [SIMD2<Float>] = []
        while far[s] > 0, far[s] < .infinity, way.count < most {
            let c = (0..<8).filter { cost[s * 8 + $0] < .infinity }.map { s + Ways.steps[$0].y * squares.x + Ways.steps[$0].x }.min { far[$0] < far[$1] }
            guard let c, far[c] < far[s] else { break }
            s = c
            way.append(stand[s])
        }
        return way
    }
    /// Up to two ways from one camp to the other, the shorter first, that stay `apart` units from each other all the way between the camps.
    package func routes(from a: Field.Camp, to b: Field.Camp, apart: Float) -> [[SIMD2<Float>]] {
        let one = way(from: a.at, down: distances(to: [b.at]))
        guard let end = one.last, square(end) == footing(b.at) else { return [] }
        let two = way(from: a.at, down: distances(to: [b.at], shut: shut(near: one, apart, but: [a, b], door: apart * 0.4)))
        guard let end = two.last, square(end) == footing(b.at) else { return [one] }
        return [one, two]
    }
    /// The squares within `far` of a way, but for those in the camps it joins and within `door` of them.
    func shut(near way: [SIMD2<Float>], _ far: Float, but camps: [Field.Camp], door: Float) -> [Bool] {
        var shut = [Bool](repeating: false, count: stand.count)
        let r = Int((far / Float(Field.square)).rounded(.up))
        for p in way {
            let c = SIMD2(whole: p) / Field.square
            for y in max(c.y - r, 0)...min(c.y + r, squares.y - 1) { for x in max(c.x - r, 0)...min(c.x + r, squares.x - 1) {
                let q = (SIMD2(Float(x), Float(y)) + 0.5) * Float(Field.square)
                if simd_distance_squared(p, q) < far * far, !camps.contains(where: { $0.off(q) < door }) { shut[y * squares.x + x] = true }
            } }
        }
        return shut
    }
}
