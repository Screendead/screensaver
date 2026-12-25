import Foundation
import simd

/// Who commands a fleet: what he means to do, and what he has seen it cost so far.
package struct Admiral: Codable {
    package let side: Int, name: String
    /// The worth his fleet began with; when it broke; what has come through to the far shore; aircraft lost.
    package internal(set) var began: Float = 0, broken: Float?
    var landed: Float = 0
    package internal(set) var downed = 0
    /// When he lets missiles go; until when his flotillas lay smoke.
    var fires: Float = .infinity, veils: Float = -1
    /// The plan he goes by, what it is called, and what he made of each he weighed.
    package internal(set) var plan = "", weighed: [String] = []
    /// When, in ticks, he is next to think again, and whether he has seen them.
    var ponders = 0, sighted = false
    /// How many torpedoes have struck, and what has been said of how things go: each is said once.
    var hits = 0, said: Set<String> = []
    package internal(set) var flag: Int?
}

/// A plan as it lies on the chart: as a sketch while it is weighed, and as the great arrow once it is what will be done. It is laid once and stays where it was laid. Seconds of the
/// onlooker's.
package struct Sketch: Codable {
    package var side: Int, kind: Scheme.Kind, way: [SIMD2<Float>], great: Bool, wide: Float, made: Float, sets: Float, ends: Float = 0, squad: Int, bold: Bool
    /// When the aircraft it stands for set out, by the fight's clock; 0 if it stands for ships.
    var flies: Float = 0
    /// How much of the way they have gone, 0 to 1, and when they were last seen to get on.
    package internal(set) var filled: Float = 0
    var stirs: Float = 0
}

extension Sketch {
    /// How much of the way somebody has gone who is at `p`: never less than before, and he does not leap.
    func gone(to p: SIMD2<Float>) -> Float {
        let long = zip(way, way.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }
        var best = (far: Float.infinity, on: filled), from: Float = 0
        guard long > 1 else { return filled }
        for (a, b) in zip(way, way.dropFirst()) {
            let part = simd_distance(a, b)
            // Only the next stretch counts, where the way comes back upon itself.
            let low = max(filled * long - from, 0), high = min(filled * long + 90 - from, part)
            if part > 0.1, low < high {
                let on = min(max(simd_dot(p - a, b - a) / part, low), high), far = simd_distance(a + (b - a) * (on / part), p)
                if far < best.far - 0.01 { best = (far, (from + on) / long) }
            }
            from += part
        }
        return max(best.on, filled)
    }
}

struct Told: Codable { let squad: Int, order: Order }
/// Something an admiral could do.
struct Option: Codable {
    var name: String, words: String
    /// What each of his squadrons is told, by squadron.
    var orders: [Told]
    var kind = Scheme.Kind.strike, main: Int, way: [SIMD2<Float>] = []
    var fires: Float = 0, sets: Float = 0, sorties: [Sortie] = [], veils = false
}

/// A council of war on another thread: heard at a set tick, however long it took.
package final class Musing {
    let due: Int
    private let made = DispatchGroup()
    private var values: [Float] = []
    init(due: Int, _ think: @escaping () -> [Float]) {
        self.due = due
        DispatchQueue.global(qos: .userInitiated).async(group: made) { self.values = think() }
    }
    init(due: Int, was: [Float]) { (self.due, values) = (due, was) }
    package var found: [Float] { made.wait(); return values }
}

/// A council that has yet to be heard: what lies before it, and what it made of each, if it was put away before it was done.
struct Pending: Codable { let side: Int, due: Int, opening: Bool; var options: [Option], values: [Float]?; let made: Float }
/// A plan that is taken and not yet set going: nobody moves before his admiral has been heard. `made`: the fight's clock its hours were reckoned from.
struct Held: Codable { let side: Int, option: Option, opening: Bool, made: Float; var goes: Int }

extension Armada {
    /// Time is up: whoever is behind gives way.
    package mutating func award(to side: Int, _ sea: Sea) {
        if admirals[1 - side].broken == nil { breaks(1 - side, sea) }
        conclude(side, sea)
    }
}
