import simd

/// What a general means to do with his army. No enemy ever sees it; the board draws it for whoever looks on.
package struct Scheme: Codable {
    package enum Kind: UInt32, Codable, CaseIterable {
        /// Break through; stand and hold; make a show of attacking; go round to where nobody looks; wait to be called; give way, to draw them on.
        case strike, hold, feint, flank, reserve, lure
    }
    /// Troops with one task between them.
    package struct Body: Codable {
        package var kind: Kind
        /// Whether this is what the whole army is about, or only what one corps does meanwhile.
        package var great: Bool
        /// The same for as long as its orders are.
        package var key: Int
        /// The road before it, from the front edge of its troops, a point every sixteen units or so. To hold: that edge, and a place in front of it. To wait: where it stands.
        package var way: [SIMD2<Float>]
        /// Its strength, in battalions; when it may set out, and when it was told, in seconds of the battle.
        package var weight: Float, sets: Float, made: Float
        /// How many others go the same way along the same road to the left of it.
        package var lane = 0
        /// Whether it is short, and to be drawn as fine as that.
        package var slim = false
        /// Of the general's map, those still ahead of it; and the corps that carry it out.
        var spots: [Int32], corps: [Int] = []
        /// Whether its troops are locked in the fight, and it reaches no further than they push; where they were a while ago, and when; and whether they have hardly moved since.
        var shut: Bool? = nil, post: SIMD2<Float>? = nil, since: Float? = nil, slow: Bool? = nil
    }
    package var bodies: [Body] = []
    /// When he last changed his mind.
    package var made: Float = 0
    /// The corps his last order named, if it was for one of them.
    var told: Int? = nil
    /// The plan he last gave out by day, in his words.
    var spoken: String? = nil
    /// Great bodies so far.
    var serial = 0
}

/// What a side fights to keep: the enemy who takes it has beaten it.
package struct Seat: Codable {
    package var at: SIMD2<Float>
    /// How near it is to falling, 0 to 1, and when it fell.
    package var threat: Float = 0, fell: Float?
}

/// Who has the upper hand where, for the eye: of each square of 32 units, how much of it is each side's, 0 to 1 and not above 1 in all.
package struct Sway {
    package let size: SIMD2<Int>
    package internal(set) var held: [SIMD4<Float>]
    private var toward: [SIMD4<Float>], heavy: UnsafeMutablePointer<Float>
}

extension Sway {
    init(_ field: SIMD2<Int>) {
        size = SIMD2((field.x + 31) / 32, (field.y + 31) / 32)
        held = Array(repeating: .zero, count: size.x * size.y)
        toward = held
        heavy = .allocate(capacity: held.count * 4)
    }
    /// Counts the strength about each square, every side's as it truly is. A lone battalion holds what is near it, and thin air belongs to whoever had it last.
    mutating func count(_ units: UnsafeMutableBufferPointer<Unit>) {
        let n = held.count
        heavy.update(repeating: 0, count: 4 * n)
        for u in units where u.fights {
            let c = simd_clamp(SIMD2(whole: u.report.at / 32), .zero, size &- 1)
            heavy[u.side * n + c.y * size.x + c.x] += u.strength
        }
        for s in 0..<4 { Chart.blur(heavy + s * n, size, 2.6) }
        for i in 0..<n {
            let w = SIMD4(heavy[i], heavy[n + i], heavy[2 * n + i], heavy[3 * n + i]), all = w.sum()
            guard all > 0.05 else { continue }
            let sure = min(all / 0.6, 1), two = w * w
            toward[i] += (two / two.sum() - toward[i]) * sure
        }
    }
    /// `ease`: how much of the way there it goes, 0 to 1.
    mutating func shift(_ ease: Float) { for i in held.indices { held[i] += (toward[i] - held[i]) * ease } }
    func free() { heavy.deallocate() }
}
