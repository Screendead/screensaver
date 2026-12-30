import Foundation
import simd

/// How something flies. Speeds are units in a second of whoever looks on, not of the battle: men go by the one clock and engines by the other.
struct Make {
    /// Cruising, and flat out; how fast it turns, in radians a second, and changes its speed; how fast it climbs.
    var pace: Float, fast: Float, turn: Float, thrust: Float, climb: Float
    /// How high it likes to be, in units, and how many times its true size it is drawn there: up there nothing is as near as it is far across.
    var lift: Float, scale: Float
    /// How much of it one good hit leaves, how warm it runs, how often its propeller or rotor goes round in a second, how often it can fire, and seconds it can stay.
    var tough: Float, heat: Float, beat: Float, rounds: Int, fuel: Float

    static func of(_ c: Craft) -> Make {
        switch c {
        case .balloon: return Make(pace: 0, fast: 0, turn: 0.3, thrust: 5, climb: 26, lift: 130, scale: 0.8, tough: 0.5, heat: 0, beat: 0, rounds: 0, fuel: 1e6)
        case .biplane: return Make(pace: 60, fast: 86, turn: 1.25, thrust: 30, climb: 34, lift: 85, scale: 1.15, tough: 0.7, heat: 0.4, beat: 9, rounds: 60, fuel: 110)
        case .fighter: return Make(pace: 125, fast: 180, turn: 1.45, thrust: 70, climb: 80, lift: 180, scale: 0.95, tough: 1, heat: 0.6, beat: 13, rounds: 70, fuel: 95)
        case .diveBomber: return Make(pace: 92, fast: 170, turn: 0.95, thrust: 90, climb: 60, lift: 240, scale: 0.85, tough: 1.1, heat: 0.6, beat: 12, rounds: 1, fuel: 120)
        case .heavyBomber: return Make(pace: 50, fast: 56, turn: 0.22, thrust: 14, climb: 18, lift: 420, scale: 0.6, tough: 2.6, heat: 0.55, beat: 10, rounds: 10, fuel: 400)
        case .transport: return Make(pace: 66, fast: 76, turn: 0.4, thrust: 20, climb: 24, lift: 200, scale: 0.7, tough: 1.8, heat: 0.5, beat: 10, rounds: 0, fuel: 300)
        case .jet: return Make(pace: 330, fast: 460, turn: 1.15, thrust: 170, climb: 160, lift: 320, scale: 0.85, tough: 1, heat: 1.1, beat: 0, rounds: 2, fuel: 60)
        case .strikeJet: return Make(pace: 380, fast: 440, turn: 0.95, thrust: 160, climb: 120, lift: 110, scale: 0.8, tough: 1.2, heat: 1.1, beat: 0, rounds: 6, fuel: 50)
        case .strategicBomber: return Make(pace: 105, fast: 120, turn: 0.16, thrust: 14, climb: 20, lift: 640, scale: 0.62, tough: 4, heat: 0.9, beat: 0, rounds: 30, fuel: 400)
        case .gunship: return Make(pace: 58, fast: 74, turn: 1.6, thrust: 42, climb: 22, lift: 30, scale: 0.95, tough: 1.5, heat: 0.8, beat: 4.6, rounds: 8, fuel: 150)
        case .liftHelicopter: return Make(pace: 66, fast: 80, turn: 1.1, thrust: 32, climb: 20, lift: 40, scale: 0.95, tough: 1.3, heat: 0.8, beat: 4.3, rounds: 0, fuel: 200)
        case .spyDrone: return Make(pace: 36, fast: 44, turn: 0.45, thrust: 12, climb: 16, lift: 260, scale: 0.75, tough: 0.5, heat: 0.4, beat: 12, rounds: 0, fuel: 260)
        case .quadcopter: return Make(pace: 46, fast: 130, turn: 4, thrust: 130, climb: 60, lift: 42, scale: 5.5, tough: 0.15, heat: 0.3, beat: 20, rounds: 1, fuel: 75)
        case .loiterer: return Make(pace: 58, fast: 190, turn: 1.1, thrust: 120, climb: 90, lift: 130, scale: 1.7, tough: 0.3, heat: 0.45, beat: 14, rounds: 1, fuel: 110)
        default: return Make(pace: 430, fast: 520, turn: 2.6, thrust: 420, climb: 260, lift: 200, scale: 1.1, tough: 0.1, heat: 3, beat: 0, rounds: 0, fuel: 4)
        }
    }
}

