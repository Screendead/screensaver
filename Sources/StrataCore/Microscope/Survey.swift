import simd

package typealias Point = SIMD2<Double>

func ramp(_ x: Double, _ a: Double, _ b: Double) -> Double { min(max((x - a) / (b - a), 0), 1) }
/// Starts and ends with no speed and no acceleration.
func ease(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * x * (x * (x * 6 - 15) + 10) }

/// One look at the whole world: blocks of 4x4 grid cells (see Survey.metal), and the bodies in them.
package struct Survey {
    package static let block = 4
    package struct Block { package var matter: UInt8, dense: UInt8, firing: UInt8, food: UInt8, hx: UInt8, hy: UInt8, spare: UInt16 }
    package struct Body {
        package var at = Point(), area = 0.0            // grid cells
        package var long = 0.0, short = 0.0             // half-axes of the ellipse with the same spread
        package var nuclei = 0, hue = Point()
        package var stir = 0.0                          // how much it flashes and changes shape, over the last few seconds
        package var age = 0.0                           // seconds its places have held matter, at most 20
        package var first = 0
    }
    package let w: Int, h: Int, blocks: [Block]
    /// Each block's body, as an index into `bodies`, or -1.
    package let label: [Int32]
    package private(set) var bodies: [Body] = [], food = 0.0
    private var stir: [Float], age: [Float]

    package init(_ blocks: [Block], _ w: Int, _ h: Int, before: Survey?) {
        self.w = w; self.h = h; self.blocks = blocks
        label = Survey.label(w, h) { blocks[$0].matter > 45 }
        let hearts = Survey.label(w, h) { blocks[$0].dense > 51 }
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
            let dx = Double(Survey.nearest(x - o % w, w)), dy = Double(Survey.nearest(y - o / w, h))
            sum[l].n += 1; sum[l].m += m
            sum[l].p += m * Point(dx, dy)
            sum[l].xx += m * dx * dx; sum[l].xy += m * dx * dy; sum[l].yy += m * dy * dy
            sum[l].stir += Double(stir[i]); sum[l].age += Double(age[i])
            sum[l].hue += m * (Point(Double(b.hx), Double(b.hy)) / 127.5 - 1)
            if hearts[i] >= 0, seen.insert(Int64(l) << 32 | Int64(hearts[i])).inserted { bodies[l].nuclei += 1 }
        } }
        food /= Double(w * h)
        let side = Double(Survey.block)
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
        let x = Int((p.x / Double(Survey.block)).rounded(.down)) % w, y = Int((p.y / Double(Survey.block)).rounded(.down)) % h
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
