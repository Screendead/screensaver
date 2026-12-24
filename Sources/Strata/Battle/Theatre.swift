import Foundation
import Metal
import QuartzCore
import simd
import StrataCore

/// The battles, one after another, and their clock, shared by every display that looks on. When one is won the field is left to the
/// victor for a while, the light goes, the league takes the result, and the next comes up on another field.
package final class Theatre {
    // Seconds the victor has the field for, and that the light takes to go and to come back.
    private static let aftermath: Float = 8, dark: Float = 4, light: Float = 3

    /// One battle, and what it was made from. `terrain` is what was asked for, nil if the seed drew it.
    struct Bout {
        let seed: UInt32, terrain: Landform?, contenders: [Int], battle: Battle
        var won: Won?
    }
    struct Won: Codable { let side: Int, n: Int }
    /// The battle after this one, made ready out of sight; the main thread reads it only once `made` is done.
    private final class Next {
        let made = DispatchGroup()
        var bout: Bout?, league: League?
    }

    package let queue: MTLCommandQueue
    private let gpu: GPU, aspect: Double, terrain: Landform?, armies: Int?, overrides: [String: Float]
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
    private var last: CFTimeInterval?, boards: [Board] = []

    package var seed: UInt32 { bout.seed }
    package var battle: Battle { bout.battle }

    /// `aspect`: a display's width over its height. `terrain` and `armies` (two to four) are drawn for each battle if nil. The first is a
    /// new one, unless there is a `truce` that this build and those choices can take up.
    package init?(gpu: GPU, seed: UInt32, aspect: Double, terrain: Landform? = nil, armies: Int? = nil, league: League = League(), overrides: [String: Float] = [:], truce: Truce? = nil) {
        guard let queue = gpu.device.makeCommandQueue() else { return nil }
        // A field as tall or as flat as some displays are would have no room for armies, or too much of it for the Mac: such a display shows part of one.
        let aspect = min(max(aspect, 1.25), 2.4)
        if let t = truce, t.build == Truce.build(gpu), armies == nil || armies == t.contenders.count, let lab = Lab(gpu: gpu, queue: queue, seed: t.seed, aspect: aspect, grid: t.grid, overrides: overrides),
           case let field = Field(seed: t.seed, size: t.grid, landform: t.terrain, sides: t.contenders.count), terrain == nil || terrain == field.landform,
           let command = Command(field: field, kept: t.command), let battle = Battle(lab, command, n: t.tick, t.parts) {
            bout = Bout(seed: t.seed, terrain: t.terrain, contenders: t.contenders, battle: battle, won: t.won)
            age = t.tick
            pupils = t.pupils.filter(league.houses.indices.contains)
        } else {
            guard let lab = Lab(gpu: gpu, queue: queue, seed: seed, aspect: aspect, overrides: overrides) else { return nil }
            bout = Theatre.bout(on: lab, terrain, armies, league)
        }
        (self.gpu, self.queue, self.aspect, self.terrain, self.armies, self.league, self.overrides) = (gpu, queue, aspect, terrain, armies, league, overrides)
        if let won = bout.won { prepare(won) }
    }

    /// Most battles have two sides, some three or four.
    private static func bout(on lab: Lab, _ terrain: Landform?, _ armies: Int?, _ league: League) -> Bout {
        var dice = StrataCore.Dice(lab.seed, 31)
        let luck = dice.uniform(), sides = Int(lab.number("sides", Float(armies ?? (luck < 0.7 ? 2 : luck < 0.87 ? 3 : 4))))
        let contenders = league.contenders(lab.seed, sides: sides), field = Field(seed: lab.seed, size: lab.grid, landform: terrain, sides: sides)
        let command = Command(field: field, houses: contenders.map { league.houses[$0] }, men: Int(lab.number("men", Float(Command.men(sides) * sides))) / sides, seed: lab.seed,
                              wit: [.none, .rash, .quick, .full][min(max(Int(lab.number("wit", 3)), 0), 3)])
        return Bout(seed: lab.seed, terrain: terrain, contenders: contenders, battle: Battle(lab, command))
    }

    /// Begins on the next battle, which takes a second or two of the CPU, while this one is still to be seen. The lab is made here
    /// because it adds to the GPU's pipelines, which frames are reading; the rest only reads them.
    private func prepare(_ won: Won) {
        guard let lab = Lab(gpu: gpu, queue: queue, seed: seed &* 1_664_525 &+ 1_013_904_223, aspect: aspect, overrides: overrides) else { return }
        let next = Next(), (contenders, seed, terrain, armies, plans) = (bout.contenders, bout.seed, terrain, armies, bout.battle.command.kinds)
        var league = league
        self.next = next
        DispatchQueue.global(qos: .userInitiated).async(group: next.made) {
            league.settle(contenders, victor: won.side, seed: seed, plans: plans)
            (next.league, next.bout) = (league, Theatre.bout(on: lab, terrain, armies, league))
        }
    }
    /// If the next is not ready the dark lasts a little longer, unless `waiting`.
    private func change(waiting: Bool) {
        guard let next, next.made.wait(timeout: waiting ? .distantFuture : .now()) == .success, let bout = next.bout, var league = next.league else { return }
        for (h, line, lesson) in late { league.taught(h, line: line, lesson) }
        late = []
        pupils = self.bout.contenders.filter { $0 != league.champion }
        (self.bout, self.league, self.next) = (bout, league, nil)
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

    /// Command calls a battle once one side alone stands. If none does in nine minutes, or none is left, it goes to the most men in hand.
    private func judge() {
        guard bout.won == nil else { return }
        let c = battle.command, longest = Int(battle.lab.number("longest", 540)) * Battle.rate
        guard c.victor != nil || battle.n >= longest || c.beaten.allSatisfy({ $0 }) else { return }
        var men = [Float](repeating: 0, count: c.sides)
        for u in c.units where !u.phantom { men[u.side] += u.report.men }
        let won = Won(side: c.victor ?? men.indices.max { men[$0] < men[$1] }!, n: battle.n)
        bout.won = won
        c.award(to: won.side)
        prepare(won)
    }

    /// A tick, in a command buffer of its own: a battle waits for the work of the tick three before.
    private func tick(waiting: Bool = false) {
        if let won = bout.won, battle.n - won.n >= Int(Theatre.aftermath + Theatre.dark) * Battle.rate { change(waiting: waiting) }
        let cb = queue.makeCommandBuffer()!
        battle.tick(cb)
        cb.commit()
        age += 1
        judge()
    }
    /// The ticks due by `now`, for whichever display draws first in a frame. After a stall no more than two are made up, so that none
    /// waits for another of the same frame.
    package func advance(to now: CFTimeInterval) {
        part += Float(min((now - (last ?? now)) * Double(Battle.rate), 2))
        last = now
        while part > 1 { tick(); part -= 1 }
    }

    /// Seconds of this battle, as it is seen.
    private var time: Float { (Float(battle.n - 1) + part) / Float(Battle.rate) }
    /// 0 to 1 as a battle comes up, and as it goes.
    var dawn: Float { simd_clamp(time / Theatre.light, 0, 1) }
    var dusk: Float {
        guard let won = bout.won, next != nil else { return 0 }
        return simd_clamp((time - Float(won.n) / Float(Battle.rate) - Theatre.aftermath) / Theatre.dark, 0, 1)
    }

    package func draw(_ cb: MTLCommandBuffer, display i: Int, into out: MTLTexture, headroom: Float = 1, fixed: (SIMD2<Double>, Double)? = nil) {
        while boards.count <= i { boards.append(Board()) }
        boards[i].draw(cb, battle, part: part, into: out, headroom: headroom, dawn: dawn, dusk: dusk, fixed: fixed)
    }

    /// The battle as it stands, to be put away.
    package func keep() -> Truce? {
        guard let command = battle.command.kept, let parts = battle.lab.pack(battle.living) else { return nil }
        return Truce(build: Truce.build(gpu), seed: seed, grid: battle.lab.grid, terrain: bout.terrain, contenders: bout.contenders, pupils: pupils, won: bout.won, tick: battle.n, command: command, parts: parts)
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
        while Double(battle.n) < ticks, bout.won == nil { autoreleasepool { tick(waiting: true) } }
        part = Float(min(ticks - Double(battle.n - 1), 1))
        return bout.won == nil
    }
    /// Goes on to `seconds` since the first battle began, through as many as that takes.
    package func pass(to seconds: Double) {
        let ticks = seconds * Double(Battle.rate)
        while Double(age) < ticks { autoreleasepool { tick(waiting: true) } }
        part = Float(simd_clamp(ticks - Double(age - 1), 0, 1))
    }
    /// The picture at `seconds` since the first battle began, drawn for the half second before as well, which is about how long its trails take.
    package func picture(at seconds: Double, into out: MTLTexture, headroom: Float = 1, lead: Int = 30, fixed: (SIMD2<Double>, Double)? = nil) {
        for f in (0...lead).reversed() { autoreleasepool {
            pass(to: max(seconds - Double(f) / 60, 0.1))
            let cb = queue.makeCommandBuffer()!
            draw(cb, display: 0, into: out, headroom: headroom, fixed: fixed)
            cb.commit()
            cb.waitUntilCompleted()
        } }
    }
}
