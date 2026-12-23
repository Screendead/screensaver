// How the map comes out of the dark, a line at a time, and goes back: what is drawn of the ground is multiplied by this. Each level has a
// pen of its own, which runs along its lines from one side of the field to the other, white hot at its tip.
fragment float4 veilFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant Rules& r [[buffer(1)]], constant Tint& tint [[buffer(2)]],
                             texture2d<float> relief [[texture(0)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float k = round(relief.sample(ground, at / r.size).r / tint.interval);
    const float3 u = rand3(uint3(uint(k + 64), r.seed, 8)), w = rand3(uint3(uint(k + 64), r.seed, 9));
    const float2 way = turned(6.2831853 * u.x);
    const float s = dot(at / r.size - 0.5, way) / (abs(way.x) + abs(way.y)) + 0.5, wander = 0.05 * sin(at.y * 0.021 + 9 * w.x) * sin(at.x * 0.017 + 9 * w.y);
    // On from u.y of the way through the dawn, off from u.z of the way through the dusk.
    const float drawn = (v.dawn * 1.16 - 0.04 - 0.52 * u.y) / 0.5 - s - wander, left = s + wander + 0.06 - (v.dusk * 1.1 - 0.38 - 0.2 * u.z) / 0.42;
    const float on = min(drawn, v.dusk > 0 ? left : 1.0);
    const float tip = on > 0 ? exp(-on * 60) : 0;
    return float4(float3(on > 0 ? 1 + 14 * tip : 0), 1);
}
