import Dispatch
import simd

/// Trench warfare: two lines with a waste between them, and one attack after another across it. Between attacks the lines are quiet. Then shells fall on one sector of one
/// side's trench, and nowhere else; they lift, and the men who are to take it climb out of theirs all at once and go over in waves; what they take they keep. Somebody always
/// attacks: what a council decides is where, and how.
package struct Campaign: Codable {
    /// What prepares an assault: a short bombardment, or a long one that cuts the wire and tells the enemy where; gas on the wind; tanks, and hardly a shell; nothing at all, by
    /// night. And the attempt to get a lost trench back before the enemy is at home in it.
    package enum How: Int, Codable, CaseIterable { case short, long, gas, tanks, raid, counter, wall, side, door, roof, window, fell }
    /// How a garrison means to meet it: at its windows, in ambush within, or by slipping away while it can.
    package enum Stand: Int, Codable, CaseIterable { case windows, ambush, away }
    package struct Plan: Codable, Hashable { package var side: Int, sector: Int, how: How
        /// Of a building: how many teams go round it, and whether there is smoke in the street.
        package var ring = 0, smoke = false
        /// And what the other side makes of it.
        package var stand = Stand.windows
    }
    package struct Attack: Codable {
        package var plan: Plan
        /// When the shells begin, when they lift, and when it was over.
        package var opens: Float, lifts: Float, over: Float?
        /// Its waves, one behind the other, and what drives before them.
        package var waves: [[Int]], tanks: [Int]
        /// Men in them at first.
        var men: Float
        package var taken = false
        /// Of a building: whose each room is, when the last changed hands, and when the ring round it was closed.
        package var rooms: [Int] = [], moved: Float = 0, closed: Float?
        /// Seconds of the onlooker's that it has been put off: for its word to be read, or for its tanks.
        var put: Float = 0
        /// The room to get into, if that is only found out on the spot.
        var door: Int?
    }
    package enum Role: Int, Codable { case front, support, gun, reserve, storm, spent }
    package struct Task: Codable {
        package var role: Role, sector: Int
        /// Whose trenches it stands in, and which of them; how far along the front from the middle of its sector, and how far behind the trench.
        var of: Int, line: Int, x: Float, back: Float
        /// Of whoever has to do with the taking of a building: what.
        var part: Part?
    }
    package internal(set) var attack: Attack?
    package internal(set) var tasks: [Task] = []
    /// Of each side's trenches, from the foremost back, whose each part is.
    package internal(set) var held: [[[Int]]]
    /// Attacks so far, how many there will be across the open, and what has been tried.
    package internal(set) var count = 0, most: Int, tried: [Plan] = []
    /// Which buildings each side has been thrown out of again.
    var repelled: [[Int]] = [[], []]
    /// What the next is to be, once it is known, and when that is.
    var next: Plan?, due: Float = .infinity

    package static let sectors = 3, parts = 24
    /// How much of the length of the front is fought for: what lies at either end of it runs out of the picture.
    package static let inset: Float = 0.86
    /// The middle of a sector, down the field.
    package static func middle(_ sector: Int, _ field: Field) -> Float { (0.5 + ((Float(sector) + 0.5) / Float(sectors) - 0.5) * inset) * Float(field.size.y) }
    /// Which part of the front a place lies in.
    package static func part(_ y: Float, _ field: Field) -> Int { min(max(Int(((y / Float(field.size.y) - 0.5) / inset + 0.5) * Float(parts)), 0), parts - 1) }
    /// The hours of an attack are laid down in seconds of so much of battle, in trenches and in a city; and so many ticks a second does whoever looks on see of trenches, where a wave
    /// goes over at a run.
    package static let second: Float = 16.0 / 30
    static let life: Float = 8, pace: Float = 4
    /// How fast a wave goes, in units a second of battle, on good ground.
    static let stride: Float = 66
    /// Between waves; and the seconds of his that the lines are quiet.
    static let apart: Float = 44, quiet: Float = 6
    static func shelled(_ h: How) -> Float { switch h { case .short: 7; case .long: 12; case .gas: 9; case .tanks: 4; case .raid: 0; case .counter: 4; default: 0 } }
}

/// A council that sits while the battle goes on; its verdict is heard at a set moment.
final class Moot<Plan>: @unchecked Sendable {
    private let made = DispatchGroup()
    private var found: Plan?
    init(_ sit: @escaping () -> Plan) { nonisolated(unsafe) let sit = sit; DispatchQueue.global(qos: .userInitiated).async(group: made) { self.found = sit() } }
    var verdict: Plan { made.wait(); return found! }
}

