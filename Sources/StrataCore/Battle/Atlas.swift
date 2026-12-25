import Foundation
import simd

/// The country as a general sees it: the ways from seat to seat, and the few spots on them that plans are made of. It is the same for every side.
final class Atlas {
    /// A sector of the ground between two camps, or a way round it: a spot at each side's front, and one half way. `round`: which end it goes round, 0 for a sector.
    struct Avenue { let ends: SIMD2<Int>, mouths: SIMD2<Int>, gate: Int, round: Int }

    let sides: Int, squares: Int
    /// In a city, the ways of whatever has wheels or tracks, which keeps to the streets, and how far every square is from each spot by them.
    private(set) var streets: Ways?, byStreet: [UnsafeMutablePointer<Float>] = []
    /// The seats first, in the order of the sides.
    private(set) var spots: [SIMD2<Float>] = [], avenues: [Avenue] = []
    /// The places they were asked for at.
    private var asked: [SIMD2<Float>] = []
    /// How wide a corps may stand there.
    private(set) var breadth: [Float] = []
    /// How far every square is from each spot, the way men must go, and the next square on that way.
    private(set) var far: [UnsafeMutablePointer<Float>] = [], next: [UnsafeMutablePointer<Int32>] = []
    /// How wide the open ground is about each square, and where men stand in it.
    let room: UnsafeMutablePointer<Float>, stand: UnsafeMutablePointer<SIMD2<Float>>
    private let ways: Ways
    /// Whether anything flies in its age.
    let airy: Bool

    /// Between two camps their fronts are shared out in sectors, side by side; and at either end there may be a way round.
    init(_ field: Field, sides: Int, router: Router) {
        (self.sides, ways, squares, airy) = (sides, field.ways, field.ways.stand.count, Skies.over(field.engagement.era))
        stand = .allocate(capacity: squares)
        stand.initialize(from: ways.stand, count: squares)
        room = Atlas.room(ways)
        for s in 0..<sides { spot(field.camps[s].seat, router, breadth: 400) }
        let dread = UnsafeMutablePointer<Float>.allocate(capacity: squares), down = UnsafeMutablePointer<Float>.allocate(capacity: squares)
        defer { dread.deallocate(); down.deallocate() }
        for a in 0..<sides { for b in (a + 1)..<max(sides, a + 1) {
            let one = field.camps[a], two = field.camps[b], from = one.at + one.face * one.depth / 2, to = two.at + two.face * two.depth / 2
            let ahead = simd_normalize(to - from + SIMD2(1e-3, 0)), right = SIMD2(-ahead.y, ahead.x), wide = min(one.width * abs(simd_dot(one.along, right)), two.width * abs(simd_dot(two.along, right))) * 0.94
            let n = min(max(Int((wide / 320).rounded()), 1), 4), each = wide / Float(n)
            for k in 0..<n {
                let across = right * ((Float(k) + 0.5) * each - wide / 2), first = spots.count, straight = simd_distance(from, to)
                spot(from + across, router, breadth: each)
                spot((from + to) / 2 + across, router, breadth: each)
                spot(to + across, router, breadth: each)
                // Where a wall of rock or water lies across a sector it is none.
                guard far[first + 2][ways.footing(spots[first])] < 2 * straight + 160 else { (spots, asked, far, next, breadth) = (Array(spots.prefix(first)), Array(asked.prefix(first)), Array(far.prefix(first)), Array(next.prefix(first)), Array(breadth.prefix(first))); continue }
                avenues.append(Avenue(ends: SIMD2(a, b), mouths: SIMD2(first, first + 2), gate: first + 1, round: 0))
            }
            // In an open battle of any age but powder's, no way round one enemy leads over the ground of another.
            // Nor does one hug the edge of the field, where nobody can see what comes of it: it keeps a tenth of the field's breadth from it, or there is none.
            let open = !field.engagement.era.passed && field.setting == nil && field.stronghold == nil, others = open ? (0..<sides).filter { $0 != a && $0 != b }.map { field.camps[$0] } : []
            let brim = SIMD2<Float>(field.size) / 10
            func edge(_ p: SIMD2<Float>) -> Bool { open && (any(p .< brim) || any(p .> SIMD2<Float>(field.size) - brim)) }
            for side in [-1, 1] as [Float] {
                // Not through the middle, nor by the other end.
                let middle = (from + to) / 2
                for q in 0..<squares {
                    let d = stand[q] - middle, x = simd_dot(d, right) * side
                    dread[q] = others.contains { $0.off(stand[q]) < 240 } ? 80 : edge(stand[q]) ? 60 : abs(simd_dot(d, ahead)) > straight(from, to) / 2 + 330 || x > wide / 2 + 40 ? 0 : x < 0 ? 30 : 8
                }
                router.distances(to: spots[b], into: down, dread: dread)
                let way = road(from: spots[a], down: down)
                guard !way.contains(where: { p in others.contains { $0.off(p) < 200 } }), way.filter(edge).count * 8 < way.count else { continue }
                guard way.count > 12, let widest = way.indices.max(by: { simd_dot(way[$0] - middle, right) * side < simd_dot(way[$1] - middle, right) * side }), simd_dot(way[widest] - middle, right) * side > wide / 2 + 30 else { continue }
                func at(_ along: Float) -> Int { way.indices.min { abs(simd_dot(way[$0] - middle, ahead) - along) < abs(simd_dot(way[$1] - middle, ahead) - along) }! }
                let reach = straight(from, to) / 2 + 60, first = spots.count
                for along in [-reach, 0, reach] { spot(way[at(along)], router, breadth: 240) }
                avenues.append(Avenue(ends: SIMD2(a, b), mouths: SIMD2(first, first + 2), gate: first + 1, round: Int(side)))
            }
        } }
        if field.setting != nil { pave(field) }
    }
    private func pave(_ field: Field) {
        let g = Ways(size: field.size, grid: field.grid, going: zip(field.driven, field.bare.isEmpty ? field.going : field.bare).map { $0 ? $1 : 0 }), router = Router(g)
        streets = g
        for p in spots { let f = UnsafeMutablePointer<Float>.allocate(capacity: squares); router.distances(to: p, into: f); byStreet.append(f) }
    }
    /// The same spots and avenues, over ways that have changed since.
    init(_ old: Atlas, over ways: Ways, router: Router) {
        (sides, squares, self.ways, avenues, airy) = (old.sides, old.squares, ways, old.avenues, old.airy)
        stand = .allocate(capacity: squares)
        stand.initialize(from: ways.stand, count: squares)
        room = Atlas.room(ways)
        for (p, wide) in zip(old.asked, old.breadth) { spot(p, router, breadth: wide) }
        streets = old.streets
        for f in old.byStreet { let g = UnsafeMutablePointer<Float>.allocate(capacity: squares); g.update(from: f, count: squares); byStreet.append(g) }
    }
    deinit { for f in far + byStreet { f.deallocate() }; for n in next { n.deallocate() }; room.deallocate(); stand.deallocate() }

