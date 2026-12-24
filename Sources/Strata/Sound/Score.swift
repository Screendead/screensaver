import Foundation
import simd
import StrataCore

/// Where and when a fight is heard: its age and kind, how fast it goes, the hour, how wide the ground is in metres, how many seconds late its noises are told
/// (which counts as distance the sound has already come), and what the ground gives back.
package struct Venue {
    package var era = Era.powder, action = Action.battle, pace: Float = 8, sun: Float = 1
    package var span = SIMD2<Float>(690, 446), late: Float = 0, ground = Acoustic.open
    package init(era: Era = .powder, action: Action = .battle, pace: Float = 8, sun: Float = 1, span: SIMD2<Float>? = nil, late: Float = 0, ground: Acoustic? = nil) {
        (self.era, self.action, self.pace, self.sun, self.late) = (era, action, pace, sun, late)
        // A raid is heard from close by; a sea fight from much nearer than it is, or its guns would be seconds behind their flashes.
        self.span = span ?? (action == .raid || action == .rescue ? [120, 78] : action == .sea ? [1100, 710] : [690, 446])
        self.ground = ground ?? (action == .sea ? .water : action == .raid || action == .rescue || action == .streets || action == .siege ? .walled : .open)
    }
}

/// What a fight says each tick, made into cues: each sound in its window of time, at its distance, in the age's own voice. Single sounds come one by one; what there
/// is too much of to tell apart feeds a bed, and a few of them are still heard singly in front of it.
final class Score {
    private let synth: Synth
    /// The sample at which the next tick's window begins, and how many ticks have been heard.
    private var cursor = 0, ticks = 0
    private var dice: UInt32 = 0x9E37_79B9
    private var cues: [Cue] = []
    /// What feeds each bed this tick: for each voice, the parts of the field.
    private struct Feed { var many: Float = 0, power: Float = 0, at = SIMD2<Float>(), weight: Float = 0 }
    private var feeds = [Feed](repeating: Feed(), count: Voice.allCases.count * 8)
    /// When the machine guns of each part of the field fire their next round; how far off whatever has a voice of its own was a tick ago; and the siren's wail.
    private var rounds = [Int](repeating: 0, count: 16), was: [Int32: Float] = [:], wail: Float = 0
    /// How much of each sound there is this tick, the near counting for more: of those there are too many of, a few are still heard singly, these the likelier.
    private var all = [Float](repeating: 0, count: Din.Sound.allCases.count), sum = [Float](repeating: 0, count: Din.Sound.allCases.count)
    /// How many of each sound may still be heard singly: it fills at so many a second, and one that has been silent may come several at once.
    private var purse = [Float](repeating: 2, count: Din.Sound.allCases.count)
    private func singly(_ s: Din.Sound) -> Float {
        switch s {
        case .clash: return 7
        case .musket, .rifle: return 6
        case .launch: return 6
        case .stone: return 5
        case .arrows, .cannon, .gun, .mortar, .blast, .splash: return 4
        case .thud, .bomb, .catapult, .crash, .incoming: return 3
        case .shout: return 2.5
        case .scream: return 1
        case .neigh: return 0.25
        default: return 4
        }
    }
    /// Samples the cues are made ahead of the render, which may be a device's buffer behind.
    private static let lead = 2048

    /// Recorded takes, if there are any.
    private let bank: Bank?
    init(_ synth: Synth) { (self.synth, bank) = (synth, synth.bank) }
    /// Something of a bed's own, 0 to 1, the same every tick: where in its loop it begins, how far off the others' pitch it is.
    private func apart(_ key: Int32, _ salt: UInt32) -> Float { Float((UInt32(bitPattern: key) &* 2_654_435_761 &+ salt &* 40503) >> 8 & 0xFFFF) / 65536 }
    /// A new fight: its first tick begins at once.
    func reset(seed: UInt32) { (cursor, ticks, dice, was, calls, lastCall) = (0, 0, seed &* 747_796_405 | 1, [:], [:], -1_000_000); rounds = [Int](repeating: 0, count: 16) }

