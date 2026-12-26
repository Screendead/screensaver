import Foundation
import simd

/// Everything the synth can make, by the part of it that makes it. The score turns what a fight says (Din.Sound) into these.
enum Voice: Int32, CaseIterable {
    // Single blows, shots and bursts (Hit).
    case clink, knock, thud, drum, bell, gong, flare, squelch, twang, pebble, catapult, crash, plates
    case musket, rifle, round, suppressed, cannon, gun, mortar, launch, incoming, blast, bomb, breach, flashbang, magazine, splash
    // Blown (Tone).
    case horn, trumpet, whistle
    // Throats (Vox).
    case shout, scream, cough, neigh, elephant, dog, radio
    // Noise that never holds still (Wash).
    case crowd, cheer, rout, wind, sea, water, rain, hiss, blaze
    // A great many small sounds (Grains).
    case melee, musketry, rifles, rattle, cannonade, strings, patter, stones, falls, hooves, harness, march, digging, wheels, windlass, timber, oars, clatter, squeal, crackle
    // What goes round (Motor).
    case engine, propeller, jet, rotor, drone, siren
    // Crickets (Chirp).
    case crickets
}
extension Voice {
    /// What is big enough to be seen from far above and heard by itself: a gun, a burst.
    var big: Bool { rawValue >= Voice.catapult.rawValue && rawValue <= Voice.splash.rawValue && self != .musket && self != .rifle && self != .round && self != .suppressed }
}

/// A recipe's own dice, so that no two shots are the same shot.
struct Luck {
    var s: UInt32
    init(_ seed: UInt32) { s = seed &* 2_654_435_761 | 1 }
    /// About 1, by `spread` either way.
    mutating func v(_ spread: Float) -> Float { 1 + spread * noise(&s) }
    /// 0 to 1.
    mutating func u() -> Float { chance(&s) }
}

/// How a single sound sits in the place: how much the ground answers it, how much of that as single echoes, whether anything ducks it, how far it makes the
/// rest duck and for how long, and how badly it deafens.
struct Manner { var wet: Float = 1, echo: Float = 0, over = false, duck: Float = 1, ducks: Float = 0, stun: Float = 0 }

extension Hit {
    mutating func crack(_ level: Float, _ seconds: Float, above hz: Float) { (crack, crackFall, crackEdge) = (level, dying(seconds), pole(hz)); live(seconds) }
    mutating func boom(_ level: Float, from: Float, to: Float, _ seconds: Float, glide: Float, drive d: Float = 0) {
        (boom, pitch, pitchEnd, boomFall, pitchFall, drive) = (level, from / Synth.rate, to / Synth.rate, dying(seconds), dying(glide), d)
        live(seconds)
    }
    /// `level` is about what it measures once its filter has come down to `to`.
    mutating func body(_ level: Float, from: Float, to: Float, _ seconds: Float, rise r: Float = 0.0004, glide: Float = 0.05, q k: Float = 0.7, band b: Float = 0) {
        (body, cut, cutEnd, fall, rise, cutFall, q, band) = (level * 3 / sqrt(sqrt(from * to) / 24000), from, to, dying(seconds), 1 - dying(r), pow(dying(glide), Float(Synth.block)), k, b)
        if b > 0 { body *= 1 + b * (0.6 / k - 0.4) }
        live(seconds + r)
    }
    mutating func tail(_ level: Float, below hz: Float, _ seconds: Float, rise r: Float = 0.02) {
        (tail, tailCut, tailFall, tailRise) = (level * 2.4 / sqrt(hz / 24000), pole(hz), dying(seconds), 1 - dying(r))
        live(seconds)
    }
    /// `each` a second at first, none after about `over`.
    mutating func debris(_ level: Float, after: Float, each: Float, over: Float, about hz: Float, q k: Float = 1.2, tick: Float = 0.02) {
        (debris, debrisIn, debrisOdds, debrisFall, tickFall) = (level * 6, Int(after * Synth.rate), each / Synth.rate, pow(dying(over), Float(Synth.block)), dying(tick))
        clod.tune(hz, k, Synth.rate)
        live(after + over)
    }

