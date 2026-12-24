import Foundation
import simd

/// The country as a general sees it: the ways from seat to seat, and the few spots on them that plans are made of. It is the same for every side.
final class Atlas {
    /// A way between two seats. `mouths` are where it comes out before each of them, and `gate` where it is narrowest between.
    struct Avenue { let ends: SIMD2<Int>, mouths: SIMD2<Int>, gate: Int }

    let sides: Int, squares: Int
    /// The seats first, in the order of the sides.
    private(set) var spots: [SIMD2<Float>] = [], avenues: [Avenue] = []
    /// How far every square is from each spot, the way men must go, and the next square on that way.
    private(set) var far: [UnsafeMutablePointer<Float>] = [], next: [UnsafeMutablePointer<Int32>] = []
    /// How wide the open ground is about each square, and where men stand in it.
    let room: UnsafeMutablePointer<Float>, stand: UnsafeMutablePointer<SIMD2<Float>>
    private let ways: Ways

    init(_ field: Field, sides: Int, router: Router) {
        (self.sides, ways, squares) = (sides, field.ways, field.ways.stand.count)
        stand = .allocate(capacity: squares)
        stand.initialize(from: ways.stand, count: squares)
        room = Atlas.room(ways)
        for s in 0..<sides { spot(field.camps[s].seat, router) }
        let dread = UnsafeMutablePointer<Float>.allocate(capacity: squares), down = UnsafeMutablePointer<Float>.allocate(capacity: squares), scale = Float(field.size.x) / 1728
        defer { dread.deallocate(); down.deallocate() }
        for a in 0..<sides { for b in (a + 1)..<max(sides, a + 1) {
            dread.update(repeating: 0, count: squares)
            var found: [[SIMD2<Float>]] = []
            for _ in 0..<(sides == 2 ? 5 : 3) where found.count < (sides == 2 ? 4 : 2) {
                router.distances(to: spots[b], into: down, dread: dread)
                let way = road(from: spots[a], down: down, router)
                guard way.count > 12 else { break }
                let mid = way[(way.count * 3 / 8)...(way.count * 5 / 8)]
                // A way is another only if it keeps well clear of those before it.
                if found.allSatisfy({ other in mid.reduce(Float(0)) { $0 + other.map { [p = $1] in simd_distance($0, p) }.min()! } / Float(mid.count) > 120 * scale }) { found.append(way) }
                shun(way, dread, 260 * scale)
            }
            for way in found { avenue(way, SIMD2(a, b), router, scale) }
        } }
    }
    deinit { for f in far { f.deallocate() }; for n in next { n.deallocate() }; room.deallocate(); stand.deallocate() }

