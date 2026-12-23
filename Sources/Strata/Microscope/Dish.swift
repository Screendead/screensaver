import Metal
import QuartzCore
import StrataCore
import simd

/// What is under the microscope: one culture and its clock, shared by every display that looks at it, each through an operator
/// of its own. Every twenty minutes the slide is changed for a new world.
package final class Dish {
    // A survey of the whole world every half second, read a third of a second later: long after the GPU has finished it.
    private static let every = 30, lag = 20
    private static let lifetime = 20 * 60 * 60, fade = 150

    private let gpu: GPU, chosen: Slide?, aspects: [Double], patient: Bool, overrides: [String: Float]
    package private(set) var slide: Slide, seed: UInt32, culture: Culture
    package private(set) var n = 0
    package private(set) var eyes: [Operator] = []
    private var map: MTLBuffer, blocks: SIMD2<Int>, sight: Survey?
    private var pending: MTLCommandBuffer?
    private var debt = 0.0, last: CFTimeInterval?, changed = false

    /// An eye for each of `aspects` (a display's height over its width). Offline (`patient`) a survey that is late is waited
    /// for, so a seed always gives the same path; live it is skipped.
    package init?(gpu: GPU, slide: Slide?, seed: UInt32, aspects: [Double], patient: Bool = false, overrides: [String: Float] = [:]) {
        self.gpu = gpu
        chosen = slide
        self.aspects = aspects
        self.patient = patient
        self.overrides = overrides
        self.seed = seed
        self.slide = slide ?? .drawn(by: seed)
        guard let aspect = aspects.first, let culture = self.slide.culture(gpu, seed: seed, aspect: 1 / aspect, overrides: overrides) else { return nil }
        self.culture = culture
        blocks = culture.lab.grid / Survey.block
        map = culture.lab.buffer(blocks.x * blocks.y * MemoryLayout<Survey.Block>.stride, shared: true)
        open()
    }

    private func open() {
        culture.lab.now(survey)
        let sight = look(), g = SIMD2<Double>(culture.lab.grid)
        self.sight = sight
        eyes = aspects.enumerated().map { Operator(seed: seed &+ UInt32($0) &* 7919, grid: g, aspect: $1, usual: culture.usualSpan, sight: sight, at: n) }
    }

    private func change() {
        let next = seed &* 1_664_525 &+ 1_013_904_223, slide = chosen ?? .drawn(by: next)
        guard let new = slide.culture(gpu, seed: next, aspect: 1 / aspects[0], overrides: overrides) else { return }
        (seed, self.slide, culture) = (next, slide, new)
        blocks = new.lab.grid / Survey.block
        map = new.lab.buffer(blocks.x * blocks.y * MemoryLayout<Survey.Block>.stride, shared: true)
        n = 0
        pending = nil
        sight = nil
        changed = true
        open()
    }

    /// 1 in full light; falls to 0 round a change of slide.
    private var light: Float { patient ? 1 : Float(min(1, Double(min(changed ? n : .max, Dish.lifetime - n)) / Double(Dish.fade))) }

    private func survey(_ p: Pass) {
        culture.expose(p)
        p.run("survey", blocks, textures: [culture.body, culture.tone], buffers: [map])
    }
    private func look() -> Survey {
        let n = blocks.x * blocks.y
        return Survey(Array(UnsafeBufferPointer(start: map.contents().bindMemory(to: Survey.Block.self, capacity: n), count: n)), blocks.x, blocks.y, before: sight)
    }

    /// The ticks due by `now`, for whichever display draws first in a frame.
    func advance(_ cb: MTLCommandBuffer, to now: CFTimeInterval) {
        debt = min(debt + (now - (last ?? now)) * 60, 4)
        last = now
        let due = Int((debt + 0.5).rounded(.down))
        debt -= Double(due)
        advance(cb, ticks: due)
    }

    package func advance(_ cb: MTLCommandBuffer, ticks: Int) {
        if n >= Dish.lifetime, !patient { change() }
        guard ticks > 0 else { return }
        let pass = Pass(cb, culture.lab.gpu)
        for _ in 0..<ticks {
            if n % Dish.every == Dish.lag, let p = pending {
                if patient { p.waitUntilCompleted() }
                if p.status == .completed {
                    let s = look()
                    sight = s
                    for e in eyes { e.see(s) }
                }
                pending = nil
            }
            if n % Dish.every == 0 {
                survey(pass)
                pending = cb
            }
            for e in eyes { e.step(n) }
            culture.tick(pass, n)
            n += 1
        }
        culture.expose(pass)
        pass.end()
    }

    /// The picture through eye `i`, or of a `fixed` place and span, into a whole texture.
    package func draw(_ cb: MTLCommandBuffer, eye i: Int, into out: MTLTexture, fixed: (Point, Double)? = nil) {
        var v = View()
        culture.dress(&v)
        let g = SIMD2<Double>(culture.lab.grid), (c, across) = fixed ?? (eyes[i].center, eyes[i].span)
        v.center = SIMD2<Float>(c - g * (c / g).rounded(.down))
        v.span = SIMD2(Float(across), Float(across * Double(out.height) / Double(out.width)))
        v.grid = SIMD2<Float>(g)
        v.out = SIMD2<Float>(out.size)
        v.time = Float(n) / 60
        // In points of a 1728-point screen, whatever this one's size.
        v.line = max(1.25 * Float(out.width) / 1728, 1)
        v.fade = light
        v.encoded = out.pixelFormat == .rgba16Float ? 0 : 1
        v.seed = seed
        let pass = Pass(cb, culture.lab.gpu)
        pass.run("drawing", out.size, textures: [culture.body, culture.tone, out], v)
        pass.end()
    }
}
