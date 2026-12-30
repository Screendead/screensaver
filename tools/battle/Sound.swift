import Foundation
import QuartzCore
import Strata
import StrataCore
import simd

// What the battles sound like, offline: a fight's own din, one sound alone, or a scene played from a script for fights nobody fights yet (Scenes.swift).

/// The sound of whatever the workbench steps through: every tick heard, and as much of it rendered as the tick is seen for.
final class Track: Ears {
    let orchestra: Orchestra
    /// How much faster than life the ticks go by that a theatre tells it of.
    var speed = 1.0
    /// For a film: how many frames a second it has. Each of its frames is drawn after the picture has gone on by a frame's time, so the film shows
    /// everything a frame before its sound: the sound is moved back by as much, and begins on the frame a thing is first seen in.
    var fps = 0.0
    private(set) var samples: [Float] = [], spent = 0.0
    private var owed = 0.0
    /// The synth's clock at the first sample that was kept.
    private var origin: Int?
    /// What listening to the fight's ticks cost the thread that draws it: in all, and the worst of them.
    private var heard = 0.0, slowest = 0.0
    /// How much of each sound the fight said, over the ticks that were kept.
    private var said = [Float](repeating: 0, count: Din.Sound.allCases.count), ticks = 0
    /// Every gun and burst that was drawn in the ticks that were kept, and how large: a burst's size is in points of a picture 1728 wide.
    private var drawn: [(Din.Sound, Float)] = []
    /// How many of them a second, and how the bursts' sizes lie.
    func census(over seconds: Double) -> String {
        let bursts = drawn.filter { $0.1 > 0 }.map(\.1).sorted(), guns = drawn.count - bursts.count
        func part(_ p: Double) -> Float { bursts.isEmpty ? 0 : bursts[min(Int(p * Double(bursts.count)), bursts.count - 1)] }
        func between(_ a: Float, _ b: Float) -> Double { Double(bursts.filter { $0 >= a && $0 < b }.count) / seconds }
        let kinds = Dictionary(grouping: drawn, by: { $0.0 }).map { "\($0.key) \(String(format: "%.1f", Double($0.value.count) / seconds))" }.sorted().joined(separator: ", ")
        return String(format: "drawn a second: %.1f bursts, %.1f guns firing (%@); bursts' sizes in points: least %.0f, a tenth under %.0f, half under %.0f, nine tenths under %.0f, largest %.0f; a second: %.1f under 4, %.1f of 4 to 8, %.1f of 8 to 16, %.1f of 16 to 32, %.1f over",
                      Double(bursts.count) / seconds, Double(guns) / seconds, kinds, part(0), part(0.1), part(0.5), part(0.9), part(1), between(0, 4), between(4, 8), between(8, 16), between(16, 32), between(32, 1e9))
    }
    var cost: String { String(format: "making cues of a tick took %.3f ms on average, %.3f at most", 1000 * heard / Double(max(ticks, 1)), 1000 * slowest) }
    var account: String { Din.Sound.allCases.filter { said[$0.rawValue] > 0 }.map { String(format: "\($0) %.1f", said[$0.rawValue] / Float(max(ticks, 1))) }.joined(separator: ", ") }

