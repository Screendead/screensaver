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
