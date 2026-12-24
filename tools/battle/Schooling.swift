import Foundation
import QuartzCore
import StrataCore

// Schooling the generals, and trying them against each other, on the staff's table. No GPU.

func genome(_ path: String) -> [Float] {
    switch path {
    case "infant": return Minds.infant(a.seed)
    case "drilled": return Minds.drilled(a.seed)
    case "none", "": return Array(repeating: 0, count: Minds.count)
    default:
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: path)), d.count == Minds.count * 4 else { print("no genome of \(Minds.count) weights at \(path)"); exit(1) }
        return d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}
func write(_ genome: [Float], _ path: String) {
    try? genome.withUnsafeBytes { Data($0) }.write(to: URL(fileURLWithPath: path), options: .atomic)
}

func school() {
    let first = genome(a.rival.isEmpty ? "infant" : a.rival), school = School(first, seed: a.seed, bent: a.bent.flatMap { Bent.of[$0] }), start = CACurrentMediaTime()
    if let s = a.set["spread"] { school.spread = s }
    if let s = a.set["pace"] { school.pace = s }
    let pairs = Int(a.set["pairs"] ?? 160), fields = Int(a.set["fields"] ?? 40), every = Int(a.set["trial"] ?? 10)
    print("\(Minds.count) weights, \(pairs) pairs a term, \(a.threads) threads")
    var before = first
    let book = Minds.drilled(1)
    while CACurrentMediaTime() - start < a.secs {
        let t = school.term(pairs: pairs, fields: fields, threads: a.threads)
        guard school.generation % every == 0 else { continue }
        let n = 48, origin = School.trial(school.genome, book, battles: n, seed: 900_001, threads: a.threads), last = School.trial(school.genome, before, battles: n, seed: 500_001 &+ UInt32(school.generation), threads: a.threads)
        print(String(format: "%5.0f s  term %4d  a battle %3.0f s, %2.0f%% decided, margin %.2f, step %.2f  |  of %d against the book: won %d, %d open, margin %+.2f  |  against %d terms ago: won %d, %d open, %+.2f",
                     CACurrentMediaTime() - start, school.generation, t.seconds, t.decided * 100, t.margin, t.step, n, origin.won, origin.open, origin.margin, every, last.won, last.open, last.margin))
        before = school.genome
        write(school.genome, a.file)
    }
    write(school.genome, a.file)
}

func trial() {
    let before = CACurrentMediaTime()
    for i in 0..<4 { _ = Table(UInt32(i) + 9000) }
    print(String(format: "%.0f ms to make a field", (CACurrentMediaTime() - before) * 250))
    let start = CACurrentMediaTime(), n = Int(a.set["battles"] ?? 200)
    let t = School.trial(genome(a.file), genome(a.rival), battles: n, seed: a.seed &* 1_000_003, threads: a.threads)
    print(String(format: "%@ against %@: won %d of %d, %d undecided, margin %+.3f, %.0f s a battle; %.1f ms of work each", a.file, a.rival, t.won, n, t.open, t.margin, t.seconds,
                 (CACurrentMediaTime() - start) * 1000 * Double(a.threads) / Double(n)))
}

/// What a beaten house does at the table while the next battle is on: the saver's own sittings, on as many threads as you like where it has two.
func lesson() {
    var league = League()
    let h = league.houses.firstIndex { $0.name == a.bent } ?? 0, master = genome(a.rival), end = CACurrentMediaTime() + a.secs, old = genome(a.file)
    league.houses[h].genome = old
    let lesson = Lesson(league.houses[h], master: master, seed: a.seed)
    func arms(_ g: [Float]) -> String { g[Minds.arms].map { String(format: "%+.2f", $0) }.joined(separator: " ") }
    print("\(league.houses[h].name) brings \(arms(old))")
    while CACurrentMediaTime() < end {
        let stop = min(CACurrentMediaTime() + 45, end)
        guard let s = lesson.learn(threads: a.threads, until: { CACurrentMediaTime() > stop }) else { break }
        league.taught(h, line: 1, s)
        print("\(s.terms) terms, would bring \(arms(s.genome))" + (s.gain.map { String(format: "; tried: %+.2f, ", $0) + (s.proved ? "taken up" : "not yet") } ?? ""))
    }
    let t = [old, league.houses[h].genome, league.houses[h].draft].compactMap { $0 }.map { School.trial($0, master, battles: 240, seed: 424_242, threads: a.threads) }
    print("on 240 other fields against the master: " + zip(["as it was", "now", "its draft"], t).map { String(format: "%@ %+.2f, won %.0f%%", $0, $1.margin, Double($1.won) / 2.4) }.joined(separator: "; "))
}

/// What each arm is worth to an army at the prices `Command.army` has: the same minds with much of it against the same with little.
func market() {
    let g = genome(a.file), n = Int(a.set["battles"] ?? 200)
    for (k, arm) in ["foot", "rifles", "horse", "guns", "light troops"].enumerated() {
        var more = g
        more.replaceSubrange(Minds.arms, with: [0, 0, 0, 0, 0])
        var less = more
        (more[Minds.arms.lowerBound + k], less[Minds.arms.lowerBound + k]) = (1.4, -1.4)
        let t = School.trial(more, less, battles: n, seed: a.seed &* 31_337, threads: a.threads)
        print(String(format: "more %@ beat less %.0f%% of the time, margin %+.2f", arm, 100 * Double(t.won) / Double(n), t.margin))
    }
}