    init(seed: UInt32, rehearsed: Bool = false) {
        // Recorded takes from `--bank <folder>`, from build/sounds, or from where the saver looks; `--set bank=0`: the synthesizer alone.
        let bank = a.set["bank"] == 0 ? nil : Bank.found(first: ([a.bank, "build/sounds"] as [String]).filter { !$0.isEmpty }.map { URL(fileURLWithPath: $0) })
        if let bank { print("with recorded takes: \(bank.summary)") }
        orchestra = Orchestra(rehearsed: rehearsed, bank: bank, patient: true)
        if rehearsed, !orchestra.sounds { print("no engine is to be had here: this comes straight from the synth") }
        orchestra.begin(seed: seed, trims: a.set)
        orchestra.fade(to: 1 / a.headroom)
        orchestra.audit = true
        orchestra.journal = []
    }
    /// As much sound as a tick at `pace` lasts, kept or thrown away.
    func play(_ pace: Double, keep: Bool = true) {
        owed += 48000 / pace
        let frames = Int(owed), start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        owed -= Double(frames)
        if keep, origin == nil { origin = orchestra.clock }
        let s = orchestra.render(frames)
        spent += Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
        if keep { samples += s }
    }
    func hear(_ fight: any Fight, light: Float, through optic: Optic) {
        if origin == nil, fps > 0 { orchestra.film(fps: fps) }
        orchestra.hear(fight, light: light, through: optic)
        play(Double(fight.pace) * speed)
    }
    /// The theatre's fight on to `seconds` of battle, each tick heard.
    func hear(_ t: Theatre, until seconds: Double, keep: Bool = true) {
        // As the theatre itself goes on: the tick a moment is seen in has been made by then.
        while Double(t.age) < seconds * Double(Battle.rate) {
            t.pass(to: Double(t.age + 1) / Double(Battle.rate))
            // By the thread's own time: on a busy Mac the clock on the wall counts whoever else was let run meanwhile.
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            orchestra.hear(t.fight, light: 1, through: t.optic)
            let took = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
            (heard, slowest) = (heard + took, max(slowest, took))
            if keep { for n in t.fight.din.noises { said[n.sound.rawValue] += n.many; if n.moment >= 0 { drawn.append((n.sound, n.size)) } }; ticks += 1 }
            play(Double(t.fight.pace), keep: keep)
        }
    }
    /// Begins two and a half seconds before `seconds` of battle, so that by then whatever goes on is under way.
    func warm(_ t: Theatre, until seconds: Double) {
        t.pass(to: max(seconds - 2.5 * t.speed, 0.04))
        hear(t, until: seconds, keep: false)
    }

    /// Written as 24-bit PCM, coming up over the first `rise` seconds and gone by the last sample.
    func write(_ path: String, rise: Double = 0.25, fall: Double = 1.0) {
        if let journal = orchestra.journal, let origin, !journal.isEmpty { try? heard(journal, origin).write(toFile: path + ".heard.txt", atomically: true, encoding: .utf8) }
        // What is heard comes `latency` after its moment: the sound begins that much later than the picture does, and is moved back by it.
        let late = Orchestra.latency + ahead, frames = samples.count / 2 - late, up = Int(rise * 48000), down = Int(fall * 48000)
        var data = Data(capacity: 44 + frames * 6)
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + frames * 6)); data.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(2)); put(UInt32(48000)); put(UInt32(48000 * 6)); put(UInt16(6)); put(UInt16(24))
        data.append(contentsOf: Array("data".utf8)); put(UInt32(frames * 6))
        for i in 0..<frames {
            let fade = Float(min(1, Double(i) / Double(max(up, 1)), Double(frames - 1 - i) / Double(max(down, 1))))
            for c in 0..<2 {
                let v = Int32((samples[(i + late) * 2 + c] * fade * 8_388_607).rounded())
                data.append(UInt8(truncatingIfNeeded: v)); data.append(UInt8(truncatingIfNeeded: v >> 8)); data.append(UInt8(truncatingIfNeeded: v >> 16))
            }
        }
        try! data.write(to: URL(fileURLWithPath: path))
    }
    /// The loudest sample, and the loudest half second, in dB below full scale.
    var levels: (peak: Float, loudest: Float) {
        var peak: Float = 0, best: Float = 0, sum: Float = 0
        let span = 48000
        for i in samples.indices {
            peak = max(peak, abs(samples[i]))
            sum += samples[i] * samples[i]
            if i >= span { sum -= samples[i - span] * samples[i - span] }
            best = max(best, sum)
        }
        return (20 * log10(max(peak, 1e-9)), 10 * log10(max(best / Float(span), 1e-12)))
    }
    func report(_ what: String) {
        let secs = Double(samples.count) / 96000, l = levels, load = orchestra.load
        print("heard, in dB: " + orchestra.account(over: secs))
        print("the work, in ms: " + orchestra.shares)
        let held = orchestra.limited(over: secs)
        print(String(format: "the limiter held it down by more than 1 dB for %.1f%% of the time, by %.1f dB at most", 100 * held.share, held.most))
        print(String(format: "%@: %.1f s, peak %.1f dB, loudest half second %.1f dB; rendered in %.2f s, %.1f%% of one core; %d sounding at most, %d cues lost%@",
                     what, secs, l.peak, l.loudest, spent, 100 * spent / max(secs, 0.01), load.most, load.dropped, load.faults > 0 ? ", \(load.faults) voices dropped for bad arithmetic, the last of kind \(load.faulty)" : ""))
    }
    /// Each line: the second it is heard at, where on the field, what, where its take begins in the bank, how large it is drawn in points, and how
    /// many dB under full scale its loudest sample is.
    private func heard(_ journal: [(when: Int, voice: String, at: SIMD2<Float>, take: Int, size: Float, level: Float, battery: Int)], _ origin: Int) -> String {
        journal.map { String(format: "%.4f %.4f %.4f %@ %d %.1f %.1f %d", Double($0.when - origin - Orchestra.latency - ahead) / 48000, $0.at.x, $0.at.y, $0.voice, $0.take, $0.size, 20 * log10(max($0.level, 1e-6)), $0.battery) }.joined(separator: "\n") + "\n"
    }
    private var ahead: Int { fps > 0 ? Int(48000 / fps) : 0 }
    /// Puts it into a film that was written without sound.
    func join(_ film: String, into file: String) {
        // Beside the film, when each gun and burst in it is heard and where on the field it is, for tools/sound/sync.py to hold against the frames.
        if let journal = orchestra.journal, let origin {
            try? heard(journal, origin).write(toFile: file + ".heard.txt", atomically: true, encoding: .utf8)
        }
        let held = orchestra.limited(over: Double(samples.count) / 96000)
        print(String(format: "the limiter held its sound down by more than 1 dB for %.1f%% of the time, by %.1f dB at most", 100 * held.share, held.most))
        let wav = file + ".wav"
        write(wav, rise: 0.4)
        let ff = Process()
        ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        ff.arguments = ["-v", "error", "-y", "-i", film, "-i", wav, "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart", file]
        try! ff.run()
        ff.waitUntilExit()
        guard ff.terminationStatus == 0 else { print("the film could not be given its sound: it is \(film), its sound \(wav)"); return }
        try? FileManager.default.removeItem(atPath: wav)
        try? FileManager.default.removeItem(atPath: film)
    }
}

