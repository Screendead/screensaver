// The cracks themselves, in the light that is round them: the face that slants away through the plate, the open edge at the top of it, and
// the melt that fills it.

struct Side { float4 at [[position]]; float2 q; uint i [[flat]]; };
static inline float2 square(float heading) { return float2(-sin(heading), cos(heading)); }
// What reaches a place on a crack: the washes on either side of it, and the lasers that meet it.
static inline float3 around(device const Shard& s, device const float4* lit, texture2d<float> points, texture2d<float> softs, constant Moment& m, uint i, float v) {
    const float2 n = square(mix(s.heading[0], s.heading[1], v)) * 3, c = mix(float2(s.a), float2(s.b), v), a = (c + n) / m.sheet, b = (c - n) / m.sheet;
    const float3 one = (points.sample(smooth, a, level(0)) + softs.sample(smooth, a, level(0))).rgb, other = (points.sample(smooth, b, level(0)) + softs.sample(smooth, b, level(0))).rgb;
    return max(one, other) + 0.35 * mix(lit[i * 2].rgb, lit[i * 2 + 1].rgb, v);
}

vertex Side faceVertex(device const Shard* shards [[buffer(0)]], constant Moment& m [[buffer(1)]], uint v [[vertex_id]], uint i [[instance_id]]) {
    device const Shard& s = shards[i];
    const float x = v & 1, y = v >> 1;
    if (i == 0 || s.young < 0) return { float4(2, 2, 0, 1), 0, i };
    return { placed(m, mix(float2(s.a), float2(s.b), x) + square(mix(s.heading[0], s.heading[1], x)) * mix(s.lean[0], s.lean[1], x) * y), float2(x, y), i };
}
fragment float4 faceFragment(Side f [[stage_in]], device const Shard* shards [[buffer(0)]], constant Moment& m [[buffer(1)]], device const float4* lit [[buffer(2)]],
                             texture2d<float> points [[texture(0)]], texture2d<float> softs [[texture(1)]]) {
    device const Shard& s = shards[f.i];
    const float y = f.q.y, run = s.along + f.q.x * distance(float2(s.a), float2(s.b)), lean = abs(mix(s.lean[0], s.lean[1], f.q.x));
    // The gap closes towards the far side of the plate, so each colour has dark lines of its own there: Newton's fringes.
    const float gap = s.gap * (1.15 - 0.8 * y) + 60 * sin(run / 23 + s.tree);
    const float3 q = sin(2 * M_PI_F * gap / float3(640, 535, 455)), film = q * q;
    // And the ribs that the crack left as it ran, bowed the way it went.
    const float rib = run - 36 * (y - 0.35) * (y - 0.35), marks = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(rib * 0.9 + 2 * sin(rib * 0.17 + s.tree)), 3.0);
    return float4(around(s, lit, points, softs, m, f.i, f.q.x) * film * marks * (1 - 0.7 * y) * 2 * smoothstep(0.0, 2.0, lean) * (1 - wetness(s.full[0], s.full[1], f.q.x)) * smoothstep(0.0, 0.05, s.young), 0);
}

constant float REACH = 4.5;                     // units to either side that the edge and the melt in it take at most
vertex Side edgeVertex(device const Shard* shards [[buffer(0)]], constant Moment& m [[buffer(1)]], uint v [[vertex_id]], uint i [[instance_id]]) {
    device const Shard& s = shards[i];
    const float x = v & 1, y = v & 2 ? REACH : -REACH;
    if (i == 0 || s.young < 0) return { float4(2, 2, 0, 1), 0, i };
    return { placed(m, mix(float2(s.a), float2(s.b), x) + square(mix(s.heading[0], s.heading[1], x)) * y), float2(x, y), i };
}
fragment float4 edgeFragment(Side f [[stage_in]], device const Shard* shards [[buffer(0)]], constant Moment& m [[buffer(1)]], device const float4* lit [[buffer(2)]],
                             texture2d<float> points [[texture(0)]], texture2d<float> softs [[texture(1)]]) {
    device const Shard& s = shards[f.i];
    const float px = 1 / m.fine, off = abs(f.q.y), run = s.along + f.q.x * distance(float2(s.a), float2(s.b)), open = mix(s.open[0], s.open[1], f.q.x), dry = 1 - wetness(s.full[0], s.full[1], f.q.x);
    const float cover = saturate((max(open, px) / 2 - off) / px + 0.5) * min(open / px, 1.0);
    // The last term is what little light the room gives it.
    float3 c = (around(s, lit, points, softs, m, f.i, f.q.x) * 7 + float3(.10, .32, 1) * 0.012) * cover * dry;
    if (s.young < 0.6) {                        // glass flashes when it breaks
        const float k = exp(-s.young * 14);
        c += mix(float3(.1, .3, 1), float3(.35, .9, 1), k) * k * 3 * cover * (0.4 + s.force);
    }
    // The melt: a bead at its head, and surges that run up behind it.
    const float h = mix(s.full[0], s.full[1], f.q.x);
    if (h > 0 && h < 5.2) {
        const float k = exp(-h * 0.85), surge = 0.5 + 0.5 * sin(run * 0.21 + h * 9 + 2 * sin(run * 0.053)), heat = k * (0.82 + 0.18 * surge);
        const float thick = (0.34 + 0.35 * open + 0.6 * k * (0.55 + 0.45 * surge) + exp(-h * h * 260)) * sqrt(saturate(h * 40 + 0.15));
        const float3 hot = mix(float3(.95, 0, .3), mix(float3(1, .16, 0), float3(1, .66, .02), smoothstep(0.62, 0.98, heat)), smoothstep(0.1, 0.5, heat));
        c += hot * saturate((thick - off) / px + 0.5) * (3 * heat * heat + 0.5 * heat) * (1 - smoothstep(3.2, 5.2, h));
    }
    return float4(c, 0);
}
