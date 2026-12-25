import simd

/// What a ship fights with. Lengths are units of the picture and times seconds of a fight at its height, as whoever looks on sees them: so each age is tuned by eye.
package struct Gun {
    package enum Kind: UInt8, Codable { case arrows, broadside, turret, quick, torpedo, flak, missile, shield }
    var kind: Kind, range: Float, load: Float
    /// Shots in one firing; how fast they fly; how far they fall astray, at first; how much a hit costs a hull.
    var shots: Int, speed: Float, spread: Float, power: Float
}

/// What a ship carries of them, four at most: held in the ship's own record, as rigs are looked up far oftener than an array could be shared out.
package struct Battery: ExpressibleByArrayLiteral {
    let count: Int
    private let all: (Gun?, Gun?, Gun?, Gun?)
    package init(arrayLiteral g: Gun...) { count = g.count; all = (g.first, g.count > 1 ? g[1] : nil, g.count > 2 ? g[2] : nil, g.count > 3 ? g[3] : nil) }
    @inline(__always) subscript(k: Int) -> Gun { (k == 0 ? all.0 : k == 1 ? all.1 : k == 2 ? all.2 : all.3)! }
}

/// A class of ship.
package struct Rig {
    package enum Drive { case oars, sail, screw }
    package let craft: Craft, drive: Drive
    /// How many times life size it is drawn, and what it measures then, in units.
    package let scale: Float, long: Float, wide: Float
    /// Units a second flat out; lengths to turn in; seconds to gather way; how fast it turns where it lies.
    package let speed: Float, turn: Float, gather: Float, pivot: Float
    /// What it takes to sink it, how many fight on it, and what it is worth to its admiral.
    package let hull: Float, crew: Float, worth: Float
    /// How far it sees, and whether it goes under, strikes with its bow, takes others by the board, bursts on what it strikes, or bears aircraft.
    package let sight: Float
    let guns: Battery, ram: Float, boards: Bool, bomb: Float, wing: Int, dives: Bool

    init(_ craft: Craft, _ metre: Float, _ scale: Float, _ drive: Drive, speed: Float, turn: Float, gather: Float = 4, pivot: Float = 0, hull: Float = 1, crew: Float = 1, worth: Float = 1, sight: Float = 520,
         guns: Battery = [], ram: Float = 0, boards: Bool = false, bomb: Float = 0, wing: Int = 0, dives: Bool = false) {
        (self.craft, self.drive, self.scale, long, wide) = (craft, drive, scale, craft.size.x * metre * scale, craft.size.y * metre * scale)
        (self.speed, self.turn, self.gather, self.pivot, self.hull, self.crew, self.worth, self.sight) = (speed, turn, gather, pivot, hull, crew, worth, sight)
        (self.guns, self.ram, self.boards, self.bomb, self.wing, self.dives) = (guns, ram, boards, bomb, wing, dives)
    }
}

/// How ships of a squadron keep together.
package enum Form: UInt8, Codable { case ahead, abreast, ring, loose }
/// What a squadron is there for.
package enum Duty: UInt8, Codable { case line, wing, reserve, scouts, screen, strike, fire, carriers, hunters }

