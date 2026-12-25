// A burst itself: a flash with hard points, fire that breaks up as it cools, and a ring that bends whatever it passes.

static inline float lattice(float2 p, uint seed) {
    const int2 i = int2(floor(p));
    const float2 f = p - floor(p), s = f * f * (3 - 2 * f);
    const float4 h = float4(unit(pcg3(uint3(i.x, i.y, seed)).x), unit(pcg3(uint3(i.x + 1, i.y, seed)).x), unit(pcg3(uint3(i.x, i.y + 1, seed)).x), unit(pcg3(uint3(i.x + 1, i.y + 1, seed)).x));
    return mix(mix(h.x, h.y, s.x), mix(h.z, h.w, s.x), s.y);
}

// For how long each kind of burst shows, in seconds; how far its ring goes, in sizes; how hard it bends the picture.
constant float LASTS[5] = { 0.75, 2.0, 1.5, 0.4, 0.5 }, RINGS[5] = { 3.2, 2.9, 3.4, 2.3, 1.6 }, BENDS[5] = { 0.85, 0.95, 0.95, 0.55, 0.3 };
struct Heat { float age, x, ring; uint kind; };
static inline Heat heatOf(Burst b, constant Look& v) {
    const uint kind = min(b.kind & 255, 4u);
    const float age = since(b.born, v) - momentOf(b.seed) / v.rate, x = age / LASTS[kind];
    return { age, b.size <= 0 || age < 0 || x >= lingers(v) ? -1.0 : x, b.size * (0.35 + (RINGS[kind] - 0.35) * (1 - exp(-3.6 * x))), kind };
}