    /// What `voice` is, in the age `era`, at `p` of its full weight.
    mutating func make(_ voice: Voice, era: Int, power p: Float, _ l: inout Luck) -> Manner {
        var m = Manner()
        switch voice {
        case .clink:
            // Bronze is soft and dull, iron rings, steel plate rings longest. Four blows in ten land on wood or leather instead.
            let (low, high, long): (Float, Float, Float) = era == 0 ? (700, 2600, 0.035) : era == 1 ? (1300, 4600, 0.06) : era == 2 ? (1800, 7000, 0.11) : (1500, 5200, 0.05)
            if l.u() < 0.4 {
                boom(0.5, from: 240 * l.v(0.3), to: 150, 0.06, glide: 0.02)
                body(0.25, from: 1800, to: 500, 0.04, band: 0.4)
            } else {
                for k in 0..<5 { ring(k, low * pow(high / low, l.u()), long * (0.4 + l.u()), 0.22 * (0.4 + l.u())) }
                body(0.2, from: 6000, to: 3000, 0.012, band: 0.7)
                live(long * 1.6)
            }
            m.wet = 0.6
        case .knock:
            boom(0.6, from: 210 * l.v(0.3), to: 130, 0.07, glide: 0.02, drive: 1)
            for k in 0..<3 { ring(k, 300 * pow(4, l.u()), 0.04, 0.12) }
            body(0.2, from: 1500, to: 400, 0.03)
        case .thud:
            boom(0.7, from: 120 * l.v(0.2), to: 58, 0.13, glide: 0.04, drive: 1.5)
            body(0.3, from: 700, to: 180, 0.09)
        case .drum:
            // A side drum with snares from the age of powder on; before that a deep one of hide over wood or bronze.
            let f = (era >= 3 ? 172 : 96) * l.v(0.03), long: Float = era >= 3 ? 0.14 : 0.3
            let modes = SIMD4<Float>(1, 1.59, 2.14, 2.3), loud = SIMD4<Float>(0.5, 0.3, 0.2, 0.15)
            for k in 0..<4 { ring(k, f * modes[k], long / (1 + 0.6 * Float(k)), loud[k] * (0.6 + 0.4 * p)) }
            if era >= 3 { body(0.35 * (0.5 + 0.5 * p), from: 5200, to: 2600, 0.13, q: 0.8, band: 0.55) } else { body(0.2, from: 900, to: 300, 0.05) }
            live(long)
            m.echo = 0.3
        case .bell:
            // A bell's partials: hum, prime, tierce, quint, nominal and two above. A ship's is small and high; a town's alarm bell is not.
            let f = (p > 0.6 ? 392 : 1050) * l.v(0.02), long: Float = p > 0.6 ? 4.5 : 1.8
            let partials = SIMD8<Float>(0.5, 1, 1.2, 1.5, 2, 3.01, 4.1, 0), lasts = SIMD8<Float>(1.3, 1, 0.75, 0.5, 0.6, 0.3, 0.2, 0), loud = SIMD8<Float>(0.2, 0.36, 0.26, 0.13, 0.34, 0.12, 0.08, 0)
            for k in 0..<7 { ring(k, f * partials[k], long * lasts[k], loud[k]) }
            body(0.25, from: 5000, to: 1800, 0.02, band: 0.5)
            live(long * 1.2)
            m.echo = 0.3
        case .gong:
            // One stroke of a telephone's ringer on one of its two gongs.
            let f: Float = p > 0.5 ? 1640 : 1370
            ring(0, f, 0.11, 0.4); ring(1, f * 2.71, 0.05, 0.2); ring(2, f * 5.2, 0.03, 0.1)
            live(0.14)
            m.wet = 0.3
        case .flare:
            boom(0.5, from: 320, to: 170, 0.07, glide: 0.03)
            body(0.16, from: 2600, to: 4200, 2.2, rise: 0.12, glide: 0.6, q: 1.4, band: 0.8)
            debris(0.08, after: 0.2, each: 220, over: 2, about: 5200, q: 2, tick: 0.004)
        case .squelch:
            body(0.3, from: 3200, to: 2400, 0.09, q: 1, band: 0.6)
            m.wet = 0.2
        case .twang:
            for k in 0..<3 { ring(k, 110 * pow(2.6, l.u()), 0.09 * l.v(0.4), 0.3) }
            body(0.15, from: 2400, to: 900, 0.015, band: 0.5)
            live(0.15)
            m.wet = 0.5
        case .pebble:
            for k in 0..<3 { ring(k, 330 * pow(3.5, l.u()), 0.03 * l.v(0.4), 0.3) }
            body(0.25, from: 4000, to: 1500, 0.01, band: 0.6)
            live(0.06)
        case .catapult:
            // A ballista's twang; an onager's arm on its beam; a trebuchet's long creak and swing, and the weight coming to rest.
            if p < 0.5 {
                for k in 0..<4 { ring(k, 85 * pow(3.2, l.u()), 0.28 * l.v(0.3), 0.3) }
                body(0.3, from: 3000, to: 700, 0.05, band: 0.4)
            } else {
                body(0.5 * p, from: 260, to: 950, 0.9 * p, rise: 0.3 * p, glide: 0.5, q: 1.1, band: 0.7)
                boom(0.9 * p, from: 105 * l.v(0.15), to: 52, 0.3, glide: 0.1, drive: 2)
                for k in 0..<5 { ring(k, 140 * pow(5, l.u()), 0.12 * l.v(0.5), 0.14) }
            }
            m.echo = 0.4
        case .crash, .plates:
            // Stone into masonry or timber, or one hull into another: the blow, what it splinters, and the rubble after it.
            boom(0.9, from: 150 * l.v(0.2), to: 62, 0.22, glide: 0.07, drive: 2.5)
            body(0.8, from: 2400, to: 320, 0.4, glide: 0.08, band: 0.2)
            for k in 0..<6 { ring(k, 170 * pow(6, l.u()), 0.1 * (0.5 + l.u()), 0.12) }
            debris(0.5, after: 0.08, each: 900, over: 1.3, about: 650 * l.v(0.3), q: 1, tick: 0.03)
            tail(0.3, below: 160, 0.9)
            m.echo = 0.7
        case .musket:
            // Black powder: more thump than crack, and a ball slower than sound.
            crack(0.45, 0.012 * l.v(0.3), above: 1400)
            boom(0.55, from: 170 * l.v(0.15), to: 82, 0.13, glide: 0.05, drive: 1.5)
            body(0.55, from: 1700 * l.v(0.2), to: 480, 0.2 * l.v(0.25), glide: 0.03, band: 0.25)
            tail(0.2, below: 190, 0.55)
            m.echo = 0.55
        case .rifle:
            // Smokeless powder and a bullet faster than sound: the crack first.
            let old: Float = era <= 5 ? 1 : 0
            crack(0.9, 0.006 * l.v(0.3), above: 2400 + 900 * (1 - old))
            boom(0.3 + 0.15 * old, from: (230 - 40 * old) * l.v(0.1), to: 115, 0.07, glide: 0.03, drive: 1)
            body(0.6, from: 3600 - 800 * old, to: 950 - 250 * old, 0.13 * l.v(0.2), glide: 0.025, band: 0.35)
            tail(0.12, below: 260, 0.4)
            m.echo = 0.6
        case .round:
            // One round of many: drier than a single shot. `p` is its bore, from a light machine gun's to an autocannon's.
            crack(0.7, 0.005, above: 2600 - 1200 * p)
            boom(0.3 + 0.4 * p, from: (250 - 110 * p) * l.v(0.04), to: 120 - 50 * p, 0.05 + 0.06 * p, glide: 0.025, drive: 1 + p)
            body(0.5, from: 3200 - 1400 * p, to: 1000 - 500 * p, (0.07 + 0.07 * p) * l.v(0.1), glide: 0.02, band: 0.35)
            m.echo = 0.5
        case .suppressed:
            // No blast: the action, and gas let out slowly.
            body(0.16, from: 3400, to: 1500, 0.045, rise: 0.002, q: 1, band: 0.8)
            ring(0, 2300 * l.v(0.1), 0.02, 0.05); ring(1, 3700 * l.v(0.1), 0.012, 0.04)
            boom(0.06, from: 190, to: 140, 0.03, glide: 0.02)
            m.wet = 0.5
        case .cannon:
            crack(0.55, 0.02 * l.v(0.3), above: 800)
            boom(1, from: 96 * l.v(0.12), to: 41, 0.6 * l.v(0.15), glide: 0.22, drive: 3)
            body(0.85, from: 1100 * l.v(0.2), to: 210, 0.5, glide: 0.07, band: 0.12)
            tail(0.55, below: 120, 2.4 * l.v(0.2))
            m.echo = 0.9
        case .gun:
            // A howitzer, a ship's gun, a tank's: `p` is its weight. Sharper than a cannon, and it rolls longer.
            crack(0.85, 0.014 * l.v(0.3), above: 1900 - 900 * p)
            boom(0.8 + 0.4 * p, from: (125 - 30 * p) * l.v(0.1), to: 44 - 10 * p, 0.45 + 0.5 * p, glide: 0.2, drive: 3.5)
            body(0.95, from: 2400, to: 290 - 90 * p, 0.4 + 0.3 * p, glide: 0.06, band: 0.12)
            tail(0.5 + 0.4 * p, below: 130, 2.2 + 2 * p)
            (m.echo, m.duck, m.ducks) = (1, 1 - 0.3 * p, 0.2)
        case .mortar:
            // A bomb dropped down a tube: hollow, with the tube's own note.
            boom(0.75, from: 205 * l.v(0.08), to: 118, 0.13, glide: 0.04, drive: 1)
            body(0.4, from: 900, to: 320, 0.16, band: 0.5)
            ring(0, 470 * l.v(0.05), 0.1, 0.07); ring(1, 1130 * l.v(0.05), 0.07, 0.04)
            m.echo = 0.5
        case .launch:
            // A rocket lights and goes: a bang, then a roar that climbs as it leaves.
            crack(0.3, 0.03, above: 1500)
            body(0.75, from: 520 * l.v(0.2), to: 2100, 1.5 * l.v(0.2), rise: 0.07, glide: 0.5, q: 0.9, band: 0.5)
            tail(0.4, below: 260, 1.3, rise: 0.05)
            m.echo = 0.5
        case .incoming:
            // A shell on its way down: a rush that grows and falls in pitch, and stops where the burst begins. `p` is how long it is heard, in seconds.
            body(0.34, from: 2900 * l.v(0.35), to: 620 * l.v(0.25), 3, rise: (0.3 + 0.3 * l.u()) * p, glide: (0.6 + 0.6 * l.u()) * p, q: 2.4 + 1.6 * l.u(), band: 0.92)
            left = Int(p * Synth.rate)
            m.wet = 0.4
        case .blast:
            // A shell bursts: `p` is its size. Then the earth it threw comes down.
            crack(1, 0.012 * l.v(0.3), above: 1300)
            boom(0.9, from: (140 - 30 * p) * l.v(0.12), to: 46, 0.42 + 0.2 * p, glide: 0.15, drive: 3)
            body(1.05, from: 3400, to: 300 - 60 * p, 0.5 + 0.2 * p, glide: 0.035, band: 0.1)
            tail(0.55, below: 150, 2 + p)
            debris(0.35, after: 0.3 + 0.2 * l.u(), each: 420, over: 1.3, about: 480 * l.v(0.3), q: 1.1, tick: 0.022)
            (m.echo, m.duck, m.ducks) = (1, 1 - 0.25 * p, 0.25)
        case .bomb:
            crack(0.8, 0.02, above: 900)
            boom(1.2, from: 92 * l.v(0.1), to: 30, 1, glide: 0.3, drive: 4)
            body(1.2, from: 2200, to: 180, 0.95, glide: 0.07, band: 0.08)
            tail(0.9, below: 105, 3.8)
            debris(0.5, after: 0.45, each: 520, over: 2, about: 380, q: 1, tick: 0.03)
            (m.echo, m.duck, m.ducks) = (1, 0.5, 0.5)
        case .breach:
            // A charge on a door, close by: hard and dry, and the door in pieces.
            crack(1.2, 0.008, above: 3000)
            boom(0.8, from: 160, to: 60, 0.2, glide: 0.06, drive: 3)
            body(1, from: 5200, to: 520, 0.26, glide: 0.03, band: 0.2)
            debris(0.55, after: 0.05, each: 1100, over: 0.7, about: 1700 * l.v(0.2), q: 2, tick: 0.012)
            tail(0.3, below: 170, 0.9)
            (m.echo, m.duck, m.ducks) = (0.8, 0.45, 0.4)
        case .flashbang:
            crack(1.4, 0.01, above: 3400)
            boom(0.5, from: 310, to: 180, 0.05, glide: 0.02, drive: 2)
            body(1, from: 6500, to: 1500, 0.13, glide: 0.03, band: 0.3)
            (m.echo, m.stun, m.over) = (0.6, 1, true)
        case .magazine:
            // Powder by the ton: everything else stops to listen.
            crack(1, 0.03, above: 700)
            boom(1.4, from: 72, to: 24, 1.8, glide: 0.5, drive: 5)
            body(1.4, from: 2600, to: 150, 1.9, glide: 0.25, band: 0.06)
            tail(1.3, below: 92, 5.5)
            debris(0.8, after: 0.7, each: 700, over: 3.2, about: 420, q: 0.9, tick: 0.035)
            (m.echo, m.duck, m.ducks, m.over) = (1, 0.22, 1.6, true)
        case .splash:
            // Into water: the plunge, the column of spray, and its fall.
            boom(0.5 * p, from: 210 * l.v(0.2), to: 88, 0.14, glide: 0.05, drive: 1)
            body(0.5 * p, from: 1300, to: 3600, 0.85, rise: 0.05, glide: 0.4, q: 0.8, band: 0.6)
            debris(0.3 * p, after: 0.35, each: 1500, over: 1.1, about: 2600, q: 1, tick: 0.006)
        default: break
        }
        return m
    }
}

