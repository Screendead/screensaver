// How lit the dust is at each place in the air: by a lamp high on one side, and a dimmer one behind on the other.

// The shadows clumps throw on one another. What a place sees of itself on its way to the lamp is shade's affair, below; what lies beyond clear air is
// another clump, and keeps nearly all the light from it, however far off. Told apart like that, a cloud's own body stays bright, and a shadow has lit dust
// beside it to stand out from. The way to the lamp is a cone, looked along through ever coarser copies of the dust: so a shadow is sharp close behind
// what casts it and softer the further it falls, as from a lamp of some size.
// veil: how much light each cell keeps back, at half the air's size and at three sizes below. cast: how much of the light the shadows leave, at half.
constexpr sampler cone(filter::linear, mip_filter::linear, address::clamp_to_edge);

kernel void thicken(texture3d<float> dust [[texture(0)]], texture3d<float, access::write> veil [[texture(1)]], uint3 id [[thread_position_in_grid]]) {
    float s = 0;
    // Rays and stray dust cast none, or the lower rays of a burst would lose their flash.
    for (uint i = 0; i < 8; i++) { const float a = dust.read(id * 2 + uint3(i & 1, i >> 1 & 1, i >> 2)).r; s += max(a - 0.25, 0.0) / (1 + 0.45 * a); }
    veil.write(s / 8, id);
}
kernel void halve(texture3d<float> finer [[texture(0)]], texture3d<float, access::write> veil [[texture(1)]], uint3 id [[thread_position_in_grid]]) {
    veil.write(finer.sample(smooth3, (float3(id) + 0.5) / float3(veil.get_width(), veil.get_height(), veil.get_depth()), level(0)), id);
}
kernel void shadow(texture3d<float> veil [[texture(0)]], texture3d<float, access::write> cast [[texture(1)]], constant Moment& m [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    const float3 p = float3(id) * 2 + 1, d = m.lamp.xyz, way = select(p, float3(GRID) - p, d > 0) / max(abs(d), 1e-4);
    const float end = min(way.x, min(way.y, way.z));
    float kept = 0, clear = 0;
    // The last step ends with the box, so that it comes in little by little.
    for (float a = 1, b; a < end; a = b) {
        const float w = max(1.5, a * 0.1), far = min(a + w, end), o = veil.sample(cone, (p + d * (a + far) / 2) / float3(GRID), level(log2(w / 2))).r;
        b = a + w;
        clear += (1 - smoothstep(0.0, 0.5, o)) * (far - a);
        kept += o * smoothstep(4.0, 8.0, clear) * (far - a);
    }
    cast.write(mix(0.05, 1.0, exp(-40 * kept)), id);
}

// How much dust lies between a cell and a lamp.
static inline float shade(texture3d<float> dust, float3 p, float3 d) {
    float s = 0, t = 0.8, w = 1;
    for (int i = 0; i < 9; i++) { const float a = dust.sample(smooth3, (p + d * t) / float3(GRID), level(0)).r; s += a / (1 + 0.45 * a) * w; w *= 1.32; t += w; }
    return s;
}
kernel void illumine(texture3d<float> dust [[texture(0)]], texture3d<float> cast [[texture(1)]], texture3d<float, access::write> light [[texture(2)]], constant Moment& m [[buffer(0)]],
                     uint3 id [[thread_position_in_grid]]) {
    const float3 p = float3(id) + 0.5, G = float3(GRID), q = p / G, e = float3(1.5, 0, 0), L = m.lamp.xyz, B = m.behind.xyz;
    const float here = dust.sample(smooth3, q, level(0)).r;
    const float lamp = exp(-0.42 * shade(dust, p, L)), behind = exp(-0.5 * shade(dust, p, B));
    // The slope of the cloud, on top of the shadow, gives billows their folds.
    const float3 n = float3(dust.sample(smooth3, q - e / G, level(0)).r - dust.sample(smooth3, q + e / G, level(0)).r,
                            dust.sample(smooth3, q - e.yxy / G, level(0)).r - dust.sample(smooth3, q + e.yxy / G, level(0)).r,
                            dust.sample(smooth3, q - e.yyx / G, level(0)).r - dust.sample(smooth3, q + e.yyx / G, level(0)).r);
    const float l = length(n), firm = l / (l + 0.25 * here + 0.05);
    const float lit = 2 * lamp * mix(0.85, 0.55 + 0.5 * dot(n, L) / (l + 0.02), firm) + 0.5 * behind * mix(0.6, max(dot(n, B) / (l + 0.02), 0.0), firm);
    light.write(lit * cast.sample(smooth3, q, level(0)).r, id);
}
