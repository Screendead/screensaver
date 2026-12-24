import simd

/// A message between two who command, on its way from the one to the other. An order goes down and a report comes up; whoever looks on sees who carries it, and may read it.
package struct Dispatch: Codable {
    package enum Manner: UInt32, Codable, CaseIterable {
        /// A man on a horse, a man on foot; flags, drums and horns, which carry as far as they are seen or heard; a wire; a wireless.
        case rider, runner, signal, wire, radio

        /// How long it takes over so many units, in seconds of whoever looks on, who is to follow it with his eye. `small`: from a marshal to his captains, or back.
        package func takes(_ far: Float, small: Bool = false) -> Float {
            switch self {
            case .rider: return small ? min(max(far / 120, 0.5), 2) : min(max(far / 95, 2.2), 6.5)
            case .runner: return small ? min(max(far / 90, 0.6), 2.4) : min(max(far / 62, 2.4), 7.5)
            case .signal: return min(max(far / 210, 0.8), 2)
            case .wire: return small ? 0.7 : 1.6
            case .radio: return small ? 0.6 : 1.5
            }
        }
        /// Whether somebody carries it, who can be taken.
        package var ridden: Bool { self == .rider || self == .runner }
    }
    package var from: SIMD2<Float>, to: SIMD2<Float>, side: Int
    /// Who gives an order or gets a report: 0 the general, 1 a marshal, 2 a captain. And whether it goes up.
    package var rank: Int, up = false
    /// The ticks at which it sets out and comes.
    package var sent: Int, comes: Int
    package var manner: Manner
    /// What it says, in few words, as its age would put it; empty if there is nothing to read.
    package var words = ""
    /// The places it passes, both ends with them; empty if it goes straight. And where `to` was when it was found: he may have moved since.
    package var way: [SIMD2<Float>] = []
    /// How much it matters that it is read, when there is no room for all: 1 is routine, 10 the end of it.
    package var weight = 1
    /// The tick at which whoever carried it was taken, or the wire shot through. It never comes.
    package var lost: Int?
    /// Which of command's officers it goes to, if it is one: he may move while it is on its way.
    package var whom: Int?
    /// The how manyth of its fight; whoever keeps them numbers them.
    package var id = 0

    package init(from: SIMD2<Float>, to: SIMD2<Float>, side: Int, rank: Int, up: Bool = false, sent: Int, comes: Int, manner: Manner, words: String = "", weight: Int = 1, way: [SIMD2<Float>] = []) {
        (self.from, self.to, self.side, self.rank, self.up, self.sent, self.comes, self.manner, self.words, self.weight, self.way) = (from, to, side, rank, up, sent, comes, manner, words, weight, way)
    }
    /// How far it has come at a moment, counted in ticks: 0 to 1.
    package func gone(_ tick: Float) -> Float { min(max((min(tick, Float(lost ?? .max)) - Float(sent)) / Float(max(comes - sent, 1)), 0), 1) }
    /// Where whoever carries it is then, or how far along its way a part of it lies.
    package func place(_ part: Float) -> SIMD2<Float> {
        guard way.count > 1 else { return simd_mix(from, to, SIMD2(repeating: part)) }
        var left = part * zip(way, way.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }, at = way.last!
        for (a, b) in zip(way, way.dropFirst()) {
            let d = simd_distance(a, b)
            if left <= d { at = simd_mix(a, b, SIMD2(repeating: left / max(d, 1e-4))); break }
            left -= d
        }
        // He finds him where he is now.
        return at + (to - way.last!) * part * part
    }
}

/// An order that has not come yet: it counts when it does, and not before. Whoever sent it believes that it was heard.
struct Errand: Codable {
    var id: Int, comes: Int, legs: [Leg]?, plan: SIMD8<Float>?
    /// Its rider was taken.
    var lost = false
    /// What it says, for the next rider.
    var words = "", weight = 1, tries = 1
}