extension Tone {
    /// Eight calls, one a house: which of an instrument's four notes, for how many beats, and how many notes there are. (No tables: this runs where nothing may be allocated.)
    static func call(_ house: Int) -> (SIMD8<Int32>, SIMD8<Float>, Int) {
        switch house {
        case 0: return (SIMD8(0, 0, 2, 0, 0, 0, 0, 0), SIMD8(1, 1, 2, 0, 0, 0, 0, 0), 3)
        case 1: return (SIMD8(1, 1, 1, 3, 0, 0, 0, 0), SIMD8(0.5, 0.5, 0.5, 2, 0, 0, 0, 0), 4)
        case 2: return (SIMD8(2, 0, 2, 0, 0, 0, 0, 0), SIMD8(1.5, 0.5, 2, 0, 0, 0, 0, 0), 3)
        case 3: return (SIMD8(0, 1, 2, 3, 0, 0, 0, 0), SIMD8(0.5, 0.5, 0.5, 1.5, 0, 0, 0, 0), 4)
        case 4: return (SIMD8(3, 2, 1, 0, 0, 0, 0, 0), SIMD8(1, 1, 1, 2, 0, 0, 0, 0), 4)
        case 5: return (SIMD8(1, 1, 2, 1, 0, 0, 0, 0), SIMD8(2, 0.5, 0.5, 2, 0, 0, 0, 0), 4)
        case 6: return (SIMD8(0, 0, 0, 2, 2, 0, 0, 0), SIMD8(0.34, 0.33, 0.33, 1, 1, 0, 0, 0), 5)
        default: return (SIMD8(2, 3, 2, 0, 0, 0, 0, 0), SIMD8(1, 0.5, 0.5, 2, 0, 0, 0, 0), 4)
        }
    }
    mutating func make(_ voice: Voice, era: Int, whose: Int, power p: Float, _ l: inout Luck) -> Manner {
        let house = ((whose % 8) + 8) % 8, (which, beats, length) = Tone.call(house)
        switch voice {
        case .whistle:
            // An officer's whistle: as many short pips as his house has, then a long one.
            let f = (2850 + 55 * Float(house)) * l.v(0.01)
            var at: Float = 0
            for _ in 0..<(house % 3) { add(f, at: at, for: 0.13); at += 0.2 }
            add(f, at: at, for: 0.75 * l.v(0.2))
            (level, pea, breath, waver, depth, attack, release, scoop) = (0.16, 0.55, 0.08, 38 * l.v(0.1), 0.012, 0.006, 0.002, 0.97)
        case .horn:
            // A horn of horn, shell or wood: one note or two, long, breathy, never quite in tune. Each house's stands a little higher than the last.
            let root = (era == 0 ? 128 : era == 2 ? 164 : 146) * pow(2, Float(house) / 14) * l.v(0.012), notes = SIMD4<Float>(1, 1.5, 1, 1.5), beat = 0.62 * l.v(0.08)
            var at: Float = 0
            for k in 0..<length { add(root * notes[Int(which[k])], at: at, for: beats[k] * beat * 0.9); at += beats[k] * beat }
            (level, bright, breath, waver, depth, attack, release, scoop, bellHz, sag, stray) = (0.3, 2.6, 0.14, 4.2, 0.006, 0.0007, 0.0003, 0.93, 520, 0.94, 0.011)
        default:
            // Brass, which has only the notes of its own length: a legion's, a herald's, a cavalry trumpet, a bugle.
            let tube = (era <= 1 ? 76 : era == 2 ? 98 : 131) * pow(2, Float(house) / 24) * l.v(0.006), notes = SIMD4<Float>(3, 4, 5, 6), beat = (era <= 2 ? 0.42 : 0.27) * l.v(0.06)
            var at: Float = 0
            for k in 0..<length { add(tube * notes[Int(which[k])], at: at, for: beats[k] * beat * 0.86); at += beats[k] * beat }
            (level, bright, breath, waver, depth, attack, release, scoop, bellHz) = (0.22, era <= 1 ? 5 : 8, 0.05, 5.5, 0.004, 0.003, 0.0012, 0.965, era <= 1 ? 900 : 1350)
        }
        level *= 0.5 + 0.5 * p
        return Manner(wet: 0.7, echo: 0.35)
    }
}

