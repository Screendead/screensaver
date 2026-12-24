// What each general means to do, as a campaign atlas has it. An arrow is a ribbon along its road (Atlas.Point): `on` is how far along it a
// place is, in units, and how far to the side.

struct Turn { float2 at, side; float along, spare; };
// Atlas.Sweep. wide: half its breadth at the tail; ends: when it was given up, or 0; seconds of the battle, and units.
struct Sweep { uint kind, side; float long_, wide, made, sets, ends, done, seed; };
constant uint STRIKE = 0, HOLD = 1, FEINT = 2, FLANK = 3, RESERVE = 4;
constant float DRAWS = 2.5, CRUMBLES = 1.5;

struct Ribbon { float4 at [[position]]; float2 on; float3 ink [[flat]]; };
vertex Ribbon planVertex(const device Turn* bends [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant Sweep& w [[buffer(3)]], uint i [[vertex_id]]) {
    const Turn b = bends[i / 2];
    const float reach = (w.kind == FLANK ? 8.0 : w.kind == HOLD ? 10.0 : w.kind == RESERVE ? 6.0 : w.wide * 1.2) + 3 * v.line / pixelsPerUnit(v), t = i & 1 ? reach : -reach;
    return { float4(onScreen(b.at + b.side * t, v), 0, 1), float2(b.along, t), inkOf(w.side, inks) };
}
// How far p is from the line from a to b.
static inline float off(float2 p, float2 a, float2 b) {
    const float2 d = b - a, q = p - a;
    return length(q - d * saturate(dot(q, d) / dot(d, d)));
}
fragment float4 planFragment(Ribbon in [[stage_in]], constant Look& v [[buffer(0)]], constant Sweep& w [[buffer(1)]]) {
    const float px = pixelsPerUnit(v), age = v.time - w.made, gone = w.ends > 0 ? (v.time - w.ends) / CRUMBLES : 0;
    float s = in.on.x, t = in.on.y;
    const float x = saturate(age / DRAWS), grown = w.long_ * (1 - (1 - x) * (1 - x));
    if (gone >= 1 || age <= 0) return 0;
    const float crumb = rand3(uint3(uint(max(s, 0.0) / 4), t > 0 ? 1 : 0, uint(w.seed))).x;
    if (gone > 0) { if (crumb < gone * 1.05) return 0; t += (crumb - 0.5) * 22 * gone * gone; }

    // It is boldest and brightest when it is new, so that a change of mind is seen, and then no more than a mark on the map.
    const float settled = smoothstep(DRAWS + 1.2, DRAWS + 3.7, age), bold = v.line * mix(1.35, 0.8, settled), line = 0.42 * bold;
    float a = 0;
    if (w.kind == HOLD) {
        // A line to be held, with teeth towards whoever comes.
        const float reveal = grown * 0.5 - abs(s - w.long_ * 0.5), saw = 6.5 * (1 - abs(2 * fract(s / 9) - 1));
        a = max(inked(t * px, 0.75 * bold), inked((t - saw) * 0.57 * px, line) * step(0, t)) * saturate(reveal * px + 0.5);
    } else if (w.kind == RESERVE) {
        a = max(inked(t * px, line) * step(s, grown), inked((t + 4.5) * px, line) * step(fract(s / w.long_ * 9 + v.time * 0.12), 0.55) * step(s, grown));
    } else {
        const float y = abs(t), marched = min(w.done * w.long_, w.long_ - 2.6 * w.wide) - 26 * crumb;
        if (s < marched && w.done > 0) return 0;
        if (w.kind == FLANK) {
            const float tip = grown - s;
            const float dots = length(float2((fract((s - v.time * 15) / 9) - 0.5) * 9, t)) * px - max(1.35 * px, 0.7 * bold);
            a = tip < 17 ? saturate((tip * 0.36 - y) * px + 0.5) * step(0, tip) : saturate(0.5 - dots);
        } else {
            const float H = min(2.5 * w.wide, 0.6 * grown), N = grown - H, head = 1.18 * w.wide, neck = 0.40 * w.wide, half_ = mix(w.wide, neck, pow(saturate(s / max(N, 1.0)), 0.75));
            // Its outline: the sides, the notch it starts from, the barbs, the edges of the head.
            float d = s < N ? abs(y - half_) : 1e3;
            if (s < w.wide * 1.2) { d = s < 0.8 * (w.wide - y) ? 1e3 : d; d = min(d, off(float2(s, y), float2(0, w.wide), float2(0.8 * w.wide, 0))); }
            const float edge = min(off(float2(s, y), float2(N, neck), float2(N, head)), off(float2(s, y), float2(N, head), float2(grown, 0)));
            const float in_ = s > N ? (grown - s) * head / H - y : -1;
            d = min(d, edge);
            if (w.kind == STRIKE) {
                const float chevron = (fract((s + 0.8 * y - v.time * 24) / 24) - 0.5) * 24 * 0.78;
                a = max(inked(d * px, 0.62 * bold), saturate(in_ * px + 0.5) * step(N, s));
                a = max(a, 0.7 * inked(chevron * px, line) * step(y, half_ - 2.5) * step(1.2 * w.wide, s) * step(s, N - 2));
            } else {
                // A show is broken all along; a lure is whole, but its head is empty.
                a = inked(d * px, w.kind == FEINT ? line * 1.15 : 0.55 * bold) * (w.kind == FEINT ? step(fract((s + y - v.time * 14) / 17), 0.46) : step(fract((s - v.time * 20) / 30), 0.86));
            }
        }
    }
    // A flash runs up it as the corps sets out.
    const float since = v.time - w.sets;
    float light = mix(3.3, 0.28, settled);
    if (since > 0 && since < 3) light = max(light, 1.8 * exp(-since * 1.8)) + (abs(s - since * w.long_ / 1.3) < 9 ? 2.0 : 0.0);
    light *= smoothstep(0.0, 0.3, v.dawn) * (gone > 0 ? 1.3 : 1.0);
    a *= step(0.01, light) * step(v.dusk, 0.3);
    return float4(in.ink * min(light, BRIGHTEST) * a, a);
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
fragment float4 citadelFragment(Keep in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v), far = length(in.from), wall = trace(in.from / FORT) * FORT;
    if (in.fell > 0) {
        // What is left of it.
        const float a = step(0.62, rand3(uint3(int3(int2(floor(in.from / 3)) + 99, 5))).x) * inked(wall * px, 0.5 * v.line);
        return float4(in.ink * 0.3 * a, a);
    }
    const float x = fract(in.beat), throb = exp(-9 * x) + (x > 0.24 ? 0.6 * exp(-9 * (x - 0.24)) : 0);
    const float keep = saturate((FORT * 0.17 * (1 + 0.45 * throb) - max(abs(in.from.x), abs(in.from.y))) * px + 0.5);
    const float ring = inked((max(abs(in.from.x), abs(in.from.y)) - FORT * 0.33) * px, 0.3 * v.line);
    float a = max(max(inked(wall * px, 0.62 * v.line), keep), ring), light = 1.8 + 2.0 * throb * (keep > 0 ? 1.0 : 0.4);
    // The alarm goes out as the fort's own outline, further and closer together the nearer it is to falling.
    if (in.threat > 0.04 && far > FORT * 0.9) for (int k = 0; k < 3; k++) {
        const float u = fract(in.beat / 3 + k / 3.0), m = 1.15 + (1.2 + 2.6 * in.threat) * u;
        const float echo = inked(trace(in.from / FORT / m) * FORT * m * px, v.line * mix(0.7, 0.3, u)) * step(u, 0.25 + 0.75 * in.threat);
        if (echo > a) { a = echo; light = mix(3.8, 0.7, u); }
    }
    const float rim = saturate(1.2 * v.line + 0.5 - wall * px);
    return float4(in.ink * min(light, BRIGHTEST) * a, max(a, rim));
}
