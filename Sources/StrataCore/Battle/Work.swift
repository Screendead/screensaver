import simd

/// Something men have made on a field, and can unmake: it shelters whoever is behind it, hinders whoever crosses it, or bars the way. It lies along a line from `a` to `b`,
/// and where it lies it stays: what creeps forward, a sap or a wall in the building, is made of one piece after another. A wall's outer face is on the left of that line,
/// and the walk its own men stand on, on the right.
package struct Work: Codable {
    package enum Kind: UInt32, Codable, CaseIterable {
        /// Dug: a bank of earth to stand behind, a trench to stand in, a gun's pit. Set up: stakes against horse, wire, a barricade, planks over water. Built: a wall, its
        /// towers and its gates, a house that can be held. Fallen: what is left of any of these.
        case parapet, trench, pit, stakes, wire, barricade, bridge, wall, tower, gate, house, rubble
    }
    package var a: SIMD2<Float>, b: SIMD2<Float>, width: Float, kind: Kind
    /// Whose it is, or -1.
    package var side: Int
    /// How much of it stands, 0 to 1: it grows while men are at work on it, and shot and shell take it down.
    package var stands: Float
    /// A gate thrown open by its own side, a drawbridge let down: nobody is barred until it is shut again.
    package var open = false

    package init(_ kind: Kind, from a: SIMD2<Float>, to b: SIMD2<Float>, width: Float, side: Int, stands: Float = 1) { (self.kind, self.a, self.b, self.width, self.side, self.stands) = (kind, a, b, width, side, stands) }
}

extension Work {
    /// What a work is to whoever is near it, when all of it stands. `stops`: how much of what is shot across it never arrives. `shelters`: how much less shot and shell do to
    /// whoever stands in it. `slows`: how much of their pace men lose crossing it, and `horse`, riders. `lifts`: how high men stand on it, in units, from where they see and
    /// shoot further and strike down. `tough`: how many shells of a field gun bring it down.
    package struct Worth { package var stops: Float = 0, shelters: Float = 0, slows: Float = 0, horse: Float = 0, lifts: Float = 0, tough: Float = 60 }

    /// How much of it stands, in eighths: what counts for soldiers, command and the staff's table changes only from one of these to the next.
    package var rank: Int { Int(min(max(stands, 0), 1) * 8) }
    private var built: Bool { kind == .wall || kind == .tower || kind == .gate || kind == .house }
    /// Whether it is down: a heap that can be climbed.
    package var fallen: Bool { built && rank < 3 }
    /// Whether nobody gets through it, or over it: a wall and its towers until they fall, a gate until it is opened or broken in.
    package var bars: Bool { (kind == .wall || kind == .tower || kind == .gate && !open) && !fallen }
    /// Whether men can cross by it what they could not cross without: planks over water, fascines in a ditch, a ladder or a belfry's bridge on a wall. Only when it is finished.
    package var carries: Bool { kind == .bridge && rank == 8 }
    /// Half as wide as it counts for: nothing is thinner than the cells of the ground can show.
    var half: Float { max(width / 2, 1.5) * (fallen ? 1.3 : 1) }

    package var worth: Worth {
        if fallen { return Worth(stops: 0.3, shelters: 0.3, slows: kind == .gate ? 0.3 : 0.5, horse: 0.85, tough: .infinity) }
        let s = Float(rank) / 8
        switch kind {
        case .parapet: return Worth(stops: 0.6 * s, slows: 0.3 * s, horse: 0.5 * s, tough: 60)
        case .trench: return Worth(stops: 0.2 * s, shelters: 0.7 * s, slows: 0.45 * s, horse: 0.8 * s, tough: 150)
        case .pit: return Worth(shelters: 0.6 * s, slows: 0.2 * s, horse: 0.5 * s, tough: 100)
        case .stakes: return Worth(slows: 0.25 * s, horse: 0.97 * s, tough: 30)
        case .wire: return Worth(slows: 0.85 * s, horse: 0.9 * s, tough: 50)
        case .barricade: return Worth(stops: 0.7 * s, shelters: 0.2 * s, slows: 0.8 * s, horse: s, tough: 40)
        case .bridge: return Worth(tough: 50)
        case .wall: return Worth(stops: 0.92, tough: 400)
        case .tower: return Worth(stops: 1, tough: 700)
        case .gate: return Worth(stops: open ? 0 : 0.9, tough: 150)
        case .house: return Worth(stops: 0.8 * s, shelters: 0.6 * s, slows: 0.6 * s, horse: s, tough: 80)
        case .rubble: return Worth(stops: 0.3 * s, shelters: 0.3 * s, slows: 0.5 * s, horse: 0.85 * s, tough: .infinity)
        }
    }
    /// What a wall's walk is to its own men: they stand as high as it, behind its battlements.
    static let walk = Worth(shelters: 0.25, lifts: 3)

    /// All that the cells of the ground are told of it, in one number: it is laid anew when this changes.
    var told: UInt32 { UInt32(rank) | (open ? 16 : 0) | kind.rawValue << 5 }
}
