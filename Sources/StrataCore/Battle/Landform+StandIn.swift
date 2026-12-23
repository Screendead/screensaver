import simd

// TODO: goes when Field makes each landform itself.
extension Landform {
    package var title: String { rawValue.capitalized }
}
extension Field {
    package init(seed: UInt32, size: SIMD2<Int>, landform: Landform?) { self.init(seed: seed, size: size) }
}
