import Foundation
import os
import simd

/// A sound to begin or, with a `key`, one that goes on, to be kept up until `hold` samples after `when`: what the score hands the synth.
struct Cue {
    var when = 0
    var voice = Voice.thud
    var seed: UInt32 = 1
    /// How loud at the ear, where between the ears (-1 left, 1 right), and how far off in metres.
    var gain: Float = 1, pan: Float = 0, far: Float = 30
    var power: Float = 1, many: Float = 1
    var key: Int32 = -1, hold: Int32 = 0
    /// For what goes round: how far its pitch is shifted by its coming or going.
    var bend: Float = 1
    /// A recorded take to play in place of the synthesizer's voice, or none; the pitch to play it at; and, of a loop, how far into it to begin, 0 to 1.
    var take: Int32 = -1, pitch: Float = 1, start: Float = 0
    /// How much more or less of it the ground gives back than of others of its kind: of its wash, and of its single echoes.
    var wet: Float = 1, echo: Float = 1
    /// Of a flight of arrows, how many seconds it is to take: 0 if it is as long as its recording.
    var lasts: Float = 0
    /// How far outside the picture it is, in halves of the picture: 0 if it is seen.
    var beyond: Float = 0
    var era: Int8 = 3, whose: Int8 = 0
    /// The battery that fires it, above 0, and whether of great guns.
    var battery: Int32 = 0, great = true
}

/// The kinds of ground a fight is heard on: what it gives back of a bang, and for how long.
package enum Acoustic: Int { case open, rolling, wooded, walled, indoor, water }

@inline(__always) func noise(_ rng: inout UInt32) -> Float {
    rng = rng &* 1_664_525 &+ 1_013_904_223
    return Float(Int32(bitPattern: rng)) * 4.656_612_9e-10
}
@inline(__always) func chance(_ rng: inout UInt32) -> Float {
    rng = rng &* 1_664_525 &+ 1_013_904_223
    return Float(rng >> 8) * 5.960_464_5e-8
}
/// The sine of a whole turn's `turn`, 0 to 1, to about a thousandth.
@inline(__always) func wave(_ turn: Float) -> Float {
    let x = turn - 0.5, y = 16 * x * (abs(x) - 0.5)
    return 0.225 * (y * abs(y) - y) + y
}
/// A filter that gives low, band and high at once, and stays steady however fast it is retuned (Zavalishin's).
struct Sieve {
    var g: Float = 0.1, k: Float = 1, a: Float = 0, s1: Float = 0, s2: Float = 0
    @inline(__always) mutating func tune(_ hz: Float, _ q: Float, _ rate: Float) {
        let w = min(hz, rate * 0.45) / rate * .pi
        g = w * (1 + w * w * (0.333_333 + w * w * 0.133_333))
        k = 1 / q
        a = 1 / (1 + g * (g + k))
    }
    /// The band, and the low through `low`.
    @inline(__always) mutating func pass(_ x: Float, low: inout Float) -> Float {
        let v3 = x - s2, v1 = a * (s1 + g * v3), v2 = s2 + g * v1
        s1 = 2 * v1 - s1
        s2 = 2 * v2 - s2
        low = v2
        return v1
    }
}

/// Where a sound is heard from: how loud in each ear, how dull with the air between, how late in the farther ear, and how much of it the place gives back.
struct Place {
    var left: Float = 0, right: Float = 0, toLeft: Float = 0, toRight: Float = 0
    /// How much of the way to where it is to be it goes in a block: all of it at once, or slowly for what goes on, so that nothing steps.
    var glide: Float = 1
    var dull: Float = 1, toDull: Float = 1, lp: Float = 0
    var send: Float = 0, slap: Float = 0
    /// Samples by which the right ear hears it after the left; below 0, the left after the right.
    var lag: Int32 = 0, toLag: Int32 = 0
    /// Nothing makes it duck.
    var over = false
    /// Which voice it is, for the workbench's account of what was heard.
    var voice: Int32 = 0
    /// Its last 32 samples, for the ear that hears it late.
    var tail: UnsafeMutablePointer<Float>
}

