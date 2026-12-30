import Foundation
import simd
import StrataCore

/// Where and when a fight is heard: its age and kind, how fast it goes, the hour, how wide the ground is in metres, and what the ground gives back.
package struct Venue {
    package var era = Era.powder, action = Action.battle, pace: Float = 8, sun: Float = 1
    package var span = SIMD2<Float>(690, 446), ground = Acoustic.open
    /// What the picture shows of the field, if not all of it: its middle, and half of it either way, each of 0 to 1.
    package var frame: (middle: SIMD2<Float>, half: SIMD2<Float>)?
    package init(era: Era = .powder, action: Action = .battle, pace: Float = 8, sun: Float = 1, span: SIMD2<Float>? = nil, ground: Acoustic? = nil) {
        (self.era, self.action, self.pace, self.sun) = (era, action, pace, sun)
        // A raid is heard from close by; a sea fight from much nearer than it is.
        self.span = span ?? (action == .raid || action == .rescue ? [120, 78] : action == .sea ? [1100, 710] : [690, 446])
        self.ground = ground ?? (action == .sea ? .water : action == .raid || action == .rescue || action == .streets || action == .siege ? .walled : .open)
    }
    /// Seen from far above, as armies and fleets are: nobody up there hears a man. A raid is seen from close by.
    var overhead: Bool { action != .raid && action != .rescue }
}

/// How a fight is mixed: how loud the largest burst is, a single shot of small arms, a recorded volley, a machine gun's burst and a gun that fires; and of a
/// volley of arrows the strings, the flight and the fall: firearms in front, for a shot is a crack and a shell a long heavy body, and at the same height the shell drowns it; how near small arms are heard from, of what there is in metres, which chooses the recordings: those made about so far off; and how much
/// the ground gives back, of its wash and of its echoes, which is little: a recording has its own, and dies away with what is seen.
struct Mix { var shell: Float = 0.6, shot: Float = 0.7, volley: Float = 1, burst: Float = 1.4, gun: Float = 0.9, strings: Float = 0.65, flight: Float = 0.6, fall: Float = 0.5, reach: Float = 0.12, wet: Float = 0.25, echo: Float = 0.25 }

/// What a fight says each tick, made into cues for the synth. Heard at once, however far off: each thing at the moment it is seen. Only recordings are played:
/// a voice the bank has no take of is silent, and so is everything without a bank (but for `--set synth=1`, which lets the synthesizer play what is missing).
/// From above, what is seen is heard: every burst and every gun that is drawn has its sound, at its moment and its place, as long as it is large and as
/// loud as it is large beside the largest this fight has shown, and, where they come thick, at full only in the thick of the fight, where the eye is; and nothing big is heard that is not seen:
/// where the picture shows a part of the field, what goes on in the rest of it is dull thunder behind what is shown. Small arms crackle under them as they fire from tick to tick: single shots as many as an ear tells
/// apart, a recorded volley or a machine gun's burst where a whole unit fires. Bowmen loose together: a volley is its strings, then a rush through the air for
/// as long as its arrows are seen to fly, and where they come down and not before, their fall. Firearms lead where there are any, the guns' claps and the volleys
/// before what their shot does when it lands; before them, steel on steel and hooves. No voices. Under it all, and alone between attacks, the place
/// and what moves on it: wind, the sea, steps, hooves, engines. Every kind of fight is played as loud as the others (`loud`).
final class Score {
    private let synth: Synth, bank: Bank?
    /// The sample at which the next tick's window begins, and how many ticks have been heard.
    private var cursor = 0, ticks = 0
    private var dice: UInt32 = 0x9E37_79B9
    private var cues: [Cue] = []
    /// What feeds each bed this tick: for each voice, sixteen places.
    private struct Feed { var many: Float = 0, power: Float = 0, at = SIMD2<Float>(), weight: Float = 0 }
    private var feeds = [Feed](repeating: Feed(), count: Voice.allCases.count * 16)
    /// How far off whatever has a voice of its own was a tick ago; and the siren's wail.
    private var was: [Int32: Float] = [:], wail: Float = 0
    /// How much of each sound there is this tick, the near counting for more, and how many of each may still be heard singly: for fights seen from close by.
    private var all = [Float](repeating: 0, count: Din.Sound.allCases.count), sum = [Float](repeating: 0, count: Din.Sound.allCases.count)
    private var purse = [Float](repeating: 2, count: Din.Sound.allCases.count)
    /// For each part of the field and voice, or, below 0, each gun at sea, the tick before which no other volley, burst or bout is begun there: one lasts a second or two. And the
    /// ticks at which the machine guns' bursts now sounding end.
    private var again: [Int: Int] = [:], bursting: [Int] = []
    /// How many arrows have been loosed in each part of the field in the last half second or so, and how many have come down there; the ticks at which the
    /// flights now heard end; and the ticks at which the volleys that led the others land, and the one before which no other leads.
    private var loosed = [Float](repeating: 0, count: parts), landed = [Float](repeating: 0, count: parts), aloft: [Int] = [], led: [Int] = [], next = 0
    private static let parts = Battle.heardAcross * Battle.heardDown
    /// The tick before which nobody else is heard to call.
    private var silent = 0
    /// The largest burst this fight has shown, in points, which the others are measured by; the thick of the fight, where the eye is; and how many
    /// big things a second are seen of late, by size.
    private var largest: Float = 4, eye = SIMD2<Float>(0.5, 0.5), rates = [Float](repeating: 0, count: 8)
    /// Which of eight sorts a size is, each half as large again as the one before, from 3 points; a gun that fires is of the least.
    private func sort(_ size: Float) -> Int { min(max(Int(log(max(size, 1) / 3) / log(1.5) + 1), 0), 7) }
    /// How many things a second are seen that are as large as this or larger. While it is three or fewer, each is as loud as it is large wherever it
    /// is. As they come thicker, those away from the eye fall back, by up to 13 dB at twelve a second, and the eye takes in less, so that of twenty
    /// alike a second three or so are close and loud and the others thunder behind them; while a few large ones among many small stay as they are.
    private func thickness(of size: Float) -> Float { rates[sort(size)...].reduce(0, +) }
    /// For a film: the sample its first frame's time begins at and how many samples a frame lasts. What is seen is then heard from the beginning of
    /// the frame that first shows it, as it would be on a screen that draws many more frames than a film has.
    var film: (from: Int, frame: Double)?
    /// Samples the cues are made ahead of the render: no more than it needs to take them up.
    static let lead = 512

