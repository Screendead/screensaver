import Foundation
import simd
import StrataCore

/// Where and when a fight is heard: its age and kind, how fast it goes, the hour, how wide the ground is in metres, and what the ground gives back.
package struct Venue {
    package var era = Era.powder, action = Action.battle, pace: Float = 8, sun: Float = 1
    package var span = SIMD2<Float>(690, 446), ground = Acoustic.open
    package init(era: Era = .powder, action: Action = .battle, pace: Float = 8, sun: Float = 1, span: SIMD2<Float>? = nil, ground: Acoustic? = nil) {
        (self.era, self.action, self.pace, self.sun) = (era, action, pace, sun)
        // A raid is heard from close by; a sea fight from much nearer than it is.
        self.span = span ?? (action == .raid || action == .rescue ? [120, 78] : action == .sea ? [1100, 710] : [690, 446])
        self.ground = ground ?? (action == .sea ? .water : action == .raid || action == .rescue || action == .streets || action == .siege ? .walled : .open)
    }
    /// Seen from far above, as armies and fleets are: nobody up there hears a man. A raid is seen from close by.
    var overhead: Bool { action != .raid && action != .rescue }
}

/// A taste in mixing a battle seen from above. An army fires without a pause, and heard so it is one noise: so its small arms are heard in spells, with
/// silence between them. How many small arms' shots a second are heard singly in a spell, and how loud; how many big things a second, and how loud; how
/// long a spell and the silence after it are, in seconds, from and to; whether a spell opens with a volley as it was recorded; how loud everything else
/// is under the guns; how near it is all heard from, of what there is in metres, which chooses the recordings: those made about so far off; how much the
/// ground gives back, of its wash and of its echoes; and the ground it is, if not the field's own.
struct Mix {
    var shots: Float = 7, small: Float = 1, bigs: Float = 1.2, big: Float = 1, spell = SIMD2<Float>(1.2, 2.2), lull = SIMD2<Float>(0.7, 1.4), volley = true
    var season: Float = 0.4, reach: Float = 0.12, wet: Float = 0.5, echo: Float = 0.6, ground: Acoustic?
    init(_ taste: Int) {
        switch taste {
        // Close: near, dry and bright, every shot distinct; a gun only now and then.
        case 1: (shots, bigs, big, spell, lull, volley, reach, wet, echo) = (11, 0.35, 0.8, [1, 2], [1.4, 2.2], false, 0.035, 0.2, 0.25)
        // Cannon: almost only the artillery, far and deep, and the musketry a sparkle.
        case 3: (shots, small, bigs, spell, lull, volley, reach, wet, echo, ground) = (2.5, 0.25, 1, [2.6, 4], [2.2, 3], false, 1.5, 1.2, 1.4, .rolling)
        // As it is played: firearms in front, each thing seen one clear sound, and gaps.
        default: break
        }
    }
}

/// What a fight says each tick, made into cues for the synth. Heard at once, however far off: each thing at the moment it is seen. Only recordings are played:
/// a voice the bank has no take of is silent, and so is everything without a bank (but for `--set synth=1`, which lets the synthesizer play what is missing).
/// A battle seen from above is its firearms and nothing under them: small arms as single shots where the firing is seen, a ripple along whichever line
/// is nearest, as many a second as the mix has, in spells with silence between; guns and bursts over them, the largest first, each at the moment it is
/// seen, short, and giving way to the next. No voices, no tread, no bed of any kind by day. What rides, drives, flies or burns is a little seasoning,
/// well under the guns.
final class Score {
    private let synth: Synth, bank: Bank?
    /// The sample at which the next tick's window begins, and how many ticks have been heard.
    private var cursor = 0, ticks = 0
    private var dice: UInt32 = 0x9E37_79B9
    private var cues: [Cue] = []
    /// What feeds each bed this tick: for each voice, sixteen places.
    private struct Feed { var many: Float = 0, power: Float = 0, at = SIMD2<Float>(), weight: Float = 0 }
    private var feeds = [Feed](repeating: Feed(), count: Voice.allCases.count * 16)
    /// When the machine guns of each part of the field fire their next round; how far off whatever has a voice of its own was a tick ago; and the siren's wail.
    private var rounds = [Int](repeating: 0, count: 16), was: [Int32: Float] = [:], wail: Float = 0
    /// How much of each sound there is this tick, the near counting for more, and how many of each may still be heard singly: for fights seen from close by.
    private var all = [Float](repeating: 0, count: Din.Sound.allCases.count), sum = [Float](repeating: 0, count: Din.Sound.allCases.count)
    private var purse = [Float](repeating: 2, count: Din.Sound.allCases.count)
    /// How many big things may still be heard singly, from above: it fills at the mix's rate.
    private var bigs: Float = 1, shots: Float = 1
    /// And how many volleys, bursts of automatic fire and bouts of blows, each a recording of a second or two that is played once and not held.
    private var volleys: Float = 1, bursts: Float = 1, bouts: Float = 1
    /// Whether a spell of firing is being heard, and the sample at which it, or the silence after it, ends.
    private var spell = (on: false, until: 0)
    /// Samples the cues are made ahead of the render: no more than it needs to take them up.
    private static let lead = 512 - Master.ahead

