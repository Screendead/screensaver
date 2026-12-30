import simd

/// A pigment. Its tones are linear Display P3, in whites: in shadow, half lit, lit and burning. Shadows slide to the neighbouring, deeper hue.
package enum Hue: Int, CaseIterable {
    case yellow, orange, red, pink, magenta, violet, blue, cyan, green

    package var tones: [SIMD3<Float>] {
        switch self {
        case .yellow: return [[0.22, 0.05, 0], [0.95, 0.42, 0], [1.50, 1.08, 0], [4, 2.7, 0.05]]
        case .orange: return [[0.17, 0.01, 0.02], [0.85, 0.10, 0.01], [1.60, 0.42, 0], [4, 1, 0]]
        case .red: return [[0.12, 0, 0.04], [0.65, 0.01, 0.06], [1.60, 0.06, 0.05], [4, 0.25, 0.10]]
        case .pink: return [[0.11, 0, 0.10], [0.65, 0.01, 0.35], [1.60, 0.05, 0.62], [4, 0.15, 1.5]]
        case .magenta: return [[0.07, 0, 0.14], [0.45, 0.01, 0.55], [1.45, 0.04, 1.35], [3.6, 0.15, 3.4]]
        case .violet: return [[0.03, 0, 0.17], [0.20, 0.01, 0.75], [0.68, 0.07, 1.70], [1.7, 0.2, 4]]
        case .blue: return [[0.01, 0, 0.17], [0.02, 0.05, 0.80], [0.03, 0.26, 1.80], [0.1, 0.8, 4]]
        case .cyan: return [[0, 0.03, 0.17], [0, 0.28, 0.75], [0, 1.15, 1.45], [0.1, 3.2, 4]]
        case .green: return [[0, 0.06, 0.06], [0.01, 0.45, 0.16], [0.12, 1.45, 0.16], [0.4, 4, 0.4]]
        }
    }
    /// The hue its shadows lean to, which some of its grains are half stained with.
    var deeper: Hue {
        switch self {
        case .yellow: return .orange
        case .orange: return .red
        case .red: return .pink
        case .pink: return .magenta
        case .magenta: return .violet
        case .violet: return .blue
        case .blue: return .violet
        case .cyan: return .blue
        case .green: return .cyan
        }
    }
    /// The two ramps a ball of it is drawn with.
    package var inks: [SIMD3<Float>] { tones + zip(tones, deeper.tones).map { $0 * 0.55 + $1 * 0.45 } }
}