extension Vox {
    /// Six shapes of an open mouth: the two resonances of a, o, e, u, i and one between.
    static func mouth(_ luck: Float) -> (Float, Float) {
        switch Int(luck * 5.99) {
        case 0: return (730, 1090)
        case 1: return (570, 840)
        case 2: return (530, 1840)
        case 3: return (300, 870)
        case 4: return (270, 2290)
        default: return (660, 1700)
        }
    }
    mutating func make(_ voice: Voice, era: Int, power p: Float, _ l: inout Luck) -> Manner {
        var m = Manner(wet: 0.8)
        switch voice {
        case .shout:
            // A man who shouts: one syllable of rage, two of command, or a cheer of his own. No words.
            let f = (150 + 110 * l.u()) * (0.9 + 0.3 * p), kind = l.u()
            if kind < 0.45 { say(at: 0, for: 0.34 * l.v(0.3), pitch: (f * 1.25, f * 0.9), mouth: (720, 1180), to: (600, 950), breath: 0.12) }
            else if kind < 0.8 {
                say(at: 0, for: 0.16 * l.v(0.2), pitch: (f, f * 1.1), mouth: Vox.mouth(l.u()), loud: 0.7)
                say(at: 0.2, for: 0.42 * l.v(0.3), pitch: (f * 1.35, f * 0.95), mouth: (700, 1150), to: (640, 1000))
            } else {
                say(at: 0, for: 0.14, pitch: (f, f * 1.05), mouth: (380, 900), loud: 0.6)
                say(at: 0.15, for: 0.55 * l.v(0.3), pitch: (f * 1.3, f * 1.1), mouth: (720, 1250), to: (680, 1100))
            }
            (level, hoarse, jitter, edge, arc) = (0.34, 0.4 + 0.3 * l.u(), 0.06, 0.18 + 0.12 * l.u(), -0.08 + 0.32 * l.u())
        case .scream:
            // A cry of pain or fear: high, hoarse, and not long.
            let f = (330 + 170 * l.u())
            say(at: 0, for: 0.55 * l.v(0.4), pitch: (f * 1.15, f * 0.8), mouth: (900, 1550), to: (780, 1300), breath: 0.25)
            (level, hoarse, jitter, edge, arc) = (0.3, 0.8, 0.09, 0.3, 0.15)
        case .cough:
            for k in 0..<(l.u() < 0.5 ? 2 : 3) { say(at: Float(k) * 0.19, for: 0.09, pitch: (110, 90), mouth: (850, 1700), to: (520, 1250), loud: k == 0 ? 1 : 0.7, breath: 0.92) }
            (level, attack, release, m.wet) = (0.22, 0.02, 0.004, 0.5)
        case .neigh:
            // A horse: up, a long shaking fall, and a blow of breath at the end.
            let f = 1500 * l.v(0.15)
            say(at: 0, for: 0.22, pitch: (f * 0.8, f * 1.45), mouth: (1300, 2700), loud: 0.8)
            say(at: 0.22, for: 0.5 * l.v(0.2), pitch: (f * 1.45, f * 0.9), mouth: (1400, 2900), to: (1100, 2400))
            say(at: 0.72, for: 0.45 * l.v(0.2), pitch: (f * 0.9, f * 0.36), mouth: (1100, 2400), to: (800, 1900), loud: 0.7, breath: 0.3)
            (level, hoarse, tremble, trembles, third, edge, release) = (0.3, 0.45, 11.5 * l.v(0.1), 0.075, 4200, 0.5, 0.0006)
        case .elephant:
            let f = 520 * l.v(0.12)
            say(at: 0, for: 0.3, pitch: (f * 0.75, f * 1.2), mouth: (650, 1500), to: (820, 1700))
            say(at: 0.3, for: 0.8 * l.v(0.25), pitch: (f * 1.2, f * 0.8), mouth: (820, 1700), to: (600, 1350), breath: 0.15)
            (level, hoarse, tremble, trembles, jitter, edge, third) = (0.6, 0.9, 27, 0.035, 0.06, 0.6, 3100)
        case .dog:
            let f = 440 * l.v(0.25), barks = 2 + Int(l.u() * 2.99)
            var at: Float = 0
            for _ in 0..<barks { say(at: at, for: 0.1 * l.v(0.2), pitch: (f * 1.2, f * 0.75), mouth: (950, 1900), to: (600, 1300), breath: 0.2); at += 0.26 * l.v(0.3) }
            (level, hoarse, edge, attack, release) = (0.3, 0.6, 0.35, 0.02, 0.004)
        default:
            // A voice on the wireless: five to eight syllables in the rhythm of a report, and no word of it to be understood.
            let f = 105 + 55 * l.u(), count = 5 + Int(l.u() * 3.99)
            var at: Float = 0.06
            for k in 0..<count {
                let long = (0.08 + 0.14 * l.u()), a = Vox.mouth(l.u()), b = Vox.mouth(l.u()), pitch = f * l.v(0.1) * (k == count - 1 ? 0.85 : 1)
                say(at: at, for: long, pitch: (pitch * l.v(0.08), pitch), mouth: a, to: b, loud: 0.6 + 0.4 * l.u(), breath: l.u() < 0.25 ? 0.7 : 0.1)
                at += long + (l.u() < 0.3 ? 0.12 : 0.03)
            }
            (level, radio, jitter, m.wet) = (0.34, true, 0.02, 0.15)
        }
        return m
    }
}

