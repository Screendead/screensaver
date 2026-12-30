import simd

/// A pigment: a place on a wheel of ten neons, or anywhere between two of them, so that there is no end of them and none is dull.
package struct Hue: Equatable, CustomStringConvertible {
    package let at: Double
    package init(_ at: Double) { self.at = at - 10 * (at / 10).rounded(.down) }

    private static let names = ["yellow", "orange", "red", "pink", "magenta", "violet", "blue", "cyan", "green", "lime"]
    /// Linear Display P3, in whites: in shadow, half lit, lit and burning. Shadows slide to the neighbouring, deeper hue.
    private static let neons: [[SIMD3<Float>]] = [
        [[0.22, 0.05, 0], [0.95, 0.42, 0], [1.50, 1.08, 0], [4, 2.7, 0.05]],
        [[0.17, 0.01, 0.02], [0.85, 0.10, 0.01], [1.60, 0.42, 0], [4, 1, 0]],
        [[0.12, 0, 0.04], [0.65, 0.01, 0.06], [1.60, 0.06, 0.05], [4, 0.25, 0.10]],
        [[0.11, 0, 0.10], [0.65, 0.01, 0.35], [1.60, 0.05, 0.62], [4, 0.15, 1.5]],
        [[0.07, 0, 0.14], [0.45, 0.01, 0.55], [1.45, 0.04, 1.35], [3.6, 0.15, 3.4]],
        [[0.03, 0, 0.17], [0.20, 0.01, 0.75], [0.68, 0.07, 1.70], [1.7, 0.2, 4]],
        [[0.01, 0, 0.17], [0.02, 0.05, 0.80], [0.03, 0.26, 1.80], [0.1, 0.8, 4]],
        [[0, 0.03, 0.17], [0, 0.28, 0.75], [0, 1.15, 1.45], [0.1, 3.2, 4]],
        [[0, 0.06, 0.06], [0, 0.45, 0.12], [0.02, 1.45, 0.16], [0.2, 4, 0.4]],
        [[0, 0.07, 0.03], [0.16, 0.55, 0], [0.62, 1.50, 0], [1.8, 4, 0.05]]]

    package var description: String { Hue.names[Int(at.rounded()) % 10] }
    package var tones: [SIMD3<Float>] { (0..<4).map(tone) }
    private func tone(_ k: Int) -> SIMD3<Float> {
        let i = Int(at), a = Hue.neons[i][k]
        return a + (Hue.neons[(i + 1) % 10][k] - a) * Float(at - Double(i))
    }
    /// The hue its shadows lean to, which some of its grains are half stained with.
    private var deeper: Hue { at < 5.5 || at > 9.5 ? Hue(at + 1) : at < 6.5 ? Hue(5) : Hue(at - 1) }
    /// The two ramps a ball of it is drawn with.
    package var inks: [SIMD3<Float>] { tones + zip(tones, deeper.tones).map { $0 * 0.55 + $1 * 0.45 } }

    /// How far round the wheel another is, 5 at the most.
    package func away(from h: Hue) -> Double { let d = abs(at - h.at); return min(d, 10 - d) }
    /// Whether specks of the two among one another still look like neon from afar, and not like mud: opaque as they are, the eye adds them up.
    package func livens(_ h: Hue) -> Bool {
        let sum = tone(2) + h.tone(2), pure = 1 - sum.min() / sum.max(), green = abs(at - 8.6) < 1.1, other = green ? h : self
        // Green among red or orange is brown, and among violet a pale grey.
        if green || abs(h.at - 8.6) < 1.1, 0.6...5.9 ~= other.at { return false }
        // What leans to blue may be the palest and still look like light; what leans to red looks like dust sooner, and what leans to green soonest.
        return away(from: h) > 0.8 && pure > (sum.z == sum.max() ? 0.6 : sum.y == sum.max() ? 0.85 : 0.75)
    }
}
