import simd

/// What an age fights with: its sorts of troops, how they tell on each other, and what an army is made of.
package struct Age {
    package struct Sort {
        package let name: String, drill: Drill
        /// How much of its arm is of this sort, and which sides have it: all, or only the even ones, or the odd.
        var part: Float = 1, whose = -1
        init(_ name: String, _ drill: Drill, part: Float = 1, whose: Int = -1) { (self.name, self.drill, self.part, self.whose) = (name, drill, part, whose) }
    }
    package let troops: [Sort]
    /// How a sort's blows tell on another's: rows of sixteen, the one that strikes, by the one struck. For the soldiers; and on the staff's table, where 256 more say how its shots do.
    package let versus: [Float], odds: [Float]
    /// The usual army, by its strength, and what more of an arm costs a house in all the others. The prices were found at the table, so that none of the five wins
    /// by itself (`market`), and go with the soldiers' odds.
    let usual: [(arm: Arm, share: Float, price: Float)]
    /// Units of phantoms and of saboteurs a side brings to a field of the full size.
    var phantoms = 5, raiders = 5
    /// In the open field, what part of what a hit does elsewhere it does there, so that a battle lasts as long as one likes to watch; and how much wider a gun that is
    /// laid by eye at hundreds of metres scatters.
    package var sting: Float = 1, wild: Float = 1
    /// Its drills there, for the soldiers; the staff's table reckons with the same (Reckoning.swift).
    package var fielded: [Drill] { troops.map { t in var d = t.drill; d.health /= sting; if d.missile == Missile.gun.rawValue { d.stray *= wild }; return d } }

    /// Every sort as good against any other, but for what `beats` says: who, on whom, how much better.
    init(_ era: Era, _ troops: [Sort], beats: [(Int, Int, Float)], usual: [(arm: Arm, share: Float, price: Float)], phantoms: Int = 5, raiders: Int = 5, sting: Float = 1, wild: Float = 1) {
        (self.sting, self.wild) = (sting, wild)
        var v = [Float](repeating: 1, count: 256)
        for (a, b, x) in beats { v[16 * a + b] = x }
        (self.troops, versus, odds, self.usual, self.phantoms, self.raiders) = (troops, v, Age.fitted[era] ?? v + Age.square([]), usual, phantoms, raiders)
    }
    init(_ troops: [Sort], versus: [[Float]], odds: [[Float]], usual: [(arm: Arm, share: Float, price: Float)], phantoms: Int = 5, raiders: Int = 5) {
        (self.troops, self.versus, self.odds, self.usual, self.phantoms, self.raiders) = (troops, Age.square(versus), Age.square(odds) + Age.square([]), usual, phantoms, raiders)
    }

    static func square(_ rows: [[Float]]) -> [Float] { (0..<256).map { i in i / 16 < rows.count && i % 16 < rows[i / 16].count ? rows[i / 16][i % 16] : 1 } }
    package static let of: [Age] = Era.allCases.map { era in
        switch era {
        case .bronze: return bronze
        case .antiquity: return antiquity
        case .medieval: return medieval
        case .powder: return powder
        case .greatWar: return greatWar
        case .worldWar: return worldWar
        case .jets: return jets
        case .drones: return drones
        }
    }
}

extension Age {
    /// What a side brings: about as many men as it is given, in the arms its house favours; corps of foot with rifles, guns and light troops,
    /// horse in one corps or two, a corps of phantoms, and the saboteurs, who belong to none.
    func army(_ side: Int, _ minds: Minds, men: Int, _ era: Era) -> ([Unit], [(units: Range<Int>, horse: Bool, phantom: Bool)]) {
        let budget = Float(men) * 1.28, large = budget > 30000
        let lean = usual.indices.map { exp(0.6 * minds.trait($0)) }
        let costs = usual.map { $0.share * $0.price }, dear = zip(costs, lean).map { $0 * $1 }.reduce(0, +) / costs.reduce(0, +)
        // How many units of each sort.
        var n = [Int](repeating: 0, count: troops.count), over: Float = 0
        for (usual, lean) in zip(usual, lean) {
            let mine = troops.indices.filter { troops[$0].drill.arm == usual.arm && (troops[$0].whose < 0 || troops[$0].whose == side % 2) && troops[$0].part > 0 }
            for (k, i) in mine.enumerated() {
                let share = budget * usual.share * lean / dear, unit = troops[i].drill.worth * troops[i].drill.men
                n[i] = max(k == 0 ? 1 : 0, Int((share * troops[i].part / unit).rounded()))
                over += Float(n[i]) * unit - share * troops[i].part
            }
        }
        // Where a unit is worth many, a fraction more or less of one is made good in foot.
        if era != .powder, let i = troops.indices.first(where: { troops[$0].drill.arm == .foot && n[$0] > 0 }) { n[i] = max(1, n[i] - Int((over / (troops[i].drill.worth * troops[i].drill.men)).rounded())) }
        func sorts(_ arm: Arm) -> [Int] { troops.indices.filter { troops[$0].drill.arm == arm } }
        let corps = min(max(Int((budget / 4700).rounded()), 2), 5), wings = sorts(.horse).reduce(0) { $0 + n[$1] } >= 4 ? 2 : 1
        var units: [Unit] = [], parts: [(units: Range<Int>, horse: Bool, phantom: Bool)] = []
        func raise(_ i: Int, _ count: Int, _ c: Int, phantom: Bool = false) {
            let d = troops[i].drill
            for _ in 0..<count {
                var u = Unit(side: side, corps: c, troop: Troop(era, i), men: Int(d.men), first: 0, at: .zero, face: SIMD2(1, 0), shape: d.knows(.line) ? .line : .loose)
                u.phantom = phantom
                units.append(u)
            }
        }
        for c in 0..<corps {
            let first = units.count
            for arm in [Arm.rangers, .rifles, .foot, .guns] { for i in sorts(arm) { raise(i, n[i] / corps + (c < n[i] % corps ? 1 : 0), c) } }
            parts.append((first..<units.count, false, false))
        }
        for w in 0..<wings {
            let first = units.count
            for i in sorts(.horse) { raise(i, n[i] / wings + (w < n[i] % wings ? 1 : 0), corps + w) }
            parts.append((first..<units.count, true, false))
        }
        let first = units.count
        raise(sorts(.foot)[0], large ? phantoms : min(phantoms, 2), corps + wings, phantom: true)
        parts.append((first..<units.count, false, true))
        if let i = sorts(.raiders).first { raise(i, large ? raiders : min(raiders, 2), corps + wings + 1) }
        return (units, parts)
    }
}