/// Whether the generals foresee what comes of their plans, and with `--set fit=200` what odds would make them see further.
func foresee() {
    if a.marks { Foresight.beside(a.seed, genome: League().houses[1].genome, whole: a.set["whole"] == 1); return }
    knobs = a.set
    if a.set["twice"] == 1 { print(String(format: "fought twice, they go together %.2f", Foresight.ceiling(Int(a.set["battles"] ?? 100), genome: League().houses[1].genome, seed: a.seed &* 1000, whole: a.set["whole"] == 1, threads: a.threads))); return }
    let f = Foresight(), start = CACurrentMediaTime()
    f.fight(Int(a.set["battles"] ?? 150), genome: League().houses[1].genome, seed: a.seed &* 1000, whole: a.set["whole"] == 1, threads: a.threads)
    print(String(format: "foretold and came go together %.2f, a corps's strength off by %.2f (%.0f s)", f.truth().sees, f.truth().off, CACurrentMediaTime() - start))
    guard let fit = a.set["fit"] else { return }
    print(f.fit(Int(fit), seed: a.seed))
    let other = Foresight(), was = f.truth()
    other.fight(Int(a.set["battles"] ?? 150), genome: League().houses[1].genome, seed: a.seed &* 1000 &+ 500_000, whole: a.set["whole"] == 1, threads: a.threads)
    print(String(format: "now %.2f, off by %.2f; on battles it has not seen %.2f, off by %.2f", was.sees, was.off, other.truth().sees, other.truth().off))
}

/// One battle of a general who plans against one who does not, as it goes.
func toll() {
    knobs = a.set
    let c = Table(a.seed, size: SIMD2(1728, 1120)).duel(Minds(League().houses[1].genome), seed: a.seed), r = Reckoning(c)
    print(c.intent(0))
    for t in stride(from: Float(10), through: 120, by: 10) {
        while c.time < t, c.victor == nil { r.tick() }
        var line = String(format: "%3.0f s", t)
        for s in 0..<2 {
            var left: Float = 0, engaged: Float = 0, charge = 0, shoot = 0, armed = 0, rings = 0, moving = 0, gaps: [Float] = [], crowd: Float = 0
            for u in c.units where u.side == s && u.fights {
                left += u.strength
                engaged += u.strength * u.report.engaged
                if u.charges { charge += 1 }
                if u.drill.range > 0 { armed += 1; if u.target != nil { shoot += 1 } }
                if u.shape == .ring { rings += 1 }
                if !u.way.isEmpty { moving += 1 }
                var near: Float = 999
                for v in c.units where v.fights {
                    let d = v.report.at - u.report.at, far = (d.x * d.x + d.y * d.y).squareRoot()
                    if v.side != s { near = min(near, far) } else if far > 0, far < 40 { crowd += 1 }
                }
                gaps.append(near)
            }
            gaps.sort()
            line += String(format: "  | %5.1f left, engaged %4.1f, %2d charge, %2d of %2d shoot, %3d of %3d on the way, half within %3.0f, %2d rings, crowd %.1f", left, engaged, charge, shoot, armed, moving, gaps.count, gaps.isEmpty ? 0 : gaps[gaps.count / 2], rings, crowd / Float(max(gaps.count, 1)))
        }
        print(line)
    }
}

/// What it is worth to think: the same minds under a general who plans in one way against the same under one who plans in another.
func wits() {
    let ways: [String: Wit] = ["none": .none, "rash": .rash, "quick": .quick, "full": .full], one = ways[a.file] ?? .full, two = ways[a.rival] ?? .none, n = Int(a.set["battles"] ?? 60), minds = Minds(League().houses[1].genome)
    knobs = a.set
    let lock = NSLock(), start = CACurrentMediaTime()
    var won = 0, open = 0, margin: Float = 0, seconds: Float = 0, how: [String: Int] = [:]
    DispatchQueue.concurrentPerform(iterations: a.threads) { t in
        for i in stride(from: t, to: n, by: a.threads) {
            let side = i % 2, whole = a.set["whole"] == 1, o = Table(a.seed &* 1000 &+ UInt32(i / 2), size: whole ? SIMD2(1728, 1120) : SIMD2(864, 560)).play([minds, minds], men: whole ? 50000 : 11000, seed: a.seed &+ UInt32(i), wits: side == 0 ? [one, two] : [two, one])
            lock.lock()
            if o.victor == side { won += 1 } else if o.victor == nil { open += 1 }
            margin += o.score(side) / Float(n)
            seconds += o.seconds / Float(n)
            how[o.how, default: 0] += 1
            lock.unlock()
        }
    }
    print(String(format: "%@ beat %@ %d times of %d, %d open, margin %+.2f, %.0f s a battle; %.0f ms of work each", a.file, a.rival, won, n, open, margin, seconds, (CACurrentMediaTime() - start) * 1000 * Double(a.threads) / Double(n)), how)
}

/// Writes the source that ships each house's genome, from a folder with a file for each: Rosalind.genome and so on.
func graduate() {
    let lines = League().houses.compactMap { h -> String? in
        let path = "\(a.rival)/\(h.name).genome"
        return FileManager.default.fileExists(atPath: path) ? "        \"\(h.name)\": \"\(House.packed(genome(path)))\"," : nil
    }
    let text = """
        extension House {
            /// The houses' minds as they left school. Written by the workbench: build/battle/battle graduate.
            static let schooled: [String: String] = [
        \(lines.joined(separator: "\n"))
            ]
        }

        """
    try! text.write(toFile: a.file, atomically: true, encoding: .utf8)
    print("\(lines.count) houses, \(text.count / 1000) KB")
}
