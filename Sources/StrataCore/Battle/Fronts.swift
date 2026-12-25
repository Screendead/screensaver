import simd

/// What a field of trenches or a city is made of beside its land and its works, for whoever draws it and whoever draws men up in it.
package struct Setting {
    package enum Roof: UInt32 { case gable, hip, flat, saw, tower, church, cellar }
    /// A house, as its roof shows it from above. It is one of the field's works too, so that it can be held and brought down: the first building is `Setting.first` among them,
    /// and the others follow in order.
    package struct Building { package var at: SIMD2<Float>, way: SIMD2<Float>, half: SIMD2<Float>, height: Float, roof: Roof, tone: Float }
    package struct Line {
        package enum Kind: UInt32 { case street, kerb, rail, tram }
        package var a: SIMD2<Float>, b: SIMD2<Float>, width: Float, kind: Kind
        /// How far along its way it begins.
        package var from: Float = 0
    }
    /// The ground between streets, with its corners in order: a yard, a park, a square paved over, or a railway's.
    package struct Plot { package enum Kind: UInt32 { case yard, park, square, rails }; package var corners: [SIMD2<Float>], kind: Kind }
    /// A building that is worth having, for what it looks down on: which of the buildings it is, its middle, the way it lies and the way it looks, how many rooms it has in each of its two
    /// rows, and the house next door, if there is one, and at which end.
    package struct Keep {
        package enum Kind { case bridge, square, station, crossroads }
        package var house: Int, at: SIMD2<Float>, way: SIMD2<Float>, front: SIMD2<Float>, half: SIMD2<Float>, commands: SIMD2<Float>, kind: Kind, rooms: Int, beside: Int?, end: Float
    }
    package var keeps: [Keep] = []
    package var buildings: [Building] = [], first = 0, lines: [Line] = [], plots: [Plot] = [], cars: [Piece] = []
    /// Shell holes that were there before the battle: where, and how wide either side.
    package var craters: [SIMD3<Float>] = []
    /// How torn up the ground is, 0 to 1, of every fourth cell across and down; and what is left of the trees there.
    package var churn: [Float] = [], snags: [SIMD2<Float>] = []
    /// Of each side, its lines from the foremost back, each as places every few units along the front.
    package var trace: [[[SIMD2<Float>]]] = []

    /// A piece of ground without a strip `by` wide along its edge.
    package static func inside(_ corners: [SIMD2<Float>], _ by: Float) -> [SIMD2<Float>] { Lot(corners: corners).inside(by).corners }
}

extension Engagement {
    /// The country a front or a city lies in; nil where the seed draws one.
    var country: Landform? { switch action { case .trenches: return .craters; case .streets: return .city; default: return nil } }
}

extension Array {
    func randomElement(_ dice: inout Dice) -> Element { self[dice.below(count)] }
}
