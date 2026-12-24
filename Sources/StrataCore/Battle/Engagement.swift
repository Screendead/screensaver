/// When a fight is fought: what its men carry, ride and drive. The raw values are the menu's stored choice and the --era flag's, as for Action and Optic.
package enum Era: String, CaseIterable, Codable {
    case bronze, antiquity, medieval, powder, greatWar, worldWar, jets, drones

    package var title: String {
        switch self {
        case .bronze: return "Bronze Age"
        case .antiquity: return "Antiquity"
        case .medieval: return "Middle Ages"
        case .powder: return "Age of Powder"
        case .greatWar: return "Great War"
        case .worldWar: return "Second World War"
        case .jets: return "Jet Age"
        case .drones: return "Drone Age"
        }
    }
}

/// What sort of fight it is.
package enum Action: String, CaseIterable, Codable {
    case battle, siege, trenches, streets, raid, rescue, sea

    package var title: String {
        switch self {
        case .battle: return "Pitched Battle"
        case .siege: return "Siege"
        case .trenches: return "Trench Warfare"
        case .streets: return "City Fighting"
        case .raid: return "Black Ops"
        case .rescue: return "Hostage Rescue"
        case .sea: return "Naval Battle"
        }
    }
    /// The ages that fought so.
    package var eras: [Era] {
        switch self {
        case .battle: return [.bronze, .antiquity, .medieval, .powder, .worldWar, .jets, .drones]
        // The places of the earlier ages are built, and wait for their own men.
        case .siege: return [.powder]
        case .trenches: return [.greatWar, .drones]
        case .streets: return [.worldWar, .jets, .drones]
        case .raid: return [.worldWar, .jets, .drones]
        case .rescue: return [.jets, .drones]
        case .sea: return Era.allCases
        }
    }
    /// Those of them that are made and fit to be seen: the menu offers these, and only these are drawn. Whoever finishes one adds it.
    package var ready: [Era] {
        switch self {
        case .battle: return [.bronze, .antiquity, .medieval, .powder, .worldWar, .jets, .drones]
        case .trenches, .streets: return eras
        // The places of the earlier ages are built; they are offered once they have been seen fought by their own men.
        case .siege: return [.powder]
        case .raid: return [.worldWar, .jets, .drones]
        case .rescue: return [.jets, .drones]
        case .sea: return Era.allCases
        default: return []
        }
    }
    /// How often it comes up, beside the others.
    var share: Float {
        switch self {
        case .battle: return 4
        case .siege: return 2
        case .trenches, .streets, .sea: return 1.5
        case .raid, .rescue: return 1
        }
    }
}

/// What whoever looks on sees a fight through.
package enum Optic: String, CaseIterable, Codable {
    case strategic, satellite, thermal

    package var title: String {
        switch self {
        case .strategic: return "Strategic"
        case .satellite: return "Satellite"
        case .thermal: return "Thermal"
        }
    }
    /// Its number in Shaders/Battle/Optic.metal.
    package var number: UInt32 { UInt32(Optic.allCases.firstIndex(of: self)!) }
    /// Those that are made and fit to be seen, as the menu offers them; the V key goes from one to the next.
    package static let ready: [Optic] = [.strategic, .satellite, .thermal]
    package var next: Optic { Optic.ready[((Optic.ready.firstIndex(of: self) ?? -1) + 1) % Optic.ready.count] }
}

/// What somebody asks to see fought. What he leaves open the seed draws.
package struct Wish: Equatable {
    package var era: Era?, action: Action?, terrain: Landform?, armies: Int?
    package init(era: Era? = nil, action: Action? = nil, terrain: Landform? = nil, armies: Int? = nil) { (self.era, self.action, self.terrain, self.armies) = (era, action, terrain, armies) }
    /// Whether this fight is one he could have been shown.
    package func allows(_ e: Engagement) -> Bool { (era ?? e.era) == e.era && (action ?? e.action) == e.action && terrain == e.terrain && armies == e.armies }
}

/// What is fought.
package struct Engagement: Codable, Equatable {
    package let era: Era, action: Action
    /// As they were asked for; nil leaves them to the seed.
    package let terrain: Landform?, armies: Int?

    /// Whoever names both an age and a sort of fight gets it, ready or not. Whoever asks for a country, or for a number of armies, means a pitched battle.
    package init(_ wish: Wish, seed: UInt32) {
        (terrain, armies) = (wish.terrain, wish.armies)
        var dice = Dice(seed, 61)
        let action = wish.action ?? (wish.terrain != nil || wish.armies != nil ? .battle : nil)
        if let era = wish.era, let action { (self.era, self.action) = (era, action); return }
        let open = Action.allCases.filter { a in (action ?? a) == a && a.ready.contains { (wish.era ?? $0) == $0 } }
        var left = dice.uniform() * open.reduce(0) { $0 + $1.share }
        self.action = open.first { left -= $0.share; return left < 0 } ?? open.last ?? action ?? .battle
        let ages = self.action.ready.filter { (wish.era ?? $0) == $0 }
        era = ages.isEmpty ? wish.era ?? self.action.eras.last! : ages[dice.below(ages.count)]
    }
}
