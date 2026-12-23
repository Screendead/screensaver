import Metal
import QuartzCore
import StrataCore
import simd

/// What is under the microscope: one culture and its clock, shared by every display that looks at it. At the end of a world's
/// lifetime the slide is changed for a new one.
package final class Dish {
    // The ticks the light takes to fall before a change of slide, and to rise after it.
    private static let fade = 150

    /// Every slide's work goes through one queue: the frame that changes slides is begun on the old one and ends on the new.
    package let queue: MTLCommandQueue
    private let gpu: GPU, chosen: Slide?, aspect: Double, lifetime: Int?, overrides: [String: Float]
    package private(set) var slide: Slide, seed: UInt32, culture: Culture, water: Water
    /// Ticks since this world began, and since the first one did.
    package private(set) var n = 0, age = 0
    private var plates: [Plate] = []
    private var debt = 0.0, last: CFTimeInterval?, changed = false

    /// `aspect`: a display's width over its height. A world lasts `lifetime` ticks, or for ever if nil.
    package init?(gpu: GPU, slide: Slide?, seed: UInt32, aspect: Double, lifetime: Int? = nil, overrides: [String: Float] = [:]) {
        self.slide = slide ?? .drawn(by: seed)
        guard let queue = gpu.device.makeCommandQueue(), let culture = self.slide.culture(gpu, queue, seed: seed, aspect: aspect, overrides: overrides) else { return nil }
        self.queue = queue
        self.gpu = gpu
        self.lifetime = lifetime
        chosen = slide
        self.aspect = aspect
        self.overrides = overrides
        self.seed = seed
        self.culture = culture
        water = Water(culture)
    }

    private func change() {
        let next = seed &* 1_664_525 &+ 1_013_904_223, slide = chosen ?? .drawn(by: next)
        guard let new = slide.culture(gpu, queue, seed: next, aspect: aspect, overrides: overrides) else { return }
        (seed, self.slide, culture, water) = (next, slide, new, Water(new))
        n = 0
        changed = true
    }

    /// 1 in full light; 0 at a change of slide.
    private var light: Float {
        let left = lifetime.map { max($0 - n, 0) } ?? .max, up = changed ? n : .max
        return Float(min(Double(min(left, up)) / Double(Dish.fade), 1))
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
        let pass = Pass(cb, gpu)
        for i in 0..<ticks { culture.tick(pass, n + i) }
        n += ticks
        age += ticks
        culture.show(pass, n, ticks: ticks)
        water.ripple(pass, culture, n, ticks: ticks)
        pass.end()
    }

    /// Display `i`'s picture into a whole texture, for a screen that can show `headroom` times white: nearly all of the world, which
    /// slides by slowly, or a `fixed` place and span of it.
    package func draw(_ cb: MTLCommandBuffer, display i: Int, into out: MTLTexture, headroom: Float = 1, fixed: (SIMD2<Double>, Double)? = nil) {
        var v = View()
        let g = SIMD2<Double>(culture.lab.grid), (c, across) = fixed ?? (g / 2 + Double(n) * SIMD2(0.05, 0.02), g.x * 0.96)
        // By whole pixels, so that the trails need no resampling.
        let pixel = across / Double(out.width)
        v.center = SIMD2<Float>((c - g * (c / g).rounded(.down)) / pixel).rounded(.down) * Float(pixel)
        v.span = SIMD2(Float(across), Float(across * Double(out.height) / Double(out.width)))
        v.grid = SIMD2<Float>(g)
        v.out = SIMD2<Float>(out.size)
        // In points of a 1728-point screen, whatever this one's size.
        v.line = max(1.25 * Float(out.width) / 1728, 1)
        v.fade = light
        while plates.count <= i { plates.append(Plate()) }
        let pass = Pass(cb, gpu)
        plates[i].draw(pass, culture, v, age)
        plates[i].develop(pass, culture.lab, water, into: out, headroom: headroom)
        pass.end()
    }

    /// The picture display `i` last saw, once more, for a screen that shows no more than white.
    func develop(_ cb: MTLCommandBuffer, display i: Int, into out: MTLTexture) {
        let pass = Pass(cb, gpu)
        plates[i].develop(pass, culture.lab, water, into: out, headroom: 1)
        pass.end()
    }
}

// Offline.
extension Dish {
    /// Runs until `end` ticks since the first world began, a few a command buffer: one each would spend longer in the driver than on
    /// the GPU.
    package func run(to end: Int) {
        while age < end { autoreleasepool {
            let cb = queue.makeCommandBuffer()!
            advance(cb, ticks: min(8, end - age))
            cb.commit()
            if age % 64 < 8 || age >= end { cb.waitUntilCompleted() }
        } }
    }
    /// The picture at `end`. It is drawn for the second before as well, which is how long its trails take.
    package func picture(at end: Int, into out: MTLTexture, headroom: Float = 1, fixed: (SIMD2<Double>, Double)? = nil) {
        run(to: end - 60)
        repeat { autoreleasepool {
            let cb = queue.makeCommandBuffer()!
            advance(cb, ticks: min(1, end - age))
            draw(cb, display: 0, into: out, headroom: headroom, fixed: fixed)
            cb.commit()
            cb.waitUntilCompleted()
        } } while age < end
    }
}
