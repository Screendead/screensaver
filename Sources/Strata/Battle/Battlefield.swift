import AppKit
import MetalKit
import StrataCore

/// One display's view of the theatre it may share with others.
final class Battlefield: NSObject, Show {
    /// The most light anything gives off, in whites: BRIGHTEST in Shaders/Common/Light.metal.
    private static let brightest: CGFloat = 4

    private let theatre: Theatre, index: Int, pixels: CGSize, bright: Bool, rate: Int
    private var battery: Bool, headroom: CGFloat = 1
    var recorder: BugRecorder?
    var shotPath: String?

    init(view: MTKView, theatre: Theatre, index: Int, screen: NSScreen, battery: Bool) {
        self.theatre = theatre
        self.index = index
        self.battery = battery
        // The drawing's numbers read as Display P3, so the neons are the screen's own primaries, and go above white where it can.
        bright = screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1
        pixels = CGSize(width: view.bounds.width * screen.backingScaleFactor, height: view.bounds.height * screen.backingScaleFactor)
        rate = screen.maximumFramesPerSecond
        super.init()
        view.colorPixelFormat = bright ? .rgba16Float : .bgra8Unorm
        view.colorspace = CGColorSpace(name: bright ? CGColorSpace.extendedLinearDisplayP3 : CGColorSpace.displayP3)
        (view.layer as? CAMetalLayer)?.wantsExtendedDynamicRangeContent = bright
        view.framebufferOnly = false
        view.autoResizeDrawable = false
        view.drawableSize = pixels
        view.delegate = self
        setBattery(battery, view: view)
    }

    func setBattery(_ b: Bool, view: MTKView) {
        battery = b
        view.preferredFramesPerSecond = b ? 30 : rate
        theatre.studious = !b
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        guard let drawable = view.currentDrawable else { return }
        theatre.advance(to: now)
        guard let cb = theatre.queue.makeCommandBuffer() else { return }
        // The system opens the room above white over the first second, and closes it when the screen is turned up.
        if bright { headroom = min(max(view.window?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1, 1), Battlefield.brightest) }
        theatre.draw(cb, display: index, into: drawable.texture, headroom: Float(headroom))
        recorder?.capture(into: cb, source: drawable.texture, time: now)
        if let path = shotPath {
            shotPath = nil
            save(cb, path: path)
        }
        cb.present(drawable)
        cb.commit()
    }

    func drain() {
        guard let cb = theatre.queue.makeCommandBuffer() else { return }
        cb.commit()
        cb.waitUntilCompleted()
    }

