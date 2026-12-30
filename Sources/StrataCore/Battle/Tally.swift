import simd

/// What each side has left to fight with, for whoever looks on: all its men, or its ships, and then what it is made of, sort by sort, with a sign for each as the
/// strategist's map draws it. A fight has the same rows from its first tick to its last, so that nothing in the table moves but the numbers.
package struct Tally: Equatable {
    package enum Sign: Equatable {
        case none
        /// Half as long and half as wide, either way of two bars that cross, and how round (Drill.bars).
        case man(SIMD4<Float>, round: Float)
        case craft(Craft)
    }
    package struct Row: Equatable {
        package var name: String, sign: Sign
        /// By side; nil where a side never had any.
        package var many: [Int?]
        /// Whether these are among those the first row counts.
        package var counted = false
        /// What it is called together with others of its kind, where there is not room for each of them.
        var kin: String, place: Int, first = 0
    }
    package var rows: [Row] = []
    /// What it has cost each side so far, in the money of the age, and what that row is called; and the same as it is written.
    package var cost: [Double], coin: String
    package var bill: [String] { cost.map(purse.said) }
    private let purse: Purse
    package static let most = 7
    package static func == (a: Tally, b: Tally) -> Bool { a.rows == b.rows && a.bill == b.bill && a.coin == b.coin }

    /// `all`: what the first row counts, which are the rows that are `counted`.
    init(_ all: String, _ sorts: [Row], sides: Int, cost: [Double], _ era: Era) {
        (self.cost, purse) = (cost, Purse[era])
        coin = purse.coin.isEmpty ? "Cost" : "Cost in " + purse.coin
        var rows = sorts.filter { $0.first > 0 }.sorted { $0.place < $1.place }
        // The smallest sorts that have a name in common go together first.
        while rows.count >= Tally.most, let kin = Set(rows.map(\.kin)).map({ k in (k, rows.filter { $0.kin == k }) }).filter({ $0.1.count > 1 }).min(by: { ($0.1.reduce(0) { $0 + $1.first }, $0.0) < ($1.1.reduce(0) { $0 + $1.first }, $1.0) }) {
            let most = kin.1.max { $0.first < $1.first }!
            var one = most
            one.name = kin.0
            for r in kin.1 where r.name != most.name { one.take(r) }
            let at = rows.firstIndex { $0.kin == kin.0 }!
            rows.removeAll { $0.kin == kin.0 }
            rows.insert(one, at: at)
        }
        var total = Row(name: all, sign: .none, many: Array(repeating: 0, count: sides), kin: all, place: -1)
        for r in rows where r.counted { total.take(r) }
        // One sort alone is what the first row says already.
        if rows.filter(\.counted).count == 1 { total.sign = rows.first(where: \.counted)!.sign; rows.removeAll(where: \.counted) }
        self.rows = [total] + rows
    }
}
extension Tally.Row {
    mutating func take(_ r: Tally.Row) {
        for s in many.indices { if let n = r.many[s] { many[s] = (many[s] ?? 0) + n } }
        first += r.first
    }
}

/// The rows as they are being counted, by name.
private struct Count {
    let sides: Int
    var rows: [Tally.Row] = []
    /// `n` of these, of the `first` that a side began with.
    mutating func add(_ name: String, _ sign: Tally.Sign, _ side: Int, _ n: Int, of first: Int, kin: String? = nil, place: Int, counted: Bool = false) {
        let i = rows.firstIndex { $0.name == name } ?? { rows.append(Tally.Row(name: name, sign: sign, many: Array(repeating: nil, count: sides), counted: counted, kin: kin ?? name, place: place)); return rows.count - 1 }()
        if first > 0 || n > 0 { rows[i].many[side] = (rows[i].many[side] ?? 0) + n }
        rows[i].first += first
    }
}

