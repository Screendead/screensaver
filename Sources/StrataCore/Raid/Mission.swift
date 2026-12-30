import Foundation
import simd

// Who and what a raid is made of.
extension Mission {
    /// Somebody in a raid: one of the team (side 0), of the garrison (1), or of those it is all about (2).
    package struct Person: Codable {
        package enum Mode: UInt8, Codable { case stands, walks, sits, sleeps, rises, seeks, fights, holds, yields, bound, led, down, gone }
        package static let leader: UInt8 = 1, breacher: UInt8 = 2, marksman: UInt8 = 3
        package var side: UInt8, mode: Mode
        /// What a guard is here for (Site.Post.Duty), or a raider's part in his element; and the post or the element he belongs to, or whom he follows.
        package var duty: UInt8 = 0, unit = -1
        package var at: SIMD2<Float>, step = SIMD2<Float>(), face = SIMD2<Float>(1, 0)
        /// Where he means to be, the corners on his way there, and how fast he goes, in metres a second.
        package var dest: SIMD2<Float>, path: [SIMD2<Float>] = [], gait: Float = 1.3, crouch = false
        /// What he covers while he stands; where he belongs.
        package var look: SIMD2<Float>? = nil, home: SIMD2<Float>, leg = 0
        /// 1 when whole. Until which tick he is dazed; how hard he is pressed by fire; when he is over the fence he is at; a wait of his own.
        package var health: Float = 1, stun = 0, pinned: Float = 0, work = 0, wait = 0
        /// Whom he fights, where he last knew of an enemy and when, and how nearly a guard has made somebody out.
        package var foe = -1, threat = SIMD2<Float>(), wary = -100_000, notice: Float = 0
        /// A guard the team knows of; one it means to take before the mark; the tick at which the survey finds him.
        package var known = false, marked = false, spotted = Int.max
        package var shot = 0, fired = -100_000, load = -1, stride: Float = 0
        /// A guard who has seen his own lie dead before him: 1 goes round another way, 2 keeps to a doorway.
        package var shy: UInt8 = 0
        /// How much of his light he has, for whoever looks on: all of it while he does something.
        package var glow: Float = 0
        /// The tick at which he fell.
        package var fell = 0

        package var able: Bool { mode != .down && mode != .gone && mode != .yields && mode != .bound && mode != .sleeps && mode != .led }
        /// Somebody a raider may have to shoot: not one who is still getting out of bed.
        package var hostile: Bool { side == 1 && able && mode != .rises }
    }

    /// Something shot, something that went off, something warm left behind, something that drives, floats or flies.
    package struct Shot: Codable { package var from: SIMD2<Float>, to: SIMD2<Float>, born: Int, side: UInt8, hit: Bool }
    package struct Bang: Codable {
        package enum Kind: UInt8, Codable { case flash, charge, blast, mains }
        package var at: SIMD2<Float>, born: Int, kind: Kind
    }
    package struct Trace: Codable { package var at: SIMD2<Float>, born: Int, kind: UInt8 }
    package struct Vehicle: Codable {
        package enum Role: UInt8, Codable { case eye, lift, boat, lorry, scout }
        package var role: Role, craft: UInt32, side: UInt8, at: SIMD2<Float>, head = SIMD2<Float>(1, 0), path: [SIMD2<Float>] = [], speed: Float, lift: Float = 0, beat: Float = 0, step = SIMD2<Float>()
        /// What it is doing, by its role; a tick it waits for; the element it carries.
        package var state = 0, until = 0, unit = -1
    }
}

