import Foundation
import simd

// Two armies that have dug themselves in.
extension Maker {
    /// Two systems of trenches with a waste between them, from one edge of the field to the other. `thin`: as they are dug where drones look on, in pieces under the trees, a few
    /// men to each.
    func trenches(thin: Bool) {
        let u = extent.x / 1728, n = noise, high = extent.y / 2, gap = (thin ? dice.uniform(400, 470) : dice.uniform(290, 350)) * u
        (plan.mid, plan.axis, plan.gap, plan.bars, plan.rounds) = (extent / 2, SIMD2(dice.uniform() < 0.5 ? 1 : -1, 0), gap, [], [])
        // The front leans, wanders, and somewhere one side has kept a salient.
        let lean = dice.uniform(-0.16, 0.16), out = dice.uniform(60, 105) * u * (dice.uniform() < 0.5 ? 1 : -1), at = dice.uniform(-0.28, 0.28) * extent.y, wide = dice.uniform(120, 170) * u, own = dice.uniform(0, 99)
        func middle(_ y: Float) -> Float { lean * y + 44 * u * n.at(SIMD2(y / (300 * u), own)) + out * exp(-(y - at) * (y - at) / (wide * wide)) }
        func half(_ y: Float, _ e: Float) -> Float { gap / 2 + 30 * u * n.at(SIMD2(y / (170 * u), own + 7 * e)) }
        /// `deep` units behind a side's foremost trench; `e`: -1 for the first side.
        func place(_ e: Float, _ deep: Float, _ y: Float) -> SIMD2<Float> {
            let loose = 1 - 0.5 * swell(0, 300 * u, deep)
            return plan.world(SIMD2(middle(y) * loose + e * (half(y, e) + deep), y))
        }
        let depths: [Float] = [0, dice.uniform(88, 104), dice.uniform(196, 222)].map { $0 * u }, far = extent.x / 2

        begin { p in 26 + 30 * n.fractal(p / (560 * u), 3) + 9 * n.fractal(p / (150 * u) + 40, 2) }
        finer()
        finer()
        settle(2)
        plan.camps = [-1, 1].map { (e: Float) in
            Field.Camp(at: place(e, 120 * u, 0), face: plan.axis * -e, width: extent.y * 0.96, depth: 290 * u, seat: plan.world(SIMD2(e * (far - dice.uniform(92, 108) * u), dice.uniform(-0.2, 0.2) * extent.y)))
        }
        plan.camps += plan.camps
        tame()
        setting = Setting()
        setting!.trace = [Float(-1), 1].map { e in depths.map { d in stride(from: -high, through: high, by: 8).map { place(e, d, $0) } } }

        // A village that is only cellars, and a wood that is only stumps, each in somebody's lines or between them.
        let town = plan.world(SIMD2(middle(at) + dice.uniform(-0.2, 0.2) * gap + (dice.uniform() < 0.5 ? -1 : 1) * (gap / 2 + 60 * u), at + (at > 0 ? -1 : 1) * dice.uniform(0.3, 0.42) * extent.y))
        let wood = plan.world(SIMD2(dice.uniform(-0.3, 0.3) * gap - simd_dot(town - plan.mid, plan.axis) * 1.1, at + dice.uniform(-0.1, 0.1) * extent.y)), wild = dice.uniform(110, 150) * u
        broad(cover) { p in
            let grove = 0.62 * (1 - swell(wild * 0.62, wild, simd_distance(p, wood) + 40 * u * n.fractal(p / (60 * u) + 9, 2))), copse = thin ? 0 : 0.6 * swell(0.22, 0.34, n.fractal(p / (190 * u) + 300, 3)) * swell(320 * u, 460 * u, abs(plan.local(p).x))
            return max(grove, copse)
        }
        if thin { hedges(u, place) }
        village(town, u, thin: thin)

        for (s, e) in [Float(-1), 1].enumerated() {
            if thin { thinly(s, e, u, place) } else { deeply(s, e, u, depths, place) }
            batteries(s, e, u, place)
            // The light railway that feeds them, and the road beside it.
            let seat = plan.camps[s].seat, y = plan.local(seat).y, side: Float = dice.uniform() < 0.5 ? -1 : 1
            var way = stride(from: Float(0), through: 1, by: 0.05).map { t in place(e, (far - half(y, e)) * (1 - t) + 128 * u * t, y + side * (30 + 150 * swell(0.2, 0.9, t)) * u) }
            run(&way, .tram)
            way = stride(from: Float(0), through: 1, by: 0.04).map { t in place(e, (far - half(y, e)) * (1 - t) + 30 * u * t, y - side * (24 + 120 * swell(0.1, 0.8, t)) * u + 14 * u * n.at(SIMD2(t * 4, own + e))) }
            road(way)
        }
        judge()

        // The waste: shell on shell, thickest where the wire is.
        let churned = Sheet<Float>(grid.x * grid.y, 0)
        broad(churned) { p in let q = self.plan.local(p), d = abs(q.x - middle(q.y)) - gap / 2; return 1 - swell(-10 * u, (thin ? 90 : 240) * u, d) }
        let some = dice.uniform(0, 99)
        for _ in 0..<Int((thin ? 1100 : 4200) * extent.y / 1120) {
            let p = SIMD2(dice.uniform(), dice.uniform()) * extent, much = churned[index(p)] * (0.55 + 0.9 * n.fractal(p / (130 * u) + some, 2) + 0.2), r = 2.4 * pow(dice.uniform(0.03, 1), -0.5) * u
            guard dice.uniform() < max(much, 0.05), r < 14 * u, shore[index(p)] < -8, !built.contains(where: { $0.kind != .wire && $0.off(p) < r * 0.7 + 2 }) else { continue }
            setting!.craters.append(SIMD3(p.x, p.y, r))
            let deep = 0.3 * r
            along(p, p, r * 1.6) { c, d, _ in
                let x = d / r
                self.h[c] += x < 1 ? deep * (1.3 * x * x - 1) : deep * 0.3 * (1 - (x - 1) / 0.6)
            }
        }
        for c in 0..<going.count where going[c] > 0 { going[c] *= 1 - 0.3 * churned[c]; if churned[c] > 0.3 { works[c] = max(works[c], Work.ruin) } }

        for t in [-0.3, 0, 0.3] as [Float] { for e: Float in [-1, 1] { places.append(Field.Place(at: place(e, depths[1], t * extent.y), kind: .pass, worth: 0.5)) } }
        places.append(Field.Place(at: town, kind: .town, worth: 0.8))
        places.append(Field.Place(at: wood, kind: .height, worth: 0.6))
        roof()
        ways = Ways(size: size, grid: grid, going: going.list)
    }

