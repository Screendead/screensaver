import simd

// How a place is made: its grounds first, by what kind of place it is; then the houses on them, room by room; then what any house has, whatever it is for.
extension Site {
    /// The place a seed makes, in the shape of `grid`. `place`: a kind asked for, as its number among the themes.
    /// `attempt`: the how manyth place from this seed. Each age has places of its own.
    package static func make(seed: UInt32, grid: SIMD2<Int>, _ e: Engagement, place: Int? = nil, attempt: Int = 0) -> Site {
        var dice = Dice(seed, 71 + UInt32(attempt) * 8 + (e.era == .jets ? 3 : e.era == .worldWar ? 5 : 0))
        let themes: [Theme] = e.action == .rescue ? [.compound, .embassy, .ship, .villa, .offices] : e.era == .worldWar ? [.chateau, .battery, .railyard] : [.compound, .villa, .railyard, .island, .ship, .embassy]
        let theme = place.flatMap(Theme.init(rawValue:)) ?? themes[dice.below(themes.count)]
        let across = ([130, 112, 150, 104, 156, 88, 136, 128, 148] as [Float])[theme.rawValue] * dice.uniform(0.94, 1.06)
        let aim: Aim = e.action == .rescue ? .hostages : [.island, .battery, .railyard].contains(theme) ? .demolish : dice.below(2) == 0 ? .capture : .papers
        let s = Site(seed: seed, theme: theme, aim: aim, w: Int(across), h: Int(across * Float(grid.y) / Float(grid.x)))
        s.team = 8 + 4 * dice.below(5)
        // Whoever comes to blow something up or to carry something off comes against more than whoever comes for hostages, whose captors have them to mind.
        s.odds = e.action == .raid ? dice.uniform(2.4, 3.0) : dice.uniform(2.2, 2.8)
        s.lay(&dice, e)
        s.finish(&dice, e)
        return s
    }

    private func fill(_ b: Box, _ g: Ground, over: Ground? = nil) {
        for y in max(b.y0, 0)..<min(b.y1, h) { for x in max(b.x0, 0)..<min(b.x1, w) where over == nil || ground[y * w + x] == over { ground[y * w + x] = g } }
    }
    /// A wall, fence or hedge round a box, but for `wide` metres about its gate.
    private func ring(_ b: Box, _ e: UInt8, gate: SIMD2<Float>? = nil, wide: Float = 5) {
        func shut(_ p: SIMD2<Float>) -> Bool { gate.map { simd_distance($0, p) > wide / 2 } ?? true }
        for x in max(b.x0, 0)..<min(b.x1, w) { for y in [b.y0, b.y1] where y > 0 && y < h && shut(SIMD2(Float(x) + 0.5, Float(y))) { north[y * w + x] = e } }
        for y in max(b.y0, 0)..<min(b.y1, h) { for x in [b.x0, b.x1] where x > 0 && x < w && shut(SIMD2(Float(x), Float(y) + 0.5)) { west[y * w + x] = e } }
    }
    /// A house: a corridor down its middle with rooms either side if it is deep enough, down one side if less so, else a row of rooms that open into each
    /// other. `use`: what a small one is for, in a single room; or what the rooms of a larger one are.
    private func raise(_ b: Box, _ dice: inout Dice, as use: Use? = nil) {
        let house = houses, long = b.w >= b.h, deep = long ? b.h : b.w, far = long ? b.w : b.h
        houses += 1
        hints.append(use)
        func add(_ u0: Int, _ u1: Int, _ v0: Int, _ v1: Int, _ use: Use) {
            let r = long ? Box(b.x0 + u0, b.y0 + v0, b.x0 + u1, b.y0 + v1) : Box(b.x0 + v0, b.y0 + u0, b.x0 + v1, b.y0 + u1)
            for y in r.y0..<r.y1 { for x in r.x0..<r.x1 { room[y * w + x] = Int16(rooms.count); ground[y * w + x] = use == .corridor ? .tile : use == .garage || use == .plant ? .concrete : .floor } }
            rooms.append(Room(box: r, use: use, house: house))
        }
        if use != nil, b.w * b.h <= 150 || use == .garage || use == .plant { add(0, far, 0, deep, use!); return }
        var rows = [(0, deep)]
        if deep >= 12 { let c = (deep - 2) / 2 + (deep > 13 ? dice.below(3) - 1 : 0); add(0, far, c, c + 2, .corridor); rows = [(0, c), (c + 2, deep)] }
        else if deep >= 8 { let top = dice.below(2) == 0; add(0, far, top ? 0 : deep - 2, top ? 2 : deep, .corridor); rows = [top ? (2, deep) : (0, deep - 2)] }
        for (v0, v1) in rows {
            var u = 0
            while u < far {
                var wide = 4 + dice.below(5)
                if far - u - wide < 4 { wide = far - u }
                add(u, u + wide, v0, v1, use ?? .office)
                u += wide
            }
        }
    }
    @discardableResult private func put(_ kind: Prop.Kind, _ b: Box, tall: Bool = false, inRoom: Int? = nil) -> Bool {
        guard b.x0 >= 1, b.y0 >= 1, b.x1 < w, b.y1 < h else { return false }
        for y in b.y0..<b.y1 { for x in b.x0..<b.x1 {
            let c = y * w + x
            if block[c] != 0 || ground[c] == .water || Int(room[c]) != (inRoom ?? -1) { return false }
            // Nothing in a doorway, nor right before one.
            if doorNorth[c] >= 0 || doorWest[c] >= 0 || doorNorth[c + w] >= 0 || doorWest[c + 1] >= 0 { return false }
        } }
        for y in b.y0..<b.y1 { for x in b.x0..<b.x1 { block[y * w + x] = tall ? 2 : 1 } }
        props.append(Prop(kind: kind, a: SIMD2(Float(b.x0), Float(b.y0)), b: SIMD2(Float(b.x1), Float(b.y1))))
        return true
    }
    /// The garrison's, unless it stands in the street: then it is nobody's.
    private func park(_ craft: Craft, _ at: SIMD2<Float>, _ head: SIMD2<Float>, side: Int = 1) {
        let half = (abs(head.x) > 0.5 ? craft.size : SIMD2(craft.size.y, craft.size.x)) / 2, b = Box(Int(at.x - half.x), Int(at.y - half.y), Int((at.x + half.x).rounded(.up)), Int((at.y + half.y).rounded(.up)))
        guard b.x0 >= 1, b.y0 >= 1, b.x1 < w - 1, b.y1 < h - 1 else { return }
        for y in b.y0..<b.y1 { for x in b.x0..<b.x1 where block[y * w + x] != 0 || room[y * w + x] >= 0 || ground[y * w + x] == .water { return } }
        for y in b.y0..<b.y1 { for x in b.x0..<b.x1 { block[y * w + x] = 2 } }
        parked.append(Piece(craft, side: side, at: at, head: head))
    }
    private func trees(_ n: Int, in b: Box, _ dice: inout Dice) {
        for _ in 0..<n {
            let x = b.x0 + dice.below(max(b.w, 1)), y = b.y0 + dice.below(max(b.h, 1)), r = dice.uniform(1.4, 3.2)
            guard x >= 2, y >= 2, x < w - 2, y < h - 2, ground[y * w + x] == .grass || ground[y * w + x] == .scrub || ground[y * w + x] == .sand else { continue }
            if (-2...2).contains(where: { dy in (-2...2).contains { dx in room[(y + dy) * w + x + dx] >= 0 || block[(y + dy) * w + x + dx] != 0 } }) { continue }
            block[y * w + x] = 1
            props.append(Prop(kind: .tree, a: SIMD2(Float(x) + 0.5, Float(y) + 0.5), b: SIMD2(r, dice.uniform())))
        }
    }

