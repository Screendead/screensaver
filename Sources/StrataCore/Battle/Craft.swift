import simd

/// Whatever men drive, push, ride in, fly or sail, as it is seen from straight above (Shaders/Battle/Craft.metal draws it, by these numbers).
package enum Craft: UInt32, CaseIterable, Codable {
    // Of wood, iron and muscle.
    case chariot, elephant, wagon, ram, siegeTower, ladder, ballista, onager, trebuchet, bombard, fieldGun, mortar
    // On wheels and tracks.
    case rhomboid, lightTank, mediumTank, heavyTank, halftrack, truck, howitzer, flak, battleTank, cagedTank, selfPropelledGun, troopCarrier, fightingVehicle, rocketTruck, missileTruck, jeep, robot, car, bus
    // In the air.
    case balloon, biplane, fighter, diveBomber, heavyBomber, transport, jet, strikeJet, strategicBomber, gunship, liftHelicopter, spyDrone, quadcopter, loiterer, missile
    // At sea.
    case galley, longship, cog, galleon, frigate, shipOfTheLine, dreadnought, battleship, cruiser, destroyer, torpedoBoat, submarine, carrier, landingCraft, missileDestroyer, corvette, supercarrier, seaDrone, dinghy

    package var rolls: Bool { (Craft.rhomboid.rawValue...Craft.bus.rawValue).contains(rawValue) }
    package var flies: Bool { (Craft.balloon.rawValue...Craft.missile.rawValue).contains(rawValue) }
    package var floats: Bool { rawValue >= Craft.galley.rawValue }

    /// From bow to stern (or wing tip to wing tip is `y`), in metres.
    package var size: SIMD2<Float> {
        switch self {
        case .chariot: return [4.2, 1.8]
        case .elephant: return [5.5, 2.4]
        case .wagon: return [6, 2]
        case .ram: return [9, 3.5]
        case .siegeTower: return [9, 7]
        case .ladder: return [8, 0.7]
        case .ballista: return [4, 3.2]
        case .onager: return [6, 3]
        case .trebuchet: return [16, 7]
        case .bombard: return [5, 1.8]
        case .fieldGun: return [4.5, 2]
        case .mortar: return [1.6, 1.2]
        case .rhomboid: return [8, 4.2]
        case .lightTank: return [5, 2.2]
        case .mediumTank: return [6.3, 2.9]
        case .heavyTank: return [7.4, 3.6]
        case .halftrack: return [6.2, 2.2]
        case .truck: return [7, 2.4]
        case .howitzer: return [7.5, 2.5]
        case .flak: return [6, 3]
        case .battleTank, .cagedTank: return [8, 3.7]
        case .selfPropelledGun: return [6.8, 3.3]
        case .troopCarrier: return [5.3, 2.8]
        case .fightingVehicle: return [6.6, 3.3]
        case .rocketTruck: return [8, 2.6]
        case .missileTruck: return [9.5, 3]
        case .jeep: return [4.6, 2.1]
        case .robot: return [1.8, 1.2]
        case .car: return [4.5, 1.8]
        case .bus: return [12, 2.5]
        case .balloon: return [25, 9]
        case .biplane: return [6, 8.5]
        case .fighter: return [9, 11]
        case .diveBomber: return [11, 13.8]
        case .heavyBomber: return [22.7, 31.6]
        case .transport: return [19.5, 29]
        case .jet: return [15, 10]
        case .strikeJet: return [16.3, 17.5]
        case .strategicBomber: return [48.5, 56.4]
        case .gunship: return [17.7, 14.6]
        case .liftHelicopter: return [19.8, 16.4]
        case .spyDrone: return [8.2, 14.8]
        case .quadcopter: return [0.5, 0.5]
        case .loiterer: return [3.5, 2.5]
        case .missile: return [5, 1.5]
        case .galley: return [37, 5.5]
        case .longship: return [28, 5]
        case .cog: return [24, 7.6]
        case .galleon: return [40, 11]
        case .frigate: return [47, 12]
        case .shipOfTheLine: return [57, 15.8]
        case .dreadnought: return [160, 25]
        case .battleship: return [251, 36]
        case .cruiser: return [185, 19]
        case .destroyer: return [115, 12]
        case .torpedoBoat: return [25, 6]
        case .submarine: return [73, 7]
        case .carrier: return [250, 33]
        case .landingCraft: return [11, 3.3]
        case .missileDestroyer: return [155, 20]
        case .corvette: return [90, 12]
        case .supercarrier: return [333, 77]
        case .seaDrone: return [5.5, 1.5]
        case .dinghy: return [5, 2.2]
        }
    }
}

/// One of them, where and as it is to be drawn (Piece in Shaders/Battle/Craft.metal).
package struct Piece {
    package var at: SIMD2<Float>
    /// The way its bow points, and its turret or its gun; under sail, the way the wind in its sails goes. Each turns as far as it can: a broadside gun no further than abeam.
    package var head: SIMD2<Float>, aim: SIMD2<Float>
    /// Units above the ground, which throws its shadow so far; and how many times its true size it is drawn.
    package var lift: Float = 0, scale: Float = 1
    /// How warm its engine and its guns are, 0 to 1: with none, its engine stands still, and its rotors with it. From 1 to 1.6 its guns run back, white hot, as they fire.
    /// How often whatever goes round in it has gone round: rotor, propeller, a stroke of its oars, the step of its beasts, a throw of its arm, which is loosed at every whole
    /// number and wound back before the next; its tracks move on by twice their own length, its wheels by once round. For the eye's sake no faster than two or three to a second for whoever looks on. How badly it is hurt: 1, a wreck.
    package var heat: Float = 0, beat: Float = 0, harm: Float = 0
    /// A side that is not in the fight makes it nobody's, and grey. flags, bits 0 to 7: a number of its own that stays with it, by which its coat or its paint differs from the next one's. Bit 8: a ship full of men, warm to the thermal sight.
    package var craft: UInt32, side: UInt32, flags: UInt32 = 0

    package init(_ craft: Craft, side: Int, at: SIMD2<Float>, head: SIMD2<Float>, aim: SIMD2<Float>? = nil, lift: Float = 0, scale: Float = 1, heat: Float = 0, beat: Float = 0, harm: Float = 0) {
        (self.craft, self.side, self.at, self.head, self.aim) = (craft.rawValue, UInt32(side), at, head, aim ?? head)
        (self.lift, self.scale, self.heat, self.beat, self.harm) = (lift, scale, heat, beat, harm)
    }
}
