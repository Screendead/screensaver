import simd

/// What a general means to do with his army, corps by corps. No enemy ever sees it; the board draws it for whoever looks on.
package struct Scheme: Codable {
    package enum Kind: UInt32, Codable, CaseIterable {
        /// Break through; stand and hold; make a show of attacking; go round to where nobody looks; wait to be called; give way, to draw them on.
        case strike, hold, feint, flank, reserve, lure
    }
    package struct Move: Codable {
        package var kind: Kind
        /// The road it takes, from where it stood when it was told to where it is to be, a point every sixteen units or so.
        package var way: [SIMD2<Float>]
        /// When it sets out, in seconds of the battle, and how far along its way it has come, 0 to 1.
        package var sets: Float, done: Float = 0
        /// Its strength, in battalions.
        package var weight: Float
    }
    /// One for each corps, in the army's order.
    package var moves: [Move] = []
    /// When he made up his mind to this.
    package var made: Float = 0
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
