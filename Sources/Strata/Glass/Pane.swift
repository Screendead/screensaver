import Metal
import QuartzCore
import simd
import StrataCore

/// The sheet of glass, its lamps and the light in it, shared by every display that looks on. Light crosses the sheet in no time, so nothing of it is
/// kept from one picture to the next but how brightly the lasers have just lit the cracks.
package final class Pane {
    /// A second of it.
    package static let rate = Cracks.rate
    /// ROOM and BLOCK in Shaders/Glass/Common.metal.
    static let room = 120_000, block = 8
    /// From this far back any moment comes out as it was.
    package static let memory = rate / 2
    /// A new sheet has been breaking for this long when it is first seen.
    static let dawn = 45 * rate
    /// How long the lamps take to come up.
    private static let rise = 1.2

    // As the shaders have them: Shard, Lamp, Moment, Strip, Kind and Look.
    struct Shard {
        typealias Pair = (Float, Float)
        var a: Pair = (0, 0), b: Pair = (0, 0), young: Float = -1, full: Pair = (-1, -1), heading: Pair = (0, 0), lean: Pair = (0, 0), open: Pair = (0, 0)
        var gap: Float = 0, wedge: Float = 0, pitch: Float = 0, along: Float = 0, force: Float = 0, tree: Float = 0
    }
    enum Kind: UInt32, CaseIterable { case laser, point, soft }
    struct Lamp { var at = SIMD2<Float>(), way: Float = 0, wide: Float = 0, hue: Float = 0, band: Float = 0, power: Float = 0, spread: Float = 0, kind: UInt32 = 0, rays: UInt32 = 0, first: UInt32 = 0, hues: UInt32 = 1 }
    struct Moment {
        var out = SIMD2<Float>(), sheet = SIMD2<Float>(), fine: Float = 0, dt: Float = 0, lamps: UInt32 = 0, rays: UInt32 = 0
        var lamp = (Lamp(), Lamp(), Lamp(), Lamp(), Lamp(), Lamp(), Lamp(), Lamp(), Lamp(), Lamp(), Lamp(), Lamp())
    }
    struct Strip { var at = SIMD2<Float>(), way = SIMD2<Float>(), far: Float = 0, wide: Float = 0, widens: Float = 0, fan: Float = 0, fans: Float = 0, power: Float = 0, hue: Float = 0, pad: Float = 0 }
    struct Coarse { var which: UInt32, coarse: Float }
    struct Look { var fade: Float, headroom: Float, encoded: UInt32 }

    /// Something that comes and goes, between -1 and 1, and never twice the same way.
    struct Wave {
        private let parts: [SIMD3<Double>], all: Double
        init(_ dice: inout StrataCore.Dice, _ count: Int, _ slowest: Double, _ fastest: Double) {
            func span(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(dice.uniform()) }
            parts = (0..<count).map { _ in SIMD3(span(slowest, fastest), span(0, 2 * .pi), span(0.6, 1)) }
            all = parts.reduce(0) { $0 + $1.z }
        }
        func at(_ t: Double) -> Double { parts.reduce(0) { $0 + $1.z * sin(t * $1.x + $1.y) } / all }
    }
    /// A lamp on the border: what it is, where along the border (as a part of the way round), how far in from it (or out), and how it goes about, turns and glows.
    private struct Fitting {
        var kind: Kind, hue: Double, band = 0.0, hues = 1, wide = 0.0, spread = 0.0, rays: Int, place: Double, swing = 0.0, inset = 0.0, dip = 0.0, power: Double
        var goes: Wave, dips: Wave, turns: Wave, glows: Wave
    }

    package let queue: MTLCommandQueue, seed: UInt32
    package let lab: Lab
    package private(set) var cracks: Cracks
    /// The sheet as it was every few seconds: what a bug report needs to break it again the same way.
    private var past: [Cracks]
    private let size: SIMD2<Int>, fittings: [Fitting], rays: Int
    private let map: MTLBuffer, blocks: MTLBuffer, strips: MTLBuffer, counts: MTLBuffer, draws: MTLBuffer, tally: MTLBuffer, lit: MTLBuffer, shards: [MTLBuffer]
    /// The picture, and its point lights at half the size and soft lights at a sixth.
    private let sum: MTLTexture, washes: [MTLTexture]
    private var pictures = 0, seen: Int?, beat = Beat(), lamps: CFTimeInterval?, fade = 1.0

    /// `size`: the largest display's pixels, and `aspect` the widest's width over its height. The sheet begins cracked, or as it was `kept`.
    package init?(gpu: GPU, seed: UInt32, size: SIMD2<Int>, aspect: Double, kept: Cracks? = nil, overrides: [String: Float] = [:]) {
        guard let queue = gpu.device.makeCommandQueue(), let lab = Lab(gpu: gpu, queue: queue, seed: seed, aspect: aspect, overrides: overrides) else { return nil }
        (self.queue, self.seed, self.lab) = (queue, seed, lab)
        var c = kept ?? Cracks(seed: seed, aspect: aspect)
        while c.n < Pane.dawn { c.tick() }
        cracks = c
        past = [c]
        let size = SIMD2(Int((c.width / Cracks.height * Double(size.y)).rounded()), size.y), sheet = SIMD2(Int(c.width), Int(Cracks.height)), grid = (sheet &+ (Pane.block - 1)) / Pane.block
        self.size = size
        func words(_ bytes: Int) -> MTLBuffer { lab.buffer((bytes + 15) / 16 * 16) }
        (map, blocks) = (words(sheet.x * sheet.y * 2), words(grid.x * grid.y))
        strips = lab.buffer(Kind.allCases.count * Pane.room * MemoryLayout<Strip>.stride)
        (counts, draws) = (words(12), words(48))
        (tally, lit) = (words(Cracks.most * 24), words(Cracks.most * 32))
        // Three frames can be on their way to the screen.
        shards = (0..<4).map { _ in lab.buffer(Cracks.most * MemoryLayout<Shard>.stride, shared: true) }
        sum = lab.texture(.rgba16Float, size, drawn: true)
        washes = [2, 6].map { lab.texture(.rgba16Float, (size &+ ($0 - 1)) / $0, drawn: true) }
        for b in [counts, tally, lit] { lab.clear(b) }

        var dice = StrataCore.Dice(seed, 8), all: [Fitting] = []
        func span(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(dice.uniform()) }
        func fit(_ kind: Kind, _ hue: Double, rays: Int, place: Double, power: Double, _ more: (inout Fitting) -> Void) {
            var f = Fitting(kind: kind, hue: hue, rays: rays, place: place, power: power, goes: Wave(&dice, 2, 0.05, 0.13), dips: Wave(&dice, 2, 0.11, 0.21), turns: Wave(&dice, 3, 0.09, 0.34), glows: Wave(&dice, 2, 0.10, 0.23))
            more(&f)
            all.append(f)
        }
        // Five lasers of one colour each, two white ones for the cracks to take apart, two bare points of light and two long soft ones.
        for (i, hue) in [0.02, 0.62, 0.94, 0.36, 0.17].enumerated() {
            let swing = span(0.45, 0.75)
            fit(.laser, hue, rays: 48, place: Double(i) / 5 + span(0, 0.1), power: 9) { ($0.wide, $0.spread, $0.swing) = (1.5, 0.0008, swing) }
        }
        for i in 0..<2 {
            let swing = span(0.4, 0.6)
            fit(.laser, 0.5, rays: 256, place: Double(i) / 2 + 0.3 + span(0, 0.1), power: 14) { ($0.band, $0.hues, $0.wide, $0.spread, $0.swing) = (1, 32, 2.4, 0.001, swing) }
        }
        for (i, hue) in [0.97, 0.58].enumerated() { fit(.point, hue, rays: 2048, place: Double(i) / 2 + 0.05 + span(0, 0.2), power: 80) { ($0.inset, $0.dip) = (150, 110) } }
        for (i, hue) in [0.86, 0.10].enumerated() { fit(.soft, hue, rays: 1024, place: Double(i) / 2 + 0.2 + span(0, 0.2), power: 36) { ($0.wide, $0.spread, $0.swing, $0.inset) = (900, 2.2, 0.25, -140) } }
        fittings = all
        rays = all.reduce(0) { $0 + $1.rays }
    }

    package var n: Int { cracks.n }
    package var time: Double { cracks.time }

    /// What is due by `now`, for whichever display draws first in a frame.
    func advance(_ cb: MTLCommandBuffer, to now: CFTimeInterval) {
        lamps = lamps ?? now
        let up = min((now - lamps!) / Pane.rise, 1), due = beat.due(now, rate: Double(Pane.rate))
        fade = up * up * (3 - 2 * up)
        for _ in 0..<due { tick() }
        light(cb)
    }
    private func tick() {
        if n % (4 * Pane.rate) == 0 { past = past.suffix(4) + [cracks] }
        cracks.tick()
    }

    /// Where a lamp stands on the border, and which way is straight in: round a corner that turns with it.
    private func place(_ part: Double) -> (at: SIMD2<Double>, way: Double) {
        let w = cracks.width, h = Cracks.height, s = part.truncatingRemainder(dividingBy: 1), u = (s < 0 ? s + 1 : s) * 2 * (w + h)
        let at = u < w ? SIMD2(u, 0) : u < w + h ? SIMD2(w, u - w) : u < 2 * w + h ? SIMD2(2 * w + h - u, h) : SIMD2(0, 2 * (w + h) - u)
        var way = 0.0
        for corner in [0, w, w + h, 2 * w + h, 2 * (w + h)] {
            let x = min(max((u - corner) / 240 + 0.5, 0), 1)
            way += x * x * (3 - 2 * x) * .pi / 2
        }
        return (at, way)
    }
    private func moment(_ dt: Double) -> Moment {
        var m = Moment(), first = 0
        let t = time
        (m.out, m.sheet, m.fine, m.dt) = (SIMD2<Float>(size), SIMD2(Float(cracks.width), Float(Cracks.height)), Float(Double(size.y) / Cracks.height), Float(dt))
        (m.lamps, m.rays) = (UInt32(fittings.count), UInt32(rays))
        withUnsafeMutableBytes(of: &m.lamp) { raw in
            let lamp = raw.bindMemory(to: Lamp.self)
            for (i, f) in fittings.enumerated() {
                var (at, way) = place(f.place + 0.11 * f.goes.at(t))
                at += SIMD2(cos(way), sin(way)) * (f.inset + f.dip * f.dips.at(t))
                way += f.swing * f.turns.at(t)
                let hue = f.hues > 1 ? f.hue : min(max(f.hue + 0.06 * sin(t * 0.03 + Double(i)), 0), 1), power = f.power * max(0, 0.62 + 0.5 * f.glows.at(t))
                lamp[i] = Lamp(at: SIMD2<Float>(at), way: Float(way), wide: Float(f.wide), hue: Float(hue), band: Float(f.band), power: Float(power), spread: Float(f.spread),
                               kind: f.kind.rawValue, rays: UInt32(f.rays), first: UInt32(first), hues: UInt32(f.hues))
                first += f.rays
            }
        }
        return m
    }

    /// The picture of this moment, unless there is one.
    private func light(_ cb: MTLCommandBuffer) {
        guard seen != n else { return }
        let m = moment(Double(n - (seen ?? n)) / Double(Pane.rate)), now = shards[pictures % shards.count], t = time, p = Pass(cb, lab.gpu)
        seen = n
        pictures += 1
        let to = now.contents().bindMemory(to: Shard.self, capacity: Cracks.most)
        func since(_ then: Double) -> Float { Float(max(min(t - then, 1e4), -1)) }
        func pair(_ v: SIMD2<Float>) -> Shard.Pair { (v.x, v.y) }
        cracks.pieces.withUnsafeBufferPointer { pieces in
            for i in 0..<Cracks.most {
                let c = pieces[i]
                guard c.live else { to[i].young = -1; continue }
                to[i] = Shard(a: pair(c.a), b: pair(c.b), young: since(c.born), full: (since(c.full.x), since(c.full.y)), heading: pair(c.heading), lean: pair(c.lean), open: pair(c.open),
                              gap: c.gap, wedge: c.wedge, pitch: c.pitch, along: c.along, force: c.force, tree: Float(c.arm & 1023))
            }
        }
        for b in [map, blocks] { p.run("wipe", SIMD2(b.length / 16, 1), buffers: [b]) }
        p.run("lay", SIMD2(Cracks.most, 1), buffers: [now, map, blocks], m)
        p.run("trace", SIMD3(rays, 1, 1), by: SIMD3(64, 1, 1), buffers: [now, map, blocks, strips, counts, tally].map { ($0, 0) }, m)
        p.run("deal", SIMD2(Kind.allCases.count, 1), buffers: [counts, draws])
        p.run("settle", SIMD2(Cracks.most, 1), buffers: [now, tally, lit], m)

        func beams(_ e: MTLRenderCommandEncoder, _ kind: Kind, _ coarse: Float) {
            e.setRenderPipelineState(added("strip"))
            let k = Coarse(which: kind.rawValue, coarse: coarse)
            e.setVertexBuffer(strips, offset: 0, index: 0)
            e.setFragmentBuffer(strips, offset: 0, index: 0)
            e.set(m, at: 1)
            e.set(k, at: 2)
            e.drawPrimitives(type: .triangleStrip, indirectBuffer: draws, indirectBufferOffset: Int(kind.rawValue) * 16)
        }
        p.draw("points", into: washes[0]) { beams($0, .point, 2) }
        p.draw("softs", into: washes[1]) { beams($0, .soft, 6) }
        p.draw("sheet", into: sum) { e in
            e.setFragmentTextures(washes, range: 0..<washes.count)
            e.setRenderPipelineState(added("wash"))
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            beams(e, .laser, 1)
            e.setVertexBuffer(now, offset: 0, index: 0)
            e.setFragmentBuffer(now, offset: 0, index: 0)
            e.setFragmentBuffer(lit, offset: 0, index: 2)
            for what in ["face", "edge"] {
                e.setRenderPipelineState(added(what))
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Cracks.most)
            }
        }
        p.end()
    }
    private func added(_ what: String) -> MTLRenderPipelineState { lab.gpu.adding(what + "Vertex", what + "Fragment", into: .rgba16Float) }

    /// The picture as it stands, into a whole texture, for a screen that can show `headroom` times white.
    package func draw(_ cb: MTLCommandBuffer, into out: MTLTexture, headroom: Float = 1) {
        let p = Pass(cb, lab.gpu)
        p.run("develop", SIMD2(out.width, out.height), textures: [sum, out], Look(fade: Float(fade), headroom: headroom, encoded: out.pixelFormat == .rgba16Float ? 0 : 1))
        p.end()
    }
    /// The sheet as it was before the last few seconds, which a bug report replays.
    var origin: Cracks { past.last { $0.n <= n - Pane.memory - Pane.replayed * Pane.rate } ?? past.first ?? cracks }
    /// A clip is up to eight, and Replay sees a little before it.
    static let replayed = 10
    /// A digest of the sheet: two that agree in it are cracked the same way.
    var likeness: String {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for c in cracks.pieces where c.live { for x in [c.a.x, c.a.y, c.b.x, c.b.y, c.gap, c.force] { h = (h ^ UInt64(x.bitPattern)) &* 0x100_0000_01B3 } }
        return String(h, radix: 16)
    }
}