extension Campaign {
    /// Both armies: those who hold the lines, the machine guns between the sectors, and those who wait behind for their turn to go over.
    static func muster(_ field: Field, _ sides: Int, seed: UInt32) -> (Campaign, [([Unit], [(units: Range<Int>, horse: Bool, phantom: Bool)])]) {
        if field.setting!.trace.isEmpty { return quarters(field, sides, seed: seed) }
        var d = Dice(seed, 83), c = Campaign(held: (0..<sides).map { s in field.setting!.trace[s].map { _ in Array(repeating: s, count: parts) } }, most: 3 + d.below(2)), out: [([Unit], [(units: Range<Int>, horse: Bool, phantom: Bool)])] = []
        let era = field.engagement.era, wide = Float(field.size.y) * inset / Float(sectors) * 0.96, foot = era.troop(.foot)!, gap = foot.drill.gap * (foot.drill.knows(.line) ? 1 : 1.7)
        func many(_ width: Float, _ ranks: Float) -> Int { max(Int(width / gap * ranks), 3) }
        for s in 0..<sides {
            var units: [Unit] = [], parts: [(units: Range<Int>, horse: Bool, phantom: Bool)] = []
            func raise(_ troop: Troop?, _ men: Int, _ corps: Int, _ role: Role, _ sector: Int, line: Int = 0, x: Float = 0, back: Float = 0) {
                guard let troop else { return }
                units.append(Unit(side: s, corps: corps, troop: troop, men: men, first: 0, at: .zero, face: SIMD2(1, 0), shape: troop.drill.knows(.line) ? .line : .loose))
                c.tasks.append(Task(role: role, sector: sector, of: s, line: line, x: x, back: back))
            }
            let thin = !foot.drill.knows(.line)
            for k in 0..<sectors {
                for n in 0..<4 { raise(foot, many(wide / 4, thin ? 2 : 1.5), 0, .front, k, x: (Float(n) - 1.5) * wide / 4) }
                for n in 0..<2 { raise(foot, many(wide / 4, thin ? 0.8 : 1.5), 0, .support, k, line: 1, x: (Float(n) - 0.5) * wide / 2) }
                // Machine guns where one sector meets the next, so that whoever goes for either is fired on from the side.
                for x in [-0.45, -0.34, 0.34, 0.45] as [Float] { raise(era.troop(.rifles), thin ? 4 : 5, 0, .gun, k, x: x * wide) }
            }
            parts.append((0..<units.count, false, false))
            let first = units.count
            for n in 0..<64 { raise(foot, thin ? many(wide / 4 + gap, 1) : Int(wide / 4 / (gap * Unit.spread.gap) * Unit.spread.deep) + 2, 1, .reserve, n % sectors, line: 2, x: Float(n % 11 - 5) * wide * 0.27, back: 46 + Float(n / 11) * 30) }
            for n in 0..<(thin ? 8 : 4) { raise(era.troop(.horse), 1, 1, .reserve, 1, line: 2, x: (Float(n) - (thin ? 3.5 : 1.5)) * wide * 0.24, back: 216) }
            for n in 0..<6 { raise(era.troop(.rangers), thin ? 4 : 20, 1, .reserve, 1, line: 2, x: (Float(n) - 2.5) * wide * 0.5, back: 196) }
            parts.append((first..<units.count, false, false))
            out.append((units, parts))
        }
        return (c, out)
    }

    /// Whether a side has the enemy's foremost trench in a sector, or has lost its own.
    package func has(_ side: Int, _ sector: Int) -> Bool { held[1 - side][0][Campaign.span(sector)].filter { $0 == side }.count * 2 > Campaign.parts / Campaign.sectors }
    /// How much of its will the ground has cost a side that it has lost.
    func lost(_ side: Int) -> Float {
        // In a city `held` is one line, a building to each part of it.
        guard held.count > 1 else { return max(0.5 - Float(held[0][0].filter { $0 == side }.count) / Float(max(held[0][0].count, 1)), 0) * 1.6 }
        return 0.4 * Float((0..<Campaign.sectors).filter { has(1 - side, $0) }.count)
    }
    static func span(_ sector: Int) -> Range<Int> { let n = parts / sectors; return sector * n..<(sector + 1) * n }
}

extension Command {
    /// Seconds of battle in one of whoever looks on. A trench is crossed in a twentieth of the time it takes; in a city all goes at the pace of life.
    package var second: Float { streets ? Campaign.life / 30 : Campaign.second }
    /// A place in the lines: so far along the front from the middle of a sector, on a side's trench or behind it.
    func place(_ t: Campaign.Task) -> SIMD2<Float> { streets ? lodging(t) : place(t.of, t.line, middle(t.sector) + t.x) - field.camps[t.of].face * t.back }
    func place(_ side: Int, _ line: Int, _ y: Float) -> SIMD2<Float> {
        let l = field.setting!.trace[side][line], x = min(max((y + Float(field.size.y) / 2) / 8, 0), Float(l.count - 1) - 0.01), i = Int(x)
        return simd_mix(l[i], l[i + 1], SIMD2(repeating: x - Float(i)))
    }
    func middle(_ sector: Int) -> Float { (Float(sector) + 0.5) / Float(Campaign.sectors) * Float(field.size.y) - Float(field.size.y) / 2 }
    /// The trench an attack sets out from, and the one it is after.
    private func from(_ p: Campaign.Plan) -> (of: Int, line: Int) { p.how == .counter ? (p.side, 1) : (p.side, 0) }
    private func goal(_ p: Campaign.Plan) -> (of: Int, line: Int) { p.how == .counter ? (p.side, 0) : (1 - p.side, 0) }
    /// Whether a unit holds the trench an attack is after.
    private func defends(_ i: Int, _ p: Campaign.Plan) -> Bool {
        let t = campaign!.tasks[i], g = goal(p)
        return units[i].side != p.side && t.role == .front && t.sector == p.sector && t.of == g.of && t.line == g.line
    }

