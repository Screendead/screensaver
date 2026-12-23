import Foundation
import simd

/// One of the houses that go to war: a colour, and the minds that command under it, inherited with errors.
package struct House: Codable, Equatable {
    package var name: String
    /// Its place on the neon ramp, 0 to 1.
    package var hue: Float
    /// The weights of its commanders' networks.
    package var genome: [Float]
    /// Which of its line commands: a line that loses and loses gives way to a child of the champion's. Battles fought and won, lost in a row, and
    /// terms it has been to school.
    package var line = 1, fought = 0, won = 0, lost = 0, terms = 0
    /// Minds it is working on and does not yet trust with an army, and how many terms have gone into them since they were last tried.
    package var draft: [Float]?, drafted = 0

    /// Its neon, in linear light: hot pink, magenta, violet, electric blue, cyan, mint, lime, yellow, orange.
    package var ink: SIMD4<Float> {
        let ramp: [(Float, SIMD3<Float>)] = [(0, SIMD3(1, 0.02, 0.38)), (0.12, SIMD3(1, 0, 0.85)), (0.25, SIMD3(0.45, 0.05, 1)), (0.37, SIMD3(0.05, 0.30, 1)), (0.5, SIMD3(0, 0.85, 1)),
                                             (0.62, SIMD3(0, 1, 0.42)), (0.75, SIMD3(0.45, 1, 0)), (0.86, SIMD3(1, 0.80, 0)), (0.94, SIMD3(1, 0.30, 0)), (1, SIMD3(1, 0.02, 0.38))]
        let h = hue - hue.rounded(.down), i = ramp.firstIndex { $0.0 > h } ?? ramp.count - 1, a = ramp[i - 1], b = ramp[i]
        return SIMD4(simd_mix(a.1, b.1, SIMD3(repeating: (h - a.0) / (b.0 - a.0))), 1)
    }
}

extension House {
    /// A genome as text: how much a step is, and a byte of steps for each weight.
    package static func packed(_ genome: [Float]) -> String {
        let step = max(genome.map(abs).max() ?? 0, 1e-6) / 127
        return "\(step) " + Data(genome.map { UInt8(bitPattern: Int8(($0 / step).rounded())) }).base64EncodedString()
    }
    static func unpacked(_ text: String) -> [Float]? {
        let p = text.split(separator: " ")
        guard p.count == 2, let step = Float(p[0]), let d = Data(base64Encoded: String(p[1])), d.count == Minds.count else { return nil }
        return d.map { Float(Int8(bitPattern: $0)) * step }
    }
}

/// The houses, and what war has made of them. It outlives every battle.
package struct League: Codable, Equatable {
    package var houses: [House], battles = 0
    /// The house that won last, which fights again.
    package var champion: Int?

    package init() {
        let names = ["Rosalind", "Vesper", "Indigo", "Cobalt", "Cyane", "Viridian", "Citrine", "Ember"], hues: [Float] = [0.0, 0.13, 0.25, 0.37, 0.5, 0.62, 0.75, 0.94]
        houses = zip(names, hues).map { House(name: $0, hue: $1, genome: House.schooled[$0].flatMap(House.unpacked) ?? Minds.drilled(1)) }
    }
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        (houses, battles, champion) = (try c.decode([House].self, forKey: .houses), try c.decode(Int.self, forKey: .battles), try c.decodeIfPresent(Int.self, forKey: .champion))
        // Minds of another make than this build's cannot command: such a house begins again as it left school.
        let new = League()
        for i in houses.indices where houses[i].genome.count != Minds.count { houses[i].genome = new.houses.first { $0.name == houses[i].name }?.genome ?? new.houses[0].genome }
    }
    /// Who fights the next battle: the champion, and challengers whose colours are easily told from its own and each other's.
    package func contenders(_ seed: UInt32, sides: Int) -> [Int] {
        var dice = Dice(seed, 21), chosen = [champion ?? dice.below(houses.count)]
        while chosen.count < sides {
            func apart(_ i: Int) -> Float { chosen.map { let d = abs(houses[i].hue - houses[$0].hue); return min(d, 1 - d) }.min()! }
            let far = houses.indices.filter { !chosen.contains($0) && apart($0) >= (sides > 2 ? 0.2 : 0.3) }
            chosen.append(far.isEmpty ? houses.indices.filter { !chosen.contains($0) }.max { apart($0) < apart($1) }! : far[dice.below(far.count)])
        }
        return chosen
    }
    /// What a battle changes: the victor is champion, and whoever has lost `patience` in a row is succeeded by a child of the champion's.
    package mutating func settle(_ contenders: [Int], victor: Int, seed: UInt32, patience: Int = 4) {
        battles += 1
        champion = contenders[victor]
        var dice = Dice(seed, 22)
        for (i, h) in contenders.enumerated() {
            houses[h].fought += 1
            guard i != victor else { houses[h].won += 1; houses[h].lost = 0; continue }
            houses[h].lost += 1
            guard houses[h].lost >= patience else { continue }
            houses[h] = House(name: houses[h].name, hue: houses[h].hue, genome: houses[contenders[victor]].genome.map { $0 + 0.06 * dice.normal() }, line: houses[h].line + 1)
        }
    }
    /// What a lesson has made of house `h`, unless it has changed hands since.
    package mutating func taught(_ h: Int, line: Int, _ lesson: Lesson.Learnt) {
        guard houses[h].line == line else { return }
        houses[h].terms += lesson.terms
        if lesson.proved { houses[h].genome = lesson.genome }
        // A draft that does clearly worse was a wrong road.
        let done = lesson.proved || lesson.gain ?? 0 < -Lesson.clear
        (houses[h].draft, houses[h].drafted) = done ? (nil, 0) : (lesson.genome, lesson.gain == nil ? houses[h].drafted + lesson.terms : 0)
    }
}

/// A beaten house at the table with the minds that beat it. It works on a draft of its own minds, from one lesson to the next, and takes it up
/// only when it does clearly better against them: one battle says little, and a few dozen not much more.
package final class Lesson {
    /// `gain`: by how much the draft did better than the old minds, if it was tried.
    package struct Learnt { package var genome: [Float], terms: Int, gain: Float?, proved: Bool }
    /// Terms a draft has had before it is tried, the battles that takes, and how much better is clearly better.
    static let due = 20, battles = 60, clear: Float = 0.1
    private let house: House, school: School, master: [Float], seed: UInt32

    package init(_ house: House, master: [Float], seed: UInt32) {
        (self.house, self.master, self.seed) = (house, master, seed)
        school = School(house.draft ?? house.genome, seed: seed, master: master, holdsArms: true)
        school.pace = 0.012
    }
    /// Goes on until told to stop, and then tries the draft if that is due and there is time for `trying`; nil if there was none for anything.
    package func learn(threads: Int, until done: () -> Bool, trying: () -> Bool = { true }) -> Learnt? {
        while !done() { _ = school.term(pairs: 32, fields: 8, threads: threads) }
        guard school.generation > 0 else { return nil }
        guard house.drafted + school.generation >= Lesson.due, trying() else { return Learnt(genome: school.genome, terms: school.generation, gain: nil, proved: false) }
        func margin(_ genome: [Float]) -> Float { School.trial(genome, master, battles: Lesson.battles, seed: seed ^ 0x5EED, threads: threads).margin }
        let gain = margin(school.genome) - margin(house.genome)
        return Learnt(genome: school.genome, terms: school.generation, gain: gain, proved: gain > Lesson.clear)
    }
}