/// Where something in the air is and how it moves there. Its bow is an angle, so that what hovers can look one way and slide another.
package struct Pose: Codable {
    package var at: SIMD2<Float>, go = SIMD2<Float>(), lift: Float = 0, climb: Float = 0, head: Float = 0, beat: Float = 0
    package var ahead: SIMD2<Float> { SIMD2(cos(head), sin(head)) }
    var pace: Float { simd_length(go) }

    /// `part` of the way from one tick to the next, as it truly turned, not along the chord.
    package static func between(_ a: Pose, _ b: Pose, _ part: Float) -> Pose {
        let t = part, u = 1 - t, dt = Skies.dt
        var p = b
        p.at = a.at * (u * u * (1 + 2 * t)) + a.go * (dt * t * u * u) + b.at * (t * t * (3 - 2 * t)) - b.go * (dt * t * t * u)
        p.go = a.go + (b.go - a.go) * t
        p.lift = a.lift * (u * u * (1 + 2 * t)) + a.climb * (dt * t * u * u) + b.lift * (t * t * (3 - 2 * t)) - b.climb * (dt * t * t * u)
        p.head = a.head + Skies.turn(b.head - a.head) * t
        p.beat = a.beat + (b.beat - a.beat) * t
        return p
    }
}

/// One of all that is in the air.
package struct Flyer: Codable {
    package enum State: Int, Codable {
        /// In its place in the flight; going for its mark; going down on it; getting away from it; at grips with another flyer; on its way home; shot down;
        /// out of anybody's hands; spent.
        case form, run, dive, pull, fight, home, fall, stray, gone
    }
    package let id: Int, craft: Craft, side: Int, flight: Int, seat: Int
    package var now: Pose, was: Pose
    package var state = State.form, clock: Float = 0, health: Float = 1, rounds: Int, fuel: Float
    /// Another flyer that it is after, and a unit and the place on the ground it is after.
    package var foe: Int?, prey: Int?, mark = SIMD2<Float>()
    /// Its own fate for whatever comes up, 0 to 1; for a missile, whether it is to hit.
    var luck: Float

    var make: Make { Make.of(craft) }
    package var harm: Float { state == .fall ? 0.9 : 1 - min(max(health / make.tough, 0), 1) }
    /// Whether whoever is after flyers would go for it.
    var flies: Bool { state != .fall && state != .gone && craft != .missile }
}

/// Some of them that go out together on one errand. `lead` is where the flight as a whole is; each has a place beside that, so that it outlives whoever flies in front.
struct Flight: Codable {
    enum Errand: Int, Codable, CaseIterable {
        /// Hangs on a cable and looks. Circles over their guns for one's own. Along a line of men, firing. Fighters over one's own troops. Dives with a bomb. The heavies.
        /// Men by parachute. Fast and low with a string of bombs. From behind a hill with rockets. Men by helicopter. Round and round, looking. Many that search and dive.
        /// Waits for something to show itself. Small ones against small ones. Bombs that glide from beyond their reach.
        case watch, spot, strafe, cover, dive, carpet, drop, raid, hunt, lift, spy, swarm, loiter, guards, lob
    }
    let id: Int, side: Int, errand: Errand, craft: Craft
    var lead: Pose, mark: SIMD2<Float>, clock: Float = 0, stage = 0
    /// Where it waits, or turns; the way it goes in.
    var post = SIMD2<Float>(), way = SIMD2<Float>(1, 0)
    /// The unit it carries.
    var cargo: Int?
}

/// Something on the ground that shoots at whatever flies, or takes the sense out of it. It goes with a unit.
package struct Shield: Codable {
    package enum Kind: Int, Codable { case archie, missiles, jammer }
    package let kind: Kind, side: Int, host: Int
    package var at: SIMD2<Float>, aim: SIMD2<Float>, off: SIMD2<Float>, alive = true, netted = false, load: Float, heat: Float = 0
    /// How far it reaches, over the ground.
    var reach: Float { switch kind { case .archie: return 430; case .missiles: return 780; case .jammer: return 170 } }
    package func craft(_ e: Era) -> Craft { switch kind { case .archie: return e == .greatWar ? .fieldGun : .flak; case .missiles: return .missileTruck; case .jammer: return .jeep } }
}