extension Wash {
    mutating func make(_ voice: Voice, era: Int) {
        switch voice {
        case .crowd:
            // Thousands of men's throats: where an open mouth resonates, with what lies under it, and now and then one man above the rest.
            (hz, stray, q, gain, lift) = (SIMD4<Float>(640, 1120, 2450, 0), SIMD4<Float>(0.25, 0.22, 0.12, 0), SIMD4<Float>(2.2, 2.8, 3.4, 1), SIMD4<Float>(1, 0.72, 0.2, 0), 0.4)
            (restless, low, lowCut, swell, moody, voices, deep, high, often, long, sung) = (0.008, 2, pole(170), 0.4, 0.004, 4, 130, 290, 0.008, 260, 0.45)
        case .cheer:
            (hz, stray, q, gain, lift) = (SIMD4<Float>(760, 1450, 2700, 0), SIMD4<Float>(0.2, 0.25, 0.12, 0), SIMD4<Float>(2.2, 2.6, 3.2, 1), SIMD4<Float>(1, 0.8, 0.28, 0), 0.15)
            (restless, low, lowCut, swell, moody, voices, deep, high, often, long, sung) = (0.01, 1.5, pole(200), 0.75, 0.0025, 4, 170, 340, 0.012, 420, 0.6)
        case .rout:
            // Men who run and cry out: higher, thinner, and each for himself.
            (hz, stray, q, gain, lift) = (SIMD4<Float>(900, 1650, 2900, 0), SIMD4<Float>(0.35, 0.3, 0.15, 0), SIMD4<Float>(2.4, 2.8, 3.2, 1), SIMD4<Float>(1, 0.8, 0.3, 0), 0.1)
            (restless, low, lowCut, swell, moody, voices, deep, high, often, long, sung) = (0.02, 1, pole(200), 0.55, 0.008, 4, 300, 620, 0.02, 190, 0.7)
        case .wind:
            (hz, stray, q, gain, lift) = (SIMD4<Float>(330, 880, 2100, 0), SIMD4<Float>(0.9, 0.9, 0.6, 0), SIMD4<Float>(1.3, 1.6, 1.2, 1), SIMD4<Float>(1, 0.45, 0.1, 0), 0.5)
            (restless, low, lowCut, swell, moody) = (0.002, 1.5, pole(110), 0.7, 0.0015)
        case .sea:
            // Swell against hulls and a shore: each wave a slow rise and a slower hiss.
            (hz, stray, q, gain, lift) = (SIMD4<Float>(420, 1500, 3800, 0), SIMD4<Float>(0.5, 0.5, 0.4, 0), SIMD4<Float>(0.7, 0.8, 1, 1), SIMD4<Float>(1, 0.55, 0.22, 0), 0.3)
            (restless, low, lowCut, swell, moody) = (0.0015, 7, pole(110), 0.9, 0.0006)
        case .water:
            (tilt, hz, stray, q, gain) = (0.3, SIMD4<Float>(1700, 3300, 6100, 0), SIMD4<Float>(0.35, 0.3, 0.3, 0), SIMD4<Float>(1.2, 1.4, 1.6, 1), SIMD4<Float>(0.7, 0.55, 0.3, 0))
            (restless, swell, moody) = (0.05, 0.25, 0.01)
        case .rain:
            (tilt, hz, stray, q, gain) = (0, SIMD4<Float>(2400, 5200, 9000, 0), SIMD4<Float>(0.15, 0.15, 0.1, 0), SIMD4<Float>(0.8, 0.9, 1, 1), SIMD4<Float>(0.6, 0.6, 0.4, 0))
            (restless, swell, moody) = (0.004, 0.25, 0.002)
        case .hiss:
            // Arrows in the air.
            (tilt, hz, stray, q, gain) = (0, SIMD4<Float>(3400, 5800, 8800, 0), SIMD4<Float>(0.5, 0.5, 0.3, 0), SIMD4<Float>(1.3, 1.4, 1.3, 1), SIMD4<Float>(0.6, 0.7, 0.5, 0))
            (restless, swell, moody) = (0.05, 0.9, 0.03)
        default:
            // A fire's low roar; its crackle is grains.
            (hz, stray, q, gain) = (SIMD4<Float>(240, 640, 1500, 0), SIMD4<Float>(0.5, 0.5, 0.4, 0), SIMD4<Float>(1, 1.2, 1.2, 1), SIMD4<Float>(1, 0.4, 0.12, 0))
            (restless, low, lowCut, swell, moody) = (0.03, 6, pole(120), 0.5, 0.02)
        }
    }
}

