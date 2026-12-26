import Foundation
import simd

/// A siege, as the two who command in it run it: the days of digging and battering, of which only some hours are seen, and the storm. Side 0 sits before the place,
/// side 1 holds it. The place itself is the field's (Stronghold); here is what is done about it.
package struct Siege: Codable {
    /// What a unit is for. Wall: a stretch of wall to man. Reserve: a post within, and wherever they come over. Work: to build, and to carry. Keep: the last of it. Sally: out by the back gate, at the engines. Shot:
    /// to keep the walls' heads down. Storm: in, by whatever way is made. Ladder, ram, belfry: to make one. Crew: an engine's. Horse: to ride down whoever sallies.
    enum Role: Int, Codable { case wall, reserve, keep, sally, shot, storm, ladder, ram, belfry, crew, horse, work }
    /// `site`: the stretch it is for, or its engine. `step`: how far along it is in what it does. `mark`: the work it has raised, or the piece it makes for.
    /// Of those within (Siege+Garrison.swift): `to`: the middle of where it is to stand; `face`: the way it is to look there; `since`: from when on.
    struct Task: Codable { var role: Role, site = 0, step = 0, mark = -1, since: Float = 0, to: SIMD2<Float>? = nil, face: SIMD2<Float>? = nil }
    /// Something that throws: where it stands, what it is, its crew's unit, the piece of wall it batters, and when it last loosed and next will.
    package struct Engine: Codable {
        package var craft: Craft, at: SIMD2<Float>, head: SIMD2<Float>, crew: Int, aim = -1, loosed: Float = -100, next: Float = 0, shots = 0, lands: Float = -1
        /// Seconds between shots, how wide its shot bursts, and how many shells of a field gun it is worth to a wall.
        var every: Float, burst: Float, weight: Float
        /// When those who came out for it set it alight.
        package var burnt: Float?
    }
    /// How he means to get in: through a breach his engines make, over a mine sprung under a tower, by ladders everywhere at once, or through the gate behind a ram.
    package enum Way: Int, Codable, CaseIterable { case breach, mine, escalade, ram }
    /// The besieger's plan: where, how, a show to make elsewhere first, and where to try again if he is thrown back.
    package struct Storm: Codable, Equatable { package var site: Int, way: Way, show: Int? = nil, again: Int? = nil }
    /// The besieged's: behind which stretch the reserve waits, whether and when to sally (1 by night, 2 into the storm), and how much of the outer wall's men
    /// must be left for him to stay on it.
    package struct Stand: Codable, Equatable { package var behind: Int, sally: Int, yield: Float }
    /// One try at getting in, which one division makes: how, from when, and with how many men; and how it ended, and when. Lodged: they are in to stay, and the others
    /// follow them. Broken: too many of them are gone. Shut: there is no way in, or nobody has come through it.
    package struct Try: Codable {
        package enum End: Int, Codable { case lodged, broken, shut }
        package var storm: Storm, from: Float, men: Float, over: Float? = nil, end: End? = nil, left: Float = 0
    }
    /// What he makes of being thrown back: another try, or none; and why.
    struct Verdict: Codable { let storm: Storm?, why: Why }
    enum Why: Int, Codable { case few, drawn, open, noWay, noMen, odds, late }

    /// Which swing a ram's beam is in at a second of the onlooker's: a tree that hangs in chains and is hauled back by a hundred men strikes every five. It is as far forward as it goes, and
    /// at the gate, a quarter through each (CRAFT_STRIDES).
    package static func swing(_ seconds: Float) -> Float { seconds * 0.2 }
    /// Seconds of battle in a day, and days before the storm.
    package static let day: Float = 36, days: Float = 3
    package static let dawn = day * days
    /// A piece of digging: the work, and from when to when men are at it.
    struct Dig: Codable { var work: Int, from: Float, to: Float }

    var tasks: [Task] = []
    package var engines: [Engine] = [], storm = Storm(site: 0, way: .breach), stand = Stand(behind: 0, sally: 0, yield: 0.4)
    var digs: [Dig] = []
    /// The ladders and bridges thrown, each with the piece of wall it lies on. Whether the besieged have given up the outer wall, and since when the back gate is open.
    package var ladders: [SIMD2<Int>] = [], yielded: Float?, out: Float?
    /// When each of those ladders was thrown down, or its belfry burnt; below 0 while it stands.
    package var dropped: [Float] = []
    /// What they brought to the walls and was burnt there.
    package struct Wreck: Codable { package var craft: Craft, at: SIMD2<Float>, head: SIMD2<Float>, since: Float }
    package var wrecks: [Wreck] = []
    /// The pieces of wall that are down, as they fell.
    var down: [Int] = []
    /// Where a piece of wall came down, or a mine went up, and in which tick: for whoever looks on, and listens.
    /// `quiet`: it is part of something greater, a mine, that is seen and heard for it.
    package struct Fall: Codable { package var at: SIMD2<Float>, way: SIMD2<Float>, half: Float, tick: Int, mine: Bool, quiet: Bool }
    package var falls: [Fall] = []
    /// How many of those who keep the outer wall were left when the first storm came.
    var keepers: Float = 0
    /// When the first storm began, and all of them; and, once he has been thrown back, when he is heard, and what he will say if his council is done.
    package var began: Float?, storms: [Try] = []
    var due: Float?, verdict: Verdict?
    /// Since when he is going: he has said that he gives it up, and his men are on their way.
    package var leaving: Float?
    /// How long they are seen to go before the place is its garrison's.
    static let going: Float = 10
    /// Whether they are in, whether he has been thrown back and nobody is on his way yet, and which of his divisions has its turn.
    package var lodged: Bool { storms.last?.end == .lodged }
    var thrown: Bool { storms.last?.over != nil && !lodged }
    var turn: Int { min(max(storms.count - 1, 0), 2) }
    /// The mine: the work that shows it, and the tower it is under.
    var gallery: Int?, sprung = false
    /// What a mine has undermined, and the tick each piece of it goes in.
    var doomed: [SIMD2<Int>] = []
    /// How much of a division must be left for it to go on, and of those who were fresh when the wall was won for them to go on against the keep.
    var bears: Float = 0.61
    static let spent: Float = 0.5
    /// How hard the towers hit whoever comes up between them: 1 is two shots a second into each ladder's foot from either hand, each as often as not.
    package var walls: Float = 1
    /// The barricade the besieged have thrown up behind where he batters.
    var barred: Int?

    /// Whether nothing happens at a time that anybody would miss: the days before the storm, but for the first hours of either, a sally, and a wall as it comes down; and between one
    /// storm and the next, once those who were thrown back are out of it.
    func idle(_ t: Float) -> Bool {
        if out != nil { return false }
        guard let last = storms.last, began != nil else {
            let falls = falls.last.map { t - Float($0.tick) / 30 < 1.6 } ?? false, sally = stand.sally == 1 && (27.5..<36).contains(t)
            return !(t < 3.6 || (Siege.day * 1.6..<Siege.day * 1.6 + 3.2).contains(t) || t > Siege.dawn - 3.5 || falls || sally)
        }
        if thrown { return t > last.over! + 3 }
        return storms.count > 1 && !lodged && t < last.from - 1.2
    }
    /// How high the sun stands: a day of digging in and the night of the sally, a day of battering and the night before the storm, then the day of the storm, which ends with it.
    package func sun(_ t: Float) -> Float {
        if t >= Siege.dawn - 2 { let x = (t - Siege.dawn + 2) / (Siege.last + 2); return 0.06 + 0.94 * sin(.pi * min(x, 1)) - (x > 1 ? (x - 1) * 4 : 0) }
        // From when to when it is day.
        for (from, to) in [(Float(0), Float(26)), (50, Siege.dusk)] where t < to { return t >= from ? 0.06 + 0.94 * sin(.pi * (t - from) / (to - from)) : -0.5 * sin(.pi * (t - 26) / 24) }
        return -0.5 * sin(.pi * (t - Siege.dusk) / (Siege.dawn - 2 - Siege.dusk))
    }
    /// Seconds from the dawn of the storm to nightfall, when whoever still holds the keep has held it.
    package static let last: Float = 92
    /// When the last night falls.
    static let dusk: Float = 77
    /// And how long after that a siege goes on at the most: whoever is in by nightfall sees it through.
    package static let through: Float = 18
}