/// A bomb on its way down, a man under his parachute, a glide bomb. The blow itself is a Strike, sent off when it falls.
package struct Drop: Codable {
    package enum Kind: Int, Codable { case bomb, glide, chute }
    package var kind: Kind, from: SIMD2<Float>, to: SIMD2<Float>, lift: Float, born: Int, lands: Int, size: Float, side: Int
}
/// What is left of one that came down.
package struct Wreck: Codable { package var craft: Craft, side: Int, at: SIMD2<Float>, head: Float, born: Int }

/// What was done in a tick, for the eye and the ear alone: `a` and `b` are places, `lift` how high at each.
package struct Puff {
    package enum Kind { case tracer, tuft, flare, pop, plume, dust, graze, lost }
    package var kind: Kind, a: SIMD2<Float>, b: SIMD2<Float>, lift: SIMD2<Float> = .zero, side: Int, size: Float = 1
    /// When in the tick, 0 to 1.
    package var when: Float = 0
}

/// Everything that flies over a battle, and what shoots at it from below. It is flown on the CPU tick by tick, and it is the battle's own: the same every time. In a
/// general's head nothing flies: there the blows fall as he has ordered them (Skies+Council.swift).
package final class Skies {
    /// Seconds of whoever looks on in a tick, as the saver goes by them.
    package static let dt: Float = 1 / Command.life

    /// All that its next tick depends on.
    struct State: Codable {
        var ticks = 0, next = 1, dice: Dice
        var flyers: [Flyer] = [], flights: [Flight] = [], batteries: [Shield] = [], drops: [Drop] = [], wrecks: [Wreck] = []
        /// For each side: when each errand may next be flown, in seconds of the battle, and how often it still can be; what the general wants of them; who has asked for help.
        var due: [[Float]], left: [[Int]], orders: [[Leg]], calls: [[Call]]
        /// When each general last said in words that aircraft are coming.
        var told: [Float]
        /// Whether the batteries have been posted.
        var posted = false
        /// What each side has dropped, shot at aircraft and lost in the air, in the money of the age.
        var spent: [Double]
        /// The units that come by air, and when those who have jumped are down.
        var landings: [Landing] = []
    }
    struct Landing: Codable { var unit: Int, tick: Int }
    /// A marshal asks for help. It is heard after a while.
    struct Call: Codable { var at: SIMD2<Float>, corps: Int, heard: Float }

    var s: State
    /// The call that the sortie just now sent answers.
    var answered: Call?
    /// What there is to see and hear of the last tick.
    package internal(set) var puffs: [Puff] = []

    let purse: Purse

    init(_ state: State, _ era: Era) { (s, purse) = (state, Purse[era]) }
    init(sides: Int, seed: UInt32, era: Era) {
        let book = Skies.book(era)
        purse = Purse[era]
        s = State(dice: Dice(seed, 71), due: (0..<sides).map { k in Flight.Errand.allCases.map { e in (book[e]?.first ?? .infinity) + (e == .carpet ? 20 * Float((k + Int(seed)) % sides) : 0) } },
                  left: (0..<sides).map { _ in Flight.Errand.allCases.map { e in book[e]?.times ?? 0 } }, orders: Array(repeating: [], count: sides), calls: Array(repeating: [], count: sides), told: Array(repeating: -1000, count: sides), spent: Array(repeating: 0, count: sides))
    }
    /// A side that has nothing to fly, for trials.
    package func ground(_ side: Int) { s.left[side] = s.left[side].map { _ in 0 } }
    package static func over(_ e: Era) -> Bool { [.greatWar, .worldWar, .jets, .drones].contains(e) }

    package func scale(_ c: Craft) -> Float { Make.of(c).scale }
    package func heat(_ f: Flyer) -> Float { f.state == .fall ? 2 : Make.of(f.craft).heat }
    package var flyers: [Flyer] { s.flyers }
    package var batteries: [Shield] { s.batteries }
    package var drops: [Drop] { s.drops }
    package var wrecks: [Wreck] { s.wrecks }
    package var ticks: Int { s.ticks }

    /// Ticks for which the wreck of one lies where it fell: 18 seconds, or a minute.
    package static func lies(_ c: Craft) -> Int { Int((c == .quadcopter || c == .loiterer ? 18 : 60) / dt) }
    /// Ticks a man takes to come down under his parachute.
    static let floats = Int(11 / dt)
    static func turn(_ a: Float) -> Float { a - 2 * .pi * ((a + .pi) / (2 * .pi)).rounded(.down) }
    func index(_ id: Int) -> Int? {
        var a = 0, b = s.flyers.count
        while a < b { let m = (a + b) / 2; if s.flyers[m].id < id { a = m + 1 } else { b = m } }
        return a < s.flyers.count && s.flyers[a].id == id ? a : nil
    }
    /// A digest of all of it, for the workbench: two skies that agree in it are the same sky.
    package var likeness: UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        func add(_ x: Float) { h = (h ^ UInt64(x.bitPattern)) &* 0x100_0000_01B3 }
        for f in s.flyers { for x in [f.now.at.x, f.now.at.y, f.now.lift, f.now.head, f.health, Float(f.id), Float(f.state.rawValue)] { add(x) } }
        for b in s.batteries { add(b.at.x); add(b.load) }
        for d in s.drops { add(d.to.x); add(Float(d.lands)) }
        return h
    }
    /// How many of each side are up, and what has come down, in a line.
    package var story: String {
        let sides = s.due.indices.map { k in
            var n: [Craft: Int] = [:]
            for f in s.flyers where f.side == k && f.state != .fall { n[f.craft, default: 0] += 1 }
            return Craft.allCases.compactMap { c in n[c].map { "\($0) \(c)" } }.joined(separator: " ")
        }
        return "air: " + sides.joined(separator: " | ") + "  down \(s.wrecks.filter { $0.side == 0 }.count):\(s.wrecks.filter { $0.side == 1 }.count)" + String(format: " %016llx", likeness)
    }
}

