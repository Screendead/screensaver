import simd

// What works make of the ground: where men can go and how fast, what stops a shot, what shelters. A field with nothing built on it stays as it was made, to the last bit.
extension Field {
    /// The cells a work can reach, with two to spare: the first, and the last.
    private func box(_ w: Work) -> (SIMD2<Int>, SIMD2<Int>) {
        let r = w.half + 2 * Float(Field.cell), c = Float(Field.cell)
        return (simd_clamp(SIMD2(whole: (simd_min(w.a, w.b) - r) / c), .zero, grid &- 1), simd_clamp(SIMD2(whole: (simd_max(w.a, w.b) + r) / c), .zero, grid &- 1))
    }

    /// Lays works over the ground as they stand now: all of them, or those `changed`, wherever they reach. What is laid depends on the works alone, not on what they were
    /// before. True if men can now go where they could not, or cannot where they could. `boxes` takes the cells that were laid anew.
    /// `mended`: the ways are found again where the ground has changed; a general who only imagines works that bar nobody leaves them as they are.
    /// The field with nothing built on it.
    package var cleared: Field {
        var f = self
        if !built.isEmpty { (f.going, f.firm, f.built) = (bare, [], []) }
        return f
    }
    @discardableResult package mutating func lay(_ works: [Work], changed: [Int]? = nil, mended: Bool = true, boxes: ((SIMD2<Int>, SIMD2<Int>)) -> Void = { _ in }) -> Bool {
        if built.isEmpty {
            guard !works.isEmpty else { return false }
            (bare, firm, built) = (going, going, [SIMD4<UInt8>](repeating: .zero, count: going.count))
        }
        var any = false
        let reaches = works.map(box)
        for (low, high) in changed.map({ $0.map { reaches[$0] } }) ?? [(.zero, grid &- 1)] {
            let wide = high.x - low.x + 1, n = wide * (high.y - low.y + 1), c = Float(Field.cell)
            // Of each cell: what it stops, how it shelters, how it hinders horse, how high men stand; how much of their pace is left them; whether it is barred, and bridged.
            var turned = false, most = [SIMD4<Float>](repeating: .zero, count: n), pace = [Float](repeating: 1, count: n), barred = [Bool](repeating: false, count: n), bridged = barred
            for (w, (first, last)) in zip(works, reaches) where first.x <= high.x && first.y <= high.y && last.x >= low.x && last.y >= low.y {
                let ab = w.b - w.a, long = simd_length(ab), way = long > 0.01 ? ab / long : SIMD2(1, 0), left = SIMD2(-way.y, way.x), half = w.half, worth = w.worth
                let wall = w.kind == .wall && !w.fallen, square = w.kind == .house || w.kind == .bridge
                guard w.rank > 0 || w.fallen, !square || w.fallen || w.kind == .house || w.carries else { continue }
                for y in max(first.y, low.y)...min(last.y, high.y) { for x in max(first.x, low.x)...min(last.x, high.x) {
                    let o = SIMD2((Float(x) + 0.5) * c, (Float(y) + 0.5) * c) - w.a, along = simd_dot(o, way), across = simd_dot(o, left), i = (y - low.y) * wide + x - low.x
                    let inside = along >= 0 && along <= long
                    guard square && !w.fallen ? inside && abs(across) <= half : simd_length_squared(o - way * min(max(along, 0), long)) <= half * half else { continue }
                    if w.carries { bridged[i] = true; continue }
                    // Behind a wall's face is its walk.
                    let on = wall && across < -0.1 * half ? (inside ? Work.walk : Work.Worth()) : worth
                    most[i] = simd_max(most[i], SIMD4(on.stops, on.shelters, on.horse, on.lifts / 4))
                    pace[i] *= 1 - on.slows
                    if w.bars, !wall || across >= -0.1 * half { barred[i] = true }
                } }
            }
            for y in low.y...high.y { for x in low.x...high.x {
                let i = (y - low.y) * wide + x - low.x, k = y * grid.x + x
                // A ladder, or a belfry's bridge, is slow to climb; planks are as good as a road.
                let to = barred[i] ? (bridged[i] ? 0.3 : 0) : (bridged[i] ? max(bare[k], 0.95) : bare[k]) * pace[i]
                if (to > 0) != (going[k] > 0) { turned = true }
                going[k] = to
                firm[k] = to > 0 ? (bare[k] > 0 ? bare[k] : to) : 0
                built[k] = SIMD4<UInt8>(simd_clamp(most[i], .zero, .one) * 255, rounding: .toNearestOrAwayFromZero)
            } }
            // Round a place under siege the ways know only where men can go at all, and what merely hinders them leaves the ways as they were; elsewhere they
            // are found again wherever the ground has changed.
            if stronghold != nil { if turned, mended { ways.mend(low / (Field.square / Field.cell), high / (Field.square / Field.cell), grid, firm, bare, built, bars: true, passable: true) } }
            else if mended { ways.mend(low / (Field.square / Field.cell), high / (Field.square / Field.cell), grid, going, bare, built, bars: setting == nil) }
            if turned { any = true }
            boxes((low, high))
        }
        return any
    }