/// Everything that sounds, as arithmetic: single sounds and those that go on, each placed between the ears, the ground's answer to them, and a master that ducks under
/// what is too loud and never clips. It is fed cues from one thread and renders on another, which never waits and never allocates.
final class Synth {
    static let rate: Float = 48000, block = 64
    /// A metre of air, in samples.
    static let metre: Float = rate / 343

    // What the score has handed over and the render has not yet taken; and the render's clock as the score may read it.
    private var lock = os_unfair_lock()
    private let inbox: UnsafeMutablePointer<Cue>, room = 4096
    private var waiting = 0, told = 0, ground = Acoustic.open, newGround: Space.Suit?, toGain: Float = 0, hurry = false
    // The render's own.
    private let pending: UnsafeMutablePointer<Cue>
    private var due = 0
    private(set) var clock = 0
    let hits: UnsafeMutablePointer<Hit>, tones: UnsafeMutablePointer<Tone>, voxes: UnsafeMutablePointer<Vox>
    let washes: UnsafeMutablePointer<Wash>, grains: UnsafeMutablePointer<Grains>, motors: UnsafeMutablePointer<Motor>, chirps: UnsafeMutablePointer<Chirp>
    static let hitCount = 72, toneCount = 8, voxCount = 20, washCount = 28, grainCount = 40, motorCount = 16, chirpCount = 4, clipCount = 56, reelCount = 40
    /// Recorded takes, if there are any, and what plays them: single ones, and loops.
    let bank: Bank?
    let clips: UnsafeMutablePointer<Clip>, reels: UnsafeMutablePointer<Reel>
    /// A blow that is never heard: made only to learn how the place answers its kind, when a take is played for it.
    let scratch: UnsafeMutablePointer<Hit>
    /// One voice's samples, before they are placed.
    let mono: UnsafeMutablePointer<Float>
    // What is ducked, what is not, and what goes to the ground to be given back.
    private let mainL: UnsafeMutablePointer<Float>, mainR: UnsafeMutablePointer<Float>, overL: UnsafeMutablePointer<Float>, overR: UnsafeMutablePointer<Float>
    private let sendBus: UnsafeMutablePointer<Float>, slapBus: UnsafeMutablePointer<Float>
    private var space: Space, master = Master()
    private let spareL: UnsafeMutablePointer<Float>, spareR: UnsafeMutablePointer<Float>
    private var spare = 0
    /// How many voices and beds sounded in the last block, for the workbench.
    private(set) var busy = 0, most = 0, dropped = 0
    /// Fewer voices at once, on battery.
    var thrifty = false