struct Blast { float4 at [[position]]; float2 from; float4 ink [[flat]]; float size [[flat]]; float age [[flat]]; float x [[flat]]; float ring [[flat]]; uint kind [[flat]]; uint seed [[flat]]; };
static inline Blast noBlast() { return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0, 0, 0 }; }
vertex Blast blastVertex(const device Burst* bursts [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Burst b = shown(bursts[i]);
    const Heat h = heatOf(b, v);
    if (h.x < 0) return noBlast();
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * (max(h.ring * 1.12, b.size * 2.2) + 3 * v.line / pixelsPerUnit(v));
    return { float4(onScreen(b.at + o, v), 0, 1), o, float4(inkOf(b.side, inks), 1), b.size, h.age, h.x, h.ring, h.kind, b.seed * 8191 + b.born };
}
fragment float4 blastFragment(Blast in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v), far = length(in.from), a = atan2(in.from.y, in.from.x);
    const float3 own = rand3(uint3(in.seed, 3, 5));
    const float2 u = in.from / in.size;
    float4 c = 0;
    const float2 dir = in.from / max(far, 1e-3);
    if (FED) {
        // What a camera has of a burst: for a few hundredths of a second a light with no shape, and then earth and smoke that spread, thin and are gone.
        if (in.kind == 4) return 0;
        const float puff = 0.5 * lattice(in.from / (0.9 + 0.02 * in.size) + own.yz * 40, in.seed) + 0.3 * lattice(in.from * 0.7 + own.zx * 30, in.seed + 1) + 0.2 * lattice(in.from * 2.9, in.seed + 3);
        const float cloud = smoothstep(0.25, 0.9, 1.25 - far / (in.size * (0.45 + 0.9 * in.x)) + 1.1 * (puff - 0.5)) * 0.62 * (1 - in.x) * (1 - in.x);
        const float lit = in.age < 0.07 ? smoothstep(1.0, 0.2, far / (in.size * 0.55 * (0.7 + 0.6 * puff))) * (1 - in.age / 0.07) : 0;
        const float3 smoke = mix(float3(0.09, 0.08, 0.07), float3(0.30, 0.29, 0.27), puff) * (daylight(v, flatOf(v)) + float3(0.02));
        if (v.optic == THERMAL) { const float gone = exp(-in.age * 9), a = saturate(cloud * (0.4 + 1.2 * gone)); return float4(mix(heatOf(mix(0.30, 1.0, gone)) * a, heatOf(1.6), lit), max(a, lit)); }
        return float4(mix(smoke * cloud, float3(3.2, 2.8, 2.0) / exposureOf(v), lit), max(cloud, lit));
    }
    // Fire: hot in the middle, thrown out in jets, eaten away by its own unevenness, in flat steps of heat with nothing between them.
    const float open = (1 - exp(-in.age * 14)) * (1 + 0.45 * in.x), wide = in.kind == 3 ? 0.7 : in.kind == 2 ? 1.3 : 1.0;
    if (length(u) < 2.1 && in.x < 0.95 && in.kind != 4) {
        const float jets = lattice(dir * (2.2 + 1.6 * own.y) + own.zx * 60, in.seed + 2);
        const float grain = 3.6 + 0.045 * in.size;
        const float2 p = in.from / grain * (1 - 0.45 * in.x);
        const float rough = 0.5 * lattice(p + own.yz * 40, in.seed) + 0.32 * lattice(p * 2.1 + float2(0, in.age * 3), in.seed + 1) + 0.18 * lattice(p * 4.3, in.seed + 3);
        const float hot = 1.1 - length(u) / (wide * max(open, 1e-3) * (0.55 + 0.9 * jets)) * 0.72 + (rough - 0.5) * (1.7 + 2.0 * in.x) - in.x * 2.2 - 4 * smoothstep(1.7, 2.1, length(u)), sharp = grain * px / (1.7 + 2.0 * in.x);
        const bool earth = in.kind == 1;
        const float3 steps[4] = { earth ? float3(0.10, 0.012, 0.055) : float3(0.34, 0.012, 0.03), earth ? float3(0.55, 0.05, 0.05) : float3(1.5, 0.12, 0.01), float3(2.9, 0.62, 0.02), float3(4.0, 2.5, 0.5) };
        const float at[4] = { 0.0, earth ? 0.22 : 0.14, earth ? 0.6 : 0.40, earth ? 0.95 : 0.78 };
        for (int k = 0; k < 4; k++) { const float in_ = saturate((hot - at[k]) * sharp + 0.5); c = mix(c, float4(steps[k], 1), in_); }
    }
    // The flash: a star with uneven points.
    const bool big = in.kind == 1 || in.kind == 2;
    const float flash = big ? 0.11 : 0.075;
    if (in.age < flash && in.kind != 4) {
        const float n = big ? 13 + floor(own.y * 9) : 5 + floor(own.y * 5), saw = abs(fract(a / 6.2831853 * n + own.z) - 0.5) * 2, long_ = unit(pcg3(uint3(uint(floor(a / 6.2831853 * n + own.z) + n) % uint(n), in.seed, 2)).x);
        const float edge = in.size * ((big ? 0.40 : 0.30) + (big ? 0.2 + 1.7 * long_ * long_ : 0.3 + 1.3 * long_) * pow(saw, big ? 1.6 : 3.4)) * (0.55 + 0.45 * smoothstep(0, 0.03, in.age)) * (big ? 0.95 : 1.0);
        c = mix(c, float4(4.0, 2.8, 0.8, 1), saturate((edge - far) * px * 0.7 + 0.5));
    }
    // A magazine goes on going up, a barrel at a time.
    if (in.kind == 2) for (uint k = 0; k < 9; k++) {
        const float3 w = rand3(uint3(in.seed, k, 41));
        const float t = (in.age - 0.12 - 1.1 * w.z) / (0.12 + 0.14 * w.x);
        if (t < 0 || t > 1) continue;
        const float2 o = in.from - turned(6.2831853 * (k + w.x) / 9) * in.size * (0.35 + 1.1 * w.y);
        const float d = length(o), reach = in.size * (0.16 + 0.22 * w.x) * (0.55 + 0.45 * t);
        const float hot = 1 - d / (reach * (0.35 + 1.3 * lattice(o / max(d, 1e-3) * 4.5 + 30 * w.yz, in.seed + k))) + 1.5 * (lattice(o / 2.6 + 50 * w.xy, in.seed + k) - 0.5) * (0.3 + t) - 0.9 * t * t;
        const float3 steps[4] = { float3(0.34, 0.012, 0.03), float3(1.5, 0.12, 0.01), float3(2.9, 0.62, 0.02), float3(4.0, 2.8, 0.8) };
        for (int j = 0; j < 4; j++) c = mix(c, float4(steps[j], 1), saturate((hot - 0.17 * j) * reach * px * 0.8 + 0.5));
    }
    // The ring, faintly, in the colour of whoever fired. It keeps inside the circle that bends the picture, where nothing is pushed.
    const float uneven = lattice(dir * 3.1 + own.xy * 50, in.seed + 5), fine = lattice(dir * 11 + own.yz * 50, in.seed + 6);
    const float line = v.line * mix(1.0, 0.4, in.x) * (in.kind == 3 ? 0.5 : in.kind == 0 ? 0.8 : 1.2) * (0.35 + 1.5 * fine);
    const float on = saturate(line * 0.5 + 0.5 - abs(far - in.ring * (0.87 + 0.10 * uneven + 0.03 * fine)) * px) * step(in.x * 1.5 - 0.12, 0.6 * uneven + 0.4 * fine);
    c = mix(c, float4(mix(in.ink.rgb * 1.3, in.ink.rgb * 0.3, in.x), 1), on * step(in.x, 0.8) * step(flash, in.age));
    return c;
}

