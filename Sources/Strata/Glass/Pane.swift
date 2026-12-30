import Metal
import QuartzCore
import simd
import StrataCore

/// The sheet of glass, its lamps and the light in it, shared by every display that looks on.
package final class Pane {
    /// A second of it.
    package static let rate = 60
    /// LIFE and PATCH in Shaders/Glass/Common.metal.
    static let life = 420, patch = 6
    /// From this far back any moment comes out as it was: by then every photon has been sent out again.
    package static let memory = life + rate
    /// A new sheet has broken for this long before the lamps come on.
    static let dawn = 45 * rate

    // As the shaders have them: Shard, Lamp and Moment in Common.metal.
    struct Shard {
        typealias Pair = (Float, Float)
        var a: Pair = (0, 0), b: Pair = (0, 0), young: Float = -1, full: Pair = (-1, -1), gap: Float = 0, wedge: Float = 0, pitch: Float = 0, along: Float = 0, force: Float = 0
    }
    struct Lamp { var at = SIMD2<Float>(), way: Float = 0, wide: Float = 0, hue: Float = 0, band: Float = 0, share: Float = 0, power: Float = 0 }
    struct Moment {
        var out = SIMD2<Float>(), sheet = SIMD2<Float>(), fine: Float = 0, gain: Float = 0, keep: Float = 0, tick: UInt32 = 0, ticks: UInt32 = 0, lamps: UInt32 = 0
        var lamp = (Lamp(), Lamp(), Lamp(), Lamp(), Lamp(), Lamp(), Lamp(), Lamp())
        var blow = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    }
    struct Look { var headroom: Float, encoded: UInt32 }

    /// A lamp on the border: where along it, as a part of the way round; how it turns; and how often it sends out a brighter packet of light.
    private struct Fitting { var hue: Double, band: Double, wide: Double, place: Double, drift: Double, phase: Double, swing: Double, turn: Double, beat: Double, share: Double }

    package let queue: MTLCommandQueue, seed: UInt32, lab: Lab
    package private(set) var cracks: Cracks
    /// The sheet as it was every few seconds: what a bug report needs to break it again the same way.
    private var past: [Cracks]
    /// On battery: fewer photons, each as much brighter.
    var thrifty: Bool {
        didSet { if oldValue, !thrifty { woken = n } }
    }
    /// When those that rest on battery were last taken up again: they start dark, and each is sent out at its own beat.
    private var woken: Int?
    private var photons: Int { min(Int(lab.number("photons", thrifty ? Float(Pane.resting) : Float(Pane.photons))), Pane.photons) }
    private static let photons = 9_000_000, resting = 5_000_000
    /// How many of them have light in them.
    private var shining: Float {
        guard let woken, !thrifty else { return Float(photons) }
        return Float(min(photons, Pane.resting + (photons - Pane.resting) * min(n - woken, Pane.life) / Pane.life))
    }
    private let size: SIMD2<Int>, patches: SIMD2<Int>, fittings: [Fitting]
    private let flight: MTLBuffer, bright: MTLBuffer, map: MTLBuffer, ink: MTLBuffer, tally: MTLBuffer, lit: [MTLBuffer], shards: [MTLBuffer], sum: MTLTexture
    private var steps = 0, beat = Beat()

    /// `size`: the largest display's pixels, and `aspect` the widest's width over its height. The sheet begins cracked, or as it was `kept`, and
    /// dark: then the lamps come on, and the light runs in.
    package init?(gpu: GPU, seed: UInt32, size: SIMD2<Int>, aspect: Double, kept: Cracks? = nil, thrifty: Bool = false, overrides: [String: Float] = [:]) {
        guard let queue = gpu.device.makeCommandQueue(), let lab = Lab(gpu: gpu, queue: queue, seed: seed, aspect: aspect, overrides: overrides) else { return nil }
        (self.queue, self.seed, self.lab) = (queue, seed, lab)
        var c = kept ?? Cracks(seed: seed, aspect: aspect)
        while c.n < Pane.dawn { c.tick() }
        cracks = c
        past = [c]
        let size = SIMD2(Int((c.width / Cracks.height * Double(size.y)).rounded()), size.y)
        let photons = Pane.photons, patches = SIMD2((Int(c.width) + Pane.patch - 1) / Pane.patch, (Int(Cracks.height) + Pane.patch - 1) / Pane.patch)
        (self.size, self.patches, self.thrifty) = (size, patches, thrifty)
        flight = lab.buffer(photons * 16)
        bright = lab.buffer((photons * 2 + 15) / 16 * 16)
        map = lab.buffer((Int(c.width) * Int(Cracks.height) * 2 + 15) / 16 * 16)
        ink = lab.buffer((size.x * size.y * 12 + 15) / 16 * 16)
        tally = lab.buffer(patches.x * patches.y * 12)
        lit = (0..<2).map { _ in lab.buffer(patches.x * patches.y * 16) }
        // Three frames can be on their way to the screen, and one that comes late takes two steps.
        shards = (0..<8).map { _ in lab.buffer(Cracks.most * MemoryLayout<Shard>.stride, shared: true) }
        sum = lab.texture(.rgba16Float, size)
        for b in [flight, bright, map, ink, tally] + lit { lab.clear(b) }

        // Five lasers of one colour each, and three white beams for the cracks to take apart.
        var dice = StrataCore.Dice(seed, 8), all: [Fitting] = []
        func span(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(dice.uniform()) }
        for (i, hue) in [0.02, 0.60, 0.93, 0.33, 0.78].enumerated() {
            all.append(Fitting(hue: hue, band: 0.012, wide: 0.7, place: Double(i) / 5 + span(0, 0.12), drift: span(-0.003, 0.003), phase: span(0, 2 * .pi),
                               swing: span(0.25, 0.5), turn: span(0.03, 0.06), beat: span(1.3, 3.1), share: 0.115))
        }
        for i in 0..<3 {
            all.append(Fitting(hue: 0.5, band: 1, wide: 0.9 + 0.5 * Double(i), place: Double(i) / 3 + 0.12 + span(0, 0.1), drift: span(-0.0025, 0.0025), phase: span(0, 2 * .pi),
                               swing: span(0.3, 0.5), turn: span(0.02, 0.05), beat: span(2.2, 4.2), share: 0.425 / 3))
        }
        fittings = all
    }

    package var n: Int { cracks.n }
    package var time: Double { cracks.time }

    /// The ticks due by `now`, for whichever display draws first in a frame; on battery two at a time.
    func advance(_ cb: MTLCommandBuffer, to now: CFTimeInterval) {
        let pace = thrifty ? 2 : 1, due = beat.due(now, rate: Double(Pane.rate / pace)) * pace
        // The first frame has to have something to show.
        advance(cb, ticks: steps == 0 ? max(due, 1) : due)
    }
    /// Two ticks go in one step: half the work, for a screen drawn half as often.
    package func advance(_ cb: MTLCommandBuffer, ticks: Int) {
        guard ticks > 0 else { return }
        let p = Pass(cb, lab.gpu)
        var left = ticks
        while left > 0 {
            step(p, min(left, 2))
            left -= 2
        }
        p.end()
    }

    /// Where a lamp stands on the border, and which way is straight in: round a corner that turns with it.
    private func place(_ f: Fitting, _ t: Double) -> (at: SIMD2<Double>, way: Double) {
        let w = cracks.width, h = Cracks.height, s = (f.place + f.drift * t).truncatingRemainder(dividingBy: 1), u = (s < 0 ? s + 1 : s) * 2 * (w + h)
        let at = u < w ? SIMD2(u, 0) : u < w + h ? SIMD2(w, u - w) : u < 2 * w + h ? SIMD2(2 * w + h - u, h) : SIMD2(0, 2 * (w + h) - u)
        var way = 0.0
        for corner in [0, w, w + h, 2 * w + h, 2 * (w + h)] {
            let x = min(max((u - corner) / 240 + 0.5, 0), 1)
            way += x * x * (3 - 2 * x) * .pi / 2
        }
        return (at, way)
    }
    private func moment(_ ticks: Int) -> Moment {
        var m = Moment()
        let t = time, fine = Double(size.y) / Cracks.height
        (m.out, m.sheet, m.fine) = (SIMD2<Float>(size), SIMD2(Float(cracks.width), Float(Cracks.height)), Float(fine))
        // As bright whatever the photons, and however many pixels a line of light is one of.
        m.gain = lab.number("gain", 0.022) * 4e6 / shining * m.fine
        m.keep = steps == 1 ? 0 : pow(0.86, Float(ticks))
        (m.tick, m.ticks, m.lamps) = (UInt32(truncatingIfNeeded: n), UInt32(ticks), UInt32(fittings.count))
        withUnsafeMutableBytes(of: &m.blow) { raw in
            for (i, b) in cracks.blows.filter({ t - $0.z < 5 }).enumerated() { raw.bindMemory(to: SIMD4<Float>.self)[i] = SIMD4(Float(b.x), Float(b.y), Float(t - b.z), 1) }
        }
        withUnsafeMutableBytes(of: &m.lamp) { raw in
            let lamp = raw.bindMemory(to: Lamp.self)
            var share = 0.0
            for (i, f) in fittings.enumerated() {
                let (at, way) = place(f, t), beat = (t / f.beat + f.phase).truncatingRemainder(dividingBy: 1)
                share += f.share
                // The lasers' colours wander up and down the spectrum over some minutes.
                let h = (f.hue + t / 210).truncatingRemainder(dividingBy: 2), hue = f.band < 0.5 ? (h > 1 ? 2 - h : h) : f.hue
                // Sharp in front and softer behind: a packet that can be followed.
                let packet = min(beat / 0.04, 1) * min(max((0.34 - beat) / 0.1, 0), 1)
                lamp[i] = Lamp(at: SIMD2<Float>(at), way: Float((way + f.swing * sin(t * f.turn + f.phase)).truncatingRemainder(dividingBy: 2 * .pi)), wide: Float(f.wide), hue: Float(hue), band: Float(f.band),
                               share: Float(share), power: Float((0.4 + 1.3 * packet) * (f.band < 0.5 ? 1 : 0.62)))
            }
        }
        return m
    }

    private func step(_ p: Pass, _ ticks: Int) {
        for _ in 0..<ticks {
            if n % 240 == 0 { past = past.suffix(4) + [cracks] }
            cracks.tick()
        }
        steps += 1
        let now = shards[steps % shards.count], t = time, m = moment(ticks)
        let to = now.contents().bindMemory(to: Shard.self, capacity: Cracks.most)
        func since(_ then: Double) -> Float { Float(max(min(t - then, 1e4), -1)) }
        cracks.pieces.withUnsafeBufferPointer { pieces in
            for i in 0..<Cracks.most {
                let c = pieces[i]
                guard c.live else { to[i].young = -1; continue }
                to[i] = Shard(a: (c.a.x, c.a.y), b: (c.b.x, c.b.y), young: since(c.born), full: (since(c.full.x), since(c.full.y)),
                              gap: c.gap, wedge: c.wedge, pitch: c.pitch, along: c.along, force: c.force)
            }
        }
        p.run("wipe", SIMD2(map.length / 16, 1), buffers: [map])
        if let woken, n - woken <= ticks { p.run("wipe", SIMD3((bright.length - Pane.resting * 2) / 16, 1, 1), by: nil, buffers: [(bright, Pane.resting * 2)]) }
        p.run("lay", SIMD2(Cracks.most, 1), buffers: [now, map], m)
        p.run("fly", SIMD2(photons, 1), buffers: [flight, bright, now, map, ink, tally], m)
        p.run("settle", patches, buffers: [tally, lit[steps % 2], lit[1 - steps % 2]], m, 4e6 / shining)
        p.run("glow", SIMD2(Cracks.most, 1), buffers: [now, lit[1 - steps % 2], ink], m)
        p.run("gather", size, textures: [sum], buffers: [ink], m)
    }

    /// The picture as it stands, into a whole texture, for a screen that can show `headroom` times white.
    package func draw(_ cb: MTLCommandBuffer, into out: MTLTexture, headroom: Float = 1) {
        let p = Pass(cb, lab.gpu)
        p.run("develop", SIMD2(out.width, out.height), textures: [sum, out], Look(headroom: headroom, encoded: out.pixelFormat == .rgba16Float ? 0 : 1))
        p.end()
    }
    /// The sheet as it was before the last few seconds a bug report replays, and before all the light that is in them.
    var origin: Cracks { past.last { $0.n <= n - Pane.memory - Pane.replayed * Pane.rate } ?? past.first ?? cracks }
    static let replayed = 6
}

