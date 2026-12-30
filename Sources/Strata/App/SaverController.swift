import AppKit
import MetalKit
import StrataCore

final class SaverController {
    private var windows: [SaverWindow] = []
    private var shows: [(any Show, MTKView)] = []

    func prefsChanged() {
        let phase = Prefs.timeOfDay
        for (s, _) in shows { (s as? Renderer)?.pinnedPhase = phase }
        // Another view, or another choice within it, is another world: fade out and come up in it.
        if isShowing, !dismissing, let shown, !choices.contains(shown) {
            restartAfterDismiss = true
            dismiss()
        }
    }
    /// One of the views with its own settings, and none of the others'.
    private enum Choice: Equatable {
        case flight(biome: Int), microscope(Slide?), battle(Wish), powder, glass
        var scene: Scene {
            switch self {
            case .flight: return .flight
            case .microscope: return .microscope
            case .battle: return .battle
            case .powder: return .powder
            case .glass: return .glass
            }
        }
    }
    /// What the menu and the flags let come up, the next first: one of the views, or all by turns.
    private var choices: [Choice] {
        (settings.scene ?? Prefs.scene).next(after: Prefs.lastShown).map {
            switch $0 {
            case .microscope: return .microscope(settings.slide ?? Prefs.slide)
            case .battle: return .battle(settings.wish == Wish() ? Prefs.wish : settings.wish)
            case .powder: return .powder
            case .glass: return .glass
            default: return .flight(biome: settings.biome ?? Prefs.biome)
            }
        }
    }
    private var shown: Choice?, dish: Dish?, theatre: Theatre?, orchestra: Orchestra?, studio: Studio?, pane: Pane?
    private var restartAfterDismiss = false
    private var watchTimer: Timer?
    private var shownAt: TimeInterval = 0 // monotonic
    private var previousApp: NSRunningApplication?
    private var dismissing = false
    private var battery = false
    // Bug reports: the first screen's recorder while showing, and the report a B press is finishing.
    private var recorder: BugRecorder?
    private var pendingReport: URL?
    private var noteWindow: BugNoteWindow?
    private var awaitingReport = false
    let settings: Settings
    var onDismiss: (() -> Void)?

    var isShowing: Bool { !windows.isEmpty }
    private(set) var screenFrames: [CGRect] = []

    init(settings: Settings) { self.settings = settings }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // A manual start follows a click or key press that is still within the idle clock's reach, so input counts only once
    // the grace has passed.
    private var inputGrace: TimeInterval = 0

    private func inputReceived() {
        if SaverController.now - shownAt >= inputGrace { dismiss() }
    }

