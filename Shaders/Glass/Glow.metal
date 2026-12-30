// What the cracks themselves show: the light that reaches them, a flash as they break, and the melt that runs in and cools.

// The light in each patch, evened out over a third of a second and a little into its neighbours. rgb: what a photon at its fullest gives.
kernel void settle(device uint* patches [[buffer(0)]], device const float4* before [[buffer(1)]], device float4* lit [[buffer(2)]], constant Moment& m [[buffer(3)]],
                   constant float& share [[buffer(4)]], uint2 id [[thread_position_in_grid]]) {
    const int2 all = (int2(m.sheet) + PATCH - 1) / PATCH;
    const uint i = id.y * all.x + id.x;
    const float3 fresh = float3(patches[i * 3], patches[i * 3 + 1], patches[i * 3 + 2]) / 32 * share;
    patches[i * 3] = patches[i * 3 + 1] = patches[i * 3 + 2] = 0;
    float3 around = 0;
    const int2 to[4] = { int2(-1, 0), int2(1, 0), int2(0, -1), int2(0, 1) };
    for (int k = 0; k < 4; k++) { const int2 q = clamp(int2(id) + to[k], int2(0), all - 1); around += before[q.y * all.x + q.x].rgb; }
    float3 c = before[i].rgb;
    c = mix(c, around / 4, m.ticks == 1 ? 0.18 : 0.33);
    lit[i] = float4(mix(c, fresh, m.ticks == 1 ? 0.06 : 0.116), 0);
}

kernel void glow(device const Shard* shards [[buffer(0)]], device const float4* lit [[buffer(1)]], device atomic_uint* ink [[buffer(2)]], constant Moment& m [[buffer(3)]],
                 uint i [[thread_position_in_grid]]) {
    const Shard s = shards[i];
    if (s.young < 0) return;
    const float2 a = float2(s.a) * m.fine, d = float2(s.b) * m.fine - a;
    const int2 all = (int2(m.sheet) + PATCH - 1) / PATCH, at = clamp(int2((float2(s.a) + float2(s.b)) / (2 * PATCH)), int2(0), all - 1);
    const float3 l = lit[at.y * all.x + at.x].rgb;
    const float most = max(l.r, max(l.g, l.b)), least = min(l.r, min(l.g, l.b)) * 0.92;
    float3 c = pow(max(l - least, 0.0) / max(most - least, 1e-5), 1.4) * (26 * smoothstep(0.0, 0.02, most) + 270 * most / (most + 0.55)) * (0.45 + 0.55 * min(1.0, s.force))
             * smoothstep(0.0, 0.25, s.young) * (1 - smoothstep(-0.1, 0.2, max(s.full[0], s.full[1])));
    float wide = 1;
    const float3 q = sound(m, (float2(s.a) + float2(s.b)) / 2, 75) * (1 - smoothstep(0.0, 0.3, max(s.full[0], s.full[1])));
    c += (c * 6 + float3(.08, .6, 1) * 1100 * q.z) * q.z;                 // a crack rings as the sound of a blow goes through it
    if (q.z > 0.5) wide = 2;
    if (s.young < 0.45) {                                                 // glass flashes when it breaks
        const float k = exp(-s.young * 9);
        c += mix(float3(.25, .1, 1), float3(.1, .75, 1), k) * 420 * k * (1 + 2.5 * smoothstep(1.0, 1.25, s.force));
        if (s.young < 0.09) wide = s.force > 1 ? 3 : 2;
    }
    c *= m.ticks;                                                         // it shines all the while, and two ticks may be taken together
    if (c.r + c.g + c.b >= 1) {
        const int n = int(max(abs(d.x), abs(d.y))) + 1, w = max(1, int(round(wide * m.fine * 0.75)));
        for (int k = 0; k < n; k++) for (int j = 0; j < w * w; j++)
            drop(ink, m, int2(floor(a + d * (float(k) / n))) - w / 2 + int2(j % w, j / w), c, fract(i * 0.618034 + k * 0.754878));
    }

    // The melt: a stream with a round bead at its head, and surges that run up behind it.
    if (max(s.full[0], s.full[1]) <= 0 || min(s.full[0], s.full[1]) > 5.2) return;
    const float run = length(d);
    if (run < 1e-3) return;
    const float2 way = d / run;
    const int2 lo = int2(floor(min(a, a + d) - 3 * m.fine)), hi = int2(ceil(max(a, a + d) + 3 * m.fine));
    for (int y = lo.y; y <= hi.y; y++) for (int x = lo.x; x <= hi.x; x++) {
        const float2 to = float2(x, y) + 0.5 - a;
        const float v = dot(to, way), off = abs(dot(to, float2(-way.y, way.x)));
        if (v < -0.5 || v > run + 0.5) continue;
        const float f = saturate(v / run), h = mix(s.full[0], s.full[1], f), r = s.along + f * run / m.fine;
        if (h < 0) continue;
        const float k = exp(-h * 0.85), surge = 0.5 + 0.5 * sin(r * 0.21 + h * 9 + 2 * sin(r * 0.053));
        const float thick = (0.34 + 0.75 * k * (0.55 + 0.45 * surge) + 1.1 * exp(-h * h * 260)) * m.fine * sqrt(saturate(h * 40 + 0.15));
        if (off > thick) continue;
        const float heat = k * (0.82 + 0.18 * surge);
        const float3 hot = mix(float3(.95, 0, .3), mix(float3(1, .16, 0), float3(1, .66, .02), smoothstep(0.62, 0.98, heat)), smoothstep(0.1, 0.5, heat));
        drop(ink, m, int2(x, y), hot * m.ticks * (1500 * heat * heat + 260 * heat) * (1 - smoothstep(3.2, 5.2, h)) * (1 - 0.5 * off * off / (thick * thick)), fract(x * 0.754878 + y * 0.569840));
    }
}