// Offline.
extension Pane {
    /// A sheet as it is at `tick`, with the light in it: it is broken from the beginning, and lit for as long as any of that light lasts.
    package static func at(_ tick: Int, gpu: GPU, seed: UInt32, size: SIMD2<Int>, kept: Cracks? = nil, overrides: [String: Float] = [:]) -> Pane? {
        let aspect = Double(size.x) / Double(size.y)
        var c = kept ?? Cracks(seed: seed, aspect: aspect)
        while c.n < tick - memory { c.tick() }
        guard let pane = Pane(gpu: gpu, seed: seed, size: size, aspect: aspect, kept: c, overrides: overrides) else { return nil }
        return pane
    }
    /// Runs until tick `end`, `pace` ticks a step, a few steps a command buffer: one each would spend longer in the driver than on the GPU.
    package func run(to end: Int, pace: Int = 1) {
        while n < end { autoreleasepool {
            let cb = queue.makeCommandBuffer()!
            for _ in 0..<3 where n < end { advance(cb, ticks: min(pace, end - n)) }
            cb.commit()
            // The next steps write where these still read.
            cb.waitUntilCompleted()
        } }
    }
    /// The picture at tick `end`; its GPU time in milliseconds.
    @discardableResult package func picture(at end: Int, into out: MTLTexture, headroom: Float = 1, pace: Int = 1) -> Double {
        run(to: end - pace, pace: pace)
        let cb = queue.makeCommandBuffer()!
        advance(cb, ticks: end - n)
        draw(cb, into: out, headroom: headroom)
        cb.commit()
        cb.waitUntilCompleted()
        return (cb.gpuEndTime - cb.gpuStartTime) * 1000
    }
}
