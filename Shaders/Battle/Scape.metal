// The ground as a camera sees it from straight above. It is dear, and nothing on it moves but water, so each display has it drawn a strip at a time into a plate that lasts
// (Scape.swift), and lays that under every picture (plateFragment). A strip is drawn as a picture of its own: first what lies on the land, then the land.

// What a landform is made of (Ground.Country): what each stuff reflects, from the finest noise up.
struct Country {
    float4 dry, lush, soil, rock, sand, leaf, deep, roof;
    float farms;                // how much of the level land is under the plough
    float crag;                 // the slope at which rock comes through
    float snow;                 // from what part of its height on it is white
    float strata, ripple;       // how plainly the rock lies in beds, and the sand in ripples
    float fir;                  // how many of its trees are conifers
    float dust, stony;          // how readily it blows away; how much of the level ground is bare stone
    float scrub, crown;         // how many bushes and boulders are strewn over it; how broad its trees grow, against those of a wet country
    float bottom, top;          // units of height
    float turn;                 // which way its fields lie
    uint paved;                 // a city stood here
    float2 under;               // what lies straight under the camera, and how high that hangs, in units
    float aloft;
};
constexpr sampler again(filter::linear, mip_filter::linear, address::repeat);
constexpr sampler plate(filter::nearest, address::clamp_to_edge);

// Noise that repeats: r and g two of a smooth kind, b billows, a the finest grain. Each 0 to 1 about a half.
static inline float wound(float2 p, int period, uint seed) {
    const int2 i = int2(floor(p));
    const float2 f = p - floor(p), u = f * f * f * (f * (f * 6 - 15) + 10);
    float at[4];
    for (int k = 0; k < 4; k++) {
        const int2 o = int2(k & 1, k >> 1), c = (i + o + period * 64) % period;
        const float a = 6.2831853 * unit(pcg3(uint3(c.x, c.y, seed)).x);
        at[k] = dot(float2(cos(a), sin(a)), f - float2(o));
    }
    return mix(mix(at[0], at[1], u.x), mix(at[2], at[3], u.x), u.y);
}
static inline float woundUp(float2 q, int period, int octaves, uint seed) {
    float sum = 0, a = 0.75;
    for (int k = 0; k < octaves; k++) { sum += a * wound(q * period, period, seed + k); a *= 0.5; period *= 2; }
    return saturate(0.5 + 0.5 * sum);
}
kernel void grain(texture2d<float, access::write> out [[texture(0)]], uint2 id [[thread_position_in_grid]]) {
    const float2 q = (float2(id) + 0.5) / out.get_width();
    float billow = 0, a = 0.6;
    for (int period = 9; period < 60; period *= 2) {
        const float2 p = q * period, i = floor(p);
        float near = 9;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
            const float2 c = i + float2(x, y), w = c - period * floor(c / period);
            near = min(near, distance(p, c + rand3(uint3(uint2(w), period)).xy));
        }
        // Round at the top, or every billow would have a speck of light in its middle.
        billow += a * (1.02 - sqrt(near * near + 0.02));
        a *= 0.42;
    }
    out.write(float4(woundUp(q, 5, 7, 11), woundUp(q, 7, 6, 57), saturate(billow), woundUp(q, 64, 3, 91)), id);
}
// leanOf (Optic.metal), for a strip, whose own middle is not the picture's.
static inline float2 leansBy(constant Country& c, float2 at, float high) { return (at - c.under) * high / c.aloft; }
static inline float4 grainAt(texture2d<float> t, float2 at, float size) { return t.sample(again, at / size); }
// The same turned, so that two sizes of it never line up.
static inline float4 grainTurned(texture2d<float> t, float2 at, float size) { return t.sample(again, float2(at.x * 0.8 - at.y * 0.6, at.x * 0.6 + at.y * 0.8) / size + 0.37); }