    init(bank: Bank? = nil) {
        self.bank = bank
        func make<T>(_ n: Int) -> UnsafeMutablePointer<T> { UnsafeMutablePointer<T>.allocate(capacity: n) }
        func floats(_ n: Int) -> UnsafeMutablePointer<Float> { let p: UnsafeMutablePointer<Float> = make(n); p.initialize(repeating: 0, count: n); return p }
        inbox = make(room)
        pending = make(room)
        (hits, tones, voxes, washes, grains, motors, chirps) = (make(Synth.hitCount), make(Synth.toneCount), make(Synth.voxCount), make(Synth.washCount), make(Synth.grainCount), make(Synth.motorCount), make(Synth.chirpCount))
        for i in 0..<Synth.hitCount { hits.advanced(by: i).initialize(to: Hit(place: Place(tail: floats(32)))) }
        for i in 0..<Synth.toneCount { tones.advanced(by: i).initialize(to: Tone(place: Place(tail: floats(32)))) }
        for i in 0..<Synth.voxCount { voxes.advanced(by: i).initialize(to: Vox(place: Place(tail: floats(32)))) }
        for i in 0..<Synth.washCount { washes.advanced(by: i).initialize(to: Wash(bed: Bed(place: Place(tail: floats(32))))) }
        for i in 0..<Synth.grainCount { grains.advanced(by: i).initialize(to: Grains(bed: Bed(place: Place(tail: floats(32))))) }
        for i in 0..<Synth.motorCount { motors.advanced(by: i).initialize(to: Motor(bed: Bed(place: Place(tail: floats(32))))) }
        for i in 0..<Synth.chirpCount { chirps.advanced(by: i).initialize(to: Chirp(bed: Bed(place: Place(tail: floats(32))))) }
        (clips, reels, scratch) = (make(Synth.clipCount), make(Synth.reelCount), make(1))
        for i in 0..<Synth.clipCount { clips.advanced(by: i).initialize(to: Clip(place: Place(tail: floats(32)))) }
        for i in 0..<Synth.reelCount { reels.advanced(by: i).initialize(to: Reel(bed: Bed(place: Place(tail: floats(32))))) }
        scratch.initialize(to: Hit(place: Place(tail: floats(32))))
        mono = floats(Synth.block)
        (mainL, mainR, overL, overR, sendBus, slapBus) = (floats(Synth.block), floats(Synth.block), floats(Synth.block), floats(Synth.block), floats(Synth.block), floats(Synth.block))
        (spareL, spareR) = (floats(Synth.block), floats(Synth.block))
        space = Space()
    }

    // From the score's thread.