// How they fly.
extension Pose {
    static let dt = Skies.dt
    /// Goes on for a tick on wings, turning towards a place no faster than it can.
    mutating func wing(to p: SIMD2<Float>, pace want: Float, lift high: Float, _ m: Make, hard: Float = 1) {
        let d = p - at, off = simd_length_squared(d) > 1 ? Skies.turn(atan2(d.y, d.x) - head) : 0
        head = Skies.turn(head + min(max(off * 2.6, -m.turn * hard), m.turn * hard) * Pose.dt)
        let was = go, now = was == .zero ? want : pace
        go = ahead * (now + min(max(want - now, -m.thrust * Pose.dt), m.thrust * Pose.dt))
        at += (was == .zero ? go : (was + go) / 2) * Pose.dt
        rise(high, m)
        beat += m.beat * Pose.dt
    }
    /// The same for what can hang in the air: it goes any way, and looks where it is told to.
    mutating func hover(to p: SIMD2<Float>, pace most: Float, lift high: Float, look: SIMD2<Float>?, _ m: Make) {
        let d = p - at, far = simd_length(d)
        // As fast as still lets it stop there.
        let want = far > 0.5 ? d / far * min(most, (1.4 * m.thrust * far).squareRoot(), far * 2.5) : .zero
        let change = want - go, need = simd_length(change), was = go
        go += need > 0 ? change * min(1, m.thrust * Pose.dt / need) : .zero
        at += (was + go) / 2 * Pose.dt
        let face = look.map { $0 - at } ?? (simd_length(go) > 6 ? go : .zero)
        if simd_length_squared(face) > 1 { head = Skies.turn(head + min(max(Skies.turn(atan2(face.y, face.x) - head) * 3, -m.turn), m.turn) * Pose.dt) }
        rise(high, m)
        beat += m.beat * Pose.dt
    }
    mutating func rise(_ high: Float, _ m: Make) {
        let was = climb, want = min(max((high - lift) * 1.5, -m.climb), m.climb)
        climb += min(max(want - climb, -m.climb * 2.5 * Pose.dt), m.climb * 2.5 * Pose.dt)
        lift = max(lift + (was + climb) / 2 * Pose.dt, 0)
    }
}