    /// Everybody to his place before it begins, and the first attack ready to go.
    func man() {
        // Every house is somebody's.
        if streets { settleStreets() }
        for i in units.indices {
            let t = campaign!.tasks[i]
            settle(i, place(t))
            units[i].berth = SIMD2(t.x, t.back)
        }
        for s in staffs where streets { let c = field.camps[s.side]; (officers[s.corps[0].marshal - 1].at, officers[s.corps[0].marshal].at, officers[s.corps[1].marshal].at) = (c.seat, c.seat + c.face * 90 + c.along * 40, c.seat + c.face * 90 - c.along * 40) }
        for s in staffs where !streets { for c in s.corps.indices { officers[s.corps[c].marshal].at = place(s.side, c == 0 ? 1 : 2, c == 0 ? 60 : -60) }; officers[s.corps[0].marshal - 1].at = place(s.side, 2, 0) - field.camps[s.side].face * 170 }
        guard !imagined else { return }
        campaign!.next = weigh(dice.below(2), after: snapshot(thoughts: false))()
        form(opens: (streets ? 4 : 6) * second)
        for i in campaign!.attack!.waves.joined() + campaign!.attack!.tanks { settle(i, streets ? gather(i) : units[i].station) }
        if streets { for i in campaign!.attack!.tanks { units[i].station = approach(campaign!.attack!.plan).tank } }
    }
    private func settle(_ i: Int, _ p: SIMD2<Float>) {
        let face = field.camps[units[i].side].face
        (units[i].station, units[i].front, units[i].face, units[i].look, units[i].way) = (p, face, face, face, [])
        units[i].at = p + face * units[i].extent.x / 2
        units[i].report.at = units[i].middle
    }

    // MARK: Where and how

    /// All that a side could do next.
    private func options(_ side: Int) -> [Campaign.Plan] {
        if streets { return cityOptions(side) }
        let c = campaign!, camp = field.camps[side], night = (light ?? 1) < 0.02
        let tanks = c.tasks.indices.filter { units[$0].side == side && units[$0].arm == .horse && c.tasks[$0].role == .reserve && units[$0].fights }.count, scouts = c.tasks.indices.filter { units[$0].side == side && units[$0].arm == .rangers && c.tasks[$0].role == .reserve && units[$0].fights }.count
        // Whoever has lost a stretch of his trench wants that one back before anything else, and gives it up only once he has been thrown back from it.
        let lost = (0..<Campaign.sectors).filter { c.has(1 - side, $0) && !c.repelled[side].contains($0) }
        if !lost.isEmpty { return lost.map { Campaign.Plan(side: side, sector: $0, how: .counter) } }
        let all = (0..<Campaign.sectors).flatMap { k -> [Campaign.Plan] in
            if c.has(side, k) || c.has(1 - side, k) { return [] }
            return Campaign.How.allCases.filter { h in
                switch h {
                case .short, .long: return !night
                case .gas: return !night && era == .greatWar && simd_dot(field.wind, camp.face) > 0.7
                case .tanks: return tanks >= 4
                case .raid: return night && scouts >= 3
                default: return false
                }
            }.map { Campaign.Plan(side: side, sector: k, how: $0) }
        }
        // With every other trench theirs already there is still their own to win back.
        return all.isEmpty ? (0..<Campaign.sectors).filter { c.has(1 - side, $0) }.map { Campaign.Plan(side: side, sector: $0, how: .counter) } : all
    }
    /// The council's work: each of them is fought out on the staff's table, twice, and the best is taken. What has been tried lately has lost its charm.
    private func weigh(_ side: Int, after now: Kept) -> () -> Campaign.Plan {
        // Of a building every plan is tried against all that the garrison could do about it, and is worth what is left of it then.
        let plans = options(side), answers = streets ? Campaign.Stand.allCases : [.windows], tried = campaign!.tried, (field, lie, minds) = (field, lie, staffs.map(\.minds))
        let all = plans.flatMap { p in answers.map { a in var q = p; q.stand = a; return q } }, twice = streets ? 1 : 2, rows = answers.count
        var d = Dice(seed &+ UInt32(side) &* 977, UInt32(max(time, 0) * 10) + 5)
        let luck = d.bits32(), whim = all.map { p in streets ? 0.4 * d.uniform() + (p.stand == .away ? 0.15 : 0) : 0 }, fancy = plans.map { p in 0.25 * d.uniform() - (tried.contains { $0.how == p.how } ? 0.35 : 0) - (tried.last { $0.side == side }?.sector == p.sector ? 0.3 : 0) }
        return {
            let worth = UnsafeMutablePointer<Float>.allocate(capacity: all.count * twice)
            defer { worth.deallocate() }
            DispatchQueue.concurrentPerform(iterations: 4) { t in for n in stride(from: t, to: all.count * twice, by: 4) {
                let c = Command(field: field, kept: now, minds: minds, lie: lie, imagined: true)
                c.dice = Dice(luck &+ UInt32(n), 7)
                worth[n] = c.promise(all[n / twice])
            } }
            // Of what the garrison makes of it he can only fear the worst; and it has its own mind, and does not like to leave.
            let sum = all.indices.map { n in (0..<twice).reduce(Float(0)) { $0 + worth[twice * n + $1] } }, reply = plans.indices.map { p in (p * rows..<(p + 1) * rows).min { sum[$0] + whim[$0] < sum[$1] + whim[$1] }! }
            return all[reply[plans.indices.max { sum[reply[$0]] + Float(twice) * fancy[$0] < sum[reply[$1]] + Float(twice) * fancy[$1] }!]]
        }
    }
    /// What an attack comes to on the table: the ground, and what it cost each side.
    private func promise(_ p: Campaign.Plan) -> Float {
        campaign!.next = p
        form(opens: time + 1)
        if streets { for i in units.indices where campaign!.tasks[i].part != nil && campaign!.tasks[i].sector == p.sector { settle(i, cityPlace(i)) } }
        else { for i in campaign!.attack!.waves.joined() + campaign!.attack!.tanks { settle(i, units[i].station) } }
        let before = (standing(p.side), standing(1 - p.side)), r = Reckoning(self)
        for _ in 0..<110 where campaign!.attack?.over == nil { r.tick() }
        return (campaign!.attack!.taken ? p.how == .fell ? 0.7 : 1 : 0) + (streets ? 8 : 4) * ((before.1 - standing(1 - p.side)) - (before.0 - standing(p.side)))
    }

