import Metal
import QuartzCore
import StrataCore
import simd

/// What is under the microscope: one culture and its clock, shared by every display that looks at it, each through an operator
/// of its own. At the end of a world's lifetime the slide is changed for a new one.
package final class Dish {
    // A survey of the whole world every half second, read a third of a second later: long after the GPU has finished it.
    private static let every = 30, lag = 20
    // The ticks the light takes to fall before a change of slide, and to rise after it.
    private static let fade = 150

    /// Every slide's work goes through one queue: the frame that changes slides is begun on the old one and ends on the new.
    package let queue: MTLCommandQueue
    private let gpu: GPU, chosen: Slide?, aspects: [Double], lifetime: Int?, patient: Bool, overrides: [String: Float]
    package private(set) var slide: Slide, seed: UInt32, culture: Culture
    /// Ticks since this world began, and since the first one did.
    package private(set) var n = 0, age = 0
    package private(set) var eyes: [Operator] = []
    private var pictures: [Picture] = []
    package private(set) var water: Water
    private var map: MTLBuffer, blocks: SIMD2<Int>, sight: Survey?
    private var pending: MTLCommandBuffer?
    private var debt = 0.0, last: CFTimeInterval?, changed = false

    /// An eye for each of `aspects` (a display's height over its width). A world lasts `lifetime` ticks, or for ever if nil.
    /// Offline (`patient`) a survey that is late is waited for, so a seed always gives the same path; live it is skipped.
    package init?(gpu: GPU, slide: Slide?, seed: UInt32, aspects: [Double], lifetime: Int? = nil, patient: Bool = false, overrides: [String: Float] = [:]) {
        guard let queue = gpu.device.makeCommandQueue() else { return nil }
        self.queue = queue
        self.gpu = gpu
        self.lifetime = lifetime
        chosen = slide
        self.aspects = aspects
        self.patient = patient
        self.overrides = overrides
        self.seed = seed
        self.slide = slide ?? .drawn(by: seed)
        guard let aspect = aspects.first, let culture = self.slide.culture(gpu, queue, seed: seed, aspect: 1 / aspect, overrides: overrides) else { return nil }
        self.culture = culture
        water = Water(culture)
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
        guard let new = slide.culture(gpu, queue, seed: next, aspect: 1 / aspects[0], overrides: overrides) else { return }
        (seed, self.slide, culture, water) = (next, slide, new, Water(new))
        blocks = new.lab.grid / Survey.block
        map = new.lab.buffer(blocks.x * blocks.y * MemoryLayout<Survey.Block>.stride, shared: true)
        n = 0
        pending = nil
        sight = nil
        changed = true
        open()
    }

    /// 1 in full light; 0 at a change of slide.
    private var light: Float {
        let left = lifetime.map { max($0 - n, 0) } ?? .max, up = changed ? n : .max
        return Float(min(Double(min(left, up)) / Double(Dish.fade), 1))
    }

    private func survey(_ p: Pass) {
        culture.expose(p)
        culture.survey(p, blocks, into: map)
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
        if let lifetime, n >= lifetime { change() }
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
            age += 1
        }
        culture.expose(pass)
        var v = View()
        culture.dress(&v)
        v.grid = SIMD2<Float>(SIMD2<Double>(culture.lab.grid))
        v.seed = seed
        culture.drift(pass, v, n: n, ticks: ticks)
        water.ripple(pass, culture, n: n, ticks: ticks)
        pass.end()
    }

    /// The picture through eye `i`, or of a `fixed` place and span, into a whole texture, for a screen that can show `headroom` times
    /// white.
    package func draw(_ cb: MTLCommandBuffer, eye i: Int, into out: MTLTexture, headroom: Float = 1, fixed: (Point, Double)? = nil) {
        var v = View()
        culture.dress(&v)
        let g = SIMD2<Double>(culture.lab.grid), (c, across) = fixed ?? (g / 2 + Double(age) * Point(0.05, 0.02), g.x * 0.96)
        // By whole pixels, so that the trails need no resampling.
        let pixel = across / Double(out.width)
        v.center = SIMD2<Float>((c - g * (c / g).rounded(.down)) / pixel).rounded(.down) * Float(pixel)
        v.span = SIMD2(Float(across), Float(across * Double(out.height) / Double(out.width)))
        v.grid = SIMD2<Float>(g)
        v.out = SIMD2<Float>(out.size)
        v.time = Float(n) / 60
        // In points of a 1728-point screen, whatever this one's size.
        v.line = max(1.25 * Float(out.width) / 1728, 1)
        v.fade = light
        v.headroom = headroom
        v.seed = seed
        let pass = Pass(cb, culture.lab.gpu)
        while pictures.count <= i { pictures.append(Picture()) }
        pictures[i].draw(pass, culture, water, v, n: age, into: out)
        pass.end()
    }
    /// The picture eye `i` last saw, once more, for a screen that shows no more than white.
    package func develop(_ cb: MTLCommandBuffer, eye i: Int, into out: MTLTexture) {
        let pass = Pass(cb, culture.lab.gpu)
        pictures[i].develop(pass, culture.lab, water, into: out, headroom: 1)
        pass.end()
    }
}
