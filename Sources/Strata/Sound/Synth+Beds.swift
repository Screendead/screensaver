import Foundation
import simd

/// Noise with a shape that never holds still: a crowd, wind, the sea, a jet's roar. Three resonances wander about their places, the whole swells and sinks, and
/// in a crowd single voices come up out of it and go under again.
struct Wash {
    var bed: Bed, rng: UInt32 = 7
    /// What the noise is: 1 as much in every octave, 0 as much at every pitch.
    var tilt: Float = 1, p0: Float = 0, p1: Float = 0, p2: Float = 0
    /// The three resonances: where, how far each wanders in octaves, how narrow, how loud; and how much higher all of them stand at full power.
    var hz = SIMD4<Float>(700, 1200, 2600, 0), stray = SIMD4<Float>(0.2, 0.2, 0.1, 0), q = SIMD4<Float>(2, 3, 4, 1), gain = SIMD4<Float>(1, 0.7, 0.2, 0), lift: Float = 0
    var drift = SIMD4<Float>(), driftTo = SIMD4<Float>(), restless: Float = 0.02
    var a = Sieve(), b = Sieve(), c = Sieve()
    /// What lies under it, below `lowCut`.
    var low: Float = 0, lowCut: Float = 0.02, l1: Float = 0, l2: Float = 0
    /// How deep it swells and sinks, and how often it changes its mind, a block.
    var swell: Float = 0.3, moody: Float = 0.01, tide: Float = 0, tideTo: Float = 0
    /// Single voices: how many of four, between which pitches, how often one comes up, for how many blocks, and how loud beside the noise.
    var voices = 0, deep: Float = 110, high: Float = 240, often: Float = 0.004, long: Float = 500, sung: Float = 0.5
    var vTurn = SIMD4<Float>(), vHz = SIMD4<Float>(), vTo = SIMD4<Float>(), vAmp = SIMD4<Float>(), vAim = SIMD4<Float>(), vLeft = SIMD4<Float>(), vLow = SIMD4<Float>()

    mutating func clear(_ seed: UInt32) {
        let b = bed
        self = Wash(bed: b)
        rng = seed | 1
    }

    mutating func render(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
        for k in 0..<3 where chance(&rng) < restless { driftTo[k] = noise(&rng) }
        drift += (driftTo - drift) * 0.02
        if chance(&rng) < moody { tideTo = noise(&rng) }
        tide += (tideTo - tide) * 0.01
        let up = 1 + lift * bed.power
        a.tune(hz[0] * up * exp2(stray[0] * drift[0]), q[0], Synth.rate)
        b.tune(hz[1] * up * exp2(stray[1] * drift[1]), q[1], Synth.rate)
        c.tune(hz[2] * up * exp2(stray[2] * drift[2]), q[2], Synth.rate)
        for k in 0..<voices {
            if vLeft[k] > 0 { vLeft[k] -= 1 } else if vAim[k] > 0 { vAim[k] = 0 } else if chance(&rng) < often * (0.4 + bed.power) {
                // One man is heard above the rest for a moment: he starts high and comes down, or the other way.
                (vAim[k], vLeft[k]) = (0.3 + 0.7 * chance(&rng), long * (0.4 + chance(&rng)))
                vHz[k] = (deep + (high - deep) * chance(&rng)) * up / Synth.rate
                vTo[k] = vHz[k] * (chance(&rng) < 0.7 ? 0.55 + 0.3 * chance(&rng) : 1.1 + 0.3 * chance(&rng))
            }
        }
        vAmp += (vAim - vAmp) * 0.03
        // A voice slides to where it is going, and is never steady on the way.
        vHz += (vTo - vHz) * 0.012
        let quaver = 1 + 0.025 * SIMD4<Float>(noise(&rng), noise(&rng), noise(&rng), noise(&rng)), step = vHz * quaver
        let level = bed.level * (1 + swell * tide), g = gain, sing = voices > 0 && vAmp.max() > 1e-4, under = low > 0
        for i in 0..<n {
            let w = noise(&rng)
            p0 = 0.99765 * p0 + w * 0.0990460
            p1 = 0.96300 * p1 + w * 0.2965164
            p2 = 0.57000 * p2 + w * 1.0526913
            var x = w + ((p0 + p1 + p2 + w * 0.1848) * 0.25 - w) * tilt
            if sing {
                vTurn += step
                vTurn.replace(with: vTurn - 1, where: vTurn .>= 1)
                let saw = (1 - vTurn) * (1 - vTurn) * 3 - 1
                vLow += (saw - vLow) * 0.25
                x += (vLow * vAmp).sum() * sung
            }
            var lo: Float = 0
            var s = a.pass(x, low: &lo) * g[0] + b.pass(x, low: &lo) * g[1] + c.pass(x, low: &lo) * g[2]
            if under {
                l1 += lowCut * (w - l1)
                l2 += lowCut * (l1 - l2)
                s += l2 * low
            }
            out[i] = s * level
        }
    }
}

