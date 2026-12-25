import simd

/// The next few places on a unit's way.
package struct Route: Codable, ExpressibleByArrayLiteral {
    package static let most = 8
    private var points = SIMD16<Float>(), at = 0, end = 0
    package init(arrayLiteral: SIMD2<Float>...) { self.init(arrayLiteral) }
    package init(_ way: some Sequence<SIMD2<Float>>) { for p in way.prefix(Route.most) { append(p) } }
    package mutating func append(_ p: SIMD2<Float>) {
        guard end < Route.most else { return }
        (points[2 * end], points[2 * end + 1]) = (p.x, p.y)
        end += 1
    }
    package var first: SIMD2<Float>? { at < end ? SIMD2(points[2 * at], points[2 * at + 1]) : nil }
    package var last: SIMD2<Float>? { at < end ? SIMD2(points[2 * end - 2], points[2 * end - 1]) : nil }
    package var isEmpty: Bool { at >= end }
    package mutating func removeFirst() { at += 1 }
}

/// A body of men under one captain. Its men are the battle's own; here is where they ought to be.
package struct Unit: Codable {
    package let side: Int, corps: Int, troop: Troop, arm: Arm
    /// Men it began with, and the index of the first of them among all soldiers.
    package let men: Int, first: Int
    /// Where its front rank's middle stands, the way it looks, and how it is drawn up.
    package var at: SIMD2<Float>, face: SIMD2<Float>, shape: Shape = .block
    /// The way it has still to go, and the way it is to look once there.
    package var way = Route(), look: SIMD2<Float>
    /// Its place in its corps's battle line and the way it looks there: as things stand; where the line is to be drawn up in the end; and, while
    /// the corps marches, how far to the right of its standard and behind it.
    package var station: SIMD2<Float>, front: SIMD2<Float>, post: SIMD2<Float>, facing: SIMD2<Float>, berth = SIMD2<Float>()
    package var charges = false, holdsFire = false, phantom = false
    /// The enemy unit its men shoot at, and the one it has gone for.
    package var target: Int?, quarry: Int?
    package var report: Report
    /// The sides that see it, a bit for each.
    package var seenBy: UInt8 = 0
    package var seen: Bool { seenBy != 0 }
    /// The side whose colours it wears.
    package var colours: Int
    /// The nearest of its own, whom it keeps clear of until it is near the enemy; -1 for none. And how near he is, as far as its captain knows.
    var beside = SIMD8<Int32>(repeating: -1), foe = Float.greatestFiniteMagnitude
    /// How it goes round others of its own (Command+Order.swift): turned so far from its way, or waiting; the seconds until it looks again; for how long it has been held up; how it went last; and how fast it goes, which
    /// changes by and by.
    var veer: Float = 0, waits = false, eyes: Float = 0, held: Float = 0, moved = SIMD2<Float>(), speed: Float = 0
    /// Until when its ranks are open for others to go through, 0 if they are not; and until when it stands in a block, because others left it no room for a line.
    var opens: Float = 0, narrow: Float = 0
    /// Whether it still keeps its distance from the others of its side.
    var orderly: Bool { (foe > 240 || drill.tank) && !charges && report.engaged < 0.04 }
    /// Whether nobody else can go through it: it stands shoulder to shoulder, or has a body.
    var solid: Bool { drill.long > 0 || drill.range == 0 && shape != .loose }
    /// Seconds since the enemy came between it and its seat.
    package var cut: Float = 0
    /// Seconds since it was caught between enemies on two sides.
    package var beset: Float = 0
    /// Whether it is still to come by air: nobody finds it on the field until then. Seconds for which it lies scattered because something comes at it from
    /// above, and how much it has learned to keep out of sight from there, 0 to 1.
    package var aboard = false, scared: Float = 0, wary: Float = 0
    /// Whether it feels it: horse and light troops live off the land for longer.
    package var lost: Bool { cut > (arm == .horse || arm == .rangers ? 18 : 6) }

    package var drill: Drill { troop.drill }
    package var fights: Bool { report.men >= 1 && !phantom && !aboard }
    /// Its strength in battalions of foot.
    package var strength: Float { report.men * drill.worth / 500 }
    /// How fast it is to go, whatever its drill says; 0 for as that has it. And whether it goes over the top, where a line stays a line.
    package var gait: Float = 0, level = false
    /// Whether it is on its way out of a fire; and the seconds until it can lay smoke again: for the first few of them nobody sees it to aim at.
    var flees = false, smoke: Float = 0
    static let smokes: Float = 30
    package var screened: Bool { smoke > Unit.smokes - 7 }
    /// Whether its line is the long thin one of an assault, so many ranks deep and its men so much further apart.
    package var spread = false
    /// Whether they keep as close to each other as a room needs.
    package var tight = false
    static let spread: (deep: Float, gap: Float) = (2, 1.5)
    /// Whether its camp is a park or picket lines, not rings of men round their fires.
    var parks: Bool { drill.long > 0 || arm == .horse || arm == .guns && drill.dress == 0 }
    /// What its men are told it is (Post.kind).
    package var kind: UInt32 { UInt32(troop.slot) | arm.rawValue << 8 | (parks ? 4096 : 0) }
    /// Its men in hand, where heads are counted.
    var heads: Float { report.men * drill.heads }

    package init(side: Int, corps: Int, troop: Troop, men: Int, first: Int, at: SIMD2<Float>, face: SIMD2<Float>, shape: Shape = .line) {
        (self.side, self.corps, self.troop, arm, self.men, self.first, self.at, self.face, self.shape, colours) = (side, corps, troop, troop.arm, men, first, at, face, shape, side)
        (look, station, front, post, facing) = (face, at, face, at, face)
        report = Report(men: Float(men), at: at)
        report.at = middle
    }

    /// Men in a rank, and units between men.
    package func order(_ n: Float) -> (files: Float, gap: Float) {
        let gap = scared > 0 && arm != .guns ? drill.gap * 1.5 : drill.gap
        func files(_ deep: Float) -> Float { max((n / deep).rounded(.up), 1) }
        switch shape {
        case .column: return (max(min(drill.chariot ? files(drill.deep) : drill.long > 0 ? 1 : drill.men < 40 && drill.heads > 1 ? 2 : arm == .guns ? 2 : arm == .horse ? 6 : 10, n), 1), gap)
        case .line: return spread ? (files(Unit.spread.deep), gap * Unit.spread.gap) : (files(drill.deep), gap)
        case .block: return (max((n * 1.8).squareRoot().rounded(.up), 1), tight ? 3.4 : gap)
        // Ranks opened to let others through are the deeper for it, and no wider.
        case .loose: return (files(opens > 0 ? drill.deep * 1.7 : drill.men < 40 && drill.missile > 0 ? drill.deep : 4), gap * 1.7)
        case .wedge, .ring: return (max(n.squareRoot().rounded(.up), 1), gap)
        }
    }
    /// How far its ranks reach back from its front, and half as wide as it stands.
    package var extent: SIMD2<Float> {
        let n = max(report.men, 1), o = order(n)
        switch shape {
        case .wedge: return SIMD2(n.squareRoot() * o.gap, n.squareRoot() * o.gap)
        case .ring: let r = (n / .pi).squareRoot() * o.gap; return SIMD2(2 * r, r)
        default: return SIMD2((n / o.files).rounded(.up) * o.gap, o.files * o.gap / 2)
        }
    }
    /// Where the middle of its men should be.
    package var middle: SIMD2<Float> { at - face * extent.x / 2 }
}

extension Drill {
    /// Whether it is drilled to stand so. Heavy troops have no open order, and light ones nothing else to speak of.
    func knows(_ shape: Shape) -> Bool { knows >> shape.rawValue & 1 == 1 }
}

/// Someone in command, where he stands. A captain is with his men (Unit.report.at) and is not listed.
package struct Officer: Codable {
    package var at: SIMD2<Float>, side: Int
    /// 0 the general, 1 a marshal.
    package var rank: Int, corps: Int
    package var alive = true
}

/// Something set off by command rather than by a gun: a mine, a magazine, a barrage of rockets.
package struct Strike {
    package enum Kind: UInt32 {
        case shell, mine, magazine, rocket
        /// What armour it goes through (ABOVE in Shaders/Battle/Rigs.metal).
        var pierce: Float { [1.5, 3.2, 2.4, 3.2][Int(rawValue)] }
    }
    /// It flies from one place to the other in `delay` seconds, and bursts there `size` units wide either side.
    package var from: SIMD2<Float>, to: SIMD2<Float>, delay: Float, size: Float, side: Int, kind: Kind
}
