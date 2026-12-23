// The water a culture lives in, seen from above. Whatever moves, swells, fires or dies displaces it; the ripples run on, cross,
// and bend the light of what lies beneath, each colour a little differently.

// wave: r height, g its speed, b the matter under it and a the signal, at the last look.
struct Waves { float speed, drag, push, beat; };
kernel void ripple(texture2d<float> old [[texture(0)]], texture2d<float, access::write> wave [[texture(1)]], texture2d<float> body [[texture(2)]],
                   constant Waves& r [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const int2 n = int2(old.get_width(), old.get_height()), p = int2(id);
    const float4 c = old.read(id);
    float side = 0, corner = 0;
    for (int k = 0; k < 4; k++) {
        const int2 o = k == 0 ? int2(1, 0) : k == 1 ? int2(-1, 0) : k == 2 ? int2(0, 1) : int2(0, -1);
        side += old.read(onto(p + o, n)).r;
        corner += old.read(onto(p + int2(o.x - o.y, o.x + o.y), n)).r;
    }
    float2 now = 0;
    for (int k = 0; k < 4; k++) now += body.sample(wrap, (float2(id) + 0.25 + 0.5 * float2(k & 1, k >> 1)) / float2(n), level(0)).rb / 4;
    const float v = (c.g + r.speed * ((4 * side + corner) / 6 - 10.0 / 3 * c.r)) * r.drag + (now.x - c.b) * r.push + max(now.y - c.a, 0.0) * r.beat;
    wave.write(float4((c.r + v) * 0.9985, v, now), id);
}

struct Light { float bend, split, shimmer, crest; };
kernel void develop(texture2d<float> trail [[texture(0)]], texture2d<float> wave [[texture(1)]], texture2d<float, access::write> out [[texture(2)]],
                    constant View& v [[buffer(0)]], constant Light& l [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    const float2 n = float2(wave.get_width(), wave.get_height()), e = 0.5 / n, w = (v.center + ((float2(id) + 0.5) / v.out - 0.5) * v.span) / v.grid;
    const float h = cubic(wave, w).r;
    const float x1 = cubic(wave, w + float2(e.x, 0)).r, x0 = cubic(wave, w - float2(e.x, 0)).r, y1 = cubic(wave, w + float2(0, e.y)).r, y0 = cubic(wave, w - float2(0, e.y)).r;
    const float2 slope = float2(x1 - x0, y1 - y0), bend = slope * l.bend * v.line;
    // Each colour is taken whole from where its own light comes from, so that nothing is smeared.
    float3 c;
    for (int k = 0; k < 3; k++) {
        const float2 from = clamp(float2(id) + 0.5 + bend * (1 + (k - 1) * l.split), 0.0, v.out - 1);
        c[k] = trail.read(uint2(from))[k];
    }
    // A crest gathers light as a lens does, and a trough scatters it.
    c *= clamp(1 - (x1 + x0 + y1 + y0 - 4 * h) * l.shimmer, 0.35, 2.2);
    const float fine = v.span.x / v.grid.x / v.out.x * n.x;
    c += float3(0.10, 0.05, 0.5) * l.crest * line(within(h, slope, 0, fine), v.line * 0.6) * smoothstep(0.004, 0.03, length(slope));
    c *= v.fade;
    out.write(float4(v.encoded ? linearToSRGB(saturate(c)) : c, 1), id);
}
