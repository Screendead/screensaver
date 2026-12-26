import AVFoundation
import StrataCore

/// The sound of the fights. It hears each tick of whichever is on and plays it through whatever the Mac plays sound through, coming up and going down with the
/// picture; or renders it, for the workbench. It makes no sound of its own accord, changes nothing of the Mac's sound, and leaves other apps' alone.
package final class Orchestra: Ears {
    private let synth: Synth, score: Score, bank: Bank?
    private var engine: AVAudioEngine?, watch: NSObjectProtocol?, format = AVAudioFormat(standardFormatWithSampleRate: Double(Synth.rate), channels: 2)!
    private var playing = false, light: Float = 1, optic = Optic.strategic, fight: ObjectIdentifier?, turn = 0
    /// 0 to 1.
    package var volume: Float = 0.7 { didSet { synth.set(gain: playing ? volume * light : 0) } }
    /// On battery: half the voices at once.
    package var thrifty = false { didSet { (synth.thrifty, score.thrifty) = (thrifty, thrifty) } }

    /// `rehearsed`: it plays nowhere, and `render` pulls it through the same engine it would play through.
    /// `bank`: recorded takes to play wherever there is one of a voice; with none, all of it is synthesized. `patient`: it waits for an age's takes to be in
    /// memory before it goes on, as the workbench must for the same sound every time; the saver never waits.
    package init(rehearsed: Bool = false, bank: Bank? = Bank.found(), patient: Bool = false) {
        (self.bank, self.patient) = (bank, patient)
        synth = Synth(bank: bank)
        score = Score(synth)
        if rehearsed {
            guard Orchestra.has(kAudioUnitSubType_GenericOutput) else { return }
            let e = AVAudioEngine()
            guard (try? e.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)) != nil, wire(e) else { return }
            (playing, engine) = (true, e)
            synth.set(gain: volume)
        }
    }
    deinit {
        if let watch { NotificationCenter.default.removeObserver(watch) }
        engine?.stop()
    }

    /// Whether the Mac has the piece of Core Audio an engine's output is made of. Where it has not, as inside a sandbox that is given no sound, or with nothing
    /// to play through, asking for an engine does not fail: it brings the whole app down.
    private static func has(_ output: OSType) -> Bool {
        var d = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: output, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, &d) != nil else { return false }
        guard output == kAudioUnitSubType_HALOutput else { return true }
        var device = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr && device != kAudioObjectUnknown
    }
    /// Whether it plays, or would: false where there is nothing to play through.
    package var sounds: Bool { engine != nil }

    /// The synth as a source of the engine, which mixes it into whatever the output's own format is.
    private func wire(_ e: AVAudioEngine) -> Bool {
        let synth = synth
        let node = AVAudioSourceNode(format: format) { _, _, frames, list in
            let b = UnsafeMutableAudioBufferListPointer(list)
            guard b.count > 1, let l = b[0].mData, let r = b[1].mData else { return noErr }
            synth.fill(l.assumingMemoryBound(to: Float.self), r.assumingMemoryBound(to: Float.self), Int(frames))
            return noErr
        }
        e.attach(node)
        e.connect(node, to: e.mainMixerNode, format: format)
        return (try? e.start()) != nil
    }

    /// Begins to play: silent until the first tick is heard, then up over a second.
    package func start() {
        guard !playing else { return }
        (playing, turn) = (true, turn + 1)
        if engine == nil { rewire() }
        synth.set(gain: volume * light, quick: false)
    }
    /// Silent within a fifth of a second, without a click, as fast as the picture goes when a key is touched; then it lets the output go.
    package func stop() {
        guard playing else { return }
        (playing, turn) = (false, turn + 1)
        synth.set(gain: 0, quick: true)
        let now = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self, turn == now else { return }
            engine?.stop()
            engine = nil
        }
    }
    /// A new engine for whatever the Mac plays through now: at the start, and whenever headphones are pulled out or another output is chosen, which stops the old one.
    private func rewire() {
        if let watch { NotificationCenter.default.removeObserver(watch) }
        engine?.stop()
        engine = nil
        guard Orchestra.has(kAudioUnitSubType_HALOutput) else { return }
        let e = AVAudioEngine()
        engine = wire(e) ? e : nil
        // The picture of a tick is on the glass some 30 ms after the tick was made; earphones without a wire take 150 to 250.
        let late = e.outputNode.presentationLatency
        score.slow = late.isFinite ? Int(max(min(late, 0.5) - 0.03, 0) * Double(Synth.rate)) : 0
        BugLog.note(String(format: "sound: %@, heard %.0f ms after it is made", engine == nil ? "none to be had" : "on", late * 1000))
        watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: .main) { [weak self] _ in
            guard let self, playing else { return }
            rewire()
        }
    }

    package func hear(_ fight: any Fight, light: Float, through optic: Optic) {
        let id = ObjectIdentifier(fight)
        self.optic = optic
        if id != self.fight {
            (self.fight, self.light) = (id, 0)
            score.reset(seed: fight.lab.seed)
            bank?.prepare(fight.engagement.era, wait: patient)
        }
        // By the square, so that it comes out of the dark after the picture and has gone before it.
        self.light = light * light
        let venue = Venue(fight, through: optic)
        synth.set(ground: venue.ground, gain: held ?? (playing ? volume * self.light : 0))
        // What goes by in the dark is not heard, nor does it wait to be.
        guard light > 0 || !patient && (fight as? Battle)?.aloud == nil else { return }
        // The workbench hears tick after tick without a gap; in the saver each is heard from when it is made, which is when it begins to be seen.
        guard let battle = fight as? Battle else { score.hear(fight.din, on: venue, from: patient ? nil : synth.now); return }
        // A battle's men count what there is to hear on the GPU. The workbench waits for it; the saver is told a moment later, and has each thing heard at
        // its place in the time since this tick was made, which is when it began to be seen.
        if patient { battle.settle(); score.hear(battle.din, on: venue); return }
        marks[battle.n & 7] = synth.now
        if battle.aloud == nil {
            battle.aloud = { [weak self, weak battle] tick in
                guard let self, let battle, ObjectIdentifier(battle) == self.fight, self.light > 0 else { return }
                self.score.hear(battle.din, on: Venue(battle, through: self.optic), from: self.marks[tick & 7])
            }
        }
    }

    // For the workbench, which has no fight for some of what it wants to hear.

    package func begin(seed: UInt32, trims: [String: Float] = [:]) { score.reset(seed: seed); score.trims = trims }
    package func hear(_ din: Din, on venue: Venue, air: Bool = true) {
        bank?.prepare(venue.era, wait: patient)
        synth.set(ground: venue.ground)
        score.hear(din, on: venue, air: air)
    }
    /// The next `frames` samples, left and right by turns. Not rehearsed, it comes straight from the synth, whatever `volume` is until `fade` is called.
    package func render(_ frames: Int) -> [Float] {
        var out = [Float](repeating: 0, count: frames * 2)
        if let engine, engine.isInManualRenderingMode, let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096) {
            var done = 0
            while done < frames, (try? engine.renderOffline(AVAudioFrameCount(min(frames - done, 4096)), to: buffer)) == .success, let c = buffer.floatChannelData {
                for i in 0..<Int(buffer.frameLength) { (out[(done + i) * 2], out[(done + i) * 2 + 1]) = (c[0][i], c[1][i]) }
                done += Int(buffer.frameLength)
            }
            return out
        }
        var l = [Float](repeating: 0, count: frames), r = l
        synth.fill(&l, &r, frames)
        for i in 0..<frames { (out[i * 2], out[i * 2 + 1]) = (l[i], r[i]) }
        return out
    }
    /// The synth's clock, in samples; and, once `journal` has been asked for, every single thing given a sound since: the sample it is heard at, what it
    /// is, where on the field, where among the bank's samples its take begins, how large it is drawn and how loud its loudest sample is, for the
    /// workbench to hold against the picture and against the take itself.
    package var clock: Int { synth.now }
    /// How many samples after its moment a thing is heard when the fight is heard tick by tick, as the workbench does: what a film's sound is moved by.
    package static let latency = Score.lead
    /// For a film of `fps` frames a second whose first frame's time begins now: what is seen is heard from the beginning of the frame that first shows it.
    package func film(fps: Double) { score.film = (synth.now + Score.lead, Double(Synth.rate) / fps) }
    package var journal: [(when: Int, voice: String, at: SIMD2<Float>, take: Int, size: Float, level: Float, battery: Int)]? {
        get { score.journal?.map { ($0.when, "\($0.voice)", $0.at, $0.take >= 0 ? synth.bank?.takes[$0.take].first ?? -1 : -1, $0.size, $0.level, $0.battery) } }
        set { score.journal = newValue.map { _ in [] } }
    }
    /// From here on it is as loud as this, whatever is on and however light it is.
    package func fade(to gain: Float, quick: Bool = false) { held = gain; synth.set(gain: gain, quick: quick) }
    private var held: Float?
    /// The synth's clock when each of the last ticks of a battle was made.
    private var marks = [Int](repeating: 0, count: 8)
    private let patient: Bool
    /// How many voices and beds sounded at once at most, and how many cues found no room.
    /// Each voice's share of what was heard, in dB below a full-scale sine over `seconds`, loudest first: said only if `audit` was set before.
    package var audit: Bool { get { synth.audit } set { synth.audit = newValue } }
    package func account(over seconds: Double) -> String {
        Voice.allCases.map { ($0, synth.energy[Int($0.rawValue)] / (seconds * Double(Synth.rate))) }.filter { $0.1 > 1e-9 }.sorted { $0.1 > $1.1 }
            .map { String(format: "\($0.0) %.0f", 10 * log10($0.1)) }.joined(separator: ", ")
    }
    /// What each part of the synth's work took, in thousandths of a second: said only if `audit` was set before.
    package var shares: String {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return zip(["blows", "tones", "throats", "washes", "grains", "motors", "crickets", "ground", "master", "takes"], 0..<10).map { String(format: "\($0.0) %.0f", Double(synth.spent[$0.1]) * Double(base.numer) / Double(base.denom) / 1e6) }.joined(separator: ", ")
    }
    package var load: (most: Int, dropped: Int, faults: Int, faulty: Int) { (synth.most, synth.dropped, synth.faults, synth.faulty) }
    /// How much of the time the limiter held the sound down by more than a decibel, and by how many decibels at most.
    package func limited(over seconds: Double) -> (share: Double, most: Float) { (Double(synth.limited.samples) / (seconds * Double(Synth.rate)), -20 * log10(synth.limited.deepest)) }
}
