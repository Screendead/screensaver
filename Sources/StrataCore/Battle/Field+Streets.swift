import Foundation
import simd

/// A piece of ground with straight sides, its corners in order.
struct Lot {
    var corners: [SIMD2<Float>]
    var middle: SIMD2<Float> { corners.reduce(.zero, +) / Float(max(corners.count, 1)) }
    /// What lies further than `at` along `way`.
    func beyond(_ at: Float, _ way: SIMD2<Float>) -> Lot {
        var out: [SIMD2<Float>] = []
        for i in corners.indices {
            let a = corners[i], b = corners[(i + 1) % corners.count], x = simd_dot(a, way) - at, y = simd_dot(b, way) - at
            if x >= 0 { out.append(a) }
            if (x >= 0) != (y >= 0) { out.append(a + (b - a) * (x / (x - y))) }
        }
        return Lot(corners: out)
    }
    /// From where to where it reaches along a way.
    func reach(_ way: SIMD2<Float>) -> (Float, Float) { corners.reduce((Float.infinity, -Float.infinity)) { let x = simd_dot($1, way); return (min($0.0, x), max($0.1, x)) } }
    /// The way its longest side runs.
    var along: SIMD2<Float> {
        let i = corners.indices.max { side($0) < side($1) }!
        return simd_normalize(corners[(i + 1) % corners.count] - corners[i])
    }
    func side(_ i: Int) -> Float { simd_distance(corners[i], corners[(i + 1) % corners.count]) }
    /// Without a strip `by` wide along its edge.
    func inside(_ by: Float) -> Lot {
        let m = middle
        return corners.indices.reduce(self) { lot, i in
            guard side(i) > 0.5, lot.corners.count > 2 else { return lot }
            let d = simd_normalize(corners[(i + 1) % corners.count] - corners[i]), n = SIMD2(-d.y, d.x), into = simd_dot(m - corners[i], n) > 0 ? n : -n
            return lot.beyond(simd_dot(corners[i], into) + by, into)
        }
    }
    func holds(_ p: SIMD2<Float>) -> Bool {
        let m = middle
        return corners.indices.allSatisfy { i in
            let a = corners[i], b = corners[(i + 1) % corners.count], n = SIMD2(a.y - b.y, b.x - a.x)
            return simd_dot(p - a, n) * simd_dot(m - a, n) >= 0
        }
    }
}