    /// Whoever is to go over next files up into the trench they will start from, wave behind wave.
    private func form(opens: Float) {
        guard let p = campaign!.next else { return }
        if streets { let (waves, tanks) = cityForm(p); return ordered(p, opens, waves, tanks) }
        let c = campaign!, start = from(p), at = place(start.of, start.line, middle(p.sector)), wide = Float(field.size.y) * Campaign.inset / Float(Campaign.sectors) * 0.96
        func ready(_ arm: Arm, _ least: Float) -> [Int] {
            units.indices.filter { units[$0].side == p.side && units[$0].arm == arm && [.reserve, .spent].contains(c.tasks[$0].role) && units[$0].report.men > least * Float(units[$0].men) }
                .sorted { simd_distance_squared(units[$0].report.at, at) < simd_distance_squared(units[$1].report.at, at) }
        }
        var waves: [[Int]] = [], foot = ready(p.how == .raid ? .rangers : .foot, 0.5)[...]
        let rows = p.how == .raid ? 1 : p.how == .counter ? 2 : 4, each = p.how == .raid ? 3 : 4
        for w in 0..<rows where foot.count >= each {
            // Each keeps to the side it is on, so that no two cross on the way up.
            let row = foot.prefix(each).sorted { units[$0].report.at.y < units[$1].report.at.y }, up = place(start.of, start.line, middle(p.sector) + 50).y > at.y
            foot = foot.dropFirst(each)
            waves.append(up ? row : row.reversed())
            for (n, i) in waves[w].enumerated() { campaign!.tasks[i] = Campaign.Task(role: .storm, sector: p.sector, of: start.of, line: start.line, x: ((Float(n) + 0.5) / Float(each) - 0.5) * wide, back: Float(w) * Campaign.apart) }
        }
        let tanks = p.how == .tanks || era == .drones && p.how != .raid ? Array(ready(.horse, 0).prefix(4)) : []
        for (n, i) in tanks.enumerated() { campaign!.tasks[i] = Campaign.Task(role: .storm, sector: p.sector, of: start.of, line: start.line, x: (Float(n) - 1.5) * wide / 4, back: -14) }
        for i in waves.joined() + tanks { (units[i].station, units[i].holdsFire, units[i].charges) = (place(campaign!.tasks[i]), true, false) }
        // Lanes through their own wire.
        for w in works.indices where works[w].kind == .wire && works[w].side == p.side && simd_distance((works[w].a + works[w].b) / 2, at) < wide * 0.62 { works[w].stands = 0.12 }
        ordered(p, opens, waves, tanks)
    }
    private func ordered(_ p: Campaign.Plan, _ opens: Float, _ waves: [[Int]], _ tanks: [Int]) {
        campaign!.attack = Campaign.Attack(plan: p, opens: opens, lifts: opens + (streets ? 12 : Campaign.shelled(p.how)) * second, over: nil, waves: waves, tanks: tanks, men: (streets ? waves[0] + waves[1] : Array(waves.joined())).reduce(0) { $0 + units[$1].report.men })
        if streets { campaign!.attack!.rooms = Array(repeating: 1 - p.side, count: 2 * field.setting!.keeps[p.sector].rooms) }
        campaign!.tried.append(p)
        campaign!.next = nil
        campaign!.count += 1
        // The general tells who is to lead it.
        if !imagined, telling.met { ordered(campaign!.attack!) }
        if !imagined, let s = staffs.first(where: { $0.side == p.side }), let g = chief(p.side) { send(side: p.side, rank: 0, from: officers[g].at, to: officers[s.corps[1].marshal].at) }
    }

    // MARK: From one tick to the next

