// The air: a grid that no more flows into any part of than out of it, but where a strike blows. It is carried along by itself, pushed
// by the grains, and rid of its pressure by a multigrid solve. A step of it takes two of the grains', and a half of the work goes with each.
// air: xyz velocity in units a second, w how much dust there is. curl: xyz, w its size. given: what the grains hand each cell in a step of
// the air, their weight and then their momentum, in 4096ths.

static inline int cellAt(int3 c) { return (c.z * GRID.y + c.y) * GRID.x + c.x; }
static inline float3 airAt(texture3d<float> air, int3 c) { return air.read(uint3(clamp(c, int3(0), GRID - 1))).xyz; }

kernel void blow(texture3d<float> air [[texture(0)]], texture3d<float> curl [[texture(1)]], texture3d<float, access::write> out [[texture(2)]],
                 device int4* given [[buffer(0)]], constant Moment& m [[buffer(1)]], uint3 id [[thread_position_in_grid]]) {
    const float3 p = float3(id) + 0.5, G = float3(GRID);
    const int3 c = int3(id);
    const float3 v0 = air.read(id).xyz, mid = air.sample(smooth3, (p - v0 * m.span * 0.5 / CELL) / G, level(0)).xyz;
    const float4 old = air.sample(smooth3, (p - mid * m.span / CELL) / G, level(0));
    float3 v = old.xyz * exp(-m.span * 0.12);
    // Vorticity confinement returns the curl the grid smears away.
    const int3 X = int3(1, 0, 0), Y = X.yxy, Z = X.yyx;
    #define SWIRL(q) curl.read(uint3(clamp(q, int3(0), GRID - 1))).w
    const float3 slope = float3(SWIRL(c + X) - SWIRL(c - X), SWIRL(c + Y) - SWIRL(c - Y), SWIRL(c + Z) - SWIRL(c - Z));
    #undef SWIRL
    v += cross(slope / (length(slope) + 1e-3), curl.read(id).xyz) * 7.2 * m.span;
    const int k = cellAt(c);
    const float4 g = float4(given[k]) / 4096;
    given[k] = 0;
    v = (v + g.yzw) / (1 + g.x);
    const float3 edge = min(min(p, G - p) / 2, 1.0);
    // What the grains hand on grows with the time they had for it, and how much dust there is does not. One step's count of it is noisy, so it is
    // carried over a few.
    const float dust = g.x * 0.34 / (1 - exp(-m.span / 0.04));
    out.write(float4(v * edge.x * edge.y * edge.z, mix(old.w, dust, 1 - pow(0.65, m.span * 60))), id);
}

// The solve's levels lie end to end in one buffer, each a half as fine as the one before and with a border of zeros that is never
// written: the open air outside the box.
struct Level { int3 n, coarser; int at, below, odd; };
static inline int place(int3 c, int3 n, int at) { return at + ((c.z + 1) * (n.y + 2) + c.y + 1) * (n.x + 2) + c.x + 1; }
static inline float around(device const float* p, int k, int3 n) {
    const int y = n.x + 2, z = y * (n.y + 2);
    return p[k + 1] + p[k - 1] + p[k + y] + p[k - y] + p[k + z] + p[k - z];
}

