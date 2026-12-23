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

/// A beaten house's lesson, as the saver gives it: two threads for as long as a battle lasts.
func lesson() {
    let end = CACurrentMediaTime() + a.secs, l = Lesson(pupil: genome(a.file), master: genome(a.rival), seed: a.seed)
    if let learnt = l.learn(threads: 2, while: { CACurrentMediaTime() < end }) {
        print(String(format: "learnt in %d terms: margin against the master %+.2f, was %+.2f", learnt.terms, learnt.after, learnt.before))
        let fresh = [genome(a.file), learnt.genome].map { School.trial($0, genome(a.rival), battles: 60, seed: a.seed &+ 77_777, threads: a.threads) }
        print(String(format: "on sixty other fields: %+.2f and won %d, was %+.2f and won %d", fresh[1].margin, fresh[1].won, fresh[0].margin, fresh[0].won))
    } else { print("learnt nothing that helps") }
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
