// Fire in the woods, 8 units a cell: r how hot it burns, 0 to 1; g what is left to burn; b ash, 0 to 1. What it does follows from the seed,
// the tick and the bursts alone.
constant float HEARTH = 8;

kernel void burn(texture2d<float> old [[texture(0)]], texture2d<float, access::write> blaze [[texture(1)]], const device Burst* bursts [[buffer(0)]], device Mote* motes [[buffer(1)]],
                 device atomic_uint* head [[buffer(2)]], constant Rules& r [[buffer(3)]], constant float2& wind [[buffer(4)]], uint2 id [[thread_position_in_grid]]) {
    float4 c = old.read(id);
    if (c.g <= 0 && c.r <= 0) { blaze.write(c, id); return; }
    const float2 at = (float2(id) + 0.5) * HEARTH, downwind = wind / max(length(wind), 1e-3);
    const uint cell = id.y * blaze.get_width() + id.x;
    const float3 luck = rand3(uint3(cell, r.n, r.seed + 31));
    if (c.r <= 0.02 && c.g > 0.05) {
        float near = 0;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
            const int2 q = int2(id) + int2(x, y);
            if ((x == 0 && y == 0) || any(q < 0) || q.x >= int(blaze.get_width()) || q.y >= int(blaze.get_height())) continue;
            near += old.read(uint2(q)).r * max(0.25 - 0.9 * dot(normalize(float2(x, y)), downwind), 0.04);
        }
        bool lit = luck.x < near * c.g * 0.022;
        for (uint k = 0; k < r.bursts; k++) {
            const Burst b = bursts[(r.n % BURST_TICKS) * r.bursts + k];
            if (b.size <= 0) break;
            if (distance(b.at, at) < b.size + HEARTH * 0.5 && luck.y < (b.kind == 0 ? 0.3 : 0.6)) lit = true;
        }
        if (lit) c.r = 0.05;
    } else if (c.r > 0) {
        c.g = max(c.g - (0.6 + 0.8 * luck.z) * DT * 0.13, 0.0);
        c.b = min(c.b + DT * 0.13, 1.0);
        c.r = c.g > 0 ? min(c.r + DT * 0.9, 0.35 + 0.65 * saturate(c.g * 2)) : max(c.r - DT * 0.35, 0.0);
    }
    blaze.write(c, id);
    if (c.r <= 0.04) return;
    const float3 u = rand3(uint3(cell, r.n, 71)), w = rand3(uint3(cell, r.n, 72));
    const float2 here = at + (u.xy - 0.5) * HEARTH * 1.2;
    if (u.z < c.r * 0.75) throwMote(motes, head, { here, wind * 0.7, r.n, 0, 1.5f + 4.5f * w.x * w.x * w.x + 1.2f * c.r, ushort(6 + 10 * w.y), FLAME });
    if (w.z < 0.05) throwMote(motes, head, { here + wind * 0.3, wind * (0.7 + 0.9 * u.x) + (w.xy - 0.5) * 3, r.n, 0, 0.4f + 0.35f * w.x, ushort(70 + 90 * w.y), SMOKE });
    if (w.z > 0.985) throwMote(motes, head, { here, wind * 2.6 + (u.xy - 0.4) * 34, r.n, 0, 0.3f, ushort(18 + 26 * u.x), SPARK });
}

// The trees that burn, over the trees that stood there: afire, then black, with a grey stump.
struct Char { float4 at [[position]]; float box [[point_size]]; float radius [[flat]]; float stump [[flat]]; float4 ink [[flat]]; };
vertex Char charVertex(const device Tree* trees [[buffer(0)]], constant Look& v [[buffer(1)]], texture2d<float> blaze [[texture(0)]], uint i [[vertex_id]]) {
    const Tree t = trees[i];
    const float4 c = blaze.read(uint2(clamp(t.at / HEARTH, float2(0), float2(blaze.get_width(), blaze.get_height()) - 1)));
    if (c.r <= 0.02 && c.b <= 0.02) return { float4(0, 0, -9, 1), 0, 0, 0, 0 };
    const float3 u = rand3(uint3(i, uint(v.time * 14), 4));
    const float radius = max(t.size * 0.42 * pixelsPerUnit(v), 0.8) + 1;
    const bool afire = c.r > 0.08 + 0.3 * t.shade || c.b < 0.06;
    const float3 fire = u.x < 0.3 ? float3(4.0, 2.2, 0.3) : u.x < 0.75 ? float3(3.6, 0.8, 0.04) : float3(1.6, 0.14, 0.03);
    return { float4(onScreen(t.at, v), 0, 1), radius * 2 + 2, radius, afire ? radius * (0.45 + 0.5 * u.y) : max(radius * 0.4, 0.7), float4(afire ? fire : float3(0.085, 0.07, 0.10), 1) };
}
fragment float4 charFragment(Char in [[stage_in]], float2 p [[point_coord]]) {
    const float far = length(p - 0.5) * (2 * in.radius + 2);
    return float4(in.ink.rgb * saturate(in.stump + 0.5 - far), saturate(in.radius + 0.5 - far));
}