    /// For the workbench and the menu: `mix` 1 to 3 is a taste in mixing, `synth` 1 lets the synthesizer play what there is no recording of, and a voice's
    /// name makes it louder or softer than its own level.
    var trims: [String: Float] = [:] { didSet { (mix, synthetic) = (Mix(Int(trims["mix"] ?? 2)), trims["synth"] == 1) } }
    private var mix = Mix(2), synthetic = false
    /// On battery: only what is plainly heard is made.
    var thrifty = false
    /// For the workbench, if it asks: every big thing that was given a sound, with the sample it begins at and where on the field it is, to hold against the
    /// frame it is first seen in.
    var journal: [(when: Int, voice: Voice, at: SIMD2<Float>, take: Int)]?
    private var places: [UInt32: SIMD2<Float>] = [:]

    init(_ synth: Synth) { (self.synth, bank) = (synth, synth.bank) }
    /// A new fight: its first tick begins at once.
    func reset(seed: UInt32) { (cursor, ticks, dice, was, bigs, shots, spell) = (0, 0, seed &* 747_796_405 | 1, [:], 1, 1, (false, 0)); rounds = [Int](repeating: 0, count: 16) }
    /// The ground a fight is heard on: its own, or the mix's.
    func ground(_ s: Venue) -> Acoustic { s.overhead ? mix.ground ?? s.ground : s.ground }

