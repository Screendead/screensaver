import Metal
import QuartzCore
import simd
import StrataCore

/// One step of the world and the camera it is seen by: Moment in Shaders/Powder/Common.metal.
struct Moment {
    struct Blast { var at = SIMD4<Float>(), force: Float = 0 }
    var eye = SIMD4<Float>(), right = SIMD4<Float>(), up = SIMD4<Float>(), forward = SIMD4<Float>(), draught = SIMD4<Float>(), lamp = SIMD4<Float>(), behind = SIMD4<Float>()
    var out = SIMD2<Float>(), widest: Float = 0, focal: Float = 0, dt: Float = 0, span: Float = 0, fine: Float = 0, stir: Float = 0
    var tick: UInt32 = 0, turn: UInt32 = 0, blasts: UInt32 = 0
    var blast = (Blast(), Blast(), Blast(), Blast(), Blast(), Blast(), Blast(), Blast())
}

/// A ball of powder, as the shader has it: Ball in Common.metal.
struct Ball {
    var at: SIMD4<Float>, way: SIMD4<Float>, axis: SIMD4<Float>, drift: SIMD4<Float>, facing: SIMD4<Float>, aside: SIMD4<Float>, plane: SIMD4<Float>
    var jets: Float, grit: Float
    var gain: Float, spread: Float, lumps: Float, seed: UInt32, count: UInt32, slot: UInt32

    init(_ t: Throw, slot: Int) {
        func four(_ v: SIMD3<Double>, _ w: Double) -> SIMD4<Float> { SIMD4(SIMD3<Float>(v), Float(w)) }
        let rel = t.velocity - t.drift
        at = four(t.at, 0)
        way = four(t.velocity, t.radius)
        axis = four(simd_normalize(rel), simd_length(rel))
        drift = four(t.drift, t.shed)
        facing = four(-t.aside, t.reach)
        aside = four(t.aside, t.rebound)
        plane = four(t.plane, t.share)
        (jets, grit) = (Float(t.jets), Float(t.grit))
        (gain, spread, lumps) = (Float(t.gain), Float(t.spread), Float(t.seed % 1000) / 7)
        (seed, count, self.slot) = (t.seed, UInt32(t.count), UInt32(slot))
    }
}