    /// How much of a shot from one place does its work on a man at another: whatever stands across the last 16 units of its way may stop it, and what he stands in shelters him.
    package func through(from: SIMD2<Float>, to: SIMD2<Float>) -> Float {
        guard !built.isEmpty else { return 1 }
        let d = to - from, far = simd_length(d)
        var stops: UInt8 = 0, back: Float = 2
        while back <= min(16, far - 3) { stops = max(stops, built[index(to - d / far * back)].x); back += 2 }
        return (1 - Float(stops) / 255) * (1 - Float(built[index(to)].y) / 255)
    }
    /// How much of a charge of horse comes home: stakes and wire between it and its enemy stop most of it.
    package func ridden(from: SIMD2<Float>, to: SIMD2<Float>) -> Float {
        guard !built.isEmpty else { return 1 }
        let d = to - from, far = simd_length(d)
        var most: UInt8 = 0, back: Float = 0
        while back <= min(40, far) { most = max(most, built[index(to - d / max(far, 0.01) * back)].z); back += 2 }
        return 1 - 0.9 * Float(most) / 255
    }
    /// What stands between two bodies of men that would come to blows: 0 nothing, 1 a wall with a ladder or a bridge on it near by, 2 a wall and no way over.
    package func wall(between a: SIMD2<Float>, _ b: SIMD2<Float>) -> Int {
        guard !built.isEmpty else { return 0 }
        let far = simd_distance(a, b), n = max(Int(far / 2), 1)
        for k in 0...n {
            let p = simd_mix(a, b, SIMD2(repeating: Float(k) / Float(n))), c = index(p)
            guard built[c].x > 225, going[c] <= 0 else { continue }
            // A ladder's cells can be crossed, slowly, and still stop a shot as the wall does.
            for y in -8...8 { for x in -8...8 {
                let q = p + SIMD2(Float(x), Float(y)) * Float(Field.cell)
                guard q.x >= 0, q.y >= 0, q.x < Float(size.x), q.y < Float(size.y), case let i = index(q), built[i].x > 225, going[i] > 0 else { continue }
                return 1
            } }
            return 2
        }
        return 0
    }
    /// How much of a shell that bursts near him does its work on a man.
    package func bared(_ p: SIMD2<Float>) -> Float { built.isEmpty ? 1 : 1 - Float(built[index(p)].y) / 255 }
    /// How high a man stands at a place: the ground, and what is built on it.
    package func footing(at p: SIMD2<Float>) -> Float { built.isEmpty ? height(at: p) : height(at: p) + Float(built[index(p)].w) * (4 / 255) }
    /// How good a place is to stand at against an enemy who is at another, 0 to 1.
    func sheltered(_ p: SIMD2<Float>, from foe: SIMD2<Float>) -> Float { 1 - through(from: foe, to: p) }
}