    /// An attack begins when it has been said why it is made and what is to be done, and not before what was said of the last one has been read; and nobody climbs out before
    /// the tanks that are to go with him are there.
    private func hold(_ dt: Float) {
        guard !imagined, let a = campaign!.attack, a.over == nil, a.put < 9 else { return }
        let reads: Bool
        if streets { reads = time < a.opens && time >= a.opens - 3 * second - dt && (clock < telling.over || telling.news.contains { $0.weight > 6 }) }
        else { reads = time < a.opens && time >= a.opens - dt && (clock < telling.over - 2.4 || telling.news.contains { $0.side == a.plan.side }) }
        let waits = !streets && time < a.lifts && time >= a.lifts - dt && a.tanks.contains { units[$0].fights && simd_distance(units[$0].report.at, units[$0].station) > 40 }
        guard reads || waits else { return }
        if reads { campaign!.attack!.opens += dt }
        campaign!.attack!.lifts += dt
        campaign!.attack!.put += dt / second
    }

    func wage(_ dt: Float) {
        guard campaign != nil, victor == nil else { return }
        if let t = campaign!.attack?.over, !imagined {
            // The lines are quiet. Whose turn it is thinks it over, and is heard.
            if muse == nil, campaign!.next == nil, campaign!.due == .infinity { campaign!.due = t + (streets ? 0.8 : 1.5); muse = Moot(weigh(1 - campaign!.attack!.plan.side, after: snapshot(thoughts: false))) }
            if time >= campaign!.due { campaign!.next = campaign!.next ?? muse!.verdict; (muse, campaign!.due) = (nil, .infinity); form(opens: t + (streets ? 12 : Campaign.quiet) * second) }
        }
        hold(dt)
        guard let a = campaign!.attack else { return }
        let ap = streets ? approach(a.plan) : nil
        if let ap { if a.over == nil, time >= a.opens { cityShell(a, ap, dt) } } else { shell(a, dt) }
        // At the whistle.
        if a.over == nil, !streets, !imagined, time >= a.lifts, time - dt < a.lifts, let s = staffs.first(where: { $0.side == a.plan.side }) {
            if let i = a.waves.first?.first { send(side: s.side, rank: 1, from: officers[s.corps[1].marshal].at, to: units[i].report.at, by: .signal) }
        }
        for i in units.indices where units[i].report.men >= 1 {
            if let ap { cityOrder(i, a, ap) } else { order(i, a) }
            // At a run over the waste, in a line all the way, and the brightest there are until it is decided.
            units[i].spread = campaign!.tasks[i].role == .storm && a.over == nil && units[i].shape == .line && units[i].arm == .foot
            units[i].level = campaign!.tasks[i].role == .storm && a.over == nil && time >= a.lifts
            if streets { cityGait(i, a); continue }
            units[i].gait = units[i].charges ? max(units[i].drill.rush, 40) : units[i].level ? (streets ? 52 : a.tanks.isEmpty ? Campaign.stride : units[i].arm == .horse ? 58 : 48) : a.over == nil && campaign!.tasks[i].role == .storm ? min(max(1.3 * simd_distance(units[i].at, units[i].station) / max(a.lifts - time, 0.5), 48), streets ? 140 : 100) : 48
        }
        if streets, !imagined, Int(time / second) != Int((time - dt) / second) { settleStreets() }
        if a.over == nil, time > a.lifts, Int(time * 4) != Int((time - dt) * 4) { if let ap { cityJudge(a, ap) } else { judge(a) } }
        for s in staffs { let o = s.corps[1].marshal, to = s.side == a.plan.side && a.over == nil ? streets ? units[a.waves[1].first ?? a.waves[3].first ?? a.waves[4].first ?? 0].report.at : place(from(a.plan).of, 1, middle(a.plan.sector)) : officers[o].at, d = to - officers[o].at, far = simd_length(d); if far > 1 { officers[o].at += d / far * min(70 * dt, far) } }
    }

    /// The officer's whistle, a second of the onlooker's before his men climb out: but those who creep over by night go without a sound.
    package func whistled(_ d: inout Din) {
        guard let a = campaign?.attack, !streets, a.over == nil, a.plan.how != .raid else { return }
        let at = a.lifts - Campaign.second, tick: Float = 1 / 30, first = (a.waves.first ?? []).filter { units[$0].report.men >= 1 }
        guard time >= at, time - tick < at, !first.isEmpty else { return }
        d.add(.whistle, at: first.reduce(SIMD2<Float>()) { $0 + units[$1].report.at } / Float(first.count) / SIMD2<Float>(field.size), moment: 0)
    }