    /// The next view, from where it was when it last went; or the view `anew` names, from the beginning.
    func show(manual: Bool = false, anew: Scene? = nil) {
        let screens = NSScreen.screens
        guard !isShowing, !awaitingReport, !screens.isEmpty else { return }
        dismissing = false
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
        battery = settings.forceBattery || SystemState.onBattery()
        let choices = choices, choice = choices.first { $0.scene == anew } ?? choices[0], aspect = screens[0].frame.width / screens[0].frame.height
        shown = choice
        // A seed on the command line is a world to look at, not one to go on with.
        let goesOn = settings.seed == 0 && anew == nil
        let base = settings.seed != 0 ? settings.seed : UInt32.random(in: 1...Biome.maxSeed)
        let gpu: GPU?, sessionSeed: UInt32
        var voyage: Voyage?
        switch choice {
        case .flight(let biome):
            gpu = MTLCreateSystemDefaultDevice().flatMap { GPU(device: $0) }
            voyage = goesOn ? Resume.voyage(biome: biome)?.onward() : nil
            sessionSeed = voyage?.seed ?? Biome.seed(base, biome: biome)
        case .microscope(let slide):
            gpu = MTLCreateSystemDefaultDevice().flatMap { GPU(device: $0, library: "Microscope") }
            // One world for every display.
            dish = gpu.flatMap { Dish(gpu: $0, slide: slide, seed: base, aspect: aspect,
                                      lifetime: 20 * 60 * 60, kept: goesOn ? Resume.world(slide) : nil) }
            sessionSeed = dish?.seed ?? base
        case .battle(let wish):
            gpu = MTLCreateSystemDefaultDevice().flatMap { GPU(device: $0, library: "Battle") }
            // One war for every display.
            theatre = gpu.flatMap { Theatre(gpu: $0, seed: base, aspect: aspect, wish: wish,
                                            league: settings.league.flatMap { League(contentsOf: URL(fileURLWithPath: $0)) } ?? Resume.league, truce: goesOn ? Resume.truce : nil, curtain: true) }
            theatre?.optic = settings.optic ?? Prefs.optic
            theatre?.warm()
            if theatre != nil, (settings.aloud ?? Prefs.aloud).allows(byHand: manual || settings.preview) {
                orchestra = Orchestra()
                orchestra?.thrifty = battery
                theatre?.ears = orchestra
                orchestra?.start()
            }
            if settings.seed == 0, settings.league == nil { theatre?.settled = { Resume.keep($0) } }
            sessionSeed = theatre?.seed ?? base
        case .powder:
            gpu = MTLCreateSystemDefaultDevice().flatMap { GPU(device: $0, library: "Powder") }
            // One studio for every display, and nothing let go within sight of the widest.
            let place = goesOn ? Resume.powder : nil, widest = screens.map { $0.frame.width / $0.frame.height }.max() ?? aspect
            studio = gpu.flatMap { Studio(gpu: $0, seed: place?.seed ?? base, aspect: widest, tick: place?.tick ?? 0) }
            sessionSeed = studio?.seed ?? base
        case .glass:
            gpu = MTLCreateSystemDefaultDevice().flatMap { GPU(device: $0, library: "Glass") }
            // One sheet for every display, as wide as the widest and with a pixel for each of the tallest's.
            let widest = screens.map { $0.frame.width / $0.frame.height }.max() ?? aspect, tallest = screens.map { $0.frame.height * $0.backingScaleFactor }.max() ?? 1117
            pane = gpu.flatMap { Pane(gpu: $0, seed: base, size: SIMD2(Int(tallest * widest), Int(tallest)), aspect: widest, kept: goesOn ? Resume.glass.flatMap { abs($0.width - (Cracks.height * widest).rounded()) < 1 ? $0 : nil } : nil,
                                         thrifty: battery) }
            sessionSeed = base
        }
        if (settings.scene ?? Prefs.scene) == .turns { Prefs.set("lastShown", choice.scene.rawValue) }

        screenFrames = screens.map(\.frame)
        for (index, screen) in screens.enumerated() {
            let window = SaverWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.backgroundColor = .black
            window.isOpaque = true
            window.hasShadow = false
            window.alphaValue = 0
            window.isReleasedWhenClosed = false
            window.setFrame(screen.frame, display: false)
            window.onInput = { [weak self] in self?.inputReceived() }
            window.onBugKey = { [weak self] in self?.reportBug() }
            window.onShotKey = { [weak self] in self?.screenshot() }
            window.onViewKey = { [weak self] in self?.changeView() ?? false }

            // A screen whose renderer can't start still gets covered, in black.
            if let gpu {
                let view = MTKView(frame: CGRect(origin: .zero, size: screen.frame.size), device: gpu.device)
                var show: (any Show)?, pixels = CGSize.zero
                if let dish {
                    show = Microscope(view: view, dish: dish, index: index, screen: screen, battery: battery)
                    pixels = view.drawableSize
                } else if let theatre {
                    show = Battlefield(view: view, theatre: theatre, index: index, screen: screen, battery: battery)
                    pixels = view.drawableSize
                } else if let studio {
                    show = Powder(view: view, studio: studio, screen: screen, battery: battery)
                    pixels = view.drawableSize
                } else if let pane {
                    show = Glass(view: view, pane: pane, screen: screen, battery: battery)
                    pixels = view.drawableSize
                } else if choice.scene == .flight, let renderer = Renderer(view: view, gpu: gpu, screen: screen, seed: sessionSeed, screenIndex: index,
                                                               battery: battery, dither: !settings.noDither && Prefs.dither, voyage: voyage) {
                    renderer.timeScale = settings.timeScale
                    renderer.pinnedPhase = settings.phase ?? Prefs.timeOfDay
                    show = renderer
                    pixels = renderer.screenPixels
                }
                if let show {
                    window.contentView = view
                    shows.append((show, view))
                    let ds = view.drawableSize
                    // The recorder and the S key read the first screen's drawable.
                    if index == 0 { view.framebufferOnly = false }
                    // The flight draws on its dither grid; the others draw every pixel, and half of them each way tell a report enough.
                    let shrink = choice.scene == .flight ? 1 : 2
                    if index == 0, let rec = BugRecorder(gpu: gpu, width: Int(ds.width) / shrink, height: Int(ds.height) / shrink, info: [
                        "seed": sessionSeed, "screenIndex": index, "screenCount": screens.count, "screenName": screen.localizedName,
                        "screenPoints": [Int(screen.frame.width), Int(screen.frame.height)], "backingScale": screen.backingScaleFactor,
                        "screenPixels": [Int(pixels.width), Int(pixels.height)],
                        "drawable": [Int(ds.width), Int(ds.height)], "edr": view.colorPixelFormat == .rgba16Float,
                        "dither": !settings.noDither && Prefs.dither, "manualStart": manual,
                    ]) {
                        show.recorder = rec
                        recorder = rec
                    }
                }
            }
            windows.append(window)
            window.orderFrontRegardless()
        }

        NSApp.activate(ignoringOtherApps: true)
        windows.first?.makeKey()
        SystemState.allowCursorHidingInBackground()
        NSCursor.hide()
        NSApp.presentationOptions = [.hideDock, .hideMenuBar]

        BugLog.note("show: seed \(sessionSeed), screens \(screens.count), scene \(choice.scene.rawValue)\(dish.map { " \($0.slide.rawValue)" } ?? theatre.map { " \($0.fight.engagement.era.rawValue) \($0.fight.engagement.action.rawValue)" } ?? ""), \(voyage.map { "on from \(Int($0.time)) s" } ?? (dish?.n ?? theatre?.fight.n ?? studio?.n ?? pane?.n).map { "at tick \($0)" } ?? "new"), renderers \(shows.count), battery \(battery), manual \(manual), active \(NSApp.isActive)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { dlog("show+1s: active=\(NSApp.isActive) keyWindow=\(NSApp.keyWindow != nil)") }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 2.0
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for w in windows { w.animator().alphaValue = 1 }
        }

        shownAt = SaverController.now
        inputGrace = manual ? 1.5 : 0
        inputFloor = shownAt + inputGrace
        var lastPowerCheck = shownAt
        watchTimer?.invalidate()
        watchTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let age = SaverController.now - self.shownAt
            // Any physical input after the moment we appeared, including during the fade-in.
            let idle = SystemState.idleSeconds()
            let shotHeld = CGEventSource.keyState(.hidSystemState, key: SaverController.shotKey), viewHeld = self.hasViews && CGEventSource.keyState(.hidSystemState, key: SaverController.viewKey)
            if idle < SaverController.now - self.inputFloor - 0.15 {
                // The key event itself may not arrive (macOS can refuse to activate the agent), so B, S and V are read from the HID state.
                if CGEventSource.keyState(.hidSystemState, key: BugReport.key) { self.reportBug(); return }
                if shotHeld { self.screenshot(); return }
                if viewHeld { _ = self.changeView(); return }
                // While there is something to hear, the keys for the volume are not meant for the saver.
                if self.orchestra != nil, SystemState.lastWasMediaKey(idle: idle) { self.inputFloor = SaverController.now; return }
                BugLog.note(String(format: "input detected: idle %.2f s, shown %.1f s", idle, age))
                self.dismiss()
                return
            }
            // While S or V is held its autorepeat and release are not input.
            if shotHeld || viewHeld { self.inputFloor = SaverController.now }
            if self.settings.previewDuration > 0 && age > self.settings.previewDuration { self.dismiss(); return }
            if SaverController.now - lastPowerCheck > 5 {
                lastPowerCheck = SaverController.now
                let b = self.settings.forceBattery || SystemState.onBattery()
                if b != self.battery {
                    BugLog.note("power: battery \(b)")
                    self.battery = b
                    for (s, v) in self.shows { s.setBattery(b, view: v) }
                    self.orchestra?.thrifty = b
                }
            }
        }
        watchTimer?.tolerance = 0.005
        RunLoop.main.add(watchTimer!, forMode: .common)
    }

    static let shotKey: CGKeyCode = 1 // kVK_ANSI_S
    static let viewKey: CGKeyCode = 9 // kVK_ANSI_V
    static var shotFolder: URL {
        FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("STRATA", isDirectory: true)
    }
    // Input older than this is not a reason to dismiss.
    private var inputFloor: TimeInterval = 0
    private var lastShot: TimeInterval = -1, lastView: TimeInterval = -1

    // S: saves the first screen's next frame and keeps the saver showing.
    private func screenshot() {
        let now = SaverController.now
        inputFloor = now
        guard isShowing, !dismissing, now - lastShot > 0.5, let show = shows.first?.0 else { return }
        lastShot = now
        let dir = SaverController.shotFolder
        guard (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else { return }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        show.shotPath = dir.appendingPathComponent("STRATA \(f.string(from: Date())).png").path
    }

    /// Whether there is another way to see what is showing.
    private var hasViews: Bool { theatre != nil && Optic.ready.count > 1 }
    // V: the same fight through the next optic, which it is seen through from then on.
    private func changeView() -> Bool {
        guard hasViews, isShowing, !dismissing, let theatre else { return false }
        let now = SaverController.now
        inputFloor = now
        guard now - lastView > 0.25 else { return true }
        lastView = now
        theatre.optic = theatre.optic.next
        if settings.optic == nil { Prefs.set("view", theatre.optic.rawValue) }
        return true
    }

    // B: writes the report's state now, finishes the clip in the background, and asks for a note once the saver is gone.
    private func reportBug() {
        guard isShowing, !dismissing else { return }
        guard let rec = recorder, let show = shows.first?.0, let dir = BugReport.makeDirectory() else { dismiss(); return }
        BugLog.note("bug report: B pressed, \(dir.lastPathComponent)")
        show.report(to: dir, binary: Bundle.main.executablePath ?? CommandLine.arguments[0])
        recorder = nil
        pendingReport = dir
        awaitingReport = true
        reportWait.enter()
        rec.finish(to: dir.appendingPathComponent("clip.mp4")) { [weak self] ok in
            DispatchQueue.main.async {
                BugLog.note("bug report: clip \(ok ? "written" : "failed")")
                self?.reportWait.leave()
            }
        }
        dismiss()
    }

    private let reportWait = DispatchGroup()
    private var reportSerial = 0

    private func askForNote(_ dir: URL) {
        reportWait.enter()
        let note = BugNoteWindow(dir: dir) { [weak self] in
            self?.noteWindow = nil
            self?.reportWait.leave()
        }
        noteWindow = note
        note.show()
        reportSerial += 1
        let serial = reportSerial
        let end = { [weak self] in
            guard let self, self.awaitingReport, self.reportSerial == serial else { return }
            self.awaitingReport = false
            if NSApp.isActive {
                if let prev = self.previousApp, !prev.isTerminated { prev.activate() } else { NSApp.hide(nil) }
            }
            self.onDismiss?()
        }
        reportWait.notify(queue: .main, execute: end)
        // The note window gives up after 5 minutes; this covers a clip export that never returns.
        DispatchQueue.main.asyncAfter(deadline: .now() + 310, execute: end)
    }

    /// Puts what was showing away, to go on from when it next comes up.
    private func keep() {
        guard settings.seed == 0 else { return }
        if let world = dish?.keep() { Resume.keep(world) }
        if let truce = theatre?.keep() { Resume.keep(truce) }
        if let studio { Resume.keep(studio.place) }
        if let pane { Resume.keep(pane.cracks) }
        Resume.settle()
        let flights = shows.compactMap { $0.0 as? Renderer }
        guard case .flight(let biome) = shown, let r = flights.first else { return }
        // A display that is away keeps its place in the same world.
        let away = Resume.voyage(biome: biome).flatMap { $0.seed == r.world.seed ? $0.places.dropFirst(flights.count) : nil } ?? []
        Resume.keep(r.voyage(flights.dropFirst().map(\.camera.place) + away), biome: biome)
    }

    func dismiss(animated: Bool = true) {
        guard isShowing, !dismissing else { return }
        dismissing = true
        orchestra?.stop()
        watchTimer?.invalidate()
        watchTimer = nil
        let closing = windows
        for w in closing { w.ignoresMouseEvents = true }
        // Hand focus back immediately so typing during the fade lands where the user expects, but only
        // if we still hold it (the user may already have switched apps).
        if NSApp.isActive && pendingReport == nil {
            if let prev = previousApp, !prev.isTerminated { prev.activate() } else { NSApp.hide(nil) }
        }
        NSCursor.unhide()
        let finish = { [weak self] in
            guard let self else { return }
            for (_, v) in self.shows { v.isPaused = true; v.delegate = nil }
            for w in closing { w.orderOut(nil); w.contentView = nil; w.close() }
            for (s, _) in self.shows { s.drain() }
            NSApp.presentationOptions = []
            self.keep()
            self.windows.removeAll()
            self.shows.removeAll()
            (self.dish, self.theatre, self.orchestra, self.studio, self.pane) = (nil, nil, nil, nil, nil)
            self.dismissing = false
            self.recorder?.discard()
            self.recorder = nil
            let restart = self.restartAfterDismiss && self.pendingReport == nil
            self.restartAfterDismiss = false
            if restart {
                self.show(manual: true)
            } else if let dir = self.pendingReport {
                self.pendingReport = nil
                self.askForNote(dir)
            } else {
                self.onDismiss?()
            }
        }
        guard animated else { finish(); return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            for w in closing { w.animator().alphaValue = 0 }
        }, completionHandler: finish)
    }
}