    private func run(_ way: inout [SIMD2<Float>], _ kind: Setting.Line.Kind) {
        way = Maker.eased(way, 6)
        var from: Float = 0
        for i in 1..<way.count { setting!.lines.append(Setting.Line(a: way[i - 1], b: way[i], width: 3, kind: kind, from: from)); from += simd_distance(way[i - 1], way[i]) }
    }
    private func road(_ way: [SIMD2<Float>]) {
        let way = Maker.eased(way, 4)
        var from: Float = 0
        for i in 1..<way.count {
            strokes.append(Field.Stroke(a: way[i - 1], b: way[i], width: 8, kind: .road, from: from))
            from += simd_distance(way[i - 1], way[i])
            along(way[i - 1], way[i], 5) { c, _, _ in self.works[c] = Work.road; self.cover[c] = 0 }
        }
    }
    private func dig(_ line: [SIMD2<Float>], _ s: Int, width: Float = 5, _ kind: StrataCore.Work.Kind = .trench) {
        for i in 1..<max(line.count, 1) where simd_distance(line[i - 1], line[i]) > 0.5 { built.append(StrataCore.Work(kind, from: line[i - 1], to: line[i], width: width, side: s)) }
    }

    /// Three lines and the ways between them: bays and traverses in front, so that nobody can fire along it, zigzags behind.
    private func deeply(_ s: Int, _ e: Float, _ u: Float, _ depths: [Float], _ place: (Float, Float, Float) -> SIMD2<Float>) {
        let half = extent.y / 2
        var line: [SIMD2<Float>] = [], y = -half - 10
        while y < half + 10 {
            let bay = dice.uniform(17, 25) * u, turn = dice.uniform(7, 9) * u, back = dice.uniform(8, 10.5) * u
            line += [place(e, 0, y), place(e, 0, y + bay), place(e, back, y + bay), place(e, back, y + bay + turn)]
            y += bay + turn
        }
        dig(line, s)
        for (k, d) in depths.enumerated() where k > 0 {
            (line, y) = ([], -half - 10)
            var left = false
            while y < half + 30 { line.append(place(e, d + (left ? 6 : -6) * Float(k) * u, y)); left.toggle(); y += dice.uniform(19, 27) * Float(k) * u }
            dig(line, s)
        }
        for k in 1..<depths.count {
            y = -half + dice.uniform(20, 110) * u
            while y < half - 20 {
                let steps = Int((depths[k] - depths[k - 1]) / (11 * u)), drift = dice.uniform(-46, 46) * u
                dig((0...steps).map { i in
                    let t = Float(i) / Float(steps), ends: Float = i == 0 || i == steps ? 0 : 1
                    return place(e, depths[k - 1] + (depths[k] - depths[k - 1]) * t, y + drift * t + ends * (i % 2 == 0 ? 5 : -5) * u)
                }, s, width: 4)
                y += dice.uniform(125, 190) * u
            }
        }
        // Saps towards the enemy, each to a post where men lie and listen; pits for machine guns, a little forward, that fire along the wire; dugouts behind the bays.
        y = -half + dice.uniform(40, 150) * u
        while y < half - 30 {
            let long = dice.uniform(34, 62) * u, steps = Int(long / (10 * u)), slant = dice.uniform(-14, 14) * u
            let sap = (0...steps).map { i in let t = Float(i) / Float(steps); return place(e, -long * t, y + slant * t + (i % 2 == 0 ? 2.5 : -2.5) * u) }
            dig(sap, s, width: 4)
            dig([place(e, -long, y + slant - 7 * u), place(e, -long, y + slant + 7 * u)], s)
            y += dice.uniform(150, 260) * u
        }
        y = -half + dice.uniform(30, 90) * u
        while y < half - 20 { dig([place(e, -7 * u, y - 4 * u), place(e, -7 * u, y + 4 * u)], s, width: 8, .pit); y += dice.uniform(110, 160) * u }
        for (d, apart) in [(depths[0] + 19 * u, 74), (depths[1] + 15 * u, 96), (depths[2] + 20 * u, 120)] as [(Float, Float)] {
            y = -half + dice.uniform(20, 80) * u
            while y < half - 16 { dig([place(e, d, y - 5 * u), place(e, d, y + 5 * u)], s, width: 7, .pit); y += apart * dice.uniform(0.7, 1.3) * u }
        }
        for (d, whole) in [(Float(-27), Float(0.9)), (-46, 0.8), (depths[1] / u - 24, 0.7)] {
            y = -half - 10
            while y < half + 10 {
                let long = dice.uniform(26, 38) * u
                if dice.uniform() < whole { dig([place(e, d * u, y), place(e, (d + dice.uniform(-4, 4)) * u, y + long)], s, width: 9, .wire) }
                y += long
            }
        }
    }