extension Craft {
    /// What it goes by in the table, what it is one of, and its place there.
    fileprivate var called: (name: String, kin: String, place: Int) {
        switch self {
        case .chariot: return ("Chariots", "Chariots", 5)
        case .elephant: return ("Elephants", "Elephants", 5)
        case .rhomboid, .lightTank, .mediumTank, .heavyTank, .battleTank, .cagedTank: return ("Tanks", "Tanks", 6)
        case .halftrack: return ("Halftracks", "Vehicles", 7)
        case .robot: return ("Robots", "Vehicles", 7)
        case .car, .bus, .truck, .jeep, .troopCarrier, .fightingVehicle, .wagon: return ("Vehicles", "Vehicles", 7)
        case .ballista: return ("Ballistae", "Engines", 8)
        case .onager: return ("Onagers", "Engines", 8)
        case .trebuchet: return ("Trebuchets", "Engines", 8)
        case .bombard: return ("Bombards", "Engines", 8)
        case .mortar: return ("Mortars", "Guns", 8)
        case .ladder: return ("Ladders", "Ladders", 9)
        case .ram: return ("Rams", "Rams and Towers", 10)
        case .siegeTower: return ("Siege Towers", "Rams and Towers", 10)
        case .liftHelicopter, .gunship: return ("Helicopters", "Aircraft", 11)
        case .spyDrone, .quadcopter, .loiterer: return ("Drones", "Drones", 12)
        case _ where flies: return ("Aircraft", "Aircraft", 11)
        case _ where floats: return ("Boats", "Boats", 13)
        default: return ("Guns", "Guns", 8)
        }
    }
}

extension Command {
    /// Whom a side still has: everybody in the ranks, and whoever has run and is still on the field, for many of those come back. A side that is beaten has nobody, unless it
    /// has given up a siege: then it goes in its ranks.
    fileprivate func left(_ u: Unit) -> Float { beaten[u.side] && !(u.side == 0 && besieging?.leaving != nil) ? 0 : u.report.men + u.report.broken }
    /// Those on foot and mounted by the man, and whatever has a crew by the piece.
    package var tally: Tally {
        var c = Count(sides: sides), many = [SIMD2<Int>](repeating: .zero, count: 16 * sides)
        let sorts = era.troops, modern = era.number > Era.powder.number
        for u in units where !u.phantom { many[u.troop.slot * sides + u.side] &+= SIMD2(Int(left(u)), u.men) }
        for t in sorts { for s in 0..<sides {
            let d = t.drill, n = many[t.slot * sides + s]
            if n.y == 0 { continue }
            if d.long > 0, let craft = Craft(rawValue: d.craft) { let k = craft.called; c.add(k.name, .craft(craft), s, n.x, of: n.y, kin: k.kin, place: k.place); continue }
            let sign = Tally.Sign.man(SIMD4(d.bars.0, d.bars.1, d.bars.2, d.bars.3), round: d.round)
            // A man of the guns is a gun to the soldiers of the age of powder.
            if t.arm == .guns, era == .powder { c.add(t.name, sign, s, n.x, of: n.y, place: 8); continue }
            let bows = t.arm == .rifles || t.arm == .guns
            c.add(t.many, sign, s, n.x, of: n.y, kin: bows ? modern && era != .drones ? t.many : modern ? "Infantry" : "Archers" : t.arm == .horse ? "Horse" : modern ? "Infantry" : t.arm == .foot ? "Foot" : "Light Troops",
                  place: [0, 1, 2, 1, 3, 4][Int(t.arm.rawValue)], counted: true)
        } }
        besieging?.count(self) { craft, n, first in let k = craft.called; c.add(k.name, .craft(craft), 0, n, of: first, kin: k.kin, place: k.place) }
        skies?.count(era) { craft, side, n, first in let k = craft.called; c.add(k.name, .craft(craft), side, n, of: first, kin: k.kin, place: k.place) }
        if streets, era != .worldWar {
            let there = above(after: 0), craft = era == .drones ? Craft.quadcopter : .liftHelicopter, k = craft.called
            for s in 0..<sides { c.add(k.name, .craft(craft), s, there?.side == UInt32(s) ? 1 : 0, of: 1, kin: k.kin, place: k.place) }
        }
        return Tally("Men", c.rows, sides: sides, cost: cost, era)
    }
}
extension Command {
    /// `fired`: how often a side's men have fired in a tick, by sort of troops.
    package func pay(_ side: Int, _ fired: [Int]) {
        let shots = Purse[era].shots
        for (t, n) in zip(era.troops, fired) where n > 0 { spent[side] += Double(n) * Double(max(t.drill.rounds, 1)) * shots[t.slot] }
    }
    /// Whoever has fallen or gone, whatever is broken, and what has been fired and flown.
    fileprivate var cost: [Double] {
        let purse = Purse[era]
        var all = spent
        for u in units where !u.phantom { all[u.side] += Double(max(Float(u.men) - u.report.men - u.report.broken, 0)) * purse.troops[u.troop.slot] }
        besieging?.count(self) { craft, n, first in all[0] += Double(first - n) * (purse.craft[craft] ?? 0) }
        if let s = skies?.s { for k in all.indices { all[k] += s.spent[k] }; for b in s.batteries where !b.alive && !beaten[b.side] { all[b.side] += purse.craft[b.kind == .jammer ? .jeep : .flak] ?? 0 } }
        return all
    }
}
extension Troop {
    /// Its men, where its name is that of a body of them.
    fileprivate var many: String { ["Rifle Company": "Riflemen", "Platoon": "Infantry", "Rifle Squad": "Riflemen", "Squad": "Infantry", "Drone Team": "Drone Teams"][name] ?? name }
}

