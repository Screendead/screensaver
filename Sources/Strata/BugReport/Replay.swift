import AVFoundation
import Metal
import StrataCore

/// --replay: a bug report's clip made again by this build, from any view but the flight (whose camera path bugclip.sh hands to Snapshot): the same moments of
/// the same world, each drawn as the frame that showed it was, through the recorder that made the clip.
enum Replay {
    /// What it reads of a state.json. Reports from before 2027 have neither `frames` nor what is optional beside them.
    struct Report: Decodable {
        struct Clip: Decodable { let width: Int, height: Int }
        let scene: String, seed: UInt32, tick: Int, headroom: Float, clip: Clip
        let part: Float?, view: String?, era: String?, action: String?, terrain: String?, terrainChosen: Bool?, armies: Int?
        let slide: String?, aspect: Double?, field: [Int]?, pixels: [Int]?, likeness: String?, story: String?
        let frames: [BugRecorder.Sight]?

        /// The first screen's: the clip is half of them each way, less an odd last row.
        var size: SIMD2<Int> { pixels.map { SIMD2($0[0], $0[1]) } ?? SIMD2(clip.width * 2, clip.height * 2 + 2) }
        /// The world's: the powder's is that of the widest screen, which is not always the first.
        var shape: Double { aspect ?? field.map { Double($0[0]) / Double($0[1]) } ?? Double(size.x) / Double(size.y) }
    }

    /// A world of the report's own seed, a little before its clip begins.
    private struct Stage {
        let queue: MTLCommandQueue, rate: Double
        /// Draws what a frame showed; false if there is no such moment in this build.
        let show: (BugRecorder.Sight) -> Bool
        /// Whether what is shown now is, to the last of it, what the report was made of; nil if nobody can tell.
        let same: () -> Bool?
        /// What to call the picture, by that.
        let words: (Bool?) -> String
    }

