import Foundation
import QuartzCore
import StrataCore

// Schooling the generals, and trying them against each other, on the staff's table. No GPU.

func genome(_ path: String) -> [Float] {
    switch path {
    case "infant": return Minds.infant(a.seed)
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
    let first = genome(a.rival.isEmpty ? "infant" : a.rival), school = School(first, seed: a.seed), start = CACurrentMediaTime()
    if let s = a.set["spread"] { school.spread = s }
    if let s = a.set["pace"] { school.pace = s }
    let pairs = Int(a.set["pairs"] ?? 160), fields = Int(a.set["fields"] ?? 40), every = Int(a.set["trial"] ?? 10)
    print("\(Minds.count) weights, \(pairs) pairs a term, \(a.threads) threads")
    var before = first
    while CACurrentMediaTime() - start < a.secs {
        let t = school.term(pairs: pairs, fields: fields, threads: a.threads)
        guard school.generation % every == 0 else { continue }
        let origin = School.trial(school.genome, first, battles: 60, seed: 900_001, threads: a.threads), last = School.trial(school.genome, before, battles: 60, seed: 500_001 &+ UInt32(school.generation), threads: a.threads)
        print(String(format: "%5.0f s  term %4d  a battle %3.0f s, %2.0f%% decided, margin %.2f, step %.2f  |  against the first: won %d of 60, %d open, margin %+.2f  |  against %d terms ago: won %d, %d open, %+.2f",
                     CACurrentMediaTime() - start, school.generation, t.seconds, t.decided * 100, t.margin, t.step, origin.won, origin.open, origin.margin, every, last.won, last.open, last.margin))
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
