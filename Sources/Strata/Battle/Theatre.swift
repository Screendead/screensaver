import Foundation
import Metal
import QuartzCore
import simd
import StrataCore

/// The fights, one after another, and their clock, shared by every display that looks on. When one is won the field is left to the
/// victor for a while, the light goes, the league takes the result, and the next comes up on another field.
package final class Theatre {
    // Seconds the victor has the field for, and that the light takes to go and to come back.
    private static let aftermath: Float = 12, dark: Float = 4, light: Float = 3

    /// One fight, and what it was made from.
    struct Bout {
        let seed: UInt32, contenders: [Int], fight: any Fight
        var won: Won?
        /// The tick at which the light came up on it.
        var lit = 0
    }
    struct Won: Codable { let side: Int, n: Int }
    /// The battle after this one, made ready out of sight; the main thread reads it only once `made` is done.
    private final class Next {
        let made = DispatchGroup()
        var bout: Bout?, league: League?
    }

    package let queue: MTLCommandQueue
    private let gpu: GPU, aspect: Double, wish: Wish, overrides: [String: Float], curtain: Bool
    private(set) var bout: Bout
    private var next: Next?
    package private(set) var league: League
    /// Told of the league each time it has taken a result, or a house has learnt something.
    var settled: ((League) -> Void)?
    /// Whether the houses that lost may study the one that beat them while the next battle is on: two threads of the CPU, at the lowest call.
    package var studious = false { didSet { if studious { teach() } else { study?.stop(); study = nil } } }
    private var study: Study?
    /// The houses that lost the last battle, which have the champion to study until this one is over.
    private var pupils: [Int] = []
    /// Ticks since the first battle began.
    package private(set) var age = 0
    /// How far on from the last tick but one, in ticks.
    private(set) var part: Float = 1
    private var last: CFTimeInterval?, easels: [any Easel] = [], legends: [Legend] = [], captions: [Caption] = []
    /// What each side had left when it was last counted, which is twice a second of the onlooker's: oftener nobody could read it.
    package private(set) var tally: Tally, counted = -1
    /// Whether the last tick was made for a picture that somebody waits for, and not by the clock.
    private var waits = false
    /// What everybody looks through, and who listens.
    package var optic = Optic.strategic, ears: (any Ears)?

    package var seed: UInt32 { bout.seed }
    package var fight: any Fight { bout.fight }
    /// The fight, if it is one of armies in the field.
    package var battle: Battle { bout.fight as! Battle }

    /// `aspect`: a display's width over its height. `wish`: what is to be fought; what it leaves open is drawn for each fight. The first is a new one, unless there
    /// is a `truce` that this build and that wish can take up. `curtain`: nobody is to look before there is something to see.
    package init?(gpu: GPU, seed: UInt32, aspect: Double, wish: Wish = Wish(), league: League = League(), overrides: [String: Float] = [:], truce: Truce? = nil, curtain: Bool = false) {
        guard let queue = gpu.device.makeCommandQueue() else { return nil }
        // A field as tall or as flat as some displays are would have no room for armies, or too much of it for the Mac: such a display shows part of one.
        let aspect = min(max(aspect, 1.25), 2.4)
        if let t = truce, t.build == Truce.build(gpu), wish.allows(t.engagement), t.contenders.allSatisfy(league.houses.indices.contains),
           let lab = Lab(gpu: gpu, queue: queue, seed: t.seed, aspect: aspect, grid: t.grid, overrides: overrides),
           let fight = Theatre.fight(lab, t.engagement, t.contenders.map { league.houses[$0] }, from: (t.tick, t.parts)) {
            bout = Bout(seed: t.seed, contenders: t.contenders, fight: fight, won: t.won, lit: t.lit)
            age = t.tick
            pupils = t.pupils.filter(league.houses.indices.contains)
        } else {
            guard let lab = Lab(gpu: gpu, queue: queue, seed: seed, aspect: aspect, overrides: overrides), let first = Theatre.bout(on: lab, wish, league, curtain: curtain) else { return nil }
            bout = first
            age = bout.lit
        }
        tally = bout.fight.tally
        (self.gpu, self.queue, self.aspect, self.wish, self.league, self.overrides, self.curtain) = (gpu, queue, aspect, wish, league, overrides, curtain)
        if let won = bout.won { prepare(won) }
    }

    /// Most battles in the field have two sides, some three or four; any other fight has two.
    private static func bout(on lab: Lab, _ wish: Wish, _ league: League, curtain: Bool, gently: Bool = false) -> Bout? {
        var dice = StrataCore.Dice(lab.seed, 31)
        let e = Engagement(wish, seed: lab.seed), luck = dice.uniform(), sides = Int(lab.number("sides", Float(e.armies ?? (e.action != .battle || !e.era.passed || luck < 0.7 ? 2 : luck < 0.87 ? 3 : 4))))
        let contenders = league.contenders(lab.seed, sides: sides)
        guard let fight = Theatre.fight(lab, e, contenders.map { league.houses[$0] }) else { return nil }
        if curtain { fight.begin(gently: gently) }
        return Bout(seed: lab.seed, contenders: contenders, fight: fight, lit: fight.n)
    }

    /// Begins on the next battle, which takes a second or two of the CPU, while this one is still to be seen. The lab is made here
    /// because it adds to the GPU's pipelines, which frames are reading; the rest only reads them.
    private func prepare(_ won: Won) {
        guard let lab = Lab(gpu: gpu, queue: queue, seed: seed &* 1_664_525 &+ 1_013_904_223, aspect: aspect, overrides: overrides) else { return }
        let next = Next(), (contenders, seed, wish, plans, curtain) = (bout.contenders, bout.seed, wish, bout.fight.plans, curtain)
        var league = league
        self.next = next
        DispatchQueue.global(qos: .userInitiated).async(group: next.made) {
            if let plans { league.settle(contenders, victor: won.side, seed: seed, plans: plans) }
            (next.league, next.bout) = (league, Theatre.bout(on: lab, wish, league, curtain: curtain, gently: true))
        }
    }
    /// If the next is not ready the dark lasts a little longer, unless `waiting`.
    private func change(waiting: Bool) {
        guard let next, next.made.wait(timeout: waiting ? .distantFuture : .now()) == .success, let bout = next.bout, var league = next.league else { return }
        for (h, line, lesson) in late { league.taught(h, line: line, lesson) }
        late = []
        pupils = self.bout.fight.plans == nil ? [] : self.bout.contenders.filter { $0 != league.champion }
        (self.bout, self.league, self.next, easels) = (bout, league, nil, [])
        (tally, legends, captions) = (bout.fight.tally, [], [])
        settled?(league)
        study?.stop()
        study = nil
        teach()
    }
    private func teach() {
        guard studious, study == nil, !pupils.isEmpty, let champion = league.champion else { return }
        study = Study(league, pupils, of: champion, seed: seed) { [weak self] h, line, lesson in
            guard let self else { return }
            league.taught(h, line: line, lesson)
            if let gain = lesson.gain { BugLog.note(String(format: "%@ tried its draft: %+.2f, %@", league.houses[h].name, gain, lesson.proved ? "taken up" : "not yet")) }
            // The battle being made ready went off with a league of its own.
            if next != nil { late.append((h, line, lesson)) }
            settled?(league)
        }
    }
    private var late: [(Int, Int, Lesson.Sitting)] = []

    /// A fight is over once one side alone stands. If none does in good time it goes to whoever is ahead.
    private func judge() {
        let f = bout.fight
        guard bout.won == nil, f.victor != nil || f.n >= f.longest else { return }
        let won = Won(side: f.victor ?? f.leader, n: f.n)
        bout.won = won
        f.award(to: won.side)
        prepare(won)
    }

    /// A tick, in a command buffer of its own: a battle waits for the work of the tick three before.
    private func tick(waiting: Bool = false) {
        if let won = bout.won, Float(bout.fight.n - won.n) >= (Theatre.aftermath + Theatre.dark) * bout.fight.pace { change(waiting: waiting) }
        let cb = queue.makeCommandBuffer()!
        bout.fight.patient = waiting
        waits = waiting
        bout.fight.tick(cb)
        cb.commit()
        age += 1
        if case let now = Int(bout.fight.seconds * 2), now != counted { (tally, counted) = (bout.fight.tally, now) }
        judge()
    }
    /// The ticks due by `now`, for whichever display draws first in a frame. After a stall no more than two are made up, or three while a night
    /// goes by, so that none waits for another of the same frame; in the dark nobody sees one that is late.
    package func advance(to now: CFTimeInterval) {
        part += min(Float(now - (last ?? now)) * bout.fight.pace, bout.fight.pace > 100 ? 8 : bout.fight.pace > 45 ? 3 : 2)
        last = now
        while part > 1 { tick(); part -= 1; ears?.hear(bout.fight, light: light, through: optic) }
    }

    /// How much of it there is to be heard.
    private var light: Float { dawn * (1 - dusk) * (1 - bout.fight.dark(1)) }
    /// Seconds since a tick of this battle, for whoever looks on.
    private func since(_ tick: Int) -> Float { (Float(bout.fight.n - 1 - tick) + part) / bout.fight.pace }
    /// 0 to 1 as a battle comes up, and as it goes.
    var dawn: Float { simd_clamp(since(bout.lit) / Theatre.light, 0, 1) }
    var dusk: Float {
        guard let won = bout.won, next != nil else { return 0 }
        return simd_clamp((since(won.n) - Theatre.aftermath) / Theatre.dark, 0, 1)
    }

    package func draw(_ cb: MTLCommandBuffer, display i: Int, into out: MTLTexture, headroom: Float = 1, fixed: (SIMD2<Double>, Double)? = nil) {
        while easels.count <= i { easels.append(bout.fight.easel()); legends.append(legend()); captions.append(Caption(gpu.device, bout.fight.engagement.era)) }
        easels[i].draw(cb, part: part, into: out, headroom: headroom, optic: optic, dawn: dawn, dusk: dusk, fixed: fixed)
        let dark = bout.fight.dark(part)
        legends[i].draw(cb, gpu, tally, into: out, headroom: headroom, optic: optic, light: dawn * (1 - dusk) * (1 - dark), waiting: waits)
        captions[i].draw(cb, gpu, bout.fight.ahead, into: out, headroom: headroom, light: max(2 * dark - 1, 0))
    }

    private func legend() -> Legend { Legend(gpu.device, bout.fight.engagement.era, bout.contenders.map { league.houses[$0] }, tally) }

    /// Draws the fight once through every optic, small and for nobody, so that the first press of V does not wait for the shaders to be made ready.
    package func warm() {
        let small = bout.fight.lab.texture(.rgba16Float, SIMD2(432, 272)), easel = bout.fight.easel(), legend = legend(), cb = queue.makeCommandBuffer()!
        for o in Optic.ready { easel.draw(cb, part: 1, into: small, headroom: 1, optic: o, dawn: 1, dusk: 0, fixed: nil) }
        legend.draw(cb, gpu, tally, into: small, headroom: 1, optic: .strategic, light: 1, waiting: true)
        cb.commit()
    }

    /// The battle as it stands, to be put away.
    package func keep() -> Truce? {
        guard let parts = bout.fight.kept else { return nil }
        return Truce(build: Truce.build(gpu), seed: seed, grid: bout.fight.lab.grid, engagement: bout.fight.engagement, contenders: bout.contenders, pupils: pupils, won: bout.won, lit: bout.lit, tick: bout.fight.n, parts: parts)
    }
}

