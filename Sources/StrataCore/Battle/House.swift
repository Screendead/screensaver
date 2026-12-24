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
    /// How its generals have come to think of each kind of plan, by what came of it; its enemies know it too.
    package var habits = [Float](repeating: 0, count: Idea.Kind.allCases.count)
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
    /// What a battle changes: the victor is champion, and whoever has lost `patience` in a row is succeeded by a child of the champion's. It
    /// has the champion's minds, a little mistaken, but its own house's arms: else in time all eight would bring one army.
    package mutating func settle(_ contenders: [Int], victor: Int, seed: UInt32, patience: Int = 4, plans: [Int?] = []) {
        battles += 1
        champion = contenders[victor]
        for (i, k) in zip(contenders, plans) { if let k { houses[i].habits[k] = min(max(houses[i].habits[k] * 0.95 + (i == champion ? 0.02 : -0.015), -0.06), 0.06) } }
        var dice = Dice(seed, 22)
        for (i, h) in contenders.enumerated() {
            houses[h].fought += 1
            guard i != victor else { houses[h].won += 1; houses[h].lost = 0; continue }
            houses[h].lost += 1
            guard houses[h].lost >= patience else { continue }
            var child = houses[contenders[victor]].genome.map { $0 + 0.06 * dice.normal() }
            child.replaceSubrange(Minds.arms, with: houses[h].genome[Minds.arms])
            houses[h] = House(name: houses[h].name, hue: houses[h].hue, genome: child, line: houses[h].line + 1)
        }
    }
    /// What a sitting has made of house `h`, unless it has changed hands since.
    package mutating func taught(_ h: Int, line: Int, _ sitting: Lesson.Sitting) {
        if houses[h].line == line { houses[h].learn(sitting) }
    }
}

extension House {
    mutating func learn(_ s: Lesson.Sitting) {
        terms += s.terms
        if s.proved { genome = s.genome }
        // A draft that does clearly worse was a wrong road.
        let done = s.proved || s.gain ?? 0 < -Lesson.clear
        (draft, drafted) = done ? (nil, 0) : (s.genome, s.gain == nil ? drafted + s.terms : 0)
    }
}

/// A beaten house at the table with the minds that beat it, for as long as the next battle lasts. It works on a draft of its own, and takes it up only
/// when it does better against them in a hundred battles: one says little, and a few dozen not much more. For the same reason it asks only what few
/// numbers decide, and leaves the rest of its minds to its children: a thousand battles, spread over four thousand weights, teach none of them anything.
package final class Lesson {
    /// `gain`: by how much the draft did better than the old minds, if it was tried.
    package struct Sitting { package var genome: [Float], terms: Int, gain: Float?, proved: Bool }
    /// Terms a draft has had before it is tried, the battles that takes, and how much better or worse is not mere luck. Lessons have paid whenever they
    /// were measured, so a draft needs no more than a likely gain.
    static let due = 20, battles = 100, clear: Float = 0.04
    /// The weights a lesson is about, and how far a house's arms may go from what it is known for.
    static let about = Array(Minds.arms) + Array(Minds.likings), leeway: Float = 0.6

    private var house: House, school: School
    private let master: [Float], seed: UInt32

    package init(_ house: House, master: [Float], seed: UInt32) {
        (self.house, self.master, self.seed) = (house, master, seed)
        school = Lesson.school(house, master, seed)
    }
    private static func school(_ house: House, _ master: [Float], _ seed: UInt32) -> School {
        let s = School(house.draft ?? house.genome, seed: seed &+ UInt32(house.terms), master: master, bent: Bent.of[house.name], leeway: leeway, only: about)
        (s.spread, s.pace) = (0.4, 0.06)
        return s
    }

    /// Goes on from the last sitting until told to stop, and then tries the draft if that is due and there is time for `trying`; nil if there was none for anything.
    package func learn(threads: Int, until done: () -> Bool, trying: () -> Bool = { true }) -> Sitting? {
        var s = Sitting(genome: [], terms: 0, gain: nil, proved: false)
        while !done() {
            _ = school.term(pairs: 32, fields: 8, threads: threads)
            s.terms += 1
        }
        guard s.terms > 0 else { return nil }
        s.genome = school.genome
        if house.drafted + s.terms >= Lesson.due, trying() {
            func margin(_ genome: [Float]) -> Float { School.trial(genome, master, battles: Lesson.battles, seed: seed ^ UInt32(house.terms), threads: threads).margin }
            let gain = margin(s.genome) - margin(house.genome)
            (s.gain, s.proved) = (gain, gain > Lesson.clear)
        }
        house.learn(s)
        if house.draft == nil, !s.proved { school = Lesson.school(house, master, seed) }
        return s
    }
}
