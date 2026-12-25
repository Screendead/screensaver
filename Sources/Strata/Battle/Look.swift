import Metal
import simd
import StrataCore

/// How one display looks at a fight (Shaders/Battle/Look.metal).
struct Look {
    var center: SIMD2<Float>, span: SIMD2<Float>, out: SIMD2<Float>
    var line: Float, part: Float, time: Float, dawn: Float, dusk: Float, headroom: Float
    var encoded: UInt32, n: UInt32, rate: Float, optic: UInt32, sun: Float, metre: Float, sunward = SIMD2<Float>(0.6, 0.8), warm: Float = 0
}

extension Look {
    /// The whole of a field `size` units across and down, or `fixed`, a middle and a width, over the whole of `out`. `metre`: units in one.
    init(_ fight: any Fight, field size: SIMD2<Float>, part: Float, into out: MTLTexture, headroom: Float, optic: Optic, dawn: Float, dusk: Float, metre: Float = 2.5, fixed: (SIMD2<Double>, Double)? = nil) {
        let shape = Double(out.width) / Double(out.height), field = SIMD2<Double>(size), (middle, across) = fixed ?? (field / 2, min(field.x, field.y * shape) * 0.985)
        center = SIMD2<Float>(middle)
        span = SIMD2(Float(across), Float(across / shape))
        self.out = SIMD2<Float>(out.size)
        line = max(1.25 * Float(out.width) / 1728, 1)
        (self.part, self.dawn, self.dusk, self.headroom, self.metre) = (part, dawn, dusk, headroom, metre)
        time = fight.seconds + part / fight.pace
        (encoded, n, rate, self.optic, sun) = (out.pixelFormat == .rgba16Float ? 0 : 1, UInt32(fight.n), fight.pace, optic.number, fight.sun)
        if optic == .satellite, fight is Battle { sun = Look.low(fight.sun, under: fight.engagement.action == .streets ? 0.40 : fight.engagement.action == .siege ? 0.40 : 0.34) }
        // Not in the open battle of powder, which is as it was passed.
        if optic == .thermal, !(fight.engagement.era.passed && fight.engagement.action == .battle) { warm = simd_smoothstep(0.25, 0.5, sun) }
        // Between houses of five floors a low sun reaches nothing: over a city the camera's stands high enough to light one side of a street.
        if optic == .satellite, fight is Battle, fight.engagement.action == .streets, sun > 0 { sun = 0.44 + 0.3 * sun }
    }
    /// In a city the sun looks along the streets, a little askew: one way of them lies in the light, and the houses' shadows fall into the yards.
    mutating func turn(along way: SIMD2<Float>) {
        let ways = [way, -way, SIMD2(-way.y, way.x), SIMD2(way.y, -way.x)], to = ways.max { simd_dot($0, SIMD2(0.6, 0.8)) < simd_dot($1, SIMD2(0.6, 0.8)) }!
        sunward = simd_normalize(to * 0.955 + SIMD2(-to.y, to.x) * 0.295)
    }
    /// For the camera the sun over the land never climbs far: what is seen from straight above is flat but for its shadows. Low as it is, it stays where it was.
    private static func low(_ sun: Float, under top: Float) -> Float { sun < 0.2 ? sun : 0.2 + (top - 0.2) * (1 - exp((0.2 - sun) / (top - 0.2))) }
}
