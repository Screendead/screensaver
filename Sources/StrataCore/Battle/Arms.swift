import simd

/// What a unit is for. Command, its networks and the staff know these six; what fills each of them is for the age to say (Troop). The raw value is its number in
/// Shaders/Battle/Common.metal, and so for Shape and Post.
package enum Arm: UInt32, CaseIterable, Codable {
    /// Line infantry; riflemen; cavalry; artillery, a man for each gun; light troops who see far and hide well; saboteurs.
    case foot, rifles, horse, guns, rangers, raiders
}

/// A sort of troops of one age: a row of Drill.table, sixteen to an age. Its place among them is its number for the soldiers.
package struct Troop: Hashable, Codable {
    package let row: UInt8
    package init(_ era: Era, _ slot: Int) { row = UInt8(era.number * 16 + slot) }
    package var slot: Int { Int(row & 15) }
    package var drill: Drill { Drill.table[Int(row)] }
    package var arm: Arm { drill.arm }
    /// In the words of its age.
    package var name: String { Age.of[Int(row) / 16].troops[slot].name }
}
extension Era {
    package var number: Int { Era.allCases.firstIndex(of: self)! }
    package var age: Age { Age.of[number] }
    package var troops: [Troop] { age.troops.indices.map { Troop(self, $0) } }
    /// What mostly fills an arm; nil if this age has none of it.
    package func troop(_ arm: Arm) -> Troop? { troops.first { $0.arm == arm } }
}

/// How a unit stands: a marching column that follows its own trail, a line, a block, a wedge with its point at the post,
/// a ring that faces every way, and open order.
package enum Shape: UInt32, CaseIterable, Codable {
    case column, line, block, wedge, ring, loose
}

/// What each sort of troops can do (Drill in Shaders/Battle/Common.metal). Distances are units (a point of a 1728-point screen, 0.4 m), times ticks (thirtieths of
/// a second). A second of battle is 3.75 of whoever looks on, so that a metre a second of his is 9.4 units a second here.
package struct Drill {
    /// Units a second on open ground, marching and charging.
    package var pace: Float, rush: Float
    /// Hand to hand: how far, how much of a man's health (1) a blow takes on average, ticks between blows.
    package var reach: Float, blow: Float, beat: Float
    /// Shots: how far (0: none), what one that hits takes on average, ticks to load, units a second in flight, how far off its mark it falls for each unit
    /// flown, and how far its burst reaches (0: it strikes one man).
    package var range: Float = 0, shot: Float = 0, load: Float = 0, flight: Float = 0, stray: Float = 0, burst: Float = 0
    package var health: Float = 1, weight: Float = 1
    /// Between men in close order, and how many men a unit has.
    package var gap: Float, men: Float
    /// How far it sees, and how close an enemy must come to see it when it hides.
    package var sight: Float = 190, hides: Float = 55
    /// How much room a man takes up, either side, and how quickly he changes his pace, in units a second each second.
    package var wide: Float = 0.95, limber: Float = 110
    /// How a man of it is drawn on the strategist's map: half as long and half as wide, in points of `line`, either way of two bars that cross; and how round.
    package var bars: (Float, Float, Float, Float), round: Float = 0
    /// Men in a file when it stands in line.
    package var deep: Float = 5
    /// What one man of it is worth, in men of foot of the age of powder: what an army pays for him, and how a staff counts him; and for how many he counts where
    /// heads are counted. An age that fought with fewer men has them count for more, so that its battalions weigh with command what any battalion does.
    package var worth: Float = 1, heads: Float = 1
    /// If it has a body longer than a man (a chariot, an engine, a tank; `wide` is half its breadth): half its length, how fast it turns, in radians a second, on the
    /// spot from 1.2 on, and how fast its turret does; 0 if it has none.
    package var long: Float = 0, turn: Float = 0, swing: Float = 0
    /// What its armour keeps out and what its shots go through: each step that armour is ahead lets a third of the harm in, and nothing gets through more than a step and a half.
    package var armour: Float = 0, pierce: Float = 0
    /// How much of what is fired at a man finds him while he keeps still: men who lie down show little of themselves.
    package var low: Float = 1
    /// Shots one after another each time it fires, and how long its spears are.
    package var rounds: Float = 1, pole: Float = 0
    /// The shader reads a whole word here, and an enumeration is one byte of it.
    package var arm: Arm = .foot
    private var rest: (UInt8, UInt8, UInt8) = (0, 0, 0)
    /// The shapes it is drilled to stand in, a bit for each.
    package var knows: UInt32 = 0
    /// What it is drawn as, if it has a body, and what it shoots.
    package var craft: UInt32 = .max, missile: UInt32 = 0
    /// What its men wear and carry, as a camera sees them (Dress); 0 as in the age of powder.
    package var dress: UInt32 = 0

    /// Every age's, where a staff can look things up by the million.
    static let table: UnsafePointer<Drill> = {
        let p = UnsafeMutablePointer<Drill>.allocate(capacity: 16 * Age.of.count)
        for (e, a) in Age.of.enumerated() { for i in 0..<16 { (p + 16 * e + i).initialize(to: a.troops[min(i, a.troops.count - 1)].drill) } }
        return UnsafePointer(p)
    }()
}
/// What a shot is and how it flies (Shaders/Battle/Rigs.metal): a musket's or a cannon's, as the age of powder had them; what is drawn or thrown by arm, which falls
/// among them; what an engine shoots flat, and what it hurls; rifles and machine guns; guns that shoot flat, and those that shoot over; rockets; missiles that
/// follow their mark, and the slow ones that do it on four rotors.
package enum Missile: UInt32 { case ball, arrow, stone, bolt, boulder, bullet, gun, shell, rocket, steered, copter }

/// Shaders/Battle/Troop.metal has them, in this order.
package enum Dress: UInt32 { case powder, tower, axe, bow, legion, phalanx, sling, plate, pike, crossbow, rifle, machineGun, squad, tube, rider, knight }

package func shapes(_ s: Shape...) -> UInt32 { s.reduce(0) { $0 | 1 << $1.rawValue } }

/// What a unit's soldiers are told, every tick.
package struct Post {
    /// The place its front rank's middle stands, and the way it looks (a unit vector).
    package var at = SIMD2<Float>(), face = SIMD2<Float>(1, 0)
    /// Where its shots go, x below 0 for nowhere, and how far round there.
    package var aim = SIMD2<Float>(-1, -1), around: Float = 0
    /// Men in a rank, units between men, units a second.
    package var files: Float = 20, gap: Float = 2, pace: Float = 14
    package var side: UInt32 = 0, kind: UInt32 = 0, shape: UInt32 = Shape.block.rawValue, flags: UInt32 = 0
    /// `kind`: its troop's slot, and what else Unit.kind says of it. Men it began with; the index of the first among all soldiers; the side whose colours it wears: if not its own, that side does not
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
    package static let aboard: UInt32 = 512     // it is still in the air: nobody sees it or touches it
    package static let camped: UInt32 = 256     // its men lie in camp, round their fires or by their horses and guns; `files` and `gap` are the camp's (Shaders/Battle/EveCamp.metal)
    package static let smoke: UInt32 = 2048    // it backs off behind smoke
    package static let level: UInt32 = 1024    // it goes over the top: at a run, and still in line
    package static let hemmed: UInt32 = 4096   // it has a wall to keep, and none of its men follows an enemy out over it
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
