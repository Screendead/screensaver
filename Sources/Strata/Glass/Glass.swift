import AppKit
import MetalKit
import StrataCore

/// One display's view of the pane it may share with others.
final class Glass: NSObject, Show {
    private let pane: Pane, pixels: SIMD2<Int>, screen: NeonScreen, rate: Int
    private var battery: Bool
    var recorder: BugRecorder?
    var shotPath: String?

    init(view: MTKView, pane: Pane, screen: NSScreen, battery: Bool) {
        self.pane = pane
        self.battery = battery
        self.screen = NeonScreen(view, screen)
        rate = screen.maximumFramesPerSecond
        pixels = SIMD2(Int(view.drawableSize.width), Int(view.drawableSize.height))
        super.init()
        view.delegate = self
        setBattery(battery, view: view)
    }

    func setBattery(_ b: Bool, view: MTKView) {
        battery = b
        view.preferredFramesPerSecond = min(b ? 60 : Pane.rate, rate)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        guard let drawable = view.currentDrawable, let cb = pane.queue.makeCommandBuffer() else { return }
        pane.advance(cb, to: now)
        pane.draw(cb, into: drawable.texture, headroom: screen.headroom(view))
        recorder?.capture(into: cb, source: drawable.texture, time: now)
        if let path = shotPath {
            shotPath = nil
            // A PNG has no room above white, so the picture is developed again for one.
            let shot = Snapshot.sheet(cb.device, pixels)
            pane.draw(cb, into: shot)
            Snapshot.save(shot, after: cb, to: path)
        }
        cb.present(drawable)
        cb.commit()
    }

    func drain() { pane.queue.drain() }

    /// A moment is the sheet as it was some seconds before, its seed and the tick: glass.cracks breaks on from there the same way.
    func report(to dir: URL, binary: String) {
        let state: [String: Any] = [
            "scene": Scene.glass.rawValue, "seed": pane.seed, "tick": pane.n, "battery": battery, "headroom": Double(screen.last),
            "created": ISO8601DateFormatter().string(from: Date()),
            "clip": ["file": "clip.mp4", "width": recorder?.width ?? 0, "height": recorder?.height ?? 0], "log": BugLog.recent,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("state.json"))
        }
        let sheet = dir.appendingPathComponent("glass.cracks"), time = Double(pane.n) / Double(Pane.rate)
        try? pane.origin.kept.write(to: sheet)
        let what = "--seed \(pane.seed) --size \(pixels.x)x\(pixels.y) --kept '\(sheet.path)'"
        let text = """
            STRATA bug report \(dir.lastPathComponent), at the glass

            clip.mp4: about the last 6 s, at half size and no brighter than white. state.json: the seed and tick, how many times white the
            screen could show, and the event log. glass.cracks: the sheet as it was some seconds before, which breaks on from there as it
            did. note.txt, if present: what the user saw.

            With that build's workbench (make glass), from the repository: the same moment, and the seconds that led up to it.

            tools/vrgpu -- build/glass/glass still build/glass/replay.png \(what) --at \(time)
            tools/vrgpu -- build/glass/glass clip build/glass/replay.mp4 \(what)\(battery ? " --fps 60" : "") --from \(time - Double(Pane.replayed)) --secs \(Pane.replayed)

            """
        try? text.write(to: dir.appendingPathComponent("replay.txt"), atomically: true, encoding: .utf8)
    }
}

extension Snapshot {
    /// --scene glass --screenshot: the sheet at each time from when it is first seen.
    static func glass(settings: Settings, path: String) -> Bool {
        let size = SIMD2(Int(settings.screenshotSize.width), Int(settings.screenshotSize.height)), seed = settings.seed == 0 ? 1 : settings.seed
        let ticks = settings.screenshotTimes.sorted().map { Pane.dawn + Int(($0 * settings.timeScale * Double(Pane.rate)).rounded()) }
        guard let device = MTLCreateSystemDefaultDevice(), let gpu = GPU(device: device, library: "Glass"), let first = ticks.first,
              let pane = Pane.at(first, gpu: gpu, seed: seed, size: size) else {
            FileHandle.standardError.write("glass failed to start\n".data(using: .utf8)!)
            return false
        }
        let out = sheet(device, size)
        var ok = true
        for (t, tick) in zip(settings.screenshotTimes.sorted(), ticks) {
            pane.picture(at: tick, into: out)
            let to = ticks.count == 1 ? path : path.replacingOccurrences(of: ".png", with: "_t\(Int(t)).png")
            ok = save(out, to: to, space: CGColorSpace.displayP3) && ok
            print("glass seed \(seed) t=\(t) -> \(to)")
        }
        return ok
    }
}