    private func straight(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { simd_distance(a, b) }
    private func spot(_ p: SIMD2<Float>, _ router: Router, breadth wide: Float) {
        let f = UnsafeMutablePointer<Float>.allocate(capacity: squares), n = UnsafeMutablePointer<Int32>.allocate(capacity: squares)
        router.distances(to: p, into: f)
        for s in 0..<squares { n[s] = Int32(ways.onward(s, f)) }
        spots.append(ways.stand[ways.footing(p)])
        asked.append(p)
        far.append(f)
        next.append(n)
        breadth.append(wide)
    }
    /// The square a counter at `p` stands in.
    func footing(_ p: SIMD2<Float>) -> Int { ways.footing(p) }
    /// All the way from a place down a map of distances.
    private func road(from p: SIMD2<Float>, down far: UnsafePointer<Float>) -> [SIMD2<Float>] {
        var s = ways.footing(p), way = [ways.stand[s]]
        guard far[s] < .infinity else { return [] }
        while far[s] > 0, case let q = ways.onward(s, far), q != s { s = q; way.append(ways.stand[s]) }
        return way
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

/// What lies between a side and an enemy, as that side sees it, from its left to its right.
struct Approach { let near: Int, gate: Int, beyond: Int, across: Float }

extension Atlas {
    private func views(of side: Int, to foe: Int) -> [(round: Int, way: Approach)] {
        let d = simd_normalize(spots[foe] - spots[side] + SIMD2(1e-3, 0)), right = SIMD2(-d.y, d.x)
        return avenues.compactMap { a in
            guard a.ends == SIMD2(side, foe) || a.ends == SIMD2(foe, side) else { return nil }
            let mine = a.ends.x == side
            return (a.round, Approach(near: mine ? a.mouths.x : a.mouths.y, gate: a.gate, beyond: mine ? a.mouths.y : a.mouths.x, across: simd_dot(spots[a.gate] - spots[side], right)))
        }
    }
    /// The sectors of the front; the ways round if there is nothing else.
    func approaches(of side: Int, to foe: Int) -> [Approach] {
        let all = views(of: side, to: foe), front = all.filter { $0.round == 0 }
        return (front.isEmpty ? all : front).map(\.way).sorted { $0.across < $1.across }
    }
    /// The way round the left end or the right.
    func round(_ left: Bool, of side: Int, to foe: Int) -> Approach? {
        let all = views(of: side, to: foe).filter { $0.round != 0 }.map(\.way)
        guard let w = all.min(by: { left ? $0.across < $1.across : $0.across > $1.across }) else { return nil }
        return all.count > 1 || (w.across < 0) == left ? w : nil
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