    /// The sample the render has come to, as near as the score needs it.
    var now: Int { os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }; return told }
    func send(_ cues: [Cue]) {
        os_unfair_lock_lock(&lock)
        for c in cues where waiting < room { inbox[waiting] = c; waiting += 1 }
        os_unfair_lock_unlock(&lock)
    }
    /// The ground it is heard on, and how loud all of it is to be: both come about smoothly, over a second or so. `quick`: what goes down is gone in a fifth
    /// of a second, for a saver that is gone as fast.
    func set(ground g: Acoustic? = nil, gain: Float? = nil, quick: Bool? = nil) {
        os_unfair_lock_lock(&lock)
        if let g, g != ground { (ground, newGround) = (g, Space.Suit(g)) }
        if let gain { toGain = gain }
        if let quick { hurry = quick }
        os_unfair_lock_unlock(&lock)
    }

    // On the render's thread.

    /// What has been handed over, if the score is not handing something over just now: then it waits for the next block.
    private func take() {
        guard os_unfair_lock_trylock(&lock) else { return }
        for i in 0..<waiting {
            if due < room { pending[due] = inbox[i]; due += 1 } else { dropped += 1 }
        }
        waiting = 0
        told = clock
        if let g = newGround { newGround = nil; space.suit = g }
        (master.toGain, master.quick) = (toGain, hurry)
        os_unfair_lock_unlock(&lock)
    }

    /// The next `frames` samples for each ear, a multiple of `block`.
    func render(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ frames: Int) {
        var done = 0
        let n = Synth.block
        while done < frames {
            take()
            var i = 0
            while i < due {
                if pending[i].when < clock + n { begin(pending[i]); due -= 1; pending[i] = pending[due] } else { i += 1 }
            }
            mainL.update(repeating: 0, count: n); mainR.update(repeating: 0, count: n); overL.update(repeating: 0, count: n); overR.update(repeating: 0, count: n)
            sendBus.update(repeating: 0, count: n); slapBus.update(repeating: 0, count: n)
            var sounding = 0
            var mark = audit ? mach_absolute_time() : 0
            // A voice whose arithmetic has gone wrong is dropped, not heard: one number that is none would silence everything after it.
            for i in 0..<Synth.hitCount where hits[i].on { hits[i].render(mono, n); if sound(1) { lay(&hits[i].place) } else { hits[i].on = false }; sounding += 1 }
            if audit { let now = mach_absolute_time(); spent[0] += now - mark; mark = now }
            for i in 0..<Synth.toneCount where tones[i].on { tones[i].render(mono, n); if sound(2) { lay(&tones[i].place) } else { tones[i].on = false }; sounding += 1 }
            if audit { let now = mach_absolute_time(); spent[1] += now - mark; mark = now }
            for i in 0..<Synth.voxCount where voxes[i].on { voxes[i].render(mono, n); if sound(3) { lay(&voxes[i].place) } else { voxes[i].on = false }; sounding += 1 }
            if audit { let now = mach_absolute_time(); spent[2] += now - mark; mark = now }
            for i in 0..<Synth.washCount where washes[i].bed.on { washes[i].bed.follow(clock); washes[i].render(mono, n); if sound(4) { lay(&washes[i].bed.place) } else { washes[i].bed.on = false }; sounding += 1 }
            if audit { let now = mach_absolute_time(); spent[3] += now - mark; mark = now }
            for i in 0..<Synth.grainCount where grains[i].bed.on { grains[i].bed.follow(clock); grains[i].render(mono, n, clock); if sound(5) { lay(&grains[i].bed.place) } else { grains[i].bed.on = false }; sounding += 1 }
            if audit { let now = mach_absolute_time(); spent[4] += now - mark; mark = now }
            for i in 0..<Synth.motorCount where motors[i].bed.on { motors[i].bed.follow(clock); motors[i].render(mono, n); if sound(6) { lay(&motors[i].bed.place) } else { motors[i].bed.on = false }; sounding += 1 }
            if audit { let now = mach_absolute_time(); spent[5] += now - mark; mark = now }
            for i in 0..<Synth.chirpCount where chirps[i].bed.on { chirps[i].bed.follow(clock); chirps[i].render(mono, n); if sound(7) { lay(&chirps[i].bed.place) } else { chirps[i].bed.on = false }; sounding += 1 }
            if audit { let now = mach_absolute_time(); spent[6] += now - mark; mark = now }
            if let bank {
                for i in 0..<Synth.clipCount where clips[i].on { clips[i].render(mono, n, bank.samples); lay(&clips[i].place); sounding += 1 }
                for i in 0..<Synth.reelCount where reels[i].bed.on { reels[i].bed.follow(clock); reels[i].render(mono, n, bank.samples); lay(&reels[i].bed.place); sounding += 1 }
                if audit { let now = mach_absolute_time(); spent[9] += now - mark; mark = now }
            }
            (busy, most) = (sounding, max(most, sounding))
            space.answer(sendBus, slapBus, mainL, mainR, n)
            if audit { let now = mach_absolute_time(); spent[7] += now - mark; mark = now }
            master.finish(mainL, mainR, overL, overR, left + done, right + done, n)
            if audit { spent[8] += mach_absolute_time() - mark }
            clock += n
            done += n
        }
    }

    /// As `render`, for any number of samples: what a block has left over waits for the next call.
    func fill(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ frames: Int) {
        var done = 0
        while done < frames {
            if spare == 0 { render(spareL, spareR, Synth.block); spare = Synth.block }
            let n = min(spare, frames - done), from = Synth.block - spare
            (left + done).update(from: spareL + from, count: n)
            (right + done).update(from: spareR + from, count: n)
            spare -= n
            done += n
        }
    }

    /// Whether the block just made is one of numbers; if not, which kind of voice made it is kept for the workbench.
    @inline(__always) private func sound(_ kind: Int) -> Bool {
        if (mono[0] + mono[Synth.block - 1]).isFinite { return true }
        faults += 1
        faulty = kind
        return false
    }
    private(set) var faults = 0, faulty = 0
    /// For the workbench: how much of all that was heard each voice made, when it asks.
    var audit = false
    /// And what each part of the work took, in the clock's own ticks: blows, tones, throats, washes, grains, motors, crickets, the ground's answer, the master, recorded takes.
    let spent: UnsafeMutablePointer<UInt64> = { let p = UnsafeMutablePointer<UInt64>.allocate(capacity: 10); p.initialize(repeating: 0, count: 10); return p }()
    let energy: UnsafeMutablePointer<Double> = { let p = UnsafeMutablePointer<Double>.allocate(capacity: Voice.allCases.count); p.initialize(repeating: 0, count: Voice.allCases.count); return p }()

    /// A voice's block into both ears, dulled by the air, the farther ear a little late; and its share to the ground.
    @inline(__always) private func lay(_ p: inout Place) {
        let n = Synth.block, m = mono
        var lp = p.lp
        p.dull += (p.toDull - p.dull) * 0.05
        let a = p.dull
        for i in 0..<n { lp += a * (m[i] - lp); m[i] = lp }
        p.lp = abs(lp) < 1e-20 ? 0 : lp
        let l = p.over ? overL : mainL, r = p.over ? overR : mainR
        let nextL = p.left + (p.toLeft - p.left) * p.glide, nextR = p.right + (p.toRight - p.right) * p.glide
        let stepL = (nextL - p.left) / Float(n), stepR = (nextR - p.right) / Float(n)
        p.lag += (p.toLag - p.lag).signum()
        let lag = Int(abs(p.lag)), near = p.lag >= 0 ? l : r, late = p.lag >= 0 ? r : l
        var g = p.lag >= 0 ? p.left : p.right, h = p.lag >= 0 ? p.right : p.left
        let dg = p.lag >= 0 ? stepL : stepR, dh = p.lag >= 0 ? stepR : stepL
        for i in 0..<n { near[i] += m[i] * g; g += dg }
        for i in 0..<lag { late[i] += p.tail[32 - lag + i] * h; h += dh }
        for i in lag..<n { late[i] += m[i - lag] * h; h += dh }
        (p.left, p.right) = (nextL, nextR)
        for i in 0..<32 { p.tail[i] = m[n - 32 + i] }
        if audit { var sum: Float = 0; for i in 0..<n { sum += m[i] * m[i] }; energy[Int(p.voice)] += Double(sum * (p.left * p.left + p.right * p.right)) }
        let s = p.send, e = p.slap
        if s > 0 { for i in 0..<n { sendBus[i] += m[i] * s } }
        if e > 0 { for i in 0..<n { slapBus[i] += m[i] * e } }
    }

    /// How a cue's place sounds: `wet` is how much of it the ground answers, `crack` how much of that as single echoes.
    func place(_ c: Cue, wet: Float = 1, crack: Float = 0, over: Bool = false, into p: inout Place, at once: Bool = true) {
        let pan = min(max(c.pan, -1), 1), turn = (pan * 0.86 + 1) * (.pi / 4), far = max(c.far, 1)
        (p.toLeft, p.toRight) = (cos(turn) * c.gain, sin(turn) * c.gain)
        // The air takes the top off: at 60 m what is above 6 kHz is half gone, at 500 m what is above 1300.
        // And nothing at all from what is as near as can be: a recording that has its own distance in it is given whole.
        p.toDull = far <= 1 ? 1 : 1 - exp(-2 * .pi * min(13000 * 60 / (60 + far), 13000) / Synth.rate)
        let depth = (0.25 + 0.75 * far / (far + 160)) * c.gain
        (p.send, p.slap, p.over, p.voice) = (wet * c.wet * depth * 0.5, crack * c.echo * c.gain, over, c.voice.rawValue)
        // A tenth of what a head's width would make it: more, and the two speakers of a laptop, which reach both ears, turn whatever moves into a flanger.
        p.toLag = Int32(pan * 0.0001 * Synth.rate)
        if once {
            (p.left, p.right, p.dull, p.lp, p.lag, p.glide) = (p.toLeft, p.toRight, p.toDull, 0, p.toLag, 1)
            p.tail.update(repeating: 0, count: 32)
        }
    }
    /// What is under way falls silent within a few hundredths of a second: for a fight that is cut off.
    var limited: (samples: Int, deepest: Float) { (master.held1, master.deepest) }
    func duck(to: Float, for seconds: Float) { master.duck(to: to, for: seconds) }
    func stun(_ much: Float) { master.stun = max(master.stun, much) }
}

