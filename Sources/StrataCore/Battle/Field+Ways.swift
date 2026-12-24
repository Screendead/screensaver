import Foundation
import simd

// What the land means for men on foot: where they can go and how fast, the roads that join their camps, and what is worth holding.
extension Maker {
    /// A slope no man can climb, and what an 18-unit gate leaves between a place in its middle and its sides, in thirds of a cell.
    static let steep: Float = 0.85, gate: UInt16 = 14

    /// How far each cell is from the nearest for which `f` holds, in thirds of a cell.
    static func room(_ grid: SIMD2<Int>, _ f: (Int) -> Bool) -> Sheet<UInt16> {
        let wide = grid.x, n = grid.x * grid.y, d = Sheet<UInt16>(n, 9999)
        for y in 0..<grid.y { for x in 0..<wide {
            let c = y * wide + x
            if f(c) { d[c] = 0; continue }
            var v: UInt16 = 9999
            if x > 0 { v = min(v, d[c - 1] + 3) }
            if y > 0 { v = min(v, d[c - wide] + 3); if x > 0 { v = min(v, d[c - wide - 1] + 4) }; if x < wide - 1 { v = min(v, d[c - wide + 1] + 4) } }
            d[c] = v
        } }
        for y in stride(from: grid.y - 1, through: 0, by: -1) { for x in stride(from: wide - 1, through: 0, by: -1) {
            let c = y * wide + x
            var v = d[c]
            if x < wide - 1 { v = min(v, d[c + 1] + 3) }
            if y < grid.y - 1 { v = min(v, d[c + wide] + 3); if x > 0 { v = min(v, d[c + wide - 1] + 4) }; if x < wide - 1 { v = min(v, d[c + wide + 1] + 4) } }
            d[c] = v
        } }
        return d
    }

    /// How fast men cross each cell. Nothing small stands in their way, no gap is too narrow for a body of them, and with `last`, no ground is left that they cannot come to.
    func judge(last: Bool = false) {
        let h = h, going = going, shore = shore, lava = lava, works = works, cover = cover, bog = bog, bars = bars, wide = grid.x, high = grid.y, n = wide * high
        for y in 0..<high { for x in 0..<wide {
            let c = y * wide + x, w = works[c]
            let dx = h[x < wide - 1 ? c + 1 : c] - h[x > 0 ? c - 1 : c], dy = h[y < high - 1 ? c + wide : c] - h[y > 0 ? c - wide : c]
            let slope = (dx * dx + dy * dy).squareRoot() * (0.5 / Float(Field.cell)), k = slope * (1 / 0.55), climb = slope > Maker.steep ? 0 : 1 / (1 + k * k)
            var v = climb * (1 - 0.42 * cover[c]) * (1 - bog[c])
            switch w {
            case Work.deck: v = 1.05
            case Work.solid: v = 0
            case Work.ford: v = min(max(climb, 0.5), 1) * 0.45
            case Work.road: v = max(climb * 1.2, 0.5)
            default:
                if w == Work.ruin { v *= 0.7 }
                if shore[c] > 0 { v = h[c] > sea && (bars[c] < 0 || shore[c] < 3.4 && small(c)) ? 0.5 : 0 }
            }
            if lava[c] > -1, w != Work.road { v = 0 }
            going[c] = v
        } }
        let (lump, lumps) = pieces { going[$0] <= 0 }
        for c in 0..<n where lump[c] > 0 && lumps[Int(lump[c])] < 110 { going[c] = 0.32 }
        let near = Maker.room(grid) { going[$0] <= 0 }, open = Maker.room(grid) { near[$0] >= Maker.gate }
        for c in 0..<n where open[c] >= Maker.gate { going[c] = 0 }
        if last {
            let (field, fields) = pieces { going[$0] > 0 }
            var held = [Int](repeating: 0, count: fields.count)
            for camp in plan.camps { for k in -3...3 { held[Int(field[index(camp.at + camp.along * (Float(k) * camp.width / 8))])] += 1 } }
            held[0] = 0
            let main = Int32(held.firstIndex(of: held.max()!)!)
            for c in 0..<n where field[c] != main { going[c] = 0 }
        }
        free = Maker.room(grid) { going[$0] <= 0 }
    }
    /// Whether the water in a cell is a brook that men can wade: no water within reach is deep.
    @inline(__always) private func small(_ c: Int) -> Bool {
        let wide = grid.x, x = c % wide, y = c / wide
        for (dx, dy) in [(-2, 0), (2, 0), (0, -2), (0, 2)] {
            let u = x + dx, v = y + dy
            if u >= 0, v >= 0, u < wide, v < grid.y, shore[v * wide + u] >= 3.4 { return false }
        }
        return true
    }
    /// The ways of a body of men, not of one man: over ground with 9 units free on every side.
    static func slim(_ size: SIMD2<Int>, _ grid: SIMD2<Int>, _ going: (Int) -> Float) -> Ways {
        let near = room(grid) { going($0) <= 0 }
        return Ways(size: size, grid: grid, going: (0..<(grid.x * grid.y)).map { near[$0] >= gate ? going($0) : 0 })
    }