    /// What one company does.
    private func order(_ i: Int, _ a: Campaign.Attack) {
        let t = campaign!.tasks[i], u = units[i], here = u.report.at, face = field.camps[u.side].face, live = a.over == nil && time >= a.opens, mine = a.plan.side == u.side, goal = goal(a.plan)
        units[i].seenBy = 3
        units[i].foe = 0
        units[i].charges = false
        func go(_ p: SIMD2<Float>, _ near: Float = 5) { let to = p + face * u.extent.x / 2; units[i].way = simd_distance(to, u.at) < near ? [] : [to] }
        /// The nearest of the other side's that is in this fight, as far as `reach`.
        func foe(_ reach: Float) -> Int? {
            var best = reach * reach, at: Int?
            for j in units.indices where units[j].side != u.side && units[j].report.men >= max(0.15 * Float(units[j].men), 1) && (mine ? defends(j, a.plan) : campaign!.tasks[j].role == .storm) {
                let d = simd_distance_squared(units[j].report.at, here)
                if d < best { (best, at) = (d, j) }
            }
            return at
        }
        units[i].target = nil
        units[i].holdsFire = true
        switch t.role {
        case .front, .support, .gun:
            go(place(t))
            units[i].look = face
            guard live, time > a.lifts - 1, !mine, t.sector == a.plan.sector || t.role == .gun && abs(t.sector - a.plan.sector) == 1 else { return }
            // Men who have come within a few steps of the trench are met with the bayonet.
            if let j = foe(u.drill.range) {
                let far = simd_distance(units[j].report.at, here)
                (units[i].target, units[i].holdsFire) = (j, false)
                if t.role != .gun { units[i].look = simd_normalize(units[j].report.at - here + 0.01) }
                if far < 46, t.role != .gun { (units[i].way, units[i].charges) = ([units[j].report.at], true) }
            }
        case .reserve, .spent: go(place(t)); units[i].look = face
        case .storm:
            guard a.over == nil, time >= a.lifts, a.waves.joined().contains(i) || a.tanks.contains(i) else { go(units[i].station); units[i].look = face; return }
            // Straight over, every wave in its line; and once in, at whoever is there.
            let to = place(goal.of, goal.line, middle(t.sector) + t.x), left = simd_dot(to - here, face)
            units[i].look = face
            if left > 26 { units[i].way = [to + face * 14]; if u.arm == .horse, let j = foe(u.drill.range) { (units[i].target, units[i].holdsFire) = (j, false) }; return }
            guard let j = foe(70) else { go(to); return }
            (units[i].target, units[i].holdsFire, units[i].way, units[i].charges) = (j, false, [units[j].report.at], true)
        }
    }
    /// Shells from guns that stand miles behind: they come in over the edge of the field, on what is to be stormed and nowhere else; and when the men go over, on what lies behind it.
    private func shell(_ a: Campaign.Attack, _ dt: Float) {
        guard a.over == nil, time >= a.opens else { return }
        let goal = goal(a.plan), camp = field.camps[a.plan.side], wide = Float(field.size.y) * Campaign.inset / Float(Campaign.sectors), y = middle(a.plan.sector), after = (time - a.lifts) / second
        if a.plan.how == .gas, time - dt < a.opens {
            // It is let out as far upwind of the sector as the wind will carry it aside on its way to their trench.
            let far = simd_dot(place(goal.of, goal.line, y) - place(a.plan.side, 0, y), camp.face), aside = (field.wind / simd_dot(field.wind, camp.face) - camp.face) * far
            for k in -5...5 { clouds.append(Cloud(at: place(a.plan.side, 0, y - aside.y + Float(k) * wide / 11) + camp.face * 30, wide: 26, born: time)) }
        }
        // As soon as they are out, his guns, as far away behind him, lay a curtain across their path.
        if after > 1.2, a.plan.how != .counter, let first = a.waves.first(where: { $0.contains { units[$0].fights } }) {
            let foe = field.camps[1 - a.plan.side], fore = first.filter { units[$0].fights }, at = fore.reduce(SIMD2<Float>()) { $0 + units[$1].report.at } / Float(fore.count), far = simd_dot(place(goal.of, goal.line, y) - at, camp.face)
            if far > 130, dice.uniform() < 2 / second * dt {
                // Where the first of them will be when it comes down, or the next behind them.
                let to = place(a.plan.side, 0, y + dice.uniform(-0.5, 0.5) * wide), p = to + camp.face * (simd_dot(at - to, camp.face) + 62 - Campaign.apart * Float(dice.below(max(a.waves.count, 1))) + dice.uniform(-10, 10)), from = p - foe.face * 1150 + foe.along * dice.uniform(-240, 240)
                strikes.append(Strike(from: from, to: simd_clamp(p, SIMD2(6, 6), SIMD2<Float>(field.size) - 6), delay: 1, size: dice.uniform(14, 19), side: 1 - a.plan.side, kind: .shell))
            }
        }
        guard after < 9, a.plan.how != .raid, a.plan.how != .counter || after < 0 else { return }
        // A second of whoever looks on.
        var due = (after < 0 ? 9 : 3.5) / second * dt
        while due > 0 {
            defer { due -= 1 }
            guard due >= 1 || dice.uniform() < due else { break }
            let p = place(goal.of, min(goal.line + (after < 0 ? 0 : 1), 2), y + dice.uniform(-0.48, 0.48) * wide)
            // Before it lifts some fall short, on the wire.
            let to = p + camp.face * (after < 0 ? dice.uniform() < 0.4 ? dice.uniform(-60, -20) : dice.normal() * 9 : dice.uniform(-16, 40))
            let from = to - camp.face * (simd_dot(to - field.camps[a.plan.side].seat, camp.face) + 170) + camp.along * dice.uniform(-260, 260)
            strikes.append(Strike(from: from, to: simd_clamp(to, SIMD2(6, 6), SIMD2<Float>(field.size) - 6), delay: simd_distance(from, to) / 1100, size: dice.uniform(7, 11), side: a.plan.side, kind: .shell))
        }
        // The first out crush what wire is left, or cut it.
        for i in a.tanks where units[i].report.men >= 1 { for w in works.indices where works[w].kind == .wire && works[w].stands > 0 && works[w].off(units[i].report.at) < 9 { works[w].stands = 0 } }
    }

