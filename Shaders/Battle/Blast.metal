// A burst itself: a flash with hard points, fire that breaks up as it cools, and a ring that bends whatever it passes.

static inline float lattice(float2 p, uint seed) {
    const int2 i = int2(floor(p));
    const float2 f = p - floor(p), s = f * f * (3 - 2 * f);
    const float4 h = float4(unit(pcg3(uint3(i.x, i.y, seed)).x), unit(pcg3(uint3(i.x + 1, i.y, seed)).x), unit(pcg3(uint3(i.x, i.y + 1, seed)).x), unit(pcg3(uint3(i.x + 1, i.y + 1, seed)).x));
    return mix(mix(h.x, h.y, s.x), mix(h.z, h.w, s.x), s.y);
}

// For how long each kind of burst shows, in seconds; how far its ring goes, in sizes; how hard it bends the picture.
constant float LASTS[4] = { 0.75, 2.0, 1.5, 0.4 }, RINGS[4] = { 3.2, 2.9, 3.4, 2.3 }, BENDS[4] = { 0.85, 0.95, 0.95, 0.55 };
struct Heat { float age, x, ring; uint kind; };
static inline Heat heatOf(Burst b, constant Look& v) {
    const uint kind = min(b.kind, 3u);
    const float age = (float(v.n) - 1 + v.part - float(b.born)) / 30, x = age / LASTS[kind];
    return { age, b.size <= 0 || age < 0 || x >= 1 ? -1.0 : x, b.size * (0.35 + (RINGS[kind] - 0.35) * (1 - exp(-3.6 * x))), kind };
}

struct Blast { float4 at [[position]]; float2 from; float4 ink [[flat]]; float size [[flat]]; float age [[flat]]; float x [[flat]]; float ring [[flat]]; uint kind [[flat]]; uint seed [[flat]]; };
static inline Blast noBlast() { return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0, 0, 0 }; }
vertex Blast blastVertex(const device Burst* bursts [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Burst b = bursts[i];
    const Heat h = heatOf(b, v);
    if (h.x < 0) return noBlast();
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * (max(h.ring, b.size * 1.6) + 3 * v.line / pixelsPerUnit(v));
    return { float4(onScreen(b.at + o, v), 0, 1), o, float4(inkOf(b.side, inks), 1), b.size, h.age, h.x, h.ring, h.kind, b.seed * 8191 + b.born };
}
fragment float4 blastFragment(Blast in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v), far = length(in.from), a = atan2(in.from.y, in.from.x);
    const float3 own = rand3(uint3(in.seed, 3, 5));
    const float2 u = in.from / in.size;
    float4 c = 0;
    // Fire: hot in the middle, eaten away by its own unevenness, in flat steps of heat with nothing between them.
    const float open = 1 - exp(-in.age * 14), wide = in.kind == 3 ? 0.7 : in.kind == 2 ? 1.35 : 1.0;
    if (length(u) < 1.6) {
        const float2 p = u * (2.0 + own.x) / (0.6 + 0.6 * in.x);
        const float rough = 0.62 * lattice(p + own.yz * 40, in.seed) + 0.38 * lattice(p * 2.3 - float2(0, in.age * 3), in.seed + 1);
        const float hot = 1.15 - length(u) / (wide * open) * 0.8 + (rough - 0.5) * 1.7 - in.x * 2.1, sharp = 1 / max(fwidth(hot), 1e-4);
        const bool earth = in.kind == 1;
        const float3 steps[4] = { earth ? float3(0.12, 0.05, 0.035) : float3(0.40, 0.02, 0.03), earth ? float3(0.42, 0.13, 0.04) : float3(2.2, 0.22, 0.02),
                                  float3(4.0, 1.15, 0.05), float3(4.0, 2.9, 0.9) };
        const float at[4] = { 0.0, 0.16, 0.42, 0.78 };
        for (int k = 0; k < 4; k++) { const float in_ = saturate((hot - at[k]) * sharp + 0.5); c = mix(c, float4(steps[k], 1), in_); }
    }
    // The flash: three frames of a star with uneven points.
    const float flash = in.kind == 1 || in.kind == 2 ? 0.13 : 0.075;
    if (in.age < flash) {
        const float n = 5 + floor(own.y * 5), saw = abs(fract(a / 6.2831853 * n + own.z) - 0.5) * 2, long_ = unit(pcg3(uint3(uint(floor(a / 6.2831853 * n + own.z) + n) % uint(n), in.seed, 2)).x);
        const float edge = in.size * (0.45 + (0.5 + 1.5 * long_) * pow(saw, 3)) * (0.55 + 0.45 * smoothstep(0, 0.03, in.age)) * (in.kind == 2 ? 1.4 : 1.0);
        c = mix(c, float4(4.0, 3.3, 1.8, 1), saturate((edge - far) * px * 0.7 + 0.5));
    }
    // The ring, in the colour of whoever fired; it tears as it thins.
    const float torn = lattice(float2(a * 3 + own.x * 50, 0), in.seed + 5) - in.x * 1.25;
    const float line = v.line * mix(1.0, 0.35, in.x) * (in.kind == 3 ? 0.5 : in.kind == 0 ? 0.8 : 1.3), on = saturate(line * 0.5 + 0.5 - abs(far - in.ring) * px) * step(-0.15, torn);
    c = mix(c, float4(mix(in.ink.rgb * 3.4, in.ink.rgb * 0.8, in.x), 1), on * step(in.x, 0.8));
    return float4(c.rgb * c.a, c.a);
}

// How far the picture is pushed aside there, in its own pixels.
struct Bend { float4 at [[position]]; float2 from; float ring [[flat]]; float wide [[flat]]; float push [[flat]]; float heave [[flat]]; float size [[flat]]; };
vertex Bend bendVertex(const device Burst* bursts [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Burst b = bursts[i];
    const Heat h = heatOf(b, v);
    if (h.x < 0) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0 };
    const float wide = b.size * 1.4, px = pixelsPerUnit(v);
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * (max(h.ring, b.size) + wide * 2.2);
    return { float4(onScreen(b.at + o, v), 0, 1), o, h.ring, wide, b.size * BENDS[h.kind] * px * (1 - h.x) * (1 - h.x), h.kind == 1 ? b.size * 0.22 * px * sin(M_PI_F * min(1.0, h.x * 1.6)) : 0, b.size };
}
fragment float2 bendFragment(Bend in [[stage_in]]) {
    const float far = max(length(in.from), 1e-3), x = (far - in.ring) / in.wide, y = far / (in.size * 1.3);
    // Nothing at the ring itself, nor much steeper than half a pixel a pixel, or what is pushed would come apart.
    const float push = in.push * max(x, 0.0) * x * exp(-x * x) + in.heave * y * exp(-y * y * 1.5) * 2;
    return in.from / far * (abs(push) < 0.25 ? 0 : push);
}