    private struct Heard { var gain: Float, pan: Float, far: Float, delay: Int }
    /// How a place on the field reaches the ears of someone a little above the near edge of it.
    private func hears(_ at: SIMD2<Float>, _ s: Venue) -> Heard {
        let d = (at - SIMD2(0.5, 0.82)) * s.span, height = max(0.06 * s.span.x, 4), far = (d.x * d.x + d.y * d.y + height * height).squareRoot(), near = 0.05 * s.span.x
        return Heard(gain: pow(near / max(far, near), 0.75), pan: (at.x - 0.5) * 2, far: far, delay: max(Int((far / 343 - s.late) * Synth.rate), 0))
    }
    /// The single voices there are in something that goes on: a roar has shouts in it, a rout cries, horses neigh. So many of them, to be heard as far as the purse goes.
    private func within(_ n: Din.Noise) -> Din.Noise? {
        switch n.sound {
        case .crowd: return Din.Noise(sound: .shout, at: n.at, power: n.power, many: n.many * max(n.power - 0.3, 0) * n.power / 300)
        case .cheer: return Din.Noise(sound: .shout, at: n.at, power: 1, many: n.many / 600)
        case .rout: return Din.Noise(sound: .scream, at: n.at, power: 1, many: n.many / 1500)
        case .hooves: return Din.Noise(sound: .neigh, at: n.at, power: 1, many: n.many / 400)
        default: return nil
        }
    }
    /// Whether a call may be blown now: a house does not call again before its last call is over, and no two calls begin within a second and a half.
    private func called(_ n: Din.Noise, every: Float = 4, apart: Float = 1.5) -> Bool {
        let k = n.sound.rawValue << 3 | n.whose & 7
        if cursor < (calls[k] ?? -1_000_000) + Int(every * Synth.rate) || cursor < lastCall + Int(apart * Synth.rate) { return false }
        (calls[k], lastCall) = (cursor, cursor)
        return true
    }
    private var calls: [Int: Int] = [:], lastCall = -1_000_000
    private func luck() -> Float { chance(&dice) }
    private func seed() -> UInt32 { dice = dice &* 1_664_525 &+ 1_013_904_223; return dice }

    /// For the workbench: how much louder or softer a voice is to be than its own level, by name, to try a balance without building it.
    var trims: [String: Float] = [:]
    /// On battery: only what is plainly heard is made.
    var thrifty = false
    private func loud(_ v: Voice) -> Float { level(v) * (trims.isEmpty ? 1 : trims["\(v)"] ?? 1) }
    private func bedLoud(_ v: Voice) -> Float { bedLevel(v) * (trims.isEmpty ? 1 : trims["\(v)"] ?? 1) }
    /// How loud each sound is beside the others, close by.
    private func level(_ v: Voice) -> Float {
        switch v {
        case .clink, .knock, .pebble, .twang: return 0.5
        case .thud: return 0.65
        case .drum: return 0.45
        case .bell: return 0.5
        case .gong: return 0.63
        case .squelch: return 0.35
        case .flare: return 0.6
        case .catapult: return 0.8
        case .crash: return 0.45
        case .musket, .rifle: return 0.5
        case .round: return 0.35
        case .suppressed: return 0.6
        case .cannon: return 0.33
        case .gun: return 0.42
        case .mortar: return 1.1
        case .launch: return 0.36
        case .incoming: return 0.3
        case .blast: return 0.31
        case .bomb: return 0.66
        case .breach: return 0.5
        case .flashbang: return 0.55
        case .magazine: return 0.6
        case .splash: return 0.4
        case .horn: return 1
        case .trumpet: return 1.5
        case .whistle: return 2
        case .shout, .scream: return 0.22
        case .cough: return 0.7
        case .dog: return 0.45
        case .neigh: return 0.15
        case .elephant: return 0.36
        case .radio: return 0.7
        default: return 1
        }
    }
    /// How loud a bed is: of noise, for each one of the many in it; of small sounds, when there are a hundred a second.
    private func bedLevel(_ v: Voice) -> Float {
        switch v {
        case .crowd: return 0.0068
        case .cheer: return 0.008
        case .rout: return 0.0018
        case .wind: return 0.12
        case .sea: return 0.3
        case .water: return 0.2
        case .rain: return 0.3
        case .hiss: return 0.013
        case .blaze: return 0.04
        case .melee: return 0.22
        case .musketry: return 0.9
        case .rifles, .rattle: return 0.75
        case .strings: return 0.28
        case .patter: return 0.25
        case .stones: return 0.36
        case .falls: return 0.3
        case .cannonade: return 0.3
        case .hooves: return 0.36
        case .harness: return 0.05
        case .march: return 0.035
        case .digging: return 0.6
        case .wheels: return 0.12
        case .windlass, .timber: return 0.9
        case .oars: return 0.3
        case .clatter: return 0.9
        case .squeal: return 4
        case .crackle: return 0.3
        case .engine: return 0.07
        case .propeller: return 0.07
        case .jet: return 4.5
        case .rotor: return 0.2
        case .drone: return 0.16
        case .siren: return 0.5
        case .crickets: return 1
        default: return 0.2
        }
    }

