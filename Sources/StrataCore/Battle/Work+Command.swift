import simd

/// What the soldiers' roads know of the works (Paths, in Strata). They were made when the works listed in `known` barred the way or carried men over; once others do,
/// new roads are made from those, `next`, and taken up at tick `due`, however long they took: so a battle is always the same battle.
package struct Surveys: Codable {
    package var known: [Int] = [], next: [Int]?, due = 0
}

/// Works as command keeps them. Whoever builds or batters changes `works`; what that means for the ground, the ways over it and the staff's table follows at the end of
/// each advance, and for the soldiers with their next tick. A work's place and kind stay as they were when it was raised.
extension Command {
    /// Something is begun, or stands already: its number, for whoever works on it.
    @discardableResult package func raise(_ w: Work) -> Int { works.append(w); return works.count - 1 }
    /// Men at work on it add to it, `by` of the whole; whoever pulls it down takes from it.
    package func labour(on i: Int, by: Float) { works[i].stands = min(max(works[i].stands + by, 0), 1) }
    /// So many shells of a field gun have struck it.
    package func wear(_ i: Int, _ shells: Float) { works[i].stands = max(works[i].stands - shells / works[i].worth.tough, 0) }

    /// What a burst `size` units wide either way, as heavy as `hurt` (a field gun's shell: 1.12), does to a work: in shells of a field gun, most where it bursts on it.
    /// The soldiers count the same (Works.metal).
    static func battered(_ w: Work, at: SIMD2<Float>, size: Float, hurt: Float) -> Float {
        let ab = w.b - w.a, t = min(max(simd_dot(at - w.a, ab) / max(simd_length_squared(ab), 1e-6), 0), 1), off = max(simd_distance(at, w.a + ab * t) - w.half, 0)
        return off < size ? hurt * size / 4 * (1 - off / size) : 0
    }
    /// A burst on the staff's table. The soldiers' own bursts are counted where they fall, and heard with their reports.
    package func batter(at: SIMD2<Float>, size: Float, hurt: Float) {
        // Most are nowhere near.
        let hit = works.withUnsafeBufferPointer { w in w.indices.filter { i in
            let a = w[i].a, b = w[i].b, r = size + w[i].width
            return min(a.x, b.x) - r < at.x && max(a.x, b.x) + r > at.x && min(a.y, b.y) - r < at.y && max(a.y, b.y) + r > at.y
        } }
        for i in hit { let shells = Command.battered(works[i], at: at, size: size, hurt: hurt); if shells > 0 { wear(i, shells) } }
    }

    /// The works that decide where men can go at all.
    package static func roadworks(_ works: [Work]) -> [Int] { works.indices.filter { works[$0].bars || works[$0].carries } }
    /// The ground as the soldiers' roads are to know it: with those works whole, and nothing else on it.
    /// It is made from the ground as it was before anything was built, so that whoever makes it on another thread shares nothing with the field that command
    /// goes on building on: else every change to a work would copy the whole of the field's cells.
    package static func ground(_ field: Field, _ works: [Work], roads: [Int]) -> Field {
        var f = field.cleared
        // On a front and in a city the ways are those of the first day: what has been shot to pieces since would lead a battle that is taken up again by others than one that
        // was never put away.
        if field.setting != nil { var first = f; first.lay(field.works); f.ways = first.ways }
        f.lay(roads.map { var w = works[$0]; (w.stands, w.open) = (1, false); return w })
        // With none of them, it is still a field that has been built on.
        if f.built.isEmpty, !works.isEmpty { (f.firm, f.built) = (f.going, [SIMD4<UInt8>](repeating: .zero, count: f.going.count)) }
        return f
    }

    /// The ground, and the ways over it, take up what has changed among the works since they were last told.
    func relay() {
        // There are hundreds of them on a front, and something is hit all the time: on the table they are laid anew now and then.
        if field.setting != nil, imagined, campaign?.attack.map({ time < $0.lifts || time - Reckoning.step >= $0.lifts }) ?? (ticks % 450 != 0) { return }
        guard works.count != laid.count || zip(works, laid).contains(where: { $0.told != $1 }) else { return }
        let changed = works.indices.filter { $0 >= laid.count || laid[$0] != works[$0].told }
        laid = works.map(\.told)
        // A bank, a ditch or a row of stakes bars nobody: the ways stay as they are.
        let turned = field.lay(works, changed: changed, mended: field.setting != nil || changed.contains { [.wall, .tower, .gate, .bridge, .house].contains(works[$0].kind) }) { relaid.append($0) }
        router.ways = field.ways
        guard turned else { return }
        turnings += 1
        // In a city the only map of the kind is a tank's, by the streets, and no house stands in those.
        if besieging == nil, campaign == nil { for s in staffs { for c in s.corps.indices where !s.corps[c].wary { router.distances(to: s.corps[c].objective, into: s.far[c]) } } }
        // Whoever is thinking a plan over keeps the map he began with.
        if !imagined, let old = atlas { atlas = Atlas(old, over: field.ways, router: router); council = atlas.map(Council.init) }
    }
}
