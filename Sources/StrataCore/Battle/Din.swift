import simd

/// What there is to hear of one tick of a fight. Whoever fights only says what makes a noise, where and how much; what it sounds like is Sources/Strata/Sound's business,
/// which knows the age and makes a horn, an engine or a machine gun the one that age had.
package struct Din {
    package enum Sound: Int, CaseIterable {
        // Once each. Men: a shout of command or of rage, a cry, a cough in the dark. Hand to hand: iron on iron and on wood; a body or a load coming down.
        case shout, scream, cough, clash, thud
        // Word given: `whose` house gives it, in its own call. A flare goes up; a field telephone rings; a wireless speaks, without words.
        case horn, trumpet, drum, whistle, bell, flare, telephone, radio
        // Beasts.
        case neigh, elephant, dog
        // Thrown: arrows as they leave the string; and as they come down, wherever that is; stones slung; an engine's arm let go (power: 0.3 a ballista, 1 a
        // trebuchet); what a stone or a ram does to a wall, a hull, a house.
        case arrows, arrowfall, stone, catapult, crash
        // Fired: a round from each. `gun` is a howitzer or a ship's or a tank's gun, `cannon` one of black powder; `launch` a rocket or a missile leaving.
        case musket, rifle, automatic, suppressed, cannon, gun, mortar, launch
        // Coming down: a shell on its way, said about a second before it bursts; a shell's burst; a bomb's; a charge on a door or a wall; a stun grenade;
        // a magazine going up; something heavy into water.
        case incoming, blast, bomb, breach, flashbang, magazine, splash
        // On and on: said anew every tick for as long as it lasts. Men: the roar of those who fight (power: 0 a murmur, 1 a charge), cheering, the cries of a rout,
        // feet (power: how well in step), spades.
        case crowd, cheer, rout, march, digging
        // Beasts, wood and rope: hooves (power: 0.3 a trot, 1 a gallop), wheels of wood, a windlass or a capstan turned, timbers that work, oars.
        case hooves, wheels, windlass, timber, oars
        // Engines (power: how hard they work): a vehicle's, its tracks, propellers (`many` engines), jets, rotors, small electric drones.
        case engine, tracks, propeller, jet, rotor, drone
        // The place itself.
        case sea, water, wind, rain, fire, crickets, siren
        package var lasts: Bool { rawValue >= Sound.crowd.rawValue }
    }
    /// `at`: across the field and down it, each 0 to 1. `power`: 0 to 1, how loud it is close by. `many`: how many of them sound as one. `whose`: the house that
    /// calls, for a call; for what is fired, the battery it stands in or the man who holds it, a number of its own above 0, for all its shots sound alike (`power`: 1 a great gun, half a light one);
    /// for something that goes on and moves, a number of its own above 0 if it is to be heard apart from the others of its kind, as an aircraft is.
    /// `moment`: when in the tick it is seen to happen, 0 to 1, or above 1 in a tick that is still to come, for what must be heard in the very frame it is seen in; below 0 if nobody knows.
    /// `size`: of a burst, how large it is drawn, in points of the field: it is as loud and as long as it is large. 0 if nobody knows.
    /// `flight`: of arrows, how many ticks they are in the air. 0 if nobody knows.
    package struct Noise {
        package var sound: Sound, at: SIMD2<Float>, power: Float, many: Float, whose: Int, moment: Float, size: Float, flight: Float
        package init(sound: Sound, at: SIMD2<Float>, power: Float = 1, many: Float = 1, whose: Int = 0, moment: Float = -1, size: Float = 0, flight: Float = 0) {
            (self.sound, self.at, self.power, self.many, self.whose, self.moment, self.size, self.flight) = (sound, at, power, many, whose, moment, size, flight)
        }
    }
    package var noises: [Noise] = []
    /// Whether, of those who fire small arms, as many as are to be heard one by one are told of one by one, each at his own moment and place: then what is said of many is for their volleys alone.
    package var singles = false
    package init() {}
    package mutating func add(_ s: Sound, at: SIMD2<Float>, power: Float = 1, many: Float = 1, whose: Int = 0, moment: Float = -1, size: Float = 0, flight: Float = 0) {
        noises.append(Noise(sound: s, at: at, power: power, many: many, whose: whose, moment: moment, size: size, flight: flight))
    }
}