extension Grains {
    mutating func make(_ voice: Voice, era: Int, _ l: inout Luck) {
        switch voice {
        case .melee:
            // Thousands of small bright blows over a dull shove.
            (lowest, highest, rings) = era == 0 ? (650, 2700, 0.035) : era == 1 ? (1200, 4800, 0.055) : era == 2 ? (1700, 7200, 0.1) : (1300, 5000, 0.045)
            (struck, retune, uneven, puff, puffHz, puffFall, band, under, underCut) = (0.8, 0.08, 3, 0.9, 520, dying(0.035), 0.3, 1.1, pole(150))
        case .musketry:
            // Each shot a thump with a dull report: together, cloth tearing.
            (lowest, highest, rings, struck, retune, uneven) = (110, 300, 0.05, 0.5, 0.1, 3)
            (puff, puffHz, puffFall, band, snap, under, underCut) = (1.5, 1300, dying(0.09), 0.25, 0.9, 0.6, pole(130))
        case .rifles:
            (lowest, highest, rings, struck, retune, uneven) = (160, 420, 0.035, 0.35, 0.05, 3)
            (puff, puffHz, puffFall, band, snap, under, underCut) = (1.3, 1700, dying(0.05), 0.3, 0.8, 0.5, pole(150))
        case .rattle:
            // Machine guns too many to count, each at its own steady rate.
            (lowest, highest, rings, struck, retune, uneven) = (150, 380, 0.03, 0.4, 0.05, 2)
            (puff, puffHz, puffFall, band, snap, under, underCut) = (1.3, 1500, dying(0.04), 0.3, 0.8, 0.5, pole(150))
        case .cannonade:
            // Guns and bursts beyond counting: thunder that never quite stops.
            (lowest, highest, rings, struck, retune, uneven) = (38, 125, 0.3, 1, 0.1, 3)
            (puff, puffHz, puffFall, band, under, underCut) = (1.3, 280, dying(0.4), 0, 1, pole(70))
        case .strings:
            (lowest, highest, rings, struck, retune, uneven) = (150, 620, 0.03, 0.35, 0.2, 2)
            (puff, puffHz, puffFall, band, snap) = (1.1, 1900, dying(0.014), 0.6, 0.25)
        case .patter:
            // Arrows coming down: into earth, wood and iron.
            (lowest, highest, rings, struck, retune, uneven) = (280, 1500, 0.02, 0.8, 0.15, 2)
            (puff, puffHz, puffFall, band, snap) = (0.8, 2400, dying(0.008), 0.7, 0.3)
        case .stones:
            (lowest, highest, rings, struck, retune, uneven) = (240, 1150, 0.03, 1, 0.12, 2)
            (puff, puffHz, puffFall, band, snap) = (0.5, 3200, dying(0.008), 0.6, 0.2)
        case .falls:
            (lowest, highest, rings, struck, retune, uneven) = (65, 170, 0.06, 1, 0.1, 2)
            (puff, puffHz, puffFall, band) = (0.6, 320, dying(0.05), 0.2)
        case .hooves:
            // On turf: a thud with a knock in it, by the hundred a thunder.
            (lowest, highest, rings, struck, retune, uneven) = (55, 270, 0.028, 1, 0.2, 2)
            (puff, puffHz, puffFall, band, snap, under, underCut, beat, width) = (1.6, 640, dying(0.03), 0.5, 0.15, 0.5, pole(80), 2.2, 0.55)
        case .harness:
            (lowest, highest, rings, struck, retune, uneven) = (2800, 7500, 0.03, 1, 0.2, 3)
        case .march:
            // Feet: a crunch each, all together when the drums have them in step.
            (lowest, highest, rings, struck, retune, uneven) = (75, 200, 0.03, 0.45, 0.1, 2)
            (puff, puffHz, puffQ, puffFall, band, beat, width, under, underCut) = (1.2, 520, 1, dying(0.045), 0.5, 1.9, 0.2, 0.5, pole(110))
        case .digging:
            // A spade into earth and the earth thrown.
            (lowest, highest, rings, struck, retune, uneven) = (95, 260, 0.05, 0.7, 0.1, 2)
            (puff, puffHz, puffQ, puffFall, band) = (1.1, 1900, 1.2, dying(0.13), 0.8)
        case .wheels:
            (lowest, highest, rings, struck, retune, uneven) = (140, 520, 0.04, 0.8, 0.1, 2)
            (puff, puffHz, puffFall, band, under, underCut) = (0.3, 900, dying(0.02), 0.4, 2.2, pole(95))
        case .windlass:
            // Wood turned on wood under a load, and its pawl falling tooth by tooth.
            (lowest, highest, rings, struck, strokeFall, retune, uneven) = (380, 1500, 0.035, 0.25, dying(0.1), 0.08, 2)
            (puff, puffHz, puffFall, band, snap, beat, width, tight) = (0.6, 2600, dying(0.01), 0.6, 0.4, 3.1, 0.12, 0.75)
        case .timber:
            // A hull or a siege tower working: long groans.
            (lowest, highest, rings, struck, strokeFall, retune, uneven) = (170, 760, 0.14, 0.12, dying(0.3), 0.03, 2)
            (under, underCut) = (0.5, pole(100))
        case .oars:
            (lowest, highest, rings, struck, retune, uneven) = (190, 520, 0.04, 0.6, 0.1, 2)
            (puff, puffHz, puffQ, puffFall, band, beat, width, tight, under, underCut) = (1.3, 1500, 0.8, dying(0.28), 0.5, 0.46, 0.22, 0.95, 0.3, pole(140))
        case .clatter:
            // Track links over the sprocket.
            (lowest, highest, rings, struck, retune, uneven) = (500, 1900, 0.02, 0.9, 0.05, 2)
            (puff, puffHz, puffFall, band, beat, width, tight) = (0.7, 800, dying(0.02), 0.3, 17, 0.35, 0.7)
        case .squeal:
            // Dry pins and steel on steel: notes that start, slide and stop.
            (lowest, highest, rings, struck, strokeFall, retune, uneven) = (1900, 4400, 0.09, 0.05, dying(0.16), 0.3, 2)
        default:
            // A fire's crackle: sparks of nothing but a click.
            (lowest, highest, rings, struck, retune, uneven) = (900, 4200, 0.006, 0.8, 0.3, 2)
            (puff, puffHz, puffFall, band, snap) = (0.6, 3000, dying(0.006), 0.7, 0.35)
        }
        offset = l.u()
        tuneAll()
    }
}

