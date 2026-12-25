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
    var ponders = 0, sighted = false, told = 0
    package internal(set) var flag: Int?
}

/// A plan as it lies on the chart: as a sketch while it is weighed, and as the great arrow once it is what will be done. Seconds of the onlooker's.
package struct Sketch: Codable {
    package var side: Int, kind: Scheme.Kind, way: [SIMD2<Float>], great: Bool, wide: Float, made: Float, sets: Float, ends: Float = 0, squad: Int, bold: Bool
    /// When the aircraft it stands for set out, by the fight's clock; 0 if it stands for ships.
    var flies: Float = 0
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