    /// One tick of a fight. Its noises are spread over the time the tick is seen for, each at its own moment, or the whole would pulse with the ticks.
    /// `air`: with the place's own sounds under it.
    func hear(_ din: Din, on s: Venue, air ambience: Bool = true) {
        let window = Int(Synth.rate / max(s.pace, 1)), now = synth.now, era = Int8(Era.allCases.firstIndex(of: s.era)!), hold = Int32(window * 5 / 2 + 4096)
        if cursor < now + Score.lead || cursor > now + Score.lead + 3 * window { cursor = now + Score.lead }
        cues.removeAll(keepingCapacity: true)
        for i in feeds.indices { feeds[i] = Feed() }
        let sea = s.action == .sea, old = era < 3
        for i in all.indices { (all[i], sum[i]) = (0, 0); let most = singly(Din.Sound(rawValue: i)!); purse[i] = min(purse[i] + most / s.pace, max(most / 2, most < 1 ? 1 : 3)) }
        for n in din.noises {
            let g = hears(n.at, s).gain, single = within(n)
            (all[n.sound.rawValue], sum[n.sound.rawValue]) = (all[n.sound.rawValue] + n.many * g * g, sum[n.sound.rawValue] + n.many)
            if let single { (all[single.sound.rawValue], sum[single.sound.rawValue]) = (all[single.sound.rawValue] + single.many * g * g, sum[single.sound.rawValue] + single.many) }
        }

        /// A single sound at a random moment of this tick, or `after` seconds past one.
        func one(_ v: Voice, _ n: Din.Noise, gain: Float = 1, power: Float? = nil, after: Float = 0, spread: Float = 0.02) {
            let jitter = SIMD2(luck() - 0.5, luck() - 0.5) * spread, h = hears(n.at + jitter, s)
            // What is said to be half as loud close by is so, whatever else its power makes of it.
            let soft = 0.35 + 0.65 * min(n.power, 1)
            cues.append(Cue(when: cursor + Int(luck() * Float(window)) + h.delay + Int(after * Synth.rate), voice: v, seed: seed(), gain: loud(v) * gain * soft * h.gain * (0.75 + 0.5 * luck()),
                            pan: h.pan, far: h.far, power: power ?? n.power, era: era, whose: Int8(truncatingIfNeeded: n.whose)))
        }
        /// Feeds the bed of `v` in the part of the field where `n` is.
        func feed(_ v: Voice, _ n: Din.Noise, many: Float, power: Float? = nil) {
            // Four parts across: what is near in each counts for most of where its bed is heard from.
            let zone = min(Int(n.at.x * 4), 3), h = hears(n.at, s), w = many * h.gain * h.gain
            feeds[Int(v.rawValue) * 8 + zone].many += many
            feeds[Int(v.rawValue) * 8 + zone].power += (power ?? n.power) * w
            feeds[Int(v.rawValue) * 8 + zone].at += n.at * w
            feeds[Int(v.rawValue) * 8 + zone].weight += w
        }
        /// Keeps up a bed of its own for one thing that moves, with the shift of pitch its coming or going makes.
        func own(_ v: Voice, _ n: Din.Noise, gain: Float, many: Float? = nil, power: Float? = nil) {
            let key = Int32(v.rawValue) << 8 | Int32(8 + abs(n.whose) % 240), h = hears(n.at, s), before = was[key] ?? h.far
            was[key] = h.far
            let nearing = (before - h.far) * s.pace / 343
            cues.append(Cue(when: cursor + h.delay, voice: v, seed: seed(), gain: bedLoud(v) * gain * (0.35 + 0.65 * min(power ?? n.power, 1)) * h.gain, pan: h.pan, far: h.far,
                            power: min((power ?? n.power) * (v == .rotor ? 1 + 2 * max(nearing, 0) : 1), 1.5), many: many ?? n.many, key: key, hold: hold, bend: 1 / min(max(1 - nearing, 0.6), 1.6), era: era))
        }
        /// Of something there may be too much of to hear each: as many singly as its purse holds, the nearer and the more the likelier, and when that is
        /// not all of them, all into a bed, if it has one.
        func mass(_ single: Voice, _ bed: Voice?, _ n: Din.Noise, gain: Float = 1, power: Float? = nil, spread: Float = 0.05) {
            let k = n.sound.rawValue, h = hears(n.at, s), left = max(purse[k], 0), dense = sum[k] > left
            let share = dense ? left * n.many * h.gain * h.gain / max(all[k], 1e-6) : n.many
            for _ in 0..<Int(share + luck()) { one(single, n, gain: gain, power: power, spread: spread); purse[k] -= 1 }
            if dense, let bed { feed(bed, n, many: n.many * s.pace) }
        }

        for n in din.noises where n.many > 0 && n.power > 0 {
            switch n.sound {
            case .shout: mass(.shout, nil, n)
            case .scream: mass(.scream, nil, n)
            case .cough: one(.cough, n)
            case .clash: mass(n.power > 0.5 ? .clink : .knock, .melee, n)
            case .thud: mass(.thud, .falls, n)
            case .horn: if called(n) { one(.horn, n) }
            case .trumpet: if called(n) { one(.trumpet, n) }
            case .drum:
                // Below half power, one stroke; else the house's own call.
                if n.power < 0.5 { one(.drum, n, power: n.power * 2); break }
                guard called(n) else { break }
                let (beats, count) = Score.drumCall(n.whose), unit: Float = s.era == .bronze || s.era == .antiquity ? 0.3 : 0.15, h = hears(n.at, s), start = cursor + Int(luck() * Float(window)) + h.delay
                for k in 0..<count {
                    cues.append(Cue(when: start + Int(beats[k] * unit * Synth.rate), voice: .drum, seed: seed(), gain: loud(.drum) * h.gain, pan: h.pan, far: h.far, power: k == 0 || k == count - 1 ? 1 : 0.6, era: era))
                }
            case .whistle: if called(n) { one(.whistle, n) }
            case .bell: one(.bell, n)
            case .flare: one(.flare, n)
            case .telephone:
                guard called(n) else { break }
                // A second of ringing: the clapper between two gongs, twenty strokes.
                let h = hears(n.at, s), start = cursor + h.delay
                for k in 0..<20 {
                    cues.append(Cue(when: start + k * Int(Synth.rate / 21), voice: .gong, seed: seed(), gain: loud(.gong) * h.gain * (0.8 + 0.2 * luck()), pan: h.pan, far: h.far, power: k % 2 == 0 ? 1 : 0, era: era))
                }
            case .radio:
                guard called(n, every: 2.5, apart: 0.8) else { break }
                let h = hears(n.at, s), start = cursor + Int(luck() * Float(window)) + h.delay
                cues.append(Cue(when: start, voice: .squelch, seed: seed(), gain: loud(.squelch) * h.gain, pan: h.pan, far: h.far, era: era))
                cues.append(Cue(when: start + 2400, voice: .radio, seed: seed(), gain: loud(.radio) * h.gain, pan: h.pan, far: h.far, power: n.power, era: era))
            case .neigh: one(.neigh, n)
            case .elephant: one(.elephant, n)
            case .dog: one(.dog, n)
            case .arrows:
                // The strings, then the flight overhead, then where it comes down, a second and a half on.
                mass(.twang, .strings, n)
                let rate = n.many * s.pace
                feed(.hiss, Din.Noise(sound: .arrows, at: n.at, power: 1, many: rate, whose: 1), many: rate)
                feed(.patter, Din.Noise(sound: .arrows, at: n.at, power: 1, many: rate, whose: 2), many: rate)
            case .stone: mass(.pebble, .stones, n)
            case .catapult: mass(.catapult, nil, n)
            case .crash: mass(.crash, .falls, n)
            case .musket: mass(.musket, .musketry, n)
            case .rifle: mass(.rifle, .rifles, n)
            case .automatic:
                // Each gun keeps its own time from tick to tick: slow and heavy in the first of them, a tearing sheet in the second war.
                let zone = min(Int(n.at.x * 4), 3) + (n.at.y < 0.5 ? 0 : 4), guns = min(Int(n.many + 0.5), 2), h = hears(n.at, s)
                let each = Float(s.era == .greatWar ? 8.2 : s.era == .worldWar ? 13.5 : 11) * (n.power > 0.8 ? 0.6 : 1)
                for g in 0..<max(guns, 1) {
                    var next = rounds[zone * 2 + g]
                    if next < cursor - window || next > cursor + 2 * window { next = cursor + Int(luck() * Synth.rate / each) }
                    while next < cursor + window {
                        cues.append(Cue(when: next + h.delay, voice: .round, seed: seed(), gain: loud(.round) * h.gain * (0.85 + 0.3 * luck()), pan: h.pan, far: h.far, power: n.power > 0.8 ? 1 : 0.25 + 0.3 * n.power, era: era))
                        next += Int(Synth.rate / each * (0.96 + 0.08 * luck()))
                    }
                    rounds[zone * 2 + g] = next
                }
                if n.many > 2 { feed(.rattle, n, many: (n.many - 2) * each) }
            case .suppressed: for _ in 0..<min(Int(n.many + luck()), 3) { one(.suppressed, n) }
            // A battery's guns come one by one; a hundred guns are thunder with single reports in front of it.
            case .cannon: mass(.cannon, .cannonade, n)
            case .gun: mass(.gun, .cannonade, n)
            case .mortar: mass(.mortar, .cannonade, n)
            case .launch:
                // Rockets leave in a ripple, a fifth of a second apart.
                let shots = min(Int(n.many + luck()), 10)
                for k in 0..<shots { one(.launch, n, after: Float(k) * (0.14 + 0.1 * luck())) }
            case .incoming: mass(.incoming, nil, n, power: 1)
            case .blast: mass(.blast, .cannonade, n)
            case .bomb: mass(.bomb, .cannonade, n, spread: 0.06)
            case .breach: one(.breach, n)
            case .flashbang: one(.flashbang, n)
            case .magazine: one(.magazine, n)
            case .splash: mass(.splash, nil, n, spread: 0.04)

            case .crowd:
                feed(.crowd, n, many: n.many)
                mass(.shout, nil, within(n)!, spread: 0.08)
            case .cheer:
                feed(.cheer, n, many: n.many)
                mass(.shout, nil, within(n)!, spread: 0.08)
            case .rout:
                feed(.rout, n, many: n.many)
                mass(.scream, nil, within(n)!, gain: 0.8, spread: 0.08)
            case .march: feed(.march, n, many: n.many * 1.9)
            case .digging: feed(.digging, n, many: n.many * 0.45)
            case .hooves:
                feed(.hooves, n, many: n.many * 4 * (1.5 + n.power))
                // Harness is heard on a troop, not under the hooves of a brigade.
                if n.many < 150 { feed(.harness, n, many: n.many * 0.7) }
                mass(.neigh, nil, within(n)!, gain: 0.7, spread: 0.06)
            case .wheels: feed(.wheels, n, many: n.many * 7)
            case .windlass: feed(.windlass, n, many: n.many * 3.1)
            case .timber: feed(.timber, n, many: n.many * 0.7)
            case .oars: feed(.oars, n, many: n.many * 2)
            case .engine: if n.whose > 0 { own(.engine, n, gain: 1) } else { feed(.engine, n, many: n.many) }
            case .tracks:
                feed(.clatter, n, many: n.many * (8 + 16 * n.power))
                feed(.squeal, n, many: n.many * 1.3 * n.power)
            case .propeller: if n.whose > 0 { own(.propeller, n, gain: n.many.squareRoot()) } else { feed(.propeller, n, many: n.many) }
            case .jet: if n.whose > 0 { own(.jet, n, gain: n.many.squareRoot()) } else { feed(.jet, n, many: n.many) }
            case .rotor: if n.whose > 0 { own(.rotor, n, gain: n.many.squareRoot()) } else { feed(.rotor, n, many: n.many) }
            case .drone: if n.whose > 0 { own(.drone, n, gain: n.many.squareRoot()) } else { feed(.drone, n, many: n.many) }
            case .sea: feed(.sea, n, many: n.many)
            case .water: feed(.water, n, many: n.many)
            case .wind: feed(.wind, n, many: n.many)
            case .rain: feed(.rain, n, many: n.many)
            case .fire:
                feed(.blaze, n, many: n.many)
                feed(.crackle, n, many: n.many * 14)
            case .crickets: feed(.crickets, n, many: n.many)
            case .siren:
                // One of its own, as a dive bomber's, howls as it is told to. A town's winds up and runs down, five seconds each way.
                if n.whose > 0 { own(.siren, n, gain: 1); break }
                wail += 1 / (s.pace * 5)
                // Its power is how loud it is; its pitch is the wail's.
                let soft = 0.35 + 0.65 * min(n.power, 1)
                feed(.siren, n, many: n.many * soft * soft, power: 0.5 - 0.5 * cos(wail * .pi))
            }
        }

        // The place itself is never silent: air moves over it, the sea over a sea fight, and crickets sing in the dark.
        if ambience {
        let air = Din.Noise(sound: .wind, at: [0.5, 0.6], power: 0.35 + 0.25 * sin(Float(ticks) / s.pace * 0.07), many: 1, whose: 0)
        feed(.wind, Din.Noise(sound: .wind, at: [0.3, 0.6], power: air.power, many: 0.25, whose: 0), many: sea ? 0.6 : 0.2)
        feed(.wind, Din.Noise(sound: .wind, at: [0.8, 0.7], power: 1 - air.power, many: 0.25, whose: 0), many: sea ? 0.6 : 0.2)
        if sea { feed(.sea, Din.Noise(sound: .sea, at: [0.2, 0.9], power: 0.5, many: 1, whose: 0), many: 0.7); feed(.sea, Din.Noise(sound: .sea, at: [0.8, 0.9], power: 0.5, many: 1, whose: 0), many: 0.7) }
        else if s.sun < 0 { feed(.crickets, Din.Noise(sound: .crickets, at: [0.2, 0.85], power: 1, many: 3, whose: 0), many: 3); feed(.crickets, Din.Noise(sound: .crickets, at: [0.85, 0.8], power: 1, many: 3, whose: 0), many: 3) }
        }

        // The beds, each where the middle of what feeds it is.
        for v in Voice.allCases where v.rawValue >= Voice.crowd.rawValue {
            for zone in 0..<4 {
                let f = feeds[Int(v.rawValue) * 8 + zone]
                guard f.weight > 0 else { continue }
                let at = f.at / f.weight, h = hears(at, s), power = f.power / f.weight
                // Noise from many throats or engines grows as the root of their number; small sounds by the thousand grow of themselves as they come thicker.
                let grains = v.rawValue >= Voice.melee.rawValue && v.rawValue < Voice.engine.rawValue, steady = v == .crickets
                var gain = bedLoud(v) * h.gain * (grains || steady ? 1 : f.many.squareRoot())
                if v == .crowd { gain *= (0.04 + 0.96 * power * power) * (old ? 1.3 : 1) }
                // Before powder nothing drowned the blows.
                if v == .melee, old { gain *= 1.3 }
                // Whatever is said to be softer close by is softer: but a crowd's power is its fury, feet's their step and hooves' their gait.
                if v != .crowd, v != .march, v != .hooves, v != .harness, v != .siren { gain *= 0.35 + 0.65 * min(power, 1) }
                // Horses at a walk are hardly heard; at a gallop the ground shakes.
                if v == .hooves { gain *= 0.08 + 0.92 * power * power * power }
                // What would be lost under the rest is not made at all.
                if gain * (grains ? (f.many / 100).squareRoot() : 1) < (thrifty ? 0.016 : 0.008) { continue }
                // Arrows are heard overhead after the strings, and come down a second and a half after that.
                let after = v == .hiss ? 0.25 : v == .patter ? 1.7 : 0, delay = h.delay + Int(Float(after) * Synth.rate)
                // Feet keep the drums' time, which comes as late as the drums do.
                let shift = v == .march ? 1 - (Float(h.delay % Int(Synth.rate * 10)) * 1.9 / Synth.rate).truncatingRemainder(dividingBy: 1) : 0
                cues.append(Cue(when: cursor + delay, voice: v, seed: seed(), gain: gain, pan: h.pan, far: h.far, power: power, many: f.many, key: Int32(v.rawValue) << 8 | Int32(zone), hold: hold, bend: v == .march ? shift : 1, era: era))
                // Drums give marching men the step, in the age of powder, by day: nobody beats a drum on a night march.
                if v == .march, s.era == .powder, s.sun > 0, f.many > 400, power > 0.5 {
                    let beat = Int(Synth.rate / 1.9)
                    var k = (cursor + beat - 1) / beat
                    while k * beat < cursor + window {
                        let stroke = k % 8
                        for (half, accent) in [(0, stroke % 4 == 0 ? 1 : 0.55), (1, 0.4)] as [(Int, Float)] where half == 0 || stroke == 2 || stroke == 6 || stroke == 7 {
                            cues.append(Cue(when: k * beat + half * beat / 2 + h.delay, voice: .drum, seed: seed(), gain: loud(.drum) * h.gain * 0.45, pan: h.pan, far: h.far, power: accent, era: era))
                        }
                        k += 1
                    }
                }
            }
        }
        // Where there is a recorded take of a voice for this age, it is played in place of the synthesizer's, as loud as that would have been, and with only
        // as much more air between as the microphone did not have already. Calls stay the houses' own, and a shell's rush has to end with its burst.
        if let bank {
            let age = Int(era)
            for i in cues.indices {
                let v = cues[i].voice
                guard v != .horn, v != .trumpet, v != .whistle, v != .incoming, let amp = bank.amp(v, age: age) else { continue }
                let single = cues[i].key < 0
                guard let take = single ? bank.single(v, age: age, far: cues[i].far, luck: luck()) : bank.loop(v, age: age, place: Int(cues[i].key & 255)) else { continue }
                (cues[i].take, cues[i].gain, cues[i].far) = (Int32(take), cues[i].gain * amp, max(cues[i].far - bank.takes[take].near, 1))
                // No two shots at quite the same pitch; no two loops of a voice in step, each beginning where the others do not and a little off their pitch.
                if single { cues[i].pitch = 0.95 + 0.1 * luck() } else { (cues[i].pitch, cues[i].start) = (0.965 + 0.07 * apart(cues[i].key, 1), apart(cues[i].key, 2)) }
            }
        }
        synth.send(cues)
        cursor += window
        ticks += 1
    }

    /// Eight drum calls, one a house: when each stroke falls, in beats.
    static func drumCall(_ house: Int) -> (SIMD8<Float>, Int) {
        switch ((house % 8) + 8) % 8 {
        case 0: return (SIMD8(0, 1, 2, 4, 5, 6, 0, 0), 6)
        case 1: return (SIMD8(0, 0.5, 1, 2, 3, 0, 0, 0), 5)
        case 2: return (SIMD8(0, 2, 3, 3.5, 4, 0, 0, 0), 5)
        case 3: return (SIMD8(0, 1, 1.5, 2, 3, 3.5, 4, 0), 7)
        case 4: return (SIMD8(0, 0.33, 0.67, 1, 3, 0, 0, 0), 5)
        case 5: return (SIMD8(0, 1.5, 2, 3.5, 4, 0, 0, 0), 5)
        case 6: return (SIMD8(0, 1, 2, 2.5, 3, 3.5, 4, 0), 7)
        default: return (SIMD8(0, 0.5, 2, 2.5, 4, 0, 0, 0), 5)
        }
    }
}
