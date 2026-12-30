import AppKit
import MetalKit
import StrataCore

/// One display's view of the studio it may share with others.
final class Powder: NSObject, Show {
    private let studio: Studio, pixels: SIMD2<Int>, screen: NeonScreen
    private let rate: Int
    private var battery: Bool
    var recorder: BugRecorder?
    var shotPath: String?

    init(view: MTKView, studio: Studio, screen: NSScreen, battery: Bool) {
        self.studio = studio
        self.battery = battery
        rate = min(screen.maximumFramesPerSecond, Studio.rate)
        self.screen = NeonScreen(view, screen)
        pixels = SIMD2(Int(view.drawableSize.width), Int(view.drawableSize.height))
        super.init()
        view.delegate = self
        setBattery(battery, view: view)
    }

    func setBattery(_ b: Bool, view: MTKView) {
        battery = b
        view.preferredFramesPerSecond = b ? 60 : rate
        studio.pace = b ? 2 : 1
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        guard let drawable = view.currentDrawable, let cb = studio.queue.makeCommandBuffer() else { return }
        studio.advance(cb, to: now, size: pixels)
        studio.draw(cb, into: drawable.texture, headroom: screen.headroom(view))
        recorder?.capture(into: cb, source: drawable.texture, time: now)
        if let path = shotPath {
            shotPath = nil
            // A PNG has no room above white, so the picture is developed again for one.
            let shot = Snapshot.sheet(cb.device, pixels)
            studio.draw(cb, into: shot)
            Snapshot.save(shot, after: cb, to: path)
        }
        cb.present(drawable)
        cb.commit()
    }

    func drain() { studio.queue.drain() }

    /// A moment is its seed and tick: replay.txt throws the same powder again, from as far back as any of it could still be seen, and draws it.
    func report(to dir: URL, binary: String) {
        let place = studio.place, time = Double(place.tick) / Double(Studio.rate)
        let state: [String: Any] = [
            "scene": Scene.powder.rawValue, "seed": place.seed, "tick": place.tick, "aspect": studio.aspect, "battery": battery, "headroom": Double(screen.last),
            "created": ISO8601DateFormatter().string(from: Date()),
            "clip": ["file": "clip.mp4", "width": recorder?.width ?? 0, "height": recorder?.height ?? 0], "log": BugLog.recent,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("state.json"))
        }
        let what = "--seed \(place.seed) --size \(pixels.x)x\(pixels.y)"
        let text = """
            STRATA bug report \(dir.lastPathComponent), at the powder

            clip.mp4: about the last 6 s, at half size and no brighter than white. state.json: the seed and tick, how many times white the
            screen could show, and the event log. note.txt, if present: what the user saw.

            Both lines throw the same powder again and draw the same moment. The balls and their strikes are the ones the screen showed, to
            the hundredth of a second; the clouds of them curl a little otherwise, for what stirred the air before is left out. The second
            makes a film of the last ten seconds.

            '\(binary)' --scene powder \(what) --times \(time) --screenshot '\(dir.appendingPathComponent("replay.png").path)'
            # With that build's workbench (make powder), from the repository.
            tools/vrgpu -- build/powder/powder clip build/powder/replay.mp4 \(what)\(battery ? " --fps 60" : "") --from \(max(0, time - 10)) --secs 10

            """
        try? text.write(to: dir.appendingPathComponent("replay.txt"), atomically: true, encoding: .utf8)
    }
}

extension Snapshot {
    /// --scene powder --screenshot: what is in the air at each time.
    static func powder(settings: Settings, path: String) -> Bool {
        let size = SIMD2(Int(settings.screenshotSize.width), Int(settings.screenshotSize.height)), seed = settings.seed == 0 ? 1 : settings.seed
        guard let device = MTLCreateSystemDefaultDevice(), let gpu = GPU(device: device, library: "Powder") else {
            FileHandle.standardError.write("powder failed to start\n".data(using: .utf8)!)
            return false
        }
        let out = sheet(device, size)
        var ok = true
        for t in settings.screenshotTimes.sorted() {
            guard let studio = Studio(gpu: gpu, seed: seed, aspect: Double(size.x) / Double(size.y), tick: Int((t * settings.timeScale * Double(Studio.rate)).rounded())) else { return false }
            studio.picture(at: studio.until, into: out)
            let to = settings.screenshotTimes.count == 1 ? path : path.replacingOccurrences(of: ".png", with: "_t\(Int(t)).png")
            ok = save(out, to: to, space: CGColorSpace.displayP3) && ok
            print("powder seed \(seed) t=\(t) -> \(to)")
        }
        return ok
    }
}
