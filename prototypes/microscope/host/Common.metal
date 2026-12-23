// Prepended to Optics.metal and to each culture's own source; compiled together at launch.
#include <metal_stdlib>
using namespace metal;

struct View {
    float2 center;  // grid cells
    float2 span;    // grid cells across the picture
    float2 grid;    // the world, which wraps
    float2 out;     // picture pixels
    float time;     // seconds of life
    float gain;
    int mode;       // microscope: 0 brainbow, 1 phase contrast, 2 interference, 3 darkfield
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
constexpr sampler edge(filter::linear, mip_filter::linear, address::clamp_to_edge);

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

static inline float3 oklch(float L, float C, float deg) {
    float h = deg * M_PI_F / 180, a = C * cos(h), b = C * sin(h);
    float3 m = float3(L + 0.3963377774 * a + 0.2158037573 * b, L - 0.1055613458 * a - 0.0638541728 * b, L - 0.0894841775 * a - 1.2914855480 * b);
    m = m * m * m;
    return max(float3(4.0767416621 * m.x - 3.3077115913 * m.y + 0.2309699292 * m.z,
                      -1.2684380046 * m.x + 2.6097574011 * m.y - 0.3413193965 * m.z,
                      -0.0041960863 * m.x - 0.7034186147 * m.y + 1.7076147010 * m.z), 0);
}
// A lineage's fluorescent colour from its neutral gene g (any real; the ramp folds back on itself, so drift never jumps):
// teal, blue, violet, magenta, coral, amber.
static inline float3 lineageColor(float g) {
    float t = abs(fract(g * 0.5) * 2 - 1);
    return oklch(0.74, 0.155, 172 + 272 * t);
}

static inline float smoothNoise(float2 p, uint seed) {
    float2 i = floor(p), f = p - i; f = f * f * f * (f * (f * 6 - 15) + 10);
    int2 c = int2(i);
    uint3 k = uint3(uint2(c + 4096), seed);
    float4 v = float4(unit(pcg3(k).x), unit(pcg3(k + uint3(1, 0, 0)).x), unit(pcg3(k + uint3(0, 1, 0)).x), unit(pcg3(k + uint3(1, 1, 0)).x));
    return mix(mix(v.x, v.y, f.x), mix(v.z, v.w, f.x), f.y);
}