    /// Whose each part of the trench is that is being fought for, and whether it is decided.
    private func judge(_ a: Campaign.Attack) {
        let goal = goal(a.plan), foe = 1 - a.plan.side, tall = Float(field.size.y) * Campaign.inset, reach = tall / Float(Campaign.parts)
        var ours = [Float](repeating: 0, count: Campaign.parts), theirs = ours, coming: Float = 0, against: Float = 0
        for i in units.indices where units[i].fights && campaign!.tasks[i].sector == a.plan.sector && units[i].arm != .rifles {
            let t = campaign!.tasks[i], here = units[i].report.at, y = middle(t.sector) + t.x, off = abs(simd_dot(here - place(goal.of, goal.line, y), field.camps[foe].face))
            if units[i].side == a.plan.side { if t.role == .storm { coming += units[i].report.men } } else if defends(i, a.plan) { against += units[i].report.men }
            guard off < 24 else { continue }
            for k in 0..<Campaign.parts { let m = (Float(k) + 0.5) * reach - tall / 2; if abs(m - y) < units[i].extent.y + reach / 2 { if units[i].side == foe { theirs[k] += units[i].report.men } else { ours[k] += units[i].report.men } } }
        }
        let span = Campaign.span(a.plan.sector)
        for k in span { if ours[k] > 1.5 * theirs[k], ours[k] > 0.5 { campaign!.held[goal.of][goal.line][k] = a.plan.side } else if theirs[k] > ours[k] { campaign!.held[goal.of][goal.line][k] = foe } }
        let won = span.filter { campaign!.held[goal.of][goal.line][$0] == a.plan.side }.count, seconds = (time - a.lifts) / second
        if coming < 0.13 * a.men { finish(a, taken: false) } else if won * 4 >= span.count * 3, against < 0.25 * coming { finish(a, taken: true) } else if seconds > 36 { finish(a, taken: won * 2 > span.count) }
    }
    /// It is decided. Whoever has the trench stays in it; the others go back to theirs.
    private func finish(_ a: Campaign.Attack, taken: Bool) {
        let goal = goal(a.plan), foe = 1 - a.plan.side, wide = Float(field.size.y) * Campaign.inset / Float(Campaign.sectors) * 0.96
        for k in Campaign.span(a.plan.sector) { campaign!.held[goal.of][goal.line][k] = taken ? a.plan.side : foe }
        (campaign!.attack!.over, campaign!.attack!.taken) = (time, taken)
        if !imagined { decided(a, taken: taken, left: a.waves.joined().reduce(0) { $0 + units[$1].report.men }) }
        let left = a.waves.joined().filter { units[$0].fights }.sorted { units[$0].report.men > units[$1].report.men }
        for (n, i) in left.enumerated() {
            // All of them hold what has been won, for it will be wanted back; those who were thrown back are done for today, or till they are wanted again.
            if taken { campaign!.tasks[i] = Campaign.Task(role: .front, sector: a.plan.sector, of: goal.of, line: goal.line, x: (Float(n % 4) - 1.5) * wide / 4, back: Float(n / 4) * -8) } else {
                campaign!.tasks[i] = Campaign.Task(role: .spent, sector: a.plan.sector, of: a.plan.side, line: 2, x: Float(n % 5 - 2) * wide / 5, back: 30 + Float(n / 5) * 24)
            }
        }
        // Its tanks stay by the men in the trench that was taken, on their own side of it; from one that is lost they go home.
        for i in a.tanks { campaign!.tasks[i] = Campaign.Task(role: .spent, sector: a.plan.sector, of: taken ? goal.of : a.plan.side, line: taken ? goal.line : 2, x: campaign!.tasks[i].x, back: taken ? a.plan.how == .counter ? 40 : -36 : 90) }
        if taken { for i in units.indices where units[i].side == foe && units[i].arm == .horse && campaign!.tasks[i].sector == a.plan.sector && campaign!.tasks[i].of == a.plan.side { campaign!.tasks[i] = Campaign.Task(role: .spent, sector: a.plan.sector, of: foe, line: 2, x: campaign!.tasks[i].x, back: 90) } }
        if a.plan.how == .counter, !taken { campaign!.repelled[a.plan.side].append(a.plan.sector) } else if taken { campaign!.repelled[foe].removeAll { $0 == a.plan.sector } }
        for i in units.indices where units[i].side == foe && campaign!.tasks[i].sector == a.plan.sector && campaign!.tasks[i].role == .front {
            if taken { (campaign!.tasks[i].of, campaign!.tasks[i].line) = (foe, goal.of == foe ? 1 : 0) }
        }
        // Who holds the line there from now on: a trench that has been held needs its men again.
        if !taken, let more = units.indices.first(where: { units[$0].side == foe && units[$0].arm == .foot && [.reserve].contains(campaign!.tasks[$0].role) && units[$0].fights }) {
            campaign!.tasks[more] = Campaign.Task(role: .front, sector: a.plan.sector, of: goal.of, line: goal.line, x: 0, back: 0)
        }
        for w in works.indices where works[w].kind == .wire && works[w].stands < 0.5 && works[w].side == a.plan.side { works[w].stands = 0.6 }
        guard !imagined else { return }
        if let s = staffs.first(where: { $0.side == a.plan.side }), let g = chief(a.plan.side) { send(side: a.plan.side, rank: 0, up: true, from: officers[s.corps[1].marshal].at, to: officers[g].at) }
        let ground = (0..<2).map { s in (0..<Campaign.sectors).filter { campaign!.has(s, $0) }.count }
        // Late in the day, with two sectors of three gone, a line cannot be held any more. Otherwise the end of it decides.
        if campaign!.count > 3, let s = (0..<2).first(where: { ground[$0] - ground[1 - $0] > 1 }) { award(to: s) } else if campaign!.tried.filter({ $0.how != .counter }).count >= campaign!.most { award(to: ground[0] != ground[1] ? (ground[0] > ground[1] ? 0 : 1) : standing(0) > standing(1) ? 0 : 1) }
    }