    /// Where a camp still has rough ground in it, or ground cut off from its middle, the land is eased towards the plane that fits it best.
    func level(again: Bool = true) {
        let h = h, c2 = Float(Field.cell)
        var eased = false
        let (piece, _) = pieces { going[$0] > 0 }
        for camp in plan.camps.prefix(plan.sides) {
            var count: Float = 0, open: Float = 0, sum = SIMD3<Float>(), z: Float = 0, xx: Float = 0, yy: Float = 0
            func each(_ step: Float, _ f: (Int, Float, Float) -> Void) {
                for y in stride(from: -camp.depth / 2 + 4, through: camp.depth / 2, by: step) { for x in stride(from: -camp.width / 2 + 4, through: camp.width / 2, by: step) { f(index(camp.at + camp.along * x + camp.face * y), x, y) } }
            }
            let home = piece[index(camp.at)]
            each(10) { c, x, y in count += 1; if going[c] > 0.62 || works[c] == Work.ruin, piece[c] == home { open += 1 }; z += h[c]; sum += SIMD3(x * h[c], y * h[c], 0); xx += x * x; yy += y * y }
            guard open / count < 0.93 else { continue }
            eased = true
            let mean = z / count, lean = simd_clamp(SIMD2(sum.x / xx, sum.y / yy), SIMD2(-0.2, -0.2), SIMD2(0.2, 0.2)), far = simd_length(SIMD2(camp.width, camp.depth)) / 2 + 60
            let low = simd_max((camp.at - far) / c2, .zero), high = simd_min((camp.at + far) / c2, SIMD2<Float>(grid &- 1))
            for y in Int(low.y)...Int(high.y) { for x in Int(low.x)...Int(high.x) {
                let p = spot(x, y), c = y * grid.x + x, m = 1 - swell(-10, 46, camp.off(p) + 14 * noise.at(p / 40))
                guard m > 0 else { continue }
                let o = p - camp.at, flat = max(mean + lean.x * simd_dot(o, camp.along) + lean.y * simd_dot(o, camp.face), sea + 3)
                if shore[c] > 0, sea > -.infinity || shore[c] < 3.4 { continue }
                h[c] += (flat + 0.18 * (h[c] - flat) - h[c]) * m
            } }
        }
        guard eased else { return }
        ease()
        judge()
        if again { level(again: false) }
    }

    // MARK: roads

    /// How far apart two ways must be to count as two.
    static func apart(_ size: SIMD2<Int>) -> Float { 96 * min(Float(min(size.x, size.y)) / 1120, 1) }

