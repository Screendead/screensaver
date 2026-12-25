import Foundation
import simd

/// What a side believes of a unit that is not its own: where it was last seen, and how strong it looked.
struct Sighting: Codable {
    var at = SIMD2<Float>(), face = SIMD2<Float>(1, 0), strength: Float = 0, time: Float = -1000
    /// Known for what it is: a phantom seen through.
    var empty = false
}

/// The same, for going over quickly: only units that still count for something.
struct Known: Codable { var at: SIMD2<Float>, face: SIMD2<Float>, strength: Float, time: Float, unit: Int, arm: Arm }
/// A unit of one's own that can still do something.
struct Own: Codable { var at: SIMD2<Float>, half: Float, sight: Float, unit: Int }

/// Part of an army under one marshal. Its units lie together among the army's.
struct Corps: Codable {
    let units: Range<Int>, horse: Bool, phantom: Bool, marshal: Int
    /// Where it is to be and which way it is to look there.
    var objective = SIMD2<Float>(), face = SIMD2<Float>(1, 0)
    /// Its standard, which goes there by the roads and passes with the whole corps drawn up round it, and the way it is going; how wide it stands.
    var standard = SIMD2<Float>(), heading = SIMD2<Float>(1, 0), way = Route(), wide: Float = 200, there = true
    /// While every unit of it pushes on for itself: how far it goes next, all of it the same way, so that neighbours stay neighbours.
    var stride = SIMD2<Float>()
    /// What the general tells its marshal, and what he tells his captains.
    var plan = SIMD8<Float>(), orders = SIMD4<Float>()
    /// Until when no one gives its orders, its marshal having fallen.
    var silent: Float = 0
    /// What the general's plan has it do, which of that it is at, and whether it has set out for it.
    var legs: [Leg] = [], leg = 0, sent = false
    /// Orders that have not come yet, and the last that has.
    var mail: [Errand] = [], heard = 0
    /// Whether it begins the battle in the second echelon, where the enemy cannot tell what it is for.
    var deep = false
    var ahead: [Leg] { Array(legs.dropFirst(leg)) }
    /// Whether it marches by a way found to keep it out of sight.
    var wary = false
    /// Whether its way was last found with something burning.
    var skirts = false
    /// Whether it stands in close order, block by block, and goes on as it stands; whether it has met the enemy; and the corps it has gone in for.
    var drawn = false, met = false, relieves: Int?
    /// Its units taken together, as they last reported.
    var at = SIMD2<Float>(), strength: Float = 0, whole: Float = 1, nerve: Float = 1, engaged: Float = 0, spread: Float = 0
}

extension Staff {
    /// Whether a unit is of the second echelon.
    func deeps(_ i: Int, _ units: UnsafeMutableBufferPointer<Unit>) -> Int { units[i].corps < corps.count && corps[units[i].corps].deep ? 1 : 0 }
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
    /// Until when the army has no general, its last having fallen.
    var quiet: Float = 0
    /// The general's plan in outline, what he is thinking over, and when he next will.
    var idea: Idea?, thought: Thought?, ponders: Float = .infinity
    /// When he last turned his whole army. He gives it time to tell.
    var turned: Float = 0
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

    /// All that its next decision rests on. The map and the lists are as old as the last look, so they cannot be made again from the units as
    /// they are now.
    struct Kept: Codable {
        var corps: [Corps], raids: [Raid], mines: [Mine], sightings: [Sighting], known: [Known], own: [Own], map: Data, mood: SIMD2<Float>, rockets: Float, quiet: Float
        var idea: Idea?, ponders: Float, turned: Float, due: Float?, choice: Choice?, ways: [Data]
        var at: SIMD2<Float>, strength: Float, whole: Float, foes: Float, mostFoes: Float, foesAt: SIMD2<Float>, foesSpread: Float, held: Float
    }
    /// `thoughts`: with what the general is thinking over, once he has done so.
    /// `worked`: something is built on the field, so that the maps of its corps are as old as the orders they were made for.
    func kept(thoughts: Bool, worked: Bool) -> Kept {
        Kept(corps: corps, raids: raids, mines: mines, sightings: Array(sightings), known: known, own: own, map: chart.data, mood: mood, rockets: rockets, quiet: quiet,
             idea: idea, ponders: ponders, turned: turned, due: thoughts ? thought?.due : nil, choice: thoughts ? thought?.choice : nil,
             ways: far.indices.map { corps[$0].wary || worked ? Data(bytes: far[$0], count: squares * 4) : Data() },
             at: at, strength: strength, whole: whole, foes: foes, mostFoes: mostFoes, foesAt: foesAt, foesSpread: foesSpread, held: held)
    }
    func take(up k: Kept) {
        for c in k.corps { raise(c) }
        for (f, w) in zip(far, k.ways) where w.count == squares * 4 { _ = w.copyBytes(to: UnsafeMutableRawBufferPointer(start: f, count: w.count)) }
        _ = sightings.update(from: k.sightings)
        chart.data = k.map
        (raids, mines, known, own, mood, rockets, quiet) = (k.raids, k.mines, k.known, k.own, k.mood, k.rockets, k.quiet)
        (at, strength, whole, foes, mostFoes, foesAt, foesSpread, held) = (k.at, k.strength, k.whole, k.foes, k.mostFoes, k.foesAt, k.foesSpread, k.held)
        (idea, ponders, turned, thought) = (k.idea, k.ponders, k.turned, k.due.map { Thought(due: $0, was: k.choice) })
    }
}
