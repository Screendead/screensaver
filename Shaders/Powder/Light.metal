// How lit the dust is at each place in the air: by a lamp high on one side, and a dimmer one behind on the other. A clump throws its shadow on all that
// lies behind it, however far. Nearby the dust itself is looked at; beyond REACH cells ever coarser copies of it are, along a cone that widens towards
// the lamp, so that a shadow is sharp close behind what casts it and softer the further it falls, as from a lamp of some size.
// veil: how much light each cell keeps back, at half the air's size and at three sizes below. cast: how much of either lamp's light gets past all that is
// further off than REACH, at half the air's size.
constant float REACH = 10.7, DARK = 4;                      // DARK: how much a cell full of dust keeps back of what crosses it
constexpr sampler cone(filter::linear, mip_filter::linear, address::clamp_to_edge);

kernel void thicken(texture3d<float> dust [[texture(0)]], texture3d<float, access::write> veil [[texture(1)]], uint3 id [[thread_position_in_grid]]) {
    float s = 0;
    // Rays and stray dust let the light pass, or the lower rays of a burst would lose their flash.
    for (uint i = 0; i < 8; i++) { const float a = dust.read(id * 2 + uint3(i & 1, i >> 1 & 1, i >> 2)).r; s += max(a - 0.15, 0.0) / (1 + 0.45 * a); }
    veil.write(s / 8, id);
}
kernel void halve(texture3d<float> finer [[texture(0)]], texture3d<float, access::write> veil [[texture(1)]], uint3 id [[thread_position_in_grid]]) {
    veil.write(finer.sample(smooth3, (float3(id) + 0.5) / float3(veil.get_width(), veil.get_height(), veil.get_depth()), level(0)), id);
}

static inline float beyond(texture3d<float> veil, float3 p, float3 d) {
    // The last step ends with the box, so that it comes in little by little.
    const float3 way = select(p, float3(GRID) - p, d > 0) / max(abs(d), 1e-4);
    const float end = min(way.x, min(way.y, way.z));
    float s = 0;
    for (float a = REACH; a < end; a *= 1.15) {
        const float b = min(a * 1.15, end);
        s += veil.sample(cone, (p + d * (a + b) / 2) / float3(GRID), level(log2(a * 0.15 / 2))).r * (b - a);
    }
    return mix(0.15, 1.0, exp(-DARK * s));
}
kernel void shadow(texture3d<float> veil [[texture(0)]], texture3d<float, access::write> cast [[texture(1)]], constant Moment& m [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    const float3 p = float3(id) * 2 + 1;
    cast.write(float4(beyond(veil, p, m.lamp.xyz), beyond(veil, p, m.behind.xyz), 0, 0), id);
}

// How much dust lies between a cell and REACH. It keeps back little where a cloud shades itself, so that its body stays bright.
static inline float shade(texture3d<float> dust, float3 p, float3 d, float self) {
    float s = 0, t = 0.8, w = 1;
    for (int i = 0; i < 5; i++) {
        const float a = dust.sample(smooth3, (p + d * t) / float3(GRID), level(0)).r;
        s += a / (1 + 0.45 * a) * w * mix(self, DARK, smoothstep(5.0, 11.0, t));
        w *= 1.32;
        t += w;
    }
    return s;
}
kernel void illumine(texture3d<float> dust [[texture(0)]], texture3d<float> cast [[texture(1)]], texture3d<float, access::write> light [[texture(2)]], constant Moment& m [[buffer(0)]],
                     uint3 id [[thread_position_in_grid]]) {
    const float3 p = float3(id) + 0.5, G = float3(GRID), q = p / G, e = float3(1.5, 0, 0), L = m.lamp.xyz, B = m.behind.xyz;
    const float here = dust.sample(smooth3, q, level(0)).r;
    const float2 past = cast.sample(smooth3, q, level(0)).rg;
    const float lamp = exp(-shade(dust, p, L, 0.42)) * past.x, behind = exp(-shade(dust, p, B, 0.5)) * past.y;
    // The slope of the cloud, on top of the shadow, gives billows their folds.
    const float3 n = float3(dust.sample(smooth3, q - e / G, level(0)).r - dust.sample(smooth3, q + e / G, level(0)).r,
                            dust.sample(smooth3, q - e.yxy / G, level(0)).r - dust.sample(smooth3, q + e.yxy / G, level(0)).r,
                            dust.sample(smooth3, q - e.yyx / G, level(0)).r - dust.sample(smooth3, q + e.yyx / G, level(0)).r);
    const float l = length(n), firm = l / (l + 0.25 * here + 0.05);
    light.write(1.2 * lamp * mix(0.85, 0.55 + 0.5 * dot(n, L) / (l + 0.02), firm) + 0.5 * behind * mix(0.6, max(dot(n, B) / (l + 0.02), 0.0), firm), id);
}