    /// Roads from one seat to the other, through the battle's middle and round a wing, over, across or through whatever is in their way; the other way
    /// round is left to the woods. Then what else it takes for every army to have two ways to every other.
    func connect() {
        let camps = Array(plan.camps.prefix(plan.sides)), apart = Maker.apart(size), u = extent.x / 1728
        var d = Dice(seed, 13)
        func forced() -> Ways {
            Ways(size: size, grid: grid, going: (0..<going.count).map { c in
                going[c] > 0 ? (free[c] >= Maker.gate ? going[c] : 0.1) : works[c] == Work.solid ? 0.012 : lava[c] > -1 ? 0.015 : shore[c] > 0 ? (h[c] <= sea ? 0.045 : 0.03) : 0.05
            })
        }
        let over = forced()
        func way(_ stops: [SIMD2<Float>]) -> [SIMD2<Float>] {
            var way = [stops[0]]
            for i in 1..<stops.count { way += over.way(from: way.last!, down: over.distances(to: [stops[i]])) }
            return way
        }
        func road(_ stops: [SIMD2<Float>]) { let way = way(stops); if way.count > 4 { carve(way, road: true, &d) } }
        /// From the first seat to the second by the places given, from whichever end they are.
        func round(_ stops: [SIMD2<Float>]) -> [SIMD2<Float>] {
            let (a, b) = (camps[0].seat, camps[1].seat)
            return [a] + (simd_distance(stops[0], a) < simd_distance(stops[0], b) ? stops : stops.reversed()) + [b]
        }
        if plan.sides == 2 {
            let (a, b) = (camps[0].seat, camps[1].seat)
            road([a, plan.world(SIMD2(0, simd_dot((a + b) / 2 - plan.mid, plan.cross) + d.uniform(-90, 90) * u)), b])
            if d.uniform() < 0.8 { road(round(plan.rounds[1])) }
        } else {
            for i in camps.indices { road([camps[i].seat, plan.mid + SIMD2(d.uniform(-40, 40), d.uniform(-40, 40)) * u]) }
        }
        ease()
        judge()
        if plan.sides == 2 { plant(way(round(plan.rounds[0]))) }
        else if let hidden = lanes(camps[0].seat, camps[1].seat).filter({ $0.count > 6 }).max(by: { off($0) < off($1) }) { plant(hidden) }
        level()
        for margin: Float in [1.35, 1.15, 1.6, 1.05, 2, 1.25] {
            let ways = Ways(size: size, grid: grid, going: (0..<going.count).map { free[$0] >= Maker.gate ? going[$0] : 0 })
            var missing: [[SIMD2<Float>]] = [], over: Ways?
            for i in camps.indices { for j in 0..<i {
                let r = ways.routes(from: camps[i], to: camps[j], apart: apart)
                guard r.count < 2 else { continue }
                if over == nil { over = forced() }
                let shut = r.first.map { ways.shut(near: $0, apart * margin, but: [camps[i], camps[j]], door: apart * 0.3) }
                let way = over!.way(from: camps[i].at, down: over!.distances(to: [camps[j].at], shut: shut))
                if way.count > 1 { missing.append([camps[i].at] + way) }
            } }
            guard !missing.isEmpty else { break }
            for way in missing { carve(way, road: false, &d) }
            ease()
            judge()
        }
        judge(last: true)
        ways = Ways(size: size, grid: grid, going: going.list)
    }
    /// The ways for a corps from one seat to another that lie well apart in the battle's middle.
    func lanes(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> [[SIMD2<Float>]] { Field.lanes(a, b, size, Field.roads(size, grid, free: free) { self.going[$0] }) }
    /// How far a way strays from the middle of the field.
    private func off(_ way: [SIMD2<Float>]) -> Float { way.reduce(0) { max($0, simd_distance($1, extent / 2)) } + 0.5 * simd_distance(way[way.count / 2], extent / 2) }
    /// Woods along a way, so that what goes along it is not seen: over all of it but its ends.
    private func plant(_ way: [SIMD2<Float>]) {
        let u = extent.x / 1728, wide = 84 * u, seats = plan.camps.prefix(plan.sides)
        for i in stride(from: way.count / 10, to: way.count * 9 / 10, by: 2) {
            along(way[i], way[min(i + 2, way.count - 1)], wide) { c, d, _ in
                let p = SIMD2((Float(c % self.grid.x) + 0.5) * 2, (Float(c / self.grid.x) + 0.5) * 2)
                guard self.shore[c] < -2, self.works[c] == Work.none, seats.allSatisfy({ simd_distance($0.seat, p) > 110 * u && $0.off(p) > 0 }) else { return }
                self.cover[c] = max(self.cover[c], 0.85 * swell(-0.62, -0.2, self.noise.fractal(p / 46 + 330, 2) - 0.5 * swell(0.6, 1, d / wide)))
            }
        }
    }

    /// Makes a way passable to a body of men from end to end: a cutting where it climbs too steeply, a bridge or a ford over a river, a causeway through
    /// standing water, a gate in a wall.
    func carve(_ way: [SIMD2<Float>], road: Bool, _ d: inout Dice) {
        // Rounded off, but not into anything that it went round.
        var line = Field.Stream(course: way, half: way.map { _ in 0 }).even(8).course
        for _ in 0..<24 {
            for i in 1..<max(line.count - 1, 1) {
                let to = line[i] * 0.5 + (line[i - 1] + line[i + 1]) * 0.25
                if going[index(to)] > 0 || going[index(line[i])] <= 0 { line[i] = to }
            }
        }
        guard line.count > 3 else { return }
        let n = line.count, h = h, wide: Float = 17
        // Where men could pass but not a body of them, it is made wider.
        let tight = line.map { free[index($0)] < Maker.gate + 4 }
        let around = (0..<16).map { let a = Float($0) * .pi / 8; return SIMD2(cos(a), sin(a)) * 10 }
        func beside(_ p: SIMD2<Float>, _ f: (Int) -> Bool) -> Bool { around.contains { f(index(simd_clamp(p + $0, .zero, extent - 1))) } }
        let solid = line.map { p in works[index(p)] == Work.solid || !road && free[index(p)] < Maker.gate && beside(p) { works[$0] == Work.solid } }
        let walled = (0..<n).map { i in solid[max(i - 3, 0)...min(i + 3, n - 1)].contains(true) }
        let deep = zip(line, tight).map { p, tight -> Bool in
            let c = index(p)
            return shore[c] > (tight && beside(p) { shore[$0] > (h[$0] <= sea ? 0 : 3.4) } ? -13 : 0) && works[c] != Work.deck && (works[c] != Work.road || tight && sea > -.infinity)
                && (going[c] <= 0 || shore[c] > 3.4 || tight) && (shore[c] <= 0 || h[c] <= sea || !small(c))
        }

        // Water first: each run of it, with what little land lies between two.
        var spans: [(Int, Int)] = [], i = 0
        while i < n {
            guard deep[i] else { i += 1; continue }
            var j = i
            while let next = ((j + 1)..<min(j + 4, n)).first(where: { deep[$0] }) { j = next }
            var a = max(i - 1, 0), b = min(j + 1, n - 1)
            while a > 0, shore[index(line[a])] > -5, i - a < 5 { a -= 1 }
            while b < n - 1, shore[index(line[b])] > -5, b - j < 5 { b += 1 }
            spans.append((a, b))
            i = b + 1
        }
        var over = [Bool](repeating: false, count: n)
        for (a, b) in spans {
            let from = line[a], to = line[b], far = simd_distance(from, to), standing = (a...b).contains { h[index(line[$0])] <= sea }
            if standing {
                for k in a..<b { fill(line[k], line[k + 1], 22 + max(8 * noise.at(line[k] / 46), -3), shore, sea + 1.6) }
                let m = (a + b) / 2
                places.append(Field.Place(at: line[m], kind: .crossing, worth: min(0.5 + far / 400, 1)))
            } else {
                let ford = far < 60 && d.uniform() < 0.34, half: Float = ford ? 20 : 15
                along(from, to, half) { c, _, _ in
                    if self.works[c] == Work.solid, ford { return }
                    self.works[c] = ford ? Work.ford : Work.deck
                }
                strokes.append(Field.Stroke(a: from, b: to, width: half * 2 - 6, kind: ford ? .ford : .bridge))
                places.append(Field.Place(at: (from + to) / 2, kind: .crossing, worth: ford ? 0.6 : 0.8))
                for k in a...b { over[k] = true; line[k] = simd_mix(from, to, SIMD2(repeating: Float(k - a) / Float(max(b - a, 1)))) }
            }
        }
        for k in 0..<(n - 1) where lava[index(line[k])] > -3 { fill(line[k], line[k + 1], 22 + max(8 * noise.at(line[k] / 40), -3), lava, -.infinity) }

        // Then the climb: no steeper anywhere than men can march up.
        let grade: Float = 0.3 * 8
        var z = line.map { height($0) }
        for (a, b) in spans where over[a] { for k in a...b { z[k] = z[a] + (z[b] - z[a]) * Float(k - a) / Float(max(b - a, 1)) } }
        var up = z, down = z
        for i in 1..<n { up[i] = min(up[i], up[i - 1] + grade); down[i] = max(down[i], down[i - 1] - grade) }
        for i in stride(from: n - 2, through: 0, by: -1) { up[i] = min(up[i], up[i + 1] + grade); down[i] = max(down[i], down[i + 1] - grade) }
        if road, spans.isEmpty { places.append(Field.Place(at: line[n / 2], kind: .pass, worth: 0.3)) }
        let level = zip(up, down).map { $0 * 0.8 + $1 * 0.2 }, cut = zip(level, z).map { abs($0 - $1) }
        // Where it is no trouble the land is left as it is.
        let work = cut.indices.map { i in let near = max(i - 5, 0)...min(i + 5, n - 1); return tight[near].contains(true) ? 1 : swell(1.5, 5, cut[near].max()!) }
        var pass = 0
        for i in 0..<n where !over[i] && cut[i] > 9 && cut[i] >= cut[pass] { pass = i }
        if cut[pass] > 9 { places.append(Field.Place(at: line[pass], kind: .pass, worth: 0.75)) }
        // Its sides are steep only where it is a road: where ways cross, one must not cut the other off.
        let side: Float = road ? 1.3 : 0.65
        for i in 0..<(n - 1) where !(over[i] && over[i + 1]) {
            let part = max(work[i], work[i + 1])
            guard part > 0 || walled[i] else { continue }
            along(line[i], line[i + 1], wide + 52) { c, d, t in
                let z = level[i] + (level[i + 1] - level[i]) * t, e = max(d - wide, 0) * side + max(d - wide - 36, 0) * 3, w = self.works[c]
                if w != Work.deck, self.shore[c] <= 0 || self.works[c] == Work.road { h[c] += (min(max(h[c], z - e), z + e) - h[c]) * part }
                if w == Work.solid, d < wide, walled[i] { self.works[c] = Work.none }
            }
        }
        // A bridge lies as high as the banks it joins now do.
        for (a, b) in spans where over[a] { along(line[a], line[b], 17) { c, _, t in if self.shore[c] < 0 { h[c] = level[a] + (level[b] - level[a]) * t } } }
        if walled.contains(true) { breach(line.indices.filter { walled[$0] }.map { line[$0] }, wide) }
        guard road else { return }
        var gone: Float = 0
        for i in 0..<(n - 1) {
            let far = simd_distance(line[i], line[i + 1])
            if !(over[i] && over[i + 1]), works[index(line[i])] != Work.deck {
                strokes.append(Field.Stroke(a: line[i], b: line[i + 1], width: 1, kind: .road, from: gone))
                along(line[i], line[i + 1], 7) { c, _, _ in if self.works[c] == Work.none { self.works[c] = Work.road } }
            }
            gone += far
        }
    }
    /// Land across water or lava, `half` a width either side of a line.
    private func fill(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ half: Float, _ wet: Sheet<Float>, _ z: Float) {
        along(a, b, half + 40) { c, d, _ in
            wet[c] = min(wet[c], d - half)
            if d < half { self.h[c] = max(self.h[c], z); self.works[c] = Work.road }
        }
    }
    /// Takes down walls and houses that stand within `half` a width of a line.
    private func breach(_ line: [SIMD2<Float>], _ half: Float) {
        var low = line[0], high = line[0]
        for p in line { low = simd_min(low, p); high = simd_max(high, p) }
        func off(_ p: SIMD2<Float>) -> Float { line.reduce(Float.infinity) { min($0, simd_distance_squared($1, p)) }.squareRoot() }
        strokes = strokes.flatMap { s -> [Field.Stroke] in
            guard s.kind == .wall || s.kind == .house || s.kind == .ruin else { return [s] }
            let l = simd_distance(s.a, s.b), a = simd_min(s.a, s.b), b = simd_max(s.a, s.b)
            guard b.x > low.x - half, b.y > low.y - half, a.x < high.x + half, a.y < high.y + half, off((s.a + s.b) / 2) < half + 6 + l / 2 else { return [s] }
            let n = max(Int(l / 3), 1)
            var kept: [Field.Stroke] = [], from: Int?
            for i in 0...n {
                let there = i < n && off(simd_mix(s.a, s.b, SIMD2(repeating: (Float(i) + 0.5) / Float(n)))) > half
                if there { from = from ?? i } else if let f = from {
                    kept.append(Field.Stroke(a: simd_mix(s.a, s.b, SIMD2(repeating: Float(f) / Float(n))), b: simd_mix(s.a, s.b, SIMD2(repeating: Float(i) / Float(n))), width: s.width, kind: s.kind))
                    from = nil
                }
            }
            return kept
        }
    }

    // MARK: what is worth holding

    /// The crossings, passes and towns found on the way, and the heights that command most, each on ground men can come to; the nearer the middle, the more they are worth.
    func rank() {
        guard let ways else { return }
        let stand = ways.stand, far = ways.distances(to: [plan.camps[0].at])
        var found = places
        let across = ways.squares.x, high = ways.squares.y, z = stand.map { $0.x < 0 ? -Float.infinity : height($0) }
        let ring = stride(from: Float(0), to: 2 * .pi, by: .pi / 8).flatMap { a in [70, 130].map { (r: Float) in SIMD2(cos(a), sin(a)) * r * max(reach, 0.6) } }
        var tops: [(Float, SIMD2<Float>)] = []
        for y in 1..<(high - 1) { for x in 1..<(across - 1) {
            let s = y * across + x
            guard z[s] > -.infinity, far[s] < .infinity, [s - 1, s + 1, s - across, s + across].allSatisfy({ z[$0] <= z[s] }) else { continue }
            let p = stand[s], over = z[s] - ring.reduce(Float(0)) { $0 + height(simd_clamp(p + $1, .zero, extent - 1)) } / Float(ring.count)
            if over > 6 { tops.append((over, p)) }
        } }
        for (over, p) in tops.sorted(by: { $0.0 > $1.0 }).prefix(24) { found.append(Field.Place(at: p, kind: .height, worth: min(0.35 + over / 60, 0.9))) }
        // First the narrowest place of every way, by whatever makes it narrow; then the rest, as they are worth.
        let u = extent.x / 1728, seats = plan.camps.prefix(plan.sides)
        let wide = Field.roads(size, grid, free: free) { self.going[$0] }, lanes = seats.indices.flatMap { i in (0..<i).flatMap { Field.lanes(seats[$0].seat, seats[i].seat, size, wide) } }
        var gates: [Field.Place] = []
        for way in lanes {
            let part = way[(way.count / 4)..<max(way.count * 3 / 4, way.count / 4 + 1)]
            if gates.contains(where: { g in way.contains { simd_distance($0, g.at) < 120 * u } }) { continue }
            guard let p = part.min(by: { free[index($0)] < free[index($1)] }) else { continue }
            if let near = found.filter({ $0.kind != .height }).min(by: { simd_distance($0.at, p) < simd_distance($1.at, p) }), part.contains(where: { simd_distance($0, near.at) < 60 * u }) {
                gates.append(Field.Place(at: near.at, kind: near.kind, worth: 1))
            } else { gates.append(Field.Place(at: p, kind: .pass, worth: 0.9)) }
        }
        var kept: [Field.Place] = [], heights = 0
        for (rank, some) in [gates, found.filter { $0.kind != .height }.sorted { $0.worth > $1.worth }, found.filter { $0.kind == .height }.sorted { $0.worth > $1.worth }].enumerated() {
            for var p in some {
                let s = ways.footing(p.at)
                guard kept.count < (rank == 1 ? 8 : 10), rank < 2 || heights < 3, far[s] < .infinity, simd_distance(stand[s], p.at) < 60 else { continue }
                if going[index(p.at)] <= 0 { p.at = stand[s] }
                guard seats.allSatisfy({ simd_distance($0.seat, p.at) > 120 * u }), rank == 0 || !kept.contains(where: { simd_distance($0.at, p.at) < 130 * u }) else { continue }
                let near = seats.map { simd_distance($0.seat, p.at) }.min()! / (420 * u)
                p.worth = min(max(p.worth * min(0.4 + 0.6 * near, 1), 0.1), 1)
                kept.append(p)
                if rank == 2 { heights += 1 }
            }
        }
        // A place that no one could stand on after all leaves its way without one.
        for way in lanes where !kept.contains(where: { p in way.contains { simd_distance($0, p.at) < 130 * u } }) {
            let p = Field.Place(at: way[way.count / 2], kind: .pass, worth: 0.8)
            if kept.count < 10 { kept.append(p) } else if let k = kept.lastIndex(where: { $0.kind == .height }) { kept[k] = p } else { kept[9] = p }
        }
        // On open ground there may be too few: then others along the ways.
        if kept.count < 6 {
            for part in [2, 5, 3, 4] { for way in lanes.prefix(3) where kept.count < 6 {
                let p = way[way.count * part / 7]
                if !kept.contains(where: { simd_distance($0.at, p) < 100 * u }), seats.allSatisfy({ simd_distance($0.seat, p) > 100 * u }) { kept.append(Field.Place(at: p, kind: .pass, worth: 0.4)) }
            } }
        }
        places = kept.sorted { $0.worth > $1.worth }
    }
}

extension Field {
    /// The ways for a body of men, not only one man, from one camp to another that stay well apart: two of them on any field, the shorter first.
    package func routes(_ i: Int, _ j: Int) -> [[SIMD2<Float>]] {
        Maker.slim(size, grid) { going[$0] }.routes(from: camps[i], to: camps[j], apart: Maker.apart(size))
    }

