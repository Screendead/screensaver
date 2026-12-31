import AppKit
import MetalKit
import StrataCore

extension BugReport {
    /// VR_BUGTEST in any view but the flight: the saver's own display of it, in a view that no window holds, looked at by the clock for `seconds` from the
    /// first of --times on, and then the report that a B press writes, into <screenshot>_reports/.
    static func trial(settings: Settings, path: String, seconds: Double) -> Bool {
        func fail(_ s: String) -> Bool { FileHandle.standardError.write("bugtest: \(s)\n".data(using: .utf8)!); return false }
        guard let screen = NSScreen.main, let device = MTLCreateSystemDefaultDevice(), let scene = settings.scene, let gpu = GPU(device: device, library: scene.rawValue.capitalized) else { return fail("no screen, GPU or shaders") }
        let points = CGSize(width: settings.screenshotSize.width / screen.backingScaleFactor, height: settings.screenshotSize.height / screen.backingScaleFactor)
        let view = MTKView(frame: CGRect(origin: .zero, size: points), device: device), aspect = points.width / points.height
        let seed = settings.seed == 0 ? 1 : settings.seed, from = settings.screenshotTimes.min() ?? 0, battery = settings.forceBattery
        (view.isPaused, view.enableSetNeedsDisplay) = (true, false)
        var show: (any Show)?
        switch scene {
        case .microscope:
            guard let dish = Dish(gpu: gpu, slide: settings.slide, seed: seed, aspect: aspect, lifetime: Dish.life) else { break }
            dish.run(to: Int(from * 60))
            show = Microscope(view: view, dish: dish, index: 0, screen: screen, battery: battery)
        case .battle:
            let league = settings.league.map { League(contentsOf: URL(fileURLWithPath: $0)) } ?? League()
            guard let league, let theatre = Theatre(gpu: gpu, seed: seed, aspect: aspect, wish: settings.wish, league: league, curtain: true) else { break }
            theatre.optic = settings.optic ?? .strategic
            theatre.warm()
            theatre.run(to: from)
            show = Battlefield(view: view, theatre: theatre, index: 0, screen: screen, battery: battery)
        case .powder:
            guard let studio = Studio(gpu: gpu, seed: seed, aspect: aspect, tick: Int(from * Double(Studio.rate))) else { break }
            show = Powder(view: view, studio: studio, screen: screen, battery: battery)
        case .glass:
            guard let pane = Pane.at(Int(from * Double(Pane.rate)), gpu: gpu, seed: seed, size: SIMD2(Int(settings.screenshotSize.width), Int(settings.screenshotSize.height))) else { break }
            show = Glass(view: view, pane: pane, screen: screen, battery: battery)
        default: break
        }
        guard let show, let recorder = BugRecorder(gpu: gpu, width: Int(view.drawableSize.width) / 2, height: Int(view.drawableSize.height) / 2) else { return fail("\(scene.rawValue) failed to start") }
        show.recorder = recorder
        let rate = Double(view.preferredFramesPerSecond)
        for i in 0..<max(1, Int(seconds * rate)) {
            let wait = recorder.started + Double(i) / rate - CACurrentMediaTime()
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
            autoreleasepool { view.draw() }
        }
        show.drain()
        guard let dir = makeDirectory(in: URL(fileURLWithPath: URL(fileURLWithPath: path).deletingPathExtension().path + "_reports")) else { return fail("no folder for the report") }
        let began = CACurrentMediaTime()
        show.report(to: dir, binary: URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.path)
        let took = CACurrentMediaTime() - began
        var ok: Bool?
        recorder.finish(to: dir.appendingPathComponent("clip.mp4")) { r in DispatchQueue.main.async { ok = r } }
        while ok == nil { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
        print(String(format: "bugtest: %d frames, the report took %.0f ms, clip %@ -> %@", recorder.recentSights.count, took * 1000, ok == true ? "ok" : "FAILED", dir.path))
        return ok == true
    }
}
