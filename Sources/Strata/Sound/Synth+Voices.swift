import Foundation
import simd

/// The factor a sample that is to die away by 60 dB in `seconds`.
@inline(__always) func dying(_ seconds: Float) -> Float { exp(-6.908 / (max(seconds, 0.0005) * Synth.rate)) }
/// What a one-pole filter is given to turn at `hz`.
@inline(__always) func pole(_ hz: Float) -> Float { 1 - exp(-2 * .pi * min(hz, 20000) / Synth.rate) }

/// A single blow, shot or burst, of up to six parts: a crack; a boom that falls in pitch; a body of noise through a filter that moves; whatever rings; a rumble
/// that rolls on; and what comes down afterwards.
struct Hit {
    var on = false, rng: UInt32 = 1
    /// Samples it has yet to live.
    var left = 0
    // The crack: white noise with its low end off, gone in thousandths of a second.
    var crack: Float = 0, crackFall: Float = 0.99, crackEdge: Float = 0.5, crackLow: Float = 0
    // The boom: a sine from `pitch` towards `pitchEnd`, in turns a sample; `drive` flattens its tops, which small speakers need to give any of it.
    var boom: Float = 0, boomFall: Float = 0.999, pitch: Float = 0, pitchEnd: Float = 0, pitchFall: Float = 0.999, turn: Float = 0, drive: Float = 0
    // The body: noise that comes up at `rise` and dies at `fall`, through a filter from `cut` towards `cutEnd`; `band`: 0 all below it, 1 only about it.
    var body: Float = 0, rise: Float = 1, up: Float = 0, fall: Float = 0.999, down: Float = 1, cut: Float = 1000, cutEnd: Float = 1000, cutFall: Float = 1, q: Float = 0.7, band: Float = 0
    var sieve = Sieve()
    // What rings: eight notes that die away, each at its own pitch.
    var rings = false, c1 = SIMD8<Float>(), c2 = SIMD8<Float>(), y1 = SIMD8<Float>(), y2 = SIMD8<Float>()
    // The rumble: noise below `tailCut`, which swells and sinks as it rolls away.
    var tail: Float = 0, tailFall: Float = 1, tailCut: Float = 0.01, tailRise: Float = 1, tailUp: Float = 0, t1: Float = 0, t2: Float = 0, roll: Float = 0, rollTo: Float = 0
    // What comes down: after `debrisIn` samples, ticks and thuds at `debrisOdds` a sample, fewer and fewer.
    var debris: Float = 0, debrisIn = 0, debrisOdds: Float = 0, debrisFall: Float = 1, tick: Float = 0, tickFall: Float = 0.99, clod = Sieve()
    var place: Place

    /// Silent, as a recipe finds it.
    mutating func clear(_ seed: UInt32) {
        let p = place
        self = Hit(place: p)
        (on, rng) = (true, seed | 1)
    }
    /// One of its eight notes: `hz`, how long it rings, and how loud it begins.
    mutating func ring(_ i: Int, _ hz: Float, _ seconds: Float, _ level: Float) {
        let w = 2 * Float.pi * min(hz, 20000) / Synth.rate, r = dying(seconds)
        (c1[i], c2[i], y1[i], y2[i], rings) = (2 * r * cos(w), -r * r, 0, -level * sin(w), true)
    }
    mutating func live(_ seconds: Float) { left = max(left, Int(seconds * Synth.rate)) }

    mutating func render(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
        let cracks = crack > 1e-5, booms = boom > 1e-5, bodies = body > 0 && (down > 1e-5), tails = tail > 0 && tailFall > 0, falls = debris > 0
        if bodies {
            cut = cutEnd + (cut - cutEnd) * cutFall
            sieve.tune(cut, q, Synth.rate)
        }
        if tails, chance(&rng) < 0.04 { rollTo = chance(&rng) }
        roll += (rollTo - roll) * 0.03
        if falls { debrisOdds *= debrisFall }
        for i in 0..<n {
            var s: Float = 0
            if cracks {
                let w = noise(&rng)
                crackLow += crackEdge * (w - crackLow)
                s += (w - crackLow) * crack
                crack *= crackFall
            }
            if booms {
                turn += pitch
                if turn >= 1 { turn -= 1 }
                pitch = pitchEnd + (pitch - pitchEnd) * pitchFall
                let x = wave(turn) * (1 + drive)
                s += x / (1 + drive * abs(x)) * boom
                boom *= boomFall
            }
            if bodies {
                up += (1 - up) * rise
                down *= fall
                var low: Float = 0
                let mid = sieve.pass(noise(&rng), low: &low)
                s += (low + (mid - low) * band) * body * up * down
            }
            if rings {
                let y = c1 * y1 + c2 * y2
                (y2, y1) = (y1, y)
                s += y.sum()
            }
            if tails {
                tailUp += (1 - tailUp) * tailRise
                t1 += tailCut * (noise(&rng) - t1)
                t2 += tailCut * (t1 - t2)
                s += t2 * tail * tailUp * (0.35 + roll)
                tail *= tailFall
            }
            if falls {
                if debrisIn > 0 { debrisIn -= 1 } else if chance(&rng) < debrisOdds { tick += 0.2 + chance(&rng) * chance(&rng) }
                var low: Float = 0
                let mid = clod.pass(noise(&rng) * tick, low: &low)
                s += (mid + low * 0.5) * debris
                tick *= tickFall
            }
            out[i] = s
        }
        // It ends in a hundred and fifty samples of fading, never in a step.
        if left < n + 150 { for i in 0..<n { out[i] *= max(Float(left - i), 0) / Float(n + 150) } }
        left -= n
        if left <= 0 { on = false }
    }
}