/// How an age goes to sea.
package struct Navy {
    struct Muster { var rig: Int, count: Int, duty: Duty, form: Form, ranks = 1, gap: Float, name: String }
    package let metre: Float, rigs: [Rig]
    /// What each side brings; a second list is what the other brings, who fights in his own way.
    let fleets: [[Muster]]
    /// How many of the fight's own seconds, by which its rigs and its guns are laid down, go by in one of whoever looks on: so many that a ship takes as long for her own length as
    /// she does in life, or nearly.
    package let life: Float
    /// How near two fleets are to each other when a fight begins in earnest; and how far out from their own edges of the sea they are when the light comes up.
    let near: Float, forth: Float
    /// The sun over it, as it begins and as it has gone on for five minutes.
    package let sun: (Float, Float)
    /// How far a signal is seen or a call heard, and how often one is not.
    let hail: Float, deaf: Float, radio: Bool
    /// How loath they are to go on: what share of its worth a fleet can lose.
    let heart: Float

    package static let of: [Navy] = Era.allCases.map(Navy.make)
    package static subscript(e: Era) -> Navy { of[Era.allCases.firstIndex(of: e)!] }

    private static func make(_ e: Era) -> Navy {
        func bows(_ range: Float, _ power: Float, load: Float = 1.7) -> Gun { Gun(kind: .arrows, range: range, load: load, shots: 5, speed: 170, spread: 9, power: power) }
        switch e {
        case .bronze:
            let m: Float = 1.2
            return Navy(metre: m, rigs: [Rig(.galley, m, 0.95, .oars, speed: 17, turn: 1.1, gather: 2.2, pivot: 0.3, guns: [bows(150, 0.0025)], boards: true),
                                         Rig(.galley, m, 1.15, .oars, speed: 16, turn: 1.2, gather: 2.6, pivot: 0.25, hull: 1.4, crew: 1.8, worth: 2, guns: [bows(165, 0.005)], boards: true)],
                        fleets: [[Muster(rig: 0, count: 13, duty: .line, form: .abreast, gap: 1.0, name: "CENTRE"), Muster(rig: 0, count: 8, duty: .wing, form: .abreast, gap: 1.0, name: "LEFT WING"),
                                Muster(rig: 0, count: 8, duty: .wing, form: .abreast, gap: 1.0, name: "RIGHT WING"), Muster(rig: 0, count: 5, duty: .reserve, form: .abreast, gap: 1.0, name: "RESERVE"),
                                Muster(rig: 0, count: 2, duty: .scouts, form: .loose, gap: 5, name: "SCOUTS")]],
                        life: 0.30, near: 280, forth: 240, sun: (0.35, 0.8), hail: 700, deaf: 0.12, radio: false, heart: 0.76)
        case .antiquity:
            let m: Float = 0.80
            return Navy(metre: m, rigs: [Rig(.galley, m, 1, .oars, speed: 19, turn: 1.0, gather: 1.8, pivot: 0.42, guns: [bows(95, 0.006, load: 2.6)], ram: 0.62),
                                         Rig(.galley, m, 1.25, .oars, speed: 16, turn: 1.3, gather: 2.6, pivot: 0.26, hull: 1.7, crew: 2.4, worth: 2, guns: [bows(120, 0.010)], ram: 0.7, boards: true)],
                        fleets: [[Muster(rig: 0, count: 38, duty: .line, form: .abreast, ranks: 2, gap: 0.62, name: "CENTRE"), Muster(rig: 0, count: 26, duty: .wing, form: .abreast, ranks: 2, gap: 0.62, name: "LEFT WING"),
                                Muster(rig: 0, count: 26, duty: .wing, form: .abreast, ranks: 2, gap: 0.62, name: "RIGHT WING"), Muster(rig: 1, count: 12, duty: .reserve, form: .abreast, gap: 0.8, name: "RESERVE"),
                                Muster(rig: 0, count: 3, duty: .scouts, form: .loose, gap: 5, name: "SCOUTS")]],
                        life: 0.27, near: 250, forth: 240, sun: (0.3, 0.75), hail: 700, deaf: 0.12, radio: false, heart: 0.8)
        case .medieval:
            let m: Float = 1.45
            return Navy(metre: m, rigs: [Rig(.cog, m, 1.15, .sail, speed: 11, turn: 1.6, gather: 4, pivot: 0.05, hull: 1.6, crew: 1.6, guns: [bows(150, 0.006, load: 1.4)], boards: true),
                                         Rig(.longship, m, 1.0, .oars, speed: 17, turn: 1.1, gather: 2.2, pivot: 0.3, hull: 0.8, crew: 1.0, worth: 0.8, guns: [bows(120, 0.005, load: 1.8)], boards: true)],
                        fleets: [[Muster(rig: 0, count: 14, duty: .line, form: .abreast, gap: 0.9, name: "GREAT SHIPS"), Muster(rig: 0, count: 7, duty: .wing, form: .abreast, gap: 0.9, name: "LEFT"),
                                Muster(rig: 1, count: 8, duty: .wing, form: .abreast, gap: 0.8, name: "RIGHT"), Muster(rig: 1, count: 6, duty: .reserve, form: .abreast, gap: 0.8, name: "LONGSHIPS"),
                                Muster(rig: 1, count: 2, duty: .scouts, form: .loose, gap: 5, name: "SCOUTS")]],
                        life: 0.42, near: 260, forth: 190, sun: (0.35, 0.7), hail: 600, deaf: 0.16, radio: false, heart: 0.66)
        case .powder:
            let m: Float = 0.50
            func side(_ n: Int, _ range: Float, _ power: Float) -> Gun { Gun(kind: .broadside, range: range, load: 9.5, shots: n, speed: 150, spread: 7, power: power) }
            return Navy(metre: m, rigs: [Rig(.shipOfTheLine, m, 1.45, .sail, speed: 13, turn: 1.35, gather: 5, guns: [side(9, 150, 0.0135)], boards: true),
                                         Rig(.shipOfTheLine, m, 1.7, .sail, speed: 12.5, turn: 1.4, gather: 6, hull: 1.5, crew: 1.5, worth: 2, guns: [side(12, 155, 0.0145)], boards: true),
                                         Rig(.frigate, m, 1.35, .sail, speed: 17, turn: 1.1, gather: 3.5, hull: 0.55, crew: 0.5, worth: 0.4, sight: 700, guns: [side(6, 130, 0.009)]),
                                         Rig(.galleon, m, 1.3, .sail, speed: 14, turn: 1.2, gather: 4, hull: 0.8, crew: 0.1, worth: 0.1, bomb: 0.9)],
                        fleets: [[Muster(rig: 0, count: 6, duty: .line, form: .ahead, gap: 1.35, name: "VAN"), Muster(rig: 0, count: 6, duty: .line, form: .ahead, gap: 1.35, name: "CENTRE"),
                                Muster(rig: 0, count: 5, duty: .line, form: .ahead, gap: 1.35, name: "REAR"), Muster(rig: 2, count: 4, duty: .scouts, form: .loose, gap: 5, name: "FRIGATES"),
                                Muster(rig: 3, count: 1, duty: .fire, form: .ahead, gap: 3, name: "FIRESHIP")]],
                        life: 0.25, near: 210, forth: 190, sun: (0.45, 0.8), hail: 420, deaf: 0.2, radio: false, heart: 0.55)
        case .greatWar:
            let m: Float = 0.068
            func great(_ n: Int, _ power: Float) -> Gun { Gun(kind: .turret, range: 690, load: 7.5, shots: n, speed: 190, spread: 46, power: power) }
            let torpedo = Gun(kind: .torpedo, range: 230, load: 40, shots: 3, speed: 27, spread: 0.06, power: 0.5)
            return Navy(metre: m, rigs: [Rig(.dreadnought, m, 3.1, .screw, speed: 12, turn: 2.0, gather: 7, sight: 760, guns: [great(5, 0.045)], ram: 0),
                                         Rig(.dreadnought, m, 3.3, .screw, speed: 16.5, turn: 2.0, gather: 6, hull: 0.75, worth: 1.1, sight: 800, guns: [great(4, 0.045)]),
                                         Rig(.cruiser, m, 2.0, .screw, speed: 18, turn: 1.8, gather: 5, hull: 0.4, worth: 0.35, sight: 820, guns: [Gun(kind: .quick, range: 400, load: 3.5, shots: 3, speed: 210, spread: 26, power: 0.02)]),
                                         Rig(.destroyer, m, 2.3, .screw, speed: 24, turn: 1.6, gather: 3, hull: 0.13, worth: 0.12, sight: 600, guns: [Gun(kind: .quick, range: 230, load: 2.4, shots: 2, speed: 230, spread: 14, power: 0.012), torpedo])],
                        fleets: [[Muster(rig: 0, count: 12, duty: .line, form: .ahead, gap: 1.4, name: "BATTLE LINE"), Muster(rig: 1, count: 4, duty: .wing, form: .ahead, gap: 1.5, name: "BATTLE CRUISERS"),
                                Muster(rig: 2, count: 4, duty: .scouts, form: .loose, gap: 4, name: "LIGHT CRUISERS"), Muster(rig: 3, count: 8, duty: .strike, form: .ahead, gap: 1.3, name: "FIRST FLOTILLA"),
                                Muster(rig: 3, count: 8, duty: .strike, form: .ahead, gap: 1.3, name: "SECOND FLOTILLA")]],
                        life: 0.23, near: 470, forth: 60, sun: (0.55, 0.3), hail: 900, deaf: 0.15, radio: true, heart: 0.56)
        case .worldWar:
            let m: Float = 0.036
            let flak = Gun(kind: .flak, range: 95, load: 0.5, shots: 1, speed: 300, spread: 13, power: 0.03)
            return Navy(metre: m, rigs: [Rig(.carrier, m, 3.9, .screw, speed: 10, turn: 1.9, gather: 7, hull: 1.5, worth: 3, sight: 300, guns: [flak], wing: 24),
                                         Rig(.battleship, m, 3.6, .screw, speed: 9, turn: 2, gather: 8, hull: 1.5, worth: 1.6, sight: 300, guns: [Gun(kind: .turret, range: 480, load: 8, shots: 4, speed: 190, spread: 34, power: 0.09), flak]),
                                         Rig(.cruiser, m, 3.5, .screw, speed: 11, turn: 1.8, gather: 5, hull: 0.6, worth: 0.7, sight: 300, guns: [Gun(kind: .quick, range: 360, load: 4, shots: 3, speed: 200, spread: 24, power: 0.035), flak]),
                                         Rig(.destroyer, m, 3.9, .screw, speed: 13, turn: 1.6, gather: 3, hull: 0.25, worth: 0.25, sight: 260, guns: [Gun(kind: .quick, range: 210, load: 2.6, shots: 2, speed: 220, spread: 14, power: 0.015),
                                             Gun(kind: .torpedo, range: 170, load: 60, shots: 3, speed: 24, spread: 0.07, power: 0.5), flak]),
                                         Rig(.submarine, m, 4.0, .screw, speed: 6, turn: 1.6, gather: 4, hull: 0.25, worth: 0.4, sight: 210, guns: [Gun(kind: .torpedo, range: 150, load: 26, shots: 4, speed: 24, spread: 0.05, power: 0.55)], dives: true)],
                        fleets: [[Muster(rig: 0, count: 3, duty: .carriers, form: .abreast, gap: 2.4, name: "CARRIERS"), Muster(rig: 1, count: 2, duty: .line, form: .ahead, gap: 2.0, name: "BATTLESHIPS"),
                                Muster(rig: 2, count: 4, duty: .screen, form: .ring, gap: 90, name: "CRUISERS"), Muster(rig: 3, count: 9, duty: .screen, form: .ring, gap: 145, name: "DESTROYERS"),
                                Muster(rig: 4, count: 3, duty: .hunters, form: .loose, gap: 6, name: "SUBMARINES")]],
                        life: 0.28, near: 520, forth: 0, sun: (0.5, 0.55), hail: 9999, deaf: 0.04, radio: true, heart: 0.6)
        case .jets:
            let m: Float = 0.030
            let shield = Gun(kind: .shield, range: 175, load: 1.6, shots: 1, speed: 150, spread: 0, power: 0.6), close = Gun(kind: .flak, range: 42, load: 0.16, shots: 1, speed: 420, spread: 3, power: 0.12)
            func fire(_ n: Int, _ range: Float) -> Gun { Gun(kind: .missile, range: range, load: 36, shots: n, speed: 72, spread: 0, power: 0.34) }
            return Navy(metre: m, rigs: [Rig(.supercarrier, m, 4.4, .screw, speed: 8.5, turn: 1.9, gather: 7, hull: 4.4, worth: 3.4, sight: 420, guns: [close, shield], wing: 22),
                                         Rig(.missileDestroyer, m, 5.0, .screw, speed: 9, turn: 1.7, gather: 4, hull: 0.95, worth: 1, sight: 380, guns: [fire(4, 760), shield, close]),
                                         Rig(.corvette, m, 5.4, .screw, speed: 11, turn: 1.5, gather: 3, hull: 0.6, worth: 0.45, sight: 330, guns: [fire(4, 560), close]),
                                         Rig(.submarine, m, 5.0, .screw, speed: 7, turn: 1.6, gather: 4, hull: 0.3, worth: 0.8, sight: 250, guns: [Gun(kind: .torpedo, range: 170, load: 24, shots: 2, speed: 26, spread: 0.03, power: 0.6), fire(3, 420)], dives: true)],
                        fleets: [[Muster(rig: 0, count: 1, duty: .carriers, form: .abreast, gap: 3, name: "CARRIER"), Muster(rig: 1, count: 6, duty: .screen, form: .ring, gap: 110, name: "ESCORT"),
                                Muster(rig: 2, count: 5, duty: .strike, form: .ahead, gap: 1.9, name: "SURFACE GROUP"), Muster(rig: 3, count: 2, duty: .hunters, form: .loose, gap: 8, name: "SUBMARINES")]],
                        life: 0.36, near: 620, forth: 0, sun: (0.42, 0.5), hail: 9999, deaf: 0.05, radio: true, heart: 0.66)
        case .drones:
            let m: Float = 0.13
            let close = Gun(kind: .flak, range: 125, load: 0.14, shots: 1, speed: 420, spread: 4, power: 0.128), shield = Gun(kind: .shield, range: 260, load: 2.2, shots: 1, speed: 170, spread: 0, power: 0.62)
            let quick = Gun(kind: .quick, range: 190, load: 1.0, shots: 1, speed: 300, spread: 9, power: 0.02)
            return Navy(metre: m, rigs: [Rig(.missileDestroyer, m, 2.2, .screw, speed: 12, turn: 1.7, gather: 4, hull: 2.7, worth: 3, sight: 420, guns: [quick, close, shield, Gun(kind: .missile, range: 900, load: 30, shots: 2, speed: 80, spread: 0, power: 0.45)]),
                                         Rig(.corvette, m, 2.1, .screw, speed: 15, turn: 1.4, gather: 3, hull: 1.4, worth: 2, sight: 360, guns: [quick, close, Gun(kind: .missile, range: 700, load: 34, shots: 2, speed: 80, spread: 0, power: 0.4)]),
                                         Rig(.seaDrone, m, 9.0, .screw, speed: 27, turn: 1.6, gather: 1.6, hull: 0.05, worth: 0.13, sight: 240, bomb: 0.6),
                                         Rig(.landingCraft, m, 4.4, .screw, speed: 13, turn: 1.3, gather: 2.5, hull: 1.2, worth: 1, sight: 300)],
                        fleets: [[Muster(rig: 0, count: 2, duty: .line, form: .ahead, gap: 1.9, name: "DESTROYERS"), Muster(rig: 1, count: 4, duty: .screen, form: .ring, gap: 105, name: "CORVETTES"),
                                  Muster(rig: 3, count: 5, duty: .carriers, form: .abreast, gap: 1.8, name: "TRANSPORTS")],
                                 [Muster(rig: 2, count: 13, duty: .strike, form: .abreast, gap: 2.6, name: "SWARM ONE"), Muster(rig: 2, count: 13, duty: .strike, form: .abreast, gap: 2.6, name: "SWARM TWO"),
                                  Muster(rig: 2, count: 13, duty: .strike, form: .abreast, gap: 2.6, name: "SWARM THREE"), Muster(rig: 2, count: 11, duty: .reserve, form: .abreast, gap: 2.6, name: "SWARM FOUR"),
                                  Muster(rig: 1, count: 2, duty: .line, form: .ahead, gap: 2, name: "CORVETTES")]],
                        life: 0.36, near: 380, forth: 130, sun: (0.16, 0.36), hail: 9999, deaf: 0.05, radio: true, heart: 0.6)
        }
    }
}