/// Where the powder is thrown: the grains, the air and the clock, shared by every display that looks on.
package final class Studio {
    /// Ticks to a second: a picture at each, on a screen that shows as many.
    package static let rate = 120
    /// From this far back any moment comes out as it was: all that was in the air then has gone.
    package static let memory = 12 * rate
    /// The most balls whose dust can be about at once: a grain says which it is of in seven bits (Grains.metal).
    private static let slots = 128
    /// Bytes of a Grain (Grains.metal) and of an Ink (Develop.metal).
    static let grain = 16, ink = 8 * 16
    /// Ticks the light takes to rise, once a studio that was put away has caught up.
    private static let rise = 80

    private struct Cloud { var ball: Ball, hue: Hue, strike: Double, first: Int, count: Int, launched: Int }
    /// What the grains look like at one size of picture. Displays of that size share it.
    private final class Plate {
        let size: SIMD2<Int>, frame: MTLBuffer
        var drawn = -1
        init(_ lab: Lab, _ size: SIMD2<Int>) {
            self.size = size
            frame = lab.buffer((size.x * size.y + 3) / 4 * 16)
        }
    }

    /// All that it takes to go on: everything thrown follows from the seed, and is over in a few seconds.
    package struct Place: Codable { var seed: UInt32, tick: Int }

    package let queue: MTLCommandQueue, seed: UInt32, aspect: Double
    package let lab: Lab
    let air: Air
    /// Ticks since the beginning.
    package private(set) var n: Int
    let until: Int
    private var berths: Berths
    private let grains: MTLBuffer, ways: MTLBuffer, left: MTLBuffer, inks: MTLBuffer
    private var barrage: Barrage, coming: [Throw] = [], gusts: [Gust] = [], clouds: [Cloud] = [], slot = 0, plates: [Plate] = []
    /// The ticks that go in one step: 1, or 2 where half as many pictures are drawn. That is half the work.
    var pace = 1
    private var beat = Beat(), lit: Int?
    /// Balls that found no room and took an older one's: never, if the room is enough.
    package private(set) var crowded = 0
    /// Steps taken, and the ticks of the last one: a grain feels the air every second step, for both of them.
    private var turn = 0, before = 0

    /// `aspect`: the widest display's width over its height. It begins at `tick`, with all that was still in the air then once it has caught up.
    package init?(gpu: GPU, seed: UInt32, aspect: Double, tick: Int = 0, overrides: [String: Float] = [:]) {
        guard let queue = gpu.device.makeCommandQueue(), let lab = Lab(gpu: gpu, queue: queue, seed: seed, aspect: aspect, overrides: overrides) else { return nil }
        (self.queue, self.seed, self.aspect, self.lab) = (queue, seed, aspect, lab)
        air = Air(lab)
        berths = Berths(room: Int(lab.number("grains", Float(Barrage.room))))
        grains = lab.buffer(berths.room * Studio.grain)
        ways = lab.buffer(berths.room * 8)
        left = lab.buffer(Studio.slots * 4, shared: true)
        inks = lab.buffer(Studio.slots * Studio.ink, shared: true)
        barrage = Barrage(seed: seed, aspect: aspect, from: Double(max(0, tick - Studio.memory)) / Double(Studio.rate))
        until = tick
        n = max(0, tick - Studio.memory)
    }

    /// A digest of all that was thrown in the last `memory` ticks: two that agree in it saw the same balls meet.
    var likeness: String {
        let end = Double(place.tick) / Double(Studio.rate)
        var b = Barrage(seed: seed, aspect: aspect, from: max(0, end - Double(Studio.memory) / Double(Studio.rate))), all = ""
        while b.next < end { all += "\(b.burst())" }
        return GPU.digest(Data(all.utf8))
    }
    var place: Place { Place(seed: seed, tick: max(n, until)) }
    package var time: Double { Double(n) / Double(Studio.rate) }
    /// Still going over what was in the air when it was put away.
    private var catchingUp: Bool { n < until }

    /// The ticks due by `now`, for whichever display draws first in a frame. One that was put away catches up in the dark first, a few of them a frame.
    func advance(_ cb: MTLCommandBuffer, to now: CFTimeInterval, size: SIMD2<Int>) {
        if catchingUp {
            advance(cb, ticks: min(until - n, 16), size: nil)
            (beat, lit) = (Beat(), until)
            return
        }
        advance(cb, ticks: beat.due(now, rate: Double(Studio.rate / pace)) * pace, size: size)
    }
    /// By steps of two ticks, if there are so many; the last is drawn at `size` as it is taken.
    package func advance(_ cb: MTLCommandBuffer, ticks: Int, size: SIMD2<Int>?) {
        guard ticks > 0 else { return }
        let p = Pass(cb, lab.gpu)
        var left = ticks
        while left > 0 {
            let k = min(left, 2)
            left -= k
            step(p, k, left == 0 ? size.map(plate) : nil)
        }
        p.end()
    }

    private func plate(_ size: SIMD2<Int>) -> Plate {
        if let p = plates.first(where: { $0.size == size }) { return p }
        plates.append(Plate(lab, size))
        return plates.last!
    }

    /// `ticks`: how long the step is that leads up to it.
    private func moment(_ size: SIMD2<Int>, ticks: Int = 0) -> Moment {
        var m = Moment()
        let t = time, g = Gaze(at: t), h = Float(size.y)
        func four(_ v: SIMD3<Double>) -> SIMD4<Float> { SIMD4(SIMD3<Float>(v), 0) }
        (m.eye, m.right, m.up, m.forward) = (four(g.eye), four(g.right), four(g.up), four(g.forward))
        m.draught = four(SIMD3(0.10 * sin(t * 0.11 + Double(seed)), -0.05, 0.05 * cos(t * 0.09)))
        (m.out, m.widest, m.focal, m.fine) = (SIMD2(Float(size.x), h), Float(aspect), Float(Gaze.focal) * h, h / 2234)
        // The lamp goes slowly from one side to the other and back, always from above and in front, and what lights the shadows is across from it.
        let round = 0.95 * sin(t * 0.021 - 0.65)
        m.lamp = four(simd_normalize(SIMD3(sin(round), 0.95, 0.62 * cos(round))))
        m.behind = four(simd_normalize(SIMD3(-sin(round) - 0.3 * cos(round), 0.06, -0.75)))
        // The eddies' tile is a unit across, 0.42 of which is a unit of the air.
        (m.dt, m.span, m.stir) = (Float(ticks) / Float(Studio.rate), Float(ticks + before) / Float(Studio.rate), Float((t * 0.02).truncatingRemainder(dividingBy: 1)))
        (m.tick, m.turn) = (UInt32(truncatingIfNeeded: n), UInt32(truncatingIfNeeded: turn))
        gusts.removeAll { t - $0.strike > 0.2 }
        withUnsafeMutableBytes(of: &m.blast) { raw in
            let blast = raw.bindMemory(to: Moment.Blast.self)
            for p in gusts where t >= p.strike && Int(m.blasts) < blast.count {
                let s = t - p.strike
                blast[Int(m.blasts)] = .init(at: SIMD4(SIMD3<Float>(p.at + p.drift * s), Float(p.radius * (1 + s * 5))), force: Float(p.force * exp(-s * 14)))
                m.blasts += 1
            }
        }
        return m
    }

    private func step(_ p: Pass, _ ticks: Int, _ plate: Plate?) {
        n += ticks
        let t = time
        while barrage.next < t + 4.5 {
            let s = barrage.burst()
            coming += s.balls
            gusts.append(s.gust)
        }
        clear(t)
        for c in coming.filter({ $0.born <= t }).sorted(by: { $0.born < $1.born }) where c.strike > t { launch(p, c, t, Double(ticks) / Double(Studio.rate)) }
        coming.removeAll { $0.born <= t }

        let m = moment(plate?.size ?? SIMD2(1, 1), ticks: ticks)
        for b in [left, plate?.frame].compactMap({ $0 }) { p.run("wipe", SIMD3(b.length / 16, 1, 1), by: nil, buffers: [(b, 0)]) }
        for c in clouds {
            let own = [(grains, c.first * Studio.grain), (ways, c.first * 8), (air.given, 0), (left, 0)], all = SIMD3(c.count, 1, 1), t = [air.now, air.light, air.eddy, air.cast]
            if let plate { p.run("carryShown", all, by: nil, textures: t, buffers: own + [(plate.frame, 0)], m, c.ball) } else { p.run("carryUnseen", all, by: nil, textures: t, buffers: own, m, c.ball) }
        }
        plate?.drawn = n
        if turn % 2 == 0 { air.settle(p, m) } else { air.blow(p, m) }
        (turn, before) = (turn + 1, ticks)
    }

    private func clear(_ t: Double) {
        for c in clouds where t - c.strike > Barrage.lingers { berths.leave(c.first) }
        clouds.removeAll { t - $0.strike > Barrage.lingers }
        for i in clouds.indices { clouds[i].ball.at.w = Float(t - clouds[i].strike) }
    }

    private func launch(_ p: Pass, _ t: Throw, _ now: Double, _ dt: Double) {
        guard let first = berths.take(t.count) else {
            guard let oldest = clouds.indices.min(by: { clouds[$0].launched < clouds[$1].launched }) else { return }
            crowded += 1
            berths.leave(clouds.remove(at: oldest).first)
            return launch(p, t, now, dt)
        }
        var ball = Ball(t, slot: slot)
        ball.at.w = Float(now - t.strike)
        clouds.append(Cloud(ball: ball, hue: t.hue, strike: t.strike, first: first, count: t.count, launched: n))
        inks.contents().advanced(by: slot * Studio.ink).copyMemory(from: t.hue.inks.map { SIMD4($0, 0) }, byteCount: Studio.ink)
        slot = (slot + 1) % Studio.slots
        // As it was when the step began, which carries it on to now.
        ball.at.w -= Float(dt)
        p.run("pack", SIMD3(t.count, 1, 1), by: nil, buffers: [(grains, first * Studio.grain), (ways, first * 8)], ball)
    }

    /// Look in Develop.metal.
    struct Look { var fade: Float, headroom: Float, encoded: UInt32 }
    /// The picture as it stands, into a whole texture, for a screen that can show `headroom` times white.
    package func draw(_ cb: MTLCommandBuffer, into out: MTLTexture, headroom: Float = 1) {
        let p = Pass(cb, lab.gpu), plate = plate(out.size)
        if plate.drawn != n, !catchingUp {
            let m = moment(plate.size)
            p.run("wipe", SIMD3(plate.frame.length / 16, 1, 1), by: nil, buffers: [(plate.frame, 0)])
            for c in clouds { p.run("look", SIMD3(c.count, 1, 1), by: nil, buffers: [(grains, c.first * Studio.grain), (ways, c.first * 8), (plate.frame, 0)], m, c.ball) }
            plate.drawn = n
        }
        let fade = catchingUp ? 0 : lit.map { min(Float(n - $0) / Float(Studio.rise), 1) } ?? 1
        p.run("develop", SIMD3(out.width, out.height, 1), by: SIMD3(16, 16, 1), textures: [out], buffers: [(plate.frame, 0), (inks, 0)],
              Look(fade: fade, headroom: headroom, encoded: out.pixelFormat == .rgba16Float ? 0 : 1))
        p.end()
    }
}

