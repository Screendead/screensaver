import simd

/// What there is to hear of one tick of a fight. Whoever fights only says what makes a noise, where and how much; what it sounds like is Sources/Strata/Sound's business.
package struct Din {
    package enum Sound: Int, CaseIterable {
        // Once each.
        case shout, scream, clash, thud, horn, trumpet, drum, whistle, bell
        case arrows, stone, crash, musket, rifle, automatic, cannon, gun, mortar, launch, incoming, blast, bomb, breach, splash, radio
        // On and on: said anew every tick for as long as it lasts.
        case crowd, march, hooves, wheels, digging, engine, tracks, propeller, jet, rotor, drone, oars, sea, wind, fire, crickets, siren
        package var lasts: Bool { rawValue >= Sound.crowd.rawValue }
    }
    /// `at`: across the field and down it, each 0 to 1. `power`: 0 to 1, how loud it is close by. `many`: how many of them sound as one.
    package struct Noise {
        package var sound: Sound, at: SIMD2<Float>, power: Float, many: Float
    }
    package var noises: [Noise] = []
    package init() {}
    package mutating func add(_ s: Sound, at: SIMD2<Float>, power: Float = 1, many: Float = 1) { noises.append(Noise(sound: s, at: at, power: power, many: many)) }
}