extension Siege {
    /// The engines of an age, and the men each takes.
    private static func park(_ era: Era) -> [(Craft, Int, Float, Float, Float)] {
        switch era {
        case .bronze: return []
        case .antiquity: return [(.onager, 6, 7, 3.5, 9), (.ballista, 4, 4, 2, 0.5)]
        case .medieval: return [(.trebuchet, 5, 9, 5, 12), (.bombard, 2, 13, 4, 16), (.ballista, 2, 4, 2, 0.5)]
        default: return [(.bombard, 8, 7, 4, 8), (.mortar, 4, 9, 6, 2)]
        }
    }

    /// How many hold a place for each of those who come for it. A wall is worth more in one age than in another, and more where there is less to bring it down with: these are so
    /// that the place is taken about as often as it is held (`sieges` in the workbench counts it, at the table and with the soldiers).
    /// `walls`: how hard the walls hit back (Siege.walls): oil and stones do little to a legion under its shields, and much to spearmen without armour.
    /// `bears`: how much of a division must be left for it to go on (Siege.bears): knights are not spent as freely as others.
    private static func odds(_ era: Era) -> (within: Float, walls: Float, bears: Float) {
        switch era { case .bronze: (0.31, 1, 0.59); case .antiquity: (0.385, 2.8, 0.57); case .medieval: (0.41, 2.6, 0.6); default: (0.325, 1.25, 0.585) }
    }
    /// Both armies, unit by unit, each with what it is for: fifteen to thirty thousand without, three to eight within, by the seed. `men`: what a side would
    /// bring to a battle in the field, by which a trial can make it a small one.
    static func muster(_ hold: Stronghold, _ era: Era, seed: UInt32, men: Int) -> (Siege, [([Unit], [(units: Range<Int>, horse: Bool, phantom: Bool)])]) {
        var d = Dice(seed, 73), siege = Siege(), out: [([Unit], [(units: Range<Int>, horse: Bool, phantom: Bool)])] = []
        let scale = min(Float(men) / 50000, 1), without = d.uniform(15000, 30000) * scale, within = without * odds(era).within * d.uniform(0.88, 1.12)
        var units: [Unit] = [], parts: [(units: Range<Int>, horse: Bool, phantom: Bool)] = [], corps = 0, first = 0
        func raise(_ arm: Arm, _ n: Int, _ men: Float, _ role: Role, side: Int, site: (Int) -> Int = { _ in 0 }) {
            for k in 0..<max(n, 0) {
                // Whatever of its age mostly fills that arm: its spears, its bows, its horse or chariots.
                let troop = era.troop(arm) ?? (arm == .rifles ? era.troops.first { $0.drill.range > 0 } : nil) ?? era.troop(.foot) ?? era.troops[0]
                units.append(Unit(side: side, corps: corps, troop: troop, men: max(Int(men), 8), first: 0, at: .zero, face: SIMD2(1, 0), shape: .line))
                siege.tasks.append(Task(role: role, site: site(k)))
            }
        }
        func close(horse: Bool = false) { parts.append((first..<units.count, horse, false)); first = units.count; corps += 1 }
        // Without: three divisions to storm with, the shot, the horse, and the parties that make a way.
        // The first is the strongest: he means to need no other.
        for (division, part) in [Float(0.27), 0.19, 0.14].enumerated() { raise(.foot, max(Int(without * part / 500), 1), 500, .storm, side: 0) { _ in division }; close() }
        raise(.rifles, max(Int(without * 0.2 / 240), 2), 240, .shot, side: 0); close()
        // A siege has little for horse to do, and less for chariots, of which each is many men.
        raise(.horse, 2, era == .bronze ? 12 : 110, .horse, side: 0); close(horse: true)
        raise(.foot, max(Int(without * 0.03 / 70), 6), 70, .ladder, side: 0)
        if era != .powder { raise(.foot, 1, 130, .ram, side: 0) }
        if era == .antiquity || era == .medieval { raise(.foot, 2, 200, .belfry, side: 0) }
        for (craft, n, every, burst, weight) in park(era) {
            for _ in 0..<n {
                siege.engines.append(Engine(craft: craft, at: .zero, head: SIMD2(1, 0), crew: units.count, every: every, burst: burst, weight: weight))
                raise(.foot, 1, 24, .crew, side: 0) { _ in siege.engines.count - 1 }
            }
        }
        close()
        out.append((units, parts))
        (units, parts, corps, first) = ([], [], 0, 0)
        // Within: a company to each stretch of wall, one to each yard and one more, those who build and carry, the keep's own, and a few horse to sally with.
        let walls = hold.stretches.count
        // Half as many where there is a gate, for they stand to one side of it.
        for (k, s) in hold.stretches.enumerated() { raise(.rifles, 1, min(max(within * 0.3 / Float(walls), 30), 170) * (s.gate == nil ? 1 : 0.5), .wall, side: 1) { _ in k } }
        close()
        let posts = min(hold.yards.count, 9), companies = posts + (hold.yards.contains { $0.rear != nil } ? 1 : 0)
        raise(.foot, companies, min(within * min(0.5 / Float(companies), 0.07), 480), .reserve, side: 1) { $0 < posts ? $0 : -1 }
        raise(.foot, 4, max(within * 0.004, 24), .work, side: 1) { $0 }; close()
        // No unit has more than 1023 men, for a rank has ten bits, nor more than 255 chariots, for a body has eight (Ranks.metal, Rigs.metal): beyond them the GPU's threads
        // would say who stands where.
        raise(.foot, 1, min(within * 0.055, 480), .keep, side: 1); raise(.rifles, hold.inner.count, min(within * 0.06 / Float(hold.inner.count), 60), .keep, side: 1) { $0 + 1 }; close()
        raise(era == .bronze ? .foot : .horse, 1, era == .bronze ? 120 : 100, .sally, side: 1); close(horse: true)
        out.append((units, parts))
        (siege.walls, siege.bears) = (odds(era).walls, odds(era).bears)
        return (siege, out)
    }
}

