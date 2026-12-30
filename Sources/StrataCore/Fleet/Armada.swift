import Foundation
import simd

/// Plain records as the bytes they are, which is how they are put away.
@propertyWrapper package struct Packed<T>: Codable {
    package var wrappedValue: [T]
    package init(wrappedValue: [T]) { self.wrappedValue = wrappedValue }
    package init(from decoder: Decoder) throws {
        let d = try decoder.singleValueContainer().decode(Data.self), n = d.count / MemoryLayout<T>.stride
        wrappedValue = [T](unsafeUninitializedCapacity: n) { to, count in d.copyBytes(to: UnsafeMutableRawBufferPointer(to)); count = n }
    }
    package func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(wrappedValue.withUnsafeBytes { Data($0) })
    }
}

@inline(__always) func bearing(_ v: SIMD2<Float>) -> Float { atan2(v.y, v.x) }
@inline(__always) func heading(_ a: Float) -> SIMD2<Float> { SIMD2(cos(a), sin(a)) }
/// The shorter way round from one angle to another.
@inline(__always) func turn(_ from: Float, _ to: Float) -> Float { let d = (to - from) / (2 * .pi); return (d - d.rounded()) * 2 * .pi }
@inline(__always) func leftOf(_ v: SIMD2<Float>) -> SIMD2<Float> { SIMD2(-v.y, v.x) }

