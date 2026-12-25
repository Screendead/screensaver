import Foundation
import simd

/// A place worth taking, as whoever means to take it or to hold it knows it: its outer wall stretch by stretch, the ward within it, and the keep.
package struct Stronghold {
    /// A stretch of wall between two corners: its pieces among the field's works, its middle, the way it looks, and how long it is. `gate`: the gate in it.
    package struct Stretch { package var works: Range<Int>, mid: SIMD2<Float>, out: SIMD2<Float>, long: Float, gate: Int? }
    /// Its middle, the way its besieger lies, and how far its outer wall is from its middle.
    package var at: SIMD2<Float>, out: SIMD2<Float>, reach: Float
    package var stretches: [Stretch] = [], inner: [Stretch] = []
    /// The corners of its outer wall, in order round it.
    package var corners: [SIMD2<Float>] = []
    /// The middle of the inner ward and how far its wall is from it; and the open ground before the keep, which whoever holds it fights to keep.
    package var ward: SIMD2<Float>, close: Float, keep: SIMD2<Float>
    /// Open ground within, where a company can stand ready without a house or a wall in its ranks, and the way it looks there: behind each gate and each part of the wall, and before the gate of the
    /// inner ward (`square`, the number of that one). Those he is likeliest to come at are first, and behind those there is room for another, `rear`.
    package struct Yard { package var at: SIMD2<Float>, out: SIMD2<Float>, rear: SIMD2<Float>? = nil }
    package var yards: [Yard] = [], square = 0
    /// Where stones and arrows are kept.
    package var store = SIMD2<Float>()
    /// The tower at the corner where each stretch begins, the drawbridge, and whether water lies before the walls.
    package var towers: [Int?] = [], bridge: Int?, moat = false

    /// How far outside a ring of corners a place is; below 0, how far inside.
    static func off(_ p: SIMD2<Float>, _ corners: [SIMD2<Float>]) -> Float {
        var near = Float.infinity, inside = false, j = corners.count - 1
        for i in corners.indices {
            let a = corners[i], b = corners[j], ab = b - a, t = min(max(simd_dot(p - a, ab) / simd_length_squared(ab), 0), 1)
            near = min(near, simd_distance_squared(p, a + ab * t))
            if (a.y > p.y) != (b.y > p.y), p.x < ab.x * (p.y - a.y) / ab.y + a.x { inside.toggle() }
            j = i
        }
        return near.squareRoot() * (inside ? -1 : 1)
    }
}

extension Landform {
    /// The country a siege's seed draws: what leaves room for a place and for those who sit down before it.
    init(siegeDrawnBy seed: UInt32) {
        let all: [Landform] = [.rivers, .lakes, .dunes, .ranges, .delta, .islands, .fjords, .mesas]
        var d = Dice(seed / UInt32(all.count), 9), deck = all
        for i in stride(from: deck.count - 1, to: 0, by: -1) { deck.swapAt(i, d.below(i + 1)) }
        self = deck[Int(seed % UInt32(all.count))]
    }
}

