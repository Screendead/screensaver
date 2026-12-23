import Foundation
import simd

/// What a side believes of a unit that is not its own: where it was last seen, and how strong it looked.
struct Sighting: Codable {
    var at = SIMD2<Float>(), face = SIMD2<Float>(1, 0), strength: Float = 0, time: Float = -1000
    /// Known for what it is: a phantom seen through.
    var empty = false
}

/// The same, for going over quickly: only units that still count for something.
struct Known { var at: SIMD2<Float>, face: SIMD2<Float>, strength: Float, time: Float, unit: Int, arm: Arm }
/// A unit of one's own that can still do something.
struct Own { var at: SIMD2<Float>, half: Float, sight: Float, unit: Int }

/// Part of an army under one marshal. Its units lie together among the army's.
struct Corps: Codable {
    let units: Range<Int>, horse: Bool, phantom: Bool, marshal: Int
    /// Where it is to be and which way it is to look there.
    var objective = SIMD2<Float>(), face = SIMD2<Float>(1, 0)
    /// Its standard, which goes there by the roads and passes with the whole corps drawn up round it, and the way it is going; how wide it stands.
    var standard = SIMD2<Float>(), heading = SIMD2<Float>(1, 0), way = Route(), wide: Float = 200, there = true
    /// What the general tells its marshal, and what he tells his captains.
    var plan = SIMD8<Float>(), orders = SIMD4<Float>()
    /// Until when no one gives its orders, its marshal having fallen.
    var silent: Float = 0
    /// Its units taken together, as they last reported.
    var at = SIMD2<Float>(), strength: Float = 0, whole: Float = 1, nerve: Float = 1, engaged: Float = 0, spread: Float = 0
}

struct Raid: Codable {
    let unit: Int
    /// An enemy officer, or an enemy battery.
    var officer: Int?, battery: Int?
    var struck = false
}
struct Mine: Codable { var at: SIMD2<Float>, spent = false }

/// One side's staff: what it knows of the war, and the minds that decide.
final class Staff {
    let side: Int, minds: Minds, chart: Chart
    var corps: [Corps] = [], raids: [Raid] = [], mines: [Mine] = []
    /// Of every unit on the field.
    let sightings: UnsafeMutableBufferPointer<Sighting>
    /// What it knows and has, as short lists; made again with every look.
    var known: [Known] = [], own: [Own] = []
    /// How far every square is from each corps's objective.
    var far: [UnsafeMutablePointer<Float>] = []
    /// A number drawn for the battle, so that a general need not fight each one alike.
    var mood = SIMD2<Float>()
    var rockets: Float = 0
    /// Its army: the middle of it, its strength in battalions now and at first; and what it believes of all its enemies.
    var at = SIMD2<Float>(), strength: Float = 0, whole: Float = 1, foes: Float = 0, mostFoes: Float = 0.1, foesAt = SIMD2<Float>(), foesSpread: Float = 0, held: Float = 0
    private let squares: Int

    init(side: Int, minds: Minds, field: Field, units: Int) {
        (self.side, self.minds) = (side, minds)
        chart = Chart(field.size)
        squares = field.ways.stand.count
        sightings = .allocate(capacity: units)
        sightings.initialize(repeating: Sighting())
    }
    deinit { for f in far { f.deallocate() }; sightings.deallocate() }
    func raise(_ c: Corps) {
        corps.append(c)
        let f = UnsafeMutablePointer<Float>.allocate(capacity: squares)
        f.initialize(repeating: 0, count: squares)
        far.append(f)
    }

    /// All of it that cannot be worked out again.
    struct Kept: Codable { var corps: [Corps], raids: [Raid], mines: [Mine], sightings: [Sighting], mood: SIMD2<Float>, rockets: Float, whole: Float, mostFoes: Float }
    var kept: Kept {
        get { Kept(corps: corps, raids: raids, mines: mines, sightings: Array(sightings), mood: mood, rockets: rockets, whole: whole, mostFoes: mostFoes) }
        set {
            for c in newValue.corps { raise(c) }
            _ = sightings.update(from: newValue.sightings)
            (raids, mines, mood, rockets, whole, mostFoes) = (newValue.raids, newValue.mines, newValue.mood, newValue.rockets, newValue.whole, newValue.mostFoes)
        }
    }
}
