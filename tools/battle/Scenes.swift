import Foundation
import Strata
import StrataCore
import simd

// Fights nobody fights yet, played from a script: what such a fight would say, tick by tick, so that it can be heard before it can be seen. Each says only what
// a fight could say (Din.Sound, a place, how much); the sound of it is made as for any other.

/// One tick of a script.
struct Beat {
    let t: Float, k: Int, pace: Float
    var dice: Dice
    /// Whether `seconds` falls in this tick.
    func at(_ seconds: Float) -> Bool { Int((seconds * pace).rounded(.down)) == k }
    func from(_ a: Float, to b: Float) -> Bool { t >= a && t < b }
    /// How far it is from `a` to `b`, 0 to 1.
    func along(_ a: Float, _ b: Float) -> Float { min(max((t - a) / (b - a), 0), 1) }
    /// True about `often` times a second.
    mutating func now(_ often: Float) -> Bool { dice.uniform() < often / pace }
    mutating func near(_ p: SIMD2<Float>, _ spread: Float = 0.03) -> SIMD2<Float> { p + SIMD2(dice.uniform() - 0.5, dice.uniform() - 0.5) * 2 * spread }
}
/// Something of its own for each of a row of things, 0 to 1: the same every time.
func own(_ i: Int, _ salt: Int = 0) -> Float { Float((UInt32(truncatingIfNeeded: i &* 2_654_435_761 &+ salt &* 40503) >> 8) & 0xFFFF) / 65536 }
func mix(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ t: Float) -> SIMD2<Float> { a + (b - a) * t }

struct Script {
    let name: String, venue: Venue
    /// What is said in a tick. Time begins two and a half seconds below 0, which nobody hears, so that what goes on is under way.
    let says: (inout Din, inout Beat) -> Void

    /// `from`: goes on from so many seconds in, where an earlier call left off.
    func play(on track: Track, seconds: Double, from: Double? = nil) {
        let pace = Double(venue.pace), lead = Int(2.5 * pace)
        var dice = Dice(a.seed, 77)
        for k in (from.map { Int($0 * pace) } ?? -lead)..<Int(((from ?? 0) + seconds) * pace) {
            var d = Din(), b = Beat(t: Float(Double(k) / pace), k: k, pace: venue.pace, dice: dice)
            says(&d, &b)
            dice = b.dice
            track.orchestra.hear(d, on: venue)
            track.play(pace, keep: k >= 0)
        }
    }
}

/// Bowmen as a battle tells of them from above at its own pace: units of a hundred and ninety, each loosing within a second and once in ten or so, one side's
/// below, a few of the other's above, and between their volleys a man here and there.
func bowmen(_ d: inout Din, _ b: Beat) {
    for unit in 0..<9 {
        let few = unit > 5, at: SIMD2<Float> = few ? [0.4 + 0.1 * Float(unit - 6), 0.36] : [0.21 + 0.1 * Float(unit), 0.62 + 0.09 * own(unit, 1)], men: Float = few ? 60 : 190
        let load = few ? 61 : 48 + unit % 3, since = ((b.k + unit * 190 * 37) % load + load) % load, flight = 13 + unit % 3 * 3
        for part in 0..<2 {
            let here = at + [0.05 * Float(part), 0], falls: SIMD2<Float> = few ? [here.x - 0.08, 0.62] : [here.x + 0.12, 0.38]
            func some(_ k: Int) -> Float { (men / 10 * (0.7 + 0.6 * own(k, unit * 2 + part))).rounded() }
            if since < 5 { d.add(.arrows, at: here, many: some(b.k), flight: Float(flight)) } else if own(b.k, unit * 2 + part + 40) < 0.06 { d.add(.arrows, at: here, many: 1, flight: Float(flight)) }
            if since >= flight, since < flight + 5 { d.add(.arrowfall, at: falls, many: some(b.k - flight)) }
        }
    }
}

