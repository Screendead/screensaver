// How lit the dust is at each place in the air: a lamp high on the left, and a dimmer one behind on the right.
constant float3 LAMP = float3(-0.52, 0.74, 0.42), BEHIND = float3(0.80, 0.05, -0.60);

// How much dust lies between a cell and a lamp.
static inline float shade(texture3d<float> dust, float3 p, float3 d) {
    float s = 0, t = 0.8, w = 1;
    for (int i = 0; i < 9; i++) { const float a = dust.sample(smooth3, (p + d * t) / float3(GRID), level(0)).r; s += a / (1 + 0.45 * a) * w; w *= 1.32; t += w; }
    return s;
}
kernel void illumine(texture3d<float> dust [[texture(0)]], texture3d<float, access::write> light [[texture(1)]], uint3 id [[thread_position_in_grid]]) {
    const float3 p = float3(id) + 0.5, G = float3(GRID), q = p / G, e = float3(1.5, 0, 0), L = normalize(LAMP), B = normalize(BEHIND);
    const float here = dust.sample(smooth3, q, level(0)).r;
    const float lamp = exp(-0.42 * shade(dust, p, L)), behind = exp(-0.5 * shade(dust, p, B));
    // The slope of the cloud, on top of the shadow, gives billows their folds.
    const float3 n = float3(dust.sample(smooth3, q - e / G, level(0)).r - dust.sample(smooth3, q + e / G, level(0)).r,
                            dust.sample(smooth3, q - e.yxy / G, level(0)).r - dust.sample(smooth3, q + e.yxy / G, level(0)).r,
                            dust.sample(smooth3, q - e.yyx / G, level(0)).r - dust.sample(smooth3, q + e.yyx / G, level(0)).r);
    const float l = length(n), firm = l / (l + 0.25 * here + 0.05);
    light.write(1.2 * lamp * mix(0.85, 0.55 + 0.5 * dot(n, L) / (l + 0.02), firm) + 0.5 * behind * mix(0.6, max(dot(n, B) / (l + 0.02), 0.0), firm), id);
}