    /// Belts of trees between the fields; what is left of them.
    private func hedges(_ u: Float, _ place: (Float, Float, Float) -> SIMD2<Float>) {
        let half = extent.y / 2
        func belt(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ thick: Float) {
            along(a, b, 9 * u) { c, d, _ in self.cover[c] = max(self.cover[c], thick * (1 - swell(5 * u, 9 * u, d))) }
        }
        for e: Float in [-1, 1] {
            for d in [Float(10), 175, 330] {
                var y = -half - 20
                while y < half { let long = dice.uniform(120, 210) * u; if dice.uniform() < 0.86 { belt(place(e, d * u, y), place(e, d * u, y + long), dice.uniform(0.5, 0.85)) }; y += long + dice.uniform(12, 34) * u }
            }
            var y = -half + dice.uniform(40, 160) * u
            while y < half { for (a, b) in [(16, 170), (182, 325), (337, 560)] as [(Float, Float)] where dice.uniform() < 0.75 { let o = dice.uniform(-30, 30) * u; belt(place(e, a * u, y + o), place(e, b * u, y + o), dice.uniform(0.45, 0.8)) }; y += dice.uniform(210, 300) * u }
        }
    }
    private func thinly(_ s: Int, _ e: Float, _ u: Float, _ place: (Float, Float, Float) -> SIMD2<Float>) {
        let half = extent.y / 2
        for (d, apart) in [(Float(10), Float(84)), (175, 130)] {
            var y = -half + dice.uniform(10, 50) * u
            while y < half - 30 {
                // A short crooked trench for a squad, with a covered end, and holes for four on either side of it.
                let steps = 3 + dice.below(3), line = (0...steps).map { i in place(e, d * u + (i % 2 == 0 ? 3.5 : -3.5) * u, y + Float(i) * 8 * u) }
                dig(line, s, width: 3.5)
                dig([line[steps], line[steps] + plan.axis * (e * 7 * u)], s, width: 6, .pit)
                for _ in 0..<(1 + dice.below(3)) { let p = place(e, (d + dice.uniform(-9, 12)) * u, y + dice.uniform(-26, 60) * u); dig([p, p + plan.cross * (4 * u)], s, width: 4.5, .pit) }
                y += apart * dice.uniform(0.75, 1.3) * u
            }
        }
        var y = -half - 10
        while y < half + 10 { let long = dice.uniform(40, 60) * u; if dice.uniform() < 0.6 { dig([place(e, -34 * u, y), place(e, -34 * u, y + long)], s, width: 6, .wire) }; y += long }
    }
    /// The guns, far back, each in its pit.
    private func batteries(_ s: Int, _ e: Float, _ u: Float, _ place: (Float, Float, Float) -> SIMD2<Float>) {
        let seat = plan.camps[s].seat
        for k in 0..<4 {
            let y = ((Float(k) + 0.5) / 4 - 0.5) * extent.y * 0.86 + dice.uniform(-30, 30) * u, d = (k % 2 == 0 ? dice.uniform(300, 350) : dice.uniform(400, 450)) * u, slant = dice.uniform(-0.25, 0.25)
            for i in 0..<5 {
                let x = (Float(i) - 2) * 25 * u, p = place(e, d + slant * x, y + x)
                if simd_distance(p, seat) > 40 * u { dig([p - plan.axis * (5 * u), p + plan.axis * (5 * u)], s, width: 12, .pit) }
            }
        }
    }
    /// Houses with no roofs, along two streets.
    private func village(_ at: SIMD2<Float>, _ u: Float, thin: Bool) {
        let a = dice.uniform(0, .pi), way = SIMD2(cos(a), sin(a)), side = SIMD2(-way.y, way.x)
        setting!.first = built.count
        for (w, o) in [(way, side), (side, way)] { for x in stride(from: Float(-104), through: 104, by: 22) { for e: Float in [-1, 1] where abs(x) > 18 && dice.uniform() < 0.72 {
            let half = SIMD2(dice.uniform(6, 9.5), dice.uniform(5, 7.5)) * u, p = at + w * ((x + dice.uniform(-3, 3)) * u) + o * (e * (11 * u + half.y + dice.uniform(0, 4) * u))
            raise(p, w, half, height: thin ? dice.uniform(8, 16) : 2, thin && dice.uniform() < 0.6 ? .gable : .cellar, side: -1, stands: thin ? dice.uniform(0.3, 1) : dice.uniform(0.05, 0.3))
        } } }
        raise(at + (way + side) * 20 * u, way, SIMD2(16, 7.5) * u, height: thin ? 34 : 4, thin ? .church : .cellar, side: -1, stands: thin ? 0.8 : 0.25)
    }