/// A great many small sounds, each too slight to tell apart: blows, shots, hoofbeats, feet, drops, sparks. Each sets one of eight resonators ringing or lets a
/// puff of noise through a filter, at odds that follow how many there are; the resonators are retuned as it goes, so that no two moments are alike.
struct Grains {
    var bed: Bed, rng: UInt32 = 5
    /// How many a second each of `many` makes, and how unevenly loud they are: 1 all alike, 3 a few loud among many faint.
    var each: Float = 1, uneven: Float = 2
    /// Falling into step: beats a second, how much of them falls in the beat's first `width`, and where in the beat this bed is.
    var beat: Float = 0, tight: Float = 0, width: Float = 0.2, offset: Float = 0
    // What rings: between `lowest` and `highest` Hz, for about `rings` seconds, retuned one at a time at `retune` a block. `struck`: how much goes into it,
    // and for how long (`strokeFall`, 1 for a touch): a long stroke makes it sing, as iron dragged on iron does.
    var c1 = SIMD8<Float>(), c2 = SIMD8<Float>(), y1 = SIMD8<Float>(), y2 = SIMD8<Float>(), stroke = SIMD8<Float>(), weight = SIMD8<Float>(repeating: 1)
    var struck: Float = 0, strokeFall: Float = 0, lowest: Float = 1000, highest: Float = 4000, rings: Float = 0.05, retune: Float = 0.02
    // The puff: noise that dies at `puffFall`, below `puffHz` (or about it, as `band` goes to 1), with a click of `snap` on top.
    var puff: Float = 0, puffFall: Float = 0.99, puffHz: Float = 800, puffQ: Float = 0.7, band: Float = 0, snap: Float = 0, breathNow: Float = 0, snapNow: Float = 0, sieve = Sieve(), sLow: Float = 0
    /// What lies under it all, and grows with it: noise below `underCut`.
    var under: Float = 0, underCut: Float = 0.01, u1: Float = 0, u2: Float = 0, heave: Float = 0, heaveTo: Float = 0

    mutating func clear(_ seed: UInt32) {
        let b = bed
        self = Grains(bed: b)
        rng = seed | 1
    }
    mutating func tune(_ k: Int) {
        let hz = lowest * pow(highest / lowest, chance(&rng)), r = dying(rings * (0.5 + chance(&rng))), w = 2 * Float.pi * hz / Synth.rate
        (c1[k], c2[k]) = (2 * r * cos(w), -r * r)
        // Each is as loud as the others, however low or long it rings: a touch sets it going at its full swing, and a long stroke feeds it for as long.
        weight[k] = sin(w) * (strokeFall > 0 ? (2 * (1 - r * r)).squareRoot() * 2.5 : 1)
    }
    mutating func tuneAll() { for k in 0..<8 { tune(k) } }