// A burst as a camera sees it: a flash that is over at once, earth thrown out in clods along rays and falling back, and smoke that turns grey as the fire in it goes out. What is left
// of it hangs in the air (Reek.metal) and lies on the ground.
fragment float4 craterFragment(Blast in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v), far = length(in.from);
    const float3 own = rand3(uint3(in.seed, 3, 5));
    const float2 dir = in.from / max(far, 1e-3);
    const bool fiery = in.kind == 2;
    const float open = 1 - exp(-in.age * 7), jets = lattice(dir * 2.6 + own.zx * 60, in.seed + 2), fine = lattice(dir * 13 + own.yx * 60, in.seed + 4);
    const float2 p = in.from / (2.2 + 0.05 * in.size) * (1 - 0.3 * in.x) + own.yz * 40;
    const float rough = 0.5 * lattice(p, in.seed) + 0.3 * lattice(p * 2.1 + float2(0, in.age * 2), in.seed + 1) + 0.2 * lattice(p * 4.3, in.seed + 3);
    const float3 sky = skylight(v), sun = sunlight(v);
    float4 c = 0;
    if (v.optic == THERMAL) {
        // By its warmth it is one thing from the first moment to the last: a flash that floods what is near; a ball of fire that is torn as it opens, and goes from white to grey from its edge
        // inwards; and what hangs there then, which thins until nobody can say when it was gone. Nothing of it has an edge.
        const bool deep = in.kind == 1, great = deep || fiery;
        const float2 q = in.from / (0.20 * in.size + 1.0) + own.yz * 40, r = float2(0.8 * q.x - 0.6 * q.y, 0.6 * q.x + 0.8 * q.y) * 2.3, w = float2(0.6 * q.x + 0.8 * q.y, 0.6 * q.y - 0.8 * q.x) * 5.1;
        const float ball = in.size * (great ? 1.15 : 0.85) * (0.35 + 0.65 * open) * (0.80 + 0.40 * jets), torn = 0.46 * lattice(q + 0.5 * lattice(r, in.seed + 3) - dir * in.age * 0.6, in.seed) + 0.32 * lattice(r, in.seed + 1) + 0.22 * lattice(w, in.seed + 4);
        const float thick = smoothstep(1.05, 0.10, far / max(ball, 0.1) + 0.9 * (torn - 0.5)), cools = exp(-in.age * (deep ? 1.9 : fiery ? 1.1 : 5.0)) * (0.55 + 0.9 * thick);
        const float left = pow(saturate(1 - in.x), 1.5), a = saturate(thick * 1.3) * left * mix(0.55, 1.0, saturate(cools * 1.6));
        c = float4(heatOf(0.34 + 1.35 * cools), 1) * a;
        const float glare = far * (0.65 + 0.9 * torn) / in.size, flash = exp(-in.age / (great ? 0.09 : 0.04)) * exp(-3.0 * glare * glare / (great ? 1.4 : 0.35));
        return mix(c, float4(heatOf(2.4), 1), saturate(flash * 1.6));
    }
    // Earth.
    const float reach = in.size * open * (0.7 + 0.9 * jets + 0.5 * fine), clods = lattice(in.from / 0.9 + own.xy * 90, in.seed + 8);
    const float earth = saturate((1.15 - far / max(reach, 0.1) + 0.9 * (fine - 0.5) + 1.1 * (clods - 0.5) + 0.5 * (rough - 0.5) - 0.35) * 5) * smoothstep(1.0, 0.45, in.x) * (0.6 + 0.4 * smoothstep(0.3, 0.6, clods));
    if (earth > 0) c = float4(seen(v, 0, float3(0.075, 0.055, 0.038) * (0.6 + 0.8 * rough) * (sky + sun * flatOf(v)), mix(0.8, 0.24, saturate(in.age * 2.5))), 1) * earth;
    // Smoke, and the fire in it.
    const float ball = in.size * (0.35 + 0.75 * open) * (0.75 + 0.5 * lattice(dir * 2.6 + own.xy * 50, in.seed + 7)), dense = saturate((ball - far) / max(ball * 0.35, 0.5) + 1.3 * (rough - 0.5)) * smoothstep(1.0, 0.35, in.x);
    const float hot = (fiery ? 1.35 : 0.95) - in.x * (fiery ? 1.9 : 5.5) - 0.8 * far / max(ball, 0.1) + 1.2 * (rough - 0.5);
    const float lit = saturate(0.6 - 0.5 * dot(in.from, SUNWARD) / max(ball, 0.1) + 1.4 * (rough - 0.5));
    const float3 smoke = mix(float3(0.10, 0.092, 0.085), float3(0.32, 0.30, 0.28), saturate(in.x * 1.5)) * (fiery ? 0.5 : 1.0) * (sky * 1.1 + sun * (0.2 + 0.8 * lit) * 0.8);
    const float3 fire = mix(float3(0.9, 0.16, 0.02), float3(3.2, 1.7, 0.45), smoothstep(0.1, 0.8, hot)) / exposureOf(v);
    const float burns = smoothstep(0.0, 0.18, hot);
    c = mix(c, float4(seen(v, 0, mix(smoke, fire, burns), mix(0.32, 1.1 + 1.3 * saturate(hot), burns)), 1), dense);
    // For a frame or two it lights the ground about it.
    if (v.optic == SATELLITE && FED && in.age < 0.16) { const float near = saturate(1 - far / (in.size * 2.15)); c.rgb += float3(1.0, 0.80, 0.52) * 0.9 / exposureOf(v) * near * near * (1 - in.age / 0.16); }
    if (in.age < 0.075) c = mix(c, float4(seen(v, 0, float3(4.0, 3.3, 2.2) / exposureOf(v), 2.6), 1), saturate((in.size * (0.35 + 0.5 * fine) * (0.6 + 0.4 * smoothstep(0.0, 0.03, in.age)) - far) * px * 0.7 + 0.5));
    return c;
}