/// Something that goes on: its level comes and goes smoothly, and it dies away of itself when nobody keeps it up.
struct Bed {
    var on = false, key: Int32 = -1, until = 0
    var level: Float = 0, toLevel: Float = 0, power: Float = 0, toPower: Float = 0, many: Float = 1, toMany: Float = 1
    var place: Place

    /// A block further: towards what was last asked for, or towards silence once that is out of date.
    @inline(__always) mutating func follow(_ clock: Int) {
        if clock > until { toLevel = 0 }
        level += (toLevel - level) * (toLevel > level ? 0.006 : 0.003)
        power += (toPower - power) * 0.008
        many += (toMany - many) * 0.008
        if toLevel == 0, level < 2e-5 { on = false }
    }
    mutating func keep(_ c: Cue, level l: Float) {
        (until, toLevel, toPower, toMany) = (c.when + Int(c.hold), l, c.power, c.many)
        if !on { (on, key, level, power, many) = (true, c.key, 0, c.power, c.many) }
    }
}

/// What the ground gives back: a few single echoes off woods, slopes and walls, and a wash of them that dies away, longer among hills than on a plain.
struct Space {
    private static let lines = 8, most = 8192, long = 65536, echoes = 18
    private let ring: UnsafeMutablePointer<Float> = { let p = UnsafeMutablePointer<Float>.allocate(capacity: lines * most); p.initialize(repeating: 0, count: lines * most); return p }()
    private let slap: UnsafeMutablePointer<Float> = { let p = UnsafeMutablePointer<Float>.allocate(capacity: long); p.initialize(repeating: 0, count: long); return p }()
    private var at = 0, far = 0
    /// The numbers of a kind of ground: how long each line of its wash is and how much comes back round it, how dull and how loud it is; and its echoes, eighteen
    /// of them, off whatever stands about: how late each, how loud in each ear, how dull.
    struct Suit {
        var length = SIMD8<Int32>(), back = SIMD8<Float>(), damp: Float = 0.8, wet: Float = 0.2
        var late = SIMD32<Int32>(), echoL = SIMD32<Float>(), echoR = SIMD32<Float>(), echoDull: Float = 0.1, pre = 600