    private func spot(_ p: SIMD2<Float>, _ router: Router) {
        let f = UnsafeMutablePointer<Float>.allocate(capacity: squares), n = UnsafeMutablePointer<Int32>.allocate(capacity: squares)
        router.distances(to: p, into: f)
        for s in 0..<squares { n[s] = Int32(ways.onward(s, f)) }
        spots.append(ways.stand[ways.footing(p)])
        far.append(f)
        next.append(n)
    }
    /// The square a counter at `p` stands in.
    func footing(_ p: SIMD2<Float>) -> Int { ways.footing(p) }
    /// All the way from a place down a map of distances.
    private func road(from p: SIMD2<Float>, down far: UnsafePointer<Float>, _ router: Router) -> [SIMD2<Float>] {
        var s = ways.footing(p), way = [ways.stand[s]]
        guard far[s] < .infinity else { return [] }
        while far[s] > 0, case let q = ways.onward(s, far), q != s { s = q; way.append(ways.stand[s]) }
        return way
    }
    /// Makes the squares about a way dear, but for its ends, so that the next one goes elsewhere.
    private func shun(_ way: [SIMD2<Float>], _ dread: UnsafeMutablePointer<Float>, _ reach: Float) {
        let r = Int(reach / Float(Field.square)) + 1, wide = ways.squares.x
        var near = [Float](repeating: .infinity, count: squares)
        for p in way[(way.count / 5)..<(way.count * 4 / 5)] {
            let c = SIMD2<Int>(p) / Field.square
            for y in max(c.y - r, 0)...min(c.y + r, ways.squares.y - 1) { for x in max(c.x - r, 0)...min(c.x + r, wide - 1) {
                near[y * wide + x] = min(near[y * wide + x], simd_distance_squared((SIMD2(Float(x), Float(y)) + 0.5) * Float(Field.square), p))
            } }
        }
        for s in 0..<squares where near[s] < reach * reach { dread[s] += 5 * (1 - near[s].squareRoot() / reach) }
    }
    private func avenue(_ way: [SIMD2<Float>], _ ends: SIMD2<Int>, _ router: Router, _ scale: Float) {
        let n = way.count, gate = (n * 38 / 100...n * 62 / 100).min { room[ways.square(way[$0])] < room[ways.square(way[$1])] }!
        func mouth(_ step: Int) -> Int {
            var i = gate, gone: Float = 0
            while gone < 180 * scale, i + step > n / 8, i + step < n - n / 8 { gone += simd_distance(way[i], way[i + step]); i += step }
            return i
        }
        let first = spots.count
        for i in [mouth(-1), gate, mouth(1)] { spot(way[i], router) }
        avenues.append(Avenue(ends: ends, mouths: SIMD2(first, first + 2), gate: first + 1))
    }

    /// Twice as far as it is to the nearest square no one can stand in, or to the edge of the field.
    private static func room(_ ways: Ways) -> UnsafeMutablePointer<Float> {
        let w = ways.squares.x, h = ways.squares.y, d = UnsafeMutablePointer<Float>.allocate(capacity: w * h)
        for y in 0..<h { for x in 0..<w { let s = y * w + x; d[s] = ways.stand[s].x < 0 ? 0 : Float(min(x, y, w - 1 - x, h - 1 - y)) + 1 } }
        for y in 0..<h { for x in 0..<w where y > 0 && x > 0 { let s = y * w + x; d[s] = min(d[s], d[s - 1] + 1, d[s - w] + 1, d[s - w - 1] + 1.4, x < w - 1 ? d[s - w + 1] + 1.4 : 999) } }
        for y in (0..<h).reversed() { for x in (0..<w).reversed() where y < h - 1 && x < w - 1 { let s = y * w + x; d[s] = min(d[s], d[s + 1] + 1, d[s + w] + 1, d[s + w + 1] + 1.4, x > 0 ? d[s + w - 1] + 1.4 : 999) } }
        for s in 0..<(w * h) { d[s] = max(d[s] * 2 - 1, 0) * Float(Field.square) }
        return d
    }
}

/// The ways between a side and an enemy, as that side sees them, from its left to its right.
struct Approach { let near: Int, gate: Int, beyond: Int, across: Float }

extension Atlas {
    func approaches(of side: Int, to foe: Int) -> [Approach] {
        let d = simd_normalize(spots[foe] - spots[side] + SIMD2(1e-3, 0)), right = SIMD2(-d.y, d.x)
        return avenues.compactMap { a in
            guard a.ends == SIMD2(side, foe) || a.ends == SIMD2(foe, side) else { return nil }
            let mine = a.ends.x == side
            return Approach(near: mine ? a.mouths.x : a.mouths.y, gate: a.gate, beyond: mine ? a.mouths.y : a.mouths.x, across: simd_dot(spots[a.gate] - spots[side], right))
        }.sorted { $0.across < $1.across }
    }
}

extension Ways {
    /// The next square from `s` down a map of distances; itself if there is none nearer.
    func onward(_ s: Int, _ far: UnsafePointer<Float>) -> Int {
        var best = far[s], next = s
        for k in 0..<8 where cost[s * 8 + k] < .infinity { let q = s + Ways.steps[k].y * squares.x + Ways.steps[k].x; if far[q] < best { best = far[q]; next = q } }
        return next
    }
}
