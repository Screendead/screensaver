// What each general means to do, as a campaign atlas has it. An arrow is a ribbon along its road (Atlas.Point): `on` is how far along it a
// place is, in units, and how far to the side.

struct Turn { float2 at, side, wasAt, wasSide; float along, wasAlong; };
// Atlas.Sweep. great: what the whole army is about, or else what one corps does; wide: half its breadth at the tail; ends: when it was given up, or 0; seconds
// of the onlooker's, and units. bold: until when it stays as bright as when it was new, or 0; a small one is that bright only then, and else has `rest`.
struct Sweep { uint kind, side, great, seed; float long_, was, wide, made, sets, ends, bold, rest; };
constant uint STRIKE = 0, HOLD = 1, FEINT = 2, FLANK = 3, RESERVE = 4;
constant float DRAWS = 2.5, CRUMBLES = 1.5;

struct Ribbon { float4 at [[position]]; float2 on; float3 ink [[flat]]; };
vertex Ribbon planVertex(const device Turn* turns [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant Sweep& w [[buffer(3)]], uint i [[vertex_id]]) {
    const Turn b = turns[i / 2];
    const float reach = (w.kind == HOLD ? 10.0 : w.kind == RESERVE ? 6.0 : w.wide * 1.2) + 3 * v.line / pixelsPerUnit(v), t = i & 1 ? reach : -reach;
    return { float4(onScreen(mix(b.wasAt + b.wasSide * t, b.at + b.side * t, v.part), v), 0, 1), float2(mix(b.wasAlong, b.along, v.part), t), inkOf(w.side, inks) };
}
// How far p is from the line from a to b.
static inline float off(float2 p, float2 a, float2 b) {
    const float2 d = b - a, q = p - a;
    return length(q - d * saturate(dot(q, d) / dot(d, d)));
}
// A row of dots along a line that p is `far` from, `along` it.
static inline float dotted(float along, float far, float apart, float size, float px) { return saturate(size * px + 0.5 - length(float2((fract(along / apart) - 0.5) * apart, far)) * px); }

fragment float4 planFragment(Ribbon in [[stage_in]], constant Look& v [[buffer(0)]], constant Sweep& w [[buffer(1)]]) {
    const float px = pixelsPerUnit(v), age = v.time - w.made, gone = w.ends > 0 ? (v.time - w.ends) / CRUMBLES : 0, all = mix(w.was, w.long_, v.part);
    float s = in.on.x, t = in.on.y;
    const float x = saturate(age / DRAWS), grown = all * (1 - (1 - x) * (1 - x));
    if (gone >= 1 || age <= 0) return 0;
    if (gone > 0) {
        const float crumb = rand3(uint3(uint(max(s, 0.0) / 4), t > 0 ? 1 : 0, w.seed)).x;
        if (crumb < gone * 1.05) return 0;
        t += (crumb - 0.5) * 22 * gone * gone;
    }

    // A great arrow is boldest and brightest when it is new, so that a change of mind is seen, and then lies quiet on the map, over the small ones.
    const bool great = w.great, waits = v.time < w.sets;
    const float settled = w.bold > 0 ? smoothstep(0.0, 2.0, v.time - w.bold) : smoothstep(DRAWS + 1.2, DRAWS + 3.7, age), bold = v.line * (great ? mix(1.45, 1.0, settled) : w.bold > 0 ? mix(1.4, 0.8, settled) : 0.8), line = 0.42 * bold;
    float a = 0;
    if (w.kind == HOLD) {
        // A line to be held, with teeth towards whoever comes.
        const float reveal = grown * 0.5 - abs(s - all * 0.5), saw = 6.5 * (1 - abs(2 * fract(s / 9) - 1));
        a = max(inked(t * px, 0.75 * bold), inked((t - saw) * 0.57 * px, line) * step(0, t)) * saturate(reveal * px + 0.5);
    } else if (w.kind == RESERVE) {
        a = max(inked(t * px, line) * step(s, grown), inked((t + 4.5) * px, line) * step(fract(s / all * 9 + v.time * 0.12), 0.55) * step(s, grown));
    } else {
        // Its outline: the sides, the notch it starts from, the barbs, the edges of the head.
        const float y = abs(t), H = min((great ? 2.5 : 2.2) * w.wide, 0.55 * grown), N = grown - H, head = 1.18 * w.wide, neck = 0.40 * w.wide;
        const float half_ = mix(w.wide, neck, pow(saturate(s / max(N, 1.0)), 0.75)), notch = 0.8 * (w.wide - y);
        const float body = s < N ? abs(y - half_) : 1e3, tail = s < w.wide * 1.2 ? off(float2(s, y), float2(0, w.wide), float2(0.8 * w.wide, 0)) : 1e3;
        const float barb = off(float2(s, y), float2(N, neck), float2(N, head)), edge = off(float2(s, y), float2(N, head), float2(grown, 0));
        const float d = min(min(s < notch ? 1e3 : body, tail), min(barb, edge)), in_ = s > N ? (grown - s) * head / H - y : -1;
        if (w.kind == FLANK) {
            // The secret march is all in dots, and its head is open.
            const float size = max(great ? 1.5 : 0.9, 0.7 * v.line / px), apart = great ? 7.5 : 6.0;
            a = great ? max(max(dotted(s - v.time * 10, s < notch ? 1e3 : body, apart, size, px), dotted(s * 1.2, edge, apart, size, px)), max(dotted(y, barb, apart, size, px), dotted(y, tail, apart, size, px)))
                      : max(dotted(s - v.time * 10, s < N ? y : 1e3, apart, size, px), inked(edge * px, line));
        } else {
            if (w.kind == STRIKE) {
                a = inked(d * px, 0.62 * bold);
                // What waits for its hour is an empty shape.
                if (!waits) {
                    const float chevron = (fract((s + 0.8 * y - v.time * 24) / 24) - 0.5) * 24 * 0.78;
                    a = max(a, saturate(in_ * px + 0.5) * step(N, s));
                    if (great) a = max(a, 0.8 * inked(chevron * px, line) * step(y, half_ - 2.5) * step(1.2 * w.wide, s) * step(s, N - 2));
                }
            } else {
                // A show is broken all along; a lure is whole, but its head is empty.
                a = inked(d * px, w.kind == FEINT ? line * 1.15 : 0.55 * bold) * (w.kind == FEINT ? step(fract((s + y - v.time * 14) / 11), 0.5) : 1);
            }
        }
    }
    // A flash runs up it as its troops set out.
    const float since = v.time - w.sets;
    float light = great ? mix(3.3, w.kind == FLANK ? 1.25 : 0.78, settled) : w.bold > 0 ? mix(3.3, w.rest, settled) : w.rest;
    if (great && w.sets > w.made && since > 0 && since < 3) light = max(light, 2.4 * exp(-since * 1.3)) + (abs(s - since * all / 1.3) < 9 ? 2.0 : 0.0);
    light *= smoothstep(0.0, 0.3, v.dawn) * (gone > 0 ? 1.3 : 1.0);
    a *= step(0.01, light) * step(v.dusk, 0.3);
    return float4(marked(v, in.ink * min(light, BRIGHTEST)) * a, a);
}

// What each side fights to keep (Atlas.Citadel): the trace of a fort, and in it a keep that beats like a heart. beat: heartbeats so far.
struct Citadel { float2 at; float beat, threat, fell; uint side; };
constant float FORT = 17;
struct Keep { float4 at [[position]]; float2 from; float3 ink [[flat]]; float beat [[flat]]; float threat [[flat]]; float fell [[flat]]; };
vertex Keep citadelVertex(const device Citadel* citadels [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Citadel c = citadels[i];
    if (v.dawn < 0.25 || v.dusk > 0.45) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0 };
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * FORT * 5.2;
    return { float4(onScreen(c.at + o, v), 0, 1), o, inkOf(c.side, inks), c.beat, c.threat, c.fell };
}
// How far p is from the trace of a fort of five bastions whose tips lie at 1.
static inline float trace(float2 p) {
    const float a = abs(fract(atan2(p.y, p.x) / 6.2831853 * 5 + 0.25) - 0.5) * 6.2831853 / 5;
    const float2 q = length(p) * float2(cos(a), sin(a));
    return min(min(off(q, float2(1, 0), float2(0.76, 0.21)), off(q, float2(0.76, 0.21), float2(0.60, 0.15))), off(q, float2(0.60, 0.15), float2(0.545, 0.396)));
}
// The same place on the ground: a redoubt of banked earth, tents within it, and the side's colours. `ink` is its cloth.
static inline float bankOf(float2 p) { return max(1 - trace(p / FORT) * FORT / 2.1, 0.0); }
vertex Keep redoubtVertex(const device Citadel* citadels [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Citadel c = citadels[i];
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * FORT * 1.6;
    return { float4(onScreen(c.at + o, v), 0, 1), o, clothOf(inkOf(c.side, inks)), c.beat, c.threat, c.fell };
}
fragment float4 redoubtFragment(Keep in [[stage_in]], constant Look& v [[buffer(0)]], constant Country& c [[buffer(1)]], constant float2& wind [[buffer(2)]], texture2d<float> grain [[texture(0)]],
                                texture2d<float> lie [[texture(7)]]) {
    const float px = pixelsPerUnit(v), far = length(in.from);
    const float2 p = in.from, falls = shadowOf(v);
    const float4 n = grainAt(grain, p, 40);
    // The bank is as high as a man's breast on the outside, with a ditch before it.
    const float bank = bankOf(p), e = 0.4, rises = (bankOf(p + SUNWARD * e) - bankOf(p - SUNWARD * e)) / (2 * e) * 2.6;
    float shade = 0;
    for (int k = 1; k < 5; k++) shade = max(shade, step(k * 0.7, bankOf(p - falls * k * 0.7) * 2.8));
    float a = max(smoothstep(0.0, 0.35, bank), 0.55 * smoothstep(1.25, 0.85, far / FORT * (0.9 + 0.25 * n.r))), warm = 0.24 + 0.06 * (n.a - 0.5);
    float3 skin = c.soil.rgb * (0.85 + 0.9 * (n.a - 0.5) + 0.5 * (n.b - 0.45));
    float sunny = max(facingOf(v, SUNWARD * rises * step(0.01, bank)), 0.0) * (1 - (bank > 0.2 ? 0.0 : shade));
    if (in.fell > 0) { skin = mix(skin, float3(0.03), 0.7); a *= smoothstep(0.35, 0.6, n.r + 0.2); }
    else {
        for (int k = 0; k < 11; k++) {
            // Tents, in a ring about the general's.
            const float2 way = turned(k * 0.6283 + 0.3), at = k == 10 ? float2(0) : way * FORT * 0.40, q = p - at, half_ = k == 10 ? float2(3.6, 2.2) : float2(1.7, 1.15), t = k == 10 ? q : float2(dot(q, way), dot(q, float2(-way.y, way.x)));
            const float2 s = q - falls * 1.6, sq = k == 10 ? s : float2(dot(s, way), dot(s, float2(-way.y, way.x)));
            if (all(abs(sq) < half_)) sunny = min(sunny, 0.0);
            const float on = barOf(t, half_, px);
            if (on <= 0) continue;
            const float2 side = k == 10 ? float2(0, 1) : float2(-way.y, way.x);
            skin = mix(skin, k == 10 && fract(t.x / 1.8) < 0.5 ? in.ink * 1.5 : float3(0.52, 0.49, 0.42), on);
            sunny = mix(sunny, max(facingOf(v, -side * sign(t.y) * 0.8), 0.0), on);
            warm = mix(warm, 0.26 + 0.12 * step(0.0, -t.y), on);
            a = max(a, on);
        }
        // Its colours, larger than any other on the field.
        const float2 to = wind / max(length(wind), 1e-3);
        const float s = dot(p, to), t = dot(p, float2(-to.y, to.x)), beat = s * 0.95 - v.time * 6.5, wave = 0.7 * sin(beat) * saturate(s * 0.2), on = saturate(s * px + 0.5) * saturate((13.5 - s) * px + 0.5) * saturate((3.6 - abs(t - wave)) * px + 0.5);
        skin = mix(skin, mix(in.ink * 1.35, float3(0.42), step(abs(s - 3.4), 0.9)) * (0.86 + 0.2 * cos(beat)), on);
        sunny = mix(sunny, flatOf(v), on);
        warm = mix(warm, 0.14, on);
        a = max(a, on);
    }
    return float4((v.optic == THERMAL ? heatOf(warm) : skin * (skylight(v) + sunlight(v) * sunny * lie.read(uint2(in.at.xy)).r)) * a, a);
}
fragment float4 citadelFragment(Keep in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v), far = length(in.from), wall = trace(in.from / FORT) * FORT;
    if (in.fell > 0) {
        if (v.optic != STRATEGIC) return 0;
        // What is left of it.
        const float a = step(0.62, rand3(uint3(int3(int2(floor(in.from / 3)) + 99, 5))).x) * inked(wall * px, 0.5 * v.line);
        return float4(marked(v, in.ink * 0.3) * a, a);
    }
    const float x = fract(in.beat), throb = exp(-9 * x) + (x > 0.24 ? 0.6 * exp(-9 * (x - 0.24)) : 0);
    const float keep = saturate((FORT * 0.17 * (1 + 0.45 * throb) - max(abs(in.from.x), abs(in.from.y))) * px + 0.5);
    const float ring = inked((max(abs(in.from.x), abs(in.from.y)) - FORT * 0.33) * px, 0.3 * v.line);
    float a = max(max(inked(wall * px, 0.62 * v.line), keep), ring), light = 1.8 + 2.0 * throb * (keep > 0 ? 1.0 : 0.4);
    // On a photograph the place itself is there to be seen.
    if (v.optic != STRATEGIC) a = 0;
    // The alarm goes out as the fort's own outline, further and closer together the nearer it is to falling.
    if (in.threat > 0.04 && far > FORT * 0.9) for (int k = 0; k < 3; k++) {
        const float u = fract(in.beat / 3 + k / 3.0), m = 1.15 + (1.2 + 2.6 * in.threat) * u;
        const float echo = inked(trace(in.from / FORT / m) * FORT * m * px, v.line * mix(0.7, 0.3, u)) * step(u, 0.25 + 0.75 * in.threat);
        if (echo > a) { a = echo; light = mix(3.8, 0.7, u); }
    }
    const float rim = v.optic != STRATEGIC ? 0.0 : saturate(1.2 * v.line + 0.5 - wall * px);
    return float4(marked(v, in.ink * min(light, BRIGHTEST)) * a, max(a, rim));
}
