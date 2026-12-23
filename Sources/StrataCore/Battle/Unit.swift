import simd

/// A body of men under one captain. Its men are the battle's own; here is where they ought to be.
package struct Unit: Codable {
    package let side: Int, corps: Int, arm: Arm
    /// Men it began with, and the index of the first of them among all soldiers.
    package let men: Int, first: Int
    /// Where its front rank's middle stands, the way it looks, and how it is drawn up.
    package var at: SIMD2<Float>, face: SIMD2<Float>, shape: Shape = .block
    /// The way it has still to go.
    package var way: [SIMD2<Float>] = []
    package var charges = false, holdsFire = false, phantom = false
    /// The enemy unit its men shoot at.
    package var target: Int?
    package var report: Report
    /// Whether any enemy knows where it is.
    package var seen = false
    /// The side whose colours it wears.
    package var colours: Int

    package var drill: Drill { arm.drill }
    package var strength: Float { report.men / Float(men) }
    package var fights: Bool { report.men >= 1 && !phantom }

    package init(side: Int, corps: Int, arm: Arm, men: Int, first: Int, at: SIMD2<Float>, face: SIMD2<Float>) {
        (self.side, self.corps, self.arm, self.men, self.first, self.at, self.face, colours) = (side, corps, arm, men, first, at, face, side)
        report = Report(men: Float(men), at: at)
        report.at = middle
    }

    /// Men in a rank, and units between men.
    package func order(_ n: Float) -> (files: Float, gap: Float) {
        let gap = drill.gap
        switch shape {
        case .column: return (max(min(arm == .guns ? 2 : 8, n), 1), gap)
        case .line: return (max((n / (arm == .guns ? 1 : 4)).rounded(.up), 1), gap)
        case .block: return (max((n * 1.8).squareRoot().rounded(.up), 1), gap)
        case .loose: return (max((n / 3).rounded(.up), 1), gap * 1.9)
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

/// An order on its way down, or a report on its way up, for the eye.
package struct Signal {
    package var from: SIMD2<Float>, to: SIMD2<Float>, side: Int
    /// Who gives it: 0 the general, 1 a marshal, 2 a captain.
    package var rank: Int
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
    package enum Kind: UInt32 { case shell, mine, magazine, rocket }
    /// It flies from one place to the other in `delay` seconds, and bursts there `size` units wide either side.
    package var from: SIMD2<Float>, to: SIMD2<Float>, delay: Float, size: Float, side: Int, kind: Kind
}