extension Command {
    var hold: Stronghold { field.stronghold! }
    func turned(_ way: SIMD2<Float>, _ a: Float) -> SIMD2<Float> { SIMD2(way.x * cos(a) - way.y * sin(a), way.x * sin(a) + way.y * cos(a)) }
    /// A place before the walls: so far from the middle of the place, so far round from where its besieger lies.
    func before(_ far: Float, _ round: Float) -> SIMD2<Float> { simd_clamp(hold.at + turned(hold.out, round) * far, SIMD2(12, 12), SIMD2<Float>(field.size) - 12) }
    /// How far round a place lies.
    func round(_ p: SIMD2<Float>) -> Float { let o = p - hold.at; return atan2(simd_dot(o, SIMD2(-hold.out.y, hold.out.x)), simd_dot(o, hold.out)) }
    func firmly(_ p: SIMD2<Float>) -> Bool { p.x > 10 && p.y > 10 && p.x < Float(field.size.x) - 10 && p.y < Float(field.size.y) - 10 && field.going[field.index(p)] > 0 }
    /// Puts a unit where it is to begin.
    private func put(_ i: Int, _ p: SIMD2<Float>, _ face: SIMD2<Float>, _ shape: Shape = .line) {
        (units[i].shape, units[i].face, units[i].look, units[i].front, units[i].facing) = (shape, face, face, face, face)
        units[i].at = p + face * units[i].extent.x / 2
        (units[i].station, units[i].post, units[i].way, units[i].report.at) = (units[i].at, units[i].at, [], p)
    }
    private func station(_ i: Int, _ p: SIMD2<Float>, _ out: SIMD2<Float>, _ siege: inout Siege) {
        put(i, p, out, .block)
        (siege.tasks[i].to, siege.tasks[i].face, siege.tasks[i].since) = (p, out, -1000)
    }
    /// Where a wall's own men stand on it: the front rank on its walk. Not in its gate, where the others go out, nor in a tower, where nobody can stand and none of them would find his place: beside it.
    private func walk(_ s: Stronghold.Stretch) -> SIMD2<Float> {
        let p = s.mid - s.out * 2.8
        if let g = s.gate { return (works[g].a + works[g].b) / 2 - s.out * 2.8 + SIMD2(-s.out.y, s.out.x) * min(38, s.long / 2 - 14) }
        return works.contains { $0.kind == .tower && simd_distance($0.a, p) < $0.half + 3 } ? p + SIMD2(-s.out.y, s.out.x) * 30 : p
    }
    /// The piece in the middle of a stretch, and the place before it.
    func middle(_ s: Stronghold.Stretch) -> Int { s.gate ?? s.works.lowerBound + s.works.count / 2 }
    func foot(_ piece: Int, _ far: Float) -> SIMD2<Float> {
        let w = works[piece], way = simd_normalize(w.b - w.a + SIMD2(1e-4, 0))
        return (w.a + w.b) / 2 + SIMD2(-way.y, way.x) * far
    }
    /// The stretches he can come at, the nearest to him first.
    private var sites: [Int] { hold.stretches.indices.filter { simd_dot(hold.stretches[$0].out, hold.out) > 0.3 }.sorted { simd_dot(hold.stretches[$0].out, hold.out) > simd_dot(hold.stretches[$1].out, hold.out) } }