    /// For the workbench and the menu: `synth` 1 lets the synthesizer play what there is no recording of, `level` makes all of it louder or softer,
    /// and a voice's name that voice.
    var trims: [String: Float] = [:] { didSet { synthetic = trims["synth"] == 1 } }
    private var mix = Mix(), synthetic = false
    /// Samples by which what the Mac plays sound through is slower than its screen: whatever is told of before its moment is begun so much sooner.
    var slow = 0
    /// On battery: only what is plainly heard is made.
    var thrifty = false
    /// For the workbench, if it asks: every single thing that was given a sound, with the sample it is heard at, where on the field it is, its take, how
    /// large it is drawn, how loud its loudest sample is and which battery fired it, to hold against the frame it is first seen in.
    var journal: [(when: Int, voice: Voice, at: SIMD2<Float>, take: Int, size: Float, level: Float, battery: Int)]?
    private var places: [UInt32: (at: SIMD2<Float>, size: Float)] = [:]

    init(_ synth: Synth) { (self.synth, bank) = (synth, synth.bank) }
    /// A new fight: its first tick begins at once.
    func reset(seed: UInt32) { (aloft, led, next) = ([], [], 0); (loosed, landed) = ([Float](repeating: 0, count: Score.parts), [Float](repeating: 0, count: Score.parts)); (cursor, ticks, dice, was, again, bursting, largest, eye) = (0, 0, seed &* 747_796_405 | 1, [:], [:], [], 4, [0.5, 0.5]); rates = [Float](repeating: 0, count: 8); silent = 0 }