    /// The grounds, and where the houses stand on them.
    private func lay(_ dice: inout Dice, _ e: Engagement) {
        let flipX = dice.below(2) == 0, flipY = dice.below(2) == 0, W = Float(w), H = Float(h), all = Box(0, 0, w, h)
        func at(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float) -> Box {
            let (a, b) = flipX ? (1 - x1, 1 - x0) : (x0, x1), (c, d) = flipY ? (1 - y1, 1 - y0) : (y0, y1)
            return Box(Int((a * W).rounded()), Int((c * H).rounded()), Int((b * W).rounded()), Int((d * H).rounded()))
        }
        func point(_ x: Float, _ y: Float) -> SIMD2<Float> { SIMD2(((flipX ? 1 - x : x) * W).rounded(), ((flipY ? 1 - y : y) * H).rounded()) }
        func way(_ x: Float, _ y: Float) -> SIMD2<Float> { SIMD2(flipX ? -x : x, flipY ? -y : y) }
        let lorry: Craft = e.era == .worldWar ? .halftrack : .truck, car: Craft = e.era == .worldWar ? .jeep : .car
        switch theme {
        case .compound:
            let yard = at(0.13, 0.12, 0.89, 0.88), gate = point(0.13, 0.5)
            fill(at(0.36, 0.2, 0.86, 0.62), .concrete)
            fill(at(0, 0.47, 0.36, 0.53), .tarmac)
            ring(yard, Edge.high, gate: gate, wide: 6)
            raise(at(0.46, 0.24, 0.80, 0.52), &dice)
            raise(at(0.22, 0.68, 0.54, 0.80), &dice, as: .barracks)
            raise(at(0.74, 0.70, 0.80, 0.80), &dice, as: .plant)
            raise(at(0.19, 0.18, 0.30, 0.34), &dice, as: .garage)
            raise(at(0.15, 0.56, 0.19, 0.62), &dice, as: .hut)
            road = [point(0, 0.5), gate, point(0.34, 0.5)]
            park(lorry, point(0.38, 0.58), way(1, 0)); park(car, point(0.36, 0.3), way(0, 1)); park(car, point(0.62, 0.66), way(1, 0))
            for k in 0..<7 { put(.crate, at(0.33 + 0.02 * Float(k % 4), 0.2 + 0.03 * Float(k / 4), 0.345 + 0.02 * Float(k % 4), 0.225 + 0.03 * Float(k / 4)), tall: k % 3 == 0) }
            put(.tank, at(0.82, 0.58, 0.86, 0.64), tall: true)
            for c in [(0.15, 0.15), (0.84, 0.15), (0.15, 0.82), (0.84, 0.82)] { put(.tower, at(Float(c.0), Float(c.1), Float(c.0) + 0.03, Float(c.1) + 0.045), tall: true) }
            fill(all, .scrub, over: .sand); fill(yard, .sand, over: .scrub)
            trees(26, in: all, &dice)
        case .embassy:
            fill(all, .tarmac)
            let park_ = at(0.1, 0.1, 0.9, 0.88), gate = point(0.5, 0.88)
            fill(park_, .grass)
            fill(at(0.46, 0.62, 0.54, 0.88), .gravel); fill(at(0.3, 0.56, 0.7, 0.66), .gravel)
            ring(park_, Edge.fence, gate: gate, wide: 6)
            raise(at(0.28, 0.24, 0.72, 0.46), &dice)
            raise(at(0.28, 0.46, 0.39, 0.60), &dice); raise(at(0.61, 0.46, 0.72, 0.60), &dice)
            raise(at(0.57, 0.80, 0.63, 0.88), &dice, as: .hut)
            raise(at(0.14, 0.14, 0.20, 0.23), &dice, as: .plant)
            raise(at(0.76, 0.16, 0.86, 0.34), &dice, as: .barracks)
            road = [point(0.5, 1), gate, point(0.5, 0.64)]
            for k in 0..<9 { park(car, point(0.08 + 0.1 * Float(k), 0.045), way(1, 0), side: 9); if k % 2 == 0 { park(car, point(0.045, 0.14 + 0.09 * Float(k)), way(0, 1), side: 9) } }
            park(car, point(0.36, 0.61), way(1, 0)); park(car, point(0.64, 0.61), way(1, 0))
            trees(46, in: park_, &dice)
        case .ship:
            fill(all, .water)
            fill(at(0, 0.72, 1, 1), .concrete)
            // A hull: full in the beam aft, fined away to the stem.
            let hull = at(0.07, 0.36, 0.93, 0.62), beam = Float(hull.h) / 2
            (keel, keelFlip) = (hull, flipX)
            for x in hull.x0..<hull.x1 {
                let t = Float(flipX ? hull.x1 - 1 - x : x - hull.x0) / Float(hull.w), half = beam * min(pow(min(t / 0.24, 1), 0.55), 1 - 0.25 * pow(max(t - 0.9, 0) / 0.1, 2))
                for y in hull.y0..<hull.y1 where abs(Float(y) + 0.5 - hull.mid.y) < half { ground[y * w + x] = .deck }
            }
            for x in [0.42, 0.76] as [Float] { fill(at(x, 0.6, x + 0.02, 0.73), .deck) }
            raise(at(0.56, 0.40, 0.86, 0.58), &dice)
            raise(at(0.20, 0.44, 0.27, 0.54), &dice, as: .store)
            for k in 0..<3 { put(.crate, at(0.3 + 0.08 * Float(k), 0.44, 0.36 + 0.08 * Float(k), 0.54)) }
            raise(at(0.05, 0.80, 0.34, 0.95), &dice, as: .barracks)
            raise(at(0.38, 0.86, 0.44, 0.95), &dice, as: .plant)
            for k in 0..<12 { put(.crate, at(0.5 + 0.075 * Float(k % 6), 0.8 + 0.08 * Float(k / 6), 0.56 + 0.075 * Float(k % 6), 0.84 + 0.08 * Float(k / 6)), tall: true) }
            put(.tower, at(0.47, 0.74, 0.5, 0.79), tall: true)
            road = [point(1, 0.765), point(0.8, 0.765), point(0.52, 0.765)]
            park(lorry, point(0.9, 0.9), way(1, 0))
            afloat = true
        case .villa:
            fill(all, .scrub)
            let garden = at(0.1, 0.1, 0.9, 0.9), gate = point(0.1, 0.62)
            fill(garden, .grass)
            fill(at(0, 0.6, 0.34, 0.65), .gravel); fill(at(0.28, 0.5, 0.38, 0.72), .gravel)
            ring(garden, Edge.low, gate: gate, wide: 5)
            raise(at(0.38, 0.28, 0.72, 0.50), &dice)
            raise(at(0.38, 0.50, 0.52, 0.72), &dice)
            fill(at(0.52, 0.5, 0.74, 0.6), .tile)
            fill(at(0.55, 0.65, 0.73, 0.81), .tile); fill(at(0.57, 0.68, 0.71, 0.78), .water)
            raise(at(0.14, 0.30, 0.26, 0.46), &dice, as: .garage)
            raise(at(0.15, 0.74, 0.31, 0.86), &dice, as: .barracks)
            raise(at(0.80, 0.14, 0.86, 0.23), &dice, as: .plant)
            road = [point(0, 0.625), gate, point(0.3, 0.625)]
            park(car, point(0.33, 0.56), way(0, 1)); park(car, point(0.33, 0.67), way(0, 1))
            trees(70, in: all, &dice)
        case .railyard:
            fill(all, .gravel)
            let yard = at(0.04, 0.07, 0.96, 0.93), gate = point(0.04, 0.72)
            fill(at(0, 0.69, 0.5, 0.75), .tarmac)
            ring(yard, Edge.fence, gate: gate, wide: 6)
            raise(at(0.56, 0.56, 0.90, 0.86), &dice)
            raise(at(0.14, 0.80, 0.42, 0.91), &dice, as: .barracks)
            raise(at(0.45, 0.50, 0.51, 0.60), &dice, as: .hut)
            raise(at(0.90, 0.48, 0.95, 0.55), &dice, as: .plant)
            for (k, y) in ([0.14, 0.23, 0.32, 0.41] as [Float]).enumerated() {
                let t = at(0, y, 1, y + 0.001)
                fill(Box(0, t.y0, w, t.y0 + 3), .rail)
                var x = 0.07 + 0.1 * dice.uniform()
                while x < 0.85 {
                    if dice.uniform() < 0.62, put(.wagon, Box(Int(x * W), t.y0, Int(x * W) + 12, t.y0 + 3), tall: true), k == 1 || prize == .zero { prize = SIMD2(x * W + 6, Float(t.y0) + 1.5) }
                    x += 14 / W + 0.03 * dice.uniform()
                }
            }
            put(.tank, at(0.2, 0.52, 0.24, 0.58), tall: true); put(.tank, at(0.26, 0.52, 0.30, 0.58), tall: true)
            for k in 0..<6 { put(.crate, at(0.34 + 0.025 * Float(k), 0.62, 0.355 + 0.025 * Float(k), 0.645), tall: k % 2 == 0) }
            road = [point(0, 0.72), gate, point(0.46, 0.72)]
            park(lorry, point(0.3, 0.66), way(1, 0))
        case .offices:
            fill(all, .tarmac)
            raise(at(0.08, 0.10, 0.92, 0.37), &dice); raise(at(0.08, 0.37, 0.92, 0.63), &dice); raise(at(0.08, 0.63, 0.92, 0.90), &dice)
            for k in 0..<14 { park(car, point(0.1 + 0.06 * Float(k), 0.05), way(0, 1), side: 9); if k % 3 != 1 { park(car, point(0.1 + 0.06 * Float(k), 0.955), way(0, 1), side: 9) } }
            road = [point(0, 0.5), point(0.05, 0.5)]
        case .island:
            fill(all, .water)
            let noise = Noise(seed: seed), mid = SIMD2(W, H) / 2
            for y in 0..<h { for x in 0..<w {
                let d = (SIMD2(Float(x), Float(y)) + 0.5 - mid) / (SIMD2(W, H) * 0.39), far = simd_length(d) / (1 + 0.2 * noise.at(simd_normalize(d + 1e-4) * 1.7))
                if far < 1 { ground[y * w + x] = far < 0.82 ? .scrub : .sand }
            } }
            fill(at(0.52, 0.22, 0.68, 0.42), .concrete, over: .scrub)
            let jetty = at(0.3, 0.7, 0.32, 0.93)
            fill(jetty, .deck, over: .water)
            raise(at(0.36, 0.42, 0.60, 0.60), &dice)
            raise(at(0.26, 0.5, 0.34, 0.62), &dice, as: .barracks)
            raise(at(0.64, 0.56, 0.70, 0.65), &dice, as: .plant)
            let dish = at(0.56, 0.26, 0.64, 0.38)
            put(.dish, dish, tall: true)
            // It is round: nothing stands in the corners of the square it is drawn in.
            for y in dish.y0..<dish.y1 { for x in dish.x0..<dish.x1 where simd_distance(SIMD2(Float(x) + 0.5, Float(y) + 0.5), dish.mid) > Float(dish.w) / 2 { block[y * w + x] = 0 } }
            // The charges go on its foot, where a man can get to it.
            prize = SIMD2(dish.mid.x, flipY ? Float(dish.y0) - 1.5 : Float(dish.y1) + 1.5)
            put(.tank, at(0.7, 0.44, 0.74, 0.5), tall: true); put(.tower, at(0.46, 0.3, 0.48, 0.33), tall: true)
            for k in 0..<5 { put(.crate, at(0.33 + 0.022 * Float(k), 0.66, 0.345 + 0.022 * Float(k), 0.685)) }
            afloat = true
        case .chateau:
            fill(all, .grass)
            let park_ = at(0.06, 0.06, 0.94, 0.93), gate = point(0.5, 0.93)
            fill(at(0.47, 0.66, 0.53, 1), .gravel); fill(at(0.3, 0.52, 0.7, 0.68), .gravel)
            ring(park_, Edge.low, gate: gate, wide: 6)
            raise(at(0.28, 0.28, 0.72, 0.46), &dice)
            raise(at(0.28, 0.46, 0.39, 0.62), &dice); raise(at(0.61, 0.46, 0.72, 0.62), &dice)
            raise(at(0.56, 0.85, 0.62, 0.93), &dice, as: .hut)
            raise(at(0.10, 0.34, 0.22, 0.52), &dice, as: .barracks)
            raise(at(0.84, 0.42, 0.90, 0.50), &dice, as: .plant)
            for k in 0..<4 { ring(at(0.29 + 0.11 * Float(k), 0.11, 0.38 + 0.11 * Float(k), 0.22), Edge.low, gate: point(0.335 + 0.11 * Float(k), 0.22), wide: 3) }
            for k in 0..<6 { for x in [0.44, 0.56] as [Float] { let p = point(x, 0.7 + 0.04 * Float(k)); block[cell(p)] = 1; props.append(Prop(kind: .tree, a: p + 0.5, b: SIMD2(2.2, 0.5))) } }
            road = [point(0.5, 1), gate, point(0.5, 0.66)]
            park(car, point(0.36, 0.56), way(1, 0)); park(lorry, point(0.62, 0.64), way(1, 0)); park(car, point(0.44, 0.56), way(1, 0))
            trees(50, in: all, &dice)
        case .battery:
            fill(all, .grass)
            for x in 0..<w { let top = Int((0.19 + 0.025 * sin(Float(x) * 0.09 + Float(seed % 7))) * H); for y in 0..<h where flipY ? y >= h - top : y < top { ground[y * w + x] = .water } }
            let wire = at(0.06, 0.25, 0.94, 0.9), gate = point(0.5, 0.9)
            fill(at(0.47, 0.9, 0.53, 1), .gravel)
            ring(wire, Edge.fence, gate: gate, wide: 5)
            raise(at(0.42, 0.52, 0.60, 0.66), &dice)
            raise(at(0.14, 0.64, 0.36, 0.73), &dice, as: .barracks); raise(at(0.66, 0.64, 0.86, 0.73), &dice, as: .barracks)
            raise(at(0.88, 0.44, 0.93, 0.52), &dice, as: .plant)
            for k in 0..<3 {
                let c = point(0.25 + 0.25 * Float(k), 0.36), pit = Box(Int(c.x) - 6, Int(c.y) - 6, Int(c.x) + 6, Int(c.y) + 6)
                fill(pit, .concrete)
                ring(pit, Edge.low, gate: SIMD2(c.x, flipY ? Float(pit.y0) : Float(pit.y1)), wide: 4)
                parked.append(Piece(.howitzer, side: 1, at: c, head: way(0, -1)))
                block[cell(c)] = 2; block[cell(c + way(0, -1.5))] = 2; block[cell(c + way(0, 1.5))] = 2
                if k == 1 { prize = c + way(0, 3) }
            }
            for k in 0..<10 { put(.crate, at(0.3 + 0.045 * Float(k), 0.47, 0.315 + 0.045 * Float(k), 0.49)) }
            road = [point(0.5, 1), gate, point(0.5, 0.78)]
            park(lorry, point(0.56, 0.8), way(0, 1))
            trees(30, in: at(0, 0.74, 1, 1), &dice)
            afloat = true
        }
    }

