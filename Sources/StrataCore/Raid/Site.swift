import simd

/// The place a raid goes into, on cells a metre across: somebody lives, works or stands guard here. Walls, doors, windows and fences lie on the edges between
/// cells, as thin as on an architect's plan. It is made again from its seed and never changes: what a raid does to it (doors, breaches, lamps) the raid keeps.
package final class Site {
    package enum Ground: UInt8 { case sand, grass, scrub, tarmac, concrete, gravel, water, deck, floor, tile, wood, rail }
    /// What lies on an edge. Walls, shut doors and the high wall round a yard stop eyes and shots; everything but `open` stops feet, though a team gets over
    /// a fence, a low wall and a high one, given time.
    package enum Edge { package static let open: UInt8 = 0, wall: UInt8 = 1, door: UInt8 = 2, window: UInt8 = 3, fence: UInt8 = 4, low: UInt8 = 5, high: UInt8 = 6 }
    package enum Use: UInt8 { case corridor, hall, barracks, mess, office, armoury, radio, store, plant, cells, stairs, garage, hut }
    package enum Theme: Int, CaseIterable { case compound, embassy, ship, villa, railyard, offices, island, chateau, battery }
    /// What the team has come for.
    package enum Aim: UInt8, Codable { case hostages, capture, papers, demolish }

    /// Cells from (x0, y0) up to but not (x1, y1).
    package struct Box {
        package var x0: Int, y0: Int, x1: Int, y1: Int
        package init(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) { (self.x0, self.y0, self.x1, self.y1) = (x0, y0, x1, y1) }
        package var w: Int { x1 - x0 }
        package var h: Int { y1 - y0 }
        package var mid: SIMD2<Float> { SIMD2(Float(x0 + x1), Float(y0 + y1)) / 2 }
        package func holds(_ p: SIMD2<Float>) -> Bool { p.x >= Float(x0) && p.y >= Float(y0) && p.x < Float(x1) && p.y < Float(y1) }
        func grown(_ by: Int) -> Box { Box(x0 - by, y0 - by, x1 + by, y1 + by) }
    }
    package struct Room { package var box: Box, use: Use, house: Int, doors: [Int] = [] }
    /// A door on the north or the west edge of `cell`, between room `a` (north or west of it) and `b`; -1 is out of doors.
    package struct Door {
        package var cell: SIMD2<Int>, north: Bool, a: Int, b: Int
        package var at: SIMD2<Float> { SIMD2<Float>(Float(cell.x), Float(cell.y)) + (north ? SIMD2(0.5, 0) : SIMD2(0, 0.5)) }
        /// The way through it, from a to b.
        package var through: SIMD2<Float> { north ? SIMD2(0, 1) : SIMD2(1, 0) }
        package func other(_ room: Int) -> Int { room == a ? b : a }
    }
    package struct Lamp { package var at: SIMD2<Float>, reach: Float }
    package struct Prop {
        package enum Kind: UInt32 { case crate, bed, table, desk, shelf, engine, tank, tree, wagon, dish, stairs, tower, hedge, pit }
        package var kind: Kind, a: SIMD2<Float>, b: SIMD2<Float>
    }
    /// A stroke of the plan. `found`: when in the survey it is drawn, 0 to 1.
    package struct Line { package var a: SIMD2<Float>, b: SIMD2<Float>, kind: UInt32, found: Float = 0 }
    package enum Stroke { package static let wall: UInt32 = 0, window: UInt32 = 1, fence: UInt32 = 2, low: UInt32 = 3, kerb: UInt32 = 4, prop: UInt32 = 5, rail: UInt32 = 6, shore: UInt32 = 7, contour: UInt32 = 8, lamp: UInt32 = 9, tree: UInt32 = 10 }
    /// One of the garrison as the night finds him: where, which way he looks, his round if he walks one, and the room he belongs to.
    package struct Post {
        package enum Duty: UInt8, Codable { case sentry, patrol, sleeper, idler, smoker, radioman, captor, gunner }
        package var duty: Duty, at: SIMD2<Float>, face: SIMD2<Float>, round: [SIMD2<Float>] = [], room = -1
    }

    package let seed: UInt32, theme: Theme, aim: Aim, w: Int, h: Int
    package var size: SIMD2<Float> { SIMD2(Float(w), Float(h)) }
    package internal(set) var ground: [Ground], north: [UInt8], west: [UInt8]
    /// The room each cell is in, or -1; and what stands in it: 1 something to crouch behind, 2 something nobody sees past.
    package internal(set) var room: [Int16], block: [UInt8]
    /// The door on each cell's north and west edge, or -1.
    package internal(set) var doorNorth: [Int16], doorWest: [Int16]
    package internal(set) var rooms: [Room] = [], doors: [Door] = [], lamps: [Lamp] = [], props: [Prop] = [], lines: [Line] = [], posts: [Post] = [], parked: [Piece] = []
    /// How brightly each cell is lit with the mains on, and by the night alone.
    package internal(set) var lit: [Float] = []
    package let night: Float = 0.06
    /// The room the team is after, or -1 if it stands in the open; where exactly; and how many are held there.
    package internal(set) var goal = -1, prize = SIMD2<Float>(), held = 0
    /// Where the mains can be cut, where the alarm is raised from, where help drives in and up to, where the team may come from (`rims`: where each such way crosses the picture's edge), wait to be fetched, and lie and watch.
    package internal(set) var mains: SIMD2<Float>?, radio = SIMD2<Float>(), road: [SIMD2<Float>] = [], ways: [SIMD2<Float>] = [], rims: [SIMD2<Float>] = [], lz = SIMD2<Float>(), perches: [SIMD2<Float>] = []
    /// Whether that road comes in by a gate: nobody has one on a quay.
    var gated: Bool { road.count > 2 && theme != .ship }
    package internal(set) var team = 12, odds: Float = 2.6, afloat = false
    /// A ship's hull, if there is one, and whether her bow is to the east: her side is drawn by her lines, not by the cells of her deck.
    var keel: Box?, keelFlip = false
    var houses = 0, hints: [Use?] = []

    init(seed: UInt32, theme: Theme, aim: Aim, w: Int, h: Int) {
        (self.seed, self.theme, self.aim, self.w, self.h) = (seed, theme, aim, w, h)
        ground = Array(repeating: .sand, count: w * h)
        (north, west, block) = (Array(repeating: Edge.open, count: w * h), Array(repeating: Edge.open, count: w * h), Array(repeating: 0, count: w * h))
        (room, doorNorth, doorWest) = (Array(repeating: -1, count: w * h), Array(repeating: -1, count: w * h), Array(repeating: -1, count: w * h))
    }

    @inline(__always) package func cell(_ p: SIMD2<Float>) -> Int { min(max(Int(p.y), 0), h - 1) * w + min(max(Int(p.x), 0), w - 1) }
    @inline(__always) package func within(_ p: SIMD2<Float>) -> Bool { p.x >= 0 && p.y >= 0 && p.x < Float(w) && p.y < Float(h) }
    package func roomAt(_ p: SIMD2<Float>) -> Int { within(p) ? Int(room[cell(p)]) : -1 }
    package func free(_ c: Int) -> Bool { block[c] == 0 && ground[c] != .water }

    /// How far from a towards b, 0 to 1, eyes or a shot get before something stops them: 1 if nothing does. `walk`: feet, which far less lets by.
    package func reach(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ north: [UInt8], _ west: [UInt8], walk: Bool = false) -> Float {
        var x = Int(a.x.rounded(.down)), y = Int(a.y.rounded(.down))
        let ex = Int(b.x.rounded(.down)), ey = Int(b.y.rounded(.down)), d = b - a, sx = d.x > 0 ? 1 : -1, sy = d.y > 0 ? 1 : -1
        let dx = d.x == 0 ? Float.infinity : abs(1 / d.x), dy = d.y == 0 ? Float.infinity : abs(1 / d.y)
        var tx = d.x == 0 ? Float.infinity : (d.x > 0 ? Float(x + 1) - a.x : a.x - Float(x)) * dx, ty = d.y == 0 ? Float.infinity : (d.y > 0 ? Float(y + 1) - a.y : a.y - Float(y)) * dy
        if x < 0 || y < 0 || x >= w || y >= h { return 0 }
        while x != ex || y != ey {
            let t = min(tx, ty), e: UInt8
            if t > 1 { return 1 }
            if tx < ty {
                let nx = x + sx
                if nx < 0 || nx >= w { return t }
                e = west[y * w + max(x, nx)]; x = nx; tx += dx
            } else {
                let ny = y + sy
                if ny < 0 || ny >= h { return t }
                e = north[max(y, ny) * w + x]; y = ny; ty += dy
            }
            if walk ? e != Edge.open : e == Edge.wall || e == Edge.door || e == Edge.high { return t }
            let stands = block[y * w + x]
            if walk ? stands != 0 || ground[y * w + x] == .water : stands == 2 && (x != ex || y != ey) { return t }
        }
        return 1
    }
    package func clear(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ north: [UInt8], _ west: [UInt8], walk: Bool = false) -> Bool { reach(a, b, north, west, walk: walk) >= 1 }
    /// Whether a man can walk straight from a to b, his shoulders included.
    func strolls(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ north: [UInt8], _ west: [UInt8]) -> Bool {
        let d = b - a, far = simd_length(d)
        if far < 1e-3 { return true }
        let side = SIMD2(-d.y, d.x) / far * 0.3
        return clear(a + side, b + side, north, west, walk: true) && clear(a - side, b - side, north, west, walk: true)
    }

    /// The way on foot from a to b, as the corners to turn at and b itself; empty if there is none. Shut doors are opened, at a price; `dear` is what each cell
    /// costs beside its length, for whoever would rather not be seen in it; `over`, what a fence or a yard's wall costs whoever has the means to cross one.
    package func way(from a: SIMD2<Float>, to b: SIMD2<Float>, _ north: [UInt8], _ west: [UInt8], dear: [Float]? = nil, door: Float = 3, over: Float? = nil) -> [SIMD2<Float>] {
        if strolls(a, b, north, west), dear == nil { return [b] }
        let start = cell(a), end = cell(b), ex = end % w, ey = end / w
        if start == end { return [b] }
        var cost = [Float](repeating: .infinity, count: w * h), from = [Int32](repeating: -1, count: w * h), heap: [(Float, Int32)] = [(0, Int32(start))]
        cost[start] = 0
        func pass(_ e: UInt8) -> Float? { e == Edge.open ? 0 : e == Edge.door ? door : e >= Edge.fence ? over : nil }
        // What it costs to step from cell (x, y) by (sx, sy), one of them 0; nil if something is in the way.
        func step(_ x: Int, _ y: Int, _ sx: Int, _ sy: Int) -> Float? {
            let nx = x + sx, ny = y + sy
            guard nx >= 0, ny >= 0, nx < w, ny < h, free(ny * w + nx) || ny * w + nx == end else { return nil }
            return pass(sx != 0 ? west[y * w + max(x, nx)] : north[max(y, ny) * w + x])
        }
        while !heap.isEmpty {
            // The nearest of those still open, off the top of the heap.
            let (f, at) = heap[0], last = heap.removeLast()
            if !heap.isEmpty {
                var i = 0
                while true {
                    var k = 2 * i + 1
                    if k >= heap.count { break }
                    if k + 1 < heap.count, heap[k + 1].0 < heap[k].0 { k += 1 }
                    if heap[k].0 >= last.0 { break }
                    heap[i] = heap[k]; i = k
                }
                heap[i] = last
            }
            let c = Int(at), x = c % w, y = c / w, hx = Float(abs(x - ex)), hy = Float(abs(y - ey))
            if c == end { break }
            if f > cost[c] + max(hx, hy) + 0.42 * min(hx, hy) + 1e-3 { continue }
            for k in 0..<8 {
                let sx = [1, -1, 0, 0, 1, 1, -1, -1][k], sy = [0, 0, 1, -1, 1, -1, 1, -1][k]
                var add: Float
                if k < 4 { guard let s = step(x, y, sx, sy) else { continue }; add = 1 + s }
                // Across a corner only where both ways round it are open, and no door is in it.
                else { guard step(x, y, sx, 0) == 0, step(x, y, 0, sy) == 0, step(x + sx, y, 0, sy) == 0, step(x, y + sy, sx, 0) == 0 else { continue }; add = 1.42 }
                let n = (y + sy) * w + x + sx
                if let dear { add += dear[n] }
                guard cost[c] + add < cost[n] else { continue }
                cost[n] = cost[c] + add
                from[n] = at
                let gx = Float(abs(x + sx - ex)), gy = Float(abs(y + sy - ey))
                heap.append((cost[n] + max(gx, gy) + 0.42 * min(gx, gy), Int32(n)))
                var i = heap.count - 1
                while i > 0, heap[(i - 1) / 2].0 > heap[i].0 { heap.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 }
            }
        }
        guard from[end] >= 0 else { return [] }
        var cells = [end]
        while let p = Optional(Int(from[cells.last!])), p >= 0 { cells.append(p) }
        var points = cells.reversed().map { SIMD2<Float>(Float($0 % w) + 0.5, Float($0 / w) + 0.5) }
        points[points.count - 1] = b
        // Pulled taut: from each corner straight to the farthest that can be walked to. A way chosen for its cover is left as it is found.
        var out: [SIMD2<Float>] = [], at = a, i = 1
        while i < points.count {
            var far = i
            if dear == nil { for k in stride(from: min(i + 24, points.count - 1), to: i, by: -1) where strolls(at, points[k], north, west) { far = k; break } }
            else { while far + 1 < points.count, simd_length_squared(points[far + 1] - points[far] - (points[far] - points[far - 1])) < 1e-4 { far += 1 } }
            out.append(points[far]); at = points[far]; i = far + 1
        }
        return out
    }

    /// The free cell nearest p that lies in room `r` (-1: out of doors): p itself, if it is in one.
    package func near(_ p: SIMD2<Float>, room r: Int) -> SIMD2<Float> {
        let x = min(max(Int(p.x), 1), w - 2), y = min(max(Int(p.y), 1), h - 2)
        for ring in 0..<7 { for dy in -ring...ring { for dx in -ring...ring where max(abs(dx), abs(dy)) == ring {
            let cx = x + dx, cy = y + dy
            guard cx >= 1, cy >= 1, cx < w - 1, cy < h - 1 else { continue }
            if Int(room[cy * w + cx]) == r, free(cy * w + cx) { return ring == 0 ? p : SIMD2(Float(cx) + 0.5, Float(cy) + 0.5) }
        } } }
        return p
    }
    /// The rooms to go through from one to another, both included, by the fewest doors; none of the `barred`.
    package func route(from a: Int, to b: Int, barred: [Int] = []) -> [Int] {
        var from = [Int](repeating: -2, count: rooms.count), wave = [a]
        from[a] = -1
        while !wave.isEmpty {
            let r = wave.removeFirst()
            for d in rooms[r].doors { let o = doors[d].other(r); if o >= 0, from[o] == -2, !barred.contains(o) { from[o] = r; wave.append(o) } }
        }
        guard from[b] != -2 else { return [] }
        var out = [b]
        while from[out[out.count - 1]] >= 0 { out.append(from[out[out.count - 1]]) }
        return out.reversed()
    }
    package func door(between a: Int, and b: Int) -> Int? { rooms[a].doors.first { doors[$0].other(a) == b } }

    /// The light of every lamp where nothing stands between, on a grid `per` to the metre: 0 to 1 and above, close under one.
    package func glow(per: Int) -> [Float] {
        var light = [Float](repeating: 0, count: w * h * per * per)
        for l in lamps {
            let r = Int(l.reach * Float(per)) + 1, cx = Int(l.at.x * Float(per)), cy = Int(l.at.y * Float(per))
            for y in max(cy - r, 0)..<min(cy + r + 1, h * per) { for x in max(cx - r, 0)..<min(cx + r + 1, w * per) {
                let p = (SIMD2(Float(x), Float(y)) + 0.5) / Float(per), d = simd_distance(p, l.at) / l.reach
                if d < 1, clear(l.at, p, north, west) { light[y * w * per + x] += (1 - d) * (1 - d) * 1.4 }
            } }
        }
        return light
    }
}