    /// Both sides take their places, and the besieger marks out what he will dig: his lines out of bowshot, a parallel, the saps, a second parallel under the
    /// walls, pits for his engines, and whatever is to carry him over the ditch.
    func invest() {
        guard var siege = besieging else { return }
        let far = hold.reach + 235
        // Within.
        for i in units.indices where units[i].side == 1 {
            let t = siege.tasks[i]
            switch t.role {
            case .wall: let s = hold.stretches[t.site]; put(i, walk(s) - s.out * units[i].extent.x / 2, s.out)
            case .keep:
                if t.site == 0 { put(i, hold.keep, hold.square.out, .block) } else { let s = hold.inner[t.site - 1]; put(i, walk(s) - s.out * units[i].extent.x / 2, s.out) }
            case .sally: put(i, foot(hold.stretches.filter { $0.gate != nil }.max { simd_dot($0.out, hold.out) < simd_dot($1.out, hold.out) }!.gate!, -40), hold.out, .block)
            case .work: let p = stack(t.site); station(i, p, hold.square.out, &siege)
            default: if t.site >= 0 { station(i, hold.yards[t.site].at, hold.yards[t.site].out, &siege) } else { let y = second(behind: siege.stand.behind); station(i, y.at, y.out, &siege) }
            }
        }
        // Without: in camp behind the lines, the divisions side by side, the shot before them, the parties behind.
        var row = [Int](repeating: 0, count: 6)
        for i in units.indices where units[i].side == 0 {
            let t = siege.tasks[i], line = t.role == .shot ? 0 : t.role == .storm ? 1 + t.site % 3 / 2 : t.role == .horse ? 3 : t.role == .crew ? 5 : 4
            let wide: Float = t.role == .shot ? 100 : t.role == .storm ? 74 : t.role == .horse ? 90 : 44, n = row[line]
            row[line] += 1
            guard t.role != .crew else { continue }
            let x = Float((n + 1) / 2) * wide * (n % 2 == 0 ? 1 : -1)
            // Round the place, as the lines run.
            let radius = far + 30 + Float(line) * 38
            var p = before(radius, x / radius)
            if !firmly(p) { p = field.ways.stand[field.ways.footing(p)] }
            put(i, p, -turned(hold.out, x / radius), t.role == .shot ? .line : .block)
        }
        // The lines: a bank of earth all along, as far as the field and the ground let it run.
        func dig(_ kind: Work.Kind, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ width: Float, _ from: Float, _ to: Float) {
            guard firmly(a), firmly(b), firmly((a + b) / 2) else { return }
            siege.digs.append(Siege.Dig(work: raise(Work(kind, from: a, to: b, width: width, side: 0, stands: 0)), from: from * Siege.day, to: to * Siege.day))
        }
        let step = 30 / far
        for k in stride(from: Float(-1.15), to: 1.15, by: step) { dig(.parapet, before(far, k), before(far, k + step), 3, 0.02 + 0.15 * abs(k), 0.15 + 0.25 * abs(k)) }
        besieging = siege
    }
    /// How far from the middle of the place the wall is that he goes for: a city's corners lie further out than its sides, and the trenches with them.
    func front(_ site: Int) -> Float { min(max(simd_distance(hold.stretches[site].mid, hold.at), hold.reach), hold.reach + 45) }
    /// Stands the engines in their pits, turned to what they batter.
    func emplace() {
        guard var siege = besieging else { return }
        // And those within, the company that is to be at hand where he is thought to come.
        for i in units.indices where siege.tasks[i].role == .reserve && siege.tasks[i].site < 0 { let y = second(behind: siege.stand.behind); station(i, y.at, y.out, &siege) }
        let reach = hold.reach, s = hold.stretches[siege.storm.site], about = round(s.mid), n = siege.engines.count
        // Side by side, each on ground of its own: where one cannot stand, it goes to the end of the row.
        var spots = (0..<(3 * n)).map { about + Float($0 % 2 == 0 ? -$0 : $0 + 1) / 2 * 0.085 }
        for e in siege.engines.indices {
            let light = siege.engines[e].craft == .ballista || siege.engines[e].craft == .mortar, far = (reach + front(siege.storm.site)) / 2 + (light ? 118 : 196) + Float(e % 2) * 16
            func clear(_ a: Float) -> Bool { let p = before(far, a); return firmly(p) && !siege.engines[..<e].contains { simd_distance($0.at, p) < 27 } }
            let k = spots.indices.first { clear(spots[$0]) } ?? 0
            var p = before(far, spots.remove(at: k))
            if !firmly(p) { p = field.ways.stand[field.ways.footing(p)] }
            (siege.engines[e].at, siege.engines[e].head) = (p, simd_normalize(s.mid - p))
            put(siege.engines[e].crew, p - siege.engines[e].head * 7, siege.engines[e].head, .block)
        }
        besieging = siege
    }