// A city that is whole, until it is fought over.
extension Maker {
    /// A river along one side of the field and a railway along the other; between them a boulevard from one army to the other, with a square half way, and streets that part what
    /// is left again and again, each block with its houses round its yard. The later the age, the more slabs and towers stand among them.
    func streets(_ era: Era) {
        let u = extent.x / 1728, n = noise, far = extent.x / 2, high = extent.y / 2, flip: Float = dice.uniform() < 0.5 ? 1 : -1, new: Float = era == .worldWar ? 0 : era == .jets ? 0.35 : 0.55
        (plan.mid, plan.axis, plan.gap, plan.bars, plan.rounds) = (extent / 2, SIMD2(dice.uniform() < 0.5 ? 1 : -1, 0), 780 * u, [], [])
        begin { p in 20 + 13 * n.fractal(p / (620 * u), 2) }
        finer()
        finer()
        settle(2)
        plan.camps = [-1, 1].map { (e: Float) in
            Field.Camp(at: plan.world(SIMD2(e * (far - 350 * u), flip * dice.uniform(-20, 40) * u)), face: plan.axis * -e, width: 700 * u, depth: 400 * u, seat: plan.world(SIMD2(e * (far - 96 * u), dice.uniform(-0.1, 0.1) * extent.y)))
        }
        plan.camps += plan.camps
        tame()
        setting = Setting()

        // Everything leans a little, and no two of the great lines alike.
        func turned(_ a: Float) -> SIMD2<Float> { SIMD2(cos(a), sin(a)) }
        let lean = dice.uniform(0.02, 0.10) * (dice.uniform() < 0.5 ? 1 : -1), river = turned(lean + dice.uniform(-0.08, 0.08)), rail = turned(lean + dice.uniform(-0.03, 0.03)), avenue = turned(lean)
        func across(_ w: SIMD2<Float>) -> SIMD2<Float> { SIMD2(-w.y, w.x) }
        let low = extent / 2 + SIMD2(0, flip * high * dice.uniform(0.54, 0.62)), top = extent / 2 - SIMD2(0, flip * high * dice.uniform(0.66, 0.74)), deep = dice.uniform(25, 31) * u
        let whole = Lot(corners: [SIMD2(-60, -60), SIMD2(extent.x + 60, -60), SIMD2(extent.x + 60, extent.y + 60), SIMD2(-60, extent.y + 60)])

        // The river winds a little between its quays.
        var s = Field.Stream(course: [], half: [])
        for x in stride(from: -far * 1.15, through: far * 1.15, by: 6) { s.course.append(low + river * x + across(river) * (9 * u * sin(x / (170 * u) + lean * 40))); s.half.append(deep) }
        streams.append(s)
        lay(s, bank: 0.22)

        var blocks: [Lot] = [], roads: [(a: SIMD2<Float>, b: SIMD2<Float>, wide: Float)] = []
        /// Parts a piece of ground by a street: its middle a place, its way, how wide.
        func part(_ lot: Lot, _ at: SIMD2<Float>, _ way: SIMD2<Float>, _ wide: Float, street: Bool = true) -> [Lot] {
            let n = across(way), x = simd_dot(at, n)
            if street {
                let line = lot.beyond(x, n), ends = line.corners.filter { abs(simd_dot($0, n) - x) < 0.5 }.map { simd_dot($0, way) }
                if let a = ends.min(), let b = ends.max(), b - a > 20 { roads.append((way * a + n * x, way * b + n * x, wide)) }
            }
            return [lot.beyond(x + wide / 2, n), lot.beyond(-(x - wide / 2), -n)].filter { $0.corners.count > 2 }
        }
        func split(_ lot: Lot, _ depth: Int) {
            let way = lot.along, n = across(way), (a0, a1) = lot.reach(way), (b0, b1) = lot.reach(n), long = max(a1 - a0, b1 - b0), short = min(a1 - a0, b1 - b0)
            guard long > dice.uniform(165, 225) * u || short > 175 * u, long > 110 * u else { blocks.append(lot); return }
            let over = a1 - a0 >= b1 - b0, d = over ? n : way, t = dice.uniform(0.42, 0.58), at = way * (over ? a0 + (a1 - a0) * t : (a0 + a1) / 2) + n * (over ? (b0 + b1) / 2 : b0 + (b1 - b0) * t), turn = dice.uniform(-0.05, 0.05)
            for l in part(lot, at, SIMD2(d.x * cos(turn) - d.y * sin(turn), d.x * sin(turn) + d.y * cos(turn)), (depth < 2 ? dice.uniform(36, 44) : dice.uniform(25, 32)) * u) { split(l, depth + 1) }
        }
        // The far bank; the railway, with whatever lies behind it; and the town between.
        var town: [Lot] = []
        for bank in part(whole, low, river, 2 * (deep + 24 * u), street: false) {
            guard simd_dot(bank.middle - low, extent / 2 - low) > 0 else { split(bank, 1); continue }
            for l in part(bank, top, rail, 96 * u, street: false) { if simd_dot(l.middle - top, extent / 2 - top) > 0 { town.append(l) } else { split(l, 2) } }
        }
        for e: Float in [-1, 1] { let q = low + across(river) * (e * (deep + 14 * u)); roads.append((q - river * far * 1.1, q + river * far * 1.1, 20 * u)) }
        let centre = extent / 2 + SIMD2(dice.uniform(-70, 70) * u, simd_dot(low + top - extent, SIMD2(0, 1)) / 2 + dice.uniform(-24, 24) * u), boulevard = 62 * u
        let tracks = whole.beyond(simd_dot(top, across(rail)) - 48 * u, across(rail)).beyond(-simd_dot(top, across(rail)) - 48 * u, -across(rail))
        setting!.plots.append(Setting.Plot(corners: tracks.corners, kind: .rails))
        // The square, cut out of the four blocks where the boulevard is crossed.
        let half = SIMD2(dice.uniform(84, 104), dice.uniform(62, 76)) * u, square = Lot(corners: [SIMD2(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)].map { (c: SIMD2<Float>) in centre + avenue * (c.x * half.x) + across(avenue) * (c.y * half.y) })
        for l in town { for m in part(l, centre, avenue, boulevard) {
            for k in part(m, centre, across(avenue), 44 * u) { split(k, 0) }
        } }
        // A block that reaches into the square ends at its edge.
        blocks = blocks.map { lot in
            guard case let o = lot.middle - centre, case let q = SIMD2(simd_dot(o, avenue), simd_dot(o, across(avenue))), lot.corners.contains(where: square.holds) || lot.holds(square.corners[0]) || lot.holds(square.corners[1]) || lot.holds(square.corners[2]) || lot.holds(square.corners[3]) else { return lot }
            let x = lot.beyond(simd_dot(centre, avenue * (q.x > 0 ? 1 : -1)) + half.x, avenue * (q.x > 0 ? 1 : -1)), y = lot.beyond(simd_dot(centre, across(avenue) * (q.y > 0 ? 1 : -1)) + half.y, across(avenue) * (q.y > 0 ? 1 : -1))
            func area(_ l: Lot) -> Float { guard l.corners.count > 2 else { return 0 }; let r = l.reach(avenue), t = l.reach(across(avenue)); return (r.1 - r.0) * (t.1 - t.0) }
            return area(x) > area(y) ? x : y
        }.filter { $0.corners.count > 2 && $0.along.x.isFinite }
        setting!.plots.append(Setting.Plot(corners: square.corners, kind: .square))
        for i in square.corners.indices { setting!.lines.append(Setting.Line(a: square.corners[i], b: square.corners[(i + 1) % 4], width: 1, kind: .kerb)) }

        // What each block is: the armies' seats and a few others are parks; there is a church by the square, a factory by the river, a station by the railway.
        let seen = blocks.indices.filter { let m = blocks[$0].middle; return m.x > -60 && m.y > -60 && m.x < extent.x + 60 && m.y < extent.y + 60 }
        func nearest(_ p: SIMD2<Float>, but taken: [Int]) -> Int { seen.filter { !taken.contains($0) }.min { simd_distance(blocks[$0].middle, p) < simd_distance(blocks[$1].middle, p) }! }
        let seats = plan.camps.prefix(2).map { nearest($0.seat, but: []) }
        for (s, b) in seats.enumerated() { let m = blocks[b].middle; plan.camps[s].seat = SIMD2(min(max(m.x, 84 * u), extent.x - 84 * u), m.y); plan.camps[s + 2].seat = plan.camps[s].seat }
        let church = nearest(centre + across(avenue) * (flip * 130 * u) + avenue * 120 * u, but: seats), mill = nearest(extent / 2 + SIMD2(dice.uniform(0.2, 0.34) * extent.x * (dice.uniform() < 0.5 ? 1 : -1), 0) + (low - extent / 2) * 0.62, but: seats + [church])
        let gate = top + rail * simd_dot(centre - top, rail) + across(rail) * (simd_dot(extent / 2 - top, across(rail)) > 0 ? 62 * u : -62 * u)
        // The buildings that matter: by the bridges, on the square, before the station and at the two great crossings.
        let ends = [simd_dot(centre - low, river), dice.uniform(-0.62, -0.5) * far, dice.uniform(0.5, 0.62) * far], bank = across(river) * (simd_dot(centre - low, across(river)) > 0 ? deep + 20 * u : -deep - 20 * u)
        let spots: [(SIMD2<Float>, Setting.Keep.Kind)] = ends.map { (low + river * $0 + bank, .bridge) } + [(centre + avenue * half.x * 0.6, .square), (centre - avenue * half.x * 0.6, .square), (gate, .station), (centre + avenue * 270 * u, .crossroads), (centre - avenue * 270 * u, .crossroads)]
        var strong: [Int: (SIMD2<Float>, Setting.Keep.Kind)] = [:]
        for (p, kind) in spots {
            let free = seen.filter { b in !seats.contains(b) && b != church && b != mill && strong[b] == nil && blocks[b].middle.x > 60 && blocks[b].middle.x < extent.x - 60 && simd_dot(blocks[b].middle - low, bank) > 0 && simd_dot(blocks[b].middle - top, extent / 2 - top) > 0 }
            if let b = free.min(by: { simd_distance(blocks[$0].middle, p) < simd_distance(blocks[$1].middle, p) }), simd_distance(blocks[b].middle, p) < 210 * u { strong[b] = (p, kind) }
        }
        setting!.first = 0
        hall(gate + rail * dice.uniform(-40, 40) * u, rail, u)
        for b in seen {
            let lot = blocks[b], m = lot.middle, open = seats.contains(b), park = open || b != church && b != mill && dice.uniform() < 0.05
            setting!.plots.append(Setting.Plot(corners: lot.corners, kind: park ? .park : .yard))
            for i in lot.corners.indices { setting!.lines.append(Setting.Line(a: lot.corners[i], b: lot.corners[(i + 1) % lot.corners.count], width: 1, kind: .kerb)) }
            if park { each(lot) { c in self.cover[c] = open ? 0.12 : 0.5 }; continue }
            each(lot) { c in self.cover[c] = max(self.cover[c], 0.10) }
            if let (p, kind) = strong[b], keep(lot, p, kind, u, high: era != .worldWar) { continue }
            if b == mill { factory(lot.inside(6 * u), u); continue }
            if b == church {
                raise(m, lot.along, SIMD2(27, 10) * u, height: 46, .church, side: -1)
                each(lot) { c in if self.works[c] == Work.none { self.cover[c] = 0.45 } }
                continue
            }
            let modern = dice.uniform() < new + 0.35 * n.at(m / (300 * u) + 50)
            if modern { slabs(lot.inside(9 * u), u, high: era != .worldWar) } else { terrace(lot.inside(3.5 * u), u, brick: era == .worldWar) }
        }

        // Streets: smooth to walk on, with cars along their kerbs, trams in the boulevard and trees beside it.
        for (k, r) in roads.enumerated() {
            let long = simd_distance(r.a, r.b), way = (r.b - r.a) / max(long, 0.1), side = across(way), great = r.wide > 60 * u
            setting!.lines.append(Setting.Line(a: r.a, b: r.b, width: r.wide, kind: .street))
            along(r.a, r.b, r.wide / 2) { c, _, _ in if self.works[c] == Work.none, self.shore[c] < 0 { self.works[c] = Work.road } }
            if great { for e: Float in [-3.2, 3.2] { setting!.lines.append(Setting.Line(a: r.a + side * (e * u), b: r.b + side * (e * u), width: 1.4, kind: .tram)) } }
            if great || r.wide > 40 * u && k % 3 == 0 { for x in stride(from: Float(8), to: long - 8, by: 17 * u) { for e: Float in [-1, 1] {
                let p = r.a + way * x + side * (e * (r.wide / 2 - 11 * u))
                if !square.holds(p), dice.uniform() < 0.85 { planted.append(Field.Tree(at: p, size: dice.uniform(1.7, 2.6), shade: dice.uniform())) }
            } } }
            for e: Float in [-1, 1] {
                var x = dice.uniform(6, 20) * u
                while x < long - 14 * u {
                    let p = r.a + way * x + side * (e * (r.wide / 2 - (great ? 4 : 3.2) * u))
                    if dice.uniform() < (era == .worldWar ? 0.07 : 0.34), p.min() > 4, p.x < extent.x - 4, p.y < extent.y - 4, shore[index(p)] < -3, !square.holds(p) {
                        let bus = dice.uniform() < 0.04
                        setting!.cars.append(Piece(bus ? .bus : era == .worldWar && dice.uniform() < 0.4 ? .truck : .car, side: 4, at: p, head: way * -e))
                        x += bus ? 22 * u : 0
                    }
                    x += dice.uniform(12.5, 17) * u
                }
            }
        }
        for k in 0..<5 { let o = across(rail) * ((Float(k) - 2) * 13 * u); setting!.lines.append(Setting.Line(a: top + o - rail * far * 1.1, b: top + o + rail * far * 1.1, width: 3.6, kind: .rail)) }

        // The bridges: where the great cross street comes to the river, and one towards either end.
        for (k, x) in ends.enumerated() {
            let at = low + river * x, wide = (k == 0 ? 36 : 26) * u, reach = across(river) * (deep + 13 * u), z = max(height(at + reach), height(at - reach))
            along(at - reach, at + reach, wide / 2) { c, _, _ in self.works[c] = Work.deck; self.shore[c] = min(self.shore[c], -1); self.h[c] = z }
            strokes.append(Field.Stroke(a: at - reach, b: at + reach, width: wide, kind: .bridge))
            places.append(Field.Place(at: at, kind: .crossing, worth: k == 0 ? 0.9 : 0.6))
        }
        judge()
        // What houses do to whoever goes through them is told with the works.
        for c in 0..<going.count where works[c] == Work.ruin && going[c] > 0 { going[c] = 1 }
        places.append(Field.Place(at: centre, kind: .town, worth: 1))
        places.append(Field.Place(at: gate + across(rail) * (simd_dot(extent / 2 - top, across(rail)) > 0 ? 22 * u : -22 * u), kind: .town, worth: 0.9, name: ("STATION", "AT")))
        places.append(Field.Place(at: blocks[mill].middle, kind: .town, worth: 0.7, name: ("FACTORY", "AT")))
        for e: Float in [-1, 1] { places.append(Field.Place(at: centre + avenue * (e * 270 * u), kind: .crossing, worth: 0.5)) }
        ways = Ways(size: size, grid: grid, going: going.list)
    }