    /// What every place has: walls where rooms end, doors so that each room can be reached, windows, what each room is for and what stands in it, lamps,
    /// the garrison, and the ways in and out.
    private func finish(_ dice: inout Dice, _ e: Engagement) {
        for c in w..<(w * h) where c % w > 0 {
            if room[c] != room[c - w] { north[c] = Edge.wall }
            if room[c] != room[c - 1] { west[c] = Edge.wall }
        }
        // Every edge two rooms share, or a room and the open, by the pair; and not at the end of the wall they share.
        var shared: [Int: [Int]] = [:], known = Set<Int>()
        func key(_ a: Int, _ b: Int) -> Int { (min(a, b) + 1) * 4096 + max(a, b) + 1 }
        func outdoors(_ c: Int) -> Bool { room[c] < 0 && free(c) && c % w > 1 && c % w < w - 2 && c / w > 1 && c / w < h - 2 }
        for c in w..<(w * h) where c % w > 0 {
            for (k, o) in [(0, c - w), (1, c - 1)] where room[c] != room[o] && (room[c] >= 0 || outdoors(c)) && (room[o] >= 0 || outdoors(o)) {
                shared[key(Int(room[c]), Int(room[o])), default: []].append(c * 2 + k)
                known.insert(key(Int(room[c]), Int(room[o])) << 20 | (c * 2 + k))
            }
        }
        func edges(_ a: Int, _ b: Int) -> [Int] {
            (shared[key(a, b)] ?? []).filter { e in let along = e & 1 == 0 ? 2 : 2 * w; return known.contains(key(a, b) << 20 | (e - along)) && known.contains(key(a, b) << 20 | (e + along)) }
        }
        func door(_ e: Int) {
            let c = e / 2, n = e & 1 == 0, o = n ? c - w : c - 1
            if n { north[c] = Edge.door; doorNorth[c] = Int16(doors.count) } else { west[c] = Edge.door; doorWest[c] = Int16(doors.count) }
            for r in [Int(room[o]), Int(room[c])] where r >= 0 { rooms[r].doors.append(doors.count) }
            doors.append(Door(cell: SIMD2(c % w, c / w), north: n, a: Int(room[o]), b: Int(room[c])))
        }
        @discardableResult func join(_ a: Int, _ b: Int, _ dice: inout Dice) -> Bool {
            let e = edges(a, b)
            guard !e.isEmpty else { return false }
            door(e[dice.below(e.count)])
            return true
        }
        var joined = [Bool](repeating: false, count: rooms.count), roots: [Int] = []
        for house in 0..<houses {
            let own = rooms.indices.filter { rooms[$0].house == house }, root = own.first { rooms[$0].use == .corridor } ?? own[0]
            roots.append(root)
            joined[root] = true
            var left = own.filter { $0 != root }, went = true
            while went {
                went = false
                for r in left where !joined[r] { if join(r, root, &dice) || own.contains(where: { joined[$0] && join(r, $0, &dice) }) { joined[r] = true; went = true } }
                left.removeAll { joined[$0] }
            }
            // Out of doors: at both ends of its corridor, or from its first room and, if it has several, its last.
            let out = edges(-1, root)
            if let first = out.first { door(first); if out.count > 6, rooms[root].use == .corridor { door(out[out.count - 1]) } }
            else if let r = own.max(by: { edges(-1, $0).count < edges(-1, $1).count }), let any = edges(-1, r).first { door(any) }
            if rooms[root].use != .corridor, own.count > 2, let back = edges(-1, own[own.count - 1]).last { door(back) }
        }
        // Wings that touch are one house inside.
        for a in 0..<houses { for b in (a + 1)..<max(houses, a + 1) {
            let ra = rooms.indices.filter { rooms[$0].house == a }, rb = rooms.indices.filter { rooms[$0].house == b }
            if join(roots[a], roots[b], &dice) { continue }
            if let (x, y) = ra.lazy.flatMap({ x in rb.map { (x, $0) } }).first(where: { (rooms[$0.0].use == .corridor || rooms[$0.1].use == .corridor) && !edges($0.0, $0.1).isEmpty }) { join(x, y, &dice) }
        } }

        // How many doors each room is from the open air; the one deepest in the first house is what the team has come for.
        var depth = [Int](repeating: 99, count: rooms.count), wave = doors.filter { $0.a < 0 || $0.b < 0 }.map { max($0.a, $0.b) }
        for r in wave { depth[r] = 0 }
        while !wave.isEmpty {
            let r = wave.removeFirst()
            for d in rooms[r].doors { let o = doors[d].other(r); if o >= 0, depth[o] > depth[r] + 1 { depth[o] = depth[r] + 1; wave.append(o) } }
        }
        let main = rooms.indices.filter { rooms[$0].house == 0 && rooms[$0].use != .corridor }.sorted { rooms[$0].box.w * rooms[$0].box.h > rooms[$1].box.w * rooms[$1].box.h }
        var order: [Use] = [.mess, .barracks, .hall, .office, .radio, .armoury, .office, .store, .office, .office, .store, .office]
        if hints.contains(.barracks) { order[1] = .hall; order[2] = .office }
        if prize == .zero, let deep = main.max(by: { (depth[$0], -$0) < (depth[$1], -$1) }) {
            goal = deep
            rooms[deep].use = aim == .hostages ? .cells : .office
            prize = rooms[deep].box.mid
        }
        for (k, r) in main.filter({ $0 != goal }).enumerated() { rooms[r].use = k == main.count - 2 && main.count > 4 ? .stairs : !hints.contains(.plant) && k == main.count - 3 ? .plant : order[k % order.count] }
        if !rooms.contains(where: { $0.use == .radio }), let r = main.first(where: { $0 != goal }) { rooms[r].use = .radio }

        // Windows on the open air, where somebody would want to look out.
        for (r, room_) in rooms.enumerated() where [.hall, .barracks, .mess, .office, .radio, .hut].contains(room_.use) && r != goal {
            for e in edges(-1, r) where (e & 1 == 0 ? (e / 2) % w : (e / 2) / w) % 3 == 1 {
                if e & 1 == 0 { if north[e / 2] == Edge.wall { north[e / 2] = Edge.window } } else if west[e / 2] == Edge.wall { west[e / 2] = Edge.window }
            }
        }
        // A ship's rail, wherever her deck meets the water.
        if theme == .ship { for c in w..<(w * h) where c % w > 0 {
            if (ground[c] == .deck) != (ground[c - w] == .deck), ground[c] == .water || ground[c - w] == .water, north[c] == Edge.open { north[c] = Edge.low }
            if (ground[c] == .deck) != (ground[c - 1] == .deck), ground[c] == .water || ground[c - 1] == .water, west[c] == Edge.open { west[c] = Edge.low }
        } }

        // What stands in each room.
        var beds: [(SIMD2<Float>, Int)] = []
        for (r, room_) in rooms.enumerated() {
            let b = room_.box, wide = b.w >= b.h
            switch room_.use {
            case .barracks:
                for u in stride(from: 1, to: (wide ? b.w : b.h) - 2, by: 2) { for far in [false, true] {
                    let bed = wide ? Box(b.x0 + u, far ? b.y1 - 2 : b.y0, b.x0 + u + 1, far ? b.y1 : b.y0 + 2) : Box(far ? b.x1 - 2 : b.x0, b.y0 + u, far ? b.x1 : b.x0 + 2, b.y0 + u + 1)
                    if (wide ? b.h : b.w) >= 5 || !far, put(.bed, bed, inRoom: r) { beds.append((bed.mid, r)) }
                } }
            case .mess: for y in stride(from: b.y0 + 1, to: b.y1 - 2, by: 3) { for x in stride(from: b.x0 + 1, to: b.x1 - 2, by: 4) { put(.table, Box(x, y, x + 2, y + 1), inRoom: r) } }
            case .office, .radio, .hall, .hut:
                if !put(.desk, Box(b.x0 + 1, b.y0 + 1, b.x0 + 3, b.y0 + 2), inRoom: r) { put(.desk, Box(b.x1 - 3, b.y1 - 2, b.x1 - 1, b.y1 - 1), inRoom: r) }
                if room_.use != .hut, b.w * b.h > 24 { put(.shelf, Box(b.x1 - 1, b.y0 + 1, b.x1, b.y0 + 3), tall: true, inRoom: r) }
            case .armoury, .store:
                for x in stride(from: b.x0 + 1, to: b.x1 - 1, by: 2) { put(.shelf, Box(x, b.y0, x + 1, b.y0 + 1), tall: true, inRoom: r); if b.h > 5 { put(.crate, Box(x, b.y1 - 1, x + 1, b.y1), inRoom: r) } }
            case .plant: put(.engine, Box(b.x0 + b.w / 2 - 1, b.y0 + b.h / 2 - 1, b.x0 + b.w / 2 + 1, b.y0 + b.h / 2 + 1), tall: true, inRoom: r)
            case .stairs: props.append(Prop(kind: .stairs, a: SIMD2(Float(b.x0) + 0.6, Float(b.y0) + 0.6), b: SIMD2(Float(b.x1) - 0.6, Float(b.y1) - 0.6)))
            case .garage: if b.w > 5, b.h > 5 { let c = b.mid; parked.append(Piece(e.era == .worldWar ? .halftrack : .truck, side: 1, at: c, head: wide ? SIMD2(1, 0) : SIMD2(0, 1))); for d in -2...2 { block[cell(c + (wide ? SIMD2(Float(d), 0) : SIMD2(0, Float(d))))] = 2 } }
            default: break
            }
        }

        // Lamps: one to a room that is in use, a row down every corridor, one over every outer door, and masts over the yard.
        for room_ in rooms where room_.use != .barracks && room_.use != .store {
            let b = room_.box
            if room_.use == .corridor { for k in stride(from: 3, to: max(b.w, b.h), by: 8) { lamps.append(Lamp(at: b.w > b.h ? SIMD2(Float(b.x0 + k), b.mid.y) : SIMD2(b.mid.x, Float(b.y0 + k)), reach: 7)) } }
            else { lamps.append(Lamp(at: b.mid, reach: Float(max(b.w, b.h)) * 0.8 + 2)) }
        }
        // Not over the door of the engine house, where two men will wait to cut the mains.
        for d in doors where (d.a < 0 || d.b < 0) && rooms[max(d.a, d.b)].use != .plant { lamps.append(Lamp(at: d.at + d.through * (d.a < 0 ? -1.5 : 1.5), reach: 9)) }
        for p in road.dropFirst() { lamps.append(Lamp(at: p + SIMD2(2.5, 2.5), reach: 12)) }
        for y in stride(from: 14, to: h - 8, by: 24) { for x in stride(from: 16, to: w - 8, by: 26) where room[y * w + x] < 0 && ground[y * w + x] != .water && theme != .villa && theme != .island { lamps.append(Lamp(at: SIMD2(Float(x), Float(y)), reach: 11)) } }
        lit = glow(per: 1)

        garrison(&dice, beds)
        approaches(&dice)
        draw(&dice)
    }