    static func film(_ dir: URL, to file: URL) -> Bool {
        func fail(_ s: String) -> Bool { FileHandle.standardError.write("replay: \(s)\n".data(using: .utf8)!); return false }
        let report: Report
        do { report = try JSONDecoder().decode(Report.self, from: Data(contentsOf: dir.appendingPathComponent("state.json"))) } catch { return fail("state.json: \(error)") }
        guard let device = MTLCreateSystemDefaultDevice(), let long = duration(dir.appendingPathComponent("clip.mp4")) else { return fail("no clip.mp4 that can be read") }
        let size = report.size, d = MTLTextureDescriptor.kernel(.rgba16Float, width: size.x, height: size.y)
        d.usage.insert(.renderTarget)
        guard let out = device.makeTexture(descriptor: d), let stage = stage(report, dir, device, out), 
              let recorder = GPU(device: device, library: "Powder").flatMap({ BugRecorder(gpu: $0, width: report.clip.width, height: report.clip.height, live: false) }) else { return fail("\(report.scene) could not be set up") }

        let all = report.frames ?? guess(report, long, stage.rate), end = all.last?.time ?? 0
        var missing = 0, shown = 0
        for s in all { autoreleasepool {
            // The frames before the clip are drawn for the trails they leave. The recorder gives its last frame a sixtieth of a second.
            let there = s.seed == report.seed && stage.show(s)
            guard s.time > end - long + 1.0 / 60 - 0.002 else { return }
            let cb = stage.queue.makeCommandBuffer()!
            if !there {
                missing += 1
                let black = MTLRenderPassDescriptor()
                black.colorAttachments[0].texture = out
                black.colorAttachments[0].loadAction = .clear
                black.colorAttachments[0].storeAction = .store
                cb.makeRenderCommandEncoder(descriptor: black)!.endEncoding()
            }
            shown += 1
            recorder.capture(into: cb, source: out, time: recorder.started + s.time)
            cb.commit()
            cb.waitUntilCompleted()
        } }
        guard shown > 0 else { return fail("no frame of the clip was recorded") }
        var wrote: Bool?
        try? FileManager.default.removeItem(at: file)
        recorder.finish(to: file) { ok in DispatchQueue.main.async { wrote = ok } }
        while wrote == nil { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        guard wrote == true else { return fail("the film was not written") }

        // bugclip.sh reads these lines.
        let same = missing == shown ? false : stage.same()
        print("same: \(same.map { $0 ? "yes" : "no" } ?? "unknown")")
        // Of a report that tells its last moment alone, the others are reckoned back; and what tick a battle was at may have come to mean another hour of it.
        let reckoned = report.frames == nil && same != true ? "; the moment is reckoned, from an old report" : ""
        print("label: \(missing == shown ? "This build: over before this moment" : stage.words(same))\(reckoned)")
        print("frames: \(shown), \(missing) of them black, for a moment that this build's \(report.scene) does not have")
        return true
    }

    private static func duration(_ clip: URL) -> Double? {
        var long: Double??
        Task { let t = try? await AVURLAsset(url: clip).load(.duration).seconds; DispatchQueue.main.async { long = .some(t) } }
        while long == nil { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        return long!
    }

    /// The moments of a clip of which only the last is known: sixty a second, at the pace the fight has now.
    static func guess(_ r: Report, _ long: Double, _ rate: Double) -> [BugRecorder.Sight] {
        let count = Int(long * 60), last = Double(r.tick - 1) + Double(r.part ?? 1)
        return (-60...count).compactMap { i in
            let t = Double(i) / 60, x = last - (Double(count) / 60 - t) * rate
            guard x > 0 else { return nil }
            return .init(time: t, seed: r.seed, tick: Int(x.rounded(.down)) + 1, part: Float(x - x.rounded(.down)), view: r.view.flatMap(Optic.init), headroom: r.headroom)
        }
    }

    private static func stage(_ r: Report, _ dir: URL, _ device: MTLDevice, _ out: MTLTexture) -> Stage? {
        let first = r.frames?.first { $0.seed == r.seed }?.tick
        func picture(_ queue: MTLCommandQueue, _ work: (MTLCommandBuffer) -> Void) -> Bool {
            let cb = queue.makeCommandBuffer()!
            work(cb)
            cb.commit()
            cb.waitUntilCompleted()
            return true
        }
        switch Scene(rawValue: r.scene) {
        case .battle:
            let wish = Wish(era: r.era.flatMap(Era.init) ?? .powder, action: r.action.flatMap(Action.init) ?? .battle, terrain: r.terrainChosen == true ? r.terrain.flatMap(Landform.init) : nil, armies: r.armies)
            guard let gpu = GPU(device: device, library: "Battle"), let league = League(contentsOf: dir.appendingPathComponent("league.json")),
                  let theatre = Theatre(gpu: gpu, seed: r.seed, aspect: r.shape, wish: wish, league: league, curtain: true) else { return nil }
            // By now the pace is that of the clip's first seconds, which a report without frames does not tell.
            _ = theatre.stand(at: first ?? r.tick - 100, part: 1)
            return Stage(queue: theatre.queue, rate: Double(theatre.fight.pace), show: { s in
                theatre.optic = s.view ?? .strategic
                return theatre.stand(at: s.tick, part: s.part ?? 1) && picture(theatre.queue) { theatre.draw($0, display: 0, into: out, headroom: s.headroom) }
            }, same: {
                guard theatre.seed == r.seed, theatre.fight.n == r.tick else { return false }
                print("then: \(r.story ?? "not told")\nnow:  \(theatre.fight.story)")
                // Before there were digests, as many men or ships in hand on every side is all there is to go by.
                return r.likeness.map { $0 == String(theatre.fight.likeness, radix: 16) } ?? r.story.map { $0 == theatre.fight.story }
            }, words: { $0 == true ? "This build: the same fight, \(r.likeness == nil ? "with as many left on every side" : "man for man")" : "This build: the same fight fought again" + ($0 == false ? ", and it went another way" : "") })
        case .microscope:
            guard let gpu = GPU(device: device, library: "Microscope"), let dish = Dish(gpu: gpu, slide: r.slide.flatMap(Slide.init), seed: r.seed, aspect: r.shape, lifetime: Dish.life) else { return nil }
            dish.run(to: max((first ?? r.tick - 600) - 1, 0))
            return Stage(queue: dish.queue, rate: 60, show: { s in
                picture(dish.queue) { cb in
                    dish.advance(cb, ticks: s.tick - dish.n)
                    dish.draw(cb, display: 0, into: out, headroom: s.headroom)
                }
            }, same: { r.likeness.map { $0 == dish.likeness } }, words: { $0 == true ? "This build: the same world, cell for cell" : "This build: the same world grown again" + ($0 == false ? ", and it went another way" : "") })
        case .powder:
            guard let gpu = GPU(device: device, library: "Powder"), let studio = Studio(gpu: gpu, seed: r.seed, aspect: r.shape, tick: (first ?? r.tick - 1200) - 1) else { return nil }
            studio.run(to: studio.until, pace: 2)
            return Stage(queue: studio.queue, rate: Double(Studio.rate), show: { s in
                picture(studio.queue) { cb in
                    studio.advance(cb, ticks: s.tick - studio.n, size: r.size)
                    studio.draw(cb, into: out, headroom: s.headroom)
                }
            }, same: { r.likeness.map { $0 == studio.likeness } }, words: { $0 == true ? "This build: the same balls and strikes; clouds curl a little otherwise" : $0 == false ? "This build: the same seed and second, but other balls are thrown" : "This build: the same seed and second" })
        case .glass:
            guard let gpu = GPU(device: device, library: "Glass"), let kept = (try? Data(contentsOf: dir.appendingPathComponent("glass.cracks"))).flatMap({ Cracks($0) }),
                  let pane = Pane.at(max(first ?? 0, kept.n + Pane.memory), gpu: gpu, seed: r.seed, size: r.size, kept: kept) else { return nil }
            return Stage(queue: pane.queue, rate: Double(Pane.rate), show: { s in
                guard s.tick >= pane.n else { return false }
                pane.picture(at: s.tick, into: out, headroom: s.headroom)
                return true
            }, same: { r.likeness.map { $0 == pane.likeness } }, words: { $0 == false ? "This build: the same sheet, cracking another way" : $0 == true ? "This build: the same sheet, crack for crack" : "This build: the same sheet" })
        default: return nil
        }
    }
}