    /// A house, in the land and among the works.
    func raise(_ at: SIMD2<Float>, _ way: SIMD2<Float>, _ half: SIMD2<Float>, height: Float, _ roof: Setting.Roof, side: Int, stands: Float = 1) {
        // Nothing is built where the station is.
        if setting!.buildings.prefix(3).contains(where: { b in b.roof == .hip && { let o = at - b.at, r = min(half.x, half.y) + 3; return abs(simd_dot(o, b.way)) < b.half.x + r && abs(simd_dot(o, SIMD2(-b.way.y, b.way.x))) < b.half.y + r }() && setting!.buildings.count > 2 }) { return }
        setting!.buildings.append(Setting.Building(at: at, way: way, half: half, height: height, roof: roof, tone: dice.uniform()))
        built.append(StrataCore.Work(.house, from: at - way * half.x, to: at + way * half.x, width: 2 * half.y, side: side, stands: stands))
        let across = SIMD2(-way.y, way.x), r = simd_length(half) + 2
        along(at, at, r) { c, _, _ in
            let o = SIMD2((Float(c % self.grid.x) + 0.5), Float(c / self.grid.x) + 0.5) * Float(Field.cell) - at
            if abs(simd_dot(o, way)) <= half.x, abs(simd_dot(o, across)) <= half.y { self.works[c] = Work.ruin; self.cover[c] = 0.8 }
        }
    }
}

extension Maker {
    /// What the works are worth to whoever is in them.
    func roof() {
        var safe = [Float](repeating: 0, count: grid.x * grid.y)
        for w in built {
            let good: Float = w.kind == .trench ? 0.9 : w.kind == .pit ? 0.8 : w.kind == .house ? 0.55 + 0.3 * w.stands : 0
            guard good > 0 else { continue }
            if w.kind == .house {
                let way = simd_normalize(w.b - w.a), side = SIMD2(-way.y, way.x), m = (w.a + w.b) / 2, half = SIMD2(simd_distance(w.a, w.b), w.width) / 2
                along(m, m, simd_length(half) + 1) { c, _, _ in
                    let o = SIMD2(Float(c % self.grid.x) + 0.5, Float(c / self.grid.x) + 0.5) * 2 - m
                    if abs(simd_dot(o, way)) <= half.x + 1, abs(simd_dot(o, side)) <= half.y + 1 { safe[c] = max(safe[c], good) }
                }
            } else { along(w.a, w.b, w.width / 2 + 1.5) { c, _, _ in safe[c] = max(safe[c], good) } }
        }
        setting!.shelter = safe
    }
}

extension StrataCore.Work {
    /// How far a place is from its edge, below 0 in it.
    package func off(_ p: SIMD2<Float>) -> Float {
        let ab = b - a, t = min(max(simd_dot(p - a, ab) / max(simd_length_squared(ab), 1e-3), 0), 1)
        return simd_distance(p, a + ab * t) - width / 2
    }
}