    /// A free cell of a room, away from its doors.
    private func spot(_ r: Int, _ dice: inout Dice) -> SIMD2<Float>? {
        let b = rooms[r].box
        for _ in 0..<24 {
            let x = b.x0 + dice.below(b.w), y = b.y0 + dice.below(b.h), c = y * w + x
            if block[c] == 0, doorNorth[c] < 0, doorWest[c] < 0, doorNorth[c + w] < 0, doorWest[c + 1] < 0, !posts.contains(where: { cell($0.at) == c }) { return SIMD2(Float(x) + 0.5, Float(y) + 0.5) }
        }
        return nil
    }
    /// Who is here tonight, and what each is doing: two or three guards to every one who comes for them, half of them asleep.
    private func garrison(_ dice: inout Dice, _ beds: [(SIMD2<Float>, Int)]) {
        let all = min(max(Int(Float(team) * odds), 25), 55)
        func face(_ dice: inout Dice) -> SIMD2<Float> { let a = dice.uniform(0, 2 * .pi); return SIMD2(cos(a), sin(a)) }
        func out(_ d: Door, _ far: Float) -> SIMD2<Float> { d.at + d.through * (d.a < 0 ? -far : far) }
        func stand(_ duty: Post.Duty, _ at: SIMD2<Float>, _ face: SIMD2<Float>, round: [SIMD2<Float>] = [], room: Int = -1) { if within(at), free(cell(at)) || duty == .sleeper { posts.append(Post(duty: duty, at: at, face: face, round: round, room: room)) } }
        // Those who hold what the team wants: in the room with it, and one before its door; or about it, if it stands in the open.
        if goal >= 0 {
            for _ in 0..<(2 + dice.below(2)) { if let p = spot(goal, &dice) { stand(.captor, p, face(&dice), room: goal) } }
            if let d = rooms[goal].doors.first { let o = doors[d].other(goal), p = doors[d].at + doors[d].through * (doors[d].a == goal ? 1.5 : -1.5); stand(.sentry, p, doors[d].through * (doors[d].a == goal ? 1 : -1), room: o) }
        } else { for k in 0..<3 { let a = Float(k) * 2.1 + 0.4, p = prize + SIMD2(cos(a), sin(a)) * 7; stand(.sentry, p, SIMD2(cos(a), sin(a))) } }
        // The gate and the doors.
        if road.count > 1 { let g = road[1], across = simd_normalize(SIMD2(road[1].y - road[0].y, road[0].x - road[1].x)), inward = simd_normalize(road[1] - road[0]); for s in [-1, 1] as [Float] { stand(.sentry, g + across * 3.5 * s + inward * 1.5, -inward) } }
        for d in doors where (d.a < 0 || d.b < 0) && rooms[max(d.a, d.b)].house == 0 { stand(posts.count % 2 == 0 ? .sentry : .smoker, out(d, 1.6) + SIMD2(d.through.y, d.through.x) * 1.2, d.through * (d.a < 0 ? -1 : 1)) }
        // Rounds: about the first house, along the yard's edge, and down the corridors.
        let b = rooms.filter { $0.house == 0 }.reduce(rooms[0].box) { Box(min($0.x0, $1.box.x0), min($0.y0, $1.box.y0), max($0.x1, $1.box.x1), max($0.y1, $1.box.y1)) }
        for (grow, pair) in [(5, 2), (16, 2)] {
            let g = b.grown(grow), corners = [SIMD2(g.x0, g.y0), SIMD2(g.x1, g.y0), SIMD2(g.x1, g.y1), SIMD2(g.x0, g.y1)].map { SIMD2(Float(min(max($0.x, 3), w - 4)) + 0.5, Float(min(max($0.y, 3), h - 4)) + 0.5) }
            let walk = corners.filter { free(cell($0)) && room[cell($0)] < 0 }
            guard walk.count >= 3 else { continue }
            let first = dice.below(walk.count)
            for k in 0..<pair { stand(.patrol, walk[first] + SIMD2(Float(k) * 0.9, 0), face(&dice), round: Array(walk[first...] + walk[..<first])) }
        }
        for r in rooms.indices where rooms[r].use == .corridor && max(rooms[r].box.w, rooms[r].box.h) > 16 {
            let c = rooms[r].box, ends = c.w > c.h ? [SIMD2(Float(c.x0) + 1.5, c.mid.y), SIMD2(Float(c.x1) - 1.5, c.mid.y)] : [SIMD2(c.mid.x, Float(c.y0) + 1.5), SIMD2(c.mid.x, Float(c.y1) - 1.5)]
            stand(.patrol, ends[0], simd_normalize(ends[1] - ends[0]), round: ends, room: r)
            if rooms[r].house == 0, !posts.contains(where: { $0.duty == .gunner }) { stand(.gunner, ends[1] + SIMD2(0.4, 0.4), simd_normalize(ends[0] - ends[1]), round: [ends[1]], room: r) }
        }
        // Those who sit up: the wireless, the mess, the offices, the huts.
        for (r, room_) in rooms.enumerated() where r != goal {
            let n = room_.use == .radio || room_.use == .hut ? 1 : room_.use == .mess ? 2 + dice.below(3) : room_.use == .hall ? 1 + dice.below(2) : room_.use == .office && dice.below(3) == 0 ? 1 : 0
            for _ in 0..<n { if let p = spot(r, &dice) { stand(room_.use == .radio ? .radioman : .idler, p, face(&dice), room: r) } }
            if room_.use == .radio { radio = room_.box.mid }
        }
        if radio == .zero { radio = rooms[0].box.mid }
        // The rest are in bed, or sit about where the beds are.
        for (p, r) in beds where posts.count < all { stand(.sleeper, p, SIMD2(1, 0), room: r) }
        // And if there are more of them than beds, a few more sit up, here and there about the house.
        for round in 0..<3 { for r in rooms.indices where r != goal && [.barracks, .mess, .hall, .office].contains(rooms[r].use) && posts.count < all && posts.filter({ $0.room == r && $0.duty != .sleeper }).count <= round { if let p = spot(r, &dice) { stand(.idler, p, face(&dice), room: r) } } }
    }

