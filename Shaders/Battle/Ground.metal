// The ground as a map: contour lines alone, on black, brighter where the slope they run along faces the light.

// How one display looks at the battle (Board.Look).
struct Look {
    float2 center, span;        // units
    float2 out;                 // picture pixels
    float line;                 // a point of a 1728-point screen and a quarter, in picture pixels
    float part;                 // how far on from the last tick towards the next
    float time;                 // seconds since the battle began
    float dawn, dusk;           // how far the battle has come up out of the dark, and gone back into it, each 0 to 1
    float headroom;             // how many times white the screen can show, 1 if no more than white
    uint encoded;               // the target holds sRGB-encoded numbers, not linear light
    uint n;                     // the last tick
};
static inline float2 onScreen(float2 at, constant Look& v) { return (at - v.center) / v.span * float2(2, -2); }
static inline float pixelsPerUnit(constant Look& v) { return v.out.x / v.span.x; }

struct Whole { float4 at [[position]]; };
vertex Whole wholeVertex(uint i [[vertex_id]]) { return { float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1) }; }

// The height at a place, and its slope across and up, in units a unit: a cubic B-spline, so that the lines are smooth however near.
static inline float3 slopeAt(texture2d<float> t, float2 at, float2 size) {
    const float2 n = float2(t.get_width(), t.get_height()), p = at / size * n - 0.5, i = floor(p), f = p - i, g = 1 - f;
    const float4 x = float4(g.x * g.x * g.x, 4 - 6 * f.x * f.x + 3 * f.x * f.x * f.x, 4 - 6 * g.x * g.x + 3 * g.x * g.x * g.x, f.x * f.x * f.x) / 6;
    const float4 y = float4(g.y * g.y * g.y, 4 - 6 * f.y * f.y + 3 * f.y * f.y * f.y, 4 - 6 * g.y * g.y + 3 * g.y * g.y * g.y, f.y * f.y * f.y) / 6;
    const float4 dx = float4(-g.x * g.x, -4 * f.x + 3 * f.x * f.x, 4 * g.x - 3 * g.x * g.x, f.x * f.x) * 0.5;
    const float4 dy = float4(-g.y * g.y, -4 * f.y + 3 * f.y * f.y, 4 * g.y - 3 * g.y * g.y, f.y * f.y) * 0.5;
    float3 sum = 0;
    for (int k = 0; k < 4; k++) {
        float4 row;
        for (int j = 0; j < 4; j++) row[j] = t.read(uint2(clamp(i + float2(j, k) - 1, 0.0, n - 1))).r;
        const float along = dot(row, x);
        sum += float3(along * y[k], dot(row, dx) * y[k], along * dy[k]);
    }
    return float3(sum.x, sum.yz * n / size);
}

constant float INTERVAL = 5;    // units of height between lines
fragment float4 groundFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant Rules& r [[buffer(1)]],
                               texture2d<float> relief [[texture(0)]], texture2d<float> land [[texture(1)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float3 h = slopeAt(relief, at, r.size);
    const float slope = max(length(h.yz), 1e-4), px = pixelsPerUnit(v), apart = INTERVAL / slope * px;
    const float4 here = land.sample(ground, at / r.size);
    const float level = h.x / INTERVAL, k = round(level), off = abs(level - k) * apart;
    const bool fifth = fmod(abs(k), 5) < 0.5;
    float ink = saturate(v.line * (fifth ? 0.34 : 0.2) + 0.5 - off) * smoothstep(0.006, 0.03, slope);
    if (!fifth) ink *= smoothstep(1.5, 4.0, apart / v.line * 2);
    // The light is low and comes from the upper left; a line whose slope faces it is bright, one in the lee almost gone.
    const float facing = dot(h.yz / slope, normalize(float2(0.6, 0.8)));
    ink *= (fifth ? 1.5 : 1.0) * mix(0.16, 1.0, smoothstep(-0.7, 0.9, facing));
    const float high = saturate(h.x / 110);
    float3 c = mix(mix(float3(0.02, 0.10, 0.16), float3(0.07, 0.06, 0.24), smoothstep(0.1, 0.45, high)), float3(0.26, 0.16, 0.38), smoothstep(0.45, 1.0, high)) * ink * 1.4;
    // Water: its edge, and slow lines that come in to it.
    const float deep = here.b * 16, edge = fwidth(deep);
    if (deep > 0.01) {
        const float shore = saturate(1.2 - abs(deep - 0.5) / max(edge, 1e-4));
        const float wave = deep * 0.45 + v.time * 0.18, near = abs(wave - round(wave)) / max(fwidth(wave), 1e-4);
        c = c * 0.25 + float3(0.00, 0.13, 0.34) * shore + float3(0.00, 0.05, 0.16) * saturate(1 - near) * step(0.6, deep);
    }
    return float4(c, 1);
}

struct Tree { float2 at; float size, shade; };
vertex Speck treeVertex(const device Tree* trees [[buffer(0)]], constant Look& v [[buffer(1)]], uint i [[vertex_id]]) {
    const Tree t = trees[i];
    return speckAt(onScreen(t.at, v), t.size * 0.42 * pixelsPerUnit(v), mix(float3(0.00, 0.045, 0.022), float3(0.01, 0.10, 0.03), t.shade));
}

// A shell's crater, dug into the relief: a bowl with a rim.
struct Dent { float4 at [[position]]; float box [[point_size]]; float deep [[flat]]; };
vertex Dent dentVertex(const device Burst* bursts [[buffer(0)]], constant Rules& r [[buffer(1)]], constant float2& grid [[buffer(2)]], uint i [[vertex_id]]) {
    const Burst b = bursts[(r.n % BURST_TICKS) * r.bursts + i];
    return { float4((b.at / r.size - 0.5) * float2(2, -2), b.size > 0 ? 0 : -9, 1), b.size * 2.2 * grid.x / r.size.x, b.size * 0.16 };
}
fragment float4 dentFragment(Dent in [[stage_in]], float2 p [[point_coord]]) {
    const float x = length(p - 0.5) * 2;
    return x > 1 ? 0 : -in.deep * (1 - 3.2 * x * x * (1 - 0.72 * x * x)) * (1 - x * x);
}