let scripts: [Script] = [
    // The night before: fires, crickets, a stream, men talking low, one who cannot sleep digging, a horse, a cough, dogs far off, and a sentry's horn.
    Script(name: "camp", venue: Venue(era: .medieval, pace: 20, sun: -0.6, ground: .wooded)) { d, b in
        d.add(.fire, at: [0.42, 0.8]); d.add(.fire, at: [0.72, 0.68], many: 0.6); d.add(.fire, at: [0.2, 0.55], many: 0.4)
        d.add(.water, at: [0.93, 0.5], power: 0.6)
        d.add(.crickets, at: [0.08, 0.6], many: 2)
        d.add(.crowd, at: [0.5, 0.72], power: 0.1, many: 240)
        if b.from(7, to: 18.5) { d.add(.digging, at: [0.14, 0.74], many: 3) }
        for (when, at) in [(3.4, SIMD2<Float>(0.27, 0.62)), (14.6, [0.8, 0.35])] as [(Float, SIMD2<Float>)] where b.at(when) { d.add(.neigh, at: at) }
        for (when, at) in [(6.1, SIMD2<Float>(0.52, 0.78)), (16.4, [0.64, 0.72])] as [(Float, SIMD2<Float>)] where b.at(when) { d.add(.cough, at: at) }
        for (when, at) in [(9.3, SIMD2<Float>(0.82, 0.06)), (10.9, [0.88, 0.1]), (17.6, [0.15, 0.05])] as [(Float, SIMD2<Float>)] where b.at(when) { d.add(.dog, at: at) }
        if b.at(12.2) { d.add(.horn, at: [0.3, 0.08], power: 0.6, whose: 5) }
    },
    // A battery of the age of powder: six guns by the piece, the enemy's answer coming in, and again.
    Script(name: "battery", venue: Venue(era: .powder, pace: 20, ground: .rolling)) { d, b in
        d.add(.crowd, at: [0.5, 0.66], power: 0.12, many: 150)
        func salvo(_ start: Float, _ gap: Float) { for g in 0..<6 where b.at(start + gap * (Float(g) + 0.5 * own(g, Int(start)))) { d.add(.cannon, at: [0.3 + 0.08 * Float(g), 0.6]) } }
        for (when, at) in [(0.9, SIMD2<Float>(0.5, 0.64)), (10.2, [0.44, 0.63]), (15.9, [0.56, 0.64])] as [(Float, SIMD2<Float>)] where b.at(when) { d.add(.shout, at: at) }
        salvo(1.6, 0.42); salvo(11, 0.27); salvo(16.6, 0.33)
        // The answer: four guns a long way off, then their shot.
        for g in 0..<4 where b.at(5.6 + 0.5 * Float(g) + 0.3 * own(g, 3)) { d.add(.cannon, at: [0.52 + 0.06 * Float(g), 0.04]) }
        for g in 0..<4 where b.at(7.4 + 0.5 * Float(g) + 0.3 * own(g, 3)) { d.add(.blast, at: [0.3 + 0.13 * Float(g), 0.55 + 0.2 * own(g, 9)], power: 0.4) }
        if b.at(8.6) { d.add(.neigh, at: [0.7, 0.75]) }
        if b.at(9.4) { d.add(.trumpet, at: [0.62, 0.7], whose: 3) }
        if b.from(12.8, to: 15.5) { d.add(.wheels, at: [0.5, 0.62], many: 6) }
    },
    // The trenches at dawn: a telephone, the barrage coming down and thickening to drumfire, then the whistles, and the machine guns when it lifts.
    Script(name: "bombardment", venue: Venue(era: .greatWar, action: .trenches, pace: 20, sun: 0.15)) { d, b in
        if b.at(0.8) { d.add(.telephone, at: [0.56, 0.82]) }
        if b.at(2.2) { d.add(.cough, at: [0.4, 0.78]) }
        // Their guns, far behind their line; each shell is heard coming for a second before it bursts.
        let thick: Float = b.t < 3 ? 0 : b.t < 15 ? 0.7 + 4.5 * b.along(3, 10) : 0
        if b.now(thick * 0.8) { d.add(.gun, at: b.near([0.5, 0.02], 0.3), power: 0.5) }
        // What was heard coming a second ago bursts where it was heard: each tick has dice of its own, thrown again a second later.
        var past = Beat(t: b.t - 1, k: b.k - Int(b.pace), pace: b.pace, dice: Dice(a.seed &+ UInt32(truncatingIfNeeded: b.k - Int(b.pace)), 5)), here = Beat(t: b.t, k: b.k, pace: b.pace, dice: Dice(a.seed &+ UInt32(truncatingIfNeeded: b.k), 5))
        let was: Float = past.t < 3 ? 0 : past.t < 15 ? 0.7 + 4.5 * past.along(3, 10) : 0
        if past.now(was) { d.add(.blast, at: past.near([0.5, 0.62], 0.35), power: 0.5 + 0.5 * past.dice.uniform()) }
        if here.now(thick) { d.add(.incoming, at: here.near([0.5, 0.62], 0.35)) }
        for (when, at, whose) in [(16.1, SIMD2<Float>(0.38, 0.72), 1), (16.5, [0.62, 0.7], 4), (16.8, [0.2, 0.74], 2)] as [(Float, SIMD2<Float>, Int)] where b.at(when) { d.add(.whistle, at: at, whose: whose) }
        if b.t > 16.6 {
            d.add(.crowd, at: [0.45, 0.66], power: 0.5 + 0.4 * b.along(16.6, 19), many: 500)
            if b.now(5) { d.add(.rifle, at: b.near([0.5, 0.5], 0.3)) }
            if b.from(17.3, to: 18.6) || b.from(18.9, to: 20) { d.add(.automatic, at: [0.72, 0.42], power: 0.5) }
            if b.from(17.9, to: 19.4) { d.add(.automatic, at: [0.24, 0.4], power: 0.5) }
        }
    },
    // Tanks of the second war: five going forward, engines and tracks, their guns, machine guns, the wireless, shot coming back, and one that goes up.
    Script(name: "tanks", venue: Venue(era: .worldWar, pace: 20, ground: .rolling)) { d, b in
        for i in 0..<5 {
            let at = SIMD2<Float>(0.08 + 0.2 * Float(i) * 0.8 + 0.012 * b.t, 0.58 + 0.2 * own(i, 1)), burnt = i == 3 && b.t > 13.4
            if !burnt {
                d.add(.engine, at: at, power: 0.6 + 0.3 * own(i, 2), many: 1, whose: i + 1)
                d.add(.tracks, at: at, power: 0.7)
                for shot in 0..<3 where b.at(1.5 + 6.2 * Float(shot) + 5 * own(i, 3 + shot)) { d.add(.gun, at: at, power: 0.35) }
                if b.from(4 + 9 * own(i, 7), to: 5.2 + 9 * own(i, 7)) { d.add(.automatic, at: at, power: 0.4) }
            } else { d.add(.fire, at: at, many: 3) }
            if i == 3, b.at(13.4) { d.add(.magazine, at: at, power: 0.6) }
        }
        // Theirs: two far off, and what they send.
        for i in 0..<2 {
            let at = SIMD2<Float>(0.85 - 0.01 * b.t - 0.2 * Float(i), 0.16 + 0.08 * Float(i))
            d.add(.engine, at: at, power: 0.7, many: 1, whose: 8 + i)
            for shot in 0..<3 where b.at(3 + 5.5 * Float(shot) + 4 * own(i, 11 + shot)) {
                d.add(.gun, at: at, power: 0.35)
            }
            for shot in 0..<3 where b.at(3.5 + 5.5 * Float(shot) + 4 * own(i, 11 + shot)) { d.add(.blast, at: [0.2 + 0.6 * own(i, 20 + shot), 0.6 + 0.15 * own(i, 30 + shot)], power: 0.35) }
        }
        for when in [2.6, 9.1, 15.2] as [Float] where b.at(when) { d.add(.radio, at: [0.3 + 0.03 * when, 0.62]) }
        if b.now(2.5) { d.add(.rifle, at: b.near([0.6, 0.35], 0.25)) }
    },
    // A raid by night: the walk in, a sentry, the door, a stun grenade, a few seconds of everything, then word that it is done and the helicopter coming.
    Script(name: "breach", venue: Venue(era: .drones, action: .raid, pace: 30, sun: -0.8)) { d, b in
        if b.from(0, to: 7.6) { d.add(.march, at: mix([0.12, 0.9], [0.47, 0.64], b.along(0, 7.6)), power: 0.1, many: 8) }
        if b.at(1.9) { d.add(.dog, at: [0.9, 0.05]) }
        if b.at(3.1) { d.add(.radio, at: [0.2, 0.84], power: 0.5) }
        for when in [4.7, 4.95] as [Float] where b.at(when) { d.add(.suppressed, at: [0.36, 0.66]) }
        if b.at(5.3) { d.add(.thud, at: [0.44, 0.5], power: 0.6) }
        if b.at(8) { d.add(.breach, at: [0.5, 0.62]) }
        if b.at(8.35) { d.add(.flashbang, at: [0.54, 0.56]) }
        // Short bursts from those who came, longer and wilder from those who were asleep.
        for (from, long, at, power) in [(8.8, 0.3, SIMD2<Float>(0.52, 0.58), 0.3), (9.3, 0.25, [0.56, 0.55], 0.3), (9.7, 0.9, [0.7, 0.4], 0.45), (10.4, 0.3, [0.5, 0.52], 0.3), (11, 0.6, [0.3, 0.38], 0.45),
                                        (11.5, 0.2, [0.58, 0.5], 0.3), (12.3, 0.25, [0.62, 0.44], 0.3), (13.9, 0.2, [0.66, 0.4], 0.3)] as [(Float, Float, SIMD2<Float>, Float)] where b.from(from, to: from + long) {
            d.add(.automatic, at: at, power: power)
        }
        for when in [9.1, 10.1, 10.8, 12.0, 12.9, 13.3, 14.6] as [Float] where b.at(when) { d.add(.suppressed, at: b.near([0.56, 0.5], 0.08)) }
        for when in [9.0, 9.9, 11.3, 15.4, 16.1, 16.6] as [Float] where b.at(when) { d.add(.shout, at: b.near([0.56, 0.5], 0.12)) }
        if b.at(10.6) { d.add(.scream, at: [0.7, 0.42]) }
        if b.at(12.6) { d.add(.breach, at: [0.63, 0.46], power: 0.6) }
        if b.at(17.2) { d.add(.radio, at: [0.55, 0.5]) }
        if b.t > 15.5 { d.add(.rotor, at: mix([1.4, 0.1], [0.7, 0.7], b.along(15.5, 22)), power: 0.9, whose: 1) }
    },
    // Two ships of the line: the sea, a bell, timbers, a broadside rolling from bow to stern, what it does, the answer, and a magazine.
    Script(name: "broadside", venue: Venue(era: .powder, action: .sea, pace: 20)) { d, b in
        let ours = SIMD2<Float>(0.34, 0.62), theirs = SIMD2<Float>(0.66, 0.44)
        d.add(.timber, at: ours, many: 2)
        if b.t < 16.6 { d.add(.timber, at: theirs, many: 2) }
        if b.at(0.9) || b.at(1.5) { d.add(.bell, at: ours, power: 0.3) }
        for when in [2.5, 11.4, 13.6] as [Float] where b.at(when) { d.add(.shout, at: b.near(ours, 0.04)) }
        func broadside(_ start: Float, _ long: Float, _ guns: Int, from ship: SIMD2<Float>, at other: SIMD2<Float>) {
            for g in 0..<guns where b.at(start + long * (Float(g) + own(g, Int(start * 10))) / Float(guns)) { d.add(.cannon, at: ship + [0.2 * (Float(g) / Float(guns) - 0.5), 0.02 * own(g, 4)]) }
            // Most of it goes home, a third of a second on; the rest throws up the sea.
            for g in 0..<guns where b.at(start + 0.35 + long * (Float(g) + own(g, Int(start * 10))) / Float(guns)) {
                if own(g, Int(start) + 50) < 0.4 { d.add(.crash, at: b.near(other, 0.06), power: 0.7) } else if own(g, Int(start) + 50) < 0.8 { d.add(.splash, at: b.near(other, 0.12)) }
            }
        }
        broadside(3.4, 2.3, 26, from: ours, at: theirs)
        broadside(7.6, 1.9, 22, from: theirs, at: ours)
        broadside(14.4, 1.6, 24, from: ours, at: theirs)
        if b.from(6, to: 7.4) || b.from(9.8, to: 11) { d.add(.rout, at: b.t < 8 ? theirs : ours, many: 60) }
        if b.from(10.5, to: 14) { d.add(.wheels, at: ours, many: 8) }
        if b.at(16.6) { d.add(.magazine, at: theirs) }
        for g in 0..<10 where b.at(17.6 + 1.6 * own(g, 77)) { d.add(.splash, at: b.near(theirs, 0.2), power: 0.6 + 0.4 * own(g, 78)) }
        if b.t > 16.8 { d.add(.fire, at: theirs, many: 5) }
        if b.t > 18.2 { d.add(.cheer, at: ours, many: 350) }
    },
    // Horse against foot: the call, the walk, the trot, the gallop, a volley in their faces, and what is left of the line.
    Script(name: "charge", venue: Venue(era: .powder, pace: 20, ground: .open)) { d, b in
        let go = b.along(2.5, 12), at = mix([0.14, 0.76], [0.6, 0.5], go * go), line = SIMD2<Float>(0.64, 0.47)
        if b.at(0.8) { d.add(.trumpet, at: [0.16, 0.78], whose: 6) }
        d.add(.crowd, at: line, power: 0.12, many: 2000)
        if b.t < 12.2 {
            d.add(.hooves, at: at, power: b.t < 2.5 ? 0.25 : 0.3 + 0.7 * go, many: 420)
            if b.t > 7 { d.add(.crowd, at: at, power: 0.4 + 0.6 * b.along(7, 11.5), many: 420) }
        }
        if b.at(5.5) { d.add(.drum, at: line, whose: 2) }
        if b.at(9.2) { d.add(.shout, at: line) }
        // One volley, ragged, when they can see the horses' eyes.
        if b.from(10.4, to: 10.9) { for i in 0..<6 { d.add(.musket, at: line + [0.03 * Float(i) - 0.08, 0.01 * Float(i % 2)], many: 9) } }
        if b.from(10.5, to: 11.6) { d.add(.scream, at: at, many: 0.12); d.add(.thud, at: at, many: 1.5) }
        if b.t > 11.8 {
            let on = b.along(11.8, 13)
            d.add(.clash, at: line, many: 28 * on * (1 - 0.7 * b.along(15, 20)))
            d.add(.crowd, at: line, power: 0.95, many: 2400 * (1 - 0.6 * b.along(14, 19)))
            d.add(.hooves, at: line, power: 0.45, many: 380)
            if b.t > 13.5 { d.add(.rout, at: mix(line, [0.9, 0.2], b.along(13.5, 20)), many: 700 * b.along(13.5, 16)) }
            if b.t > 17.5 { d.add(.cheer, at: line, many: 350 * b.along(17.5, 19)) }
        }
    },
    // A walled town besieged: trebuchets wound and let go, the stone's fall, arrows from the walls, the town's bell, the ram at the gate.
    Script(name: "siege", venue: Venue(era: .medieval, action: .siege, pace: 20)) { d, b in
        d.add(.crowd, at: [0.4, 0.7], power: 0.14 + 0.6 * b.along(13, 17), many: 2500)
        d.add(.fire, at: [0.7, 0.2], many: 2)
        for (from, engine) in [(0, SIMD2<Float>(0.24, 0.76)), (6.3, [0.42, 0.82]), (12.1, [0.24, 0.76])] as [(Float, SIMD2<Float>)] {
            if b.from(from, to: from + 4.3) { d.add(.windlass, at: engine, many: 1) }
            if b.at(from + 4.6) { d.add(.catapult, at: engine, power: 1) }
            if b.at(from + 7.3) { d.add(.crash, at: [0.58 + 0.1 * own(Int(from), 1), 0.3]) }
        }
        for when in [2.9, 9.2, 10.8] as [Float] where b.at(when) { d.add(.catapult, at: [0.5, 0.66], power: 0.3) }
        for from in [1.8, 8.6, 15.2] as [Float] where b.from(from, to: from + 4) {
            if b.t < from + 0.7 { d.add(.arrows, at: [0.6, 0.34], many: 45, flight: 2.6 * b.pace) } else if b.t >= from + 2.6, b.t < from + 3.3 { d.add(.arrowfall, at: [0.45, 0.6], many: 45) }
        }
        if b.t > 8, b.k % Int(1.35 * b.pace) == 0 { d.add(.bell, at: [0.78, 0.14], power: 1) }
        if b.at(12.9) { d.add(.horn, at: [0.35, 0.78], whose: 4) }
        if b.t > 14.6, b.k % Int(1.7 * b.pace) == 0 { d.add(.thud, at: [0.55, 0.36], power: 1, many: 2); d.add(.shout, at: [0.54, 0.4], power: 0.6) }
    },
    // Bowmen before a town, and nothing else.
    Script(name: "volleys", venue: Venue(era: .medieval, action: .siege, pace: 5)) { d, b in bowmen(&d, b) },
    // Two armies in the field: bowmen, and from the twelfth second on the lines at grips under their arrows.
    Script(name: "bowmen", venue: Venue(era: .medieval, pace: 5)) { d, b in
        bowmen(&d, b)
        if b.t > 12 { for k in 0..<4 { d.add(.clash, at: [0.32 + 0.09 * Float(k), 0.5], many: 6 + 14 * own(b.k, 90 + k)) } }
    },
    // A town under the bombers: the siren, engines out of step coming over, the guns, a stick of bombs walking across, fire.
    Script(name: "airraid", venue: Venue(era: .worldWar, action: .streets, pace: 20, sun: -0.3)) { d, b in
        if b.t < 10.5 { d.add(.siren, at: [0.38, 0.62]) }
        for i in 0..<3 { d.add(.propeller, at: [-0.5 + 0.075 * b.t + 0.16 * Float(i), 0.3 + 0.12 * Float(i)], power: 0.8, many: 4, whose: i + 1) }
        if b.t > 5.5 {
            for (g, at) in [SIMD2<Float>(0.28, 0.74), [0.63, 0.78], [0.82, 0.55]].enumerated() where b.k % 12 == g * 4 { d.add(.gun, at: at, power: 0.15) }
            if b.now(2.2) { d.add(.blast, at: b.near([0.5, 0.2], 0.3), power: 0.3) }
        }
        for i in 0..<6 {
            let at = mix([0.2, 0.4], [0.72, 0.62], Float(i) / 5)
            if b.at(10.6 + 0.5 * Float(i)) { d.add(.incoming, at: at) }
            if b.at(11.6 + 0.5 * Float(i)) { d.add(.bomb, at: at) }
        }
        if b.t > 12.4 { d.add(.fire, at: [0.5, 0.52], many: 4 * b.along(12.4, 16)) }
        if b.at(15.3) { d.add(.crash, at: [0.44, 0.5]) }
        if b.t > 14 { d.add(.rout, at: [0.5, 0.6], many: 80) }
        if b.at(17.5) { d.add(.bell, at: [0.2, 0.7], power: 0.3) }
    },
    // The jet age: gunships coming in low, a jet that is heard only when it has gone, rockets in a ripple, a cannon, carriers on the ground.
    Script(name: "gunships", venue: Venue(era: .jets, pace: 20, ground: .rolling)) { d, b in
        d.add(.engine, at: [0.4, 0.74], power: 0.3, many: 4)
        for i in 0..<2 { d.add(.rotor, at: [-0.5 + 0.085 * b.t - 0.25 * Float(i), 0.62 - 0.14 * Float(i)], power: 0.85, whose: i + 1) }
        if b.at(1.8) || b.at(14.9) { d.add(.radio, at: [0.42, 0.76]) }
        if b.from(5.2, to: 8.6) { d.add(.jet, at: [1.5 - 0.62 * (b.t - 5.2), 0.45], power: 1, whose: 5) }
        for i in 0..<2 where b.at(6.8 + 0.25 * Float(i)) { d.add(.bomb, at: [0.55 - 0.1 * Float(i), 0.4]) }
        if b.at(10.2) { d.add(.launch, at: [0.36, 0.6], many: 8) }
        for i in 0..<8 where b.at(11.5 + 0.19 * Float(i)) { d.add(.blast, at: [0.62 + 0.035 * Float(i), 0.22 + 0.05 * own(i, 3)], power: 0.5) }
        if b.from(12.6, to: 13.5) || b.from(14, to: 14.7) { d.add(.automatic, at: [0.55, 0.52], power: 1) }
        if b.now(3) { d.add(.rifle, at: b.near([0.7, 0.3], 0.2)) }
        if b.from(16, to: 17.2) { d.add(.automatic, at: [0.74, 0.3], power: 0.4) }
    },
    // The drone age, a ruined street: a gun far off firing by the grid, a quadcopter that watches, one that dives, a loiterer, and men shooting at the sky.
    Script(name: "drones", venue: Venue(era: .drones, action: .streets, pace: 30, sun: 0.4)) { d, b in
        d.add(.engine, at: [0.26, 0.74], power: 0.15, many: 1)
        d.add(.drone, at: mix([0.95, 0.2], [0.52, 0.66], b.along(-2, 9)) + [0.02 * sin(b.t * 0.9), 0.015 * cos(b.t * 1.3)], power: 0.55, whose: 1)
        if b.at(1.4) || b.at(8.2) { d.add(.radio, at: [0.3, 0.76]) }
        if b.at(2) { d.add(.gun, at: [0.7, 0.01], power: 0.6) }
        if b.at(3.6) { d.add(.incoming, at: [0.62, 0.42]) }
        if b.at(4.6) { d.add(.blast, at: [0.62, 0.42], power: 0.8) }
        // The one that dives: nothing, then all of it at once.
        if b.from(8.8, to: 12) { d.add(.drone, at: mix([0.02, 0.1], [0.5, 0.62], b.along(8.8, 12) * b.along(8.8, 12)), power: 0.8 + 0.4 * b.along(10, 12), whose: 2) }
        if b.from(10.2, to: 10.9) || b.from(11.2, to: 11.9) { d.add(.automatic, at: [0.44, 0.7], power: 0.3) }
        for when in [10.0, 11.1] as [Float] where b.at(when) { d.add(.shout, at: b.near([0.46, 0.7], 0.05)) }
        if b.at(12) { d.add(.blast, at: [0.5, 0.62], power: 0.6) }
        if b.from(12.6, to: 18.2) { d.add(.propeller, at: mix([-0.2, 0.3], [0.8, 0.36], b.along(12.6, 18.2)), power: 0.8 + 0.2 * b.along(17, 18.2), many: 1, whose: 3) }
        if b.at(18.2) { d.add(.bomb, at: [0.8, 0.36]) }
        if b.t > 18.4 { d.add(.fire, at: [0.8, 0.36], many: 2) }
    },
]