extension Age {
    /// Pike and musket, horse, guns, light troops, saboteurs. Pikes stop horse, horse rides down whoever has none.
    static let powder = Age(
        [
            Sort("Foot", Drill(pace: 22, rush: 34, reach: 2.6, blow: 0.018, beat: 20, gap: 2.1, men: 500, bars: (0.44, 0.44, 0, 0), round: 0.40, deep: 10,
                           arm: .foot, knows: shapes(.column, .line, .block, .wedge, .ring))),
            Sort("Musketeers", Drill(pace: 22, rush: 30, reach: 2.2, blow: 0.0132, beat: 20, range: 130, shot: 0.25, load: 130, flight: 1575, stray: 0.07, health: 0.8, gap: 2.3, men: 400,
                                 sight: 200, limber: 100, bars: (0.68, 0.27, 0, 0), worth: 1.3, arm: .rifles, knows: shapes(.line, .loose))),
            Sort("Horse", Drill(pace: 48, rush: 80, reach: 3.0, blow: 0.041, beat: 16, health: 1.6, weight: 3, gap: 3.4, men: 180, sight: 240, hides: 90, wide: 1.45, limber: 85,
                            bars: (1.02, 0.38, 0, 0), round: 0.36, worth: 2.6, arm: .horse, knows: shapes(.line, .wedge, .block))),
            Sort("Guns", Drill(pace: 14, rush: 14, reach: 2.0, blow: 0.024, beat: 12, range: 620, shot: 1.12, load: 130, flight: 975, stray: 0.042, burst: 4, health: 1.5, weight: 8,
                           gap: 9.0, men: 14, sight: 200, hides: 60, wide: 2.2, limber: 30, bars: (2.0, 0.42, 0.42, 1.25), deep: 1, worth: 30, arm: .guns, knows: shapes(.line))),
            Sort("Rangers", Drill(pace: 32, rush: 42, reach: 2.2, blow: 0.018, beat: 20, range: 100, shot: 0.25, load: 75, flight: 1575, stray: 0.035, health: 0.8, gap: 5.0, men: 90,
                              sight: 330, hides: 32, limber: 140, bars: (0.46, 0.46, 0, 0), worth: 1.5, arm: .rangers, knows: shapes(.loose))),
            Sort("Saboteurs", Drill(pace: 30, rush: 40, reach: 2.4, blow: 0.144, beat: 11, health: 2.4, gap: 3.0, men: 24, sight: 200, hides: 16, limber: 140,
                                bars: (0.78, 0.24, 0.24, 0.78), worth: 3, arm: .raiders, knows: shapes(.loose))),
        ],
        versus: [[1.0, 1.3, 1.3, 1.5, 1.2, 1.0], [0.8, 1.0, 0.7, 1.0, 1.0, 1.0], [0.8, 1.7, 1.3, 2.0, 1.6, 1.4], [0.5, 0.5, 0.5, 0.5, 0.5, 0.5], [0.8, 1.0, 0.6, 1.4, 1.0, 1.0], [1.0, 1.5, 0.9, 3.0, 1.3, 1.0]],
        odds: [[1.0, 2.6, 1.6, 11, 4.5, 1.0], [0.6, 1.0, 0.8, 1.0, 1.0, 1.0], [1.5, 3.0, 1.75, 8.0, 1.8, 1.4], [0.5, 0.5, 0.5, 0.5, 0.5, 0.5], [0.8, 1.0, 0.6, 1.4, 1.0, 1.0], [0.6, 1.2, 0.9, 2.0, 1.3, 1.0]],
        usual: [(.foot, 0.515, 0.88), (.rifles, 0.186, 0.76), (.horse, 0.186, 0.9), (.guns, 0.082, 1.85), (.rangers, 0.031, 3.4)])
}
