import AppKit
import MetalKit
import StrataCore

/// One display's look down the microscope at a dish it may share with others.
final class Microscope: NSObject, Show {
    /// The most light a speck gives off, in whites: BRIGHTEST in Shaders/Microscope/Common.metal.
    private static let brightest: CGFloat = 4

    private let dish: Dish, index: Int, pixels: CGSize, bright: Bool
    private var battery: Bool, headroom: CGFloat = 1
    var recorder: BugRecorder?
    var shotPath: String?

    init(view: MTKView, dish: Dish, index: Int, screen: NSScreen, battery: Bool) {
        self.dish = dish
        self.index = index
        self.battery = battery
        // The drawing's numbers read as Display P3, so the neons are the screen's own primaries, and go above white where it can.
        bright = screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1
        pixels = CGSize(width: view.bounds.width * screen.backingScaleFactor, height: view.bounds.height * screen.backingScaleFactor)
        super.init()
        view.colorPixelFormat = bright ? .rgba16Float : .bgra8Unorm
        view.colorspace = CGColorSpace(name: bright ? CGColorSpace.extendedLinearDisplayP3 : CGColorSpace.displayP3)
        (view.layer as? CAMetalLayer)?.wantsExtendedDynamicRangeContent = bright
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
        // The system opens the room above white over the first second, and closes it when the screen is turned up.
        if bright { headroom = min(max(view.window?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1, 1), Microscope.brightest) }
        dish.draw(cb, display: index, into: drawable.texture, headroom: Float(headroom))
        recorder?.capture(into: cb, source: drawable.texture, time: now)
        if let path = shotPath {
            shotPath = nil
            save(cb, path: path)
        }
        cb.present(drawable)
        cb.commit()
    }

    func drain() {
        guard let cb = dish.queue.makeCommandBuffer() else { return }
        cb.commit()
        cb.waitUntilCompleted()
    }

    /// A PNG has no room above white, so the picture is developed again for one.
    private func save(_ cb: MTLCommandBuffer, path: String) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: Int(pixels.width), height: Int(pixels.height), mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .shared
        guard let shot = cb.device.makeTexture(descriptor: d) else { return }
        dish.develop(cb, display: index, into: shot)
        cb.addCompletedHandler { _ in
            DispatchQueue.global(qos: .utility).async { BugLog.note("screenshot \(Snapshot.save(shot, to: path, space: CGColorSpace.displayP3) ? "saved" : "failed"): \(path)") }
        }
    }

    /// A world is its slide, seed and tick: replay.txt grows it again and draws the same moment.
    func report(to dir: URL, binary: String) {
        let state: [String: Any] = [
            "scene": Scene.microscope.rawValue, "slide": dish.slide.rawValue, "seed": dish.seed, "tick": dish.n, "display": index, "battery": battery,
            "headroom": Double(headroom), "created": ISO8601DateFormatter().string(from: Date()),
            "clip": ["file": "clip.mp4", "width": recorder?.width ?? 0, "height": recorder?.height ?? 0], "log": BugLog.recent,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("state.json"))
        }
        let world = "--slide \(dish.slide.rawValue) --seed \(dish.seed) --size \(Int(pixels.width))x\(Int(pixels.height))", seconds = Double(dish.n) / 60
        let text = """
            STRATA bug report \(dir.lastPathComponent), at the microscope

            clip.mp4: about the last 6 s, at half size and no brighter than white. state.json: the slide, its seed and tick, how many times
            white the screen could show, and the event log. note.txt, if present: what the user saw.

            Both lines grow the same world to the same moment and draw what the screen showed, but only in the build that grew it: another
            build's shader rounds differently somewhere, and a living world magnifies that.

            '\(binary)' --scene microscope \(world) --times \(seconds) --screenshot '\(dir.appendingPathComponent("replay.png").path)'
            # With that build's workbench (make culture), from the repository.
            tools/vrgpu -- build/microscope/culture still build/microscope/replay.png \(world) --at \(seconds)

            """
        try? text.write(to: dir.appendingPathComponent("replay.txt"), atomically: true, encoding: .utf8)
    }
}

extension Snapshot {
    /// --scene microscope --screenshot: a culture grown from its seed to each time.
    static func microscope(settings: Settings, path: String) -> Bool {
        let w = Int(settings.screenshotSize.width), h = Int(settings.screenshotSize.height)
        guard let device = MTLCreateSystemDefaultDevice(), let gpu = GPU(device: device, library: "Microscope"),
              let dish = Dish(gpu: gpu, slide: settings.slide, seed: settings.seed == 0 ? 1 : settings.seed, aspect: Double(w) / Double(h)) else {
            FileHandle.standardError.write("microscope failed to start\n".data(using: .utf8)!)
            return false
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .shared
        let out = device.makeTexture(descriptor: d)!
        var ok = true
        for t in settings.screenshotTimes.sorted() {
            dish.picture(at: Int((t * settings.timeScale * 60).rounded()), into: out)
            let to = settings.screenshotTimes.count == 1 ? path : path.replacingOccurrences(of: ".png", with: "_t\(Int(t)).png")
            ok = save(out, to: to, space: CGColorSpace.displayP3) && ok
            print("microscope \(dish.slide.rawValue) seed \(dish.seed) t=\(t) -> \(to)")
        }
        return ok
    }
}