/// `din <out.wav>`: the fight asked for, from `--from` seconds of battle for `--secs` of listening; `--sound name`: that sound alone; `--scene name`: a scene from
/// a script, or `fleet`, a naval battle; `--sound all`: every sound there is, how loud and how long.
func din() {
    if a.sound == "all" { everySound(); return }
    let track = Track(seed: a.seed, rehearsed: a.marks)
    if let sound = Din.Sound.allCases.first(where: { "\($0)" == a.sound }) {
        alone(sound, on: track)
        track.write(a.file, rise: 0.01, fall: 0.3)
        track.report("\(sound)")
    } else if !a.sound.isEmpty {
        print("no such sound: \(a.sound). There are: " + Din.Sound.allCases.map { "\($0)" }.joined(separator: " "))
        exit(2)
    } else if a.scene == "stop" {
        // What `stop()` does to a battery in full cry, a second in: how far down it is 0.1, 0.15 and 0.2 s later, and the largest step between two samples on the way.
        let script = scripts.first { $0.name == "tanks" }!
        script.play(on: track, seconds: 1)
        let before = track.samples.suffix(9600).map { $0 * $0 }.reduce(0, +) / 9600
        track.orchestra.fade(to: 0, quick: true)
        let from = track.samples.count
        script.play(on: track, seconds: 0.4, from: 1)
        func level(_ a: Double, _ b: Double) -> Float { let s = track.samples[(from + Int(a * 96000))..<(from + Int(b * 96000))]; return 10 * log10(max(s.map { $0 * $0 }.reduce(0, +) / Float(s.count), 1e-20) / before) }
        var step: Float = 0
        for i in stride(from: from + 2, to: track.samples.count, by: 1) { step = max(step, abs(track.samples[i] - track.samples[i - 2])) }
        print(String(format: "stopped: %.0f dB after 0.1 s, %.0f dB after 0.15 s, %.0f dB after 0.2 s; the largest step on the way down %.4f of full scale", level(0.09, 0.1), level(0.14, 0.15), level(0.19, 0.2), step))
        track.write(a.file, rise: 0.01, fall: 0.001)
    } else if a.scene == "fleet" {
        // A naval battle as it is fought: nothing of it needs the GPU but its picture.
        let v = Venue(era: a.era ?? .bronze, action: .sea, pace: 30), sea = Sea(seed: a.seed, size: SIMD2(1728, 1120), era: v.era)
        var f = Armada(sea, era: v.era, seed: a.seed, houses: ["A", "B"])
        while Double(f.time) < a.from + a.secs {
            f.hush()
            f.step(sea)
            guard Double(f.time) > a.from - 2.5 else { continue }
            track.orchestra.hear(f.din, on: v)
            track.play(30, keep: Double(f.time) > a.from)
        }
        track.write(a.file)
        track.report("\(v.era.rawValue) sea, seed \(a.seed), from \(a.from) s")
    } else if !a.scene.isEmpty {
        guard let scene = scripts.first(where: { $0.name == a.scene }) else { print("no such scene: \(a.scene). There are: " + scripts.map(\.name).joined(separator: " ")); exit(2) }
        scene.play(on: track, seconds: a.secs)
        track.write(a.file)
        track.report(scene.name)
    } else {
        let t = theatre()
        track.warm(t, until: a.from)
        track.hear(t, until: a.from + a.secs * t.speed)
        track.write(a.file)
        track.report("\(t.fight.engagement.era.rawValue) \(t.fight.engagement.action.rawValue), seed \(a.seed), from \(a.from) s")
        print("a tick said, on average: " + track.account)
        print(track.census(over: a.secs))
        print(track.cost)
        tell(t.fight)
    }
}

