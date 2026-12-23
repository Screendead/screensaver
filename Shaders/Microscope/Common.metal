// What a culture shows of itself, one texel a grid cell:
//   body: r matter, g dense matter, b signal x matter (signal -1 at rest to 1 firing), a a third kind of matter
//   tone: x the colour gene, y whether there is matter near, z broth
struct View {
    float2 center;      // grid cells
    float2 span;        // grid cells across the picture
    float2 grid;        // the world, which wraps
    float2 out;         // picture pixels
    float time;         // seconds of life
    float line;         // line width in picture pixels
    float skin, core, organ; // the levels of matter, dense matter and the third kind that lines follow (organ 0: none)
    float fill, lit;    // brightness of the flat fill at rest and firing, linear
    float firing;       // the signal that shows as firing
    float food;         // brightness of a grain of broth
    float swirl;        // speed of the water's eddies, in grid cells a tick
    float fade;         // 1 in full light, 0 between slides
    uint encoded;       // the target holds sRGB-encoded numbers, not linear light
    uint seed;
};

static inline uint3 pcg3(uint3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    return v;
}
static inline float unit(uint v) { return float(v >> 8) * (1.0 / 16777216.0); }
static inline float3 rand3(uint3 v) { uint3 r = pcg3(v); return float3(unit(r.x), unit(r.y), unit(r.z)); }
// Two independent normals.
static inline float2 gauss2(uint3 v) {
    float3 r = rand3(v);
    return sqrt(-2.0 * log(max(r.x, 1e-7))) * float2(cos(6.2831853 * r.y), sin(6.2831853 * r.y));
}
// A stream of random numbers from one seed.
struct Dice {
    uint a, b, k;
    Dice(uint x, uint y) : a(x), b(y), k(0) {}
    float uniform() { return rand3(uint3(a, b, k++)).x; }
    float normal() { return gauss2(uint3(a, b, k++)).x; }
    float4 normal4() { float2 u = gauss2(uint3(a, b, k++)), v = gauss2(uint3(a, b, k++)); return float4(u, v); }
    float3 normal3() { return normal4().xyz; }
};

constexpr sampler wrap(filter::linear, mip_filter::linear, address::repeat);

// Cubic B-spline in four bilinear taps: C2, so its slopes show no grid at any magnification.
static inline float4 cubic(texture2d<float> t, sampler s, float2 uv, float lod = 0) {
    float2 n = float2(t.get_width(uint(lod)), t.get_height(uint(lod)));
    float2 p = uv * n - 0.5, i = floor(p), f = p - i;
    float2 w0 = (1 - f) * (1 - f) * (1 - f) / 6, w1 = (4 - 6 * f * f + 3 * f * f * f) / 6;
    float2 w3 = f * f * f / 6, w2 = 1 - w0 - w1 - w3;
    float2 g0 = w0 + w1, g1 = w2 + w3;
    float2 a = (i - 0.5 + w1 / g0) / n, b = (i + 1.5 + w3 / g1) / n;
    float4 r = g0.y * (g0.x * t.sample(s, float2(a.x, a.y), level(lod)) + g1.x * t.sample(s, float2(b.x, a.y), level(lod)));
    return r + g1.y * (g0.x * t.sample(s, float2(a.x, b.y), level(lod)) + g1.x * t.sample(s, float2(b.x, b.y), level(lod)));
}

// A lineage's neon from its neutral gene g (any real; the ramp is a loop, so drift never jumps): hot pink, magenta, violet,
// electric blue, cyan, mint, lime, yellow, orange. Linear light. Hot pink holds a flat stretch, so orange turns pink without
// lingering on red.
static inline float3 lineageColor(float g) {
    const float3 neon[11] = { float3(1.00, 0.02, 0.38), float3(1.00, 0.02, 0.38), float3(1.00, 0.00, 0.85), float3(0.42, 0.03, 1.00), float3(0.05, 0.28, 1.00), float3(0.00, 0.85, 1.00),
                              float3(0.00, 1.00, 0.42), float3(0.45, 1.00, 0.00), float3(1.00, 0.80, 0.00), float3(1.00, 0.30, 0.00), float3(1.00, 0.02, 0.38) };
    const float at[11] = { 0, 0.09, 0.20, 0.32, 0.43, 0.56, 0.67, 0.77, 0.85, 0.91, 0.95 };
    float t = fract(g * 0.5);
    for (int i = 0; i < 10; i++) if (t < at[i + 1]) return mix(neon[i], neon[i + 1], smoothstep(at[i], at[i + 1], t));
    return neon[0];
}
// Each world has a few neons that belong together, as places on lineageColor's loop; its founders start near one of them, and
// drift takes the families away from there.
static inline float palette(uint seed, thread Dice& d) {
    const float moods[7][4] = { { 0.04, 0.04, 0.30, 0.56 }, { 0.04, 0.56, 0.66, 0.91 }, { 0.04, 0.18, 0.56, 0.78 }, { 0.04, 0.44, 0.56, 0.85 },
                                { 0.04, 0.20, 0.31, 0.90 }, { 0.31, 0.43, 0.56, 0.67 }, { 0.04, 0.32, 0.66, 0.77 } };
    float t = moods[pcg3(uint3(seed, 11, 5)).x % 7][min(uint(d.uniform() * 4), 3u)];
    return 2 * (t + d.normal() * 0.012);
}

// The neon across the wheel from c, for a second stain.
static inline float3 counterstain(float3 c) {
    float y = dot(c, float3(0.333));
    float3 k = max(2 * y - c, 0.0);
    k += 0.25 * k.gbr;
    return k / max(max(k.r, max(k.g, k.b)), 1e-3);
}

// A place up to a world off the grid's edge, brought onto it: the world wraps. (A remainder costs far more.)
static inline uint2 onto(int2 q, int2 n) { return uint2(q + select(int2(0), n, q < 0) - select(int2(0), n, q >= n)); }

// The water's own slow motion at a place: four crossing eddies, whole numbers of them round the wrapping world, so what flows
// in flows out.
static inline float2 water(float2 at, float2 grid, float t, float speed) {
    const float2 k[4] = { float2(2, 1), float2(-1, 2), float2(3, -2), float2(1, 3) };
    const float4 pace = float4(0.00021, -0.00016, 0.00027, -0.00023), start = float4(0.3, 2.1, 4.0, 5.2);
    float2 v = 0;
    for (int i = 0; i < 4; i++) v += float2(k[i].y / grid.y, -k[i].x / grid.x) * cos(6.2831853 * dot(k[i], at / grid) + pace[i] * t + start[i]);
    return v * speed * 260;
}
