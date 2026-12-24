// The ground as a map: contour lines alone, on black, brighter where the slope they run along faces the light.

// How one display looks at the battle (Board.Look).
struct Look {
    float2 center, span;        // units
    float2 out;                 // picture pixels
    float line;                 // a point of a 1728-point screen and a quarter, in picture pixels
    float part;                 // how far on from the last tick towards the next
    float time;                 // seconds since the battle began, for whoever looks on
    float dawn, dusk;           // how far the battle has come up out of the dark, and gone back into it, each 0 to 1
    float headroom;             // how many times white the screen can show, 1 if no more than white
    uint encoded;               // the target holds sRGB-encoded numbers, not linear light
    uint n;                     // the last tick
    float rate;                 // ticks a second, for whoever looks on
};
// Seconds since something came about in tick `born`, for whoever looks on: what happens in a tick is seen between the last one and it.
static inline float since(uint born, constant Look& v) { return (float(v.n) + v.part - float(born)) / v.rate; }
static inline float2 onScreen(float2 at, constant Look& v) { return (at - v.center) / v.span * float2(2, -2); }
static inline float pixelsPerUnit(constant Look& v) { return v.out.x / v.span.x; }

struct Whole { float4 at [[position]]; };
vertex Whole wholeVertex(uint i [[vertex_id]]) { return { float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1) }; }

// How a landform is drawn (Ground.Tint): the colours of its lines from the lowest ground to the highest, and of all that lies on it.
struct Tint {
    float4 low, mid, high, shore, water, road, wall, tree, mote;
    float bottom, top;          // units of height
    float interval;             // units of height between lines
};
constexpr sampler texels(filter::nearest, address::clamp_to_edge);

// The height at a place, and its slope across and up, in units a unit: a cubic B-spline, so that the lines are smooth however near.
static inline float3 slopeAt(texture2d<float> t, float2 at, float2 size) {
    const float2 n = float2(t.get_width(), t.get_height()), p = at / size * n - 0.5, i = floor(p), f = p - i, g = 1 - f;
    const float4 x = float4(g.x * g.x * g.x, 4 - 6 * f.x * f.x + 3 * f.x * f.x * f.x, 4 - 6 * g.x * g.x + 3 * g.x * g.x * g.x, f.x * f.x * f.x) / 6;
    const float4 y = float4(g.y * g.y * g.y, 4 - 6 * f.y * f.y + 3 * f.y * f.y * f.y, 4 - 6 * g.y * g.y + 3 * g.y * g.y * g.y, f.y * f.y * f.y) / 6;
    const float4 dx = float4(-g.x * g.x, -4 * f.x + 3 * f.x * f.x, 4 * g.x - 3 * g.x * g.x, f.x * f.x) * 0.5;
    const float4 dy = float4(-g.y * g.y, -4 * f.y + 3 * f.y * f.y, 4 * g.y - 3 * g.y * g.y, f.y * f.y) * 0.5;
    const float4 a = t.gather(texels, i / n), b = t.gather(texels, (i + float2(2, 0)) / n), c = t.gather(texels, (i + float2(0, 2)) / n), d = t.gather(texels, (i + 2) / n);
    const float4 rows[4] = { float4(a.wz, b.wz), float4(a.xy, b.xy), float4(c.wz, d.wz), float4(c.xy, d.xy) };
    float3 sum = 0;
    for (int k = 0; k < 4; k++) { const float along = dot(rows[k], x); sum += float3(along * y[k], dot(rows[k], dx) * y[k], along * dy[k]); }
    return float3(sum.x, sum.yz * n / size);
}
// The same smoothing, of a texture the sampler can mix.
static inline float4 smoothAt(texture2d<float> t, float2 at, float2 size) {
    const float2 n = float2(t.get_width(), t.get_height()), p = at / size * n - 0.5, i = floor(p), f = p - i, g = 1 - f;
    const float2 w0 = g * g * g / 6, w1 = (4 - 6 * f * f + 3 * f * f * f) / 6, w3 = f * f * f / 6, w2 = 1 - w0 - w1 - w3, one = w0 + w1, two = w2 + w3;
    const float2 a = (i - 0.5 + w1 / one) / n, b = (i + 1.5 + w3 / two) / n;
    return (t.sample(ground, float2(a.x, a.y)) * one.x + t.sample(ground, float2(b.x, a.y)) * two.x) * one.y
         + (t.sample(ground, float2(a.x, b.y)) * one.x + t.sample(ground, float2(b.x, b.y)) * two.x) * two.y;
}
// A line `half_` pixels to either side of where `far`, in pixels, is nothing.
static inline float inked(float far, float half_) { return saturate(half_ + 0.5 - abs(far)); }