    mutating func render(_ out: UnsafeMutablePointer<Float>, _ n: Int, _ clock: Int) {
        if struck > 0, chance(&rng) < retune { tune(Int(chance(&rng) * 8) & 7) }
        if chance(&rng) < 0.03 { heaveTo = chance(&rng) }
        heave += (heaveTo - heave) * 0.02
        sieve.tune(puffHz, puffQ, Synth.rate)
        // More than a few thousand a second cannot be told from fewer and louder.
        let rate = each * bed.many, odds = min(rate / Synth.rate, 0.08), more = sqrt(max(rate / Synth.rate, 1e-9) / max(odds, 1e-9))
        // Puffs and strokes that overlap are one noise under the sum of their shapes, where so many apart would only be the root of it.
        let puffs = 1 / (1 + rate * -1 / (Synth.rate * log(max(puffFall, 0.5)))).squareRoot(), strokes = strokeFall > 0 ? 1 / (1 + rate / 8 * -1 / (Synth.rate * log(max(strokeFall, 0.5)))).squareRoot() : 1
        // The whole of it surges and slackens, as a fight does.
        let level = bed.level * more * (0.65 + 0.7 * heave), rumble = under * bed.level * sqrt(min(rate, 4000) / 100) * (0.5 + heave) / max(more, 1e-6)
        let step = beat / Synth.rate
        var phase = beat > 0 ? (Float(clock % 4_800_000) * step + offset).truncatingRemainder(dividingBy: 1) : 0
        let inBeat = beat > 0 ? odds * ((1 - tight) + tight / width) : odds, outOfBeat = odds * (1 - tight)
        for i in 0..<n {
            if beat > 0 { phase += step; if phase >= 1 { phase -= 1 } }
            if chance(&rng) < (phase < width ? inBeat : outOfBeat) {
                var loud = chance(&rng)
                if uneven > 1.5 { loud *= chance(&rng) }
                if uneven > 2.5 { loud *= chance(&rng) }
                loud = 0.15 + loud * uneven
                if struck > 0 { stroke[Int(rng >> 20) & 7] += loud * struck }
                breathNow += loud
                snapNow += loud
            }
            let w = noise(&rng)
            var s: Float = 0
            if struck > 0 {
                let y = c1 * y1 + c2 * y2 + stroke * weight * (w * strokes)
                (y2, y1) = (y1, y)
                stroke *= strokeFall
                s += y.sum()
            }
            if puff > 0 {
                var low: Float = 0
                let mid = sieve.pass(w * breathNow, low: &low)
                s += (low + (mid - low) * band) * puff * puffs
                breathNow *= puffFall
                if snap > 0 {
                    let x = w * snapNow
                    sLow += 0.4 * (x - sLow)
                    s += (x - sLow) * snap * puffs
                    snapNow *= 0.985
                }
            }
            if under > 0 {
                u1 += underCut * (noise(&rng) - u1)
                u2 += underCut * (u1 - u2)
                s += u2 * rumble
            }
            out[i] = s * level
        }
    }
}

/// Something that goes round: an engine's cylinders, a propeller, a rotor, a siren. Two sets of up to four, a little apart in speed so that they beat, each with
/// a pulse of its own sharpness; then what the thing itself resonates at, and the rush of air about it.
struct Motor {
    var bed: Bed, rng: UInt32 = 3
    /// Turns a second flat out, and what part of that at rest; the second set's speed beside the first's; how far a Doppler shift has moved all of it.
    var hz: Float = 60, idle: Float = 0.4, ratio: Float = 2, bend: Float = 1, toBend: Float = 1
    /// How far apart the four run, how much each one's speed wanders and how fast, and how unevenly they fire: `lump` from turn to turn, by a pattern `cylinders` long.
    var apart = SIMD4<Float>(1, 1.011, 0.992, 1.019), wander: Float = 0, fickle: Float = 0.05, wobble = SIMD4<Float>(), wobbleTo = SIMD4<Float>(), lump: Float = 0, cylinders = 4
    var pattern = SIMD8<Float>(), fired = SIMD4<Int32>()
    var turnA = SIMD4<Float>(), turnB = SIMD4<Float>(), ampA = SIMD4<Float>(repeating: 1), onA = SIMD4<Float>(1, 0, 0, 0), onB = SIMD4<Float>(1, 0, 0, 0)
    /// How sharp each set's pulse is, 0 a sine; how loud each is; and how much of both is heard as it is, not through the resonances.
    var sharpA = 2, sharpB = 0, a: Float = 1, b: Float = 0.5, direct: Float = 0.3
    var res1 = Sieve(), res2 = Sieve(), at1: Float = 200, q1: Float = 2, g1: Float = 1, at2: Float = 600, q2: Float = 2, g2: Float = 0.5
    /// The rush: how loud, about which pitch, how much it beats with the first set, and how much it crackles.
    var hiss: Float = 0, hissHz: Float = 2000, hissQ: Float = 0.8, beats: Float = 0, crackle: Float = 0, rush = Sieve(), spit: Float = 0, spitTo: Float = 0, rushLow: Float = 0
    /// Nothing below `floor` or above `top`, both as one-pole numbers; and how much louder with power.
    var floor: Float = 0.004, top: Float = 0.6, f1: Float = 0, t1: Float = 0, swell: Float = 0.5

    mutating func clear(_ seed: UInt32) {
        let b = bed
        self = Motor(bed: b)
        rng = seed | 1
        for k in 0..<8 { pattern[k] = noise(&rng) }
    }
    @inline(__always) private func pulse(_ turn: SIMD4<Float>, _ sharp: Int) -> SIMD4<Float> {
        if sharp == 0 {
            let x = turn - 0.5, y = 16 * x * (simd_abs(x) - 0.5)
            return 0.225 * (y * simd_abs(y) - y) + y
        }
        var u = 1 - turn
        for _ in 0..<sharp { u *= u }
        return u * Float(1 << sharp + 1) - 1
    }