extension Motor {
    mutating func make(_ voice: Voice, era: Int, many: Float, _ l: inout Luck) {
        let units = min(max(Int(many + 0.5), 1), 4)
        for k in 0..<4 { onA[k] = k < units ? 1 : 0; turnA[k] = l.u(); turnB[k] = l.u() }
        onB = onA
        // Nothing that goes round holds its speed: an engine labours and eases, a pilot's hand is never still.
        (wander, fickle) = (0.03, 0.012)
        switch voice {
        case .engine:
            (wander, fickle) = (0.06, 0.02)
            if era <= 4 {
                // The first tanks: a big slow six, unsilenced, in an iron box.
                (hz, idle, ratio, sharpA, sharpB, a, b, lump, cylinders, direct) = (52, 0.5, 0.5, 3, 0, 0.5, 0.5, 0.55, 6, 0.4)
                (at1, q1, g1, at2, q2, g2, hiss, hissHz, hissQ, beats, floor, top) = (135, 2, 1, 410, 2.2, 0.6, 0.2, 1700, 0.9, 0.6, pole(32), pole(3200))
            } else {
                // A tank's twelve cylinders; from the jet age on with a turbine's whistle over it.
                (hz, idle, ratio, sharpA, sharpB, a, b, lump, cylinders, direct) = (168, 0.34, era >= 6 ? 21.3 : 0.5, 2, 0, 0.7, era >= 6 ? 0.035 : 0.6, 0.35, 6, 0.35)
                (at1, q1, g1, at2, q2, g2, hiss, hissHz, hissQ, beats, floor, top) = (185, 1.6, 1, 540, 2, 0.5, 0.25, 2400, 0.8, 0.5, pole(38), pole(4800))
            }
        case .propeller:
            if era <= 4 {
                // A rotary engine and a wooden propeller: slow blades, and an exhaust that blips.
                (hz, idle, ratio, sharpA, sharpB, a, b, lump, cylinders, direct) = (41, 0.6, 2.25, 1, 2, 1, 0.55, 0.3, 7, 0.5)
                (at1, q1, g1, at2, q2, g2, hiss, hissHz, hissQ, beats, floor, top) = (115, 1.4, 0.8, 340, 1.6, 0.5, 0.25, 800, 0.7, 0.9, pole(30), pole(3000))
            } else if era <= 6 {
                // Three or four blades and a thousand horsepower each; four engines never quite together, so that a bomber throbs.
                (hz, idle, ratio, sharpA, sharpB, a, b, lump, cylinders, direct) = (units > 1 ? 54 : 66, 0.6, 3.9, 1, 2, 1, 0.45, 0.2, 7, 0.5)
                (at1, q1, g1, at2, q2, g2, hiss, hissHz, hissQ, beats, floor, top) = (150, 1.2, 0.8, 480, 1.5, 0.45, 0.35, 950, 0.6, 0.9, pole(32), pole(3800))
                apart = SIMD4<Float>(1, 1.013, 0.989, 1.021)
            } else {
                // A loitering drone: a small two-stroke flat out.
                (hz, idle, ratio, sharpA, sharpB, a, b, lump, cylinders, direct) = (116, 0.75, 2, 3, 1, 0.6, 0.5, 0.25, 2, 0.5)
                (at1, q1, g1, at2, q2, g2, hiss, hissHz, hissQ, beats, floor, top) = (460, 1.5, 0.8, 1500, 1.8, 0.5, 0.15, 3000, 0.8, 0.6, pole(90), pole(6500))
            }
        case .jet:
            // Mostly the roar of the jet behind it, which crackles; a compressor's whine in front.
            (hz, idle, ratio, sharpA, sharpB, a, b, direct, g1, g2) = (3100 * l.v(0.1), 0.7, 1.37, 0, 0, 0.022, 0.012, 1, 0, 0)
            (hiss, hissHz, hissQ, beats, crackle, rushLow, floor, top, swell) = (1.5, 620, 0.5, 0, 0.55, 0.9, pole(55), pole(9000), 0.7)
        case .rotor:
            // Each blade's slap, a tail rotor's buzz, and the turbine's rush chopped by the blades. From the drone age on, four blades and faster.
            (hz, idle, ratio, sharpA, sharpB, a, b, direct) = (era >= 7 ? 19.5 : 11.2, 0.92, era >= 7 ? 4.7 : 8.1, 4, 2, 0.5, 0.12, 0.08)
            (at1, q1, g1, at2, q2, g2, hiss, hissHz, hissQ, beats, floor, top, swell) = (92, 1.1, 2.2, 250, 1.4, 0.9, 0.5, 3300, 0.7, 0.3, pole(28), pole(6000), 0.6)
            (lump, cylinders, wander) = (0.4, 5, 0.012)
        case .drone:
            // Four small motors, none ever at the speed of another: the whine of an insect.
            (hz, idle, ratio, sharpA, sharpB, a, b, direct) = (188 * l.v(0.08), 0.8, 2, 2, 1, 0.5, 0.3, 0.5)
            (at1, q1, g1, at2, q2, g2, hiss, hissHz, hissQ, floor, top) = (2300, 1.8, 0.7, 4700, 2, 0.45, 0.12, 5200, 0.9, pole(170), pole(9500))
            (apart, wander, fickle, swell) = (SIMD4<Float>(1, 1.07, 0.94, 1.12), 0.13, 0.05, 0.4)
            (onA, onB) = (.one, .one)
        default:
            // A siren: two rows of ports on one rotor, a minor third apart.
            (hz, idle, ratio, sharpA, sharpB, a, b, direct) = (465, 0.55, 1.2, 1, 1, 0.5, 0.45, 0.6)
            (at1, q1, g1, at2, q2, g2, floor, top, swell) = (900, 1, 0.5, 1900, 1.2, 0.3, pole(120), pole(5000), 0.2)
            (onA, onB) = (SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(1, 0, 0, 0))
        }
    }
}

extension Synth {
    private var hitLimit: Int { thrifty ? Synth.hitCount / 2 : Synth.hitCount }
    /// The free one, or else the one nearest its end.
    private func spare() -> Int {
        var best = 0, least = Int.max
        for i in 0..<hitLimit {
            if !hits[i].on { return i }
            if hits[i].left < least { (least, best) = (hits[i].left, i) }
        }
        return best
    }
    private func settle(_ m: Manner, _ c: Cue) {
        if m.ducks > 0, m.duck < 1 { duck(to: 1 - (1 - m.duck) * min(c.gain * 2.5, 1), for: m.ducks) }
        if m.stun > 0 { stun(m.stun * min(c.gain * 3, 1)) }
    }