    private struct Heard { var gain: Float, pan: Float, far: Float }
    /// How a place on the field reaches the ears of someone a little above the near edge of it: softer and duller the farther, and no later.
    private func hears(_ at: SIMD2<Float>, _ s: Venue) -> Heard {
        let d = (at - SIMD2(0.5, 0.82)) * s.span, height = max(0.06 * s.span.x, 4), far = (d.x * d.x + d.y * d.y + height * height).squareRoot(), near = 0.05 * s.span.x
        return Heard(gain: pow(near / max(far, near), 0.75), pan: min(max((at.x - 0.5) * 2, -1), 1), far: far)
    }
    private func luck() -> Float { chance(&dice) }
    private func seed() -> UInt32 { dice = dice &* 1_664_525 &+ 1_013_904_223; return dice }
    /// Something of a bed's own, 0 to 1, the same every tick: where in its loop it begins, how far off the others' pitch it is.
    private func apart(_ key: Int32, _ salt: UInt32) -> Float { Float((UInt32(bitPattern: key) &* 2_654_435_761 &+ salt &* 40503) >> 8 & 0xFFFF) / 65536 }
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
        default: return 4
        }
    }

    /// How loud a recording is played close by. A single take, of full scale: they are not levelled, and a bomb is the most there is. A loop, whose
    /// loudest stretch measures 1, well under them.
    private func recorded(_ v: Voice) -> Float {
        switch v {
        case .bomb, .magazine: return 1
        case .rattle: return 0.89
        case .blast: return 0.84
        case .cannon, .gun, .breach, .musketry, .rifles: return 0.8
        case .musket, .rifle: return 0.72
        case .mortar, .flashbang, .round: return 0.6
        case .launch, .crash, .melee: return 0.5
        case .catapult: return 0.45
        case .splash: return 0.4
        case .incoming: return 0.3
        case .suppressed: return 0.2
        case .radio: return 0.15
        // Arrows and stones, where there are as many a second as `Reel.reference` says.
        case .strings, .hiss, .patter, .stones: return 0.06
        // Engines, for each one of the many.
        case .engine, .clatter: return 0.02
        case .propeller: return 0.04
        case .jet: return 0.08
        case .rotor: return 0.06
        case .drone: return 0.03
        case .hooves: return 0.07
        // The place itself.
        case .crickets: return 0.006
        case .sea: return 0.02
        case .siren: return 0.03
        default: return 0.015
        }
    }
    /// How many samples a single thing seen from above is heard for before it falls away: it belongs to the picture, and is gone with it. 0: all of it.
    private func lasts(_ v: Voice) -> Int32 {
        switch v {
        case .musket, .rifle, .round: return Int32(0.7 * Synth.rate)
        case .cannon, .gun, .mortar, .launch, .blast: return Int32(1.2 * Synth.rate)
        case .bomb: return Int32(1.6 * Synth.rate)
        case .magazine: return Int32(4 * Synth.rate)
        default: return 0
        }
    }
    /// The voices of what is big enough to be seen from above, and of the place itself: what the mix's `big` and `bed` turn up or down; the rest is the mass.
    private func big(_ v: Voice) -> Bool { v.big }
    private func small(_ v: Voice) -> Bool {
        v == .musket || v == .rifle || v == .round || v == .suppressed || v == .strings || v == .hiss || v == .patter || v == .stones || v == .melee || v == .musketry || v == .rifles || v == .rattle
    }
    /// What may stand in for a voice the bank has no take of in an age: a bomb or a magazine is a burst, a mortar a gun.
    private func kin(_ v: Voice) -> Voice? { v == .magazine ? .bomb : v == .bomb ? .blast : v == .mortar ? .gun : nil }

    // How loud the synthesizer's own voices are beside each other, for whoever asks for them.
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

    /// One tick of a fight, which is seen from `start` on (a sample of the synth's clock; if nobody says, from where the last tick's time ended). Its noises
    /// are heard over the time the tick is seen for, each at its own moment where it has one, or the whole would pulse with the ticks.
    /// `air`: with the place's own sounds under it.
    func hear(_ din: Din, on s: Venue, from start: Int? = nil, air ambience: Bool = true) {
        // Told to leave the place's own sounds out, it is being asked for one sound alone: then there are no spells either, and every sound is heard.
        if !ambience { spell = (true, .max) }
        let window = Int(Synth.rate / max(s.pace, 1)), now = synth.now, era = Int8(Era.allCases.firstIndex(of: s.era)!), age = Int(era), hold = Int32(window * 5 / 2 + 4096)
        if let start { cursor = start } else if cursor < now + Score.lead || cursor > now + Score.lead + 3 * window { cursor = now + Score.lead }
        defer { cursor += window; ticks += 1 }
        // No recordings: silence.
        guard bank != nil || synthetic else { return }
        cues.removeAll(keepingCapacity: true)
        for i in feeds.indices { feeds[i] = Feed() }
        let sea = s.action == .sea, above = s.overhead
        for i in all.indices { (all[i], sum[i]) = (0, 0); let most = singly(Din.Sound(rawValue: i)!); purse[i] = min(purse[i] + most / s.pace, max(most / 2, most < 1 ? 1 : 3)) }
        for n in din.noises { let g = hears(n.at, s).gain; (all[n.sound.rawValue], sum[n.sound.rawValue]) = (all[n.sound.rawValue] + n.many * g * g, sum[n.sound.rawValue] + n.many) }
        // A spell of small arms begins with whatever is ready to fire, and with a volley if the mix has them; a silence begins with nothing owed.
        if above, cursor >= spell.until {
            spell.on.toggle()
            let long = spell.on ? mix.spell : mix.lull
            spell.until = cursor + Int((long.x + (long.y - long.x) * luck()) * Synth.rate)
            (shots, volleys) = spell.on ? (mix.shots * 0.25, mix.volley ? 1 : 0) : (0, 0)
        }
        bigs = min(bigs + mix.bigs / s.pace, 1.5)
        if !above || spell.on { shots = min(shots + mix.shots / s.pace, max(mix.shots * 0.7, 2)) }

        /// A single sound at its moment of this tick, or at any if it has none, or `after` seconds past that.
        func one(_ v: Voice, _ n: Din.Noise, gain: Float = 1, power: Float? = nil, after: Float = 0, spread: Float = 0.02) {
            let jitter = n.moment >= 0 ? SIMD2<Float>() : SIMD2(luck() - 0.5, luck() - 0.5) * spread, h = hears(n.at + jitter, s)
            // What is said to be half as loud close by is so, whatever else its power makes of it.
            // From far above the far side of the field is hardly farther off than the near: what is there is a little softer, and no less a shot.
            let soft = above ? (0.6 + 0.4 * min(n.power, 1)) * pow(h.gain, 0.4) / h.gain : 0.35 + 0.65 * min(n.power, 1), when = cursor - Master.ahead + Int((n.moment >= 0 ? n.moment : luck()) * Float(window)) + Int(after * Synth.rate)
            cues.append(Cue(when: max(when, now + Score.lead), voice: v, seed: seed(), gain: gain * soft * h.gain * (0.82 + 0.18 * luck()), pan: h.pan, far: h.far, power: power ?? n.power,
                            hold: above ? lasts(v) : 0, era: era, whose: Int8(truncatingIfNeeded: n.whose)))
            if journal != nil { places[cues[cues.count - 1].seed] = n.at }
        }
        /// Feeds the bed of `v`: one of its two halves of the field, or the place of its own that is given.
        func feed(_ v: Voice, _ n: Din.Noise, many: Float, power: Float? = nil, place: Int? = nil) {
            let zone = place ?? (n.at.x < 0.5 ? 0 : 1), h = hears(n.at, s), w = many * h.gain * h.gain
            feeds[Int(v.rawValue) * 16 + zone].many += many
            feeds[Int(v.rawValue) * 16 + zone].power += (power ?? n.power) * w
            feeds[Int(v.rawValue) * 16 + zone].at += n.at * w
            feeds[Int(v.rawValue) * 16 + zone].weight += w
        }
        /// Keeps up a bed of its own for one thing that moves, with the shift of pitch its coming or going makes.
        func own(_ v: Voice, _ n: Din.Noise, gain: Float, many: Float? = nil, power: Float? = nil) {
            let key = Int32(v.rawValue) << 8 | Int32(16 + abs(n.whose) % 230), h = hears(n.at, s), before = was[key] ?? h.far
            was[key] = h.far
            let nearing = (before - h.far) * s.pace / 343
            cues.append(Cue(when: cursor, voice: v, seed: seed(), gain: gain * (0.35 + 0.65 * min(power ?? n.power, 1)) * h.gain, pan: h.pan, far: h.far,
                            power: min((power ?? n.power) * (v == .rotor ? 1 + 2 * max(nearing, 0) : 1), 1.5), many: many ?? n.many, key: key, hold: hold, bend: 1 / min(max(1 - nearing, 0.6), 1.6), era: era))
        }
        /// From close by, of something there may be too much of to hear each: as many singly as its purse holds, the nearer and the more the likelier, and
        /// when that is not all of them, all into a bed, if it has one.
        func mass(_ single: Voice, _ bed: Voice?, _ n: Din.Noise, gain: Float = 1, power: Float? = nil, spread: Float = 0.05) {
            let k = n.sound.rawValue, h = hears(n.at, s), left = max(purse[k], 0), dense = sum[k] > left
            let share = dense ? left * n.many * h.gain * h.gain / max(all[k], 1e-6) : n.many
            for _ in 0..<Int(share + luck()) { one(single, n, gain: gain, power: power, spread: spread); purse[k] -= 1 }
            if dense, let bed { feed(bed, n, many: n.many * s.pace) }
        }
        var seen: [(Voice, Din.Noise)] = [], fire: [(Voice, Din.Noise)] = [], blows: [Din.Noise] = []
        for n in din.noises where n.many > 0 && n.power > 0 {
            switch n.sound {
            // Men, heard one by one only from close by.
            // Nobody's voice is heard, from above or from close by: a fight is its arms.
            case .neigh where !above: one(.neigh, n)
            case .elephant where !above: one(.elephant, n)
            case .dog where !above: one(.dog, n)
            // Blades and shields are heard where there are no firearms to drown them: from above as bouts of real blows, a second or two and then a gap.
            case .clash: if !above { mass(n.power > 0.5 ? .clink : .knock, .melee, n) } else if era < 3 { blows.append(n) }
            case .thud where !above: mass(.thud, .falls, n)
            // Word given, where there is a recording of it: the houses' own calls were tones, and are gone.
            case .drum where !above: one(.drum, n, power: min(n.power * 2, 1))
            case .bell where !above: one(.bell, n)
            case .flare where !above: one(.flare, n)
            case .telephone where !above:
                let h = hears(n.at, s)
                for k in 0..<20 { cues.append(Cue(when: cursor + k * Int(Synth.rate / 21), voice: .gong, seed: seed(), gain: h.gain * (0.8 + 0.2 * luck()), pan: h.pan, far: h.far, power: k % 2 == 0 ? 1 : 0, era: era)) }
            case .radio where !above:
                let h = hears(n.at, s), begins = cursor + Int(luck() * Float(window))
                cues.append(Cue(when: begins, voice: .squelch, seed: seed(), gain: h.gain, pan: h.pan, far: h.far, era: era))
                cues.append(Cue(when: begins + 2400, voice: .radio, seed: seed(), gain: h.gain, pan: h.pan, far: h.far, power: n.power, era: era))
            // Small arms.
            case .arrows:
                if above { feed(.strings, n, many: n.many * s.pace) } else { mass(.twang, .strings, n) }
                feed(.hiss, n, many: n.many * s.pace)
                feed(.patter, n, many: n.many * s.pace)
            case .stone: if above { feed(.stones, n, many: n.many * s.pace) } else { mass(.pebble, .stones, n) }
            case .musket: if above { fire.append((.musket, n)) } else { mass(.musket, .musketry, n) }
            case .rifle: if above { fire.append((.rifle, n)) } else { mass(.rifle, .rifles, n) }
            case .automatic:
                let each = Float(s.era == .greatWar ? 8.2 : s.era == .worldWar ? 13.5 : 11) * (n.power > 0.8 ? 0.6 : 1)
                if above { fire.append((.rattle, n)); break }
                // From close by each gun keeps its own time from tick to tick: slow and heavy in the first war, a tearing sheet in the second.
                let zone = min(Int(n.at.x * 4), 3) + (n.at.y < 0.5 ? 0 : 4), guns = min(Int(n.many + 0.5), 2), h = hears(n.at, s)
                for g in 0..<max(guns, 1) {
                    var next = rounds[zone * 2 + g]
                    if next < cursor - window || next > cursor + 2 * window { next = cursor + Int(luck() * Synth.rate / each) }
                    while next < cursor + window {
                        cues.append(Cue(when: next, voice: .round, seed: seed(), gain: h.gain * (0.85 + 0.3 * luck()), pan: h.pan, far: h.far, power: n.power > 0.8 ? 1 : 0.25 + 0.3 * n.power, era: era))
                        next += Int(Synth.rate / each * (0.96 + 0.08 * luck()))
                    }
                    rounds[zone * 2 + g] = next
                }
                if n.many > 2 { feed(.rattle, n, many: (n.many - 2) * each) }
            case .suppressed where !above: for _ in 0..<min(Int(n.many + luck()), 3) { one(.suppressed, n) }
            // What is big enough to be seen from anywhere.
            case .catapult: seen.append((.catapult, n))
            case .crash: seen.append((.crash, n))
            case .cannon: seen.append((.cannon, n))
            case .gun: seen.append((.gun, n))
            case .mortar: seen.append((.mortar, n))
            case .launch: seen.append((.launch, n))
            case .blast: seen.append((.blast, n))
            case .bomb: seen.append((.bomb, n))
            case .breach: seen.append((.breach, n))
            case .flashbang: seen.append((.flashbang, n))
            case .magazine: seen.append((.magazine, n))
            case .splash: seen.append((.splash, n))
            case .incoming where !above: mass(.incoming, nil, n, power: 1)
            // What goes on and on.
            case .digging where !above: feed(.digging, n, many: n.many * 0.45)
            case .hooves: feed(.hooves, n, many: n.many * 4 * (1.5 + n.power))
            case .windlass: feed(.windlass, n, many: n.many * 3.1)
            case .timber: feed(.timber, n, many: n.many * 0.7)
            case .oars: feed(.oars, n, many: n.many * 2)
            case .engine: if n.whose > 0 { own(.engine, n, gain: 1) } else { feed(.engine, n, many: n.many) }
            case .tracks: feed(.clatter, n, many: n.many * (8 + 16 * n.power))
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
                let soft = 0.35 + 0.65 * min(n.power, 1)
                feed(.siren, n, many: n.many * soft * soft, power: 0.5 - 0.5 * cos(wail * .pi))
            default: break
            }
        }

        // The big things: from close by all of them; from above the largest and nearest first, a burst before a gun, as many as the mix allows in a
        // second, and no more.
        if above {
            func weight(_ v: Voice, _ n: Din.Noise) -> Float { let g = hears(n.at, s).gain; return (v == .magazine ? 100 : v == .bomb ? 4 : v == .blast ? 2 : 1) * (0.35 + 0.65 * min(n.power, 1)) * g * g }
            for (v, n) in seen.sorted(by: { weight($0.0, $0.1) > weight($1.0, $1.1) }) where bigs >= 1 || v == .magazine { bigs -= 1; one(v, n) }
            // Small arms: single shots where the firing is, as many a second as the mix has. Most of them go to whichever part of the field counts for most,
            // near and firing hard, so that a line's volley is heard as its own ripple of shots, and its silence as a silence.
            let single = fire.filter { $0.0 != .rattle }, weights = single.map { _, n -> Float in let g = hears(n.at, s).gain, w = n.many * g * g; return w * w }, total = weights.reduce(0, +)
            for ((v, n), w) in zip(single, weights) where total > 0 && spell.on {
                let share = max(shots, 0) * w / total
                for _ in 0..<min(Int(share + luck()), Int(n.many + 0.999)) { shots -= 1; one(v, n, power: 1, spread: 0.05) }
            }
            // And where the most of them fire together, a volley as it was recorded, its shots and their echo; a machine gun's burst, whole, and no
            // second one over it; a bout of blows. Each is played once, and the next one not before its purse has filled again: the gaps are part of it.
            func loudest(_ all: [Din.Noise], atLeast: Float) -> Din.Noise? {
                all.filter { $0.many >= atLeast }.max { let a = hears($0.at, s).gain, b = hears($1.at, s).gain; return $0.many * a * a < $1.many * b * b }
            }
            (bursts, bouts) = (min(bursts + 0.55 / s.pace, 1), min(bouts + 0.5 / s.pace, 1))
            if volleys >= 1, let n = loudest(single.filter { $0.0 == .musket }.map(\.1), atLeast: 4) { volleys -= 1; one(.musketry, n, power: 1) }
            if volleys >= 1, let n = loudest(single.filter { $0.0 == .rifle }.map(\.1), atLeast: 3) { volleys -= 1; one(.rifles, n, power: 1) }
            if bursts >= 1, let n = loudest(fire.filter { $0.0 == .rattle }.map(\.1), atLeast: 0) { bursts -= 1; one(.rattle, n, power: 1, spread: 0.05) }
            if bouts >= 1, let n = loudest(blows, atLeast: 6) { bouts -= 1; one(.melee, n, power: 1, spread: 0.04) }
        } else {
            for (v, n) in seen { for k in 0..<min(Int(n.many + luck()), v == .launch ? 10 : 4) { one(v, n, after: v == .launch ? Float(k) * (0.14 + 0.1 * luck()) : 0, spread: 0.05) } }
        }

        // The place itself: the sea over a sea fight, the night's own sound in the dark. By day there is nothing under the guns.
        if ambience {
            if sea { feed(.sea, Din.Noise(sound: .sea, at: [0.2, 0.9], power: 0.5), many: 0.7); feed(.sea, Din.Noise(sound: .sea, at: [0.8, 0.9], power: 0.5), many: 0.7) }
            else if s.sun < 0 { feed(.crickets, Din.Noise(sound: .crickets, at: [0.25, 0.85]), many: 3); feed(.crickets, Din.Noise(sound: .crickets, at: [0.8, 0.8]), many: 3) }
        }

        // The beds, each where the middle of what feeds it is.
        for v in Voice.allCases where v.rawValue >= Voice.crowd.rawValue {
            for zone in 0..<16 {
                let f = feeds[Int(v.rawValue) * 16 + zone]
                guard f.weight > 0 else { continue }
                let at = f.at / f.weight, h = hears(at, s), power = f.power / f.weight
                // Noise from many throats or engines grows as the root of their number; small sounds by the thousand grow of themselves as they come thicker.
                let grains = v.rawValue >= Voice.melee.rawValue && v.rawValue < Voice.engine.rawValue, steady = v == .crickets
                var gain = h.gain * (grains || steady ? 1 : f.many.squareRoot())
                // Horses at a walk are hardly heard; at a gallop the ground shakes.
                if v == .hooves { gain *= 0.08 + 0.92 * power * power * power }
                // Whatever is said to be softer close by is softer: but hooves' power is their gait.
                if v != .hooves, v != .siren { gain *= 0.35 + 0.65 * min(power, 1) }
                cues.append(Cue(when: cursor, voice: v, seed: seed(), gain: gain, pan: h.pan, far: h.far, power: power, many: f.many, key: Int32(v.rawValue) << 8 | Int32(zone), hold: hold, era: era))
            }
        }

        // Each cue gets its recording, if the bank has one for this age and it is in memory: one made about as far off as the mix hears it from, as loud as
        // the mix has that voice, and with only as much more air between as the microphone did not have already. What has none is left out.
        let ready = bank?.ready(age) ?? false
        var kept = 0
        for i in cues.indices {
            var c = cues[i]
            let v = c.voice, single = c.key < 0, taste = !above ? 1 : big(v) ? mix.big : small(v) ? mix.small : mix.season, trim = trims.isEmpty ? 1 : trims["\(v)"] ?? 1
            let reach = above ? mix.reach : 1, far = c.far * reach
            var take: Int?
            if let bank, ready, v != .incoming {
                // A voice's two halves of the field play two recordings of it.
                // A shell's burst is a field gun's or a heavy one's by its size, which is how far off it was recorded; and of machine guns the one at 5 m.
                let (off, sharp): (Float, Float) = v == .blast ? (c.power > 0.65 ? 60 : 40, 60) : v == .rattle ? (5, 4) : (far, 4)
                take = single ? bank.single(v, age: age, far: off, luck: luck(), sharp: sharp) ?? kin(v).flatMap { bank.single($0, age: age, far: far, luck: luck()) } : bank.loop(v, age: age, place: Int(c.key & 1))
            }
            if let take, let bank {
                // A firearm's take has its distance and its echo in it, and is not made duller: the crack is the point.
                (c.take, c.gain, c.far) = (Int32(take), c.gain * recorded(v) * (v == .blast && bank.takes[take].near < 50 ? 0.7 : 1) * taste * trim, single && (big(v) || small(v)) ? 1 : max(far - bank.takes[take].near, 1))
                if above { (c.wet, c.echo) = (mix.wet, mix.echo) }
                // No two shots at quite the same pitch; no two loops of a voice in step, each beginning where the others do not and a little off their pitch.
                if single { c.pitch = 0.97 + 0.06 * luck() } else { (c.pitch, c.start) = (0.965 + 0.07 * apart(c.key, 1), apart(c.key, 2)) }
            } else if synthetic, !single || v.rawValue < Voice.crowd.rawValue {
                (c.gain, c.far) = (c.gain * (single ? level(v) : bedLevel(v)) * taste * trim, far)
            } else { continue }
            // What would be lost under the rest is not made at all.
            if !single, c.gain * (v.rawValue >= Voice.melee.rawValue && v.rawValue < Voice.engine.rawValue ? (c.many / Reel.reference(v)).squareRoot() : 1) < (thrifty ? 0.004 : 0.0015) { continue }
            if let at = places[c.seed] { journal?.append((c.when + Master.ahead, v, at, Int(c.take))) }
            cues[kept] = c
            kept += 1
        }
        cues.removeLast(cues.count - kept)
        places.removeAll(keepingCapacity: true)
        synth.send(cues)
    }
}