    private func each(_ lot: Lot, _ f: (Int) -> Void) {
        let low = simd_max(lot.corners.reduce(SIMD2(repeating: .infinity), simd_min), .zero), up = simd_min(lot.corners.reduce(SIMD2(repeating: -.infinity), simd_max), extent - 1)
        guard low.x < up.x, low.y < up.y else { return }
        for y in Int(low.y / 2)...Int(up.y / 2) { for x in Int(low.x / 2)...Int(up.x / 2) where lot.holds(SIMD2(Float(x) + 0.5, Float(y) + 0.5) * 2) { f(y * grid.x + x) } }
    }

    /// A great building at the edge of its block that looks at what it commands, a house against one end of it, and others behind its yard. False if there is no room for it.
    private func keep(_ lot: Lot, _ p: SIMD2<Float>, _ kind: Setting.Keep.Kind, _ u: Float, high: Bool) -> Bool {
        let m = lot.middle, sides = lot.corners.indices.filter { lot.side($0) > 78 * u }
        guard let i = sides.min(by: { simd_distance((lot.corners[$0] + lot.corners[($0 + 1) % lot.corners.count]) / 2, p) < simd_distance((lot.corners[$1] + lot.corners[($1 + 1) % lot.corners.count]) / 2, p) }) else { return false }
        let a = lot.corners[i], b = lot.corners[(i + 1) % lot.corners.count], way = simd_normalize(b - a), n = SIMD2(-way.y, way.x), into = simd_dot(m - a, n) > 0 ? n : -n, long = simd_distance(a, b)
        let half = SIMD2(min(46 * u, (long - 26 * u) / 2 - 3 * u), 19 * u), end: Float = dice.uniform() < 0.5 ? 1 : -1, at = a + way * (long / 2 - end * 12 * u) + into * (half.y + 3 * u), had = setting!.buildings.count
        raise(at, way, half, height: high ? 46 : 38, .flat, side: -1)
        guard setting!.buildings.count > had else { return false }
        // Next door.
        raise(at + way * end * (half.x + 11.6 * u) + into * -3 * u, way, SIMD2(11, 15) * u, height: 30, .gable, side: -1)
        setting!.keeps.append(Setting.Keep(house: had, at: at, way: way, front: -into, half: half, commands: p, kind: kind, rooms: max(Int((half.x / (9.2 * u)).rounded()), 3), beside: setting!.buildings.count > had + 1 ? had + 1 : nil, end: end))
        // The other sides of the yard.
        for j in lot.corners.indices where j != i && lot.side(j) > 40 * u {
            let c = lot.corners[j], d = lot.corners[(j + 1) % lot.corners.count], w = simd_normalize(d - c), q = SIMD2(-w.y, w.x), inward = simd_dot(m - c, q) > 0 ? q : -q
            var x = 16 * u
            while x < simd_distance(c, d) - 16 * u {
                let h = SIMD2(dice.uniform(11, 15), 12) * u, g = c + w * (x + h.x) + inward * (h.y + 3 * u)
                if abs(simd_dot(g - at, way)) > half.x + 42 * u || abs(simd_dot(g - at, into)) > half.y + 30 * u, lot.holds(g), !setting!.buildings.dropFirst(had).contains(where: { simd_distance($0.at, g) < 25 * u }) { raise(g, w, h, height: 27, .gable, side: -1) }
                x += 2 * h.x + 0.5 * u
            }
        }
        each(lot) { cell in if self.works[cell] == Work.none { self.cover[cell] = 0.3 } }
        return true
    }