    /// The ways for a corps, 130 units wide at the least on a field 1728 across, from one army's seat to another's: up to three that lie 250 units and
    /// more from each other over the middle third, the shorter first.
    package func lanes(_ i: Int, _ j: Int) -> [[SIMD2<Float>]] {
        Field.lanes(camps[i].seat, camps[j].seat, size, Field.roads(size, grid, free: Maker.room(grid) { going[$0] <= 0 }) { going[$0] })
    }

    /// The way for a corps from one seat to another that shows itself least, in the woods or out of sight from the field's middle, and how much of it,
    /// but for its ends, is hidden.
    package func hidden(_ i: Int, _ j: Int) -> (way: [SIMD2<Float>], share: Float) {
        let middle = SIMD2<Float>(size) / 2, free = Maker.room(grid) { going[$0] <= 0 }, wide = size.x / Field.square
        let unseen = (0..<(wide * (size.y / Field.square))).map { s -> Bool in
            let p = (SIMD2(Float(s % wide), Float(s / wide)) + 0.5) * Float(Field.square)
            return cover[index(p)] > 0.35 || !clear(middle, p)
        }
        let ways = Field.roads(size, grid, free: free) { c in self.going[c] * (unseen[min(c / self.grid.x / 8, self.size.y / 16 - 1) * wide + min(c % self.grid.x / 8, wide - 1)] ? 1 : 0.05) }
        let way = ways.way(from: camps[i].seat, down: ways.distances(to: [camps[j].seat]))
        guard way.count > 8 else { return ([], 0) }
        let part = way[(way.count / 6)..<(way.count * 5 / 6)]
        return (way, Float(part.filter { unseen[ways.square($0)] }.count) / Float(part.count))
    }
    /// The ways of a corps, over ground with half its width free on either side.
    static func roads(_ size: SIMD2<Int>, _ grid: SIMD2<Int>, free: Sheet<UInt16>, _ going: (Int) -> Float) -> Ways {
        let cells = Int(Plan.lane / 2 * Float(size.x) / 1728 / Float(cell)), least = UInt16(3 * cells - 1)
        return Ways(size: size, grid: grid, going: (0..<(grid.x * grid.y)).map { c in
            let x = c % grid.x, y = c / grid.x
            return free[c] >= least && x >= cells - 1 && y >= cells - 1 && x <= grid.x - cells && y <= grid.y - cells ? going(c) : 0
        })
    }