/// The beaten at the table with the minds that beat them, a sitting each in turn, for as long as nobody stops it.
private final class Study {
    private static let sitting = 45.0
    private let lock = NSLock()
    private var over = false
    private var going: Bool { lock.lock(); defer { lock.unlock() }; return !over }
    func stop() { lock.lock(); over = true; lock.unlock() }

    /// `learnt` is called on the main thread after every sitting, the last one too, however short.
    init(_ league: League, _ pupils: [Int], of master: Int, seed: UInt32, learnt: @escaping (Int, Int, Lesson.Sitting) -> Void) {
        DispatchQueue.global(qos: .background).async { [self] in
            let lessons = pupils.map { ($0, league.houses[$0].line, Lesson(league.houses[$0], master: league.houses[master].genome, seed: seed &+ UInt32($0))) }
            while going { for (h, line, lesson) in lessons where going {
                let end = CACurrentMediaTime() + Study.sitting
                guard let s = lesson.learn(threads: 2, until: { !self.going || CACurrentMediaTime() > end }, trying: { self.going }) else { continue }
                DispatchQueue.main.async { learnt(h, line, s) }
            } }
        }
    }
}

// Offline.
extension Theatre {
    /// Whether the next battle is being made just now.
    package var preparing: Bool { next.map { $0.made.wait(timeout: .now()) == .timedOut } ?? false }
    /// Fights on to `seconds` since the battle began; false if it was over first.
    @discardableResult package func run(to seconds: Double) -> Bool {
        let ticks = seconds * Double(Battle.rate)
        while Double(bout.fight.n) < ticks, bout.won == nil { autoreleasepool { tick(waiting: true) } }
        part = Float(min(ticks - Double(bout.fight.n - 1), 1))
        return bout.won == nil
    }
    /// Goes on to `seconds` since the first battle began, through as many as that takes.
    package func pass(to seconds: Double) {
        let ticks = seconds * Double(Battle.rate)
        while Double(age) < ticks { autoreleasepool { tick(waiting: true) } }
        part = Float(simd_clamp(ticks - Double(age - 1), 0, 1))
    }
    /// Goes on to where somebody saw this fight, `part` of the way through its tick `n`; false if it was over, and another had begun, before that.
    package func stand(at n: Int, part: Float) -> Bool {
        let seed = seed
        while bout.fight.n < n, self.seed == seed { autoreleasepool { tick(waiting: true) } }
        self.part = part
        return self.seed == seed
    }
    /// Seconds of battle in a second of whoever looks on, just now.
    package var speed: Double { Double(bout.fight.pace) / Double(Battle.rate) }
    /// The picture at `seconds` of battle since the first began, drawn for the onlooker's half second before as well, which is about how long its trails take.
    package func picture(at seconds: Double, into out: MTLTexture, headroom: Float = 1, lead: Int = 30, fixed: (SIMD2<Double>, Double)? = nil) {
        for f in (0...lead).reversed() { autoreleasepool {
            pass(to: max(seconds - Double(f) / 60 * speed, 0.1))
            show(out, headroom, fixed)
        } }
    }
    /// The picture so many of the onlooker's seconds later, at whatever pace the fight has by then.
    package func picture(after seconds: Double, into out: MTLTexture, headroom: Float = 1, fixed: (SIMD2<Double>, Double)? = nil) {
        var left = Float(seconds)
        while case let room = (1 - part) / bout.fight.pace, left >= room {
            left -= room
            autoreleasepool { tick(waiting: true) }
            part = 0
            ears?.hear(bout.fight, light: light, through: optic)
        }
        part += left * bout.fight.pace
        autoreleasepool { show(out, headroom, fixed) }
    }
    private func show(_ out: MTLTexture, _ headroom: Float, _ fixed: (SIMD2<Double>, Double)?) {
        let cb = queue.makeCommandBuffer()!
        draw(cb, display: 0, into: out, headroom: headroom, fixed: fixed)
        cb.commit()
        cb.waitUntilCompleted()
    }
}