/// A note or a call blown: brass and horn, whose tone brightens as they are blown harder, or a whistle with a pea in it.
struct Tone {
    var on = false, rng: UInt32 = 1, t = 0
    /// Up to sixteen notes: its pitch, the sample it begins at, and how long it is held.
    var hz = SIMD16<Float>(), from = SIMD16<Float>(), held = SIMD16<Float>(), count = 0, note = 0
    var level: Float = 0.3, turn: Float = 0, pitch: Float = 0, amp: Float = 0, attack: Float = 0.002, release: Float = 0.0006
    /// How much brighter it gets blown hard; breath in it; how fast and how far the pitch wavers; how flat a note begins; whether it is a whistle.
    var bright: Float = 6, breath: Float = 0.05, waver: Float = 5, depth: Float = 0.004, scoop: Float = 0.94, pea: Float = 0
    /// How far the pitch sinks as the breath gives out, and how far it strays with the breath while it lasts.
    var sag: Float = 0.96, stray: Float = 0.006
    var lung: Float = 0, lungTo: Float = 0, shake: Float = 0, sieve = Sieve(), bell = Sieve(), bellHz: Float = 900, air = Sieve()
    var place: Place

    mutating func clear(_ seed: UInt32) {
        let p = place
        self = Tone(place: p)
        (on, rng) = (true, seed | 1)
    }
    mutating func add(_ pitch: Float, at seconds: Float, for long: Float) {
        guard count < 16 else { return }
        // No note is blown quite true.
        (hz[count], from[count], held[count]) = (pitch * (1 + 0.006 * noise(&rng)) / Synth.rate, seconds * Synth.rate, long * Synth.rate)
        count += 1
    }

    mutating func render(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
        // Breath is never steady.
        if chance(&rng) < 0.06 { lungTo = noise(&rng) }
        lung += (lungTo - lung) * 0.05
        bell.tune(bellHz, 2.2, Synth.rate)
        var sounding = false
        for i in 0..<n {
            let now = Float(t)
            if note + 1 < count, now >= from[note + 1] { note += 1; pitch = hz[note] * scoop }
            let blown = now >= from[note] && now < from[note] + held[note]
            if t == 0 { pitch = hz[0] * scoop }
            amp += ((blown ? 1 + 0.08 * lung : 0) - amp) * (blown ? attack : release)
            pitch += (hz[note] * (blown ? 1 : sag) - pitch) * (blown ? 0.0012 : 0.0002)
            shake += waver / Synth.rate
            if shake >= 1 { shake -= 1 }
            let f = pitch * (1 + depth * wave(shake) * amp + stray * lung)
            turn += f
            if turn >= 1 { turn -= 1 }
            var s: Float
            if pea > 0 {
                // A whistle: nearly a sine, which the pea breaks up some forty times a second.
                let rattle = 0.5 + 0.5 * wave(shake)
                s = (wave(turn) + 0.12 * wave(turn * 2 - floor(turn * 2))) * (1 - pea * rattle * rattle)
                var low: Float = 0
                if i & 15 == 0 { air.tune(f * Synth.rate, 3, Synth.rate) }
                s += air.pass(noise(&rng), low: &low) * breath * 3
                s *= amp
            } else {
                s = 2 * turn - 1
                if turn < f { let u = turn / f; s -= u + u - u * u - 1 } else if turn > 1 - f { let u = (turn - 1) / f; s -= u * u + u + u + 1 }
                if i & 15 == 0 { sieve.tune(f * Synth.rate * (1.6 + bright * amp * amp), 0.8, Synth.rate) }
                var low: Float = 0, under: Float = 0
                _ = sieve.pass(s + noise(&rng) * breath, low: &low)
                s = (low + bell.pass(low, low: &under) * 0.5) * amp
            }
            out[i] = s * level
            sounding = sounding || blown || amp > 1e-4
            t += 1
        }
        if !sounding, note + 1 >= count { on = false }
    }
}