    /// Where a team can come from, where it is fetched, where its marksmen lie, and where the mains are cut.
    private func approaches(_ dice: inout Dice) {
        let awake = posts.filter { $0.duty != .sleeper }.map(\.at)
        func lonely(_ p: SIMD2<Float>) -> Float { awake.map { simd_distance($0, p) }.min() ?? 99 }
        var rim: [SIMD2<Float>] = [], edge: [SIMD2<Float>] = []
        for k in stride(from: 6, to: max(w, h) - 6, by: 4) {
            for p in [SIMD2(Float(k), 2.5), SIMD2(Float(k), Float(h) - 2.5), SIMD2(2.5, Float(k)), SIMD2(Float(w) - 2.5, Float(k))] where within(p) && room[cell(p)] < 0 && block[cell(p)] == 0 {
                // From the sea a team lands where the water ends.
                if ground[cell(p)] != .water { if !afloat || theme == .battery { rim.append(p); edge.append(p) }; continue }
                let inward = simd_normalize(size / 2 - p)
                for s in 1..<90 { let q = p + inward * Float(s); if within(q), free(cell(q)), room[cell(q)] < 0 { rim.append(q); edge.append(p); break } }
            }
        }
        for i in rim.indices.sorted(by: { (lonely(rim[$0]), $1) > (lonely(rim[$1]), $0) }) where ways.count < 3 && !ways.contains(where: { simd_distance($0, rim[i]) < Float(w) / 4 }) { ways.append(rim[i]); rims.append(edge[i]) }
        if ways.isEmpty { ways = [SIMD2(3, 3)]; rims = ways }
        // Open ground wide enough for a helicopter and all of it in the picture, as far as can be from anybody of the garrison, awake or in bed, without being
        // a long way from the first house; less wide if there is none.
        let home = rooms[0].box.mid
        lz = ways[0]
        for clear in [9, 7, 5] {
            var best = -Float.infinity
            for y in stride(from: 14, to: h - 14, by: 3) { for x in stride(from: 14, to: w - 14, by: 3) {
                let p = SIMD2(Float(x), Float(y)), far = simd_distance(p, home), safe = min(posts.map { simd_distance($0.at, p) }.min() ?? 60, 60) - 0.25 * far
                guard far > 26, safe > best else { continue }
                if (-clear...clear).allSatisfy({ dy in (-clear...clear).allSatisfy { dx in let c = (y + dy) * w + x + dx; return room[c] < 0 && block[c] == 0 && ground[c] != .water } }) { best = safe; lz = p }
            } }
            if best > -.infinity { break }
        }
        perches = rim.filter { p in simd_distance(p, home) > 28 && !ways.prefix(1).contains { simd_distance($0, p) < 8 } && doors.contains { ($0.a < 0 || $0.b < 0) && clear(p, $0.at + $0.through * ($0.a < 0 ? -1 : 1), north, west) } }.prefix(2).map { $0 }
        if let plant = rooms.firstIndex(where: { $0.use == .plant }), let d = rooms[plant].doors.first(where: { doors[$0].other(plant) < 0 }) ?? rooms[plant].doors.first {
            mains = doors[d].at + doors[d].through * (doors[d].a == plant ? 1.5 : -1.5)
        }
        held = aim == .hostages ? 2 + dice.below(4) : aim == .capture ? 1 : 0
    }