extension Siege {
    /// What the besieger has brought beside his men: engines that can still loose, and what is carried or pushed to the wall, or stands there.
    fileprivate func count(_ c: Command, _ add: (Craft, Int, Int) -> Void) {
        for e in engines { let crew = c.units[e.crew]; add(e.craft, e.burnt == nil && c.left(crew) >= 0.3 * Float(crew.men) ? 1 : 0, 1) }
        for (i, t) in tasks.enumerated() where [.ladder, .ram, .belfry].contains(t.role) {
            // A ladder that was thrown down is there for as long as there is anybody to set it up again.
            let mine = t.step >= 2 && t.step < 9 && t.role != .ram && ladders.indices.contains(Int(t.since)) ? Int(t.since) : nil, stands = mine.map { dropped[$0] < 0 && c.works[ladders[$0].x].stands > 0 } ?? false
            let there = c.left(c.units[i]) >= 1
            switch t.role {
            case .ladder: add(.ladder, there && t.step < 9 || stands ? 1 : 0, 1)
            case .belfry: add(.siegeTower, there && t.step < 2 || stands ? 1 : 0, 1)
            default: add(.ram, there && t.step < 9 ? 1 : 0, 1)
            }
        }
    }
}

extension Skies {
    /// Whatever is up and in its side's hands, and what is left of the guns that shoot at it.
    fileprivate func count(_ era: Era, _ add: (Craft, Int, Int, Int) -> Void) {
        // What an age has to fly is in the table before the first of it has come.
        for (_, sortie) in Skies.book(era).sorted(by: { $0.key.rawValue < $1.key.rawValue }) { for k in s.due.indices { add(sortie.craft, k, 0, sortie.many) } }
        for f in s.flyers where f.flies && f.state != .stray { add(f.craft, f.side, 1, 0) }
        guard s.posted else { for kind in Skies.shield(era) { for k in s.due.indices { add(kind == .jammer ? .jeep : .flak, k, 1, 1) } }; return }
        for b in s.batteries { add(b.kind == .jammer ? .jeep : .flak, b.side, b.alive ? 1 : 0, 1) }
    }
}

extension Mission {
    /// The team are the best of their age, and the garrison are its foot.
    fileprivate var cost: [Double] {
        let purse = Purse[era], best = era.troop(.raiders).map { purse.troops[$0.slot] } ?? 2 * purse.troops[0]
        var all = spent
        for p in people where p.side < 2 && p.health <= 0 { all[Int(p.side)] += p.side == 0 ? best : purse.troops[0] }
        return all
    }
}