// Of each cell: how steep the light must fall to come over the hills towards the sun; and how much higher it lies than the ground 60 units about it, and 14.
kernel void horizon(texture2d<float> relief [[texture(0)]], texture2d<float, access::write> rise [[texture(1)]], constant float2& size [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const float2 at = (float2(id) + 0.5) / float2(rise.get_width(), rise.get_height()) * size;
    const float h = relief.sample(ground, at / size).r;
    float steep = -1, far = 0, near = 0;
    for (float d = 2.5; d < 760; d += max(1.5, d * 0.045)) steep = max(steep, (relief.sample(ground, (at - SUNRISE * d) / size).r - h) / d);
    for (int k = 0; k < 12; k++) { const float2 o = turned(k * 0.5236); far += relief.sample(ground, (at + o * (k & 1 ? 60 : 34)) / size).r; near += relief.sample(ground, (at + o * (k & 1 ? 14 : 7)) / size).r; }
    rise.write(float4(steep, h - far / 12, h - near / 12, 0), id);
}

// First, what lies on the land, each as the most of all that is there: r how much of the sun is kept off, g a road, 1 in its middle, b rubble.
fragment float4 umbraFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant Rules& r [[buffer(1)]], texture2d<float> rise [[texture(0)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float s = heightOf(v), steep = s / sqrt(1 - s * s);
    return float4(smoothstep(-0.035, 0.035, rise.sample(ground, at / r.size).r - steep), 0, 0, 1);
}

struct Roof { float2 at, way, half_; float high; uint seed; };              // Ground.Roof
struct Cast { float4 at [[position]]; float2 on; float2 half_ [[flat]]; float px [[flat]]; float3 lays [[flat]]; };
// The shadow of a box: the plot itself, moved, and what each of its sides sweeps over.
vertex Cast roofCastVertex(const device Roof* roofs [[buffer(0)]], constant Look& v [[buffer(1)]], uint k [[vertex_id]], uint i [[instance_id]]) {
    const Roof b = roofs[i];
    const uint piece = k / 6, c = uint3(0, 1, 2)[k % 3] + (k % 6 > 2 ? 1 : 0);
    const float2 side = float2(-b.way.y, b.way.x), falls = shadowOf(v) * b.high;
    const float2 corner[4] = { float2(-1, -1), float2(1, -1), float2(1, 1), float2(-1, 1) };
    float2 p;
    if (piece == 4) { const float2 o = float2(c & 1 ? 1 : -1, c & 2 ? 1 : -1) * b.half_; p = b.way * o.x + side * o.y + falls; }
    else { const float2 o = corner[(piece + (c & 1)) % 4] * b.half_; p = b.way * o.x + side * o.y + (c & 2 ? falls : 0); }
    return { float4(onScreen(b.at + p, v), 0, 1), 0, 1, 1, float3(1, 0, 0) };
}
// What stands or lies along a line: a road, and rubble under a ruin, as broad as they are; a wall's shadow, what it sweeps over.
vertex Cast lineCastVertex(const device Mark* marks [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Mark m = marks[i];
    const float px = pixelsPerUnit(v), far = length(m.b - m.a);
    const float2 way = far > 0.01 ? (m.b - m.a) / far : float2(1, 0), side = float2(-way.y, way.x);
    if (m.kind == ROAD) {
        const float reach = 5;
        const float2 on = float2(corner & 2 ? far + 0.6 : -0.6, corner & 1 ? reach : -reach);
        return { float4(onScreen(m.a + way * on.x + side * on.y, v), 0, 1), float2(0, on.y), float2(1, 3.4), px, float3(0, 1, 0) };
    }
    if (m.kind == BRIDGE) return { float4(onScreen((corner & 2 ? m.b : m.a) + shadowOf(v) * 3.5 + side * (corner & 1 ? 0.5 : -0.5) * m.width, v), 0, 1), 0, 1, 1, float3(1, 0, 0) };
    return { float4(0, 0, -9, 1), 0, 0, 0, 0 };
}
vertex Cast rubbleVertex(const device Mark* marks [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Mark m = marks[i];
    if (m.kind != RUIN) return { float4(0, 0, -9, 1), 0, 0, 0, 0 };
    const float far = length(m.b - m.a);
    const float2 way = far > 0.01 ? (m.b - m.a) / far : float2(1, 0), side = float2(-way.y, way.x), on = float2(corner & 2 ? far + 5 : -5, corner & 1 ? 5 : -5);
    return { float4(onScreen(m.a + way * on.x + side * on.y, v), 0, 1), on - float2(far * 0.5, 0), float2(far * 0.5 + 5, 5), pixelsPerUnit(v), float3(0, 0, 1) };
}
// How high what stands along a line is, and half how thick.
static inline float highOf(uint kind, uint i) { const float u = unit(pcg3(uint3(i, 5, 3)).x); return kind == WALL ? 9.0 : 2.5 + 5 * u; }
static inline float thickOf(uint kind) { return kind == WALL ? 1.15 : 0.6; }
vertex Cast wallCastVertex(const device Mark* marks [[buffer(0)]], constant Look& v [[buffer(1)]], uint k [[vertex_id]], uint i [[instance_id]]) {
    const Mark m = marks[i];
    if (m.kind != WALL && m.kind != RUIN) return { float4(0, 0, -9, 1), 0, 0, 0, 0 };
    const float2 way = (m.b - m.a) / max(length(m.b - m.a), 0.01), side = float2(-way.y, way.x) * thickOf(m.kind), falls = shadowOf(v) * highOf(m.kind, i);
    // Both of its long faces.
    const uint c = uint3(0, 1, 2)[k % 3] + (k % 6 > 2 ? 1 : 0);
    return { float4(onScreen((c & 1 ? m.b : m.a) + (k / 6 ? side : -side) + (c & 2 ? falls : 0), v), 0, 1), 0, 1, 1, float3(1, 0, 0) };
}
fragment float4 castFragment(Cast in [[stage_in]]) {
    const float2 d = in.half_ - abs(in.on);
    return float4(in.lays * (in.lays.g > 0 ? saturate(d.y / in.half_.y) : in.lays.b > 0 ? saturate(min(d.x, d.y) / 5) : 1), 1);
}

// Trees: how broad one's crown is and how high, in units, and whether it is a fir.
static inline bool firOf(Tree t, constant Country& c) { return fract(t.shade * 7.31 + t.at.x * 0.013) < c.fir; }
static inline float crownOf(Tree t, bool fir, constant Country& c) { return c.crown * (fir ? 2.2 + 1.5 * t.size : 1.6 + 1.9 * t.size * t.size + 1.6 * t.size); }
static inline float tallOf(Tree t, bool fir) { return fir ? 11 + 7 * t.size : 8 + 6 * t.size; }
struct Crown { float4 at [[position]]; float2 on; float radius [[flat]]; float px [[flat]]; float2 own [[flat]]; float burnt [[flat]]; uint fir [[flat]]; };
static inline float4 blazeAt(texture2d<float> blaze, float2 at) { return blaze.read(uint2(clamp(at / 8, float2(0), float2(blaze.get_width(), blaze.get_height()) - 1))); }
vertex Crown crownCastVertex(const device Tree* trees [[buffer(0)]], constant Look& v [[buffer(1)]], constant Country& c [[buffer(2)]], texture2d<float> blaze [[texture(0)]],
                             uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Tree t = trees[i];
    const bool fir = firOf(t, c);
    const float burnt = smoothstep(0.1, 0.5, blazeAt(blaze, t.at).b), radius = crownOf(t, fir, c) * mix(1.0, 0.14, burnt), tall = tallOf(t, fir) * mix(1.0, 0.6, burnt) * c.crown;
    // A crown is a ball on a stem, a fir a cone; each falls as a long oval.
    const float2 falls = shadowOf(v), way = SUNWARD, side = float2(-way.y, way.x);
    const float long_ = length(falls), low = fir ? 0.0 : (tall - radius * 1.5) * long_, high = tall * long_ + (fir ? 0.0 : radius * 0.4), half_ = 0.5 * (high - low) + radius * 0.5;
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1);
    return { float4(onScreen(t.at + way * (0.5 * (low + high) + o.x * half_) + side * o.y * radius, v), 0, 1), o, radius, pixelsPerUnit(v), float2(t.shade, fract(t.at.x * 0.37)), burnt, fir };
}
fragment float4 crownCastFragment(Crown in [[stage_in]]) {
    const float a = atan2(in.on.y, in.on.x), rough = 0.86 + 0.09 * sin(a * 5 + in.own.x * 40) + 0.06 * sin(a * 11 + in.own.y * 60);
    // A cone tapers away from its foot.
    const float d = in.fir ? 1 - abs(in.on.y) / max(0.5 - 0.5 * in.on.x, 0.02) : rough - length(in.on);
    return float4(saturate(d * in.radius * in.px + 0.5) * (in.fir ? step(-0.96, in.on.x) : 1.0), 0, 0, 1);
}

// Then the land itself, and what stands on it, seen from above. `lie`, for whatever is drawn over it: r how much sun comes there, g how far a crown or a roof hides what is
// beneath, b under water, its depth, up to a half, and 1 in lava.
struct Plate { float4 coat [[color(0)]]; float4 lie [[color(1)]]; };
// Exposed already: while the sun comes up, one strip of the plate is a little older than the next, and must not be darker for it.
static inline float3 platedAs(constant Look& v, float3 lit, float warm) { return v.optic == THERMAL ? heatOf(warm) : lit * exposureOf(v); }

// Ploughland: in which plot a place lies, how far from its hedge, and how far along its rows and across them.
struct Plot { float2 on, mid; float edge; uint own; };
static inline Plot plotAt(float2 at, constant Country& c, texture2d<float> grain) {
    const float2 w = at + 90 * (grain.sample(again, at / 1900, level(6)).rg - 0.5), q = float2(w.x * cos(c.turn) + w.y * sin(c.turn), w.y * cos(c.turn) - w.x * sin(c.turn));
    const float row = floor(q.y / 118), v = q.y - row * 118;
    const float3 u = rand3(uint3(uint(int(row) + 512), 3, 77));
    const float wide = 150 + 90 * u.x, x = q.x + u.y * wide, col = floor(x / wide), s = x - col * wide;
    const uint own = pcg3(uint3(uint(int(row) + 512), uint(int(col) + 512), 9)).x;
    const float3 w3 = rand3(uint3(own, 4, 4));
    // Some are parted in two again.
    const bool parts = w3.x < 0.55, along = w3.y < 0.5;
    const float cut = parts ? (along ? wide : 118.0) * (0.35 + 0.3 * w3.z) : -1, z = along ? s : v;
    const float edge = min(min(min(s, wide - s), min(v, 118 - v)), parts ? abs(z - cut) : 1e3);
    const float2 m = float2((col + 0.5) * wide - u.y * wide, (row + 0.5) * 118);
    return { along ? float2(v, s) : float2(s, v), m.x * float2(cos(c.turn), sin(c.turn)) + m.y * float2(-sin(c.turn), cos(c.turn)), edge, own + (parts && z > cut ? 77777u : 0u) };
}

// How much of a hedge there is at a place, 0 to 1: not every plot has one.
static inline float hedgeOf(Plot p, float2 at, texture2d<float> grain) {
    return step(0.35, fract(rand3(uint3(p.own, 1, 1)).z * 7 + 0.2)) * smoothstep(2.6, 1.7, p.edge + 3.4 * (grainAt(grain, at, 57).b - 0.42));
}
// A plot is worked or it is not, by what lies in its middle.
static inline bool worked(Plot p, constant Country& c, constant Rules& r, texture2d<float> grain, texture2d<float> relief, texture2d<float> land) {
    return rand3(uint3(p.own, 1, 1)).x < c.farms * smoothstep(0.40, 0.52, grain.sample(again, p.mid / 1150, level(0)).g + 0.08) * smoothstep(0.26, 0.14, length(slopeAt(relief, p.mid, r.size).yz))
        && land.sample(ground, p.mid / r.size, level(0)).g < 0.2;
}
// Bushes and boulders, one at the most to each square of `apart` units: rgb how it faces the light, its share of the pixel, and what it is; a its shadow on the ground.
static inline float4 strewn(float2 at, float apart, float many, uint seed, constant Look& v) {
    const float2 g = floor(at / apart), falls = shadowOf(v);
    const float px = pixelsPerUnit(v);
    float4 s = 0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        const float3 u = rand3(uint3(uint2(int2(g) + int2(x, y) + 4096), seed)), w = rand3(uint3(uint2(int2(g) + int2(x, y) + 4096), seed + 1));
        if (u.z > many) continue;
        const float2 o = at - (g + float2(x, y) + 0.15 + 0.7 * u.xy) * apart;
        const float size = apart * (0.045 + 0.13 * w.x * w.x), a = atan2(o.y, o.x), edge = size * (0.85 + 0.16 * sin(a * 3 + 6 * w.y) + 0.10 * sin(a * 7 + 6 * w.z)), far = length(o);
        // The shadow lies from its foot to where its top falls.
        const float2 to = falls * size * 1.1;
        s.a = max(s.a, saturate((size * 0.85 - length(o - to * saturate(dot(o, to) / max(dot(to, to), 1e-3)))) * px + 0.5));
        const float on = saturate((edge - far) * px + 0.5);
        if (on > s.g) s.rgb = float3(max(facingOf(v, -o / size * 1.1), 0.0), on, w.y);
    }
    return s;
}

static inline float roughOf(float2 at, float2 size, texture2d<float> grain) { return size.x * (grainAt(grain, at, 41).a + 0.8 * grainTurned(grain, at, 73).b) + size.y * grainTurned(grain, at, 230).r; }

fragment Plate scapeFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant Rules& r [[buffer(1)]], constant Country& c [[buffer(2)]], texture2d<float> relief [[texture(0)]],
                             texture2d<float> bedrock [[texture(1)]], texture2d<float> wet [[texture(2)]], texture2d<float> land [[texture(3)]], texture2d<float> rise [[texture(4)]],
                             texture2d<float> grain [[texture(5)]], texture2d<float> laid [[texture(6)]], texture2d<float> wear [[texture(7)]], texture2d<float> blaze [[texture(8)]],
                             constant float2* environs [[buffer(3)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span, q = at / r.size;
    const float3 h = slopeAt(relief, at, r.size);
    const float2 in_ = smoothAt(wet, at, r.size).xy;
    const float3 on = laid.read(uint2(in.at.xy)).rgb, up = rise.sample(ground, q).rgb;
    const float4 n0 = grainAt(grain, at, 1150), n1 = grainTurned(grain, at, 260), n2 = grainAt(grain, at, 71), n3 = grainTurned(grain, at, 23), trod = smoothAt(wear, at, r.size);
    const float steep = length(h.yz), high = saturate((h.x - c.bottom) / (c.top - c.bottom)), shore = in_.x, fine = n2.a - 0.5, woods = smoothAt(land, at, r.size).g * (c.paved ? 0.3 : 1.0);

    // Grass: lush in the hollows and by the water, dry on the ridges.
    const float moist = 0.42 + 1.5 * (n0.r - 0.5) + 0.6 * exp(min(shore, 0.0) / 26) - clamp(up.g * 0.030, -0.3, 0.45) + 0.5 * (n1.g - 0.5);
    float3 skin = mix(c.dry.rgb, c.lush.rgb, smoothstep(0.15, 0.85, moist));
    skin *= 1 + 0.9 * (n1.r - 0.5) + 1.1 * fine + 0.7 * (n3.a - 0.5);
    skin = mix(skin, skin * float3(0.62, 0.70, 0.55), smoothstep(0.60, 0.80, n2.g + 0.25 * (n0.g - 0.5)) * 0.8);
    float4 strew = 0;
    float strewnOn = 0;
    float2 lumps = float2(0.8, 1.2);
    float holds = 0.25, damp = moist;

    // Fields, on level land that is clear.
    float hedge = 0, wild = 1, shade = on.r;
    if (c.farms > 0 && steep < 0.34 && shore < -7 && woods < 0.2) {
        const Plot p = plotAt(at, c, grain);
        const float3 u = rand3(uint3(p.own, 1, 1));
        if (worked(p, c, r, grain, relief, land)) {
            wild = 0;
            const float rows = sin(p.on.y * 2.8), far = smoothstep(1.8, 4.0, 2.2 * pixelsPerUnit(v));
            float3 crop;
            if (u.y < 0.26) { crop = c.soil.rgb * (0.80 + 0.16 * rows * far + 0.5 * (n1.g - 0.5)); lumps = float2(0.7, 0.4); holds = 0.55; }
            else if (u.y < 0.50) { crop = float3(0.30, 0.225, 0.10) * (1 + 0.12 * rows * far); lumps = float2(0.25, 0.2); }
            else if (u.y < 0.68) { crop = float3(0.20, 0.175, 0.085); lumps = float2(0.3, 0.5); }
            else { crop = mix(c.lush.rgb, float3(0.075, 0.115, 0.030), 0.6) * (1 + 0.10 * rows * far); lumps = float2(0.3, 0.3); damp += 0.2; }
            // The tracks the carts leave through it.
            const float cart = abs(fract(p.on.y / 27 + u.z) - 0.5) * 27;
            crop *= 1 - 0.22 * smoothstep(0.55, 0.25, abs(cart - 1.6)) * step(0.3, u.y);
            crop *= 1 + 0.35 * (n1.r - 0.5) + 0.8 * fine;
            skin = mix(skin, crop, smoothstep(0.8, 1.8, p.edge));
            hedge = hedgeOf(p, at, grain);
            const float2 back = at - shadowOf(v) * 2.6;
            shade = max(shade, hedgeOf(plotAt(back, c, grain), back, grain) * 0.9);
        }
    }
    // Under trees, dead leaves and shade.
    skin = mix(skin, c.leaf.rgb * 0.8 + c.soil.rgb * 0.25, 0.75 * smoothstep(0.12, 0.45, woods + 0.3 * (n2.r - 0.5)));

    // Bare stone and earth, where it is steep, or stony; and beds in the rock.
    const float bare = smoothstep(c.crag, c.crag + 0.16, steep + 0.42 * (n1.b - 0.5) + 0.30 * (n2.r - 0.5)), stones = 0.8 * c.stony * wild * smoothstep(0.50, 0.72, n1.r + 0.45 * (n2.g - 0.5) + 0.5 * (n3.b - 0.45) + 0.012 * up.g);
    float3 rock = c.rock.rgb * (0.85 + 0.9 * (n2.b - 0.4) + 1.1 * fine + 0.5 * (n3.r - 0.5));
    if (c.strata > 0) {
        const float bed = grain.sample(again, float2((h.x + 3 * (n1.r - 0.5)) / 47, 0.31)).a, broad_ = grain.sample(again, float2(h.x / 260, 0.77)).r;
        rock *= 1 + c.strata * (1.7 * (bed - 0.5) + 1.8 * (broad_ - 0.5));
    }
    const float rocky = max(bare, stones);
    skin = mix(skin, mix(c.soil.rgb * 1.1, rock, smoothstep(0.15, 0.6, rocky)), smoothstep(0.0, 0.5, rocky));
    lumps = mix(lumps, float2(1.5, 2.5), rocky);
    holds = mix(holds, 0.85, rocky);
    // Sand that the wind has combed.
    if (c.ripple > 0) {
        const float open = c.ripple * (1 - rocky) * smoothstep(-2.0, -12.0, shore);
        skin = mix(skin, c.sand.rgb * (1 + 0.22 * (n1.r - 0.5) + 0.35 * fine), open);
        lumps = mix(lumps, float2(0.10, 0.4), open);
        holds = mix(holds, 0.4, open);
    }
    if (c.paved) {
        const float worn = 1 - smoothstep(0.52, 0.66, n1.r + 0.2 * (n2.g - 0.5));
        skin = mix(skin, c.soil.rgb * (0.95 + 0.8 * fine + 0.5 * (n1.g - 0.5)), 0.85 * worn);
        holds = mix(holds, 0.6, worn);
    }
    const float white = smoothstep(c.snow, c.snow + 0.10, high + 0.35 * (n1.r - 0.5) + 0.12 * (n2.g - 0.5) - 0.4 * smoothstep(0.6, 1.2, steep));
    skin = mix(skin, float3(0.60, 0.63, 0.67) * (0.94 + 0.3 * fine + 0.3 * (n1.g - 0.5)), white);
    lumps = mix(lumps, float2(0.15, 1.2), white);

    // What men have laid on it, worn into it, and blown out of it.
    const float road = on.g, track = smoothstep(0.03, 0.30, road + 0.35 * (n2.r - 0.5)) * (1 - 0.35 * smoothstep(0.55, 0.85, road) * step(0.42, n2.g));
    skin = mix(skin, mix(c.soil.rgb, c.sand.rgb, 0.55) * (1.0 + 0.7 * fine - 0.22 * smoothstep(0.16, 0.0, abs(road - 0.46))), 0.86 * track);
    // Its verges, uncut and dark: without them a road is lost in a ripe field.
    if (FED) skin = mix(skin, mix(c.lush.rgb, c.soil.rgb, 0.4) * (0.55 + 0.5 * fine), 0.75 * smoothstep(0.01, 0.08, road) * (1 - smoothstep(0.16, 0.34, road + 0.2 * (n2.r - 0.5))));
    holds = mix(holds, 0.9, track);
    lumps *= 1 - 0.7 * track;
    const float ruins = smoothstep(0.18, 0.55, on.b + 0.8 * (n2.b - 0.45));
    skin = mix(skin, mix(c.rock.rgb, c.roof.rgb, 0.35 * step(0.55, n2.g)) * (0.65 + 1.3 * (n3.b - 0.4) + 0.6 * fine), 0.9 * ruins);
    lumps = mix(lumps, float2(2.6, 0.5), ruins);
    holds = mix(holds, 0.8, ruins);
    const float mud = smoothstep(0.15, 0.75, trod.r + 0.55 * (n2.r - 0.5) + 0.3 * (n1.g - 0.5)) * smoothstep(0.02, 0.12, trod.r);
    skin = mix(skin, c.soil.rgb * (0.72 + 0.8 * fine), 0.88 * mud * (1 - white * 0.5));
    // A crater: what is dug out of the ground since it was made lies dark about it.
    // For the camera no crater is a disc: its edge is as the ground broke, and what it threw out lies paler to one side of it, each to its own.
    const float2 qd = FED ? q + (float2(n3.r, n3.g) - 0.5) * 7.0 / r.size + (float2(n2.g, n2.a) - 0.5) * 2.5 / r.size : q, qt = q - turned(6.2831853 * n0.g) * 4.5 / r.size;
    if (FED) skin = mix(skin, c.soil.rgb * (1.0 + 0.5 * fine), 0.55 * smoothstep(0.15, 0.6, bedrock.sample(ground, qt).r - relief.sample(ground, qt).r + 0.4 * (n3.b - 0.5)));
    const float dug = bedrock.sample(ground, qd).r - relief.sample(ground, qd).r, torn = smoothstep(0.10, 0.55, abs(dug) + 0.5 * (n2.b - 0.4));
    skin = mix(skin, c.soil.rgb * (0.48 + 0.6 * fine), torn * 0.92);
    skin = mix(skin, float3(0.030, 0.026, 0.024) * (1 + fine), 0.8 * smoothstep(0.35, 0.9, dug));
    const float ash = blaze.sample(ground, q).b;
    skin = mix(skin, float3(0.032, 0.030, 0.029) * (1 + 1.4 * fine), 0.92 * smoothstep(0.15, 0.7, ash + 0.6 * (n2.r - 0.5)));

    // The shore: a strip of sand or mud, darker where it is wet; then water, which shows its bed only where it is shallow.
    const float bank = smoothstep(-2.4, -0.6, shore - 1.2 + 16 * max(n1.r + 0.5 * (n2.g - 0.5) - 0.47, 0.0));
    skin = mix(skin, c.sand.rgb * (0.85 + 0.7 * fine) * mix(1.0, 0.55, smoothstep(-1.6, -0.3, shore)), bank * (1 - 0.8 * rocky) * (1 - track));
    const float lot = max(shore, 0.0), swims = saturate(shore * pixelsPerUnit(v) + 0.5), clear_ = exp(-lot / 2.2);
    const float3 pool = mix(c.deep.rgb * (0.9 + 0.5 * (n1.r - 0.5)), c.sand.rgb * 0.36, 0.7 * clear_);
    skin = mix(skin, pool, swims);
    lumps *= 1 - swims;
    float2 slope = h.yz * (1 - swims);
    // Bushes, or boulders where the ground is stony, thin on the fields and none on a track.
    if (c.scrub > 0 && swims < 0.5) {
        const float many = c.scrub * (0.04 + 0.96 * wild) * (1 - 0.9 * max(track, mud)) * smoothstep(-1.0, -5.0, shore) * smoothstep(0.42, 0.66, n1.g + 0.5 * (n0.g - 0.5));
        const float4 low = strewn(at, 19, 0.8 * many, 301, v), small = strewn(at, 6.1, 0.6 * many * many, 302, v);
        shade = max(shade, max(low.a, small.a));
        for (int k = 0; k < 2; k++) {
            const float4 s = k ? small : low;
            const bool stone = fract(s.b * 5.3) < saturate(rocky * 1.5 + 0.45 * c.stony);
            const float3 of = stone ? c.rock.rgb * 1.15 : mix(c.leaf.rgb, c.dry.rgb, 0.45 * s.b);
            strew = mix(strew, float4(of * (0.8 + 1.2 * fine), s.r), s.g);
            strewnOn = max(strewnOn, s.g);
        }
    }

    if (FED) {
        // Nothing is of one tone for more than a few paces: dry against damp, worn against overgrown, at 160 metres, 40, 10 and 2; and no ground is as pale or as pure as its name.
        const float wide = 0.5 * lattice(at / 410 + 0.3 * lattice(at / 130, 212), 211) + 0.5 * lattice(at / 97, 213), near = 0.40 * lattice(at / 26, 214) + 0.33 * lattice(at / 6.3, 215) + 0.27 * lattice(at / 1.9, 221);
        // Dry country is the palest, and is tamed the most; where there are fields they keep what they had.
        const float much = c.ripple > 0 ? 1.0 : 0.4, grey = dot(skin, float3(0.3, 0.6, 0.1)), pale = c.ripple > 0 ? max(grey - 0.13, 0.0) : 0.0;
        skin = mix(float3(grey), skin, mix(0.96, 0.66, smoothstep(0.0, 0.10, pale))) * (grey - pale * 0.62) / max(grey, 1e-3);
        skin *= 1 + much * (0.42 * wide + 0.48 * near - 0.45);
        skin = mix(skin, mix(c.dry.rgb, c.leaf.rgb, 0.55) * (0.5 + near), 0.5 * much * smoothstep(0.52, 0.70, 0.45 * lattice(at / 61, 216) + 0.35 * lattice(at / 15, 217) + 0.20 * lattice(at / 3.1, 218)) * (1 - max(track, swims)));
        // About a place under siege the land is what men have made of it.
        const bool sat = environs[12].x > 0;
        if (!sat) skin = mix(skin, skin * float3(0.60, 0.62, 0.66), smoothstep(0.55, 0.72, 0.6 * lattice(at / 170, 219) + 0.4 * lattice(at / 21, 220)) * (1 - swims));
        // Its hills are swells of the ground to it, not ranges: or their lee sides lie over the picture like stains.
        if (sat) slope *= 0.4;
        // And it keeps the colour it has: the camera's sun stands higher here, and whitens what it shines on.
        if (sat) skin = max(mix(float3(dot(skin, float3(0.3, 0.6, 0.1))), skin, c.ripple > 0 ? 1.45 : 1.10) * (c.ripple > 0 ? float3(0.90, 0.82, 0.76) : float3(0.90, 0.86, 0.80)), 0.004);
        // A moat is no pond: weed along its banks, silt where the bridge stands, and no two stretches of it of one depth.
        if (sat && swims > 0) skin = mix(skin, mix(mix(float3(0.030, 0.042, 0.026), float3(0.060, 0.058, 0.044), lattice(at / 14, 222)), skin, smoothstep(0.30, 0.70, 0.5 * lattice(at / 31, 223) + 0.5 * lattice(at / 5, 224) + 0.08 * shore)), swims * smoothstep(40.0, 30.0, shore));
        if (sat && swims < 0.5) {
            const SiegeEarth earth = { c.soil.rgb, c.sand.rgb, c.dry.rgb, c.lush.rgb, c.leaf.rgb, c.turn, c.ripple > 0 || c.dust > 0.7 };
            siegeLand(at, environs, earth, v, (1 - swims) * smoothstep(0.3, 0.1, woods) * smoothstep(0.34, 0.22, steep) * smoothstep(-3.0, -8.0, shore), wild, up.g, skin, shade, slope, lumps);
        }
    }
    const float e = max(0.45, 1 / pixelsPerUnit(v)), rough = (roughOf(at + SUNWARD * e, lumps, grain) - roughOf(at, lumps, grain)) / e + (!FED && c.ripple > 0 ? c.ripple * (1 - swims) * (1 - rocky) * 0.09 * smoothstep(0.35, 0.6, n1.g + 0.4 * (n2.r - 0.5)) * cos((dot(at, float2(cos(c.turn), sin(c.turn))) + 16 * (n1.r - 0.5) + 5 * (n2.g - 0.5)) * 2.9) : 0);
    slope += SUNWARD * clamp(rough, -1.2, 1.2) * 0.75;
    // Hedges are walls of leaves, with a shadow of their own.
    if (hedge > 0) skin = mix(skin, c.leaf.rgb * (0.8 + 1.2 * fine), hedge);
    const float hollow = 1 - 0.25 * saturate(-up.b * 0.12);
    const float3 light = skylight(v) * hollow + sunlight(v) * (1 - shade) * max(facingOf(v, slope), 0.0);
    float3 coat = max(skin, 0.004) * light;
    coat = mix(coat, strew.rgb * (skylight(v) + sunlight(v) * (1 - on.r) * strew.a), strewnOn);
    float lies = swims > 0.5 ? min(0.02 + lot / 60, 0.5) : 0;
    // By its warmth: the sun on dry slopes by day; by night stone and roads still give back what they took, wet grass has given all it had, and water is warmer than either.
    const float day = smoothstep(-0.05, 0.6, v.sun), dry_ = saturate(1.1 - damp), sunny = (1 - shade) * max(facingOf(v, slope), 0.0);
    float warm = mix(0.07 + 0.15 * holds + 0.04 * dry_, 0.10 + 0.09 * holds + 0.14 * sunny * (0.55 + 0.6 * dry_) + 0.05 * dry_, day) + 0.05 * fine + 0.05 * (n1.r - 0.5) + 0.02 * h.x / 100;
    warm = mix(warm, 0.10 + 0.03 * fine, 0.85 * white);
    warm = mix(warm, mix(0.175, 0.11, day) + 0.012 * (n1.r - 0.5), swims) + 0.028 * min(trod.b, 1.2) * (1 - swims) - 0.03 * mud;
    // Hot earth lies in clods, not in a haze.
    warm += 0.95 * trod.a * smoothstep(0.30, 0.62, 0.6 * trod.a + 0.9 * (n2.b - 0.3) + 0.8 * fine);
    // Lava, under a crust that has cracked.
    if (in_.y > -4) {
        const float runs = saturate(in_.y * pixelsPerUnit(v) + 0.5), crust = smoothstep(0.30, 0.62, n2.b + 0.3 * (n3.b - 0.4) + 0.12 * (n1.r - 0.5));
        coat = mix(coat, mix(float3(1.6, 0.30, 0.02) / exposureOf(v) * 1.4, float3(0.030, 0.026, 0.026) * light, crust), runs);
        warm = mix(warm + 0.25 * smoothstep(-4.0, 0.0, in_.y), mix(2.2, 0.75, crust), runs);
        lies = max(lies, runs);
    }
    Plate p;
    p.coat = float4(platedAs(v, coat, warm), 1);
    p.lie = float4(1 - shade, 0, lies, 1);
    return p;
}

// Bridges, walls and what is left of walls, from above.
struct Course { float4 at [[position]]; float2 on; float2 half_ [[flat]]; float px [[flat]]; uint kind [[flat]]; uint own [[flat]]; float2 way [[flat]]; };
vertex Course courseVertex(const device Mark* marks [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Mark m = marks[i];
    if (m.kind == ROAD) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0 };
    const float px = pixelsPerUnit(v), far = length(m.b - m.a), wide = m.kind == BRIDGE || m.kind == FORD ? m.width * 0.5 : thickOf(m.kind);
    const float2 way = far > 0.01 ? (m.b - m.a) / far : float2(1, 0), half_ = float2(far * 0.5 + (m.kind == WALL ? wide : 0), wide), on = float2(corner & 2 ? 1 : -1, corner & 1 ? 1 : -1) * (half_ + 1 / px);
    return { float4(onScreen((m.a + m.b) * 0.5 + way * on.x + float2(-way.y, way.x) * on.y, v), 0, 1), on, half_, px, m.kind, i, way };
}
fragment Plate courseFragment(Course in [[stage_in]], constant Look& v [[buffer(0)]], constant Country& c [[buffer(1)]], texture2d<float> grain [[texture(0)]]) {
    const float2 d = in.half_ - abs(in.on), at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    float a = saturate(min(d.x, d.y) * in.px + 0.5), warm = v.sun > 0 ? 0.30 : 0.19;
    const float4 n = grainAt(grain, at, 37);
    float3 skin = c.rock.rgb * (1.05 + 1.2 * (n.a - 0.5));
    if (in.kind == BRIDGE) {
        // Planks, and a rail down either side.
        const float plank = fract(in.on.x / 1.3), rail = step(d.y, 0.9);
        skin = float3(0.19, 0.145, 0.095) * (0.75 + 0.5 * unit(pcg3(uint3(uint(int(floor(in.on.x / 1.3)) + 999), in.own, 2)).x)) * (1 - 0.5 * smoothstep(0.14, 0.02, plank) * saturate(in.px - 1)) * (1 + 0.6 * (n.a - 0.5));
        skin = mix(skin, float3(0.24, 0.19, 0.13), rail);
    } else if (in.kind == FORD) {
        // The bed shows through, and the water breaks white over it, drawn out along the stream.
        const float2 run = float2(in.on.x, in.on.y);
        const float foam = smoothstep(0.60, 0.70, grain.sample(again, run / float2(34, 150) + 0.13).a + 0.25 * (grain.sample(again, run / float2(60, 190)).r - 0.5)), shoal = smoothstep(0.42, 0.62, grainTurned(grain, at, 63).b);
        a *= smoothstep(0.0, 15.0, d.y + 9 * (n.r - 0.5)) * smoothstep(1.0, 9.0, d.x + 6 * (n.g - 0.5)) * max(0.30 + 0.25 * shoal, 0.6 * foam);
        skin = mix(c.sand.rgb * 0.45, float3(0.55), foam);
        warm = 0.13;
    } else if (in.kind == RUIN) a *= step(0.30, n.r + 0.2 * (n.b - 0.5) + 0.12);
    Plate p;
    p.coat = float4(platedAs(v, skin * daylight(v, flatOf(v)), warm + 0.06 * (n.a - 0.5)) * a, a);
    p.lie = float4(1, 0, 0, 1) * a;
    return p;
}

struct Tiles { float4 at [[position]]; float2 on; float2 half_ [[flat]]; float2 way [[flat]]; float px [[flat]]; uint own [[flat]]; };
vertex Tiles roofVertex(const device Roof* roofs [[buffer(0)]], constant Look& v [[buffer(1)]], constant Country& c [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    Roof b = roofs[i];
    // The ridge runs along the longer side.
    if (b.half_.y > b.half_.x) { b.half_ = b.half_.yx; b.way = float2(-b.way.y, b.way.x); }
    const float px = pixelsPerUnit(v);
    const float2 on = float2(corner & 2 ? 1 : -1, corner & 1 ? 1 : -1) * (b.half_ + 0.5 + 1 / px);
    float2 at = b.at + b.way * on.x + float2(-b.way.y, b.way.x) * on.y;
    if (FED) at += leansBy(c, b.at, b.high);
    return { float4(onScreen(at, v), 0, 1), on, b.half_ + 0.35, b.way, px, b.seed };
}
fragment Plate roofFragment(Tiles in [[stage_in]], constant Look& v [[buffer(0)]], constant Country& c [[buffer(1)]], texture2d<float> grain [[texture(0)]]) {
    const float3 u = rand3(uint3(in.own, 6, 6));
    const float2 d = in.half_ - abs(in.on), side = float2(-in.way.y, in.way.x), at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float a = saturate(min(d.x, d.y) * in.px + 0.5), pitch = u.x < 0.2 ? 0.0 : 0.65;
    const bool hipped = u.y < 0.45;
    // It rises from each eave to the ridge.
    const bool end = hipped && d.x < d.y;
    const float2 slope = end ? -in.way * sign(in.on.x) * pitch : -side * sign(in.on.y) * pitch;
    const float4 n = grainAt(grain, at, 37);
    const float run = end ? in.on.x : in.on.y, rows = fract(run / 0.9);
    float3 skin = mix(c.roof.rgb, u.z < 0.3 ? float3(0.10, 0.105, 0.115) : u.z < 0.5 ? float3(0.23, 0.18, 0.11) : c.roof.rgb * 1.3, u.z < 0.5 ? 1.0 : u.y) * (0.85 + 0.3 * u.x + 0.7 * (n.a - 0.5) + 0.5 * (n.g - 0.5));
    if (pitch == 0) skin = mix(skin, float3(0.27, 0.25, 0.22), 0.6);
    skin *= 1 - 0.25 * smoothstep(0.3, 0.05, rows) * saturate(in.px * 0.5 - 0.8);
    const float ridge = pitch > 0 ? saturate((0.22 - abs(in.on.y)) * in.px + 0.5) * step(hipped ? in.half_.y : 0.0, d.x) : 0;
    skin *= 1 + 0.35 * ridge;
    const float2 stack = in.on - float2(in.half_.x * (0.3 + 0.4 * u.y), in.half_.y * 0.3);
    const float brick = pitch > 0 ? saturate((0.55 - max(abs(stack.x), abs(stack.y))) * in.px + 0.5) : 0;
    skin = mix(skin, float3(0.11, 0.07, 0.055), brick);
    Plate p;
    const float sunny = max(facingOf(v, slope), 0.0), warm = v.sun > -0.02 ? 0.17 + 0.24 * sunny : 0.13;
    p.coat = float4(platedAs(v, skin * daylight(v, sunny), warm + 0.05 * (n.a - 0.5) + 0.35 * brick) * a, a);
    p.lie = float4(1, 1, 0, 1) * a;
    return p;
}

// The walls under a roof, as far as they show: from each side of the plot to where the eaves are seen.
vertex Flank roofFlankVertex(const device Roof* roofs [[buffer(0)]], constant Look& v [[buffer(1)]], constant Country& c [[buffer(2)]], uint k [[vertex_id]], uint i [[instance_id]]) {
    const Roof b = roofs[i];
    const uint piece = k / 6, e = uint3(0, 1, 2)[k % 3] + (k % 6 > 2 ? 1 : 0);
    const float2 corner[4] = { float2(-1, -1), float2(1, -1), float2(1, 1), float2(-1, 1) }, side = float2(-b.way.y, b.way.x), o = corner[(piece + (e & 1)) % 4] * b.half_, out_ = piece & 1 ? b.way * (piece == 1 ? 1 : -1) : side * (piece == 2 ? 1 : -1);
    return { float4(onScreen(b.at + b.way * o.x + side * o.y + (e & 2 ? leansBy(c, b.at, b.high) : 0), v), 0, 1), float2((piece & 1 ? o.y : o.x), e & 2 ? b.high : 0), max(dot(out_, -SUNWARD), 0.0) * sqrt(1 - heightOf(v) * heightOf(v)), b.seed };
}
fragment Plate roofFlankFragment(Flank in [[stage_in]], constant Look& v [[buffer(0)]]) {
    Plate p;
    p.coat = float4(platedAs(v, flankOf(in.on, 0, in.own, pixelsPerUnit(v)) * (skylight(v) * 0.7 + sunlight(v) * in.light), 0.2), 1);
    p.lie = float4(1, 1, 0, 1);
    return p;
}

vertex Crown crownVertex(const device Tree* trees [[buffer(0)]], constant Look& v [[buffer(1)]], constant Country& c [[buffer(2)]], texture2d<float> blaze [[texture(0)]],
                         uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Tree t = trees[i];
    const bool fir = firOf(t, c);
    const float burnt = smoothstep(0.1, 0.5, blazeAt(blaze, t.at).b), radius = crownOf(t, fir, c) * mix(1.0, 0.4, burnt), px = pixelsPerUnit(v), reach = radius * 1.12 + 1 / px;
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * reach;
    const float2 at = FED ? t.at + o + leansBy(c, t.at, tallOf(t, fir) * c.crown * 0.7) : t.at + o;
    return { float4(onScreen(at, v), 0, 1), o / radius, radius, px, float2(t.shade, fract(t.at.x * 0.37)), burnt, fir };
}
fragment Plate crownFragment(Crown in [[stage_in]], constant Look& v [[buffer(0)]], constant Country& c [[buffer(1)]], texture2d<float> grain [[texture(0)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float far = length(in.on), a = atan2(in.on.y, in.on.x);
    const float4 n = grainAt(grain, at + in.own * 90, 34), stand = grainAt(grain, at, 420);
    const float leaves = grainTurned(grain, at + in.own * 50, 19).a - 0.5;
    float edge, puffs;
    if (in.fir) { const float arm = 0.5 + 0.5 * cos(a * (7 + floor(in.own.x * 4)) + in.own.y * 9); edge = 0.72 + 0.36 * arm; puffs = 0.55 * arm + 0.8 * (n.a - 0.5) + 0.3; }
    else { edge = 0.88 + 0.10 * sin(a * 5 + in.own.x * 40) + 0.08 * sin(a * 9 + in.own.y * 60) + 0.35 * (n.b - 0.45); puffs = 1.3 * (n.b - 0.4) + 0.6 * (n.a - 0.5) + 1.3 * leaves + 0.35; }
    // Seen by a camera it is no flower: wide on one side, bitten into on the other.
    if (FED) edge *= 0.90 + 0.20 * sin(a + in.own.y * 50) + 0.13 * sin(a * 2 + in.own.x * 70) + 0.55 * (n.r - 0.5);
    if (in.burnt > 0.5) edge *= 0.4 + 0.6 * step(0.8, cos(a * 5 + in.own.x * 9));
    const float solid = saturate((edge - far) * in.radius * in.px + 0.5);
    // A ball, or a cone, of leaves, that is brightest where it looks at the sun and dark where it does not.
    const float2 slope = in.fir ? -in.on / max(far, 0.05) * 1.6 : -in.on * 1.15 / sqrt(max(1.15 - far * far, 0.12));
    const float sunny = max(facingOf(v, slope), 0.0) * saturate(0.35 + 1.1 * puffs);
    const float3 hue = c.leaf.rgb * mix(float3(0.80, 0.82, 0.86), float3(1.42, 1.18, 0.95), saturate(in.own.x * 0.7 + 1.6 * (stand.r - 0.4))) * (in.fir ? float3(0.62, 0.74, 0.85) : 1.0) * (0.7 + 0.7 * puffs);
    float3 skin = mix(hue, float3(0.022, 0.020, 0.020), in.burnt);
    if (FED) {
        // No wood is of one green: some are grey, some yellow, some nearly brown, here and there one is dead; and what the camera sees of all of them is mostly the dark between the leaves.
        const float3 u = rand3(uint3(uint(in.own.x * 65536), uint(in.own.y * 65536), 12));
        const float3 kin = u.x < 0.30 ? float3(1.45, 1.10, 0.95) : u.x < 0.55 ? float3(1.15, 0.98, 1.35) : u.x < 0.62 ? float3(1.75, 1.05, 1.0) : float3(0.85, 0.90, 0.95);
        skin *= kin * (0.55 + 0.75 * u.y) * mix(0.55, 1.35, smoothstep(0.30, 0.62, grainTurned(grain, at, 13).b + 0.3 * leaves));
    }
    Plate p;
    const float warm = mix(0.105, 0.13 + 0.09 * sunny, smoothstep(-0.05, 0.5, v.sun)) + 0.035 * (puffs - 0.4) + 0.15 * in.burnt;
    p.coat = float4(platedAs(v, skin * (skylight(v) * (0.45 + 0.75 * saturate(puffs)) + sunlight(v) * sunny * 1.15), warm) * solid, solid);
    p.lie = float4(1, 1, 0, 1) * solid;
    return p;
}

// The plate under a picture, with the shadows of whatever moves on it, and light on the water. `umbra`: how much of the sun is kept off by what moves.
fragment float4 plateFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant Rules& r [[buffer(1)]], constant float2& wind [[buffer(2)]], texture2d<float> coat [[texture(0)]],
                              texture2d<float> lie [[texture(1)]], texture2d<float> umbra [[texture(2)]], texture2d<float> grain [[texture(3)]], texture2d<float> reek [[texture(4)]]) {
    const uint2 id = uint2(in.at.xy);
    float3 c = coat.read(id).rgb / exposureOf(v);
    const float3 l = lie.read(id).rgb;
    // By day the thermal sight sets its black by the warm ground, so that what lives stands out from it.
    if (v.optic == THERMAL) c *= 1 - 0.5 * v.warm;
    if (v.optic == THERMAL && l.b <= 0) return float4(c, 1);
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    if (v.optic == SATELLITE) {
        const float3 sky = skylight(v), all = sky + sunlight(v) * flatOf(v);
        const float4 cloud = reek.sample(ground, (at - shadowOf(v) * 9) / r.size);
        const float dim = max(umbra.read(id).r, 0.6 * (1 - exp(-1.4 * (cloud.r + cloud.g * 0.6 + cloud.b)))) * l.r;
        c *= mix(float3(1), sky / all, dim * (l.b > 0 ? 0.4 : 1.0) * (1 - l.g));
    }
    if (l.b > 0 && l.b < 0.6) {
        // Two trains of small waves that cross. Where they stand steep enough together they throw the sun up, oftener towards the side it stands on.
        const float2 way = wind / max(length(wind), 1e-3), across = float2(-way.y, way.x), a = at - way * v.time * 1.7 + across * v.time * 0.5, b = at - way * v.time * 0.9 - across * v.time * 0.8;
        const float one = grainAt(grain, a, 118).r, two = grainTurned(grain, b, 83).g, wave = one + two - 1;
        if (v.optic == THERMAL) return float4(c * (1 + 0.6 * wave), 1);
        if (FED) {
            // From so high a river is one dark tone: the sky lies in it, more towards the sun, and the current draws slow streaks along it.
            const float streak = 0.6 * lattice(float2(dot(at, way) / 70 - v.time * 0.03, dot(at, across) / 4.2), 231) + 0.4 * lattice(float2(dot(at, way) / 23 - v.time * 0.07, dot(at, across) / 1.7), 232);
            const float sheen = saturate(0.5 - 0.9 * dot((at - v.center) / v.span, SUNWARD));
            return float4(c * mix(1.0, 0.50 + 0.22 * streak, saturate(l.b * 6)) + skylight(v) * (0.02 + 0.11 * sheen * sheen + 0.04 * streak + 0.02 * wave) * saturate(l.b * 6), 1);
        }
        const float glint = grainAt(grain, a, 45).a + grainTurned(grain, b, 38).a + 0.7 * wave - 0.10 * dot((at - v.center) / v.span, SUNWARD);
        c += skylight(v) * (0.05 + 0.16 * max(wave + 0.15, 0.0)) * saturate(l.b * 6);
        c += sunlight(v) * l.r * smoothstep(1.34, 1.46, glint) * 0.8 * saturate(l.b * 8);
    }
    return float4(c, 1);
}

// The last step of a photograph, and of a picture by warmth: the exposure, and how it comes up out of the dark and goes back. The coldest come last and go first.
kernel void expose(texture2d<float> picture [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant Look& v [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float3 c = picture.read(id).rgb * exposureOf(v);
    const float open = smoothstep(0.0, 1.0, v.dawn) * (1 - smoothstep(0.0, 0.95, v.dusk));
    if (v.optic == THERMAL) { const float shut = 1 - open; c *= saturate(1 - shut * 1.02 + max(c.g - shut * 1.2, 0.0) * 2); } else c *= open * open;
    // The picture's three channels are not equally fine, and a grey is to be grey.
    if (v.optic == THERMAL && all(abs(c - c.g) < 0.04 * c.g)) c = c.g;
    c *= min(1.0, BRIGHTEST / max(max(c.r, max(c.g, c.b)), 1e-3));
    c = shown(c, v.headroom) * lit(v);
    out.write(float4(v.encoded ? linearToSRGB(saturate(c)) : c, 1), id);
}