    /// The plan as it would be drawn: every run of wall, window and fence as one stroke, then what stands about, the shore, the rails and the lamps.
    private func draw(_ dice: inout Dice) {
        for y in 0..<h { var x = 0; while x < w {
            let e = north[y * w + x], x0 = x
            x += 1
            guard e != Edge.open, e != Edge.door else { continue }
            while x < w, north[y * w + x] == e { x += 1 }
            if theme == .ship, e == Edge.low { continue }
            lines.append(Line(a: SIMD2(Float(x0), Float(y)), b: SIMD2(Float(x), Float(y)), kind: e == Edge.wall || e == Edge.high ? Stroke.wall : e == Edge.window ? Stroke.window : e == Edge.fence ? Stroke.fence : Stroke.low))
        } }
        for x in 0..<w { var y = 0; while y < h {
            let e = west[y * w + x], y0 = y
            y += 1
            guard e != Edge.open, e != Edge.door else { continue }
            while y < h, west[y * w + x] == e { y += 1 }
            if theme == .ship, e == Edge.low { continue }
            lines.append(Line(a: SIMD2(Float(x), Float(y0)), b: SIMD2(Float(x), Float(y)), kind: e == Edge.wall || e == Edge.high ? Stroke.wall : e == Edge.window ? Stroke.window : e == Edge.fence ? Stroke.fence : Stroke.low))
        } }
        func box(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ kind: UInt32, cross: Bool = false) {
            let c = [a, SIMD2(b.x, a.y), b, SIMD2(a.x, b.y)]
            for k in 0..<4 { lines.append(Line(a: c[k], b: c[(k + 1) % 4], kind: kind)) }
            if cross { lines.append(Line(a: a, b: b, kind: kind)) }
        }
        func round(_ c: SIMD2<Float>, _ r: Float, _ kind: UInt32, _ n: Int = 14) {
            for k in 0..<n { let a = Float(k) / Float(n) * 2 * .pi, b = Float(k + 1) / Float(n) * 2 * .pi; lines.append(Line(a: c + SIMD2(cos(a), sin(a)) * r, b: c + SIMD2(cos(b), sin(b)) * r, kind: kind)) }
        }
        for p in props {
            let inset = SIMD2<Float>(0.12, 0.12), mid = (p.a + p.b) / 2
            switch p.kind {
            case .tree: round(p.a, p.b.x, Stroke.tree, 9)
            case .tank: round(mid, (p.b.x - p.a.x) / 2 - 0.2, Stroke.prop); round(mid, 0.5, Stroke.prop, 6)
            case .dish: round(mid, (p.b.x - p.a.x) / 2, Stroke.prop, 20); round(mid, 1.2, Stroke.prop, 8); for k in 0..<4 { let a = Float(k) * .pi / 2 + 0.6; lines.append(Line(a: mid, b: mid + SIMD2(cos(a), sin(a)) * (p.b.x - p.a.x) / 2, kind: Stroke.prop)) }
            case .stairs: let wide = p.b.x - p.a.x > p.b.y - p.a.y; for k in 0...Int(wide ? p.b.x - p.a.x : p.b.y - p.a.y) { let t = Float(k); lines.append(Line(a: wide ? SIMD2(p.a.x + t, p.a.y) : SIMD2(p.a.x, p.a.y + t), b: wide ? SIMD2(p.a.x + t, p.b.y) : SIMD2(p.b.x, p.a.y + t), kind: Stroke.kerb)) }
            case .crate, .wagon, .tower: box(p.a + inset, p.b - inset, Stroke.prop, cross: true)
            case .bed: box(p.a + inset, p.b - inset, Stroke.prop); let wide = p.b.x - p.a.x > p.b.y - p.a.y; lines.append(Line(a: wide ? SIMD2(p.a.x + 0.6, p.a.y + 0.12) : SIMD2(p.a.x + 0.12, p.a.y + 0.6), b: wide ? SIMD2(p.a.x + 0.6, p.b.y - 0.12) : SIMD2(p.b.x - 0.12, p.a.y + 0.6), kind: Stroke.prop))
            default: box(p.a + inset, p.b - inset, Stroke.prop)
            }
        }
        // Where one kind of ground ends and another begins: the shore, the kerb, the rails.
        for c in w..<(w * h) where c % w > 0 {
            for (o, a, b) in [(c - w, SIMD2(0, 0), SIMD2(1, 0)), (c - 1, SIMD2(0, 0), SIMD2(0, 1))] as [(Int, SIMD2<Float>, SIMD2<Float>)] where ground[c] != ground[o] && room[c] < 0 && room[o] < 0 {
                let pair = [ground[c], ground[o]], kind = pair.contains(.water) ? nil : pair.contains(.rail) ? Stroke.rail : pair.contains(.tarmac) || pair.contains(.deck) || pair.contains(.concrete) || pair.contains(.tile) ? Stroke.kerb : nil
                let p = SIMD2(Float(c % w), Float(c / w))
                if let kind { lines.append(Line(a: p + a, b: p + b, kind: kind)) }
            }
        }
        // Where water ends. What men built there, a quay or a pool, runs along the cells with its corners cut; a shore is one smooth line; a ship's side is drawn below.
        var coast: [(SIMD2<Float>, SIMD2<Float>)] = []
        for y in 1..<h { for x in 1..<w {
            let four = [ground[(y - 1) * w + x - 1], ground[(y - 1) * w + x], ground[y * w + x], ground[y * w + x - 1]], wet = four.map { $0 == .water }, p = SIMD2(Float(x), Float(y))
            let mids = [p + SIMD2(0, -0.5), p + SIMD2(0.5, 0), p + SIMD2(0, 0.5), p + SIMD2(-0.5, 0)], cuts = (0..<4).filter { wet[$0] != wet[($0 + 1) % 4] }
            guard !cuts.isEmpty, !(keel?.grown(1).holds(p) ?? false) else { continue }
            let cut = cuts.count == 2 ? [(mids[cuts[0]], mids[cuts[1]])] : [(mids[0], mids[wet[0] ? 3 : 1]), (mids[2], mids[wet[0] ? 1 : 3])]
            if four.contains(where: { $0 == .deck || $0 == .concrete || $0 == .tile || $0 == .tarmac || $0 == .floor }) { for c in cut { lines.append(Line(a: c.0, b: c.1, kind: Stroke.shore)) } } else { coast += cut }
        } }
        // The pieces of a shore, end to end, with their corners worn away: the ends of it stay where they are, and one that comes round to itself is worn all the way round.
        func key(_ p: SIMD2<Float>) -> Int { Int(p.y * 2) * 8192 + Int(p.x * 2) }
        var ends: [Int: [Int]] = [:], used = [Bool](repeating: false, count: coast.count)
        for (i, c) in coast.enumerated() { ends[key(c.0), default: []].append(i); ends[key(c.1), default: []].append(i) }
        for loose in [true, false] { for i in coast.indices where !used[i] {
            let first = ends[key(coast[i].0)]!.count == 1, last = ends[key(coast[i].1)]!.count == 1
            if loose, !first, !last { continue }
            var line = last && !first ? [coast[i].1, coast[i].0] : [coast[i].0, coast[i].1]
            used[i] = true
            while let next = ends[key(line[line.count - 1])]!.first(where: { !used[$0] }) { used[next] = true; line.append(key(coast[next].0) == key(line[line.count - 1]) ? coast[next].1 : coast[next].0) }
            let round = key(line[0]) == key(line[line.count - 1]) && line.count > 4
            if round { line.removeLast() }
            for _ in 0..<14 {
                let was = line, n = was.count
                for k in 0..<n where round || (k > 0 && k < n - 1) { line[k] = (was[(k + n - 1) % n] + was[k] * 2 + was[(k + 1) % n]) / 4 }
            }
            for k in 0..<(round ? line.count : line.count - 1) { lines.append(Line(a: line[k], b: line[(k + 1) % line.count], kind: Stroke.shore)) }
        } }
        // A ship's side, as her lines were drawn; open where a gangway comes aboard.
        if let k = keel {
            let beam = Float(k.h) / 2, n = 160
            func point(_ i: Int, _ side: Float) -> SIMD2<Float> {
                let t = Float(i) / Float(n), half = beam * min(pow(min(t / 0.24, 1), 0.55), 1 - 0.25 * pow(max(t - 0.9, 0) / 0.1, 2))
                return SIMD2(keelFlip ? Float(k.x1) - t * Float(k.w) : Float(k.x0) + t * Float(k.w), k.mid.y + side * half)
            }
            for side in [-1, 1] as [Float] { for i in 0..<n {
                let a = point(i, side), b = point(i + 1, side), beyond = (a + b) / 2 + SIMD2(0, side * 1.6)
                if !within(beyond) || ground[cell(beyond)] == .water { lines.append(Line(a: a, b: b, kind: Stroke.shore)) }
            } }
            lines.append(Line(a: point(n, -1), b: point(n, 1), kind: Stroke.shore))
        }
        for l in lamps where room[cell(l.at)] < 0 { round(l.at, 0.45, Stroke.lamp, 6) }
        // The survey draws it from where the team will come, outwards, a stroke at a time.
        let from = ways[0], far = simd_length(size)
        for i in lines.indices { lines[i].found = min(simd_distance((lines[i].a + lines[i].b) / 2, from) / far * 1.05 + 0.04 * dice.uniform(), 1) }
    }
}
