// What a front or a city is made of (Setting, in StrataCore): streets and yards, roofs with their shadows, trenches, wire and shell holes. Drawn by Sources/Strata/Battle/Fronts.swift.

// Something long and thin that lies on the ground, or is dug into it. `side`: whose it is, 4 for nobody's, and from bit 8 whose it was until `since`.
struct FrontSpan { float2 a, b; float width, from, stands, since; uint kind, side; };
// A house, by its roof. `side` likewise.
struct FrontHouse { float2 at, way, half_; float height, tone, stands, since; uint roof, side; float light, spare; };
struct FrontPlot { float2 at; uint kind; float tone; };
constant uint F_STREET = 0, F_KERB = 1, F_RAIL = 2, F_TRAM = 3, F_TRENCH = 6, F_PIT = 7, F_WIRE = 8;
constant uint R_GABLE = 0, R_HIP = 1, R_FLAT = 2, R_SAW = 3, R_TOWER = 4, R_CHURCH = 5, R_CELLAR = 6;

// In whose ink a thing is drawn, and how much of it shows: it goes over from the one to the other as the news of it spreads.
static inline float4 frontInk(uint side, float since_, constant float4* inks, constant Look& v) {
    const uint now = side & 255, was = side >> 8;
    const float4 a = was < 4 ? float4(inks[was].rgb, 1) : float4(0), b = now < 4 ? float4(inks[now].rgb, 1) : float4(0);
    return mix(a, b, smoothstep(0.0, 1.6, v.time - since_));
}
static inline float frontGrain(float2 p, uint s) {
    const float2 i = floor(p), f = p - i, u = f * f * (3 - 2 * f);
    const uint2 q = uint2(int2(i) + 32768);
    const float a = unit(pcg3(uint3(q, s)).x), b = unit(pcg3(uint3(q + uint2(1, 0), s)).x), c = unit(pcg3(uint3(q + uint2(0, 1), s)).x), d = unit(pcg3(uint3(q + 1, s)).x);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
// The way to the sun, or by night to the moon.
static inline float3 frontSun(constant Look& v) { const float s = heightOf(v); return float3(-SUNWARD * sqrt(1 - s * s), s); }
// The light on what lies flat at a place on the screen, where the sun may not come.
static inline float3 frontLight(constant Look& v, texture2d<float> umbra, float2 at) { return v.optic == SATELLITE ? skylight(v) * (FED ? 1.2 : 1.0) + sunlight(v) * flatOf(v) * (1 - umbra.read(uint2(at)).r) : float3(1); }

// What years of wheels, rain and mending leave on whatever is paved, for the camera.
static inline float frontStain(float2 at) { return 0.62 + 0.62 * frontGrain(at * 0.021, 91) + 0.34 * frontGrain(at * 0.15, 92) + 0.28 * frontGrain(at * 1.1, 93); }
// The same of a street, for the camera: what was dug up and laid again in darker or paler stuff, the scars of pipes, lids, wet in the low places, and what blows about.
static float3 frontPaved(float2 at, float px) {
    const float fine = frontGrain(at * 1.3, 93), mid = frontGrain(at * 0.19, 92);
    float tone = 0.86 + 0.16 * frontGrain(at * 0.006, 91) + 0.10 * mid + 0.16 * (fine - 0.5);
    float3 tint = float3(1);
    const float2 cell = floor(at / 41), u = rand3(uint3(uint2(int2(cell) + 4096), 94)).xy, w = rand3(uint3(uint2(int2(cell) + 4096), 95)).xy;
    // A patch.
    if (u.x < 0.42) { const float2 d = float2(3 + 11 * w.x, 2 + 6 * w.y) - abs(at - (cell + 0.3 + 0.4 * u.yx) * 41); tone *= 1 + (u.y < 0.6 ? -0.16 : 0.12) * saturate(min(d.x, d.y) * px + 0.5); }
    // A trench that was filled in again, along the street or across it.
    const float cut = abs((fract((u.y < 0.5 ? at.y : at.x) / 97 + 0.37) - 0.5) * 97);
    tone *= 1 - 0.13 * saturate((0.8 - cut) * px + 0.5) * step(0.45, frontGrain(float2(u.y < 0.5 ? at.x : at.y, 3) / 60, 96));
    // Damp, oil.
    const float damp = smoothstep(0.66, 0.80, 0.6 * frontGrain(at * 0.031, 99) + 0.4 * mid);
    tone *= 1 - 0.20 * damp;
    tint = mix(tint, float3(0.92, 0.97, 1.06), damp);
    // A lid.
    const float2 lid = at - (cell + 0.2 + 0.6 * w.yx) * 41;
    if (w.x < 0.7) tone *= 1 - 0.45 * saturate((0.95 - length(lid)) * px + 0.5) + 0.3 * saturate((0.35 - abs(length(lid) - 0.75)) * px);
    // Paper, glass, leaves: more in one place than in another.
    const float2 g = floor(at / 1.9), s = rand3(uint3(uint2(int2(g) + 16384), 100)).xy;
    if (s.x < 0.10 * smoothstep(0.45, 0.75, frontGrain(at * 0.05, 101))) tone *= 1 + (s.y < 0.6 ? 0.9 : -0.4) * saturate((0.28 - length(at - (g + 0.2 + 0.6 * s.yx) * 1.9)) * px + 0.5);
    return tone * tint;
}
// The paving of a city, over all of the field but its water.
fragment float4 cityFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant float2& size [[buffer(1)]], texture2d<float> wet [[texture(0)]], texture2d<float> umbra [[texture(6)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float dry = saturate(0.5 - smoothAt(wet, at, size).x * pixelsPerUnit(v)), grain = frontGrain(at * 0.09, 3) * 0.5 + frontGrain(at * 0.8, 4) * 0.3 + frontGrain(at * 0.013, 5) * 0.2;
    return float4(seen(v, 0, float3(0.135, 0.132, 0.128) * (FED ? frontPaved(at, pixelsPerUnit(v)) * 0.92 : float3(mix(0.72, 1.2, grain))) * frontLight(v, umbra, in.at.xy), (0.17 + 0.09 * saturate(v.sun)) * (0.55 + 0.9 * grain)), 1) * dry;
}
struct PlotOut { float4 at [[position]]; float2 on; uint kind [[flat]]; float tone [[flat]]; };
vertex PlotOut plotVertex(const device FrontPlot* plots [[buffer(0)]], constant Look& v [[buffer(1)]], uint i [[vertex_id]]) {
    return { float4(onScreen(plots[i].at, v), 0, 1), plots[i].at, plots[i].kind, plots[i].tone };
}
fragment float4 plotFragment(PlotOut in [[stage_in]], constant Look& v [[buffer(0)]], texture2d<float> umbra [[texture(6)]]) {
    if (v.optic == STRATEGIC) discard_fragment();
    const float fine = frontGrain(in.on * 0.7, 11), broad = frontGrain(in.on * 0.045, 12);
    // Pavement; earth and grass in a yard; a park; setts; ballast.
    float3 c = float3(0.235, 0.225, 0.205) * mix(0.9, 1.08, fine);
    if (in.kind == 1) c = mix(float3(0.075, 0.095, 0.04), float3(0.13, 0.115, 0.075), smoothstep(0.35, 0.65, broad)) * mix(0.75, 1.2, fine);
    if (in.kind == 2) { const float2 q = abs(fract(in.on / 3.2) - 0.5); c = float3(0.27, 0.255, 0.225) * mix(0.93, 1.06, fine) * (max(q.x, q.y) > 0.46 ? 0.86 : 1.0); }
    if (in.kind == 3) c = float3(0.13, 0.115, 0.10) * mix(0.6, 1.35, fine);
    if (in.kind == 4) c = mix(float3(0.10, 0.10, 0.06), float3(0.155, 0.145, 0.12), smoothstep(0.3, 0.6, broad + 0.3 * in.tone)) * mix(0.8, 1.15, fine);
    if (FED && in.kind == 2) {
        // A square: setts in bands, worn pale where everybody crosses, with its lamps, each a dot and a thin shadow, and a fountain where there is room for one.
        const float px = pixelsPerUnit(v), band = floor(in.on.y / 9.5);
        c = float3(0.185, 0.175, 0.158) * mix(0.9, 1.1, fine) * (0.90 + 0.14 * unit(pcg3(uint3(uint(int(band) + 4096), 5, 5)).x)) * (1 - 0.10 * saturate((0.25 - abs(fract(in.on.y / 9.5) - 0.5) * 9.5 + 4.5) * px));
        c *= frontPaved(in.on + 700, px) * (0.9 + 0.25 * smoothstep(0.4, 0.7, frontGrain(in.on * 0.017, 13)));
        // Lamps where the years have left them: no two rows in step, and here and there one is gone.
        const float2 fall = shadowOf(v), row = floor(in.on / float2(47, 31)), w = rand3(uint3(uint2(int2(row) + 4096), 15)).xy, f = in.on - (floor(in.on / 190) + 0.5) * 190;
        const float2 q = in.on - (row + 0.5 + float2(0.5 * fract(row.y * 0.37) + 0.16 * (w.x - 0.5), 0.3 * (w.y - 0.5))) * float2(47, 31);
        if (fract(w.x * 7 + w.y * 3) < 0.55) {
            c *= 1 - 0.75 * saturate((0.22 - offLine(q, 0, fall * 9)) * px + 0.5);
            c = mix(c, float3(0.05), saturate((0.45 - length(q)) * px + 0.5));
        }
        const float far = length(f);
        if (far < 12) c = far < 7.2 ? mix(float3(0.035, 0.05, 0.05) + float3(0.02, 0.03, 0.04) * frontGrain(in.on * 0.8 + v.time * 0.6, 14), float3(0.30, 0.29, 0.27), saturate((1.3 - far) * px + 0.5)) : far < 8.6 ? float3(0.30, 0.29, 0.27) * mix(0.85, 1.1, fine) : c * (0.82 + 0.18 * smoothstep(8.6, 12.0, far));
    } else if (FED) c *= in.kind == 0 ? 0.86 * frontPaved(in.on + 300, pixelsPerUnit(v)) * (1 - 0.10 * saturate((0.16 - abs(fract(in.on.x / 2.4) - 0.5) * 2.4 + 1.2) * pixelsPerUnit(v) * 0.5)) : frontStain(in.on + 300);
    return float4(seen(v, 0, c * frontLight(v, umbra, in.at.xy), (in.kind == 1 || in.kind == 4 ? 0.09 : 0.17) + 0.12 * saturate(v.sun) + 0.04 * fine), 1);
}

struct SpanOut { float4 at [[position]]; float2 on; float half_ [[flat]]; float far [[flat]]; float px [[flat]]; float from [[flat]]; float stands [[flat]]; uint kind [[flat]]; float2 way [[flat]]; float4 ink [[flat]]; };
// `over`: how much further than its own edge it is drawn, in units and in points of `line`; and which of its layers this is.
struct FrontCoat { float units, points; uint layer, spare; };
vertex SpanOut spanVertex(const device FrontSpan* spans [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant FrontCoat& coat [[buffer(3)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const FrontSpan s = spans[i];
    const float px = pixelsPerUnit(v), far = max(distance(s.a, s.b), 0.01), half_ = max(s.width * 0.5 * (s.kind < 4 ? 1 : (s.kind >= 10 ? 1.0 : mix(0.35, 1.0, min(s.stands, 1.0)))) + coat.units + coat.points * v.line / px, 0.0), reach = half_ + 1.5 / px + (FED && s.kind == F_KERB ? 9 * length(shadowOf(v)) + 1.5 : FED && s.kind == F_TRAM ? 15 * length(shadowOf(v)) + 4 : 0);
    const float2 way = (s.b - s.a) / far, on = float2(corner & 2 ? far + reach : -reach, corner & 1 ? reach : -reach);
    return { float4(onScreen(s.a + way * on.x + float2(-way.y, way.x) * on.y, v), 0, 1), on, half_, far, px, s.from, s.stands, s.kind, way, frontInk(s.side, s.since, inks, v) };
}
static inline float spanOff(SpanOut in) { return length(float2(in.on.x - clamp(in.on.x, 0.0, in.far), in.on.y)); }
fragment float4 spanFragment(SpanOut in [[stage_in]], constant Look& v [[buffer(0)]], texture2d<float> umbra [[texture(6)]]) {
    const float x = in.on.x + in.from, y = in.on.y, ends = saturate(min(in.on.x, in.far - in.on.x) * in.px + 0.5);
    const float3 day = frontLight(v, umbra, in.at.xy);
    if (in.kind == F_STREET) {
        // A broken line down the middle.
        if (v.optic == THERMAL || in.half_ < 13) return 0;
        const float a = inked(y * in.px, max(0.3 * in.px, v.line * 0.12)) * step(fract(x / 9), 0.45) * ends * (v.optic == STRATEGIC ? 1 : 0.6);
        return float4(seen(v, float3(0.045, 0.05, 0.065), float3(0.42) * day, 0), 1) * a;
    }
    if (FED && in.kind == F_KERB) {
        // A kerb of stone, the gutter beside it darker than the street, and along it the lamps: each a dot with a thin shadow as long as it is high.
        const float2 fall = float2(dot(shadowOf(v), in.way), dot(shadowOf(v), float2(-in.way.y, in.way.x))) * 9, q = float2((fract(in.on.x / 27 + 0.5) - 0.5) * 27, y - 0.9);
        const float kerb = saturate((0.32 - abs(y)) * in.px + 0.5), gutter = 0.30 * saturate((1.3 - abs(y)) * in.px) * (0.5 + frontGrain(float2(x, 7) * 0.4, 71));
        const float post = saturate((0.42 - length(q)) * in.px + 0.5), cast = 0.7 * saturate((0.2 - offLine(q, 0, fall)) * in.px + 0.5) * (1 - umbra.read(uint2(in.at.xy)).r);
        const float a = max(max(kerb, gutter), max(post, cast)) * ends;
        return float4((post > 0.5 ? float3(0.045) : kerb > max(gutter, cast) ? float3(0.215, 0.205, 0.19) : float3(0.03)) * day, 1) * a;
    }
    if (in.kind == F_KERB) return float4(seen(v, float3(0.058, 0.062, 0.080), float3(0.17, 0.165, 0.155) * day, 0.24), 1) * inked(y * in.px, v.optic == STRATEGIC ? v.line * 0.16 : max(0.3 * in.px, 0.5));
    if (FED && in.kind == F_TRAM && (abs(y) > in.half_ + 0.4 || in.on.x < 0 || in.on.x > in.far)) {
        // Over a tram's rails its wire, of which a camera sees the thin line of its shadow; and the posts it hangs from, each with its own.
        const float2 fall = float2(dot(shadowOf(v), in.way), dot(shadowOf(v), float2(-in.way.y, in.way.x))) * 14, q = float2((fract(x / 62 + 0.5) - 0.5) * 62, y - 3.6);
        const float wire = 0.5 * saturate((0.10 - abs(y - fall.y)) * in.px + 0.5) * ends, post = saturate((0.38 - length(q)) * in.px + 0.5), cast = 0.7 * saturate((0.2 - offLine(q, 0, fall * 0.75)) * in.px + 0.5);
        const float a = max(max(wire, cast) * (1 - umbra.read(uint2(in.at.xy)).r), post);
        return float4((post > 0.5 ? float3(0.05) : float3(0.03)) * day, 1) * a;
    }
    if (in.kind == F_RAIL || in.kind == F_TRAM) {
        const float gauge = in.kind == F_RAIL ? 1.8 : 0.8, rail = inked((abs(y) - gauge) * in.px, max(0.18 * in.px, v.line * 0.13)), sleeper = v.optic == STRATEGIC ? 0 : smoothstep(0.38, 0.30, abs(fract(x / 1.7) - 0.5)) * step(abs(y), gauge * 1.7) * saturate(in.px - 0.7);
        const float3 iron = seen(v, float3(0.045, 0.045, 0.058), float3(0.30, 0.27, 0.24) * day, 0.32), wood = seen(v, float3(0.03, 0.03, 0.04), float3(0.075, 0.06, 0.05) * day, 0.2);
        return float4(mix(wood * sleeper, iron, rail), max(sleeper, rail)) * ends;
    }
    return 0;
}

// Trenches and pits, all of them at once, a coat at a time, so that where two meet they are one: the earth thrown out, then the edge, then the inside.
fragment float4 digFragment(SpanOut in [[stage_in]], constant Look& v [[buffer(0)]], constant FrontCoat& coat [[buffer(1)]]) {
    const float2 side = float2(-in.way.y, in.way.x), at = in.way * in.on.x + side * in.on.y;
    const float d = spanOff(in), rough = frontGrain(in.at.xy / in.px * 0.55, 21);
    const float3 day = daylight(v, frontSun(v).z);
    if (coat.layer == 0) {
        // Chalk and clay, piled higher towards the enemy, lit on the side of the sun.
        const float edge = in.half_ * mix(0.62, 1.0, rough), a = saturate((edge - d) * in.px + 0.5);
        const float2 out = at / max(length(at), 0.1);
        // The spoil has been rained on and trodden down since, more in one place than in the next.
        const float old = FED ? 0.42 + 0.50 * frontGrain(in.at.xy / in.px * 0.16, 22) * frontGrain(in.at.xy / in.px * 1.3, 23) * 2 : 1;
        return float4(seen(v, 0, old * mix(float3(0.21, 0.175, 0.125), float3(0.34, 0.30, 0.235), rough) * daylight(v, normalize(float3(side * sign(in.on.y) * 0.45 + out * 0.05, 1)).x * frontSun(v).x + normalize(float3(side * sign(in.on.y) * 0.45, 1)).y * frontSun(v).y + 0.88 * frontSun(v).z), 0.20 + 0.13 * saturate(v.sun)), 1) * a;
    }
    const float a = saturate((in.half_ - d) * in.px + 0.5);
    if (coat.layer == 3) return float4(in.ink.rgb * 0.11, 1) * a;
    if (coat.layer == 1) return float4(seen(v, mix(float3(0.15, 0.15, 0.16), in.ink.rgb * 0.30, in.ink.a) * mix(0.35, 1.0, in.stands), 0, 0), 1) * a;
    // Down there it is dark but for the wall that faces the sun; boards on the floor.
    const float shade = smoothstep(-0.1, 0.75, dot(side * in.on.y, SUNWARD) / max(in.half_, 0.1)), boards = step(abs(in.on.y), 0.32 * in.half_) * (0.75 + 0.25 * step(0.3, fract(in.on.x / 1.1)));
    const float3 floor_ = mix(float3(0.045, 0.036, 0.026), float3(0.125, 0.10, 0.07), max(shade, 0.45 * boards));
    return float4(seen(v, in.ink.rgb * 0.025 * in.ink.a, floor_ * day, 0.25 + 0.10 * saturate(v.sun)), 1) * a;
}
// Wire on its stakes, coil in coil.
fragment float4 wireFragment(SpanOut in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = in.px, x = in.on.x + in.from, y = in.on.y, half_ = in.half_, whole = smoothstep(0.15, 0.5, in.stands - 0.45 * frontGrain(float2(x * 0.13, in.way.x * 90), 31));
    if (in.on.x < 0 || in.on.x > in.far || whole <= 0) return 0;
    const float step_ = 5.4, u = fract(x / step_) - 0.5, zig = min(abs(y - half_ * 1.7 * u), abs(y + half_ * 1.7 * u)) * 0.72, thin = v.optic == STRATEGIC ? v.line * 0.13 : max(0.10 * px, 0.35);
    float a = inked(zig * px, thin) * step(abs(y), half_);
    const float post = saturate((0.5 - length(float2(u * step_, abs(abs(y) - half_ * 0.8)))) * px + 0.5);
    if (v.optic != STRATEGIC) a = max(a * 0.55, post * 0.9);
    return float4(seen(v, float3(0.155, 0.16, 0.20), float3(0.10, 0.07, 0.05) * daylight(v, 0.8), 0.22), 1) * a * whole;
}

struct HoleOut { float4 at [[position]]; float2 on; float r [[flat]]; float px [[flat]]; float tone [[flat]]; };
vertex HoleOut holeVertex(const device packed_float3* holes [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const float3 h = holes[i];
    const float px = pixelsPerUnit(v), reach = h.z * 1.5 + 1 / px;
    const float2 on = float2(corner & 2 ? reach : -reach, corner & 1 ? reach : -reach);
    return { float4(onScreen(h.xy + on, v), 0, 1), on, h.z, px, unit(pcg3(uint3(i, 9, 9)).x) };
}
fragment float4 holeFragment(HoleOut in [[stage_in]], constant Look& v [[buffer(0)]], constant uint& paved [[buffer(1)]]) {
    const float2 way = in.on / max(length(in.on), 0.01);
    if (FED && paved) {
        // On paving a shell leaves soot that thins away, paler in the middle where it broke the stone, and bits of that about it.
        const float x = length(in.on) / in.r * (0.85 + 0.3 * frontGrain(way * 0.9 + in.tone * 90, 25)), bits = step(0.82, frontGrain(in.on * 1.9 + in.tone * 40, 26)) * smoothstep(1.5, 0.5, x);
        const float a = 0.62 * smoothstep(1.45, 0.35, x) * (0.75 + 0.5 * frontGrain(in.on * 0.4 + in.tone * 70, 27));
        const float3 c = mix(mix(float3(0.022, 0.021, 0.020), float3(0.13, 0.12, 0.105), smoothstep(0.45, 0.0, x)), float3(0.20, 0.19, 0.17), bits);
        return float4(felt(v, c * daylight(v, flatOf(v)), 0.26), 1) * max(a, 0.8 * bits) * saturate(in.r * in.px - 0.5);
    }
    // For the camera each has an outline of its own, as the ground gave way.
    const float2 bent = way * 1.7 + in.tone * 90;
    const float d = length(in.on) * (FED ? 0.72 + 0.42 * frontGrain(bent, 25) + 0.22 * frontGrain(bent * 2.6, 26) : 1 + 0.10 * sin(3 * atan2(in.on.y, in.on.x) + 6 * in.tone)), x = d / in.r, facing = dot(way, SUNWARD);
    if (v.optic == STRATEGIC) {
        // As the contours are: the rim that faces the light, and little of the other.
        const float a = inked((d - in.r) * in.px, v.line * 0.13) * smoothstep(0.6, 1.8, in.r * in.px / v.line) * mix(0.12, 1.0, smoothstep(-0.5, 0.9, facing));
        return float4(float3(0.12, 0.105, 0.10), 1) * a;
    }
    const float old = FED ? smoothstep(0.05, 0.85, fract(in.tone * 57)) : 0;
    const float slope = (x < 1 ? 0.75 * x : -0.5 * saturate((1.45 - x) / 0.45)) * (FED ? 1 - 0.75 * old : 1.0);
    // The oldest are hardly more than a dip that the rain has filled in.
    const float a = (x < 1 ? 1 : saturate((1.45 - x) / 0.45)) * (FED ? 1 - 0.72 * old : 1.0);
    const float3 n = normalize(float3(-way * slope, 1));
    const bool pond = in.tone > 0.72 && x < 0.5;
    const float3 mud = mix(float3(0.10, 0.08, 0.055), float3(0.235, 0.20, 0.15), smoothstep(0.55, 1.05, x) * (0.6 + 0.4 * in.tone)) * (FED ? 0.45 + 0.7 * frontGrain(in.on * 0.45 + in.tone * 50, 24) : 1.0);
    return float4(seen(v, 0, pond ? float3(0.075, 0.085, 0.085) * daylight(v, 0.9) + (FED ? skylight(v) * (0.25 + 0.5 * fract(in.tone * 31)) : 0) : mud * daylight(v, dot(n, frontSun(v))), pond ? 0.12 : 0.17 + 0.17 * saturate(v.sun)), 1) * a * 0.85 * saturate(in.r * in.px - 0.5);
}

// How high its walls stand, for a camera.
static inline float houseUp(FrontHouse h) { return h.roof == R_CHURCH || h.roof == R_CELLAR ? 0 : h.height * mix(0.25, 1.0, h.stands); }
struct HouseOut { float4 at [[position]]; float2 on; float2 half_ [[flat]]; float2 way [[flat]]; float2 cast [[flat]]; float px [[flat]]; float tone [[flat]]; float stands [[flat]]; float seed [[flat]]; uint roof [[flat]]; float4 ink [[flat]]; float light [[flat]]; };
vertex HouseOut houseVertex(const device FrontHouse* houses [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant uint& shadow [[buffer(3)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const FrontHouse h = houses[i];
    const float2 side = float2(-h.way.y, h.way.x), fall = shadowOf(v) * h.height * mix(0.25, 1.0, h.stands), cast = float2(dot(fall, h.way), dot(fall, side));
    const float px = pixelsPerUnit(v), over = 1 / px;
    float2 on = float2(corner & 2 ? 1 : -1, corner & 1 ? 1 : -1) * (h.half_ + over);
    if (shadow) on = float2(corner & 2 ? h.half_.x + over + max(cast.x, 0.0) : -h.half_.x - over + min(cast.x, 0.0), corner & 1 ? h.half_.y + over + max(cast.y, 0.0) : -h.half_.y - over + min(cast.y, 0.0));
    float2 at = h.at + h.way * on.x + side * on.y;
    if (FED && !shadow) at += leanOf(v, h.at, houseUp(h));
    return { float4(onScreen(at, v), 0, 1), on, h.half_, h.way, cast, px, h.tone, h.stands, h.tone * 977 + i, h.roof, frontInk(h.side, h.since, inks, v), h.light };
}
// The walls under it, as the camera sees them (roofFlankVertex in Scape.metal).
vertex Flank houseFlankVertex(const device FrontHouse* houses [[buffer(0)]], constant Look& v [[buffer(1)]], uint k [[vertex_id]], uint i [[instance_id]]) {
    const FrontHouse b = houses[i];
    if (b.roof == R_CHURCH || b.roof == R_CELLAR) return { float4(0, 0, -9, 1), 0, 0, 0 };
    const uint piece = k / 6, e = uint3(0, 1, 2)[k % 3] + (k % 6 > 2 ? 1 : 0);
    const float2 corner[4] = { float2(-1, -1), float2(1, -1), float2(1, 1), float2(-1, 1) }, side = float2(-b.way.y, b.way.x), o = corner[(piece + (e & 1)) % 4] * b.half_, out_ = piece & 1 ? b.way * (piece == 1 ? 1 : -1) : side * (piece == 2 ? 1 : -1);
    return { float4(onScreen(b.at + b.way * o.x + side * o.y + (e & 2 ? leanOf(v, b.at, houseUp(b)) : 0), v), 0, 1), float2((piece & 1 ? o.y : o.x), e & 2 ? houseUp(b) : 0), max(dot(out_, -SUNWARD), 0.0) * sqrt(1 - heightOf(v) * heightOf(v)), uint(b.tone * 9973) };
}
fragment float4 houseFlankFragment(Flank in [[stage_in]], constant Look& v [[buffer(0)]]) { return float4(flankOf(in.on, 0, in.own, pixelsPerUnit(v)) * (skylight(v) * 0.7 + sunlight(v) * in.light), 1); }
// Where the light does not come: somewhere between a place and the sun there is the house.
fragment float4 houseShade(HouseOut in [[stage_in]]) {
    const float2 d = select(in.cast, float2(1e-4), abs(in.cast) < 1e-4), a = (in.on - in.half_) / d, b = (in.on + in.half_) / d, low = min(a, b), high = max(a, b);
    const float from = max(max(low.x, low.y), 0.0), to = min(min(high.x, high.y), 1.0);
    return saturate((to - from) * length(in.cast) * in.px * 0.7 + 0.3) * step(from, to);
}
// What has come down from a house that was hit lies at its foot, for a camera: brick and plaster thickest by the wall, beams among it, and dust further out.
vertex HouseOut cityRubbleVertex(const device FrontHouse* houses [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const FrontHouse h = houses[i];
    if (h.stands > 0.985 || h.roof == R_CELLAR) return { float4(0, 0, -9, 1) };
    const float2 side = float2(-h.way.y, h.way.x), on = float2(corner & 2 ? 1 : -1, corner & 1 ? 1 : -1) * (h.half_ + 16);
    return { float4(onScreen(h.at + h.way * on.x + side * on.y, v), 0, 1), on, h.half_, h.way, 0, pixelsPerUnit(v), h.tone, h.stands, h.tone * 977 + i, h.roof, 0, 0 };
}
fragment float4 cityRubbleFragment(HouseOut in [[stage_in]], constant Look& v [[buffer(0)]], texture2d<float> umbra [[texture(6)]]) {
    const float2 d = abs(in.on) - in.half_, p = in.on + in.seed;
    const float far = length(max(d, 0.0)), much = 1 - in.stands, mid = frontGrain(p * 0.16, 141), fine = frontGrain(p * 1.9, 142);
    // Not all round it: where the wall went.
    const float where_ = smoothstep(0.42, 0.62, frontGrain(p * 0.045, 143) + 0.5 * much), reach = (3 + 11 * much) * (0.35 + 1.1 * mid) * where_;
    const float heap = smoothstep(reach, reach * 0.3, far) * where_, lump = heap * step(0.52 - 0.3 * heap, fine), dust = 0.5 * smoothstep(reach * 2.2 + 2, 0.0, far) * where_;
    // A beam: a dark stroke, each as it fell.
    const float2 cell = floor(p / 3.1), u = rand3(uint3(uint2(int2(cell) + 8192), 144)).xy, o = p - (cell + 0.3 + 0.4 * u) * 3.1, way = turned(6.2831853 * u.x);
    const float beam = heap * step(u.y, 0.3) * saturate((0.14 - offLine(o, -way * 1.2, way * 1.2)) * in.px + 0.5);
    const float3 day = skylight(v) * 1.2 + sunlight(v) * flatOf(v) * (1 - umbra.read(uint2(in.at.xy)).r);
    float3 c = mix(float3(0.20, 0.185, 0.165), mix(float3(0.23, 0.21, 0.185), float3(0.15, 0.085, 0.06), step(0.6, frontGrain(p * 2.7, 145))) * (0.55 + 0.9 * fine), saturate(lump * 2));
    c = mix(c, float3(0.035, 0.028, 0.022), beam);
    return float4(c * day, 1) * max(max(lump * 0.95, dust * 0.55), beam) * step(0.0, max(d.x, d.y));
}
// The crowns of a city's trees, and their shadows.
struct CityCrown { float4 at [[position]]; float2 on; float r [[flat]]; float px [[flat]]; float tone [[flat]]; };
vertex CityCrown cityCrownVertex(const device Tree* trees [[buffer(0)]], constant Look& v [[buffer(1)]], constant uint& shadow [[buffer(3)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Tree t = trees[i];
    const float px = pixelsPerUnit(v), r = FED ? (2.6 + 2.4 * t.size) * (0.55 + 0.75 * fract(t.shade * 61)) : 2.6 + 2.4 * t.size, reach = r + 1 / px;
    const float2 on = float2(corner & 2 ? reach : -reach, corner & 1 ? reach : -reach);
    float2 at = t.at + on + (shadow ? shadowOf(v) * r * 1.6 : 0);
    if (FED && !shadow) at += leanOf(v, t.at, r * 2.6);
    return { float4(onScreen(at, v), 0, 1), on, r, px, t.shade };
}
static inline float cityCrownOf(CityCrown in) { return in.r * (0.62 + 0.45 * frontGrain(in.on * 0.55 + in.tone * 300, 62)) - length(in.on); }
// For the camera a crown is boughs, each a mound of leaves of its own, and no two trees have them alike: how far inside the nearest one is, and where on it.
static inline float3 cityBoughs(CityCrown in) {
    float3 best = float3(-9, 0, 0);
    for (int k = 0; k < 6; k++) {
        const float3 u = rand3(uint3(uint(in.tone * 9973), uint(k), 66));
        const float2 mid = k == 0 ? float2(0) : turned(6.2831853 * (k / 5.0 + 0.6 * u.x)) * in.r * (0.34 + 0.30 * u.y);
        const float size = in.r * (k == 0 ? 0.58 : 0.30 + 0.26 * u.z), d = size * (0.86 + 0.3 * frontGrain(in.on * 1.6 + in.tone * 70, 67)) - distance(in.on, mid);
        if (d > best.x) best = float3(d, (in.on - mid) / size);
    }
    return best;
}
fragment float4 cityCrownShade(CityCrown in [[stage_in]]) {
    // Light comes through between the boughs, and through the leaves at its edge.
    if (FED) { const float3 b = cityBoughs(in); return saturate(b.x * in.px + 0.5) * mix(0.45, 1.0, smoothstep(0.0, 0.9, b.x + 1.2 * (frontGrain(in.on * 1.1 + in.tone * 50, 68) - 0.5))); }
    return saturate(cityCrownOf(in) * in.px + 0.5);
}
fragment float4 cityCrownFragment(CityCrown in [[stage_in]], constant Look& v [[buffer(0)]]) {
    if (FED) {
        const float3 b = cityBoughs(in);
        const float a = saturate(b.x * in.px + 0.5), leaf = frontGrain(in.on * 3.1 + in.tone * 90, 61), clump = frontGrain(in.on * 0.9 + in.tone * 60, 64), kind = fract(in.tone * 37);
        // Limes, planes, a dark chestnut, one that is half bare: and between two boughs one looks down into the dark.
        float3 c = mix(mix(float3(0.040, 0.062, 0.022), float3(0.075, 0.088, 0.030), kind), float3(0.022, 0.040, 0.020), step(0.78, kind)) * mix(0.55, 1.35, leaf) * mix(0.75, 1.15, clump);
        c *= mix(0.30, 1.0, smoothstep(0.0, 0.5, b.x)) * mix(0.75, 1.0, step(0.25, leaf));
        return float4(felt(v, mix(float3(dot(c, float3(0.3, 0.6, 0.1))), c, 0.78) * 0.80 * daylight(v, facingOf(v, b.yz * 1.25)), 0.20 + 0.05 * leaf), 1) * a;
    }
    const float a = saturate(cityCrownOf(in) * in.px + 0.5), leaf = frontGrain(in.on * 1.1 + in.tone * 90, 61);
    const float2 q = in.on / in.r;
    float3 c = mix(float3(0.035, 0.060, 0.022), float3(0.070, 0.095, 0.030), in.tone) * mix(0.6, 1.35, leaf);
    return float4(seen(v, 0, c * daylight(v, facingOf(v, q * 0.9)), 0.17 + 0.06 * saturate(v.sun)), 1) * a;
}
static inline float ridgeOf(float2 on, float2 half_, uint roof) {
    // The nearest of the lines in which a roof's faces meet.
    const float2 q = half_.x >= half_.y ? on : on.yx, h = half_.x >= half_.y ? half_ : half_.yx;
    if (roof == R_GABLE) return abs(q.y);
    if (roof == R_HIP) { const float2 a = abs(q); return min(max(a.y, a.x - (h.x - h.y)), abs((h.x - a.x) - (h.y - a.y)) * 0.7071 + max(0.0, (h.x - h.y) - a.x)); }
    return 99;
}
fragment float4 houseFragment(HouseOut in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float2 h = in.half_, on = in.on, e = h - abs(on), side = float2(-in.way.y, in.way.x);
    float edge = min(e.x, e.y);
    const uint roof = in.roof;
    // Nobody's eaves are straight any more.
    if (FED) edge -= 0.7 * frontGrain(on * 0.35 + in.seed, 50) + 0.4 * frontGrain(on * 1.7 + in.seed, 51) - 0.3;
    const float2 lengthwise = h.x >= h.y ? on : on.yx, hl = h.x >= h.y ? h : h.yx;
    if (roof == R_CHURCH) {
        // A nave with its transept, and a tower at one end.
        const float2 q = lengthwise, nave = hl * float2(1, 0.52) - abs(q), arm = float2(hl.y * 0.42, hl.y) - abs(q - float2(hl.x * 0.36, 0)), tower = float2(hl.y * 0.68) - abs(q + float2(hl.x - hl.y * 0.68, 0));
        edge = max(max(min(nave.x, nave.y), min(arm.x, arm.y)), min(tower.x, tower.y));
    }
    const float px = in.px, inside = saturate(edge * px + 0.5);
    if (inside <= 0) return 0;
    // What has fallen in: from holes here and there to all of it but some walls.
    const float hole = 0.62 * frontGrain(on * 0.13 + in.seed, 41) + 0.38 * frontGrain(on * 0.42 + in.seed, 42), open = roof == R_CELLAR ? 1 : saturate((hole - mix(-0.05, 1.05, in.stands)) * 4 * px + 0.5) * step(in.stands, 0.995);
    const float wall = v.line * 0.30, rim = saturate(wall + 0.5 - abs(edge * px - wall));
    const float broken = step(in.stands, 0.995) * step(0.25 + 0.75 * in.stands, frontGrain(on * 0.11 + in.seed * 1.7, 43));
    float ridge = ridgeOf(on, h, roof);
    if (roof == R_SAW) ridge = abs(fract(lengthwise.x / 11 + 0.5) - 0.5) * 11;
    if (roof == R_CHURCH) ridge = min(abs(lengthwise.y), max(abs(lengthwise.x - hl.x * 0.36), 0.0));
    if (roof == R_FLAT || roof == R_TOWER) {
        const float2 box = abs(on - h * (float2(fract(in.tone * 7), fract(in.tone * 13)) - 0.5) * 0.7) - (roof == R_TOWER ? h * 0.42 : float2(3.2, 2.4));
        ridge = min(abs(max(box.x, box.y)), abs(edge - 1.6));
    }
    if (v.optic == STRATEGIC) {
        const float3 stone = float3(0.165, 0.150, 0.165) * (0.85 + 0.3 * in.tone), own = in.ink.rgb, line = mix(stone * 0.9, own * 0.72, in.ink.a) * (0.36 + 0.8 * min(in.light, 2.0));
        const float inner = inked(ridge * px, v.line * 0.13) * (1 - open) * 0.45 * smoothstep(1.5, 3.0, min(h.x, h.y) * px / v.line);
        // Rubble: specks where the floor was.
        const float2 cell = floor(on / 2.1), jit = rand3(uint3(uint2(int2(cell) + 512), uint(in.seed))).xy - 0.5;
        const float speck = open * saturate(v.line * 0.32 + 0.5 - length((fract(on / 2.1) - 0.5 - 0.6 * jit) * 2.1) * px) * step(0.45, frontGrain(cell, 44));
        float3 c = own * 0.11 * in.light * in.ink.a * (1 - 0.7 * open);
        c = max(c, line * max(inner, speck * 0.5));
        c = mix(c, line, rim * (1 - broken * (roof == R_CELLAR ? 0.9 : 1)));
        return float4(c, 1) * inside;
    }
    const float3 sun = frontSun(v);
    float3 n = float3(0, 0, 1), c;
    const float2 over = h.x >= h.y ? side : in.way, on_ = h.x >= h.y ? in.way : -side;
    const float fine = frontGrain(on * 0.9 + in.seed, 45), stain = frontGrain(on * 0.12 + in.seed, 46), rows = 0.92 + 0.08 * smoothstep(0.2, 0.5, abs(fract(lengthwise.y / 1.3) - 0.5));
    if (roof == R_GABLE || roof == R_CHURCH || roof == R_HIP) {
        const float2 a = abs(lengthwise);
        const bool gable = roof == R_HIP && a.x - (hl.x - hl.y) > a.y;
        n = normalize(float3((gable ? on_ * sign(lengthwise.x) : over * sign(lengthwise.y)) * 0.72, 1));
        // Tiles, red to brown, or slate.
        c = mix(mix(float3(0.24, 0.092, 0.050), float3(0.165, 0.085, 0.058), fract(in.tone * 5)), float3(0.095, 0.10, 0.112), step(0.68, in.tone)) * rows * mix(0.82, 1.14, fine) * mix(0.85, 1.08, stain);
        if (roof == R_CHURCH) c = float3(0.13, 0.19, 0.155) * mix(0.85, 1.1, fine);
    } else if (roof == R_SAW) {
        const float t = fract(lengthwise.x / 11 + 0.5);
        n = normalize(float3(on_ * (t < 0.7 ? 0.35 : -1.1), 1));
        c = t < 0.7 ? float3(0.15, 0.135, 0.125) * mix(0.8, 1.1, stain) : float3(0.11, 0.135, 0.145);
    } else {
        // Felt and gravel inside a low wall, with a stair head and what stands about on a roof.
        c = mix(float3(0.165, 0.16, 0.15), float3(0.28, 0.27, 0.25), fract(in.tone * 3)) * mix(0.85, 1.1, fine) * mix(0.8, 1.08, stain);
        if (edge < 1.3) c *= 1.35;
        const float2 q = on - h * (float2(fract(in.tone * 7), fract(in.tone * 13)) - 0.5) * 0.7, size = roof == R_TOWER ? h * 0.42 : float2(3.2, 2.4), box = size - abs(q), dark = size - abs(q - float2(dot(shadowOf(v), in.way), dot(shadowOf(v), side)) * 5);
        if (min(box.x, box.y) > 0) c *= 1.25; else if (min(dark.x, dark.y) > 0) c *= 0.45;
    }
    if (FED) {
        // Years of rain and soot: no two alike, and hardly a colour left; here and there a patch that was mended.
        const float worn = frontGrain(on * float2(0.33, 0.33) + in.seed * 3, 48), patch_ = smoothstep(0.62, 0.74, frontGrain(on / 6.5 + in.seed, 49));
        // A flat roof is felt laid in strips, each lapped over the next, and dark where the rain stands.
        const float lap = abs(fract(lengthwise.y / 3.3) - 0.5) * 3.3, laid = (0.93 + 0.10 * step(0.5, fract(lengthwise.y / 6.6 + in.tone))) * (1 - 0.25 * saturate((0.14 - lap) * px + 0.5)) * (1 - 0.24 * smoothstep(0.56, 0.74, frontGrain(on * 0.07 + in.seed, 54))) * mix(0.93, 1.07, worn);
        c = mix(float3(dot(c, float3(0.3, 0.6, 0.1))), c, 0.42) * float3(1.06, 1.0, 0.94) * (0.62 + 0.75 * fract(in.tone * 23)) * (roof == R_FLAT || roof == R_TOWER ? laid * 0.8 : mix(0.62, 1.25, worn) * (1 + 0.22 * patch_));
    }
    if (FED && (roof == R_GABLE || roof == R_HIP || roof == R_FLAT)) {
        // Dormers, chimneys, skylights and leaning sheds, each with its shadow down the tiles; and tiles that sag, so that no slope is one tone. On a flat roof vents and lights.
        if (roof != R_FLAT) n = normalize(n + float3(0.28 * (float2(frontGrain(on * 0.21 + in.seed, 52), frontGrain(on * 0.21 + in.seed, 53)) - 0.5), 0));
        const float2 fall = float2(dot(SUNWARD, in.way), dot(SUNWARD, side)), cell = floor(on / 4.4);
        for (int k = 0; k < 4; k++) {
            const float2 q = cell + float2(k & 1, k >> 1) - step(fract(on / 4.4), 0.5), u = rand3(uint3(uint2(int2(q) + 512), uint(in.seed) + 7)).xy, mid = (q + 0.5 + 0.5 * (u - 0.5)) * 4.4, o = on - mid;
            if (u.x > (roof == R_FLAT ? 0.07 : 0.62) || any(abs(mid) > h - 1.0)) continue;
            const float2 half_ = u.x < 0.28 ? float2(0.55, 0.45) : u.x < 0.5 ? float2(1.25, 0.95) : float2(0.7, 0.9);
            const float2 b = half_ - abs(o), f = half_ - abs(o - fall * (u.x < 0.28 ? 1.7 : 1.1));
            if (min(b.x, b.y) > 0) c = roof == R_FLAT ? (u.y < 0.5 ? c * 1.4 : float3(0.05, 0.065, 0.08)) : u.x < 0.28 ? float3(0.20, 0.13, 0.10) * (min(b.x, b.y) > 0.2 ? 0.35 : 1.4) : u.x < 0.5 ? c * (dot(o, fall) < 0 ? 1.45 : 0.6) : float3(0.05, 0.065, 0.08);
            else if (min(f.x, f.y) > 0) c *= 0.38;
        }
    }
    float3 lit = c * daylight(v, dot(n, sun));
    // Chimneys, and the ridge itself.
    if (roof == R_GABLE || roof == R_HIP) lit *= 1 + 0.35 * saturate(1 - ridge * px / max(0.35 * px, 0.6));
    const float3 dust = mix(float3(0.10, 0.085, 0.072), float3(0.30, 0.26, 0.22), fine * 0.6 + stain * 0.4), rubble = dust * daylight(v, sun.z) * (edge < 1.5 && !broken ? 1.25 : mix(0.35, 0.95, frontGrain(on * 0.5 + in.seed, 47)));
    lit = mix(lit, rubble, open);
    // Whose it is shows in a cloth hung from the ridge.
    if (in.ink.a > 0.5 && open < 0.5) { const float2 cloth = (FED ? float2(1.5, 1.0) : float2(2.6, 1.5)) - abs(lengthwise - float2(hl.x * 0.3, hl.y * 0.45)); lit = mix(lit, (FED ? coatOf(v, in.ink.rgb) * 1.1 : in.ink.rgb * 0.5) * daylight(v, sun.z), saturate((min(cloth.x, cloth.y) - (FED ? 0.5 : 0.0)) * px + 0.5)); }
    const float warm = mix(0.19 + 0.12 * saturate(v.sun) * (0.6 + 0.4 * dot(n, sun)) + 0.03 * stain, 0.23 + 0.05 * fine, open) + 0.05 * saturate(1 - edge * 0.6);
    // Where a roof has come down the camera sees in.
    return float4(v.optic == THERMAL ? felt(v, lit, 1.25 * warm) : seen(v, 0, lit, warm), 1) * inside * (FED ? 1 - 0.8 * open * (1 - rim) : 1.0);
}

// A star shell under its parachute: what it lights, with an edge to it, and itself. `lit`: 0 as it bursts to 1 as it goes out.
struct FrontFlare { float2 at, from; float lit, r; uint side, spare; };
struct FlareOut { float4 at [[position]]; float2 on; float r [[flat]]; float px [[flat]]; float lit [[flat]]; };
vertex FlareOut flareVertex(const device FrontFlare* flares [[buffer(0)]], constant Look& v [[buffer(1)]], constant uint& star [[buffer(3)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const FrontFlare f = flares[i];
    const float px = pixelsPerUnit(v), r = star ? 5 * v.line / px : f.r * smoothstep(0.0, 0.07, f.lit) * (1 - 0.72 * smoothstep(0.35, 1.0, f.lit)), reach = r + 2 / px;
    const float2 on = float2(corner & 2 ? reach : -reach, corner & 1 ? reach : -reach);
    return { float4(onScreen(f.at + on, v), 0, 1), on, r, px, f.lit };
}
// How many times lighter the ground is in its light.
fragment float4 flareLight(FlareOut in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float d = length(in.on), a = saturate((in.r - d) * in.px + 0.5), gone = 1 - smoothstep(0.8, 1.0, in.lit);
    // By day a star shell lights nothing: the sun does.
    return float4(float3(1) + a * gone * (v.optic == SATELLITE ? 5.0 * float3(1.0, 0.97, 0.88) * pow(saturate(1 - d / max(in.r, 0.1)), 0.8) * (FED ? 1 - smoothstep(-0.05, 0.12, v.sun) : 1.0) : float3(0)), 1);
}
fragment float4 flareStar(FlareOut in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float d = length(in.on) * in.px / v.line, a = saturate(1.05 - d + 0.15 * sin(v.time * 31 + in.lit * 60)) * (1 - smoothstep(0.9, 1.0, in.lit));
    return float4(seen(v, float3(4.0, 3.9, 3.4), float3(6, 5.8, 5.0), 4) * a, a);
}
// On the map a front is a line: whoever's trench it is, brighter where it is manned for what comes now, and for a moment where it has changed hands.
fragment float4 trenchFragment(SpanOut in [[stage_in]], constant Look& v [[buffer(0)]]) { return float4(in.ink.rgb * in.stands, 1) * in.ink.a * saturate((in.half_ - spanOff(in)) * in.px + 0.5); }

// A room of the building that is fought for, in the colour of whoever has it; and the marks round it, whole or broken.
fragment float4 roomFragment(SpanOut in [[stage_in]], constant Look& v [[buffer(0)]]) {
    if (in.kind == 10) {
        const float2 e = float2(in.far * 0.5 - abs(in.on.x - in.far * 0.5), in.half_ - 0.55 * v.line / in.px - abs(in.on.y)) * in.px;
        const float inside = saturate(min(e.x, e.y) + 0.5), wall = inside * saturate(v.line * 0.5 + 0.5 - min(e.x, e.y));
        return float4(in.ink.rgb * mix(in.from * 0.55, 0.35 + 1.4 * in.from, wall), 1) * inside * saturate(in.from * 8);
    }
    const float on = in.kind == 12 ? step(fract(in.on.x / max(in.far, 0.1) * 1.0), 0.62) : 1;
    return float4(in.ink.rgb * in.stands, 1) * in.ink.a * on * saturate((in.half_ - spanOff(in)) * in.px + 0.5) * saturate(in.stands * 2);
}

// Gas (Cloud, in StrataCore), as the men in it feel it: it burns, and it takes the heart out of them sooner than it kills.
struct FrontCloud { float2 at; float wide, thick; };
kernel void choke(device Soldier* men [[buffer(0)]], const device uint* start [[buffer(1)]], constant Drill* drills [[buffer(2)]], constant FrontCloud* clouds [[buffer(3)]], constant uint& count [[buffer(4)]],
                  constant Rules& r [[buffer(5)]], uint i [[thread_position_in_grid]]) {
    if (i >= start[r.cells.x * r.cells.y]) return;
    Soldier a = men[i];
    if (drills[kindOf(a.mood)].long_ > 0) return;
    float thick = 0;
    for (uint k = 0; k < count; k++) if (distance_squared(a.at, clouds[k].at) < clouds[k].wide * clouds[k].wide) thick = max(thick, clouds[k].thick);
    if (thick <= 0) return;
    a.health -= 0.05 * thick * DT * (0.3 + 1.4 * rand3(uint3(a.unit, a.rank, r.seed)).x);
    a.nerve -= 0.09 * thick * DT;
    men[i] = a;
}
struct GasOut { float4 at [[position]]; float2 on; float2 p; float wide [[flat]]; float thick [[flat]]; float px [[flat]]; };
vertex GasOut gasVertex(const device FrontCloud* clouds [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const FrontCloud c = clouds[i];
    const float2 on = float2(corner & 2 ? 1 : -1, corner & 1 ? 1 : -1) * c.wide * 1.25;
    return { float4(onScreen(c.at + on, v), 0, 1), on, c.at + on, c.wide, c.thick, pixelsPerUnit(v) };
}
// Smoke comes with its thickness below nothing.
fragment float4 gasFragment(GasOut in [[stage_in]], constant Look& v [[buffer(0)]], constant float2& wind [[buffer(1)]]) {
    const float2 p = in.p - wind * 4.5 * v.time;
    const float d = length(in.on) / in.wide, body = saturate(1.15 - d) * abs(in.thick), curl = frontGrain(p * 0.045 + 7, 71) * 0.6 + frontGrain(p * 0.13, 72) * 0.4;
    if (FED) {
        // No cloud is a disc: it is torn at its edge, thick in lumps, and the sun is on one side of each of them.
        const float2 r1 = float2(0.8 * p.x - 0.6 * p.y, 0.6 * p.x + 0.8 * p.y), r2 = float2(0.6 * p.x + 0.8 * p.y, -0.8 * p.x + 0.6 * p.y);
        const float puff = 0.45 * frontGrain(r1 * 0.085 + 3, 76) + 0.33 * frontGrain(r2 * 0.21, 77) + 0.22 * frontGrain(r1 * 0.55, 78), thick = saturate(1.1 - d * (0.7 + 0.6 * curl)) * abs(in.thick);
        const float a = smoothstep(0.25, 1.15, thick * 1.6 + 0.9 * (puff - 0.5)) * 0.60 * min(1.0, abs(in.thick) * 3), lit = 0.70 + 0.6 * puff;
        return float4(seen(v, 0, (in.thick < 0 ? float3(0.40, 0.40, 0.39) : float3(0.24, 0.255, 0.10)) * daylight(v, flatOf(v)) * lit, 0.22 + 0.08 * puff), 1) * a * (v.optic == THERMAL ? 0.5 : 1.0);
    }
    if (v.optic != STRATEGIC) { const float a = saturate((body * 1.5 - 0.55 * curl) * 1.3) * 0.42; return float4(seen(v, 0, (in.thick < 0 ? float3(0.36) : float3(0.24, 0.255, 0.10)) * daylight(v, flatOf(v)), 0.21), 1) * a; }
    if (in.thick < 0) {
        // On the map: grey, in flat patches that hide what is under them.
        const float puff = 0.6 * frontGrain(p * 0.16 + 3, 74) + 0.4 * frontGrain(p * 0.42, 75), x = body * 1.5 - 1.05 * puff;
        return float4(float3(0.080, 0.083, 0.090) * (0.65 + 0.5 * step(0.42, x) + 0.55 * step(0.66, x)), 1) * smoothstep(0.16, 0.20, x) * 0.88;
    }
    // On the map: a drift of dots, thickest in its middle.
    const float2 cell = floor(p / 3.4), u = rand3(uint3(uint2(int2(cell) + 8192), 73)).xy;
    const float a = saturate(v.line * 0.34 + 0.5 - length((fract(p / 3.4) - 0.25 - 0.5 * u) * 3.4) * in.px) * step(curl * 0.75 + 0.12 * u.x, body);
    return float4(float3(0.62, 0.78, 0.04) * 0.75, 1) * a;
}

// Ground that has been shelled until nothing grows on it: mud, for a camera.
fragment float4 wasteFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant float2& size [[buffer(1)]], texture2d<float> churn [[texture(0)]], texture2d<float> umbra [[texture(6)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float broad = frontGrain(at * 0.035, 81) * 0.55 + frontGrain(at * 0.12, 82) * 0.45, fine = frontGrain(at * 0.7, 83), a = 0.93 * smoothstep(0.30, 0.62, smoothAt(churn, at, size).r + 0.5 * (broad - 0.5));
    // Lumps, lit from the side.
    const float2 e = float2(1.6, 0);
    const float2 slope = float2(frontGrain((at + e.xy) * 0.17 + broad * 3, 84) - frontGrain((at - e.xy) * 0.17 + broad * 3, 84), frontGrain((at + e.yx) * 0.17 + broad * 3, 84) - frontGrain((at - e.yx) * 0.17 + broad * 3, 84)) * 0.42;
    float3 mud = mix(float3(0.070, 0.053, 0.036), float3(0.165, 0.130, 0.090), broad * 0.7 + 0.3 * fine);
    float2 lies = slope;
    if (FED) {
        const float2 s = float2(0.7, 0);
        lies = 0.30 * slope * frontGrain(at * 0.03, 89) + 0.32 * float2(frontGrain((at + s.xy) * 0.62, 90) - frontGrain((at - s.xy) * 0.62, 90), frontGrain((at + s.yx) * 0.62, 90) - frontGrain((at - s.yx) * 0.62, 90)) * frontGrain(at * 0.09, 94);
        mud *= 0.45 + 0.65 * frontGrain(at * 0.0045 + 9, 95) + 0.55 * frontGrain(at * 0.27, 96);
    }
    // Wet in the hollows, dry and pale where it drains, with what grass is left: patches of every size.
    if (FED) mud = mix(mud * mix(0.55, 1.35, frontGrain(at * 0.011, 85) * 0.6 + frontGrain(at * 0.06, 86) * 0.4), float3(0.088, 0.092, 0.050), 0.55 * smoothstep(0.58, 0.75, frontGrain(at * 0.022, 87) * 0.7 + frontGrain(at * 0.31, 88) * 0.3));
    return float4(seen(v, 0, mud * (skylight(v) + sunlight(v) * facingOf(v, FED ? lies : slope) * (1 - umbra.read(uint2(in.at.xy)).r)), (0.13 + 0.09 * saturate(v.sun)) * (0.45 + 0.7 * broad + 0.4 * fine)), 1) * a;
}
// What is left of a tree: a trunk seen from its end, and its shadow, which is all one notices.
vertex SpanOut snagVertex(const device float2* snags [[buffer(0)]], constant Look& v [[buffer(1)]], constant uint& shadow [[buffer(3)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const float3 u = rand3(uint3(i, 91, 7));
    const float px = pixelsPerUnit(v), half_ = shadow ? 0.45 : 0.6 + 0.3 * u.x, reach = half_ + 1.5 / px;
    const float2 to = shadow ? shadowOf(v) * (6 + 14 * u.y) : turned(6.2831853 * u.z) * 2.2 * u.y;
    const float far = max(length(to), 0.05);
    const float2 way = to / far, on = float2(corner & 2 ? far + reach : -reach, corner & 1 ? reach : -reach);
    return { float4(onScreen(snags[i] + way * on.x + float2(-way.y, way.x) * on.y, v), 0, 1), on, half_, far, px, 0, 1, 0, way, 0 };
}
fragment float4 snagShade(SpanOut in [[stage_in]]) { return saturate((in.half_ - spanOff(in)) * in.px + 0.5) * saturate(in.half_ * in.px * 1.4); }
fragment float4 snagFragment(SpanOut in [[stage_in]], constant Look& v [[buffer(0)]]) { return float4(seen(v, 0, float3(0.085, 0.07, 0.055) * daylight(v, 0.8), 0.2 + 0.1 * saturate(v.sun)), 1) * saturate((in.half_ - spanOff(in)) * in.px + 0.5); }