    static func lanes(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ size: SIMD2<Int>, _ ways: Ways) -> [[SIMD2<Float>]] {
        let u = Float(size.x) / 1728, half = Plan.lane / 2 * u, squares = size / square
        let ab = b - a, l = simd_length_squared(ab), over = SIMD2(-ab.y, ab.x) / max(l.squareRoot(), 1), middle = (0..<(squares.x * squares.y)).filter { s in
            let t = simd_dot((SIMD2(Float(s % squares.x), Float(s / squares.x)) + 0.5) * Float(square) - a, ab) / l
            return t > 0.333 && t < 0.667
        }
        func shut(_ found: [[SIMD2<Float>]]) -> [Bool] {
            var shut = [Bool](repeating: false, count: ways.stand.count)
            let near = found.flatMap { $0.filter { let t = simd_dot($0 - a, ab) / l; return t > 0.31 && t < 0.69 } }, far = Plan.apart * u
            for s in middle { let q = ways.stand[s]; if q.x >= 0, near.contains(where: { simd_distance_squared($0, q) < far * far }) { shut[s] = true } }
            return shut
        }
        let goal = ways.footing(b), free = ways.distances(to: [b])
        func go(_ far: [Float], from p: SIMD2<Float>, to s: Int) -> [SIMD2<Float>]? { let w = ways.way(from: p, down: far); return w.last.map { ways.square($0) == s } == true ? w : nil }
        guard let first = go(free, from: a, to: goal) else { return [] }
        var best: [[SIMD2<Float>]] = []
        // The shortest way may lie where it leaves no room for two others: then one that leads through a place further to this side or that.
        for o: Float in [0, 0.001, -190, 190, -380, 380, -520, 520] {
            var found = [first]
            if o != 0 {
                let p = (a + b) / 2 + over * o * u
                guard p.min() > half, p.x < Float(size.x) - half, p.y < Float(size.y) - half else { continue }
                guard let there = go(ways.distances(to: [p]), from: a, to: ways.footing(p)), let on = go(free, from: p, to: goal) else { continue }
                found = [there + on]
            }
            while found.count < 3, let next = go(ways.distances(to: [b], shut: shut(found)), from: a, to: goal) { found.append(next) }
            if found.count > best.count { best = found }
            if best.count == 3 { break }
        }
        return best.sorted { $0.count < $1.count }
    }
}