/// A raid: all of it that changes. The place is made again from the seed; this is put away whole, and a leader who wonders how a plan would go copies it and
/// plays it on with other luck.
package struct Mission: Codable {
    package enum Phase: UInt8, Codable, Comparable {
        case survey, council, approach, assault, out, over
        package static func < (a: Phase, b: Phase) -> Bool { a.rawValue < b.rawValue }
    }
    /// What an age gives a team: weapons nobody hears, eyes for the dark, armour (how much of a hit gets through), a helicopter, small drones to send ahead.
    package struct Kit { package let quiet: Bool, nvg: Bool, armour: Float, air: Bool, scouts: Bool }
    package var kit: Kit { era == .worldWar ? Kit(quiet: true, nvg: false, armour: 1, air: false, scouts: false) : Kit(quiet: true, nvg: true, armour: era == .jets ? 0.8 : 0.7, air: true, scouts: era == .drones) }
    /// The ticks the survey takes, and at which the team sets out.
    package static let survey = 780, sets = 1860

    package let era: Era, aim: Site.Aim
    package var n = 0, phase = Phase.survey, dice: Dice
    package var people: [Person] = [], elements: [Element] = [], craft: [Vehicle] = []
    /// Each door: 0 shut, 1 open, 2 gone. The edges that have been cut, broken or blown open, as a cell twice and one more for its west edge.
    package var doors: [UInt8], breaks: [Int32] = []
    package var power = true, cut = false
    /// When the alarm goes, if nobody stops whoever means to raise it; whether it has gone; when help was sent for and when it comes.
    package var alarm: Int?, crier = -1, alarmed = false, help: Int?
    /// When it all happens at once; when the team got what it came for; when it sent to be fetched; when what it mined goes up.
    package var mark: Int?, secured: Int?, called: Int?, fuse: Int?
    /// Which element cleared each room, counted from 1, and when.
    package var cleared: [Int16], when: [Int32]
    /// The plans the leader weighed, and the one he chose.
    package var schemes: [Gambit] = [], chosen = 0
    /// The tick at which he began to think again; what he can then do; and which of it he settles on, once it has been thought through for him.
    package var wonders: Int?, choices: [Int] = [], answer: Int?
    /// What each side has fired, in the money of the age (Purse).
    var spent = [0.0, 0.0]
    package var shots: [Shot] = [], bangs: [Bang] = [], traces: [Trace] = [], says: [Dispatch] = []
    package var victor: Int?, ended = "", fled = false
    /// What is told of it in words (Mission+Telling.swift); whether it went in because it was found out; whether its end has been told, and that the first of those it came for is out of the house.
    package var telling = Telling(), rushed = false, concluded = false, outside = false, found = false
    /// Whom the line that stands is about, and until when, in the onlooker's seconds: he has all his light meanwhile; likewise the room it is all about. And
    /// which team has what they came for, and goes out first.
    package var spoken = -1, spokenUntil: Float = 0, roomUntil: Float = 0, escort = -1
    /// The how manyth place made from the seed this is; whether the barracks have got up; whether a drone has looked in; how many of those it came for were aboard when that was last told.
    package var attempt = 0, woke = false, peeked = false, aboard = 0
    /// Whether it has been said why a team lies still on its way in.
    package var halted = false
    /// Whether this is not the raid itself but one that its leader plays through in his head.
    package var dreamt = false
    /// Where what the team has come for is just now; where the garrison last knew of the team; how many of the team have got away, and of those they came for.
    package var prize: SIMD2<Float>, contact: SIMD2<Float>?, left = 0, saved = 0

    // What follows is made again from the place and what is above: the edges as they now are, and what each cell costs whoever would not be seen.
    package var north: [UInt8] = [], west: [UInt8] = [], dear: [Float] = []
    package var din = Din()
    private enum CodingKeys: String, CodingKey {
        case era, aim, n, phase, dice, people, elements, craft, doors, breaks, power, cut, alarm, crier, alarmed, help, mark, secured, called, fuse, cleared, when, schemes, chosen, wonders, choices, answer
        case shots, bangs, traces, says, victor, ended, fled, dreamt, prize, contact, left, saved, telling, rushed, concluded, outside, found, spoken, spokenUntil, roomUntil, escort, attempt, woke, peeked, aboard, halted
    }

    package init(_ site: Site, _ e: Engagement, seed: UInt32) {
        (era, aim, dice, prize) = (e.era, site.aim, Dice(seed, 73), site.prize)
        (doors, cleared, when) = ([UInt8](repeating: 0, count: site.doors.count), [Int16](repeating: 0, count: site.rooms.count), [Int32](repeating: 0, count: site.rooms.count))
        let far = simd_length(site.size)
        for (k, post) in site.posts.enumerated() {
            let mode: Person.Mode = post.duty == .sleeper ? .sleeps : post.duty == .patrol ? .walks : post.duty == .idler || post.duty == .smoker || post.duty == .radioman ? .sits : .stands
            var p = Person(side: 1, mode: mode, duty: post.duty.rawValue, unit: k, at: post.at, face: post.face, dest: post.at, gait: 1.1, home: post.at)
            // The survey finds whoever is out of doors, most of those who sit up indoors, and some of those in bed.
            let luck = dice.uniform(), indoors = site.room[site.cell(post.at)] >= 0
            if !indoors || luck < (post.duty == .sleeper ? 0.35 : 0.7) { p.spotted = 80 + Int(Float(Mission.survey - 140) * min(simd_distance(post.at, site.ways[0]) / far * 1.2, 1)) + (indoors ? 50 : 0) }
            people.append(p)
        }
        for k in 0..<site.held {
            let a = Float(k) * 2.4, p = site.near(site.prize + SIMD2(cos(a), sin(a)) * (k == 0 ? 0 : 1.3), room: site.goal)
            people.append(Person(side: 2, mode: .bound, unit: k, at: p, face: SIMD2(cos(a), sin(a)), dest: p, gait: 2.3, home: p))
        }
        for _ in 0..<site.team { people.append(Person(side: 0, mode: .gone, at: site.rims[0], dest: site.rims[0], gait: 1.6, home: site.rims[0])) }
        if era != .worldWar { let c = site.size / 2; craft.append(Vehicle(role: .eye, craft: Craft.spyDrone.rawValue, side: 0, at: c + SIMD2(site.size.y * 0.46, 0), speed: 14, lift: 60)) }
        else { craft.append(Vehicle(role: .eye, craft: Craft.fighter.rawValue, side: 0, at: SIMD2(-40, site.size.y * 0.3), head: simd_normalize(SIMD2(1, 0.25)), speed: 0.5, lift: 80)) }
        wake(site)
    }
    /// What is not kept, made again.
    package mutating func wake(_ site: Site) {
        (north, west) = (site.north, site.west)
        for (i, d) in site.doors.enumerated() where doors[i] != 0 { let c = d.cell.y * site.w + d.cell.x; if d.north { north[c] = Site.Edge.open } else { west[c] = Site.Edge.open } }
        for b in breaks { if b & 1 == 0 { north[Int(b) / 2] = Site.Edge.open } else { west[Int(b) / 2] = Site.Edge.open } }
        // A cell a known guard looks into is worth a long way round, the more the brighter it is lit.
        dear = [Float](repeating: 0, count: site.w * site.h)
        // By what the survey found, which never changes: or a raid taken up again would go another way.
        for p in people where p.side == 1 && p.unit >= 0 && p.spotted < Mission.survey && site.posts[p.unit].duty != .sleeper {
            for at in [p.home] + site.posts[p.unit].round {
                let x0 = max(Int(at.x) - 22, 0), x1 = min(Int(at.x) + 22, site.w - 1), y0 = max(Int(at.y) - 22, 0), y1 = min(Int(at.y) + 22, site.h - 1)
                for y in y0...y1 { for x in x0...x1 {
                    let c = SIMD2(Float(x) + 0.5, Float(y) + 0.5), d = simd_distance(c, at)
                    if d < 22, site.clear(at, c, site.north, site.west) { dear[y * site.w + x] += (1 - d / 22) * (site.lit[y * site.w + x] > 0.2 ? 5 : 1.5) }
                } }
            }
        }
        // And nobody walks along the windows of the quarters, where thirty men will be up within a quarter of a minute.
        for room in site.rooms where room.use == .barracks {
            let b = room.box
            for y in b.y0..<b.y1 { for x in b.x0..<b.x1 where x == b.x0 || y == b.y0 || x == b.x1 - 1 || y == b.y1 - 1 {
                let k = y * site.w + x, at = SIMD2(Float(x) + 0.5, Float(y) + 0.5)
                guard site.north[k] == Site.Edge.window || site.north[k + site.w] == Site.Edge.window || site.west[k] == Site.Edge.window || site.west[k + 1] == Site.Edge.window else { continue }
                for cy in max(y - 14, 0)...min(y + 14, site.h - 1) { for cx in max(x - 14, 0)...min(x + 14, site.w - 1) where site.room[cy * site.w + cx] < 0 {
                    let c = SIMD2(Float(cx) + 0.5, Float(cy) + 0.5), d = simd_distance(c, at)
                    if d < 14, site.clear(at, c, site.north, site.west) { dear[cy * site.w + cx] += (1 - d / 14) * 2 }
                } }
            } }
        }
    }

    package func light(_ site: Site, _ p: SIMD2<Float>) -> Float { (power ? site.lit[site.cell(p)] : 0) + site.night }
    mutating func say(_ words: String, from: SIMD2<Float>, to: SIMD2<Float>, rank: Int = 2, up: Bool = false, side: Int = 0, takes: Int = 45, after: Int = 0) {
        says.append(Dispatch(from: from, to: to, side: side, rank: rank, up: up, sent: n + after, comes: n + after + takes, manner: .radio, words: words))
    }
    /// Lays an edge open for good: a door, or what has been cut, broken or blown.
    mutating func open(_ site: Site, cell c: Int, north n_: Bool) {
        let d = Int(n_ ? site.doorNorth[c] : site.doorWest[c])
        if d >= 0 { if doors[d] == 0 { doors[d] = 1 } } else { breaks.append(Int32(c * 2 + (n_ ? 0 : 1))) }
        if n_ { north[c] = Site.Edge.open } else { west[c] = Site.Edge.open }
    }

    /// Something is heard, `reach` metres off in the open and half as far through walls. What is loud wakes the house; what is not brings somebody to look.
    mutating func noise(_ site: Site, _ sound: Din.Sound, at: SIMD2<Float>, reach: Float, loud: Bool, power: Float = 1, whose: Int = 0) {
        // It is first seen as the tick after begins.
        din.add(sound, at: at / site.size, power: power, whose: whose, moment: 1)
        var curious: [(Float, Int)] = []
        for i in people.indices where people[i].side == 1 {
            let p = people[i], d = simd_distance(p.at, at)
            guard p.mode != .down, p.mode != .gone, p.mode != .yields, d < reach, d < reach * 0.5 || site.clear(p.at, at, north, west) else { continue }
            if p.mode == .sleeps { if loud { people[i].mode = .rises; people[i].wait = n + 300 + dice.below(150) }; continue }
            (people[i].threat, people[i].wary) = (at, n)
            if loud { contact = at; if alarm == nil { (alarm, crier) = (n + 40, -1) } } else if p.mode == .stands || p.mode == .walks || p.mode == .sits, d > 1.5 { curious.append((d, i)) }
        }
        // They do not all run: the nearest goes and looks, two if somebody shouted, and the others turn their heads.
        for (k, c) in curious.sorted(by: { ($0.0, $0.1) < ($1.0, $1.1) }).enumerated() {
            if k < (sound == .shout ? 2 : 1) { (people[c.1].mode, people[c.1].dest, people[c.1].wait) = (.seeks, site.near(at, room: site.roomAt(at)), 0) } else { people[c.1].look = at }
        }
    }

    /// Who sees whom. A raider sees whoever is before him and not hidden by a wall or the dark; a guard takes a while to make out what moves in it, the
    /// longer the farther, the darker and the slower it is.
    mutating func sense(_ site: Site, _ step: Int) {
        let dt = Float(step) / 30 * (step == 1 ? 3 : 1), free = phase >= .assault || alarmed
        for i in people.indices where step > 1 || (i + n) % 3 == 0 {
            let p = people[i]
            guard p.side < 2, p.able, p.stun <= n else { continue }
            var best = -1, near = Float.infinity, grew = false
            for j in people.indices where people[j].side == 1 - p.side {
                let q = people[j], d = simd_distance(p.at, q.at)
                guard q.mode != .gone, q.mode != .down, d < 46 else { continue }
                let front = simd_dot((q.at - p.at) / max(d, 1e-3), p.face)
                if p.side == 0 {
                    guard front > -0.25 || d < 5, kit.nvg || light(site, q.at) > 0.12 || d < 12 || q.fired > n - 20, site.clear(p.at, q.at, north, west) else { continue }
                    people[j].known = true
                    // Before the mark only those who are about to give it all away, or whom the plan has marked.
                    // Before the mark nobody is shot at who is not about to give it all away, or marked to be taken; and then only if he is alone, or it is the very last moment:
                    // a man who falls beside his comrade gives it away as surely.
                    if q.hostile, d < near, free || q.mode == .fights || ((q.marked || q.notice > 0.55) && (q.notice > 0.85 || alone(site, j))) { (near, best) = (d, j) }
                } else {
                    // A guard who is up and about has a torch, which shows him what is before him in the dark, and not far.
                    let alert = p.mode == .fights || p.mode == .holds || p.mode == .seeks || alarmed, lit = light(site, q.at) > 0.25 || q.fired > n - 15, torch = alert && front > 0.8, range: Float = lit ? 42 : torch ? 17 : alert ? 8 : 6
                    guard range > d, (front > (alert ? 0 : 0.5)) || d < 2, site.clear(p.at, q.at, north, west) else { continue }
                    let speed = simd_length(q.step) * 30
                    people[i].notice += (1.15 - d / range) * (lit ? 1 : 0.6) * (speed > 2.2 ? 1.6 : q.crouch || speed < 0.3 ? 0.4 : 0.8) * (alert ? 5 : 1.2) * dt
                    grew = true
                    if d < near { (near, best) = (d, j) }
                }
            }
            // A raider takes a moment to lay his sights on a man he has not been shooting at.
            if p.side == 0 { if best != p.foe, best >= 0 { people[i].shot = max(p.shot, n + 8 + dice.below(13)) }; people[i].foe = best; continue }
            if !grew { people[i].notice = max(p.notice - 0.35 * dt, 0); if p.foe >= 0, !people[p.foe].able || !site.clear(p.at, people[p.foe].at, north, west) { people[i].foe = -1 } }
            else if people[i].notice >= 1, p.foe != best {
                // He has seen one: he shouts, the others hear, and unless he is stopped the alarm goes.
                people[i].foe = best
                (people[i].threat, people[i].wary, contact) = (people[best].at, n, people[best].at)
                if p.mode != .fights && p.mode != .holds { people[i].mode = .fights; people[i].shot = max(p.shot, n + 10 + dice.below(22)) }
                if alarm == nil { (alarm, crier) = (n + 70 + dice.below(70), i) }
                noise(site, .shout, at: p.at, reach: 22, loud: false, power: 0.6)
            }
        }
    }

    /// Whether no other guard who is up would see this one fall.
    func alone(_ site: Site, _ j: Int) -> Bool {
        !people.indices.contains { k in k != j && people[k].side == 1 && people[k].able && simd_distance(people[k].at, people[j].at) < 12 && site.clear(people[k].at, people[j].at, north, west) }
    }
    /// Whoever has an enemy before him and may shoot, shoots.
    mutating func fire(_ site: Site) {
        for i in people.indices {
            let p = people[i]
            guard p.side < 2, p.foe >= 0, p.able, p.stun <= n, p.mode != .rises, p.load < 0 else { continue }
            let q = people[p.foe]
            guard p.side == 0 ? q.hostile : q.able && q.side == 0 else { people[i].foe = -1; continue }
            people[i].face = simd_normalize(q.at - p.at + 1e-4)
            if p.side == 1 { (people[i].threat, people[i].wary) = (q.at, n) }
            var rounds = 0
            while people[i].shot <= n, rounds < 3 { shoot(site, i, p.foe); rounds += 1 }
        }
    }
    private mutating func shoot(_ site: Site, _ i: Int, _ j: Int) {
        let p = people[i], q = people[j], d = simd_distance(p.at, q.at), dir = (q.at - p.at) / max(d, 1e-3), gunner = p.side == 1 && p.duty == Site.Post.Duty.gunner.rawValue, sharp = p.side == 0 && p.duty == Person.marksman
        // Never through one of his own.
        for k in people.indices where k != i && people[k].side != 1 - p.side && people[k].mode != .gone && people[k].mode != .down {
            let r = people[k].at - p.at, along = simd_dot(r, dir)
            if along > 0.5, along < d + 1, abs(r.x * dir.y - r.y * dir.x) < 0.45 { people[i].shot = n + 5; return }
        }
        var chance: Float = (p.side == 0 ? (sharp ? 0.9 : 0.58) : gunner ? 0.2 : p.mode == .holds ? 0.22 : 0.12) / (sharp ? 1 : 1 + d / 16) * (1 - 0.65 * min(p.pinned, 1))
        if simd_length(p.step) * 30 > 1.5 { chance *= 0.6 }
        if simd_length(q.step) * 30 > 2.5 { chance *= 0.75 }
        // Whoever crouches, or has something between him and the muzzle, is half as easy to hit; and a guard shoots at a flash in the dark.
        if q.crouch || site.block[site.cell(q.at - dir * 1.1)] == 1 { chance *= 0.5 }
        // The team has night sights and the garrison has not: in the dark a guard hardly hits beyond a few metres, and at all only where he has seen a flash.
        if p.side == 1, light(site, q.at) < 0.25 { chance *= d < 5 ? 0.6 : q.fired < n - 20 ? 0.15 : 0.3 }
        let hit = dice.uniform() < chance, from = p.at + dir * 0.45, wide = SIMD2(-dir.y, dir.x) * dice.uniform(-0.09, 0.09), past = from + (dir + wide) * (d + 40)
        spent[Int(p.side)] += Purse[era].shots[0]
        shots.append(Shot(from: from, to: hit ? q.at : from + (past - from) * site.reach(from, past, north, west), born: n, side: p.side, hit: hit))
        let quiet = p.side == 0 && kit.quiet
        noise(site, gunner ? .automatic : .rifle, at: p.at, reach: quiet ? 13 : 95, loud: !quiet, power: quiet ? 0.2 : 1, whose: i + 1)
        // Whoever of the garrison shoots at a man knows where the enemy is, and so do all who hear him.
        if p.side == 1 { contact = q.at }
        people[i].fired = n
        people[i].shot = n + (gunner ? 3 : sharp ? 55 : p.side == 0 ? 10 : 11) + dice.below(6)
        people[j].pinned = min(q.pinned + (hit ? 1 : 0.3), 1.5)
        guard hit else { return }
        people[j].health -= dice.uniform(0.7, 1.6) * (q.side == 0 ? kit.armour : 1)
        if people[j].health <= 0 { fall(site, j) }
    }
    mutating func fall(_ site: Site, _ j: Int) {
        (people[j].mode, people[j].path, people[j].foe, people[j].load, people[j].step, people[j].fell) = (.down, [], -1, -1, .zero, n)
        noise(site, .thud, at: people[j].at, reach: 7, loud: false, power: 0.4)
        if people[j].side == 0 {
            din.add(.scream, at: people[j].at / site.size, power: 0.5); say("MAN DOWN", from: people[j].at, to: people[j].home, up: true)
            let down = people.reduce(0) { $0 + ($1.side == 0 && $1.mode == .down ? 1 : 0) }
            tell(down == 1 ? "A man is down." : Mission.capital(Mission.number(down)) + " men down.", weight: 6, who: j)
        } else if people[j].marked, phase == .approach, !alarmed { tell("A sentry was in the way.", then: "He is taken.", weight: 6, about: people[j].at, who: j) }
    }

    /// A step along his way: through doors, which he opens, and for a raider over what is in the way, which takes him a while.
    mutating func move(_ site: Site, _ i: Int, _ dt: Float) {
        var p = people[i]
        defer { people[i] = p }
        p.pinned = max(p.pinned - 0.5 * dt, 0)
        p.step = .zero
        guard p.mode != .down, p.mode != .gone, p.mode != .sleeps, p.mode != .yields, p.mode != .bound, p.mode != .rises, p.stun <= n else { return }
        func turn(_ to: SIMD2<Float>) { if p.foe < 0, simd_length_squared(to) > 1e-6 { p.face = simd_normalize(p.face + simd_normalize(to) * min(6 * dt, 1) + 1e-5) } }
        if simd_distance_squared(p.at, p.dest) < 0.03 { p.path = []; if let l = p.look { turn(l - p.at) }; return }
        if p.path.isEmpty || simd_distance_squared(p.path[p.path.count - 1], p.dest) > 0.01 {
            p.path = site.way(from: p.at, to: p.dest, north, west, dear: p.side == 0 && phase == .approach && !alarmed ? dear : nil, door: p.side == 0 ? 9 : 3, over: p.side != 1 ? 8 : nil)
            if p.path.isEmpty { p.dest = p.at; return }
        }
        var to = p.path[0] - p.at, far = simd_length(to)
        while far < 0.15, p.path.count > 1 { p.path.removeFirst(); to = p.path[0] - p.at; far = simd_length(to) }
        let go = min(p.gait * (p.pinned > 0.8 ? 0.45 : 1) * (p.load >= 0 ? 0.55 : 1) * dt, far), next = p.at + to / max(far, 1e-4) * go
        let c0 = site.cell(p.at), c1 = site.cell(next)
        if c0 != c1 {
            // Cell by cell, should he cut a corner: first across, then up or down.
            func edge(_ a: Int, _ b: Int) -> UInt8 { a == b ? Site.Edge.open : abs(a - b) != 1 ? north[max(a, b)] : west[max(a, b)] }
            var mid = c0 / site.w * site.w + c1 % site.w
            // Or first up or down and then across, where a wall ends just there: the way that was found for him may have gone round its end either way.
            if edge(c0, mid) == Site.Edge.wall || edge(mid, c1) == Site.Edge.wall { mid = c1 / site.w * site.w + c0 % site.w }
            for (a, b) in [(c0, mid), (mid, c1)] where a != b {
                let north_ = abs(a - b) != 1, c = max(a, b), e = north_ ? north[c] : west[c]
                if e == Site.Edge.open { continue }
                if e == Site.Edge.door {
                    open(site, cell: c, north: north_)
                    traces.append(Trace(at: SIMD2(Float(c % site.w), Float(c / site.w)) + (north_ ? SIMD2(0.5, 0) : SIMD2(0, 0.5)), born: n, kind: 0))
                    noise(site, .thud, at: p.at, reach: p.side == 0 ? 4 : 0, loud: false, power: 0.15)
                } else if p.side != 1, e >= Site.Edge.fence || e == Site.Edge.window {
                    if p.work == 0 { p.work = n + (e == Site.Edge.fence ? 80 : e == Site.Edge.low ? 28 : 70) }
                    if n < p.work { return }
                    p.work = 0
                    if e == Site.Edge.fence || e == Site.Edge.window { open(site, cell: c, north: north_) }
                    p.path = []
                    (p.step, p.at) = (.zero, SIMD2(Float(c1 % site.w) + 0.5, Float(c1 / site.w) + 0.5))
                    return
                } else {
                    // A wall. A man who stands on the very line of one is told the way is free when it is not: he steps back to the middle of his own cell, and the
                    // way is looked for again from there.
                    let middle = SIMD2(Float(c0 % site.w) + 0.5, Float(c0 / site.w) + 0.5), back = middle - p.at, off = simd_length(back)
                    if off > 0.05 { p.at += back / off * min(p.gait * dt, off) }
                    p.path = []
                    return
                }
            }
        }
        (p.step, p.at, p.stride) = (next - p.at, next, p.stride + go)
        turn(to)
    }

    /// One tick, or `step` of them at once for a leader who thinks ahead: coarser, but by the same rules.
    package mutating func tick(_ site: Site, step: Int = 1) {
        n += step
        let dt = Float(step) / 30
        din = Din()
        if shots.first.map({ $0.born < n - 45 }) ?? false { shots.removeAll { $0.born < n - 30 } }
        if n % 30 < step { bangs.removeAll { $0.born < n - 150 }; traces.removeAll { $0.born < n - 900 }; says.removeAll { $0.comes < n - 150 } }
        for i in people.indices where people[i].side == 1 { if n >= people[i].spotted { people[i].known = true }; garrison(site, i, dt) }
        // The briefing, before anybody moves: each element is told its part, one after another.
        if phase == .council, n >= Mission.sets - 210, n - step < Mission.sets - 210, !schemes.isEmpty, !dreamt {
            let s = schemes[chosen]
            for (k, e) in s.entries.enumerated() { say("\(Element.names[k]): \(e.name).", from: site.rims[0], to: e.stack, rank: 0, takes: 60, after: 32 * k) }
            say(s.cut && site.mains != nil ? "CUT THE POWER. BREACH ON MY MARK." : "BREACH ON MY MARK.", from: site.rims[0], to: prize, rank: 0, takes: 60, after: 32 * s.entries.count + 15)
        }
        if phase == .council, n >= Mission.sets { adopt(site, schemes.isEmpty ? Gambit.plain(site, self) : schemes[chosen]); phase = .approach }
        if phase == .survey, n >= Mission.survey { phase = .council }
        if phase >= .approach {
            command(site)
            for e in elements.indices { direct(site, e) }
            shepherd(site)
            sense(site, step)
            fire(site)
        } else if step > 1 || n % 3 == 0 { for i in people.indices where people[i].side == 1 && people[i].notice > 0 { people[i].notice = 0 } }
        for i in people.indices { move(site, i, dt) }
        // Whoever is carried or led keeps close behind.
        // Whoever acts is bright, and whoever waits is not: how much so goes up and down in a quarter of a second, and nothing else comes of it.
        if !dreamt {
            for i in people.indices {
                let p = people[i], acts = p.side == 1 ? p.foe >= 0 || p.notice > 0.15 || n - p.fired < 30 : p.side == 2 ? p.mode == .led : simd_length_squared(p.step) > 1e-5 || n - p.fired < 30 || p.work > 0
                people[i].glow += ((acts ? 1 : 0) - p.glow) * min(Float(step) / 30 * 5, 1)
            }
        }
        for i in people.indices where people[i].load >= 0 { let j = people[i].load; people[j].at = people[i].at - people[i].face * 0.7; people[j].face = people[i].face }
        fly(site, dt)
        umpire(site)
        if !dreamt { narrate(site, step) }
    }

    /// A digest of everybody: two raids that agree in it are the same raid.
    package var likeness: UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ x: UInt32) { h = (h ^ UInt64(x)) &* 0x100_0000_01B3 }
        // A nought is a nought whichever sign it has: nothing a raid does can tell them apart, and one put away comes back without it.
        func mix(_ x: Float) { mix((x + 0).bitPattern) }
        var d = dice
        mix(UInt32(n)); mix(UInt32(phase.rawValue)); mix(UInt32(truncatingIfNeeded: d.bits()))
        for p in people { mix(p.at.x); mix(p.at.y); mix(p.face.x); mix(p.face.y); mix(p.health); mix(UInt32(p.mode.rawValue)); mix(UInt32(truncatingIfNeeded: p.foe)); mix(p.notice) }
        for d in doors { mix(UInt32(d)) }
        for v in craft { mix(v.at.x); mix(v.at.y) }
        return h
    }
}