        init(_ g: Acoustic) {
            // How long its wash lasts, how dull it is, how loud; when its first and last echoes come, in thousandths of a second, how loud they are and how dull;
            // and how large the place is.
            let (seconds, dark, level, first, last, loud, dim, size): (Float, Float, Float, Float, Float, Float, Float, Float)
            switch g {
            case .open: (seconds, dark, level, first, last, loud, dim, size) = (1.1, 0.8, 0.16, 190, 1100, 0.05, 0.10, 1)
            case .rolling: (seconds, dark, level, first, last, loud, dim, size) = (2.6, 0.82, 0.26, 240, 1300, 0.11, 0.08, 1)
            case .wooded: (seconds, dark, level, first, last, loud, dim, size) = (1.5, 0.85, 0.24, 110, 800, 0.10, 0.07, 0.8)
            case .walled: (seconds, dark, level, first, last, loud, dim, size) = (1.7, 0.6, 0.26, 60, 700, 0.12, 0.16, 0.7)
            case .indoor: (seconds, dark, level, first, last, loud, dim, size) = (0.7, 0.45, 0.30, 9, 90, 0.14, 0.3, 0.35)
            case .water: (seconds, dark, level, first, last, loud, dim, size) = (1.8, 0.75, 0.16, 350, 1300, 0.06, 0.09, 1)
            }
            let base = SIMD8<Float>(1543, 1877, 2311, 2693, 3167, 3613, 4079, 4729)
            for i in 0..<8 {
                length[i] = Int32(base[i] * size)
                back[i] = pow(10, -3 * Float(length[i]) / (seconds * Synth.rate))
            }
            // The echoes come thicker and fainter as they come later, each from somewhere of its own: never two grounds alike, always the same for one kind.
            var dice = UInt32(g.rawValue) &* 2_654_435_761 | 1
            for i in 0..<Space.echoes {
                let when = first * pow(last / first, (Float(i) + chance(&dice)) / Float(Space.echoes)), side = chance(&dice), fade = loud * 1.3 * pow(first / when, 0.9) * (0.35 + 0.65 * chance(&dice)) * (chance(&dice) < 0.5 ? -1 : 1)
                (late[i], echoL[i], echoR[i]) = (Int32(when * Synth.rate / 1000), fade * (1 - side) * 2, fade * side * 2)
            }
            (damp, wet, echoDull, pre) = (dark, level, dim, Int(0.012 * size * Synth.rate))
        }
    }
    var suit = Suit(.open)
    private var low = SIMD8<Float>(), wet: Float = 0.2, dullL: Float = 0, dullR: Float = 0

