import AppKit
import StrataCore

final class MenuController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var expiry: Timer?
    private var noteWindow: BugNoteWindow?
    private static let times: [(String, Double)] = [("Dawn", 0.965), ("Sunrise", 0.03), ("Morning", 0.12), ("Midday", 0.25),
                                                    ("Afternoon", 0.36), ("Golden Hour", 0.46), ("Sunset", 0.505), ("Dusk", 0.535),
                                                    ("Night", 0.62), ("Midnight", 0.75)]
    private static let delays: [(String, Double)] = [("15 seconds", 15), ("30 seconds", 30), ("1 minute", 60), ("2 minutes", 120),
                                                     ("5 minutes", 300), ("10 minutes", 600), ("15 minutes", 900)]

    func start() {
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        DistributedNotificationCenter.default().addObserver(forName: Prefs.changed, object: nil, queue: .main) { [weak self] _ in
            self?.refreshIcon()
        }
        refreshIcon()
    }

    private func refreshIcon() {
        let pause = Prefs.pauseUntil
        let active = Prefs.autoStart && pause == nil
        let image = NSImage(systemSymbolName: active ? "mountain.2.fill" : "mountain.2", accessibilityDescription: "Voxel Reverie")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.appearsDisabled = !active
        expiry?.invalidate()
        expiry = nil
        if let pause {
            expiry = Timer.scheduledTimer(withTimeInterval: pause.timeIntervalSinceNow + 0.5, repeats: false) { [weak self] _ in self?.refreshIcon() }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, on: Bool = false, value: Any? = nil, to m: NSMenu = menu) {
            let i = m.addItem(withTitle: title, action: action, keyEquivalent: "")
            i.target = self
            i.state = on ? .on : .off
            i.representedObject = value
        }
        func section(_ title: String) {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: title))
        }
        // A setting that is one of several, under what it is now. `whole`: the choice of none in particular, set apart.
        func pick<V: Equatable>(_ title: String, _ action: Selector, now: V?, whole: String? = nil, _ options: [(String, V)]) {
            let i = NSMenuItem(title: "\(title): \(options.first { $0.1 == now }?.0 ?? whole ?? "")", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            if let whole {
                add(whole, action, on: !options.contains { $0.1 == now }, to: sub)
                sub.addItem(.separator())
            }
            for (name, value) in options { add(name, action, on: value == now, value: value, to: sub) }
            i.submenu = sub
            menu.addItem(i)
        }
        let scene = Prefs.scene

        add("Start Now", #selector(startNow(_:)))
        section("Show")
        for s in Scene.allCases { add(s.title, #selector(setScene(_:)), on: s == scene, value: s.rawValue) }
        // Each view has settings of its own, here only while that view can come up.
        let views = scene.next(after: Prefs.lastShown)
        if views.contains(.flight) {
            section(Scene.flight.title)
            pick("Biome", #selector(setBiome(_:)), now: Prefs.biome == 0 ? nil : Biome.names[Prefs.biome - 1], whole: "All", Biome.names.map { ($0, $0) })
            pick("Time of Day", #selector(setTime(_:)), now: Prefs.timeOfDay, whole: "Day Cycle", MenuController.times)
            add("Dithering", #selector(toggleDither), on: Prefs.dither)
            add("Begin a New Flight", #selector(startNow(_:)), value: Scene.flight.rawValue)
        }
        if views.contains(.microscope) {
            section(Scene.microscope.title)
            pick("Slide", #selector(setSlide(_:)), now: Prefs.slide?.rawValue, whole: "Any", Slide.allCases.map { ($0.title, $0.rawValue) })
            add("Begin a New World", #selector(startNow(_:)), value: Scene.microscope.rawValue)
        }
        if views.contains(.battle) {
            section(Scene.battle.title)
            // An age is offered with what it fought, and a sort of fight in the ages that fought so. Only armies in the field ask how many they are, and over what country.
            let wish = Prefs.wish, ages = Era.allCases.filter { e in Action.allCases.contains { $0.ready.contains(e) && (wish.action ?? $0) == $0 } }
            let fights = Action.allCases.filter { a in a.ready.contains { (wish.era ?? $0) == $0 } }
            if ages.count > 1 || wish.era != nil { pick("Era", #selector(setEra(_:)), now: wish.era?.rawValue, whole: "Any", ages.map { ($0.title, $0.rawValue) }) }
            if fights.count > 1 || wish.action != nil { pick("Fight", #selector(setAction(_:)), now: wish.action?.rawValue, whole: "Any", fights.map { ($0.title, $0.rawValue) }) }
            if fights.contains(.battle), (wish.action ?? .battle) == .battle {
                pick("Terrain", #selector(setTerrain(_:)), now: wish.terrain?.rawValue, whole: "Any", Landform.allCases.map { ($0.title, $0.rawValue) })
                pick("Armies", #selector(setArmies(_:)), now: wish.armies, whole: "Any", [("Two", 2), ("Three", 3), ("Four", 4)])
            }
            if Optic.ready.count > 1 { pick("View", #selector(setView(_:)), now: Prefs.optic.rawValue, Optic.ready.map { ($0.title, $0.rawValue) }) }
            pick("Sound", #selector(setSound(_:)), now: Prefs.aloud.rawValue, Aloud.allCases.map { ($0.title, $0.rawValue) })
            add("Begin a New Battle", #selector(startNow(_:)), value: Scene.battle.rawValue)
        }
        if views.contains(.powder) {
            section(Scene.powder.title)
            add("Begin a New Barrage", #selector(startNow(_:)), value: Scene.powder.rawValue)
        }
        if views.contains(.glass) {
            section(Scene.glass.title)
            add("Begin a New Sheet", #selector(startNow(_:)), value: Scene.glass.rawValue)
        }
        section("Starting")
        add("Start Automatically", #selector(toggleAuto), on: Prefs.autoStart)
        pick("After", #selector(setDelay(_:)), now: Prefs.idleDelay, MenuController.delays)
        if let until = Prefs.pauseUntil {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            add("Paused until \(f.string(from: until)) — Resume", #selector(resume))
        } else {
            add("Pause for 1 Hour", #selector(pause(_:)), value: Date().addingTimeInterval(3600))
            let tomorrow = Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: 6, minute: 0), matchingPolicy: .nextTime)
            add("Pause Until Tomorrow", #selector(pause(_:)), value: tomorrow)
        }
        menu.addItem(.separator())
        add("Screenshots…", #selector(openScreenshots))
        add("Bug Reports…", #selector(openBugReports))
        if let last = Fixes.last {
            let action: Selector?
            switch last.state {
            case .fixed, .needs: action = #selector(openFile(_:))
            case .note: action = #selector(writeNote(_:))
            case .waiting, .running: action = nil
            }
            add("Last Report: \(last.words)", action, value: last.state == .fixed ? last.film : last.state == .needs ? last.account : last.folder)
            if last.state == .needs, let film = last.film { add("Its Film…", #selector(openFile(_:)), value: film) }
            if let pr = last.pr { add("Its Pull Request…", #selector(openPage(_:)), value: pr) }
        }
        menu.addItem(.separator())
        add("Quit Menu Item", #selector(quit))
    }

    @objc private func startNow(_ sender: NSMenuItem) {
        DistributedNotificationCenter.default().postNotificationName(Prefs.startNow, object: sender.representedObject as? String, userInfo: nil, deliverImmediately: true)
    }
    @objc private func toggleAuto() { Prefs.set("autoStart", !Prefs.autoStart); refreshIcon() }
    @objc private func toggleDither() { Prefs.set("dither", !Prefs.dither) }
    @objc private func resume() { Prefs.set("pauseUntil", nil); refreshIcon() }
    @objc private func pause(_ sender: NSMenuItem) { Prefs.set("pauseUntil", sender.representedObject as? Date); refreshIcon() }
    @objc private func setDelay(_ sender: NSMenuItem) { Prefs.set("idleDelay", sender.representedObject as? Double) }
    @objc private func setBiome(_ sender: NSMenuItem) { Prefs.set("biome", sender.representedObject as? String) }
    @objc private func setScene(_ sender: NSMenuItem) { Prefs.set("scene", sender.representedObject as? String) }
    @objc private func setSlide(_ sender: NSMenuItem) { Prefs.set("slide", sender.representedObject as? String) }
    @objc private func setEra(_ sender: NSMenuItem) { Prefs.set("era", sender.representedObject as? String) }
    // Terrain and armies are a pitched battle's.
    @objc private func setAction(_ sender: NSMenuItem) {
        let to = sender.representedObject as? String
        if let to, to != Action.battle.rawValue { Prefs.set("terrain", nil); Prefs.set("armies", nil) }
        Prefs.set("action", to)
    }
    @objc private func setView(_ sender: NSMenuItem) { Prefs.set("view", sender.representedObject as? String) }
    @objc private func setSound(_ sender: NSMenuItem) { Prefs.set("sound", sender.representedObject as? String) }
    @objc private func setTerrain(_ sender: NSMenuItem) { Prefs.set("terrain", sender.representedObject as? String) }
    @objc private func setArmies(_ sender: NSMenuItem) { Prefs.set("armies", sender.representedObject as? Int) }
    @objc private func setTime(_ sender: NSMenuItem) { Prefs.set("timeOfDay", sender.representedObject as? Double) }
    @objc private func openBugReports() {
        try? FileManager.default.createDirectory(at: BugReport.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(BugReport.folder)
    }
    @objc private func openFile(_ sender: NSMenuItem) {
        if let path = sender.representedObject as? String { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
    }
    @objc private func openPage(_ sender: NSMenuItem) {
        if let page = (sender.representedObject as? String).flatMap(URL.init), page.scheme == "https" { NSWorkspace.shared.open(page) }
    }
    // The window that B brings up, for a report that was left without a note.
    @objc private func writeNote(_ sender: NSMenuItem) {
        guard noteWindow == nil, let path = sender.representedObject as? String else { return }
        noteWindow = BugNoteWindow(dir: URL(fileURLWithPath: path)) { [weak self] in self?.noteWindow = nil }
        noteWindow?.show()
    }
    @objc private func openScreenshots() {
        try? FileManager.default.createDirectory(at: SaverController.shotFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(SaverController.shotFolder)
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