extension Mission {
    /// The team, whether it is on its way, in the place or out of it, and those of the garrison who have not given in; whoever it has come for is counted with whoever has him.
    package func tally(_ site: Site) -> Tally {
        var c = Count(sides: 2)
        let man = Tally.Sign.man(SIMD4(0.44, 0.44, 0, 0), round: 0.44)
        for p in people where p.side < 2 { c.add("Men", man, Int(p.side), p.health <= 0 || p.mode == .yields || p.side == 1 && p.mode == .gone ? 0 : 1, of: 1, place: 0, counted: true) }
        for p in people where p.side == 2 {
            let with = p.mode == .led || p.mode == .gone ? Int(people[p.unit].side) : 1
            for k in 0..<2 { c.add(aim == .hostages ? "Hostages" : "Wanted Man", man, k, p.health > 0 && with == k ? 1 : 0, of: 1, place: 1) }
        }
        func add(_ craft: Craft, _ side: Int, _ n: Int, of first: Int) { let k = craft.called; c.add(k.name, .craft(craft), side, n, of: first, kin: k.kin, place: k.place) }
        // What may still come has its row from the start.
        if kit.air { add(.liftHelicopter, 0, 0, of: 1) }
        if zip(site.rims, site.ways).contains(where: { $0 != $1 }) { add(.dinghy, 0, 0, of: 1) }
        if site.road.count > 1 { add(era == .worldWar ? .halftrack : .truck, 1, 0, of: 1) }
        for p in site.parked where p.side < 2 { if let craft = Craft(rawValue: p.craft) { add(craft, Int(p.side), 1, of: 1) } }
        // The aeroplane that took the photographs is there until it has flown over.
        for v in craft { if let craft = Craft(rawValue: v.craft) { add(craft, Int(v.side), v.at.x < site.size.x + 40 && v.at.y < site.size.y + 40 ? 1 : 0, of: 1) } }
        return Tally("Men", c.rows, sides: 2, cost: cost, era)
    }
}

extension Armada {
    /// A ship that is sunk or taken is lost whole; of one that is only hurt, less than half of what was shot off her must be built anew.
    fileprivate var cost: [Double] {
        let purse = Purse[era], rigs = navy.rigs
        var all = bill
        for a in ships {
            let lost = a.state == .sinks || a.state == .struck || a.gone > 0.5 || a.side != a.first
            all[Int(a.first)] += purse.ships[Int(a.rig)] * (lost ? 1 : 0.4 * Double(min(max(1 - a.hull / rigs[Int(a.rig)].hull, 0), 1)))
        }
        return all
    }
}

extension Armada {
    /// Ships that are still somebody's to fight or to sail home, prizes with whoever took them; and aircraft, on deck or up.
    package var tally: Tally {
        var c = Count(sides: 2)
        let rigs = navy.rigs
        for a in ships {
            let rig = rigs[Int(a.rig)], there = a.state == .fights || a.state == .runs || a.state == .struck && a.side != a.first, name = Armada.called(rig.craft, era, rig: Int(a.rig))
            c.add(name, .craft(rig.craft), Int(a.first), 0, of: 1, place: Int(a.rig), counted: true)
            if there { c.add(name, .craft(rig.craft), Int(a.side), 1, of: 0, place: Int(a.rig), counted: true) }
            if rig.wing > 0 { c.add("Aircraft", .craft(era == .jets ? .jet : .fighter), Int(a.first), a.side == a.first && (a.state == .fights || a.state == .runs) ? Int(a.wing) : 0, of: rig.wing, place: 99) }
        }
        for r in runners where [.fighter, .bomber, .torpedoBomber, .jet].contains(r.kind) { c.add("Aircraft", .craft(era == .jets ? .jet : .fighter), Int(r.side), 1, of: 0, place: 99) }
        return Tally("Ships", c.rows, sides: 2, cost: cost, era)
    }
    private static func called(_ c: Craft, _ era: Era, rig: Int) -> String {
        switch c {
        case .galley: return rig == 0 ? "Galleys" : "Great Galleys"
        case .longship: return "Longships"
        case .cog: return "Cogs"
        case .galleon: return "Fireships"
        case .frigate: return "Frigates"
        case .shipOfTheLine: return "Ships of the Line"
        case .dreadnought: return rig == 0 ? "Dreadnoughts" : "Battle Cruisers"
        case .battleship: return "Battleships"
        case .cruiser: return era == .greatWar ? "Light Cruisers" : "Cruisers"
        case .destroyer, .missileDestroyer: return "Destroyers"
        case .submarine: return "Submarines"
        case .carrier, .supercarrier: return "Carriers"
        case .landingCraft: return "Transports"
        case .corvette: return "Corvettes"
        case .seaDrone: return "Sea Drones"
        default: return "Ships"
        }
    }
}
