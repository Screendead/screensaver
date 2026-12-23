import Foundation
import simd

/// One of the houses that go to war: a colour, and the minds that command under it, inherited with errors.
package struct House: Codable, Equatable {
    package var name: String
    /// Its place on the neon ramp, 0 to 1.
    package var hue: Float
    /// The weights of its commanders' networks.
    package var genome: [Float]
    /// How many times its line has been replaced by a rival's child; battles fought and won since.
    package var line = 0, fought = 0, won = 0

    /// Its neon, in linear light: hot pink, magenta, violet, electric blue, cyan, mint, lime, yellow, orange.
    package var ink: SIMD4<Float> {
        let ramp: [(Float, SIMD3<Float>)] = [(0, SIMD3(1, 0.02, 0.38)), (0.12, SIMD3(1, 0, 0.85)), (0.25, SIMD3(0.45, 0.05, 1)), (0.37, SIMD3(0.05, 0.30, 1)), (0.5, SIMD3(0, 0.85, 1)),
                                             (0.62, SIMD3(0, 1, 0.42)), (0.75, SIMD3(0.45, 1, 0)), (0.86, SIMD3(1, 0.80, 0)), (0.94, SIMD3(1, 0.30, 0)), (1, SIMD3(1, 0.02, 0.38))]
        let h = hue - hue.rounded(.down), i = ramp.firstIndex { $0.0 > h } ?? ramp.count - 1, a = ramp[i - 1], b = ramp[i]
        return SIMD4(simd_mix(a.1, b.1, SIMD3(repeating: (h - a.0) / (b.0 - a.0))), 1)
    }
}

/// The houses, and what war has made of them. It outlives every battle.
package struct League: Codable, Equatable {
    package var houses: [House], battles = 0
    /// The house that won last, which fights again.
    package var champion: Int?

    package init() {
        let names = ["Rosalind", "Vesper", "Indigo", "Cobalt", "Cyane", "Viridian", "Citrine", "Ember"], hues: [Float] = [0.0, 0.13, 0.25, 0.37, 0.5, 0.62, 0.75, 0.94]
        houses = zip(names, hues).enumerated().map { House(name: $1.0, hue: $1.1, genome: Minds.drilled(UInt32($0) + 1)) }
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
    /// What a battle changes: the victor is champion.
    package mutating func settle(_ contenders: [Int], victor: Int, seed: UInt32) {
        battles += 1
        for (i, h) in contenders.enumerated() { houses[h].fought += 1; if i == victor { houses[h].won += 1 } }
        champion = contenders[victor]
    }
}