kernel void strain(texture3d<float> air [[texture(0)]], device float* b [[buffer(0)]], constant Moment& m [[buffer(1)]], uint3 id [[thread_position_in_grid]]) {
    const int3 c = int3(id), X = int3(1, 0, 0), Y = X.yxy, Z = X.yyx;
    float d = 0.5 * (airAt(air, c + X).x - airAt(air, c - X).x + airAt(air, c + Y).y - airAt(air, c - Y).y + airAt(air, c + Z).z - airAt(air, c - Z).z);
    const float3 x = (float3(id) + 0.5 - 0.5 * float3(GRID)) * CELL;
    for (uint i = 0; i < m.blasts; i++) { const float r = distance(x, m.blast[i].at.xyz) / m.blast[i].at.w; d -= CELL * m.blast[i].force * exp(-r * r); }
    b[place(c, GRID, 0)] = d;
}
// Red and black by turns, a little over-relaxed.
kernel void relax(device float* p [[buffer(0)]], device const float* b [[buffer(1)]], constant Level& l [[buffer(2)]], uint3 id [[thread_position_in_grid]]) {
    int3 c = int3(id);
    c.x = c.x * 2 + ((c.y + c.z + l.odd) & 1);
    const int k = place(c, l.n, l.at);
    p[k] = mix(p[k], (around(p, k, l.n) - b[k]) / 6, 1.12);
}
kernel void coarsen(device float* p [[buffer(0)]], device float* b [[buffer(1)]], constant Level& l [[buffer(2)]], uint3 id [[thread_position_in_grid]]) {
    const int3 c = int3(id);
    float s = 0;
    for (int i = 0; i < 8; i++) { const int k = place(c * 2 + int3(i & 1, (i >> 1) & 1, i >> 2), l.n, l.at); s += b[k] - around(p, k, l.n) + 6 * p[k]; }
    const int k = place(c, l.coarser, l.below);
    b[k] = s * 0.5;
    p[k] = 0;
}
kernel void refine(device float* p [[buffer(0)]], constant Level& l [[buffer(1)]], uint3 id [[thread_position_in_grid]]) {
    const int3 c = int3(id), d = (c & 1) * 2 - 1;
    const int k = place(c / 2, l.coarser, l.below), y = l.coarser.x + 2, X = d.x, Y = d.y * y, Z = d.z * y * (l.coarser.y + 2);
    const float s = 27 * p[k] + 9 * (p[k + X] + p[k + Y] + p[k + Z]) + 3 * (p[k + X + Y] + p[k + Y + Z] + p[k + X + Z]) + p[k + X + Y + Z];
    p[place(c, l.n, l.at)] += s / 64;
}
// Taking out the pressure leaves the curl as it was, so it is measured here for the next step.
kernel void release(texture3d<float> air [[texture(0)]], texture3d<float, access::write> out [[texture(1)]], texture3d<float, access::write> curl [[texture(2)]],
                    texture3d<float, access::write> dust [[texture(3)]], device const float* p [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    const int3 c = int3(id), X = int3(1, 0, 0);
    const int k = place(c, GRID, 0), y = GRID.x + 2, z = y * (GRID.y + 2);
    const float4 s = air.read(id);
    out.write(float4(s.xyz - 0.5 * float3(p[k + 1] - p[k - 1], p[k + y] - p[k - y], p[k + z] - p[k - z]), s.w), id);
    dust.write(s.w, id);
    const float3 a = airAt(air, c + X) - airAt(air, c - X), b = airAt(air, c + X.yxy) - airAt(air, c - X.yxy), d = airAt(air, c + X.yyx) - airAt(air, c - X.yyx);
    const float3 w = float3(b.z - d.y, d.x - a.z, a.y - b.x) * 0.5;
    curl.write(float4(w, length(w)), id);
}

// Turbulence finer than the grid, made once: the curl of a noise, on a tile that wraps.
static inline float tiled(float3 p, float3 o) {
    const float3 f = p / 8;
    float s = 0;
    for (int i = 0; i < 8; i++) { const float3 k = float3(i & 1, (i >> 1) & 1, i >> 2), w = mix(1 - f, f, k); s += gnoise(p - k * 8 + o) * w.x * w.y * w.z; }
    return s;
}
kernel void eddies(texture3d<float, access::write> out [[texture(0)]], uint3 id [[thread_position_in_grid]]) {
    const float e = 0.125;
    const float3 p = float3(id) / 8, X = float3(e, 0, 0), Y = X.yxy, Z = X.yyx, A = float3(37, 11, 5), B = float3(3, 59, 23), C = float3(71, 17, 41);
    out.write(float4(float3(tiled(p + Y, C) - tiled(p - Y, C) - tiled(p + Z, B) + tiled(p - Z, B),
                            tiled(p + Z, A) - tiled(p - Z, A) - tiled(p + X, C) + tiled(p - X, C),
                            tiled(p + X, B) - tiled(p - X, B) - tiled(p + Y, A) + tiled(p - Y, A)) / (2 * e), 0), id);
}
kernel void still(texture3d<float, access::write> out [[texture(0)]], uint3 id [[thread_position_in_grid]]) { out.write(0, id); }