    /// A cue whose time has come.
    func begin(_ c: Cue) {
        var l = Luck(c.seed)
        let v = c.voice.rawValue, era = Int(c.era)
        if c.take >= 0, let bank, Int(c.take) < bank.count {
            let t = bank.takes[Int(c.take)]
            if c.key < 0 {
                // The free one, or else the one nearest its end.
                var i = 0, least = Int.max
                for k in 0..<(thrifty ? Synth.clipCount / 2 : Synth.clipCount) {
                    if !clips[k].on { i = k; break }
                    if clips[k].end - clips[k].at < least { (least, i) = (clips[k].end - clips[k].at, k) }
                }
                clips[i].up = 0
                (clips[i].on, clips[i].at, clips[i].part, clips[i].end, clips[i].step, clips[i].scale) = (true, t.first + Int(bank.onsets[Int(c.take)]), 0, t.first + t.frames, c.pitch, t.scale)
                // Its length: what the cue holds it for and a quarter of that to fall away in; or all of it.
                (clips[i].loud, clips[i].hold, clips[i].fall, clips[i].whole) = (1, max(Int(c.hold), 0), c.hold > 0 ? 1 / min(0.25 * Float(c.hold), 0.2 * Synth.rate) : 0, c.hold < 0)
                (clips[i].level, clips[i].newer, clips[i].dip, clips[i].toDip) = (c.gain, 0, 1, 1)
                // No sound cuts another off. A louder one makes the softer duck by 9 dB, and they come back; and where as many as three no softer have
                // begun since one did, its tail has had its time, and makes way: a clap is what the eye matches, a heap of tails is mud.
                for k in 0..<Synth.clipCount where k != i && clips[k].on {
                    if clips[k].level * clips[k].loud < 0.7 * c.gain { clips[k].toDip = min(clips[k].toDip, 0.35) }
                    guard !clips[k].whole, c.gain >= 0.9 * clips[k].level else { continue }
                    clips[k].newer += 1
                    if clips[k].newer >= 3 { (clips[k].hold, clips[k].fall) = (0, max(clips[k].fall, 1 / (0.15 * Synth.rate))) }
                }
                // The place answers it as it would the synthesizer's own.
                var m = Manner(wet: c.voice == .radio ? 0.15 : 0.8)
                if v < Voice.horn.rawValue { scratch.pointee.clear(c.seed); m = scratch.pointee.make(c.voice, era: era, power: c.power, &l); scratch.pointee.on = false }
                place(c, wet: m.wet, crack: m.echo, over: true, into: &clips[i].place)
                if m.stun > 0 { stun(m.stun * min(c.gain * 3, 1)) }
            } else {
                guard let i = bed(c, Synth.reelCount, { reels[$0].bed }) else { return }
                if !reels[i].bed.on {
                    (reels[i].first, reels[i].frames, reels[i].at, reels[i].part, reels[i].scale) = (t.first, t.frames, min(Int(c.start * Float(t.frames)), t.frames - 1), 0, t.scale)
                    (reels[i].pitch, reels[i].step, reels[i].loud, reels[i].law, reels[i].reference, reels[i].bend) = (c.pitch, c.pitch, 0, Reel.law(c.voice), Reel.reference(c.voice), 1)
                }
                reels[i].toBend = reels[i].law == 2 ? c.bend : 1
                keep(c, &reels[i].bed, wet: 0.7)
            }
            return
        }
        if v < Voice.horn.rawValue {
            let i = spare()
            hits[i].clear(c.seed)
            let m = hits[i].make(c.voice, era: era, power: c.power, &l)
            place(c, wet: m.wet, crack: m.echo, over: m.over, into: &hits[i].place)
            settle(m, c)
        } else if v < Voice.shout.rawValue {
            var i = 0
            for k in 0..<Synth.toneCount where !tones[k].on || tones[k].t > tones[i].t { i = k; if !tones[k].on { break } }
            tones[i].clear(c.seed)
            let m = tones[i].make(c.voice, era: era, whose: Int(c.whose), power: c.power, &l)
            place(c, wet: m.wet, crack: m.echo, into: &tones[i].place)
        } else if v < Voice.crowd.rawValue {
            var i = 0
            for k in 0..<(thrifty ? Synth.voxCount / 2 : Synth.voxCount) where !voxes[k].on || voxes[k].t > voxes[i].t { i = k; if !voxes[k].on { break } }
            voxes[i].clear(c.seed)
            let m = voxes[i].make(c.voice, era: era, power: c.power, &l)
            place(c, wet: m.wet, crack: m.echo, into: &voxes[i].place)
        } else if v < Voice.melee.rawValue {
            guard let i = bed(c, Synth.washCount, { washes[$0].bed }) else { return }
            if !washes[i].bed.on { washes[i].clear(c.seed); washes[i].make(c.voice, era: era) }
            keep(c, &washes[i].bed, wet: 0.7)
        } else if v < Voice.engine.rawValue {
            guard let i = bed(c, Synth.grainCount, { grains[$0].bed }) else { return }
            if !grains[i].bed.on { grains[i].clear(c.seed); grains[i].make(c.voice, era: era, &l) }
            switch c.voice {
            // Feet fall into step as far as they are said to; horses only while there are few of them, and faster at a gallop.
            case .march: (grains[i].tight, grains[i].offset) = (min(c.power, 1) * 0.85, c.bend)
            case .hooves: (grains[i].tight, grains[i].beat) = (min(1.5 / sqrt(max(c.many / 9, 1)), 0.9), 1.5 + c.power)
            case .clatter: grains[i].beat = 8 + 16 * c.power
            default: break
            }
            keep(c, &grains[i].bed, wet: 0.8)
        } else if v < Voice.crickets.rawValue {
            guard let i = bed(c, Synth.motorCount, { motors[$0].bed }) else { return }
            if !motors[i].bed.on { motors[i].clear(c.seed); motors[i].make(c.voice, era: era, many: c.many, &l); motors[i].bend = c.bend }
            motors[i].toBend = c.bend
            keep(c, &motors[i].bed, wet: 0.6)
        } else {
            guard let i = bed(c, Synth.chirpCount, { chirps[$0].bed }) else { return }
            if !chirps[i].bed.on { chirps[i].clear(c.seed) }
            keep(c, &chirps[i].bed, wet: 0.3)
        }
    }
    /// The bed a cue keeps up, or a free one for it, or none: then it goes unheard.
    @inline(__always) private func bed(_ c: Cue, _ count: Int, _ at: (Int) -> Bed) -> Int? {
        var free: Int?
        for i in 0..<count {
            let b = at(i)
            if b.on { if b.key == c.key { return i } } else if free == nil { free = i }
        }
        return free
    }
    private func keep(_ c: Cue, _ b: inout Bed, wet: Float) {
        place(c, wet: wet, into: &b.place, at: !b.on)
        b.place.glide = 0.008
        b.keep(c, level: 1)
    }
}