private extension MTLRenderCommandEncoder {
    /// For both functions.
    func set<T>(_ value: T, at i: Int) {
        withUnsafeBytes(of: value) {
            setVertexBytes($0.baseAddress!, length: $0.count, index: i)
            setFragmentBytes($0.baseAddress!, length: $0.count, index: i)
        }
    }
}

// Offline.
extension Pane {
    /// A sheet a little before `tick`, broken from the beginning.
    package static func at(_ tick: Int, gpu: GPU, seed: UInt32, size: SIMD2<Int>, kept: Cracks? = nil, overrides: [String: Float] = [:]) -> Pane? {
        let aspect = Double(size.x) / Double(size.y)
        var c = kept ?? Cracks(seed: seed, aspect: aspect)
        while c.n < tick - memory { c.tick() }
        return Pane(gpu: gpu, seed: seed, size: size, aspect: aspect, kept: c, overrides: overrides)
    }
    /// The picture at tick `end`, with one every `pace` ticks before it; the last one's GPU time in milliseconds.
    @discardableResult package func picture(at end: Int, into out: MTLTexture, headroom: Float = 1, pace: Int = 1) -> Double {
        while true {
            // The lasers' light on the cracks has settled after so long.
            while n < end - Pane.memory { tick() }
            for _ in 0..<min(pace, end - n) { tick() }
            let done = n >= end, cb = queue.makeCommandBuffer()!
            light(cb)
            if done { draw(cb, into: out, headroom: headroom) }
            cb.commit()
            // The next one writes where this still reads.
            cb.waitUntilCompleted()
            if done { return (cb.gpuEndTime - cb.gpuStartTime) * 1000 }
        }
    }
}
