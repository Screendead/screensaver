import simd

/// What a unit is and how it fights. The raw value is its number in Shaders/Battle/Common.metal, and so for Shape and Post.
package enum Arm: UInt32, CaseIterable, Codable {
    /// Line infantry; riflemen; cavalry; artillery, a man for each gun; light troops who see far and hide well; saboteurs.
    case foot, rifles, horse, guns, rangers, raiders

    package var drill: Drill { Drill.table[Int(rawValue)] }
}

/// How a unit stands: a marching column that follows its own trail, a line, a block, a wedge with its point at the post,
/// a ring that faces every way, and open order.
package enum Shape: UInt32, CaseIterable, Codable {
    case column, line, block, wedge, ring, loose
}

/// What each arm can do. Distances are units (a point of a 1728-point screen), times ticks (thirtieths of a second).
package struct Drill {
    /// Units a second on open ground, marching and charging.
    package var pace: Float, rush: Float
    /// Hand to hand: how far, how much of a man's health (1) a blow takes on average, ticks between blows.
    package var reach: Float, blow: Float, beat: Float
    /// Shots: how far (0: none), what one that hits takes on average, ticks to load, units a second in flight, how far off its mark it falls for each unit
    /// flown, and how far its burst reaches (0: it strikes one man).
    package var range: Float, shot: Float, load: Float, flight: Float, stray: Float, burst: Float
    package var health: Float, weight: Float
    /// Between men in close order, and how many men a unit has.
    package var gap: Float, men: Float
    /// How far it sees, and how close an enemy must come to see it when it hides.
    package var sight: Float, hides: Float

    /// `of`, where a staff can look things up in it by the million.
    static let table: UnsafePointer<Drill> = { let p = UnsafeMutablePointer<Drill>.allocate(capacity: of.count); p.initialize(from: of, count: of.count); return UnsafePointer(p) }()
    package static let of: [Drill] = [
        Drill(pace: 22, rush: 34, reach: 2.6, blow: 0.018, beat: 20, range: 0, shot: 0, load: 0, flight: 0, stray: 0, burst: 0,
              health: 1.0, weight: 1, gap: 2.1, men: 500, sight: 190, hides: 55),
        Drill(pace: 22, rush: 30, reach: 2.2, blow: 0.0132, beat: 20, range: 130, shot: 0.25, load: 130, flight: 1575, stray: 0.07, burst: 0,
              health: 0.8, weight: 1, gap: 2.3, men: 400, sight: 200, hides: 55),
        Drill(pace: 48, rush: 80, reach: 3.0, blow: 0.041, beat: 16, range: 0, shot: 0, load: 0, flight: 0, stray: 0, burst: 0,
              health: 1.6, weight: 3, gap: 3.4, men: 180, sight: 240, hides: 90),
        Drill(pace: 14, rush: 14, reach: 2.0, blow: 0.024, beat: 12, range: 620, shot: 1.12, load: 130, flight: 975, stray: 0.042, burst: 4,
              health: 1.5, weight: 8, gap: 9.0, men: 14, sight: 200, hides: 60),
        Drill(pace: 32, rush: 42, reach: 2.2, blow: 0.018, beat: 20, range: 100, shot: 0.25, load: 75, flight: 1575, stray: 0.035, burst: 0,
              health: 0.8, weight: 1, gap: 5.0, men: 90, sight: 330, hides: 32),
        Drill(pace: 30, rush: 40, reach: 2.4, blow: 0.144, beat: 11, range: 0, shot: 0, load: 0, flight: 0, stray: 0, burst: 0,
              health: 2.4, weight: 1, gap: 3.0, men: 24, sight: 200, hides: 16),
    ]
}

/// What a unit's soldiers are told, every tick.
package struct Post {
    /// The place its front rank's middle stands, and the way it looks (a unit vector).
    package var at = SIMD2<Float>(), face = SIMD2<Float>(1, 0)
    /// Where its shots go, x below 0 for nowhere, and how far round there.
    package var aim = SIMD2<Float>(-1, -1), around: Float = 0
    /// Men in a rank, units between men, units a second.
    package var files: Float = 20, gap: Float = 2, pace: Float = 14
    package var side: UInt32 = 0, arm: UInt32 = 0, shape: UInt32 = Shape.block.rawValue, flags: UInt32 = 0
    /// Men it began with; the index of the first among all soldiers; the side whose colours it wears: if not its own, that side does not
    /// take it for an enemy until it charges.
    package var men: UInt32 = 0, first: UInt32 = 0, colours: UInt32 = 0
    /// Battle's own word to the soldiers (Shaders/Battle/Common.metal). Command leaves it alone.
    package var orders: UInt32 = 0

    package static let charge: UInt32 = 1       // go for any foe in sight rather than keep rank
    package static let holdFire: UInt32 = 2
    package static let hidden: UInt32 = 4       // no enemy knows it is there
    package static let phantom: UInt32 = 8      // an illusion: it cannot strike, and one touch ends each of its men
    package static let beaten: UInt32 = 16      // its side has lost: every man runs
    package static let victor: UInt32 = 32      // its side has won
    package static let beset: UInt32 = 128      // the enemy is on two sides of it, or behind it: it breaks in seconds
    package static let camped: UInt32 = 256     // its men lie in camp, round their fires or by their horses and guns; `files` and `gap` are the camp's (Shaders/Battle/EveCamp.metal)
    package static let cut: UInt32 = 64         // the enemy stands between it and its seat: its nerve wears away, and it is short of powder
}

/// What a unit last reported of itself.
package struct Report: Codable {
    /// Men in hand, and men running.
    package var men: Float = 0, broken: Float = 0
    /// The middle of the men in hand, and how far from it they stand, on average.
    package var at = SIMD2<Float>(), spread: Float = 0
    /// Of the men in hand: how steady on average, 0 to 1, and what part of them has a foe within reach.
    package var nerve: Float = 1, engaged: Float = 0

    package init(men: Float = 0, broken: Float = 0, at: SIMD2<Float> = .zero, spread: Float = 0, nerve: Float = 1, engaged: Float = 0) {
        (self.men, self.broken, self.at, self.spread, self.nerve, self.engaged) = (men, broken, at, spread, nerve, engaged)
    }
}
