import AppKit
import MetalKit
import StrataCore

/// One display's look down the microscope at a dish it may share with others.
final class Microscope: NSObject, Show {
    private let dish: Dish, eye: Int, pixels: CGSize
    private var battery: Bool
    var recorder: BugRecorder?
    var shotPath: String?

    init(view: MTKView, dish: Dish, eye: Int, screen: NSScreen, battery: Bool) {
        self.dish = dish
        self.eye = eye
        self.battery = battery
        pixels = CGSize(width: view.bounds.width * screen.backingScaleFactor, height: view.bounds.height * screen.backingScaleFactor)
        super.init()
        view.colorPixelFormat = .bgra8Unorm
        // The drawing's numbers read as Display P3, so the neons are the screen's own primaries.
        view.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        view.framebufferOnly = false
        view.autoResizeDrawable = false
        view.drawableSize = pixels
        view.preferredFramesPerSecond = battery ? 30 : 60
        view.delegate = self
    }

    func setBattery(_ b: Bool, view: MTKView) {
        battery = b
        view.preferredFramesPerSecond = b ? 30 : 60
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        guard let drawable = view.currentDrawable, let cb = dish.queue.makeCommandBuffer() else { return }
        dish.advance(cb, to: now)
        dish.draw(cb, eye: eye, into: drawable.texture)
        recorder?.capture(into: cb, source: drawable.texture, time: now)
        if let path = shotPath {
            shotPath = nil
            save(drawable.texture, into: cb, path: path)
        }
        cb.present(drawable)
        cb.commit()
    }

    func drain() {
        guard let cb = dish.queue.makeCommandBuffer() else { return }
        cb.commit()
        cb.waitUntilCompleted()
    }

    private func save(_ source: MTLTexture, into cb: MTLCommandBuffer, path: String) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: source.pixelFormat, width: source.width, height: source.height, mipmapped: false)
        d.storageMode = .shared
        guard let copy = cb.device.makeTexture(descriptor: d), let blit = cb.makeBlitCommandEncoder() else { return }
        blit.copy(from: source, to: copy)
        blit.endEncoding()
        cb.addCompletedHandler { _ in
            DispatchQueue.global(qos: .utility).async { BugLog.note("screenshot \(Snapshot.save(copy, to: path, space: CGColorSpace.displayP3) ? "saved" : "failed"): \(path)") }
        }
    }

    /// A world is its slide, seed and tick: replay.txt grows it again and draws the same moment.
    func report(to dir: URL, binary: String) {
        let o = dish.eyes[eye], g = dish.culture.lab.grid
        let state: [String: Any] = [
            "scene": Scene.microscope.rawValue, "slide": dish.slide.rawValue, "seed": dish.seed, "tick": dish.n, "eye": eye, "battery": battery,
            "center": [o.center.x, o.center.y], "span": o.span, "grid": [g.x, g.y], "created": ISO8601DateFormatter().string(from: Date()),
            "clip": ["file": "clip.mp4", "width": recorder?.width ?? 0, "height": recorder?.height ?? 0], "log": BugLog.recent,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("state.json"))
        }
        let world = "--slide \(dish.slide.rawValue) --seed \(dish.seed) --size \(Int(pixels.width))x\(Int(pixels.height))", seconds = Double(dish.n) / 60
        let text = """
            STRATA bug report \(dir.lastPathComponent), at the microscope

            clip.mp4: about the last 6 s, at half size. state.json: the slide, its seed and tick, where the view was, and the event log.
            note.txt, if present: what the user saw.

            Both lines grow the same world to the same moment, but only in the build that grew it: another build's shader rounds
            differently somewhere, and a living world magnifies that.

            # As the operator would see it, whose path is worked out again: on screen a survey that came late was skipped.
            '\(binary)' --scene microscope \(world) --times \(seconds) --screenshot '\(dir.appendingPathComponent("replay.png").path)'
            # The view as it was, with that build's workbench (make culture), from the repository.
            tools/vrgpu -- build/microscope/culture still build/microscope/replay.png \(world) --at \(seconds) --span \(o.span) --center \(o.center.x),\(o.center.y)

            """
        try? text.write(to: dir.appendingPathComponent("replay.txt"), atomically: true, encoding: .utf8)
    }
}

extension Snapshot {
    /// --scene microscope --screenshot: a culture grown from its seed to each time, seen through its operator.
    static func microscope(settings: Settings, path: String) -> Bool {
        let w = Int(settings.screenshotSize.width), h = Int(settings.screenshotSize.height)
        guard let device = MTLCreateSystemDefaultDevice(), let gpu = GPU(device: device, library: "Microscope"),
              let dish = Dish(gpu: gpu, slide: settings.slide, seed: settings.seed == 0 ? 1 : settings.seed, aspects: [Double(h) / Double(w)], patient: true) else {
            FileHandle.standardError.write("microscope failed to start\n".data(using: .utf8)!)
            return false
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite, .renderTarget]
        d.storageMode = .shared
        let out = device.makeTexture(descriptor: d)!
        var ok = true
        for t in settings.screenshotTimes.sorted() {
            dish.run(to: Int((t * settings.timeScale * 60).rounded()))
            let cb = dish.queue.makeCommandBuffer()!
            dish.draw(cb, eye: 0, into: out)
            cb.commit()
            cb.waitUntilCompleted()
            let to = settings.screenshotTimes.count == 1 ? path : path.replacingOccurrences(of: ".png", with: "_t\(Int(t)).png")
            ok = save(out, to: to) && ok
            print("microscope \(dish.slide.rawValue) seed \(dish.seed) t=\(t) -> \(to)")
        }
        return ok
    }
}

extension Dish {
    /// Runs offline until `end` ticks since the first world began, a few a command buffer: one each would spend longer in the
    /// driver than on the GPU.
    package func run(to end: Int) {
        while age < end { autoreleasepool {
            let cb = culture.lab.queue.makeCommandBuffer()!
            advance(cb, ticks: min(8, end - age))
            cb.commit()
            if age % 64 < 8 || age >= end { cb.waitUntilCompleted() }
        } }
    }
}