extension Maker {
    /// Builds the place about the second camp, as its age built: a mud-brick city on its mound, a walled city with its citadel, a castle behind its moat, a star
    /// fort. The first camp is whoever sits down before it, on the side where there is most room.
    func stronghold(_ era: Era) {
        var d = Dice(seed, 71)
        let u = min(extent.y / 1116, 1), star = era != .bronze && era != .antiquity && era != .medieval
        let reach = (era == .bronze ? 210 : era == .antiquity ? 190 : era == .medieval ? 180 : 200) * u * d.uniform(0.94, 1.06)
        let room = reach * (era == .antiquity ? 1.25 : 1.08) + 64
        let at = simd_clamp(plan.camps[1].at, SIMD2(repeating: room), extent - room), c = Float(Field.cell)
        // He lies where most of the ground before the walls is open and on the field.
        var out = SIMD2<Float>(1, 0), most: Float = -1
        for k in 0..<24 {
            let a = Float(k) * .pi / 12, way = SIMD2(cos(a), sin(a))
            var open: Float = 0
            for far in stride(from: reach + 40, through: reach + 330, by: 24) { for turn in stride(from: Float(-0.9), through: 0.9, by: 0.15) {
                let p = at + far * SIMD2(way.x * cos(turn) - way.y * sin(turn), way.x * sin(turn) + way.y * cos(turn))
                if p.x > 20, p.y > 20, p.x < extent.x - 20, p.y < extent.y - 20, going[index(p)] > 0.3 { open += 1 }
            } }
            open += 4 * simd_dot(way, simd_normalize(plan.camps[0].at - at))
            if open > most { (most, out) = (open, way) }
        }
        let side = SIMD2(-out.y, out.x)

        // Its corners, in order round it.
        var corners: [SIMD2<Float>] = []
        switch era {
        case .bronze:
            let n = 9 + d.below(3), turn = d.uniform(0, 1)
            for i in 0..<n { let a = (Float(i) + turn) / Float(n) * 2 * .pi; corners.append(at + reach * (0.9 + 0.12 * noise.at(SIMD2(cos(a), sin(a)) * 1.7 + 31)) * SIMD2(cos(a), sin(a))) }
        case .antiquity:
            // Four sides, their corners rounded off.
            let half = SIMD2(reach * d.uniform(1.1, 1.22), reach * d.uniform(0.8, 0.9)), cut = 0.18 * reach
            for (x, y) in [(1, 1), (-1, 1), (-1, -1), (1, -1)] as [(Float, Float)] {
                let p = [SIMD2(x * half.x, y * (half.y - cut)), SIMD2(x * (half.x - cut), y * half.y)]
                for q in x * y > 0 ? p : p.reversed() { corners.append(at + side * q.x + out * q.y) }
            }
        case .medieval:
            let n = 7 + d.below(3), turn = d.uniform(0, 1)
            for i in 0..<n { let a = (Float(i) + turn + d.uniform(-0.16, 0.16)) / Float(n) * 2 * .pi; corners.append(at + reach * d.uniform(0.82, 1.04) * SIMD2(cos(a), sin(a))) }
        default:
            // Each bastion: out of the curtain, along its flank to its shoulder, to its point, and back.
            let points = 5, step = 2 * Float.pi / Float(points), start = atan2(out.y, out.x) + step / 2
            for i in 0..<points { for (t, q) in [(-0.22, 0.64), (-0.25, 0.83), (0, 1), (0.25, 0.83), (0.22, 0.64)] as [(Float, Float)] {
                let a = start + step * (Float(i) + t)
                corners.append(at + reach * q * SIMD2(cos(a), sin(a)))
            } }
        }
        let count = corners.count
        func off(_ p: SIMD2<Float>) -> Float { Stronghold.off(p, corners) }

        // The ground: level within, cleared without; a mound and its glacis, a moat, or a dry ditch.
        let moat = era == .medieval && d.uniform() < 0.8, far = room + 60, low = simd_max((at - far) / c, .zero), high = simd_min((at + far) / c, SIMD2<Float>(grid &- 1))
        var sum: Float = 0, cells: Float = 0
        for y in Int(low.y)...Int(high.y) { for x in Int(low.x)...Int(high.x) where simd_distance(spot(x, y), at) < reach { sum += h[y * grid.x + x]; cells += 1 } }
        let level = max(sum / max(cells, 1), sea + 4)
        for y in Int(low.y)...Int(high.y) { for x in Int(low.x)...Int(high.x) {
            let p = spot(x, y), k = y * grid.x + x, o = off(p)
            guard o < 70 else { continue }
            let w = 1 - swell(34, 70, o)
            h[k] += (level + (era == .bronze ? 9 * (1 - swell(0, 30, o)) : 0) - h[k]) * w
            if o < 48 { (shore[k], lava[k], cover[k], works[k], bog[k]) = (min(shore[k], -min(48 - o, 64)), -64, 0, Work.none, 0); going[k] = o < 0 || era != .bronze ? 1 : 0.8 }
            cover[k] *= swell(40, 70, o)
            // A berm between the wall's foot and the water, wide enough to set a ladder on.
            if moat, o > 12, o < 28 { (shore[k], going[k]) = (min(o - 12, 28 - o), 0); h[k] = level - 3 }
            if star, o > 10, o < 26 { going[k] = 0.5; h[k] = level - 4 }
        } }
        strokes.removeAll { $0.kind != .road && off(($0.a + $0.b) / 2) < 72 }

        // The walls, piece by piece, each with its face outwards; towers at the corners; a gate towards whoever comes, and one behind.
        let thick: Float = era == .bronze ? 12 : 10, towered = era != .bronze
        var hold = Stronghold(at: at, out: out, reach: reach, ward: at, close: 0, keep: at, moat: moat)
        hold.corners = corners
        func wall(_ a: SIMD2<Float>, _ b: SIMD2<Float>, from middle: SIMD2<Float>, gate: Bool, thick: Float) -> Stronghold.Stretch {
            let ab = b - a, long = simd_length(ab), way = ab / long, face = simd_dot(SIMD2(-way.y, way.x), (a + b) / 2 - middle) > 0 ? SIMD2(-way.y, way.x) : SIMD2(way.y, -way.x)
            // Its face is on the left of the way a piece runs.
            let (p, q) = simd_dot(SIMD2(-way.y, way.x), face) > 0 ? (a, b) : (b, a), to = (q - p) / long, n = max(Int((long / 26).rounded()), 1), each = long / Float(n), first = built.count
            var door: Int?
            for i in 0..<n {
                let from = p + to * each * Float(i), end = from + to * each
                if gate, i == n / 2 {
                    // A gate 16 wide in the middle of its piece.
                    let m = (from + end) / 2
                    built.append(StrataCore.Work(.wall, from: from, to: m - to * 8, width: thick, side: 1))
                    door = built.count
                    built.append(StrataCore.Work(.gate, from: m - to * 8, to: m + to * 8, width: thick, side: 1))
                    built.append(StrataCore.Work(.wall, from: m + to * 8, to: end, width: thick, side: 1))
                } else { built.append(StrataCore.Work(.wall, from: from, to: end, width: thick, side: 1)) }
            }
            return Stronghold.Stretch(works: first..<built.count, mid: (a + b) / 2, out: face, long: long, gate: door)
        }
        // The main gate looks at whoever comes, a little aside; the other is behind.
        func facing(_ way: SIMD2<Float>, _ long: Float) -> Int {
            (0..<count).filter { simd_distance(corners[$0], corners[($0 + 1) % count]) > long && (!star || $0 % 5 == 4) }.max { a, b in
                func f(_ i: Int) -> Float { simd_dot(simd_normalize((corners[i] + corners[(i + 1) % count]) / 2 - at), way) }
                return f(a) < f(b)
            } ?? 0
        }
        let turn = d.uniform(0.35, 0.7) * (d.uniform() < 0.5 ? -1 : 1), front = facing(out * cos(turn) + side * sin(turn), 44), back = facing(-out, 44)
        for i in 0..<count { hold.stretches.append(wall(corners[i], corners[(i + 1) % count], from: at, gate: i == front || i == back && back != front, thick: thick)) }
        for i in 0..<count {
            let gated = hold.stretches[i].gate != nil || hold.stretches[(i + count - 1) % count].gate != nil
            guard towered || gated else { hold.towers.append(nil); continue }
            // A star fort's corners are its bastions' own; elsewhere a tower stands out from the wall.
            hold.towers.append(star ? nil : built.count)
            if !star { let p = corners[i] + simd_normalize(corners[i] - at) * 2; built.append(StrataCore.Work(.tower, from: p, to: p, width: era == .medieval ? 19 : 15, side: 1)) }
        }
        if era == .antiquity {
            // Towers along the walls too, a bowshot apart.
            for s in hold.stretches where s.long > 90 && s.gate == nil { for k in 1..<Int(s.long / 60) {
                let p = s.mid + SIMD2(-s.out.y, s.out.x) * (Float(k) / Float(Int(s.long / 60)) - 0.5) * s.long + s.out * 3
                built.append(StrataCore.Work(.tower, from: p, to: p, width: 13, side: 1))
            } }
        }
        if let g = hold.stretches[front].gate, moat || star {
            // A bridge over the ditch, which is up until its own side lets it down.
            let m = (built[g].a + built[g].b) / 2, face = hold.stretches[front].out
            hold.bridge = built.count
            var planks = StrataCore.Work(.bridge, from: m + face * 9, to: m + face * 31, width: 10, side: 1, stands: moat ? 0 : 1)
            planks.open = !moat
            built.append(planks)
        }
        if star {
            // A ravelin before each curtain that he can come at, and the covered way round it all.
            for i in stride(from: 4, to: count, by: 5) where simd_dot(hold.stretches[i].out, out) > 0.2 && i != front {
                let s = hold.stretches[i], tip = s.mid + s.out * reach * 0.42, across = SIMD2(-s.out.y, s.out.x) * s.long * 0.42
                for e in [across, -across] { _ = wall(s.mid + s.out * 30 + e, tip, from: s.mid, gate: false, thick: 8) }
            }
            for i in 0..<5 {
                let a = corners[i * 5 + 2], b = corners[(i * 5 + 7) % count], m = (a + b) / 2, pa = at + (a - at) * 1.27, pb = at + (b - at) * 1.27, pm = at + (m - at) * 1.45
                for (p, q) in [(pa, pm), (pm, pb)] { built.append(StrataCore.Work(.parapet, from: p, to: q, width: 3, side: 1)) }
            }
        }

        // The inner ward, behind, with its own gate towards the outer one; the keep at its back.
        let close = max(reach * (era == .antiquity ? 0.34 : 0.33), 44), ward = at - out * (era == .medieval || era == .bronze ? 0.2 : 0.34) * reach + side * (era == .antiquity ? 0.5 * reach : 0)
        let ring = era == .medieval || era == .bronze ? 7 : 4, spin = atan2(out.y, out.x) + .pi / Float(ring)
        let inner = (0..<ring).map { ward + close * SIMD2(cos(spin + Float($0) * 2 * .pi / Float(ring)), sin(spin + Float($0) * 2 * .pi / Float(ring))) }
        let door = (0..<ring).max { a, b in simd_dot((inner[a] + inner[(a + 1) % ring]) / 2 - ward, at + out * 20 - ward) < simd_dot((inner[b] + inner[(b + 1) % ring]) / 2 - ward, at + out * 20 - ward) }!
        for i in 0..<ring { hold.inner.append(wall(inner[i], inner[(i + 1) % ring], from: ward, gate: i == door, thick: 9)) }
        if era == .medieval { for p in inner { built.append(StrataCore.Work(.tower, from: p, to: p, width: 13, side: 1)) } }
        let tall = ward - simd_normalize(hold.inner[door].mid - ward) * close * 0.42
        built.append(StrataCore.Work(.tower, from: tall, to: tall, width: era == .medieval ? 30 : 24, side: 1))
        (hold.ward, hold.close, hold.keep) = (ward, close, ward + simd_normalize(hold.inner[door].mid - ward) * close * 0.3)

        // Room for those within to stand and to go: half as wide and as deep as a company, and some way from the wall, for its own men are there.
        let half = SIMD2<Float>(36, 20)
        func clear(_ p: SIMD2<Float>, wall: Float = 34) -> Bool { off(p) < -wall && Stronghold.off(p, inner) > half.y + 2 }
        func yard(_ p: SIMD2<Float>, _ out: SIMD2<Float>, _ depths: [Float]) {
            guard let at = depths.lazy.map({ p - out * $0 }).first(where: { q in clear(q) && hold.yards.allSatisfy { simd_distance($0.at, q) > 68 } }) else { return }
            hold.yards.append(Stronghold.Yard(at: at, out: out))
        }
        let byHim = hold.stretches.indices.sorted { simd_dot(hold.stretches[$0].out, out) > simd_dot(hold.stretches[$1].out, out) }
        if let s = byHim.first(where: { hold.stretches[$0].gate != nil }) { yard(hold.stretches[s].mid, hold.stretches[s].out, [72, 60, 48]) }
        if let s = byHim.first(where: { hold.stretches[$0].gate == nil }) { yard(hold.stretches[s].mid, hold.stretches[s].out, [50, 60, 44, 72]) }
        hold.square = hold.yards.count
        let before = hold.inner[door]
        hold.yards.append(Stronghold.Yard(at: before.mid + before.out * 40, out: before.out))
        for s in byHim {
            let w = hold.stretches[s], along = SIMD2(-w.out.y, w.out.x), n = max(Int((w.long / 115).rounded()), 1)
            for k in 0..<n { yard(w.mid + along * ((Float(k) + 0.5) / Float(n) - 0.5) * w.long, w.out, w.gate == nil ? [50, 60, 44, 72] : [72, 50, 44]) }
        }
        for k in 0..<min(hold.square, hold.yards.count) {
            let y = hold.yards[k], along = SIMD2(-y.out.y, y.out.x)
            let spots = [y.at - y.out * 48, y.at + along * 78, y.at - along * 78, y.at - y.out * 44 + along * 56, y.at - y.out * 44 - along * 56]
            hold.yards[k].rear = spots.first { p in clear(p) && hold.yards.indices.allSatisfy { simd_distance(hold.yards[$0].at, p) > ($0 == k ? 40 : 62) } }
        }
        let beside = SIMD2(-before.out.y, before.out.x)
        hold.store = [Float(1), -1].map { before.mid + before.out * 34 + beside * 66 * $0 }.first { p in off(p) < -30 && hold.yards.allSatisfy { simd_distance($0.at, p) > 40 } } ?? before.mid + before.out * 34 + beside * 52
        /// Whether a house there would stand in somebody's way.
        func trodden(_ p: SIMD2<Float>) -> Bool {
            simd_distance(p, hold.store) < 24 || hold.yards.contains { y in [y.at, y.rear].contains { q in q.map { abs(simd_dot(p - $0, y.out)) < half.y + 9 && abs(simd_dot(p - $0, SIMD2(-y.out.y, y.out.x))) < half.x + 9 } ?? false } }
        }

        // Houses along streets that run from the gates inwards, clear of the walls; outside a castle, its village.
        let lot: Float = era == .bronze ? 21 : 25
        func house(_ p: SIMD2<Float>, _ whose: Int) {
            let long = d.uniform(0.5, 0.74) * lot, wide = d.uniform(0.34, 0.46) * lot, way = d.uniform() < 0.5 ? out : side
            built.append(StrataCore.Work(.house, from: p - way * long / 2, to: p + way * long / 2, width: wide, side: whose))
        }
        let gates = hold.stretches.compactMap(\.gate).map { (built[$0].a + built[$0].b) / 2 }
        func street(_ p: SIMD2<Float>) -> Bool { gates.contains { g in let ab = hold.inner[door].mid - g, t = min(max(simd_dot(p - g, ab) / simd_length_squared(ab), 0), 1); return simd_distance(p, g + ab * t) < 15 } }
        for y in stride(from: -room, through: room, by: lot) { for x in stride(from: -room, through: room, by: lot) {
            let p = at + side * x + out * y + SIMD2(d.uniform(-2, 2), d.uniform(-2, 2))
            guard off(p) < -(lot * 0.7 + 14), simd_distance(p, ward) > close + lot * 0.7 + 6, simd_distance(p, at) > (era == .antiquity ? 34 : 20), !street(p), !trodden(p), d.uniform() < (era == .medieval || star ? 0.5 : 0.82) else { continue }
            house(p, 1)
        } }
        if era == .medieval, let g = gates.first {
            let face = hold.stretches[front].out
            for _ in 0..<14 { let p = g + face * d.uniform(70, 150) + SIMD2(-face.y, face.x) * d.uniform(18, 60) * (d.uniform() < 0.5 ? -1 : 1); if off(p) > 40, going[index(p)] > 0.5 { house(p, -1) } }
        }

        // Whoever holds it fights to keep the keep; whoever would take it sits down out of bowshot, with his own camp behind him.
        let lines = at + out * (reach + 300), seat = simd_clamp(at + out * (reach + 350), SIMD2(40, 40), extent - 40)
        plan.camps[1] = Field.Camp(at: at, face: out, width: 2 * reach, depth: 2 * reach, seat: hold.keep)
        plan.camps[0] = Field.Camp(at: simd_clamp(lines, SIMD2(60, 60), extent - 60), face: -out, width: 2.2 * reach + 300, depth: 120, seat: seat)
        places = []
        ways = Ways(size: size, grid: grid, going: going.list)
        self.hold = hold
    }
}