    /// Adds its answer to `send` and `echo` into both ears.
    mutating func answer(_ send: UnsafeMutablePointer<Float>, _ echo: UnsafeMutablePointer<Float>, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        let mask = Space.most - 1, wide = Space.long - 1
        wet += (suit.wet - wet) * 0.02
        let length = suit.length, late = suit.late, echoL = suit.echoL, echoR = suit.echoR, echoDull = suit.echoDull, pre = suit.pre, damp = suit.damp, back = suit.back
        for i in 0..<n {
            slap[far & wide] = echo[i] + send[i] * 0.5
            var a: Float = 0, b: Float = 0
            for k in 0..<Space.echoes { let s = slap[(far - Int(late[k])) & wide]; a += s * echoL[k]; b += s * echoR[k] }
            dullL += echoDull * (a - dullL)
            dullR += echoDull * (b - dullR)
            // The wash begins a moment after the sound, as from somewhere.
            let x = slap[(far - pre) & wide] + (dullL + dullR) * 0.4
            far += 1
            var out = SIMD8<Float>()
            for k in 0..<8 { out[k] = ring[k << 13 | (at - Int(length[k])) & mask] }
            low += (out - low) * (1 - damp)
            // Each line feeds all the others, in such a way that nothing is lost but what the air takes.
            var h = low * back
            let s = h.sum() * 0.25
            h = s - h
            for k in 0..<8 { ring[k << 13 | at & mask] = h[k] + (k % 2 == 0 ? x : -x) * 0.35 }
            at += 1
            l[i] += dullL + (out[0] + out[2] - out[4] + out[6]) * wet
            r[i] += dullR + (out[1] - out[3] + out[5] + out[7]) * wet
        }
        for k in 0..<8 where abs(low[k]) < 1e-20 { low[k] = 0 }
    }
}