/// A throat: a man's shout or cry, a cough, a horse, a dog, an elephant, a voice on the wireless. Up to eight syllables, each from one pitch and mouth to another.
struct Vox {
    var on = false, rng: UInt32 = 1, t = 0
    /// Each syllable: the sample it begins at and how long it is; its pitch from and to, in Hz; the mouth's two resonances from and to; how loud; how much of it is breath.
    var from = SIMD8<Float>(), held = SIMD8<Float>(), f0 = SIMD8<Float>(), f1 = SIMD8<Float>(), a0 = SIMD8<Float>(), a1 = SIMD8<Float>(), b0 = SIMD8<Float>(), b1 = SIMD8<Float>()
    var loud = SIMD8<Float>(), breath = SIMD8<Float>(), count = 0, syllable = 0
    var level: Float = 0.3, turn: Float = 0, amp: Float = 0, attack: Float = 0.004, release: Float = 0.0012
    /// How unsteady the pitch; how hoarse; a tremble, in Hz and depth; the third resonance; how dull the throat's own tone; and whether it comes over a wireless.
    var jitter: Float = 0.01, hoarse: Float = 0, tremble: Float = 0, trembles: Float = 0, third: Float = 2700, edge: Float = 0.2, radio = false
    /// How far the pitch of a syllable rises over its middle, beside going from one end to the other.
    var arc: Float = 0
    var wander: Float = 0, wanderTo: Float = 0, shake: Float = 0, glot: Float = 0, pitch: Float = 0, air: Float = 0
    var a = Sieve(), b = Sieve(), c = Sieve(), r1: Float = 0, r2: Float = 0, r3: Float = 0
    var place: Place

    mutating func clear(_ seed: UInt32) {
        let p = place
        self = Vox(place: p)
        (on, rng) = (true, seed | 1)
    }
    mutating func say(at seconds: Float, for long: Float, pitch: (Float, Float), mouth: (Float, Float), to: (Float, Float)? = nil, loud l: Float = 1, breath h: Float = 0.1) {
        guard count < 8 else { return }
        let k = count
        (from[k], held[k], f0[k], f1[k], a0[k], b0[k], a1[k], b1[k], loud[k], breath[k]) = (seconds * Synth.rate, long * Synth.rate, pitch.0, pitch.1, mouth.0, mouth.1, (to ?? mouth).0, (to ?? mouth).1, l, h)
        count += 1
    }

    mutating func render(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
        var now = Float(t)
        if syllable + 1 < count, now >= from[syllable + 1] { syllable += 1 }
        let k = syllable, u = min(max((now - from[k]) / max(held[k], 1), 0), 1), speaks = now >= from[k] && u < 1
        if chance(&rng) < 0.35 { wanderTo = noise(&rng) }
        wander += (wanderTo - wander) * 0.25
        if speaks {
            // The pitch goes most of its way early, as a voice does.
            let bend = u * (2 - u)
            pitch = (f0[k] + (f1[k] - f0[k]) * bend) * (1 + arc * 4 * u * (1 - u)) * (1 + jitter * wander) / Synth.rate
            a.tune((a0[k] + (a1[k] - a0[k]) * u) * (1 + 0.03 * wander), 5, Synth.rate)
            b.tune(b0[k] + (b1[k] - b0[k]) * u, 7, Synth.rate)
            c.tune(third, 7, Synth.rate)
            air = breath[k]
        }
        // A syllable swells and falls away: it is loudest a third of the way in.
        let want = speaks ? loud[k] * min(1, 1.25 - 0.9 * abs(u - 0.33)) : 0
        var sounding = speaks
        for i in 0..<n {
            amp += (want - amp) * (want > amp ? attack : release)
            shake += tremble / Synth.rate
            if shake >= 1 { shake -= 1 }
            turn += pitch * (1 + trembles * wave(shake))
            if turn >= 1 { turn -= 1 }
            // The throat: a pulse that opens slowly and shuts fast, and breath through it.
            let w = noise(&rng)
            glot += edge * ((1 - turn) * (1 - turn) * 3 - 1 - glot)
            let src = (glot * (1 - air) * (1 + hoarse * w) + w * air * 0.6) * amp
            var low: Float = 0
            var s = a.pass(src, low: &low) + b.pass(src, low: &low) * 0.7 + c.pass(src, low: &low) * 0.3
            if radio {
                // A wireless: nothing below 400 Hz or above 2600, overdriven, in its own hiss.
                r1 += 0.051 * (s - r1)
                var x = (s - r1) * 6 + w * 0.02 * (amp > 0.01 ? 1 : 0)
                x = x / (1 + abs(x))
                r2 += 0.29 * (x - r2)
                r3 += 0.29 * (r2 - r3)
                s = r3 * 0.5
            }
            out[i] = s * level
            sounding = sounding || amp > 1e-4
            now += 1
        }
        t += n
        if !sounding, syllable + 1 >= count, Float(t) > from[k] { on = false }
    }
}