/// The venue `--era` and `--action` ask for, with nothing on it.
func venue(pace: Float = 30) -> Venue { Venue(era: a.era ?? .powder, action: a.action ?? .battle, pace: pace) }

/// One sound by itself, in the middle of the field or at `--center x,y`: said once, or for four seconds if it is one that goes on, or if `--count` says how
/// many of it there are in every tick, as in a battle.
func alone(_ sound: Din.Sound, on track: Track, many: Float? = nil, power: Float? = nil, seconds: Double? = nil) {
    let s = venue(), at = a.center.map { SIMD2<Float>($0) } ?? [0.5, 0.6], ticks = Int((seconds ?? a.secs) * 30), goes = sound.lasts || sound == .automatic || many != nil || a.count != 200
    for k in 0..<ticks {
        var d = Din()
        // A single one a second in, when the engine has come up.
        if goes ? k >= 6 && k < 126 : k == 30 { d.add(sound, at: at, power: power ?? a.power, many: many ?? Float(a.count == 200 ? 1 : a.count), whose: Int(a.seed) % 8) }
        track.orchestra.hear(d, on: s, air: false)
        track.play(30)
    }
}
/// Every sound in turn, with nothing else, singly and as many as a battle has of it in one place: how loud its loudest sample and half second are, to set them
/// against each other. `--headroom 4` renders it four times softer, to see what the limiter would have held down.
func everySound() {
    let crowds: [(Din.Sound, Float, Float)] = [
        (.clash, 20, 1), (.thud, 3, 1), (.arrows, 10, 1), (.arrowfall, 10, 1), (.stone, 10, 1), (.musket, 10, 1), (.rifle, 10, 1), (.automatic, 6, 0.5), (.crowd, 3000, 0.9), (.crowd, 3000, 0.12), (.cheer, 3000, 1),
        (.rout, 1500, 1), (.march, 3000, 1), (.digging, 20, 1), (.hooves, 300, 1), (.hooves, 1, 1), (.wheels, 10, 1), (.oars, 60, 1), (.engine, 1, 0.7), (.engine, 12, 0.7), (.tracks, 1, 0.7), (.propeller, 4, 0.8),
        (.crickets, 3, 1), (.fire, 1, 1), (.siren, 1, 1),
    ]
    func line(_ sound: Din.Sound, _ many: Float?, _ power: Float?) {
        let track = Track(seed: a.seed)
        alone(sound, on: track, many: many, power: power, seconds: sound == .siren ? 12 : 4)
        let l = track.levels
        print(String(format: "%-11@ %@ peak %6.1f dB   loudest half second %6.1f dB", "\(sound)", many.map { String(format: "x%-5.0f p %.2f", $0, power ?? 1) } ?? "              ", l.peak, l.loudest))
    }
    for sound in Din.Sound.allCases { line(sound, nil, nil) }
    for (sound, many, power) in crowds { line(sound, many, power) }
}