/// A naval battle, all of it: two fleets, what they fire and fly, what they know and mean to do. It is a value, so that an admiral thinks by fighting on with a copy of
/// it as he believes it to stand, by the same rules; what the seed makes again, the sea, is handed in.
package struct Armada: Codable {
    /// One ship. Lengths are units, times seconds of the fight's own clock.
    package struct Ship {
        package var at: SIMD2<Float>, was: SIMD2<Float>
        /// Which way it points, now and a tick ago; which way and how fast its captain wants to go; how fast it goes.
        package var head: Float, headed: Float, course: Float, pace: Float = 0, speed: Float
        /// What is left of it and of those who fight on it, as its rig has them when whole; of what drives it, 1 when whole; how far it burns.
        package var hull: Float = 1, crew: Float = 1, drive: Float = 1, fire: Float = 0
        /// How far it has gone down: 0 afloat, 1 out of sight.
        package var gone: Float = 0
        /// How far what drives it has come down, for the eye: its masts over the side, its funnels.
        package var ruin: Float = 0
        /// Nothing drives it any more: it lies where it was stopped, and drifts, and everybody else has to go round it.
        package var lame: Bool { drive < 0.2 }
        /// Seconds until each of its guns may fire again; a broadside has two, one for each side.
        var load = SIMD4<Float>(repeating: 0)
        /// How far it bears off from its captain's course, and how much of his pace it makes, or how much at the least, to keep clear of others.
        var sheer: Float = 0, ease: Float = 1, least: Float = 0
        /// The pace it is driven at.
        var drives: Float { least > 0 ? max(pace * ease, least) : pace * ease }
        /// The way that blows have given it beside its own, and the swing; when it last ran into anybody.
        package var slip = SIMD2<Float>(), swing: Float = 0, crashed: Float = -99
        /// Which way its guns look, and what they look at; how many salvoes they have had to find its range.
        package var aim: Float, target: Int32 = -1, found: Float = 0
        /// The ship it is made fast to, or -1; seconds for which it backs away.
        package var held: Int32 = -1, back: Float = 0
        /// Whose it is now, and whose it was; its squadron, and its place in it.
        package var side: UInt8, first: UInt8, squad: UInt8, berth: UInt8, rig: UInt8
        package var state = State.fights
        /// How well the other side sees it, 0 to 1, where it last did, and when.
        package var seen: Float = 0, known: SIMD2<Float>, heard: Float = -1
        /// How hot its guns are; strokes of its oars.
        package var heat: Float = 0, beat: Float = 0
        /// How much way it leaves behind it since its wake was last marked, and where in its wake's ring that is.
        var trail: Float = 0
        package var mark: UInt16 = 0
        /// Which way it last put about, against the wind; aircraft it has yet to send up; torpedoes or missiles left.
        var tack: Float = 0, wing: Int16 = 0, stock: Int16 = 0
        package var under: Float = 0
        /// Where it goes first, if land lies between it and what it is after.
        var via = SIMD2<Float>()
        /// When, by the fight's clock, it gives up a lost battle.
        var quits: Float = .infinity
        /// Towards which edge it runs: -1 the west, 1 the east.
        var flees: Float = 0
    }
    /// It fights; it runs for home; it has struck its colours, or been taken; it is going down; it is out of the fight for good.
    package enum State: UInt8, Codable { case fights, runs, struck, sinks, gone }

    /// Shot on its way: arrows, a ball, a shell. Clock times. `by`: which ship fired it, or, counted on from the ships, which aircraft.
    package struct Shot { package var from: SIMD2<Float>, to: SIMD2<Float>, born: Float, lands: Float, power: Float, side: UInt8, kind: Gun.Kind, by: Int16 }
    /// Something that finds its own way: a torpedo, a missile, an aircraft.
    package struct Runner {
        package enum Kind: UInt8 { case none, torpedo, missile, interceptor, fighter, bomber, torpedoBomber, jet, helicopter, spy }
        package enum Phase: UInt8 { case climbs, forms, goes, attacks, returns, circles }
        package var kind = Kind.none, side: UInt8 = 0, phase = Phase.climbs, group: UInt8 = 0
        package var at = SIMD2<Float>(), was = SIMD2<Float>(), head: Float = 0, headed: Float = 0, speed: Float = 0
        /// The ship it came from, the ship or runner it is after, where it makes for, and what it has left to run.
        package var from: Int16 = -1, target: Int16 = -1, to = SIMD2<Float>(), left: Float = 0, born: Float = 0
        package var start = SIMD2<Float>(), armed = true, seed: UInt16 = 0, lift: Float = 0, trail: Float = 0
    }
    /// For the eye alone. Seconds of the onlooker's. A bang is a flash, a hit, a splash and so on; a puff is smoke, and drifts; a wash is a place in some ship's wake.
    package struct Bang {
        package enum Kind: UInt32 { case muzzle = 0, hit = 2, splash, burst, magazine, flak, ram, boil, melee, plume, arrows, launch = 13 }
        package var at: SIMD2<Float>, way: SIMD2<Float>, born: Float, size: Float, side: UInt32, kind: UInt32
        /// Of a gun that fires: whose it is, 1 and up, by its ship and its place among her guns; and 1 if it is a light one.
        package var gun: UInt32 = 0, light: UInt32 = 0
    }
    package struct Puff {
        package enum Kind: UInt32 { case powder, coal, fire, steam, screen, cordite, exhaust }
        package var at: SIMD2<Float>, drift: SIMD2<Float>, born: Float, life: Float, size: Float, kind: UInt32
    }
    /// What flies fast leaves its puffs further apart than they are wide. So that its trail is one, the drift of a puff of steam is so small a part of the way to the one
    /// before it that nobody sees it move, and the shader draws it as far as that one (FLEET_REACH).
    package static let reach: Float = 50
    /// (Of the fight's own seconds: a wake is as long as the ship was fast.)
    package struct Wash { package var at: SIMD2<Float>, born: Float, force: Float }
    /// Smoke laid on purpose, which guns cannot see through.
    package struct Screen { package var at: SIMD2<Float>, born: Float }
    /// Where a ship went down, as a chart marks it.
    package struct Wreck { package var at: SIMD2<Float>, head: SIMD2<Float>, born: Float, side: UInt32, long: Float }
    package static let marks = 56, puffs = 9000

    package let era: Era, seed: UInt32
    /// Its place among the ages, by which its navy is looked up a million times.
    private let age: Int
    @Packed package var ships: [Ship] = []
    @Packed package var runners: [Runner] = []
    @Packed package var shots: [Shot] = []
    @Packed package var bangs: [Bang] = []
    @Packed package var puffs: [Puff] = []
    @Packed package var washes: [Wash] = []
    @Packed package var screens: [Screen] = []
    @Packed package var wrecks: [Wreck] = []
    package internal(set) var squads: [Squad] = [], admirals: [Admiral]
    package internal(set) var dispatches: [Dispatch] = [], telling = Telling()
    /// Ticks; seconds of the fight; the same a tick ago; and how many of them go by in one of the onlooker's (Navy.life; more where nobody looks).
    package internal(set) var n = 0, clock: Float = 0, clocked: Float = 0, haste: Float
    /// How near the two fleets are, and when they first met.
    package internal(set) var gap: Float = 9999, met: Float?
    package internal(set) var victor: Int?
    /// What each side has fired and lost out of the air, in the money of the age (Purse).
    var bill = [0.0, 0.0]
    var dice: Dice
    package internal(set) var puff = 0
    package internal(set) var sketches: [Sketch] = []
    /// What both had left when it last changed, and when that was.
    var bled: Float = 9, still: Float = 0
    /// Since when neither side has had anything left to strike with.
    var spent: Float?
    var sorties: [Sortie] = [], pending: [Pending] = [], held: [Held] = []
    /// What the councils are at work on just now, side by side; it is put away as what they found.
    var musings: [Musing?] = [nil, nil]
    /// How dark the picture is kept, 0 to 1, a tick ago and now; and since when there has been light and nobody has spoken (Lull.swift).
    package internal(set) var dim = SIMD2<Float>()
    var lit: Float = 0, cuts = 0
    /// Seconds of the last tick, for what fires oftener than an imagined fight ticks.
    var beat: Float = 0
    /// Fought in somebody's head: nothing is made for the eye.
    var dream = false
    package var din = Din()

    private enum CodingKeys: CodingKey { case era, seed, age, ships, runners, shots, bangs, puffs, washes, screens, wrecks, squads, admirals, dispatches, telling, n, clock, clocked, haste, dim, lit, cuts, gap, met, victor, dice, puff, sketches, sorties, pending, held, bled, still, spent }

    package var navy: Navy { Navy.of[age] }
    /// Seconds of whoever looks on.
    package var time: Float { Float(n) / 30 }
    /// By which smoke drifts and thins: in a fight that is only thought of there is but one clock.
    var hour: Float { dream ? clock : time }

    /// Two fleets come up over the edges of the sea.
    package init(_ sea: Sea, era: Era, seed: UInt32, houses: [String]) {
        (self.era, self.seed, age) = (era, seed, Era.allCases.firstIndex(of: era)!)
        dice = Dice(seed, 72)
        let navy = Navy[era], swap = navy.fleets.count > 1 && dice.uniform() < 0.5
        haste = navy.life
        admirals = (0..<2).map { Admiral(side: $0, name: $0 < houses.count ? houses[$0] : "") }
        for s in 0..<2 {
            let gate = (at: sea.gates[s].at + sea.gates[s].face * navy.forth, face: sea.gates[s].face), fleet = navy.fleets[(swap ? 1 - s : s) % navy.fleets.count], left = leftOf(gate.face)
            // Squadrons come on side by side or one behind the other, wings on their own sides, scouts ahead.
            var ahead: Float = 0, wing: Float = 1, strikes = 0
            // Ranks lie side by side from shore to shore, the wings beside the centre; those there is no room for form behind.
            let line = fleet.indices.filter { fleet[$0].form == .abreast && (fleet[$0].duty == .line || fleet[$0].duty == .wing) }
            let shore = sea.shores(gate.at + gate.face * 130), tight = line.isEmpty ? 1 : Armada.deep(line.map { fleet[$0] }, navy.rigs, within: shore.1 - shore.0)
            func breadth(_ m: Navy.Muster) -> Float { Float((m.count + m.ranks * tight - 1) / (m.ranks * tight)) * navy.rigs[m.rig].long * m.gap }
            let all = line.reduce(Float(0)) { $0 + breadth(fleet[$1]) + 14 }, middle = min(max(gate.at.y, shore.0 + all / 2), max(shore.1 - all / 2, shore.0 + all / 2))
            for (k, m) in fleet.enumerated() {
                let rig = navy.rigs[m.rig], q = squads.count, first = ships.count, long = m.form == .ahead ? Float(m.count) * rig.long * m.gap : rig.long * 2 * Float(m.ranks)
                var at = gate.at + gate.face * 40, face = gate.face
                switch m.duty {
                case .line where m.form == .ahead: at = gate.at + gate.face * ((era == .drones ? 160 : era == .worldWar ? 315 : 270) - ahead); ahead += Float(m.count) * rig.long * m.gap
                case .line, .carriers: at = gate.at + gate.face * (90 - ahead); ahead += long + 26
                case .wing: at = gate.at + gate.face * 100 + left * wing * (navy.radio ? 130 : 250); wing = -wing
                case .scouts: at = gate.at + gate.face * 210
                case .screen: at = gate.at + gate.face * 60
                case .strike:
                    // Clear of the ships in the middle, and the third behind the first.
                    let half = m.form == .abreast ? breadth(m) / 2 + 18 : 0
                    at = gate.at + gate.face * (130 - 45 * Float(strikes / 2)) + left * wing * max(90 + 70 * Float(q % 2), half)
                    wing = -wing
                    strikes += 1
                case .reserve: at = gate.at - gate.face * 60
                case .fire: at = gate.at + gate.face * 20 + left * 90
                case .hunters: at = gate.at + gate.face * 330 + left * dice.uniform(-160, 160)
                }
                if line.contains(k), let centre = line.first(where: { fleet[$0].duty == .line }) {
                    let side: Float = k == centre ? 0 : (k == line.first { $0 != centre } ? 1 : -1) * (left.y > 0 ? 1 : -1)
                    at = SIMD2(gate.at.x + gate.face.x * 110, middle + side * (breadth(fleet[centre]) + breadth(m) + 28) / 2)
                }
                at.y = min(max(at.y, 80), sea.size.y - 80)
                for _ in 0..<40 where sea.depth(at: at) < sea.draught * 1.6 { at += sea.seaward(at) * 12 }
                if m.duty == .carriers, era == .drones { face = gate.face }
                squads.append(Squad(side: s, first: first, count: m.count, duty: m.duty, form: m.form, ranks: m.ranks * (line.contains(k) ? tight : 1), gap: m.gap, name: m.name, at: at, face: bearing(face)))
                for k in 0..<m.count {
                    let place = squads[q].station(k, of: m.count, rig)
                    var p = at + face * place.x + leftOf(face) * place.y
                    for _ in 0..<60 where sea.depth(at: p) < sea.draught * 1.5 { let off = sea.seaward(p); p += simd_length(off) > 0 ? off * 6 : simd_normalize(sea.size / 2 - p) * 6 }
                    var ship = Ship(at: p, was: p, head: bearing(face), headed: bearing(face), course: bearing(face), speed: rig.speed * 0.5, aim: bearing(face), side: UInt8(s), first: UInt8(s), squad: UInt8(q), berth: UInt8(k), rig: UInt8(m.rig), known: p)
                    (ship.hull, ship.crew) = (rig.hull, rig.crew)
                    ship.beat = dice.uniform()
                    ship.load = SIMD4(dice.uniform(0, 2), dice.uniform(0, 2), dice.uniform(0, 4), dice.uniform(0, 2))
                    ship.wing = Int16(rig.wing)
                    ship.stock = era == .greatWar ? 1 : 3
                    if rig.dives { ship.under = 1 }
                    ships.append(ship)
                }
            }
        }
        for q in squads.indices { ships[squads[q].first].berth = 0 }
        washes = Array(repeating: Wash(at: .zero, born: -999, force: 0), count: ships.count * Armada.marks)
        puffs = Array(repeating: Puff(at: .zero, drift: .zero, born: -999, life: 0, size: 0, kind: 0), count: Armada.puffs)
        for s in 0..<2 { admirals[s].began = strength(s); assemble(s, sea) }
    }

    /// How many times as deep the ranks have to be for a line to fit into so much water.
    private static func deep(_ line: [Navy.Muster], _ rigs: [Rig], within room: Float) -> Int {
        (1...4).first { k in line.reduce(Float(0)) { $0 + Float(($1.count + $1.ranks * k - 1) / ($1.ranks * k)) * rigs[$1.rig].long * $1.gap + 14 } < room } ?? 4
    }

    @inline(__always) package func rig(_ i: Int) -> Rig { Navy.of[age].rigs[Int(ships[i].rig)] }
    @inline(__always) func afloat(_ i: Int) -> Bool { ships[i].state == .fights || ships[i].state == .runs }
    /// Taken: a few of those who took it bring it home.
    @inline(__always) func prize(_ i: Int) -> Bool { ships[i].state == .struck && ships[i].side != ships[i].first }
    @inline(__always) func fights(_ i: Int) -> Bool { ships[i].state == .fights }
    /// How much of her length the sea has closed over: she lies a hulk for a good while first.
    package static func drowned(_ s: Ship) -> Float { min(max((s.gone - 0.4) / 0.58, 0), 1) }
    /// What a side still has that will fight.
    package func strength(_ s: Int) -> Float {
        let rigs = navy.rigs
        return ships.indices.reduce(0) { sum, i in
            let a = ships[i]
            return Int(a.side) == s && a.first == a.side && a.state == .fights ? sum + rigs[Int(a.rig)].worth * (0.35 + 0.65 * min(a.hull / rigs[Int(a.rig)].hull, a.crew / rigs[Int(a.rig)].crew, 1)) : sum
        }
    }

    /// A tick of `dt` seconds of whoever looks on.
    package mutating func step(_ sea: Sea, _ dt: Float = 1 / 30) {
        let navy = navy, rigs = navy.rigs
        din = Din()
        n += 1
        let dt = dt * haste
        beat = dt
        clocked = clock
        clock += dt
        let now = time
        bangs.removeAll { now - $0.born > 9 }
        let old = bangs.count
        for i in ships.indices { ships[i].was = ships[i].at; ships[i].headed = ships[i].head }
        if n % 6 == 1 { look(sea) }
        if !dream { command(sea) }
        rout(sea, rigs, dt)
        captains(sea, rigs, dt)
        sail(sea, rigs, dt)
        touch(sea, rigs, dt)
        gunnery(sea, rigs, dt)
        land(sea, rigs)
        fly(sea, rigs, dt)
        damage(sea, rigs, dt)
        judge(sea)
        if !dream {
            show(sea, rigs, dt)
            sound(sea, rigs, new: old)
            lull(rigs)
        }
    }

    // What is made for the eye.
    mutating func bang(_ k: Bang.Kind, _ at: SIMD2<Float>, _ size: Float, side: Int = 0, way: SIMD2<Float> = .zero, late: Float = 0, gun: Int = 0, light: Bool = false) {
        if !dream { bangs.append(Bang(at: at, way: way, born: time + late, size: size, side: UInt32(side), kind: k.rawValue, gun: UInt32(gun), light: light ? 1 : 0)) }
    }
    /// The number of the `k`th sort of gun of ship `i`.
    static func battery(_ i: Int, _ k: Int) -> Int { i * 4 + k + 1 }
    mutating func smoke(_ k: Puff.Kind, _ at: SIMD2<Float>, _ size: Float, life: Float, drift: SIMD2<Float> = .zero) {
        guard !dream else { return }
        puffs[puff] = Puff(at: at, drift: drift, born: time, life: life, size: size, kind: k.rawValue)
        puff = (puff + 1) % puffs.count
    }

    /// A digest of all of it.
    package var likeness: UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ f: Float) { h = (h ^ UInt64(f.bitPattern)) &* 0x100_0000_01B3 }
        for s in ships { for f in [s.at.x, s.at.y, s.head, s.speed, s.hull, s.crew, s.drive, s.fire, s.gone, s.ruin, s.aim, s.seen, s.heat, Float(s.side), Float(s.state.rawValue), Float(s.target)] { mix(f) } }
        for r in runners where r.kind != .none { for f in [r.at.x, r.at.y, r.head, r.left] { mix(f) } }
        for s in shots { mix(s.to.x); mix(s.lands) }
        for p in puffs where p.born > 0 { mix(p.at.x); mix(p.born) }
        for w in washes { mix(w.at.x) }
        for b in bangs { mix(b.at.x); mix(b.born) }
        for d in dispatches { mix(Float(d.sent)) }
        for q in squads { mix(q.face); mix(Float(q.leg)) }
        mix(clock); mix(haste); mix(gap)
        var d = dice
        return (h ^ d.bits()) &* 0x100_0000_01B3
    }
}