    // MARK: For whoever looks on

    /// How it goes, for the workbench: this attack, who is left in it and against it, how far its foremost and its hindmost have come; and the ground.
    package var account: String? {
        if streets { return cityAccount }
        guard let c = campaign, let a = c.attack else { return nil }
        let to = goal(a.plan), p = place(to.of, to.line, middle(a.plan.sector)), face = field.camps[a.plan.side].face, all = a.waves.map { w in w.filter { units[$0].fights } }
        let left = all.joined().map { simd_dot(p - units[$0].report.at, face) }.sorted(), men = all.joined().reduce(Float(0)) { $0 + units[$1].report.men }
        let foes = units.indices.filter { units[$0].side != a.plan.side && defends($0, a.plan) }.reduce(Float(0)) { $0 + units[$1].report.men }
        let part = c.held[to.of][to.line][Campaign.span(a.plan.sector)].map { $0 == a.plan.side ? "#" : "." }.joined()
        return String(format: "%d of %d: %@ in sector %d, %@  %@  %.0f s since it lifted, %.0f of %.0f men in %d waves, from %.0f to %.0f short; %.0f in the trench", c.count, c.most, houses[a.plan.side].name, a.plan.sector, "\(a.plan.how)", part, (time - a.lifts) / second, men, a.men, a.waves.count,
                      left.first ?? 0, left.last ?? 0, foes) + (a.over == nil ? "" : a.taken ? "; taken" : "; thrown back") + "; ground " + (0..<2).map { s in (0..<Campaign.sectors).map { c.has(s, $0) ? "+" : "-" }.joined() }.joined(separator: " ")
    }

    /// How much he should see of a unit: 1 for whoever has his hands full, more for those who go over, below nothing for those who only wait.
    package func stirs(_ i: Int) -> Float {
        guard let c = campaign, let a = c.attack else { return 0 }
        let t = c.tasks[i]
        if streets, t.part == .back { return 1 }
        // Whoever next door has somebody to fire on, and a tank that goes back with its men.
        if streets, t.part == .leave || t.part == nil && units[i].target != nil { return 0.3 }
        if streets { return t.part == nil || t.sector != a.plan.sector || time < a.opens ? -0.92 : a.over == nil ? (units[i].side == a.plan.side ? 1.6 : 1.1) : 0.5 }
        switch t.role {
        case .storm: return a.over == nil && time >= a.lifts ? 1.9 : a.over == nil && time >= a.opens - 2 ? 0.4 : -0.4
        case .front, .gun: return a.over == nil && time >= a.opens && t.sector == a.plan.sector && units[i].side != a.plan.side ? 0.9 : -0.3
        case .support: return -0.75
        // Those who come back are seen to come back.
        case .spent: return (time - (a.over ?? -99)) / second < 7 && units[i].side == a.plan.side ? 0.9 : -0.9
        case .reserve: return -0.9
        }
    }
    /// One arrow: from the trench an attack starts in to the one it is after, from the first shell until it is decided.
    func point() {
        for s in schemes.indices { schemes[s].bodies = [] }
        guard let a = campaign?.attack, a.over == nil, time >= a.opens, !beaten[a.plan.side] else { return }
        schemes[a.plan.side].made = a.opens
        if streets { let way = cityPoint(a); if way.isEmpty { return }; schemes[a.plan.side].bodies = [Scheme.Body(kind: .strike, great: true, key: campaign!.count, way: way, weight: 9, sets: a.lifts, made: a.opens, slim: true, spots: [])]; return }
        let y = middle(a.plan.sector), f = from(a.plan), g = goal(a.plan), b = place(g.of, g.line, y), from = a.plan.how == .counter ? place(f.of, 2, y) - field.camps[f.of].face * 60 : place(f.of, f.line, y), face = simd_normalize(b - from), long = simd_distance(from, b)
        schemes[a.plan.side].bodies = [Scheme.Body(kind: .strike, great: true, key: campaign!.count, way: stride(from: Float(0), through: 1, by: 0.05).map { from + face * (14 + (long - 40) * $0) }, weight: 9, sets: a.lifts, made: a.opens, spots: [])]
    }
}