    /// Where a party with a ladder, a belfry or the ram waits until it is wanted: beside the row of engines, one behind the other to either end of it.
    func berth(_ k: Int) -> SIMD2<Float> {
        let siege = besieging!, first = siege.storms.first?.storm.site ?? siege.storm.site, all = siege.engines.map { round($0.at) }, ends = (all.min() ?? round(hold.stretches[first].mid), all.max() ?? round(hold.stretches[first].mid))
        var left = k
        for n in 0..<40 {
            let far = 0.12 + 0.07 * Float(n / 2), p = before(front(first) + 205, n % 2 == 0 ? ends.1 + far : ends.0 - far)
            guard firmly(p), !siege.engines.contains(where: { simd_distance($0.at, p) < 30 }) else { continue }
            if left == 0 { return p }
            left -= 1
        }
        return before(front(first) + 205, ends.1)
    }
    /// What the plan asks to be dug, once there is one: the first parallel, saps towards the place where he means to get in, the second parallel before it, pits
    /// for the engines, a mine under the corner, and fascines over the ditch.
    func entrench() {
        guard var siege = besieging else { return }
        let plan = siege.storm, s = hold.stretches[plan.site], about = round(s.mid)
        func dig(_ kind: Work.Kind, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ width: Float, _ from: Float, _ to: Float) {
            guard firmly(a), firmly(b), firmly((a + b) / 2) else { return }
            siege.digs.append(Siege.Dig(work: raise(Work(kind, from: a, to: b, width: width, side: 0, stands: 0)), from: from * Siege.day, to: to * Siege.day))
        }
        let first = front(plan.site) + 150, second = front(plan.site) + 64
        for k in stride(from: Float(-0.52), to: 0.52, by: 28 / first) { dig(.trench, before(first, about + k), before(first, about + k + 28 / first), 5, 1.02 + 0.3 * abs(k), 1.3 + 0.4 * abs(k)) }
        // Two saps, each in zigzags so that nobody on the wall can shoot along it.
        for e in [Float(-1), 1] {
            var p = before(first, about + e * 0.09), far = first, zig: Float = 1, n: Float = 0
            while far > second + 4 {
                far = max(far - 17, second)
                let q = before(far, about + e * 0.09 + zig * 0.07)
                dig(.trench, p, q, 4, 1.35 + n * 0.12, 1.5 + n * 0.12)
                (p, zig, n) = (q, -zig, n + 1)
            }
        }
        for k in stride(from: Float(-0.34), to: 0.34, by: 24 / second) { dig(.trench, before(second, about + k), before(second, about + k + 24 / second), 5, 2.0 + 0.6 * abs(k), 2.3 + 0.7 * abs(k)) }
        for e in siege.engines where e.craft != .ballista { let p = e.at - e.head * 3, across = SIMD2(-e.head.y, e.head.x) * 5; dig(.pit, p - across, p + across, 9, 0.1, 0.4) }
        if plan.way == .mine {
            // The gallery goes from the second parallel to under the corner tower, or the middle of the wall, and nobody on the wall sees it.
            let to = (hold.towers[plan.site] ?? hold.towers[(plan.site + 1) % hold.towers.count]).map { works[$0].a } ?? foot(middle(s), 0), from = before(second, round(to))
            siege.gallery = raise(Work(.trench, from: from, to: to + simd_normalize(from - to) * 9, width: 1.6, side: 0, stands: 0))
            siege.digs.append(Siege.Dig(work: siege.gallery!, from: 1.4 * Siege.day, to: 2.9 * Siege.day))
        }
        // Each party that brings a ladder or a belfry has its piece of wall: where the show is made, beside the breach, or all round. Over a moat they keep to
        // the stretch the plan names, where fascines are laid for them in the last night.
        let n = hold.stretches.count, flanks = plan.way == .escalade ? [plan.site, (plan.site + 1) % n, (plan.site + n - 1) % n].filter { $0 == plan.site || sites.contains($0) && hold.stretches[$0].gate == nil } : [(plan.site + 1) % n, (plan.site + n - 1) % n]
        // The widest of them lies before where the wall is to come down.
        let corner = hold.towers[plan.site] != nil ? plan.site : (plan.site + 1) % n
        let gap = plan.way == .mine && (hold.towers[plan.site] ?? hold.towers[(plan.site + 1) % n]) != nil ? hold.stretches[corner].works.lowerBound : middle(s)
        var k = 0, towers = 0, over: [SIMD2<Int>] = hold.moat ? [SIMD2(gap, 30)] : []
        for i in siege.tasks.indices where siege.tasks[i].role == .ladder || siege.tasks[i].role == .belfry {
            let belfry = siege.tasks[i].role == .belfry, showy = plan.show != nil && !belfry && k < 3, one = showy || belfry || hold.moat
            let stretch = hold.stretches[showy ? plan.show! : one ? plan.site : flanks[k % flanks.count]], pieces = stretch.works.filter { works[$0].kind == .wall }
            let clear = showy || plan.way == .escalade ? 0 : 2, step = belfry ? clear + 1 : one ? k / 2 + clear : k / flanks.count / 2 + 1, turn = (belfry ? towers : k) % 2 == 0 ? 1 : -1
            siege.tasks[i].mark = pieces[min(max(pieces.count / 2 + step * turn, 0), pieces.count - 1)]
            siege.tasks[i].site = showy ? 1 : 0
            if hold.moat { over.append(SIMD2(siege.tasks[i].mark, belfry ? 22 : 12)) }
            if belfry { towers += 1 } else { k += 1 }
        }
        // And in the last night a trench before where he would try again.
        if let again = plan.again {
            let there = round(hold.stretches[again].mid)
            for k in stride(from: Float(-0.24), to: 0.24, by: 24 / second) where abs(there + k - about) > 0.34 { dig(.trench, before(second, there + k), before(second, there + k + 24 / second), 5, 2.4 + 0.5 * abs(k), 2.7 + 0.5 * abs(k)) }
        }
        // One is done after another, as each changes the ways.
        var laid: Float = 0
        for o in over where !siege.digs.contains(where: { works[$0.work].kind == .bridge && simd_distance(works[$0.work].a, foot(o.x, 31)) < 1 }) {
            siege.digs.append(Siege.Dig(work: raise(Work(.bridge, from: foot(o.x, 31), to: foot(o.x, 10), width: Float(o.y), side: 0, stands: 0)), from: 2.2 * Siege.day, to: (2.5 + 0.012 * laid) * Siege.day))
            laid += 1
        }
        besieging = siege
    }
}

extension Siege {
    /// What a unit pushes or carries before it has brought it to the wall.
    package func craft(of unit: Int) -> Craft? {
        guard tasks.indices.contains(unit) else { return nil }
        switch tasks[unit].role {
        case .ram: return tasks[unit].step < 9 ? .ram : nil
        case .belfry: return tasks[unit].step < 2 ? .siegeTower : nil
        case .ladder: return tasks[unit].step < 2 ? .ladder : nil
        default: return nil
        }
    }
}