// How far the picture is pushed aside there, in its own pixels.
struct Bend { float4 at [[position]]; float2 from; float ring [[flat]]; float wide [[flat]]; float push [[flat]]; float heave [[flat]]; float size [[flat]]; };
vertex Bend bendVertex(const device Burst* bursts [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Burst b = shown(bursts[i]);
    const Heat h = heatOf(b, v);
    if (h.x < 0) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0 };
    const float wide = b.size * 1.4, px = pixelsPerUnit(v);
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * (max(h.ring, b.size) + wide * 2.8);
    return { float4(onScreen(b.at + o, v), 0, 1), o, h.ring, wide, b.size * BENDS[h.kind] * px * (1 - h.x) * (1 - h.x), h.kind == 1 ? b.size * 0.22 * px * sin(M_PI_F * min(1.0, h.x * 1.6)) : 0, b.size };
}
fragment float2 bendFragment(Bend in [[stage_in]]) {
    const float far = max(length(in.from), 1e-3), x = (far - in.ring) / in.wide, y = far / (in.size * 1.3);
    // Nothing at the ring itself, nor much steeper than half a pixel a pixel, or what is pushed would come apart.
    const float push = in.push * max(x, 0.0) * x * exp(-x * x) + in.heave * y * exp(-y * y * 1.5) * 2;
    return in.from / far * (abs(push) < 0.25 ? 0 : push);
}
