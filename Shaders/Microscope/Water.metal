// The water a culture lives in, seen from above. Whatever moves, swells, fires or dies displaces it; the swell runs on, crosses,
// and bends the light of what lies beneath. Most of the slide lies still: the water is loose only in a few wide pockets, which drift.

// How loose the water is at a place, nothing over most of the slide: where a few slow waves that cross happen to add up. Whole
// numbers of them go round the wrapping world.
static inline float pocket(float2 w, float t, uint seed) {
    const float2 k[5] = { float2(2, 1), float2(-1, 2), float2(3, -1), float2(1, 3), float2(-3, 2) };
    const float pace[5] = { 0.11, -0.13, 0.17, -0.09, 0.15 };
    float sum = 0;
    for (int i = 0; i < 5; i++) sum += cos(6.2831853 * (dot(k[i], w) + unit(pcg3(uint3(seed, i, 3)).x)) + pace[i] * t);
    return smoothstep(1.2, 2.6, sum);
}

// wave: r height, g its speed, b the matter under it and a the signal, at the last look. lens: xy the slope, z the curve, both only
// as far as the water is loose there, w. thick: a viscous drag, which leaves only the long waves.
struct Waves { float speed, drag, thick, push, beat, time; uint seed; };
kernel void ripple(texture2d<float> old [[texture(0)]], texture2d<float, access::write> wave [[texture(1)]], texture2d<float, access::write> lens [[texture(2)]],
                   texture2d<float> body [[texture(3)]], constant Waves& r [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const int2 n = int2(old.get_width(), old.get_height()), p = int2(id);
    const float4 c = old.read(id);
    float2 side = 0, corner = 0, slope = 0;
    for (int k = 0; k < 4; k++) {
        const int2 o = k == 0 ? int2(1, 0) : k == 1 ? int2(-1, 0) : k == 2 ? int2(0, 1) : int2(0, -1);
        const float2 a = old.read(onto(p + o, n)).rg;
        side += a;
        slope += float2(o) * a.r * 0.5;
        corner += old.read(onto(p + int2(o.x - o.y, o.x + o.y), n)).rg;
    }
    const float2 curve = (4 * side + corner) / 6 - 10.0 / 3 * c.rg;
    // All the matter and the signal over this place, however finely the culture is grown.
    const int across = max(int(body.get_width()) / n.x / 2, 1);
    float2 now = 0;
    for (int k = 0; k < across * across; k++) now += body.sample(wrap, (float2(id) + (float2(k % across, k / across) + 0.5) / across) / float2(n), level(0)).rb;
    now /= across * across;
    const float v = (c.g + r.speed * curve.r + r.thick * curve.g) * r.drag + (now.x - c.b) * r.push + max(now.y - c.a, 0.0) * r.beat;
    wave.write(float4((c.r + v) * 0.9985, v, now), id);
    lens.write(float4(slope, curve.r, 1) * pocket((float2(id) + 0.5) / float2(n), r.time, r.seed), id);
}

struct Light { float bend, split, toe; };
kernel void develop(texture2d<float> trail [[texture(0)]], texture2d<float> lens [[texture(1)]], texture2d<float, access::write> out [[texture(2)]],
                    constant View& v [[buffer(0)]], constant Light& l [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    const float2 w = (v.center + ((float2(id) + 0.5) / v.out - 0.5) * v.span) / v.grid;
    float3 c;
    if (lens.sample(wrap, w, level(0)).w <= 0) c = trail.read(id).rgb;
    else {
        const float3 s = cubic(lens, w).xyz;
        const float2 bend = s.xy * l.bend * v.line;
        // Each colour is taken whole from where its own light comes from, so that nothing is smeared.
        for (int k = 0; k < 3; k++) c[k] = trail.read(uint2(clamp(float2(id) + 0.5 + bend * (1 + (k - 1) * l.split), 0.0, v.out - 1)))[k];
        // What a crest magnifies it brightens by as much, and a trough the other way.
        const float swell = 1 + s.z * l.bend * v.line * lens.get_width() * v.span.x / v.grid.x / v.out.x;
        c /= clamp(swell, 0.35, 1.6);
    }
    // The last of a trail goes out, so that black is black.
    c = shown(max(c - l.toe, 0) * v.fade, v.headroom);
    out.write(float4(v.encoded ? linearToSRGB(saturate(c)) : c, 1), id);
}