extension Ways {
    /// What it costs to go from one square's stand to the next one's by whatever way there is between them: through a gap, over a bridge, round the end of a wall.
    private func around(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ low: SIMD2<Int>, _ high: SIMD2<Int>, _ grid: SIMD2<Int>, _ ground: UnsafeBufferPointer<Float>) -> Float {
        let wide = high.x - low.x + 1, tall = high.y - low.y + 1, c = Float(Field.cell)
        func cell(_ p: SIMD2<Float>) -> Int { (Int(p.y / c) - low.y) * wide + Int(p.x / c) - low.x }
        return withUnsafeTemporaryAllocation(of: Float.self, capacity: wide * tall) { far in
            for i in 0..<(wide * tall) { far[i] = .infinity }
            far[cell(a)] = 0
            func going(_ x: Int, _ y: Int) -> Float { x < 0 || y < 0 || x >= wide || y >= tall ? 0 : ground[(y + low.y) * grid.x + x + low.x] }
            let steps = [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)]
            for _ in 0..<12 {
                var better = false
                func look(_ x: Int, _ y: Int) {
                    let here = going(x, y)
                    guard here > 0 else { return }
                    var best = far[y * wide + x]
                    for (dx, dy) in steps {
                        let there = going(x + dx, y + dy)
                        // No one squeezes between two corners.
                        guard there > 0, dx == 0 || dy == 0 || going(x + dx, y) > 0 && going(x, y + dy) > 0 else { continue }
                        best = min(best, far[(y + dy) * wide + x + dx] + (dx != 0 && dy != 0 ? 1.4142135 : 1) * c * 0.5 * (1 / here + 1 / there))
                    }
                    if best < far[y * wide + x] { far[y * wide + x] = best; better = true }
                }
                for y in 0..<tall { for x in 0..<wide { look(x, y) } }
                for y in (0..<tall).reversed() { for x in (0..<wide).reversed() { look(x, y) } }
                if !better { break }
            }
            return far[cell(b)]
        }
    }
    /// Finds the ways again through the squares `low` to `high`, where the ground has changed. Near anything built, a way is whatever leads from square to square; elsewhere
    /// it is the straight one, as on a field as it was made. `bars`: whether anything there stops men altogether, as nothing does in trenches or in a city's houses.
    /// `passable`: only what changes where men can go at all counts as built.
    mutating func mend(_ low: SIMD2<Int>, _ high: SIMD2<Int>, _ grid: SIMD2<Int>, _ going: [Float], _ bare: [Float], _ built: [SIMD4<UInt8>], bars: Bool, passable: Bool = false) {
        let first = simd_max(low &- 2, .zero), last = simd_min(high &+ 2, squares &- 1), k = Field.square / Field.cell
        // Whether what is built in a square changes where men can go, for those about to be looked at and the next ones out.
        let from = first &- 2, across = last.x - from.x + 3
        var worked = [Bool](repeating: false, count: across * (last.y - from.y + 3))
        for y in max(from.y, 0)...min(last.y + 2, squares.y - 1) { for x in max(from.x, 0)...min(last.x + 2, squares.x - 1) {
            if bars { search: for v in (y * k)..<(y * k + k) { for u in (x * k)..<(x * k + k) where passable ? (going[v * grid.x + u] > 0) != (bare[v * grid.x + u] > 0) : built[v * grid.x + u] != .zero || going[v * grid.x + u] != bare[v * grid.x + u] {
                worked[(y - from.y) * across + x - from.x] = true
                break search
            } } }
        } }
        func near(_ s: SIMD2<Int>) -> Bool { let i = (s.y - from.y) * across + s.x - from.x; return (-1...1).contains { y in (-1...1).contains { x in worked[i + y * across + x] } } }
        going.withUnsafeBufferPointer { going in
            for y in first.y...last.y { for x in first.x...last.x { stand[y * squares.x + x] = Ways.place(y * squares.x + x, squares, grid, going) } }
            for y in first.y...last.y { for x in first.x...last.x {
                let s = SIMD2(x, y), here = near(s)
                for i in 0..<8 {
                    let t = s &+ Ways.steps[i], back = (i + 2) % 4 + (i / 4) * 4
                    guard t.x >= 0, t.y >= 0, t.x < squares.x, t.y < squares.y else { continue }
                    // From the one of the two that comes first, as when the field was made.
                    let (p, q) = i == 0 || i == 1 || i == 4 || i == 5 ? (s, t) : (t, s), a = stand[p.y * squares.x + p.x], b = stand[q.y * squares.x + q.x]
                    var c = Float.infinity
                    if a.x >= 0, b.x >= 0 {
                        c = here || near(t) ? around(a, b, simd_min(s, t) &* k, simd_min(simd_max(s, t) &* k &+ (k - 1), grid &- 1), grid, going) : Ways.straight(a, b, grid, going)
                    }
                    cost[(y * squares.x + x) * 8 + i] = c
                    cost[(t.y * squares.x + t.x) * 8 + back] = c
                }
            } }
        }
        if bars { reach() }
    }
}