// Offline.
extension Studio {
    /// Runs until tick `end`, `pace` ticks a step, a few steps a command buffer: one each would spend longer in the driver than on the GPU.
    package func run(to end: Int, pace: Int = 1) {
        while n < end { autoreleasepool {
            let cb = queue.makeCommandBuffer()!
            for _ in 0..<8 where n < end { advance(cb, ticks: min(pace, end - n), size: nil) }
            cb.commit()
            if n % 64 < 8 * pace || n >= end { cb.waitUntilCompleted() }
        } }
    }
    /// The picture at tick `end`; its GPU time in milliseconds.
    @discardableResult package func picture(at end: Int, into out: MTLTexture, headroom: Float = 1, pace: Int = 1) -> Double {
        run(to: end - pace, pace: pace)
        let cb = queue.makeCommandBuffer()!
        advance(cb, ticks: end - n, size: SIMD2(out.width, out.height))
        draw(cb, into: out, headroom: headroom)
        cb.commit()
        cb.waitUntilCompleted()
        return (cb.gpuEndTime - cb.gpuStartTime) * 1000
    }
    /// What is in the air: each ball with how many pixels of the last picture of this size are its own, and how many of its grains there still are, of how many.
    package func tell(_ size: SIMD2<Int>) -> [(hue: Hue, strike: Double, pixels: Int, grains: Int, thrown: Int)] {
        let frame = plate(size).frame, copy = lab.buffer(frame.length, shared: true), cb = queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        e.copy(from: frame, sourceOffset: 0, to: copy, destinationOffset: 0, size: frame.length)
        e.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        var pixels = [Int](repeating: 0, count: Studio.slots)
        for w in UnsafeBufferPointer(start: copy.contents().assumingMemoryBound(to: UInt32.self), count: size.x * size.y) where w != 0 { pixels[Int(w >> 9 & 127)] += 1 }
        let left = left.contents().assumingMemoryBound(to: UInt32.self)
        return clouds.map { ($0.hue, $0.strike, pixels[Int($0.ball.slot)], Int(left[Int($0.ball.slot)]), $0.count) }
    }
}
