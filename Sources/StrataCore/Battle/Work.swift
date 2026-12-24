import simd

/// Something men have made on a field, and can unmake: it shelters whoever is behind it, hinders whoever crosses it, or bars the way. It lies along a line from `a` to `b`.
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

    package init(_ kind: Kind, from a: SIMD2<Float>, to b: SIMD2<Float>, width: Float, side: Int, stands: Float = 1) { (self.kind, self.a, self.b, self.width, self.side, self.stands) = (kind, a, b, width, side, stands) }
}
