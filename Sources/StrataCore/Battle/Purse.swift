import Foundation

/// What war costs in an age, in its own money at its own prices: what it takes to put back whatever is lost, a man with his arms, his mount and his training among it, and to fire whatever is fired.
/// Near the Levant about 1250 BC; Rome; England about 1415; Britain in 1810 and in 1917; the United States in 1944, in 1991 and in 2024. Ships, aircraft, tanks and missiles since 1800 are mostly
/// from official or published figures; the first three ages, and small things in all of them, are estimates.
struct Purse {
    /// What the money is called, if it has no sign that everybody knows, and its sign.
    let coin: String, sign: String
    /// One of each sort of troops, by its slot: a man, or the whole piece where a crew is counted as one; and once that it fires, with each of its `rounds`.
    let troops: [Double], shots: [Double]
    let craft: [Craft: Double]
    /// By their place among the navy's rigs; one round of each kind of gun; and an aircraft that flies from a deck.
    let ships: [Double], guns: [Gun.Kind: Double], wing: Double
    /// A bomb, a guided one, a missile against aircraft, a round of the guns that shoot at them, a rocket, and what an engine throws that no troops of the age have.
    var bomb = 0.0, guided = 0.0, dart = 0.0, flak = 0.0, rocket = 0.0, stone = 0.0

    static let of: [Purse] = Era.allCases.map { era in
        switch era {
        case .bronze: return Purse(
            coin: "Shekels", sign: "", troops: [15, 25, 15, 300, 40, 5, 10], shots: [0, 0, 0.01, 0.01, 0.01, 0.001, 0],
            craft: [.ladder: 2, .ram: 100, .siegeTower: 300, .onager: 60, .ballista: 60], ships: [540, 1200], guns: [.arrows: 0.05], wing: 0)
        case .antiquity: return Purse(
            coin: "Denarii", sign: "", troops: [250, 300, 150, 500, 6000, 2000, 1500, 60, 250], shots: [0, 0, 0.1, 0, 0.1, 0.5, 0.2, 0.02, 0],
            craft: [.ladder: 10, .ram: 1000, .siegeTower: 10000, .onager: 1500, .ballista: 2000], ships: [9000, 20000], guns: [.arrows: 0.5], wing: 0)
        case .medieval: return Purse(
            coin: "", sign: "£", troops: [10, 1.5, 1.5, 2, 50, 60, 80, 6], shots: [0, 0, 0.002, 0.002, 0, 0.025, 0.5, 0.002],
            craft: [.ladder: 0.1, .ram: 5, .siegeTower: 40, .trebuchet: 60, .bombard: 80, .onager: 20, .ballista: 5], ships: [300, 100], guns: [.arrows: 0.02], wing: 0)
        case .powder: return Purse(
            coin: "", sign: "£", troops: [25, 25, 70, 400, 30, 30], shots: [0, 0.005, 0, 0.25, 0.005, 0],
            craft: [.ladder: 1, .mortar: 200, .bombard: 300, .fieldGun: 400], ships: [57000, 100000, 33000, 5000], guns: [.broadside: 0.8], wing: 0, rocket: 1, stone: 1)
        case .greatWar: return Purse(
            coin: "", sign: "£", troops: [65, 78, 5000, 2500, 60, 70, 65], shots: [0.00625, 0.00625, 1.5, 4, 1, 0.00625, 0],
            craft: [.balloon: 500, .biplane: 1950, .flak: 1500], ships: [1_900_000, 2_000_000, 350_000, 150_000], guns: [.turret: 60, .quick: 4, .torpedo: 1000], wing: 0, bomb: 5, flak: 1.5, rocket: 1)
        case .worldWar: return Purse(
            coin: "", sign: "$", troops: [1500, 1700, 9000, 48000, 83000, 10000, 8500, 12000, 1700, 2500], shots: [0.05, 0.05, 8, 12, 25, 0.05, 20, 25, 0.05, 0],
            craft: [.fighter: 51572, .diveBomber: 88000, .heavyBomber: 204_370, .transport: 88574, .flak: 50000, .jeep: 1000, .truck: 3700, .halftrack: 10000],
            ships: [73_000_000, 100_000_000, 40_000_000, 6_000_000, 5_000_000], guns: [.turret: 600, .quick: 40, .torpedo: 10000, .flak: 40], wing: 70000, bomb: 100, flak: 30, rocket: 25)
        case .jets: return Purse(
            coin: "", sign: "$", troops: [40000, 45000, 2_900_000, 1_100_000, 300_000, 1_500_000, 2_500_000, 45000, 150_000], shots: [0.25, 15000, 2000, 20, 1, 700, 9000, 0.25, 0],
            craft: [.liftHelicopter: 6_000_000, .gunship: 14_500_000, .jet: 18_800_000, .strikeJet: 31_100_000, .strategicBomber: 54_000_000, .flak: 10_000_000, .jeep: 60000, .truck: 60000],
            ships: [4_100_000_000, 790_000_000, 250_000_000, 800_000_000], guns: [.quick: 1000, .torpedo: 1_460_000, .missile: 475_000, .shield: 400_000, .flak: 30], wing: 30_000_000, bomb: 500, guided: 9000, dart: 70600, flak: 30, rocket: 9000)
        case .drones: return Purse(
            coin: "", sign: "$", troops: [60000, 70000, 10_600_000, 4_500_000, 9_000_000, 65000, 25000], shots: [0.6, 450, 9000, 100, 3400, 0.6, 0],
            craft: [.quadcopter: 450, .loiterer: 35000, .spyDrone: 100_000, .strikeJet: 82_500_000, .liftHelicopter: 20_000_000, .flak: 7_500_000, .jeep: 1_500_000, .truck: 80000, .robot: 25000],
            ships: [2_200_000_000, 1_000_000_000, 250_000, 350_000_000], guns: [.quick: 2000, .missile: 2_194_000, .shield: 1_795_000, .flak: 100], wing: 0, bomb: 500, guided: 30000, dart: 500_000, flak: 100, rocket: 500)
        }
    }
    static subscript(e: Era) -> Purse { of[e.number] }

    /// As much as can be read at a glance and still be seen to run: every coin below a hundred thousand, and four figures above that.
    func said(_ x: Double) -> String {
        if x < 99_999.5 {
            let n = Int(x.rounded())
            return sign + (n < 1000 ? "\(n)" : "\(n / 1000)," + String(String(n % 1000 + 1000).dropFirst()))
        }
        var y = x, unit = ""
        for u in ["K", "M", "B", "T"] where y >= 999.95 || unit.isEmpty { (y, unit) = (y / 1000, u) }
        return sign + String(format: y < 9.9995 ? "%.3f" : y < 99.995 ? "%.2f" : "%.1f", y) + unit
    }
}