    /// Houses wall to wall along the street, round a yard with sheds and trees in it.
    private func terrace(_ lot: Lot, _ u: Float, brick: Bool) {
        let m = lot.middle, deep = dice.uniform(25, 30) * u, count = lot.corners.count, storeys = Float(3 + dice.below(3))
        for i in 0..<count where lot.side(i) > 34 * u {
            let a = lot.corners[i], b = lot.corners[(i + 1) % count], way = simd_normalize(b - a), n = SIMD2(-way.y, way.x), into = simd_dot(m - a, n) > 0 ? n : -n, long = simd_distance(a, b)
            // Each side has the corner at its end; the next begins behind it.
            var x = lot.side((i + count - 1) % count) > 34 * u ? deep : 0
            while x < long - 12 * u {
                var w = dice.uniform(19, 38) * u
                if long - x - w < 14 * u { w = long - x }
                if dice.uniform() > 0.045 {
                    let d = (deep + dice.uniform(-2.5, 1.5) * u) / 2, at = a + way * (x + w / 2) + into * d
                    raise(at, way, SIMD2(w / 2 - 0.25, d), height: (storeys + Float(dice.below(2))) * 8, brick || dice.uniform() < 0.6 ? .gable : .flat, side: -1)
                }
                x += w
            }
        }
        let yard = lot.inside(deep + 8 * u)
        guard yard.corners.count > 2, case let (a, b) = yard.reach(yard.along), case let (c, d) = yard.reach(SIMD2(-yard.along.y, yard.along.x)), b - a > 26 * u, d - c > 22 * u else { return }
        let way = yard.along, n = SIMD2(-way.y, way.x)
        for _ in 0..<4 {
            let p = way * dice.uniform(a, b) + n * dice.uniform(c, d), half = SIMD2(dice.uniform(6, 13), dice.uniform(4.5, 7)) * u
            guard yard.inside(half.y).holds(p), !setting!.buildings.suffix(4).contains(where: { simd_distance($0.at, p) < simd_length($0.half) + half.x }) else { continue }
            raise(p, dice.uniform() < 0.5 ? way : n, half, height: 9, .flat, side: -1)
        }
        each(yard) { cell in if self.works[cell] == Work.none { self.cover[cell] = 0.32 } }
    }
    /// Long blocks of flats in rows, on grass, or a pair of towers.
    private func slabs(_ lot: Lot, _ u: Float, high: Bool) {
        guard lot.corners.count > 2 else { return }
        let way = lot.along, n = SIMD2(-way.y, way.x), (a, b) = lot.reach(way), (c, d) = lot.reach(n)
        each(lot) { cell in self.cover[cell] = 0.22 }
        if high, dice.uniform() < 0.34 {
            for x in stride(from: a + 34 * u, through: b - 30 * u, by: 78 * u) { let p = way * x + n * dice.uniform(c + (d - c) * 0.35, c + (d - c) * 0.65); if lot.inside(22 * u).holds(p) { raise(p, way, SIMD2(repeating: dice.uniform(19, 23) * u), height: Float(12 + dice.below(7)) * 7.5, .tower, side: -1) } }
            return
        }
        let rows = max(Int((d - c) / (64 * u)), 1), apart = (d - c) / Float(rows)
        for r in 0..<rows {
            let y = c + (Float(r) + 0.5) * apart, strip = lot.beyond(y - 13 * u, n).beyond(-(y + 13 * u), -n), (e, f) = strip.corners.count > 2 ? strip.reach(way) : (0, 0)
            var x = e + 12 * u
            while x < f - 40 * u { let w = min(dice.uniform(70, 128) * u, f - 10 * u - x); if w > 34 * u { raise(way * (x + w / 2) + n * y, way, SIMD2(w / 2, 12.5 * u), height: Float(5 + dice.below(5)) * 7.5, .flat, side: -1) }; x += w + 20 * u }
        }
    }
    /// Sheds under saw-toothed roofs, and a chimney.
    private func factory(_ lot: Lot, _ u: Float) {
        guard lot.corners.count > 2 else { return }
        let way = lot.along, n = SIMD2(-way.y, way.x), (a, b) = lot.reach(way), (c, d) = lot.reach(n), columns = max(Int((b - a) / (84 * u)), 1), rows = max(Int((d - c) / (60 * u)), 1)
        for i in 0..<columns { for j in 0..<rows {
            let half = SIMD2((b - a) / Float(columns), (d - c) / Float(rows)) / 2 - 7 * u, p = way * (a + (Float(i) + 0.5) * (b - a) / Float(columns)) + n * (c + (Float(j) + 0.5) * (d - c) / Float(rows))
            if lot.inside(min(half.x, half.y) * 0.7).holds(p) { raise(p, way, half, height: 26, .saw, side: -1) }
        } }
    }
    /// The station: a long hall beside the tracks, with a clock tower.
    private func hall(_ at: SIMD2<Float>, _ way: SIMD2<Float>, _ u: Float) {
        raise(at, way, SIMD2(88, 11) * u, height: 34, .hip, side: -1)
        for e: Float in [-1, 1] { raise(at + way * (e * 100 * u), way, SIMD2(12, 14) * u, height: 44, .hip, side: -1) }
    }
}