    private struct Heard { var gain: Float, pan: Float, far: Float, hush: Float, beyond: Float }
    /// How a place on the field reaches the ears of someone a little above the near edge of it: softer and duller the farther, and no later. `wide`: how far from there it may be, for what is
    /// only known to be somewhere in a part of the field.
    private func hears(_ at: SIMD2<Float>, _ s: Venue, wide: SIMD2<Float> = .zero) -> Heard {
        let d = (at - SIMD2(0.5, 0.82)) * s.span, height = max(0.06 * s.span.x, 4), far = (d.x * d.x + d.y * d.y + height * height).squareRoot(), near = 0.05 * s.span.x
        var h = Heard(gain: pow(near / max(far, near), 0.75), pan: min(max((at.x - 0.5) * 2, -1), 1), far: far, hush: 1, beyond: 0)
        // What nobody sees is 12 dB softer as soon as it is out of the picture, and 20 half a picture further off: a clap must have its flash.
        if let f = s.frame {
            h.pan = min(max((at.x - f.middle.x) / f.half.x, -1), 1)
            h.beyond = max(simd_reduce_max(simd_max(simd_abs(at - f.middle) - wide, .zero) / f.half) - 1, 0)
            h.hush = pow(10, -(12 * min(h.beyond / 0.08, 1) + 8 * min(h.beyond, 1)) / 20)
        }
        return h
    }
    /// Half of a part of the field, as a battle's men count what they do in (Battle.heardAcross).
    private static let part = 0.5 / SIMD2<Float>(Float(Battle.heardAcross), Float(Battle.heardDown))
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
        case .arrows, .arrowfall, .cannon, .gun, .mortar, .blast, .splash: return 4
        case .thud, .bomb, .catapult, .crash, .incoming: return 3
        case .shout: return 2.5
        case .scream: return 1
        default: return 4
        }
    }

    /// How loud a recording is played close by. A single take, of full scale: they are not levelled, and a bomb is the most there is. A loop, whose
    /// loudest stretch measures 1, well under them.
    private func recorded(_ v: Voice, loop: Bool = false) -> Float {
        switch v {
        // Blades as a bed under their bouts.
        case .melee where loop: return 0.25
        case .bomb, .magazine: return 1
        case .rattle: return 0.89
        case .blast: return 0.84
        case .cannon, .gun, .breach, .musketry, .rifles: return 0.8
        case .musket, .rifle: return 0.72
        case .mortar, .flashbang, .round: return 0.6
        case .launch, .crash, .melee: return 0.5
        case .plates: return 0.8
        case .catapult: return 0.45
        case .splash: return 0.4
        case .incoming: return 0.3
        case .suppressed: return 0.2
        case .radio: return 0.15
        // Arrows and stones, where there are as many a second as `Reel.reference` says.
        case .strings, .hiss, .patter, .stones: return 0.2
        case .wheels: return 0.25
        case .oars: return 0.2
        case .march: return 0.03
        // Engines, for each one of the many.
        case .engine, .clatter: return 0.05
        case .propeller: return 0.04
        case .jet: return 0.08
        case .rotor: return 0.06
        case .drone: return 0.03
        case .hooves: return 0.35
        // The place itself.
        case .crickets: return 0.034
        case .wind: return 0.028
        case .timber: return 0.1
        case .sea: return 0.12
        case .siren: return 0.03
        default: return 0.015
        }
    }
    /// How loud the loudest sample of a call is beside a gun's: a tone that is held is far louder to the ear than a clap as high, so that by these all
    /// come out as the loudest cannons do. Measured, in LUFS over 0.4 s.
    private func call(_ v: Voice) -> Float { v == .whistle ? 0.42 : v == .bell ? 0.35 : 0.75 }
    private func small(_ v: Voice) -> Bool {
        v == .musket || v == .rifle || v == .round || v == .suppressed || v == .strings || v == .hiss || v == .patter || v == .stones || v == .melee || v == .musketry || v == .rifles || v == .rattle
    }
    /// What comes out of a gun, whose shots all sound alike.
    private func fired(_ v: Voice) -> Bool { v == .cannon || v == .gun || v == .mortar || v == .launch || v == .musket || v == .rifle || v == .round || v == .suppressed }
    /// How loud a kind of fight is played, its single sounds and its beds, so that all come out as loud as each other while they are fought: about
    /// -18 LUFS. A fight of blades has no guns to fill it, and twenty men in a house are few; each is turned up by what it lacks. Measured, not
    /// reckoned: tools/sound/loud.py over a minute of each.
    private func loud(_ s: Venue) -> (single: Float, bed: Float) {
        let level = trims["level"] ?? 1
        var (single, bed): (Float, Float)
        switch s.action {
        case .raid, .rescue: (single, bed) = (1.35, 1)
        case .sea:
            switch s.era {
            // Bronze's ships lie side by side, and ten times as many come to blows.
            case .bronze: (single, bed) = (0.5, 0.48)
            case .antiquity: (single, bed) = (0.65, 1.3)
            case .medieval: (single, bed) = (0.62, 1.7)
            case .powder: (single, bed) = (0.58, 0.85)
            case .greatWar: (single, bed) = (0.48, 0.8)
            case .drones: (single, bed) = (0.6, 1)
            default: (single, bed) = (0.75, 0.9)
            }
        case .siege:
            switch s.era {
            case .bronze: (single, bed) = (0.88, 1.35)
            case .antiquity: (single, bed) = (0.58, 0.9)
            case .powder: (single, bed) = (0.6, 0.8)
            default: (single, bed) = (0.7, 1.1)
            }
        case .trenches: (single, bed) = (0.58, 0.6)
        case .streets: (single, bed) = s.era == .drones ? (1.25, 1.25) : s.era == .jets ? (0.95, 1.2) : (1.15, 1.45)
        default:
            switch s.era {
            case .bronze: (single, bed) = (0.28, 0.46)
            case .antiquity, .medieval: (single, bed) = (0.2, 0.32)
            case .powder: (single, bed) = (0.46, 0.19)
            case .drones: (single, bed) = (0.62, 0.6)
            default: (single, bed) = (0.42, 0.52)
            }
        }
        return (single * level, bed * level)
    }
    /// The place's own sounds, which are as loud in every kind of fight.
    private func place(_ v: Voice) -> Bool { v == .wind || v == .sea || v == .timber || v == .crickets || v == .rain || v == .water }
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
        case .crash, .plates: return 0.45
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
        case .wind: return 0.03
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
        let window = Int(Synth.rate / max(s.pace, 1)), now = synth.now, era = Int8(Era.allCases.firstIndex(of: s.era)!), age = Int(era), hold = Int32(window * 5 / 2 + 4096)
        // The synth's clock goes by whole buffers: from tick to tick its steps are evened out, and only what is a tick off or more is set right at once.
        if let start { cursor = abs(start - cursor) < window ? cursor + (start - cursor) / 8 : start } else if cursor < now + Score.lead || cursor > now + Score.lead + 3 * window { cursor = now + Score.lead }
        defer { cursor += window; ticks += 1 }
        // No recordings: silence.
        guard bank != nil || synthetic else { return }
        cues.removeAll(keepingCapacity: true)
        for i in feeds.indices { feeds[i] = Feed() }
        let sea = s.action == .sea, above = s.overhead
        // A turret's shell throws up the most there is to see at sea but for a magazine: a ball's splash is not to pass for it because it came first.
        if sea { largest = max(largest, 16) }
        for i in all.indices { (all[i], sum[i]) = (0, 0); let most = singly(Din.Sound(rawValue: i)!); purse[i] = min(purse[i] + most / s.pace, max(most / 2, most < 1 ? 1 : 3)) }
        for n in din.noises { let h = hears(n.at, s), g = h.gain * h.hush; (all[n.sound.rawValue], sum[n.sound.rawValue]) = (all[n.sound.rawValue] + n.many * g * g, sum[n.sound.rawValue] + n.many) }
        /// A single sound at its moment of this tick, or at any if it has none, or `after` seconds past that. From above: with its loudest sample at
        /// `level`, wherever on the field it is, and held for so many seconds: 0 for as long as it is, below 0 if nothing may shorten it. `thick`:
        /// how many of its like a second there are, if that is not how many things as large are seen. `depth`: how many dB those away from the
        /// eye fall back by where they come thick: firearms by less, they are the fight.
        func one(_ v: Voice, _ n: Din.Noise, gain: Float = 1, power: Float? = nil, after: Float = 0, spread: Float = 0.02, level: Float? = nil, hold: Float = 0, thick: Float? = nil, depth: Float = 13, lasts: Float = 0) {
            let jitter = n.moment >= 0 ? SIMD2<Float>() : SIMD2(luck() - 0.5, luck() - 0.5) * spread, h = hears(n.at + jitter, s, wide: n.moment >= 0 ? .zero : Score.part)
            // What is said to be half as loud close by is so, whatever else its power makes of it.
            // Where things as large as this come thick, those away from the eye fall back: but none by more than 17 dB under the largest in all.
            let thick = thick ?? thickness(of: n.size), off = simd_length((n.at + jitter - eye) * SIMD2(1, 0.646)) / (0.3 / max(thick / 3, 1).squareRoot())
            let near = pow(10, -depth / 20 * min(max((thick - 3) / 9, 0), 1) * min(off, 1))
            // From close by, the far end of a house is not far.
            let loud = h.hush * (level.map { max($0 * near, 0.14 * min($0 / 0.14, 1)) * (0.94 + 0.06 * luck()) / recorded(v) } ?? gain * (0.35 + 0.65 * min(n.power, 1)) * h.gain.squareRoot() * (0.82 + 0.18 * luck()))
            var when = cursor - Master.ahead - slow + Int((n.moment >= 0 ? n.moment : luck()) * Float(window)) + Int(after * Synth.rate)
            // Within 3 ms of it: begun on the very same sample, two claps of a kind would add up to one twice as loud, which they never do when no film sets their time.
            if let film, n.moment >= 0 { when = film.from + Int((Double(when + Master.ahead - film.from) / film.frame).rounded(.up) * film.frame) - Master.ahead + Int(luck() * 144) }
            cues.append(Cue(when: max(when, now + Synth.block), voice: v, seed: seed(), gain: loud, pan: h.pan, far: h.far, power: power ?? n.power,
                            hold: Int32(hold * Synth.rate), lasts: lasts, beyond: h.beyond, era: era, whose: Int8(truncatingIfNeeded: n.whose), battery: fired(v) ? Int32(truncatingIfNeeded: n.whose) : 0, great: n.power > 0.65))
            if journal != nil { places[cues[cues.count - 1].seed] = (n.at, n.size) }
        }
        /// Feeds the bed of `v`: one of its two halves of the field, or the place of its own that is given.
        func feed(_ v: Voice, _ n: Din.Noise, many: Float, power: Float? = nil, place: Int? = nil) {
            // The place itself is as loud outside the picture as in it.
            let zone = place ?? (n.at.x < 0.5 ? 0 : 1), h = hears(n.at, s, wide: Score.part), many = self.place(v) ? many : many * h.hush * h.hush, w = many * h.gain * h.gain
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
            cues.append(Cue(when: cursor, voice: v, seed: seed(), gain: gain * (0.35 + 0.65 * min(power ?? n.power, 1)) * h.gain * h.hush, pan: h.pan, far: h.far,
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
        var seen: [(Voice, Din.Noise)] = [], fire: [(Voice, Din.Noise)] = [], blows: [Din.Noise] = [], strings: [Din.Noise] = [], falls: [Din.Noise] = []
        // A bank from before there were takes of volleys has loops of them alone.
        let volleys = above && [Voice.strings, .hiss, .patter].allSatisfy { bank?.has($0, age: age) ?? false }
        for n in din.noises where n.many > 0 && n.power > 0 {
            switch n.sound {
            // Men, heard one by one only from close by.
            // Nobody's voice is heard, from above or from close by: a fight is its arms.
            case .neigh where !above: one(.neigh, n)
            case .elephant where !above: one(.elephant, n)
            case .dog where !above: one(.dog, n)
            // Blades and shields: from above as bouts of real blows, a second or two each, wherever they meet, in a trench as before a shield wall.
            case .clash: if !above { mass(n.power > 0.5 ? .clink : .knock, .melee, n) } else { blows.append(n) }
            case .thud where !above: mass(.thud, .falls, n)
            // Word given, where there is a recording of it: the houses' own calls were tones, and are gone. The whistle before a wave, the recall from a
            // wall, the alarm: heard from anywhere, one at a time, with four seconds to itself.
            case .whistle where !sea, .trumpet where !sea, .bell where !sea:
                guard ticks >= silent else { break }
                silent = ticks + Int(4 * s.pace) + 1
                let v: Voice = n.sound == .whistle ? .whistle : n.sound == .bell ? .bell : .trumpet
                one(v, n, level: mix.gun * call(v), hold: -1, thick: 0)
            case .drum where !above: one(.drum, n, power: min(n.power * 2, 1))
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
                if volleys { strings.append(n); break }
                if above { feed(.strings, n, many: n.many * s.pace) } else { mass(.twang, .strings, n) }
                feed(.hiss, n, many: n.many * s.pace)
            case .arrowfall: if volleys { falls.append(n) } else { feed(.patter, n, many: n.many * s.pace) }
            case .stone: if above { feed(.stones, n, many: n.many * s.pace) } else { mass(.pebble, .stones, n) }
            // From close by every shot is seen, and every one is heard.
            case .musket: if above { fire.append((.musket, n)) } else { one(.musket, n) }
            case .rifle: if above { fire.append((.rifle, n)) } else { one(.rifle, n) }
            case .automatic:
                if !above { one(.round, n) } else if !sea { fire.append((.rattle, n)) } else if ticks >= again[-n.whose] ?? 0 {
                    // At sea every gun's streaks are seen: each is a burst, and those of one gun run together.
                    again[-n.whose] = ticks + Int(0.36 * s.pace)
                    one(.rattle, n, level: mix.burst * 0.35, hold: 0.42, depth: 6)
                }
            case .suppressed where !above: one(.suppressed, n)
            // What is big enough to be seen from anywhere.
            case .catapult: seen.append((.catapult, n))
            case .crash: seen.append((sea && era > 3 ? .plates : .crash, n))
            // A ship's great gun is said as a cannon's in any age: after black powder it is a gun.
            case .cannon: seen.append((era > 3 ? .gun : .cannon, n))
            case .gun: seen.append((.gun, n))
            case .mortar: seen.append((.mortar, n))
            case .launch: seen.append((.launch, n))
            // What strikes a wooden ship breaks timber.
            case .blast: seen.append((sea && era <= 3 ? .crash : .blast, n))
            case .bomb: seen.append((.bomb, n))
            case .breach: seen.append((.breach, n))
            case .flashbang: seen.append((.flashbang, n))
            case .magazine: seen.append((.magazine, n))
            case .splash: seen.append((.splash, n))
            case .incoming where !above: mass(.incoming, nil, n, power: 1)
            // What goes on and on.
            case .digging where !above: feed(.digging, n, many: n.many * 0.45)
            case .hooves: feed(.hooves, n, many: n.many * 4 * (1.5 + n.power))
            case .wheels: feed(.wheels, n, many: n.many * 7)
            case .march where above: feed(.march, n, many: n.many * 1.9)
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

        if above {
            // The eye is where the most is going on: it follows the bursts, the large far more than the small, and where there are none the firing,
            // in a second or two.
            var middle = SIMD2<Float>(), weight: Float = 0
            let shown = seen.filter { hears($0.1.at, s).beyond == 0 }
            for (_, n) in shown { let w = max(n.size, 3) * max(n.size, 3); (middle, weight) = (middle + n.at * w, weight + w) }
            for (_, n) in fire { let w = n.many * hears(n.at, s, wide: Score.part).hush; (middle, weight) = (middle + n.at * w, weight + w) }
            if weight > 0 { eye += (middle / weight - eye) / (1.5 * s.pace) }
            // How thick they come, by size: what is seen of each a second, of late.
            for k in rates.indices { rates[k] -= rates[k] / (3 * s.pace) }
            for (_, n) in shown { rates[sort(n.size)] += 1 / 3 }
            // What is seen is heard: every burst as loud as it is large, the largest this fight has shown at full and one a seventh as large 17 dB
            // under it, and as long as it is large: a small one a clap and a quarter of a second, a large one all of itself. Where nobody says how
            // large, as loud as it is said to be. A ball or a stone that strikes is heard whatever its size, a few dB under the gun that threw it. A gun that fires is
            // its clap, in front, a cannon's more than its loudest sample tells, for its blow is short: at sea all there is, on land half a second of it; and at sea, where great guns and small are seen side by side, as loud as its flash is large.
            for (v, n) in shown where v != .magazine && v != .cannon && v != .gun && v != .launch { largest = max(largest, n.size) }
            for (v, n) in seen {
                let burst = v == .blast || v == .bomb || v == .crash || v == .plates || v == .splash, strike = v == .crash && era == 3 && !sea
                let size = n.size > 0 ? n.size : v == .bomb ? 15 : 4 + 10 * n.power
                let heavy = (v == .blast || v == .bomb) && size >= 14 && bank?.has(.bomb, age: age) ?? false
                // What a ball or a shell does as it strikes is heard plainly behind the gun that sent it: timber and plate well, water less. Large or small, for the smallest is a cannonball.
                let lands = sea ? v != .bomb && v != .magazine : strike, blow: Float = min((v == .splash ? 0.42 : strike ? 0.5 : 0.7) + 0.35 * min(size / largest, 1), 1)
                let level: Float = v == .magazine ? 1 : burst && lands ? blow : !burst ? mix.gun * (v == .cannon ? 1.6 : 1) * (n.size > 0 ? min(n.size / 11, 1) : 1) : mix.shell * (n.size > 0 ? min(max(size / largest, 0.14), 1) : 0.3 + 0.7 * min(n.power, 1))
                let hold: Float = v == .magazine || v == .catapult ? -1 : !burst ? (sea ? 0 : 0.5) : lands ? (size < 12 ? 0.7 : 0) : size < 6 ? 0.2 + 0.15 * luck() : size < 12 ? 0.6 : 0
                let count = min(Int(n.many + luck()), 10)
                for k in 0..<count {
                    // Before gunpowder a wall that is brought down is the only thing that goes up. It comes down for a second and a half; of many whose moment nobody knows each has one of its own.
                    one(heavy ? .bomb : v == .bomb ? (era < 3 ? .magazine : .blast) : v, n, power: size >= 8 ? 1 : 0.3, after: count > 1 && n.moment >= 0 ? (Float(k) + 0.5 * luck()) / Float(count) * 1.5 : 0, spread: 0.03, level: level * (k == 0 ? 1 : 0.7 + 0.3 * luck()),
                        hold: hold, depth: burst && !lands ? 13 : 6)
                }
            }
            // Small arms: single shots, each of a man who is seen to fire it, all of them while they are few, and of thousands no more than an ear tells
            // apart, some twenty a second. Where nobody says whose they are they are strewn over where they fire.
            let single = fire.filter { $0.0 != .rattle }.map { ($0.0, $0.1, much: $0.1.many * hears($0.1.at, s, wide: Score.part).hush) }, fired = single.reduce(0) { $0 + $1.much }, heard = 20 * tanh(fired * s.pace / 20) / s.pace
            for (v, n, much) in single where !din.singles || n.moment >= 0 {
                for _ in 0..<(din.singles ? 1 : Int(heard * much / fired + luck())) { one(v, n, spread: 0.07, level: mix.shot * (0.7 + 0.3 * luck()), thick: heard * s.pace, depth: 6) }
            }
            // Where a whole unit fires at once, a volley as it was recorded; where machine guns fire, their bursts, each whole, the busiest first and
            // no more than five at a time; where blades meet, bouts of blows. Each part of the field begins another when the last has had its time.
            // It begins with a man there who is seen to fire, if anybody is told of.
            func spot(_ n: Din.Noise) -> Int { min(Int(n.at.y * 8), 7) * 12 + min(Int(n.at.x * 12), 11) }
            /// The part of the field a noise is in and those about it: a unit stands in two or three.
            func about(_ n: Din.Noise) -> [Int] {
                let x = spot(n) % 12, y = spot(n) / 12
                return (max(y - 1, 0)...min(y + 1, 7)).flatMap { y in (max(x - 1, 0)...min(x + 1, 11)).map { y * 12 + $0 } }
            }
            func free(_ v: Voice, _ n: Din.Noise) -> Bool { ticks >= again[Int(v.rawValue) << 16 | spot(n)] ?? 0 }
            func once(_ v: Voice, _ n: Din.Noise, every seconds: Float, level: Float, by who: Din.Noise? = nil) {
                guard free(v, n) else { return }
                again[Int(v.rawValue) << 16 | spot(n)] = ticks + Int(seconds * (0.8 + 0.4 * luck()) * s.pace)
                one(v, who ?? n, spread: 0.05, level: level, hold: -1, depth: 6)
            }
            func first(_ v: Voice, _ n: Din.Noise) -> Din.Noise? { fire.first { $0.0 == v && $0.1.moment >= 0 && spot($0.1) == spot(n) }?.1 }
            for (v, n, _) in single where n.many >= 4 { once(v == .musket ? .musketry : .rifles, n, every: 1.8, level: mix.volley, by: first(v, n)) }
            bursting.removeAll { $0 <= ticks }
            for (_, n) in fire.filter({ $0.0 == .rattle && $0.1.moment < 0 }).sorted(by: { $0.1.many * hears($0.1.at, s, wide: Score.part).hush > $1.1.many * hears($1.1.at, s, wide: Score.part).hush }) where bursting.count < 5 && free(.rattle, n) {
                let who = first(.rattle, n)
                if din.singles, who == nil { continue }
                bursting.append(ticks + Int(1.2 * s.pace))
                once(.rattle, n, every: 1.3, level: mix.burst * min(max((n.many / 6).squareRoot(), 0.6), 1), by: who)
            }
            for n in blows where n.many >= 3 { once(.melee, n, every: 1.6, level: (era < 3 ? 1 : 0.4) * min(max((n.many / 12).squareRoot(), 0.5), 1)) }
            // A unit's bows are let go within a second, and it has one volley of all the parts it stands in. An army's volleys, all as loud, would run together into
            // one rush without an end: so one leads, from its strings through its flight to its fall, and then another, sometimes before the first is down and
            // sometimes after a pause, or it would go like breathing; the others that are in the air meanwhile are behind them. Fewer than a handful of arrows are a few strings, hardly heard.
            func volley(_ v: Voice, _ said: [Din.Noise], _ many: inout [Float], every seconds: Float, _ sound: (Din.Noise, Float) -> Void) {
                for k in many.indices { many[k] *= exp(-2 / s.pace) }
                for n in said { many[spot(n)] += n.many }
                let sizes = said.map { n in (n, about(n).reduce(0) { $0 + many[$1] }) }
                for (n, size) in sizes.sorted(by: { ($0.1, $0.0.many, $0.0.at.x) > ($1.1, $1.0.many, $1.0.at.x) }) where free(v, n) {
                    sound(n, size)
                    let until = ticks + Int(seconds * (0.8 + 0.4 * luck()) * s.pace)
                    for k in about(n) { again[Int(v.rawValue) << 16 | k] = max(again[Int(v.rawValue) << 16 | k] ?? 0, until) }
                }
            }
            // In the field single sounds are turned down for the blades, of which there are many more than in a siege: but not of its bowmen.
            let few: Float = !sea && s.action != .siege ? 2.2 : 1
            func full(_ size: Float) -> Float { few * (size < 5 ? 0.12 : min(max((size / 40).squareRoot(), 0.4), 1)) }
            volley(.strings, strings, &loosed, every: 1.6) { n, size in
                let flight = n.flight > 0 ? min(max(n.flight / s.pace, 0.9), 4.2) : 2.4, great: Float = size >= 20 ? 1 : 0.5
                aloft.removeAll { $0 <= ticks }
                let leads = size >= 5 && ticks >= next && hears(n.at, s, wide: Score.part).beyond == 0, level = full(size) * (leads ? 1 : 0.3)
                if leads { led = led.filter { $0 + Int(s.pace) > ticks } + [ticks + Int(flight * s.pace)]; let pause = luck(); next = ticks + Int((flight - 1.6 + 7 * pause * pause) * s.pace) }
                one(.strings, n, power: great, spread: 0.05, level: mix.strings * level, hold: -1, depth: 6)
                guard size >= 5, leads || aloft.count < 3 else { return }
                aloft.append(ticks + Int(flight * s.pace))
                // The last of them is let go half a second or more after the first.
                one(.hiss, n, power: great, after: 0.15, spread: 0.05, level: mix.flight * level, hold: -1, depth: 6, lasts: flight + 0.4)
            }
            volley(.patter, falls, &landed, every: 1.4) { n, size in
                let leads = led.allSatisfy { $0 <= ticks } || led.contains { abs(Float(ticks - $0)) <= 0.6 * s.pace }
                one(.patter, n, power: size >= 20 ? 1 : 0.5, spread: 0.05, level: mix.fall * full(size) * (leads ? 1 : 0.3), hold: -1, depth: 6)
            }
            // Under firearms they are well behind. Where there are none, the blades as one lie under the bouts.
            if era < 3 { for n in blows { feed(.melee, n, many: n.many * s.pace) } }
        } else {
            for (v, n) in seen { for k in 0..<min(Int(n.many + luck()), v == .launch ? 10 : 4) { one(v, n, after: v == .launch ? Float(k) * (0.14 + 0.1 * luck()) : 0, spread: 0.05) } }
        }

        // The place itself, which is never nothing: the sea over a sea fight, and timbers that work if it is fought under sail or oars; the night's
        // own sound in the dark; by day the wind.
        if ambience {
            if sea {
                feed(.sea, Din.Noise(sound: .sea, at: [0.2, 0.9], power: 0.5), many: 0.7); feed(.sea, Din.Noise(sound: .sea, at: [0.8, 0.9], power: 0.5), many: 0.7)
                if era <= 3 { feed(.timber, Din.Noise(sound: .timber, at: [0.5, 0.7], power: 0.5), many: 1) }
            } else if s.sun < 0 { feed(.crickets, Din.Noise(sound: .crickets, at: [0.25, 0.85]), many: 3); feed(.crickets, Din.Noise(sound: .crickets, at: [0.8, 0.8]), many: 3) }
            else if above { feed(.wind, Din.Noise(sound: .wind, at: [0.3, 0.7], power: 0.5), many: 1); feed(.wind, Din.Noise(sound: .wind, at: [0.75, 0.75], power: 0.5), many: 1) }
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
                // And a troop is not a tenth of an army: under fifteen hundred a second, hoofbeats count one by one.
                if v == .hooves { gain *= (0.15 + 0.85 * power) * min((f.many / Reel.reference(.hooves)).squareRoot(), 1) }
                // Whatever is said to be softer close by is softer: but hooves' power is their gait.
                if v != .hooves, v != .siren { gain *= 0.35 + 0.65 * min(power, 1) }
                cues.append(Cue(when: cursor, voice: v, seed: seed(), gain: gain, pan: h.pan, far: h.far, power: power, many: f.many, key: Int32(v.rawValue) << 8 | Int32(zone), hold: hold, era: era))
            }
        }

        // Each cue gets its recording, if the bank has one for this age and it is in memory: one made about as far off as the mix hears it from, as loud as
        // the mix has that voice, and with only as much more air between as the microphone did not have already. What has none is left out.
        let ready = bank?.ready(age) ?? false, kind = loud(s)
        var kept = 0
        for i in cues.indices {
            var c = cues[i]
            let v = c.voice, single = c.key < 0, taste = single ? kind.single : place(v) ? trims["level"] ?? 1 : kind.bed, trim = trims.isEmpty ? 1 : trims["\(v)"] ?? 1
            let reach = above ? mix.reach : 1, far = c.far * reach
            var take: Int?
            if let bank, ready, v != .incoming {
                // A shell's burst is a field gun's or a heavy one's by its size, which is how far off it was recorded; and of machine guns the one at 5 m.
                // A voice's two halves of the field play two recordings of it.
                let arrow = v == .strings || v == .hiss || v == .patter
                let (off, sharp): (Float, Float) = v == .blast ? (c.power > 0.65 ? 60 : 40, 60) : v == .rattle ? (5, 4) : arrow ? (c.power > 0.65 ? 150 : 60, 60) : (far, 4)
                let make = c.battery > 0 ? bank.make(v, age: age, battery: c.battery, great: c.great) : nil
                take = single ? bank.single(v, age: age, far: off, luck: luck(), sharp: sharp, make: make, lasts: c.lasts, rest: arrow ? 4 : 0) ?? kin(v).flatMap { bank.single($0, age: age, far: far, luck: luck()) } : bank.loop(v, age: age, place: Int(c.key & 1))
            }
            if let take, let bank {
                // A firearm's take has its distance and its echo in it, and is not made duller: the crack is the point. But for one that nobody sees.
                (c.take, c.gain, c.far) = (Int32(take), c.gain * recorded(v, loop: !single) * taste * trim, single && (v.big || small(v)) ? 1 + 600 * min(c.beyond, 1) : max(far - bank.takes[take].near, 1))
                if above { (c.wet, c.echo) = (mix.wet, mix.echo) }
                // No two shots at quite the same pitch, nor any two batteries, which differ by more: of a battery's shots a listener is to hear that they are one ship's.
                // No two loops of a voice in step, each beginning where the others do not and a little off their pitch.
                // Hooves by the thousand are heavier than the dozen that were recorded.
                if c.battery > 0 { c.pitch = (0.94 + 0.12 * apart(c.battery, 3)) * (0.99 + 0.02 * luck()) }
                else if single, v == .strings || v == .patter { c.pitch = 0.86 + 0.26 * luck() }
                else if single, c.lasts > 0 { c.pitch = min(max(bank.seconds(take) / c.lasts, 0.84), 1.18) * (0.95 + 0.1 * luck()) }
                else if single { c.pitch = 0.97 + 0.06 * luck() } else { (c.pitch, c.start) = ((v == .hooves ? 0.86 : 0.965) + 0.07 * apart(c.key, 1), apart(c.key, 2)) }
            } else if synthetic, !single || v.rawValue < Voice.crowd.rawValue {
                (c.gain, c.far) = (c.gain * (single ? level(v) : bedLevel(v)) * taste * trim, far)
            } else { continue }
            // What would be lost under the rest is not made at all.
            if !single, c.gain * (v.rawValue >= Voice.melee.rawValue && v.rawValue < Voice.engine.rawValue ? (c.many / Reel.reference(v)).squareRoot() : 1) < (thrifty ? 0.004 : 0.0015) { continue }
            if let seen = places[c.seed] { journal?.append((c.when + Master.ahead, v, seen.at, Int(c.take), seen.size, c.gain, Int(c.battery))) }
            cues[kept] = c
            kept += 1
        }
        cues.removeLast(cues.count - kept)
        places.removeAll(keepingCapacity: true)
        synth.send(cues)
    }
}