fragment float4 groundFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant Rules& r [[buffer(1)]], constant Tint& t [[buffer(2)]], constant float4* inks [[buffer(3)]],
                               texture2d<float> relief [[texture(0)]], texture2d<float> wet [[texture(1)]], texture2d<float> sway [[texture(2)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float px = pixelsPerUnit(v);
    const float2 in_ = smoothAt(wet, at, r.size).xy;
    // Whose it is: the two who have most of it, taken in order, so that what lies between them runs smoothly through nothing.
    const float4 held = smoothAt(sway, at, float2(sway.get_width(), sway.get_height()) * 32);
    uint one = 0, two = 1;
    if (held.y > held.x) { one = 1; two = 0; }
    if (held.z > held[one]) { two = one; one = 2; } else if (held.z > held[two]) two = 2;
    if (held.w > held[one]) { two = one; one = 3; } else if (held.w > held[two]) two = 3;
    const float lead = held[one] - held[two], between = one < two ? lead : -lead, lean = smoothstep(0.04, 0.45, lead);
    const float3 own = inks[one].rgb;
    float3 c = 0;
    if (in_.x < 1.5 && in_.y < 1.5) {
        const float3 h = slopeAt(relief, at, r.size);
        const float slope = max(length(h.yz), 1e-4), apart = t.interval / slope * px;
        const float level = h.x / t.interval, k = round(level), off = (level - k) * apart;
        const bool fifth = fmod(abs(k), 5) < 0.5;
        float ink = inked(off, v.line * (fifth ? 0.3 : 0.16)) * smoothstep(0.005, 0.025, slope);
        if (!fifth) ink *= smoothstep(1.2, 3.2, apart / v.line * 2);
        // The light is low and comes from the upper left; a line whose slope faces it is bright, one in the lee almost gone.
        const float facing = dot(h.yz / slope, normalize(float2(0.6, 0.8)));
        ink *= (fifth ? 1.7 : 1.15) * mix(0.14, 1.0, smoothstep(-0.75, 0.9, facing));
        const float high = saturate((h.x - t.bottom) / (t.top - t.bottom));
        c = mix(mix(t.low.rgb, t.mid.rgb, smoothstep(0.0, 0.5, high)), t.high.rgb, smoothstep(0.5, 1.0, high));
        c = mix(c, own * (0.14 + 1.15 * max(c.r, max(c.g, c.b))), 0.9 * lean) * ink * saturate(1 - max(in_.x, in_.y));
    }
    // Water: its edge, and lines along it that come in to the shore, closest there.
    if (in_.x > -2) {
        const float deep = max(in_.x, 0.0), wave = 2 * (sqrt(1 + deep / 3) - 1), grow = 3 * (1 + wave / 2), beat = wave + v.time * 0.12;
        const float glint = 0.35 + 0.65 * smoothstep(-0.4, 0.8, sin(at.x * 0.071 + sin(at.y * 0.053 + v.time * 0.10) * 2.1) * sin(at.y * 0.083 - at.x * 0.021 + v.time * 0.07));
        c += mix(t.shore.rgb, own * 0.6, 0.85 * lean) * inked(in_.x * px, v.line * 0.34);
        c += t.water.rgb * inked((beat - round(beat)) * grow * px, v.line * 0.1) * smoothstep(0.35, 1.0, wave) * exp(-wave * 0.34) * glint;
    }
    // Lava, likewise, but slow, and hottest inside.
    if (in_.y > -2) {
        const float deep = max(in_.y, 0.0), beat = deep * 0.22 - v.time * 0.035 + 0.25 * sin(at.x * 0.11 + sin(at.y * 0.09) * 2);
        c = c * saturate(-in_.y) + float3(0.42, 0.035, 0.0) * inked(in_.y * px, v.line * 0.42) + float3(0.36, 0.06, 0.0) * inked((beat - round(beat)) / 0.22 * px, v.line * 0.16) * smoothstep(1.0, 4.0, deep);
    }
    // Where two sides meet, a line half in the ink of each, and behind it, on either side, three more that thin out, as a chart draws a coast.
    // `between` leaps where the second of the two changes, though `lead` does not.
    const float met = smoothstep(0.55, 0.8, held[one] + held[two]), steep = max(length(float2(dfdx(between), dfdy(between))), 1e-6), back = lead / max(length(float2(dfdx(lead), dfdy(lead))), 1e-6) / px;
    const float front = inked(between / steep, 0.85 * v.line) * met * step(lead, 0.2);
    float shade = 0;
    for (int k = 1; k < 4; k++) shade = max(shade, inked((back - (2.5 * k + 1.5 * k * k)) * px, 0.16 * v.line) * (0.62 - 0.15 * k));
    c = max(c, own * shade * met * step(lead, 0.7));
    c = mix(c, own * 1.7, front);
    return float4(c, 1);
}

struct Tree { float2 at; float size, shade; };
vertex Speck treeVertex(const device Tree* trees [[buffer(0)]], constant Look& v [[buffer(1)]], constant Tint& t [[buffer(2)]], constant float4* inks [[buffer(3)]],
                         texture2d<float> sway [[texture(0)]], uint i [[vertex_id]]) {
    const Tree a = trees[i];
    const float4 held = sway.sample(ground, a.at / (float2(sway.get_width(), sway.get_height()) * 32), level(0));
    const float3 own = inks[0].rgb * held.x + inks[1].rgb * held.y + inks[2].rgb * held.z + inks[3].rgb * held.w;
    return speckAt(onScreen(a.at, v), a.size * 0.4 * pixelsPerUnit(v), mix(t.tree.rgb, own * 0.17, 0.75 * min(held.x + held.y + held.z + held.w, 1.0)) * mix(0.4, 1.0, a.shade));
}

// What men have built (Field.Stroke): a strip from end to end, on which its lines are drawn.
constant uint ROAD = 0, BRIDGE = 1, FORD = 2, WALL = 3, HOUSE = 4, RUIN = 5;
struct Mark { float2 a, b; float width, from; uint kind, spare; };
struct Strip { float4 at [[position]]; float2 on; float half_ [[flat]]; float far [[flat]]; float px [[flat]]; float line [[flat]]; uint kind [[flat]]; float3 ink [[flat]]; };
vertex Strip markVertex(const device Mark* marks [[buffer(0)]], constant Look& v [[buffer(1)]], constant Tint& t [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Mark m = marks[i];
    const float px = pixelsPerUnit(v), far = length(m.b - m.a), wide = m.kind == BRIDGE || m.kind == FORD ? m.width * 0.5 : 0, over = 0.5 * v.line / px, reach = wide + 2 * over + 1 / px;
    const float2 way = far > 0.01 ? (m.b - m.a) / far : float2(1, 0), on = float2(corner & 2 ? far + over : -over, corner & 1 ? reach : -reach);
    const float3 ink = m.kind == ROAD || m.kind == BRIDGE ? t.road.rgb : m.kind == FORD ? t.water.rgb * 1.6 : t.wall.rgb * (m.kind == WALL ? 1.0 : m.kind == HOUSE ? 0.55 : 0.42);
    return { float4(onScreen(m.a + way * on.x + float2(-way.y, way.x) * on.y, v), 0, 1), on + float2(m.kind == ROAD ? m.from : 0, 0), wide, far, px, v.line, m.kind, ink };
}
fragment float4 markFragment(Strip in [[stage_in]]) {
    float a = 0;
    const float x = in.on.x, y = abs(in.on.y);
    switch (in.kind) {
        case ROAD: { const float d = abs(fract(x / 11) - 0.5) * 11; a = inked(y * in.px, in.line * 0.22) * saturate((3.6 - d) * in.px + 0.5); break; }
        case BRIDGE: {
            const float ends = saturate((min(x, in.far - x)) * in.px + 1);
            a = max(inked((y - in.half_) * in.px, in.line * 0.36), 0.4 * inked((fract(x / 4 + 0.5) - 0.5) * 4 * in.px, in.line * 0.12) * step(y, in.half_)) * ends;
            break;
        }
        case FORD: {
            // Stones, in rows that do not line up.
            const float2 p = float2(x, in.on.y) / 5.2, row = float2(0, floor(p.x) * 0.5), q = fract(p + row.xy) - 0.5;
            a = saturate(0.8 * in.line * 0.5 + 0.5 - length(q * 5.2) * in.px) * step(y, in.half_);
            break;
        }
        case WALL: a = inked(y * in.px, in.line * 0.3); break;
        default: a = inked(y * in.px, in.line * 0.18);
    }
    return float4(in.ink * a, a);
}

// What drifts: motes on the current of a stream (Ground.Mote), and on the wind.
struct Mote { uint first, count; float across, phase, pace, size; };
vertex Strip currentVertex(const device Mote* motes [[buffer(0)]], constant Look& v [[buffer(1)]], constant Tint& t [[buffer(2)]], const device float4* course [[buffer(3)]],
                           uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Mote m = motes[i];
    const float px = pixelsPerUnit(v), s = fract(m.phase + v.time * m.pace / (m.count * 4.0)) * (m.count - 3), k = floor(s), f = s - k;
    const device float4* p = course + m.first + uint(k);
    const float2 a = mix(p[0].xy, p[1].xy, f), b = mix(p[1].xy, p[2].xy, f), way = (b - a) / max(distance(a, b), 0.01), side = float2(-way.y, way.x);
    const float half_ = mix(p[0].z, p[1].z, f), long_ = m.size * 0.5, over = 0.5 * v.line / px, reach = 2 * over;
    const float2 on = float2(corner & 2 ? long_ + over : -long_ - over, corner & 1 ? reach : -reach);
    const float ends = saturate(4 * min(s, m.count - 3 - s) / m.count * 4);
    const bool hot = p[0].w > 0;
    return { float4(onScreen(a + side * m.across * half_ + way * on.x + side * on.y, v), 0, 1), on, 0, 0, px, v.line, HOUSE, (hot ? float3(0.5, 0.09, 0.0) : t.mote.rgb) * ends };
}
vertex Strip windVertex(constant Look& v [[buffer(0)]], constant Tint& t [[buffer(1)]], constant float4& wind [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const float3 u = rand3(uint3(i, 77, 5)), w = rand3(uint3(i, 78, 9));
    const float2 size = wind.zw, way = wind.xy, side = float2(-way.y, way.x);
    const float px = pixelsPerUnit(v), life = 7 + 6 * w.x, turn = v.time / life + w.y, x = fract(turn), n = floor(turn);
    const float2 from = rand3(uint3(i, uint(n), 3)).xy * size, at = from + way * (x - 0.5) * life * (12 + 16 * u.z) + side * 5 * sin(x * 7 + u.x * 6);
    const float long_ = 1.2 + 2.6 * u.z, over = 0.5 * v.line / px;
    const float2 on = float2(corner & 2 ? long_ : -long_, corner & 1 ? 2 * over : -2 * over);
    return { float4(onScreen(at + way * on.x + side * on.y, v), 0, 1), on, 0, 0, px, v.line, HOUSE, t.high.rgb * 0.8 * (0.35 + 0.65 * w.z) * sin(x * M_PI_F) };
}

// A shell's crater, dug into the relief: a bowl with a rim.
struct Dent { float4 at [[position]]; float box [[point_size]]; float deep [[flat]]; };
vertex Dent dentVertex(const device Burst* bursts [[buffer(0)]], constant Rules& r [[buffer(1)]], constant float2& grid [[buffer(2)]], uint i [[vertex_id]]) {
    const Burst b = bursts[(r.n % BURST_TICKS) * r.bursts + i];
    return { float4((b.at / r.size - 0.5) * float2(2, -2), b.size > 0 ? 0 : -9, 1), b.size * 2.2 * grid.x / r.size.x, b.size * 0.16 };
}
fragment float4 dentFragment(Dent in [[stage_in]], float2 p [[point_coord]]) {
    const float x = length(p - 0.5) * 2;
    return x > 1 ? 0 : -in.deep * (1 - 3.2 * x * x * (1 - 0.72 * x * x)) * (1 - x * x);
}