    /// A PNG has no room above white, so the same moment is drawn again for one.
    private func save(_ cb: MTLCommandBuffer, path: String) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: Int(pixels.width), height: Int(pixels.height), mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite, .renderTarget]
        d.storageMode = .shared
        guard let shot = cb.device.makeTexture(descriptor: d) else { return }
        theatre.draw(cb, display: index, into: shot)
        cb.addCompletedHandler { _ in
            DispatchQueue.global(qos: .utility).async { BugLog.note("screenshot \(Snapshot.save(shot, to: path, space: CGColorSpace.displayP3) ? "saved" : "failed"): \(path)") }
        }
    }

    /// A fight is its seed, its field's size, the choices it was made under and the league it was drawn from: replay.txt fights it again to the same tick.
    func report(to dir: URL, binary: String) {
        let bout = theatre.bout, fight = bout.fight, e = fight.engagement, grid = fight.lab.grid
        var league = theatre.league
        if let battle = fight as? Battle { for (i, h) in zip(bout.contenders, battle.command.houses) { league.houses[i] = h } }
        let file = dir.appendingPathComponent("league.json")
        try? JSONEncoder().encode(league).write(to: file)
        var state = fight.account
        state.merge([
            "scene": Scene.battle.rawValue, "seed": bout.seed, "tick": fight.n, "part": Double(theatre.part), "era": e.era.rawValue, "action": e.action.rawValue, "view": theatre.optic.rawValue, "story": fight.story,
            "field": [grid.x, grid.y], "display": index, "battery": battery, "headroom": Double(headroom), "created": ISO8601DateFormatter().string(from: Date()),
            "clip": ["file": "clip.mp4", "width": recorder?.width ?? 0, "height": recorder?.height ?? 0], "log": BugLog.recent,
        ]) { $1 }
        if let won = bout.won { state["won"] = ["side": won.side, "tick": won.n] }
        if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("state.json"))
        }
        // A fight taken up on another display keeps its field, so the picture is given the field's shape.
        let wide = Int(pixels.width), size = "\(wide)x\(Int((Double(wide * grid.y) / Double(grid.x)).rounded()))"
        let what = "--seed \(bout.seed) --era \(e.era.rawValue) --action \(e.action.rawValue)\(e.terrain.map { " --terrain \($0.rawValue)" } ?? "") --armies \(bout.contenders.count) --view \(theatre.optic.rawValue) --league '\(file.path)' --size \(size)"
        let seconds = (Double(fight.n - 1) + Double(theatre.part)) / Double(Battle.rate)
        let text = """
            STRATA bug report \(dir.lastPathComponent), at the battlefield

            clip.mp4: about the last 6 s, at half size and no brighter than white. state.json: the fight's seed, tick, age, kind, terrain, armies and
            houses, how many times white the screen could show, and the event log. league.json: every house with the minds that command
            under it, as they were when the battle began. note.txt, if present: what the user saw.

            Both lines fight the same fight again to the same tick and draw what the screen showed, but only in the build that fought it:
            another build's shader rounds differently somewhere, and a battle magnifies that.

            '\(binary)' --scene battle \(what) --times \(seconds) --screenshot '\(dir.appendingPathComponent("replay.png").path)'
            # With that build's workbench (make battle), from the repository.
            tools/vrgpu -- build/battle/battle still build/battle/replay.png \(what) --at \(seconds)

            """
        try? text.write(to: dir.appendingPathComponent("replay.txt"), atomically: true, encoding: .utf8)
    }
}

extension League {
    package init?(contentsOf file: URL) {
        guard let league = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(League.self, from: $0) }) else { return nil }
        self = league
    }
}

extension Snapshot {
    /// --scene battle --screenshot: battles fought from a seed to each time.
    static func battle(settings: Settings, path: String) -> Bool {
        let w = Int(settings.screenshotSize.width), h = Int(settings.screenshotSize.height)
        let league = settings.league.map { League(contentsOf: URL(fileURLWithPath: $0)) } ?? League()
        guard let league, let device = MTLCreateSystemDefaultDevice(), let gpu = GPU(device: device, library: "Battle"),
              let theatre = Theatre(gpu: gpu, seed: settings.seed == 0 ? 1 : settings.seed, aspect: Double(w) / Double(h), wish: settings.wish, league: league) else {
            FileHandle.standardError.write((league == nil ? "no league in \(settings.league ?? "")\n" : "battle failed to start\n").data(using: .utf8)!)
            return false
        }
        theatre.optic = settings.optic ?? .strategic
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite, .renderTarget]
        d.storageMode = .shared
        let out = device.makeTexture(descriptor: d)!
        var ok = true
        for t in settings.screenshotTimes.sorted() {
            theatre.picture(at: t * settings.timeScale, into: out)
            let to = settings.screenshotTimes.count == 1 ? path : path.replacingOccurrences(of: ".png", with: "_t\(Int(t)).png")
            ok = save(out, to: to, space: CGColorSpace.displayP3) && ok
            print("battle \(theatre.fight.engagement.era.rawValue) \(theatre.fight.engagement.action.rawValue) seed \(theatre.seed) tick \(theatre.fight.n) t=\(t) -> \(to)")
        }
        return ok
    }
}
