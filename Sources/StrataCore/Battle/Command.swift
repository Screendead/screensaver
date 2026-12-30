import Foundation
import simd

/// The armies on a field as their commanders see them, by units. Someone else counts the men: the soldiers on the GPU, or the staff's
/// own reckoning when it only plays the battle through. What it returns are posts for the men to keep to.
package final class Command {
    /// The places each unit's post was last at, newest first, `apart` units from each to the next: a column marches along them.
    package static let trail = 32, apart: Float = 6
    package static let most = 512

    /// The ground, with the works on it as they stand (Work+Command.swift).
    package internal(set) var field: Field
    package let sides: Int, seed: UInt32
    package let units: UnsafeMutableBufferPointer<Unit>
    package private(set) var posts: [Post], trails: [SIMD2<Float>]
    var plots: [Plot] = []
    /// Whether anyone commands. If not, units do as whoever set them up tells them, for trials.
    package var staffed = true
    package internal(set) var time: Float = 0
    /// The night before, if the battle has one (Eve.swift), and how many seconds it takes: `time` is below nothing until the sun is up.
    package internal(set) var eve: Eve?
    package let night: Float
    /// The council of war that sits while the camps are seen.
    var sitting: Sitting?
    /// Which sides have lost, and who has won.
    package private(set) var beaten: [Bool], victor: Int?
    /// What each side has fired so far, in the money of the age (Purse).
    var spent: [Double]
    /// How much of its will to fight each side has left, 1 to 0. It goes with the men, and it drains while others hold more of the places worth
    /// holding; in the end it goes by itself, so that no battle is for ever.
    package private(set) var will: [Float]
    /// Who holds each of the field's places, or -1.
    package private(set) var holders: [Int]
    private var bled: [Float]
    /// How each side's day goes, where armies break and leave as armies do (Command+Fortune.swift); empty where they do not.
    var fortunes: [Fortune] = []
    /// Since the last advance.
    package internal(set) var strikes: [Strike] = []
    package internal(set) var officers: [Officer] = []
    package let houses: [House]
    /// What men have made on the field, and the messages on their way or come so lately that they are still to be read.
    package internal(set) var works: [Work] = [], dispatches: [Dispatch] = []
    /// Each work as the ground was last told of it; the cells laid anew since the last advance; and what the soldiers' roads know of the works.
    var laid: [UInt32] = []
    /// How often the ways have changed, and at which of those times each corps of a siege last found its way: a siege's corps find theirs again as they next march.
    var turnings = 0, found: [Int: Int] = [:]
    package internal(set) var relaid: [(SIMD2<Int>, SIMD2<Int>)] = []
    package var surveys = Surveys()
    /// What flies over it; nil in the ages before anything did, and in trials.
    package private(set) var skies: Skies?
    /// The siege, where the fight is one (Siege.swift): then nobody draws up in the open, and every unit has its orders from there.
    package internal(set) var besieging: Siege?
    package var era: Era { field.engagement.era }
    /// The war of the trenches, where there is one (Campaign.swift): then every unit has its orders from there. And the council that sits over the next attack.
    package internal(set) var campaign: Campaign?
    var muse: Moot<Campaign.Plan>?, rethinks: Moot<Siege.Verdict>?
    /// The ways for whatever drives in a city.
    lazy var drives = Router(Ways(size: field.size, grid: field.grid, going: zip(field.driven, field.bare.isEmpty ? field.going : field.bare).map { $0 ? $1 : 0 }))
    /// Gas on the wind.
    package internal(set) var clouds: [Cloud] = []
    /// Of each square of the staff's map, how much is on fire; nothing if nothing is, and in the age of powder, where nobody asks.
    package internal(set) var burning: [UInt8] = []
    /// Ticks since the first of the fight, its night among them.
    package var ticks: Int { Int(((time + night) * 30).rounded()) }
    /// Ticks in a second of whoever looks on, just now: messages go at a pace he can follow.
    package var tempo: Float = 8
    /// The onlooker's seconds, and what he is told.
    package var clock: Float = 0
    package internal(set) var telling = Telling()
    /// How often what each general means to do wins, in ten, if his council has tried it.
    var chances = [Int?](repeating: nil, count: 4)
    var heard = Heard(), rides = Rides()
    /// What the places of the field are called, and which squares have a road.
    lazy var places = Gazetteer(field)
    lazy var roads = Command.roads(field)
    lazy var charted = chart()
    /// Where each side's broken men run.
    package let homes: [SIMD2<Float>]
    var began: [Float]
    var dice: Dice
    let staffs: [Staff], lie: Lie, router: Router
    /// The generals' map and their council; nil where every marshal goes by his own judgement.
    var atlas: Atlas?, council: Council?
    /// Whether this is only a general's imagining, that nobody looks at.
    let imagined: Bool
    /// Whether whoever ticks it has time to wait for the councils when their plans are due on the map, and not only when they are heard.
    package var patient = false
    /// Whether nobody will ever look at it: then nobody writes or rides, and an order only takes its time.
    var unseen = false
    var mute: Bool { imagined || unseen }
    /// What part of its strength a side has left.
    func standing(_ s: Int) -> Float { beaten[s] ? -0.4 : units.reduce(Float(0)) { $0 + ($1.side == s && !$1.phantom ? $1.report.men * $1.drill.worth : 0) } / max(began[s], 1) }
    /// What part of all the foot has an enemy within shot, skirmishers apart.
    package var met: Float {
        let foot = units.filter { $0.fights && $0.arm == .foot }, all = units.filter { $0.fights && [.foot, .rifles, .horse].contains($0.arm) }
        let shot = max(150, (era.troop(.foot)?.drill.range ?? 0) * 0.9)
        return Float(foot.filter { u in all.contains { $0.side != u.side && simd_distance_squared($0.report.at, u.report.at) < shot * shot } }.count) / Float(max(foot.count, 1))
    }
    /// What each side means to do, what it fights to keep, and who has the upper hand where.
    package internal(set) var schemes: [Scheme] = [], seats: [Seat] = [], sway: Sway

    /// `men`: about how many a side brings. Or the `units` given, for trials. `lie` and `router` may be shared by battles on one field, one
    /// after another.
    /// `eve`: it begins the night before, in camp.
    package convenience init(field: Field, houses: [House], men: Int, seed: UInt32, units: [Unit]? = nil, wit: Wit = .full, eve: Bool = false) {
        self.init(field: field, houses: houses, minds: houses.map { Minds($0.genome) }, men: men, seed: seed, units: units, lie: Lie(field), router: Router(field.ways), wits: houses.map { _ in wit }, eve: eve)
    }
    init(field: Field, houses: [House], minds: [Minds], men: Int, seed: UInt32, units given: [Unit]?, lie: Lie, router: Router, wits: [Wit], atlas: Atlas? = nil, orders: [[[Leg]]]? = nil, eve: Bool = false) {
        self.field = field
        self.houses = houses
        self.lie = lie
        self.router = router
        self.seed = seed
        sides = minds.count
        let entrenched = given == nil && field.setting != nil && minds.count == 2 ? Campaign.muster(field, minds.count, seed: seed) : nil
        let encircled = given == nil ? field.stronghold.map { Siege.muster($0, field.engagement.era, seed: seed, men: men) } : nil, mustered = entrenched?.1 ?? encircled?.1
        (campaign, besieging) = (entrenched?.0, encircled?.0)
        self.atlas = orders == nil && wits.allSatisfy { $0 == .none } || given != nil || entrenched != nil ? nil : atlas ?? Atlas(field, sides: minds.count, router: router)
        council = self.atlas.map(Council.init)
        imagined = orders != nil
        night = eve && given == nil && orders == nil && mustered == nil ? Eve.Hours(sides).night : 0
        time = 0 - night
        dice = Dice(seed, 7)
        (beaten, spent) = (Array(repeating: false, count: sides), Array(repeating: 0, count: sides))
        homes = (0..<minds.count).map { let c = field.camps[$0]; return simd_clamp(c.at - c.face * 900, SIMD2(8, 8), SIMD2<Float>(field.size) - 8) }
        let armies = given.map { [($0, [])] } ?? mustered ?? minds.enumerated().map { field.engagement.era.age.army($0, $1, men: men, field.engagement.era) }
        var all: [Unit] = [], staffs: [Staff] = []
        let count = armies.reduce(0) { $0 + $1.0.count }
        for (s, (units, corps)) in armies.enumerated() where given == nil {
            let staff = Staff(side: s, minds: minds[s], field: field, units: count)
            officers.append(Officer(at: field.camps[s].at, side: s, rank: 0, corps: -1))
            for c in corps {
                staff.raise(Corps(units: (c.units.lowerBound + all.count)..<(c.units.upperBound + all.count), horse: c.horse, phantom: c.phantom, marshal: officers.count))
                officers.append(Officer(at: field.camps[s].at, side: s, rank: 1, corps: staffs.reduce(staff.corps.count - 1) { $0 + $1.corps.count }))
            }
            staffs.append(staff)
            all += units
        }
        if let given { all = given }
        self.staffs = staffs
        var first = 0
        units = .allocate(capacity: all.count)
        for (i, u) in all.enumerated() {
            var v = Unit(side: u.side, corps: u.corps, troop: u.troop, men: u.men, first: first, at: u.at, face: u.face, shape: u.shape)
            v.phantom = u.phantom
            (units.baseAddress! + i).initialize(to: v)
            first += u.men
        }
        soldiers = first
        sway = Sway(field.size)
        seats = (0..<minds.count).map { Seat(at: field.camps[$0].seat) }
        began = Array(repeating: 0, count: minds.count)
        will = Array(repeating: 1, count: minds.count)
        bled = Array(repeating: 0, count: minds.count)
        // To begin with a place belongs to whoever is camped nearest, unless it lies in the middle.
        holders = field.places.map { p in
            let far = (0..<minds.count).map { simd_distance(field.camps[$0].at, p.at) }, near = far.min()!
            return far.filter { $0 < near + 120 }.count > 1 ? -1 : far.firstIndex(of: near)!
        }
        posts = Array(repeating: Post(), count: all.count)
        trails = Array(repeating: .zero, count: all.count * Command.trail)
        for u in all where !u.phantom { began[u.side] += Float(u.men) * u.drill.worth }
        (works, laid, surveys.known) = (field.works, field.works.map(\.told), Command.roadworks(field.works))
        schemes = minds.map { _ in Scheme() }
        if !era.passed, field.setting == nil, besieging == nil, campaign == nil { fortunes = staffs.map { Fortune(corps: $0.corps.count) } }
        // In trenches there is one thing to look at, and it is on the ground.
        if given == nil, campaign == nil, Skies.over(field.engagement.era) { skies = Skies(sides: sides, seed: seed, era: field.engagement.era) }
        // In a siege nobody draws up in the open: every unit has its place from the siege. Nor in trenches.
        if besieging != nil { invest() } else if campaign != nil { for s in staffs { gather(s); s.whole = s.strength } } else {
            if let orders { obey(orders) } else if night > 0 { encamp(wits, men: men) } else { plan(wits, men: men) }
            if night == 0 { for s in staffs { deploy(s); dispose(s) } }
        }
        skies?.embark(self)
        // In a general's head the works of both sides are laid on the ground at one go: nobody draws them, and there are a hundred such battles to a council.
        if imagined, works.count > laid.count {
            self.field.lay(works, mended: !works.allSatisfy { !$0.bars && !$0.carries })
            (laid, router.ways) = (works.map(\.told), self.field.ways)
        }
        for s in staffs { look(s); gather(s); chart(s) }
        if campaign != nil { man() } else if night > 0 { attend(1e6) } else if besieging == nil { rouse() } else { for s in staffs { lead(s, 0) } }
        settle()
        if besieging == nil { sway.count(units); sway.shift(1) }
        if given == nil, !imagined, night == 0 { if besieging != nil { resolve(wits) } else if campaign != nil { point() } else { sketch() } }
    }
    /// General and marshals make up their minds as the battle begins.
    func rouse() { for s in staffs { lead(s, 0); for c in s.corps.indices where !s.corps[c].units.isEmpty { general(s, c); if s.corps[c].legs.isEmpty { marshal(s, c) } else { direct(s, c) } } } }
    deinit { units.deallocate(); sway.free() }
    package let soldiers: Int

    /// Posts and trails for units that have just been put where they are.
    func settle() {
        for i in units.indices {
            for k in 0..<Command.trail { trails[i * Command.trail + k] = units[i].at - units[i].face * Float(k) * Command.apart }
            post(i)
        }
    }

    /// All that its next tick depends on beside the field, to be put away and taken up again.
    struct Kept: Codable {
        var units: [Unit], trails: [SIMD2<Float>], time: Float, spent: [Double], beaten: [Bool], victor: Int?, officers: [Officer], houses: [House], began: [Float], dice: Dice, seed: UInt32, staffs: [Staff.Kept]
        var will: [Float], bled: [Float], holders: [Int], schemes: [Scheme], seats: [Seat], works: [Work], dispatches: [Dispatch], surveys: Surveys, clouds: [Cloud], heard: Heard, tempo: Float, night: Float, eve: Eve?, campaign: Campaign?, besieging: Siege?, clock: Float, telling: Telling, skies: Skies.State?, burning: [UInt8], fortunes: [Fortune]
        /// As old as the maps its corps march by (Staff.Kept.ways).
        var turnings: Int, found: [Int: Int]
    }
    package var kept: Data? {
        let e = PropertyListEncoder()
        e.outputFormat = .binary
        return try? e.encode(snapshot(thoughts: true))
    }
    /// `thoughts`: with what the generals are thinking over, once they have done so.
    func snapshot(thoughts: Bool) -> Kept {
        Kept(units: Array(units), trails: trails, time: time, spent: spent, beaten: beaten, victor: victor, officers: officers, houses: houses, began: began, dice: dice, seed: seed,
             staffs: staffs.map { $0.kept(thoughts: thoughts, worked: thoughts && (!works.isEmpty || !burning.isEmpty)) }, will: will, bled: bled, holders: holders, schemes: schemes, seats: seats, works: works, dispatches: thoughts ? dispatches : [], surveys: surveys, clouds: clouds, heard: heard, tempo: tempo,
             night: night, eve: eve, campaign: campaign.map { c in var c = c; if thoughts, let muse { c.next = muse.verdict }; return c }, besieging: besieging.map { b in var b = b; if thoughts, let rethinks { b.verdict = rethinks.verdict }; return b }, clock: clock, telling: telling, skies: skies?.s, burning: burning, fortunes: fortunes, turnings: turnings, found: found)
    }
    package convenience init?(field: Field, kept: Data) {
        // Not of this field, or not of minds that this build can read.
        guard let k = try? PropertyListDecoder().decode(Kept.self, from: kept), k.holders.count == field.places.count, k.houses.count == k.staffs.count, k.houses.count <= field.camps.count,
              k.houses.allSatisfy({ $0.genome.count == Minds.count }), k.staffs.allSatisfy({ $0.sightings.count == k.units.count }), k.trails.count == k.units.count * Command.trail else { return nil }
        self.init(field: field, kept: k)
    }
    /// The battle as someone believes it to stand, for him to fight on in his head by these orders.
    /// `side`: whose head it is. What he tells his own is some time on the way; the others do at once whatever he fears of them.
    convenience init(field: Field, imagined k: Kept, of side: Int, orders: [[[Leg]]], luck: UInt32, minds: [Minds], lie: Lie, atlas: Atlas?) {
        self.init(field: field, kept: k, minds: minds, lie: lie, atlas: atlas, imagined: true)
        dice = Dice(luck, 7)
        for (s, legs) in zip(staffs, orders) {
            skies?.heed(s.side, legs)
            (s.thought, s.ponders) = (nil, .infinity)
            for c in s.corps.indices {
                s.corps[c].mail = []
                guard c < legs.count, !legs[c].isEmpty else { continue }
                if s.side == side, legs[c] != s.corps[c].ahead { bid(s, c, legs: legs[c]) } else { (s.corps[c].legs, s.corps[c].leg, s.corps[c].sent) = (legs[c], 0, false) }
            }
        }
    }
    init(field: Field, kept k: Kept, minds: [Minds]? = nil, lie: Lie? = nil, atlas map: Atlas? = nil, imagined: Bool = false) {
        (self.field, houses, seed, dice) = (field, k.houses, k.seed, k.dice)
        (self.lie, router, sides, self.imagined) = (lie ?? Lie(field), Router(field.ways), k.houses.count, imagined)
        // Generals who have plans, or whose council is still to be heard, have a map.
        atlas = map ?? (k.staffs.contains { $0.corps.contains { !$0.legs.isEmpty } } || k.eve.map { $0.spoken < k.houses.count && $0.wits.contains { $0 != .none } } ?? false ? Atlas(field, sides: k.houses.count, router: router) : nil)
        council = atlas.map(Council.init)
        (time, spent, beaten, victor, officers, began, trails) = (k.time, k.spent, k.beaten, k.victor, k.officers, k.began, k.trails)
        (will, bled, holders, schemes, seats, sway) = (k.will, k.bled, k.holders, k.schemes, k.seats, Sway(field.size))
        (works, dispatches, surveys, clouds, heard, tempo, night, eve, campaign, besieging, clock, telling, skies) = (k.works, k.dispatches, k.surveys, k.clouds, k.heard, k.tempo, k.night, imagined ? nil : k.eve, k.campaign, k.besieging, k.clock, k.telling, k.skies.map { Skies($0, field.engagement.era) })
        fortunes = k.fortunes
        burning = k.burning
        homes = (0..<k.houses.count).map { let c = field.camps[$0]; return simd_clamp(c.at - c.face * 900, SIMD2(8, 8), SIMD2<Float>(field.size) - 8) }
        units = .allocate(capacity: k.units.count)
        _ = units.initialize(from: k.units)
        soldiers = k.units.last.map { $0.first + $0.men } ?? 0
        posts = Array(repeating: Post(), count: k.units.count)
        staffs = zip(k.houses, k.staffs).enumerated().map { s, h in
            let staff = Staff(side: s, minds: minds?[s] ?? Minds(h.0.genome), field: field, units: k.units.count)
            staff.take(up: h.1)
            return staff
        }
        // What a general imagines he imagines on the ground as it is; a battle taken up again lays its works on the ground its seed made.
        if imagined { laid = works.map(\.told) } else { relay(); (turnings, found) = (k.turnings, k.found) }
        if streets, !imagined { steer() }
        if campaign == nil { for (s, was) in zip(staffs, k.staffs) { for c in s.corps.indices where was.ways[c].isEmpty { router.distances(to: s.corps[c].objective, into: s.far[c]) } } }
        for i in units.indices { post(i) }
        if besieging == nil { sway.count(units); sway.shift(1) }
        if let eve, eve.spoken == 0 { convene() }
    }

    /// `dt` seconds of command, on what the units last reported.
    package func advance(by dt: Float, _ reports: [Report]) {
        let was = time
        time += dt
        strikes.removeAll(keepingCapacity: true)
        relaid.removeAll(keepingCapacity: true)
        // The small ones are nothing to go back to.
        dispatches.removeAll { Float(ticks - $0.comes) > ($0.rank == 0 ? 12 : 2) * tempo }
        for i in units.indices { units[i].report = reports[i] }
        let ordered = keepsOrder
        if ordered { survey() }
        // Everyone in command thinks every so often, and no two at once.
        // In a general's head they think half as often.
        let slow: Float = imagined ? 2 : 1
        func due(_ every: Float, _ phase: Int) -> Bool { let p = Float(phase) * 0.618; return ((time / every + p).rounded(.down)) != ((was / every + p).rounded(.down)) }
        if !mute, staffed { if was == 0, night == 0 { overture(chances) }; narrate() }
        if was < 0 { vigil(was) } else { count(dt) }
        if campaign != nil { wage(dt) } else if victor == nil, was >= 0 {
            leaguer(dt)
            for s in staffs where !beaten[s.side] {
                if due(0.5 * slow, s.side) { look(s); gather(s); chart(s) }
                lead(s, dt)
                deliver(s)
                if besieging != nil { besiege(s, dt); continue }
                // The corps move off one after another.
                for c in s.corps.indices where !s.corps[c].units.isEmpty && time > 0.5 + 0.3 * Float((c * 5 + s.side * 3) % 8) {
                    bear(s, c, dt, look: due(0.7, c + 3 * s.side))
                    if afield, due(3 * slow, c + 3 * s.side) { skirt(s, c) }
                    if afield, due(2, c + 5 * s.side) { relieve(s, c); bide(s, c) }
                    if due(9, c + 7 * s.side) { general(s, c) }
                    if s.corps[c].legs.isEmpty { if due(6, c + 5 * s.side) { marshal(s, c) } } else if due(1.2, c + 5 * s.side) { direct(s, c) }
                    for i in s.corps[c].units where units[i].report.men >= 1 {
                        if due(1.6 * slow, i) { let was = units[i].shape; captain(s, c, i); if ordered { fit(i, was: was) } }
                        if units[i].drill.range > 0, due(0.5 * slow, i) { aim(s, i) }
                    }
                }
                cunning(s, dt)
                boast(s)
                ponder(s)
                if due(0.5, 11 + 2 * s.side) { tidings(s) }
            }
        }
        // Whoever reckons in long steps has no use for wings.
        if let skies { if dt < 0.1 { skies.tick(self) } else { skies.reckon(self, dt) } }
        for i in units.indices {
            if units[i].scared > 0 { units[i].scared = max(units[i].scared - dt, 0) }
            if units[i].smoke > 0 { units[i].smoke = max(units[i].smoke - dt, 0) }
            if units[i].report.men > 0 { march(i, dt, ordered) }
            post(i)
        }
        if !clouds.isEmpty { drift(dt) }
        // In a general's head a bank of earth stands as it stood when he began to think: only what bars the way, or carries men over, is worth laying again.
        if !imagined || field.setting != nil || works.contains(where: { $0.bars || $0.carries }) { relay() }
        guard !imagined else { return }
        // In a siege the walls say whose the ground is.
        if due(0.5, 5), besieging == nil { sway.count(units) }
        sway.shift(min(dt * 1.2, 1))
        if victor == nil, staffed, due(0.5, 9), time >= 0 || eve!.spoken > 0 { if besieging != nil { outline() } else if campaign != nil { point() } else { sketch() } }
    }

    /// Who holds what, what that and the losses have cost each side's will, and who is beaten.
    private func count(_ dt: Float) {
        guard victor == nil else { return }
        if Int(time) != Int(time - dt) {
            for (p, place) in field.places.enumerated() {
                var there = SIMD4<Float>()
                for u in units where u.fights && simd_distance_squared(u.report.at, place.at) < 80 * 80 { there[u.side] += u.strength }
                let most = there.max()
                if most > 0.4, most > 0.6 * there.sum() { holders[p] = (0..<4).first { there[$0] == most }! }
            }
        }
        if staffed, campaign == nil, Int(time) != Int(time - dt) {
            for s in 0..<sides where !beaten[s] { siege(s); pincers(s); if !imagined || Int(time) % 4 == 0 { lifelines(s) } }
        }
        var left = Array(repeating: Float(0), count: sides)
        for u in units where !u.phantom { left[u.side] += u.report.men * u.drill.worth }
        // In trenches and in a city it is ground that counts, and who has it when the day is done (Campaign.swift).
        if let c = campaign { for s in 0..<sides { will[s] = max(1 - c.lost(s) - 0.4 * (1 - left[s] / max(began[s], 1)), 0.05) }; return }
        let held = (0..<sides).map { beaten[$0] ? 0 : holds($0) }, most = held.max() ?? 0, late = 0.00002 * max(time - 150, 0)
        // Where armies break as armies do, no side fights on past two fifths of it: then its retreat is sounded, and it is beaten when it has left the field.
        if mortal {
            // What a general has in hand is what he sees standing as much as what it is worth: an army is not beaten for its chariots while its foot stands.
            var heads = [Float](repeating: 0, count: sides), all = heads
            for u in units where !u.phantom { heads[u.side] += u.report.men; all[u.side] += Float(u.men) }
            let parts = (0..<sides).map { 0.5 * (left[$0] / max(began[$0], 1) + heads[$0] / max(all[$0], 1)) }
            for s in 0..<sides where !beaten[s] {
                if staffed { bled[s] += dt * (0.0012 * (most - held[s]) + late) }
                will[s] = max(1 - 2.4 * (1 - parts[s]) - bled[s], 0)
            }
            if staffed, Int(time) != Int(time - dt) { for (s, gone) in fate(parts).enumerated() where gone { rout(s) } }
            let standing = (0..<sides).filter { !beaten[$0] }
            if standing.count <= 1 { victor = standing.first ?? left.indices.max { left[$0] < left[$1] } }
            return
        }
        for s in 0..<sides where !beaten[s] {
            let part = left[s] / max(began[s], 1)
            if staffed { bled[s] += dt * (0.0012 * (most - held[s]) + late) }
            // They fight for all they have: until three in four of them are gone, or their seat is taken.
            will[s] = max(1 - 1.33 * (1 - part) - bled[s], 0)
            if will[s] <= 0 { rout(s) }
        }
        let standing = (0..<sides).filter { !beaten[$0] }
        if standing.count <= 1 { victor = standing.first ?? left.indices.max { left[$0] < left[$1] } }
    }
    /// A second of whoever stands at a side's seat. When the enemy has had the better of it there for long enough, it is his.
    private func siege(_ s: Int) {
        var foes: Float = 0, own: Float = 0
        for u in units where u.fights {
            let d = simd_distance_squared(u.report.at, seats[s].at)
            if u.side == s { if d < 150 * 150 { own += u.strength } } else if d < 100 * 100 { foes += u.strength }
        }
        seats[s].threat = foes > 0.8 && foes > 1.2 * own ? min(seats[s].threat + 1 / 8, 1) : max(seats[s].threat - 1 / 12, 0)
        if seats[s].threat >= 1 { seats[s].fell = time; rout(s) }
    }
    /// Which of a side's units have enemies close by on two sides at once.
    private func pincers(_ s: Int) {
        for i in units.indices where units[i].side == s && units[i].fights {
            var sum = SIMD2<Float>(), all: Float = 0
            for u in units where u.side != s && u.fights {
                let d = u.report.at - units[i].report.at, square = simd_length_squared(d)
                guard square < 150 * 150 else { continue }
                let w = u.strength / (1 + square / 4900)
                sum += d / max(square.squareRoot(), 1) * w
                all += w
            }
            let caught = all > 0.45 && simd_length(sum) < 0.55 * all && units[i].shape != .ring
            units[i].beset = caught ? units[i].beset + 1 : max(units[i].beset - 1, 0)
        }
    }
    /// Which of a side's units can no longer come home but through the enemy.
    private func lifelines(_ s: Int) {
        let ways = field.ways, n = ways.stand.count, own = strengths
        withUnsafeTemporaryAllocation(of: Int32.self, capacity: 2 * n) { all in
            let list = all.baseAddress!, seen = list + n
            for q in 0..<n { seen[q] = 0 }
            func shut(_ q: Int) -> Bool {
                let c = min(q / ways.squares.x / 2, own.size.y - 1) * own.size.x + min(q % ways.squares.x / 2, own.size.x - 1), mine = own.maps[s * own.count + c]
                var foes: Float = 0
                for k in 0..<sides where k != s && !beaten[k] { foes += own.maps[k * own.count + c] }
                return foes > 0.5 && foes > 1.6 * mine
            }
            var head = 0, tail = 1
            list[0] = Int32(ways.footing(seats[s].at))
            seen[Int(list[0])] = 1
            while head < tail {
                let q = Int(list[head])
                head += 1
                for k in 0..<8 where ways.cost[q * 8 + k] < .infinity {
                    let t = q + Ways.steps[k].y * ways.squares.x + Ways.steps[k].x
                    if seen[t] == 0, !shut(t) { seen[t] = 1; list[tail] = Int32(t); tail += 1 }
                }
            }
            for i in units.indices where units[i].side == s && units[i].fights && units[i].arm != .raiders {
                units[i].cut = seen[ways.footing(units[i].report.at)] == 1 ? max(units[i].cut - 3, 0) : units[i].cut + (imagined ? 4 : 1)
            }
        }
    }
    /// Every side's strength about each square of 32 units, as it is.
    private var strengths: (size: SIMD2<Int>, count: Int, maps: [Float]) {
        let size = SIMD2((field.size.x + 31) / 32, (field.size.y + 31) / 32), n = size.x * size.y
        var maps = [Float](repeating: 0, count: n * sides)
        for u in units where u.fights { let c = simd_clamp(SIMD2(whole: u.report.at / 32), .zero, size &- 1); maps[u.side * n + c.y * size.x + c.x] += u.strength }
        maps.withUnsafeMutableBufferPointer { m in for k in 0..<sides { Chart.blur(m.baseAddress! + k * n, size, 1.4) } }
        return (size, n, maps)
    }
    /// Ends the battle in a side's favour, whatever is left of the others.
    package func award(to side: Int) {
        for s in 0..<sides where s != side { rout(s) }
        victor = side
    }
    /// A side that is beaten holds nothing and sees no one.
    private func rout(_ s: Int) {
        (beaten[s], will[s]) = (true, 0)
        for p in holders.indices where holders[p] == s { holders[p] = -1 }
        for i in units.indices { units[i].seenBy &= ~(UInt8(1) << s) }
        triumph(over: s)
    }
    /// What part of the places worth holding a side holds.
    func holds(_ side: Int) -> Float {
        var mine: Float = 0, all: Float = 0
        for (p, place) in field.places.enumerated() { all += place.worth; if holders[p] == side { mine += place.worth } }
        return mine / max(all, 0.01)
    }

    /// The post goes on along its way, no faster than its men can follow, and at the end of it turns the way it is to look.
    /// `ordered`: and round others of its own.
    private func march(_ i: Int, _ dt: Float, _ ordered: Bool) {
        let u = units.baseAddress! + i, steers = ordered && plots[i].kept && !u.pointee.flees
        if steers { steer(i, dt) }
        // By night nobody waits for his men, who have only to fall in behind him.
        var lag = time < 0 ? 0 : simd_distance(u.pointee.report.at, u.pointee.middle)
        // The middle of a long file is somewhere along the way it has come; and as its men stop short of their places, it goes on without waiting for them to be in them.
        // Tanks in the open that waited for their file to form never set out: it forms along the way they have come.
        if u.pointee.drill.chariot || afield && u.pointee.drill.tank || besieging != nil, u.pointee.shape == .column, time >= 0 { lag = simd_distance(u.pointee.report.at, trails[i * Command.trail + min(Int(u.pointee.extent.x / 2 / Command.apart), Command.trail - 1)]) - (besieging != nil ? 15 : u.pointee.drill.chariot ? 40 : 60) }
        func turn(_ to: SIMD2<Float>, _ rate: Float) {
            let t = simd_mix(u.pointee.face, to, SIMD2(repeating: min(dt * rate, 1)))
            u.pointee.face = simd_length(t) > 0.05 ? simd_normalize(t) : to
        }
        let from = u.pointee.at, faced = u.pointee.face, orderly = u.pointee.orderly || steers
        var left = pace(u.pointee) * max(field.going[field.index(u.pointee.at)], 0.35) * min(max(1.4 - lag / 40, 0), 1) * dt
        // A line that only shifts its ground keeps its front to the enemy, and goes the slower for it; a column, a charge and any longer march go where they look.
        let nimble: Float = u.pointee.shape == .column ? 4 : u.pointee.arm == .horse ? 2 : 1.6
        let shifts = shifts(u)
        if shifts { turn(u.pointee.look, 1.6) }
        // Where fronts have met a unit pushes no further than its men can; it may still draw back. Horse rides on through.
        if u.pointee.report.engaged > 0.04, u.pointee.arm != .horse, let next = u.pointee.way.first, simd_dot(next - u.pointee.at, u.pointee.face) > 0 || simd_distance(next, u.pointee.at) < 12 { left = 0 }
        if steers, u.pointee.waits { left = 0 }
        // A body of men gathers way and loses it.
        let wish = left, own = pace(u.pointee), calm = ordered && !u.pointee.flees
        if calm {
            u.pointee.speed += min(max((u.pointee.way.first == nil ? 0 : left / dt) - u.pointee.speed, -6 * own * dt), 3 * own * dt)
            left = u.pointee.speed * dt
            if !u.pointee.charges, let end = u.pointee.way.last, end == u.pointee.way.first { left = min(left, max(simd_distance(end, u.pointee.at) * (1 - exp(-7 * dt)), 0.1)) }
        }
        while left > 0, let next = u.pointee.way.first {
            var go = next - u.pointee.at, far = simd_length(go)
            // Round somebody, and not to the next place on the way.
            if steers, u.pointee.veer != 0, far > 4 { let a = u.pointee.veer; go = SIMD2(go.x * cos(a) - go.y * sin(a), go.x * sin(a) + go.y * cos(a)); go *= (left + 1) / far; far = left + 1 }
            // A corner is turned beside whoever else turns it.
            if orderly, simd_distance(next, u.pointee.at) < 26, u.pointee.way.last != next { u.pointee.way.removeFirst(); continue }
            if far > 0.01 { if shifts { left *= 0.75 + 0.25 * simd_dot(go / far, u.pointee.face) } else { turn(go / far, nimble) } }
            if far <= left { u.pointee.at = next; u.pointee.way.removeFirst(); left -= far } else { u.pointee.at += go / far * left; left = 0 }
        }
        if steers { keep(i, from, faced, wish, dt); plots[i] = plot(i) } else if orderly { elbow(i, from, dt, gently: calm) }
        if calm { u.pointee.speed = min(u.pointee.speed, simd_distance(u.pointee.at, from) / dt + 3 * own * dt) }
        u.pointee.moved = simd_distance_squared(u.pointee.at, from) > 4 * dt * dt ? (u.pointee.at - from) / dt : .zero
        let at = u.pointee.at, first = i * Command.trail
        trails.withUnsafeMutableBufferPointer { t in
            while simd_distance(t[first], at) >= Command.apart {
                let next = t[first] + simd_normalize(at - t[first]) * Command.apart
                for k in stride(from: Command.trail - 1, to: 0, by: -1) { t[first + k] = t[first + k - 1] }
                t[first] = next
            }
        }
    }
    /// Where nobody marches in order (Command+Order.swift), and for those in open order: on the march no unit walks into one of its own, nor stands on it: it waits behind it, or goes along it. Those in open order, and the guns, let the others
    /// through; and whoever has further to go passes those who have come where they were to be.
    /// `gently`: he slows as he comes up to it, and does not stop and go behind it.
    private func elbow(_ i: Int, _ from: SIMD2<Float>, _ dt: Float, gently: Bool) {
        let u = units.baseAddress! + i, e = u.pointee.extent, face = u.pointee.face, right = SIMD2(-face.y, face.x)
        var step = u.pointee.at - from
        let middle = from - face * e.x / 2, most = 0.4 * u.pointee.drill.pace * dt, keep = afield
        for k in 0..<8 where u.pointee.beside[k] >= 0 {
            let j = Int(u.pointee.beside[k]), v = units.baseAddress! + j
            guard v.pointee.report.men >= 1, v.pointee.orderly, (v.pointee.drill.range > 0) == (u.pointee.drill.range > 0) || keep, !keep || v.pointee.solid && u.pointee.solid else { continue }
            if u.pointee.way.first != nil, v.pointee.way.first == nil { continue }
            let ahead = v.pointee.face, aside = SIMD2(-ahead.y, ahead.x), o = v.pointee.extent, d = middle - (v.pointee.at - ahead * o.x / 2), across = simd_dot(d, aside), along = simd_dot(d, ahead)
            let x = o.y + abs(simd_dot(face, aside)) * e.x / 2 + abs(simd_dot(right, aside)) * e.y + 5 - abs(across)
            let y = o.x / 2 + abs(simd_dot(face, ahead)) * e.x / 2 + abs(simd_dot(right, ahead)) * e.y + 7 - abs(along)
            let deep = min(x, y), soft = 1 - exp(-6 * dt)
            guard deep > (gently ? -12 : 0) else { continue }
            let away = x < y ? aside * (across < 0 || across == 0 && i < j ? -1 : 1) : ahead * (along < 0 || along == 0 && i < j ? -1 : 1)
            step -= away * min(simd_dot(step, away) + (gently ? max(-deep * soft - simd_dot(v.pointee.moved, away) * dt, 0) : 0), 0)
            if deep > 3 { step += away * (gently ? min((deep - 3) * soft, most) : most) }
        }
        let to = simd_clamp(from + step, SIMD2(4, 4), SIMD2<Float>(field.size) - 4)
        if field.going[field.index(to)] > 0 { u.pointee.at = to }
    }
    func pace(_ u: Unit) -> Float { u.gait > 0 ? u.gait : (u.charges ? u.drill.rush : u.drill.pace * (u.shape == .column ? 1.25 : u.shape == .ring ? 0.6 : 1)) }

    private func post(_ i: Int) {
        let u = units[i], o = u.order(max(u.report.men, 1))
        var p = Post()
        (p.at, p.face, p.files, p.gap) = (u.at, u.face, o.files, o.gap)
        p.pace = pace(u) * 1.25
        if let t = u.target { (p.aim, p.around) = (units[t].report.at, units[t].report.spread) }
        (p.side, p.kind, p.shape, p.men, p.first, p.colours) = (UInt32(u.side), u.kind, u.shape.rawValue, UInt32(u.men), UInt32(u.first), UInt32(u.colours))
        if let b = eve?.lodging(i, at: time) { (p.files, p.gap, p.flags) = (Float(b.row), b.pitch, Post.camped) }
        p.flags |= (u.charges && (u.held < 1 || u.foe < 110) ? Post.charge : 0) | (u.holdsFire ? Post.holdFire : 0) | (u.phantom ? Post.phantom : 0) | (u.seen || !staffed ? 0 : Post.hidden)
            | (u.lost ? Post.cut : 0) | (u.beset > 1.5 ? Post.beset : 0) | (runs(i) ? Post.beaten : 0) | (victor == u.side ? Post.victor : 0) | (u.aboard ? Post.aboard : 0) | (u.level ? Post.level : 0) | (u.screened ? Post.smoke : 0) | (hemmed(i) ? Post.hemmed : 0)
        posts[i] = p
    }
}