/// The last of it: what is loudest makes the rest duck; a stun grenade leaves the ears ringing; nothing leaves louder than the ceiling, and nothing begins or ends with a click.
struct Master {
    /// How many samples everything comes out late by, for the limiter to have seen it coming.
    static let ahead = 240
    var gain: Float = 0, toGain: Float = 0, quick = false
    private var ducked: Float = 1, duckTo: Float = 1, duckFor = 0
    var stun: Float = 0
    private var ringing: Float = 0, deafL: Float = 0, deafR: Float = 0
    private var hpL: Float = 0, hpR: Float = 0
    private let heldL: UnsafeMutablePointer<Float> = { let p = UnsafeMutablePointer<Float>.allocate(capacity: 256); p.initialize(repeating: 0, count: 256); return p }()
    private let heldR: UnsafeMutablePointer<Float> = { let p = UnsafeMutablePointer<Float>.allocate(capacity: 256); p.initialize(repeating: 0, count: 256); return p }()
    private var at = 0, squeeze: Float = 1, least: Float = 1, held = 0
    /// For the workbench: the samples it held down by more than a decibel, and the most it ever held down by.
    private(set) var held1 = 0, deepest: Float = 1
    /// The loudest a sample may be: 1.5 dB under full scale, so that between the samples it stays 1 dB under. The mix is made to stay under it by itself, a bomb by ducking
    /// the rest; this is for what does not.
    static let ceiling: Float = 0.84

    mutating func duck(to: Float, for seconds: Float) { (duckTo, duckFor) = (min(duckTo, to), max(duckFor, Int(seconds * Synth.rate))) }

    mutating func finish(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ ol: UnsafeMutablePointer<Float>, _ or: UnsafeMutablePointer<Float>,
                         _ outL: UnsafeMutablePointer<Float>, _ outR: UnsafeMutablePointer<Float>, _ n: Int) {
        if duckFor > 0 { duckFor -= n } else { duckTo += (1 - duckTo) * 0.004 }
        // Deafened, the world is dull and far off, and a high note stands in the ears; both pass in a few seconds.
        stun *= 0.99955
        if stun < 1e-4 { stun = 0 }
        let deaf = stun > 0 ? 1 - exp(-2 * .pi * (16000 * pow(0.03, min(stun * 1.4, 1)) + 300) / Synth.rate) : 1, hush = 1 - 0.75 * min(stun * 1.3, 1)
        for i in 0..<n {
            ducked += (duckTo - ducked) * (duckTo < ducked ? 0.004 : 0.0006)
            // Down in a hurry: 50 dB in a seventh of a second, which is still no step.
            gain += (toGain - gain) * (quick && toGain < gain ? 0.0008 : 0.00008)
            var a = l[i] * ducked * hush, b = r[i] * ducked * hush
            if stun > 0 {
                deafL += deaf * (a - deafL); deafR += deaf * (b - deafR)
                ringing += 4130 / Synth.rate
                if ringing > 1 { ringing -= 1 }
                let tone = wave(ringing) * 0.05 * min(stun * 1.6, 1)
                (a, b) = (deafL + tone, deafR + tone * 0.92)
            }
            a += ol[i]; b += or[i]
            // Nothing that stands still: but a gun's weight, which lies from 30 Hz up, is left whole.
            hpL += 0.0008 * (a - hpL); hpR += 0.0008 * (b - hpR)
            a = (a - hpL) * gain; b = (b - hpR) * gain
            // The limiter looks 5 ms ahead, so that it has turned down by the time a peak comes.
            let peak = max(abs(a), abs(b)), want = peak > Master.ceiling ? Master.ceiling / peak : 1
            if want < least { least = want; held = Master.ahead } else if held > 0 { held -= 1 } else { least += (1 - least) * 0.0004 }
            squeeze += (least - squeeze) * (least < squeeze ? 0.03 : 0.001)
            if squeeze < 0.89 { held1 += 1 }
            deepest = min(deepest, squeeze)
            let k = at & 255, j = (at - Master.ahead) & 255
            (heldL[k], heldR[k]) = (a, b)
            at += 1
            outL[i] = min(max(heldL[j] * squeeze, -Master.ceiling), Master.ceiling)
            outR[i] = min(max(heldR[j] * squeeze, -Master.ceiling), Master.ceiling)
        }
        if abs(hpL) < 1e-20 { hpL = 0 }
        if abs(hpR) < 1e-20 { hpR = 0 }
        if abs(deafL) < 1e-20 { deafL = 0 }
        if abs(deafR) < 1e-20 { deafR = 0 }
    }
}