    mutating func render(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
        for k in 0..<4 where chance(&rng) < fickle { wobbleTo[k] = noise(&rng) }
        wobble += (wobbleTo - wobble) * min(fickle, 0.1)
        if chance(&rng) < 0.3 { spitTo = chance(&rng) }
        spit += (spitTo - spit) * 0.3
        bend += (toBend - bend) * 0.02
        let speed = hz * (idle + (1 - idle) * bed.power) * bend / Synth.rate
        let stepA = speed * apart * (1 + wander * wobble), stepB = stepA * ratio
        res1.tune(at1 * bend, q1, Synth.rate)
        res2.tune(at2 * bend, q2, Synth.rate)
        rush.tune(hissHz * bend * (0.7 + 0.6 * bed.power), hissQ, Synth.rate)
        let level = bed.level * (1 - swell + swell * bed.power), noisy = hiss * (1 + crackle * (spit * 2 - 1))
        for i in 0..<n {
            turnA += stepA
            let round = turnA .>= 1
            if any(round) {
                turnA.replace(with: turnA - 1, where: round)
                for k in 0..<4 where round[k] {
                    fired[k] &+= 1
                    ampA[k] = 1 + lump * (pattern[Int(fired[k]) % cylinders] + 0.5 * noise(&rng))
                }
            }
            turnB += stepB
            turnB.replace(with: turnB - 1, where: turnB .>= 1)
            let first = (pulse(turnA, sharpA) * ampA * onA).sum(), x = first * a + (pulse(turnB, sharpB) * onB).sum() * b
            var low: Float = 0
            var s = x * direct + res1.pass(x, low: &low) * g1 + res2.pass(x, low: &low) * g2
            if hiss > 0 {
                let mid = rush.pass(noise(&rng), low: &low)
                s += (mid + low * rushLow) * noisy * (1 + beats * first)
            }
            f1 += floor * (s - f1)
            t1 += top * (s - f1 - t1)
            out[i] = t1 * level
        }
    }
}

/// Crickets: six of them, each with a pitch and a patience of its own, chirping two to four strokes at a time.
struct Chirp {
    var bed: Bed, rng: UInt32 = 9
    var turn = SIMD8<Float>(), hz = SIMD8<Float>(), amp = SIMD8<Float>(), loud = SIMD8<Float>()
    /// For each: samples until its next stroke changes, strokes left in the chirp, whether one sounds now.
    var wait = SIMD8<Int32>(), strokes = SIMD8<Int32>(), sounds = SIMD8<Int32>(), stroke = SIMD8<Int32>(), rest = SIMD8<Int32>()

    mutating func clear(_ seed: UInt32) {
        let b = bed
        self = Chirp(bed: b)
        rng = seed | 1
        for k in 0..<6 {
            (hz[k], loud[k]) = ((3900 + 1500 * chance(&rng)) / Synth.rate, 0.3 + 0.7 * chance(&rng))
            (stroke[k], rest[k], wait[k]) = (Int32(Synth.rate * (0.013 + 0.008 * chance(&rng))), Int32(Synth.rate * (0.25 + 1.2 * chance(&rng))), Int32(Synth.rate * 2 * chance(&rng)))
        }
    }
    mutating func render(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
        let level = bed.level * 0.12
        // Fewer sing when few are said to be there.
        let singers = min(max(Int(bed.many + 0.5), 1), 6)
        for i in 0..<n {
            for k in 0..<singers {
                wait[k] -= 1
                if wait[k] <= 0 {
                    if sounds[k] != 0 { sounds[k] = 0; strokes[k] -= 1; wait[k] = strokes[k] > 0 ? stroke[k] * 3 / 4 : Int32(Float(rest[k]) * (0.6 + 0.8 * chance(&rng))) }
                    else { if strokes[k] <= 0 { strokes[k] = 2 + Int32(chance(&rng) * 2.99) }; sounds[k] = 1; wait[k] = stroke[k] }
                }
            }
            amp += (SIMD8<Float>(sounds) * loud - amp) * 0.012
            turn += hz
            turn.replace(with: turn - 1, where: turn .>= 1)
            let x = turn - 0.5, y = 16 * x * (simd_abs(x) - 0.5)
            out[i] = (y * amp).sum() * level
        }
    }
}
