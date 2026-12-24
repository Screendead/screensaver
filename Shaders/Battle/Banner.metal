// Those who command: where they stand, and their orders on the way.

struct Officer { float2 at; uint side, rank; };             // rank: 0 the general, 1 a marshal
struct Order { float2 from, to; float born; uint side, rank, spare; };    // rank: 0 from the general, 1 from a marshal, 2 a captain's report
// An officer's end, and the general of whoever has won.
struct Tale { float2 heart, wind; struct Fall { float2 at; float born; uint side, rank, spare[3]; } falls[4]; };
constant float MOURNED = 2.4;

// How far the news of a fall has come, in units.
static inline float newsOf(Tale::Fall f, float time) { return (f.rank == 0 ? 300.0 : 110.0) * (1 - exp(-1.7 * (time - f.born))); }

struct Banner { float4 at [[position]]; float2 from; float4 ink [[flat]]; float2 wind [[flat]]; float high [[flat]]; float seed [[flat]]; uint rank [[flat]]; };
vertex Banner bannerVertex(const device Officer* officers [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant Tale& tale [[buffer(3)]],
                           uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Officer o = officers[i];
    const float high = (o.rank == 0 ? 17.0 : 12.0) * v.line * smoothstep(0.55, 0.75, v.dawn - 0.02 * float(i % 7)) * (1 - smoothstep(0.35, 0.55, v.dusk));
    if (high < 1) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0 };
    const float2 p = float2(corner & 1 ? 2 : -2, corner & 2 ? 3 : -0.2) * high;
    return { float4(onScreen(o.at, v) + p / v.out * 2, 0, 1), p, float4(inkOf(o.side, inks), 1), normalize(float2(tale.wind.x < 0 ? -1 : 1, -0.35 * tale.wind.y / length(tale.wind))), high, float(i) * 1.7, o.rank };
}
fragment float4 bannerFragment(Banner in [[stage_in]], constant Look& v [[buffer(0)]]) {
    // Streamers from the top of a bare pole, out on the wind: three for a general, one for a marshal.
    const float h = in.high;
    const float2 p = in.from, q = p - float2(0, h);
    const float pole = max(abs(p.x) - 0.32 * v.line, max(-p.y, p.y - h - 1.5 * v.line));
    float cloth = 1e3, fold = 0;
    for (int k = in.rank == 0 ? -1 : 0; k <= (in.rank == 0 ? 1 : 0); k++) {
        const float2 to = float2x2(cos(0.34 * k), sin(0.34 * k), -sin(0.34 * k), cos(0.34 * k)) * in.wind;
        const float s = dot(q, to) / h, t = dot(q, float2(-to.y, to.x)) / h, long_ = in.rank == 0 ? 1.65 - 0.3 * abs(k) : 1.35;
        const float beat = s * 7.5 - v.time * 9 + in.seed + 1.9 * k, wave = (0.10 * sin(beat) + 0.04 * sin(beat * 2.3)) * min(s, 1.0);
        const float d = max(abs(t - wave) - 0.105 * (1 - 0.85 * s / long_), max(-s, s - long_)) * h;
        if (d < cloth) { cloth = d; fold = cos(beat); }
    }
    const float solid = min(cloth, pole);
    const float3 c = pole < cloth ? mix(in.ink.rgb, float3(1), 0.4) * 2.6 : in.ink.rgb * (fold > 0 ? 3.6 : 2.0);
    return float4(marked(v, c) * saturate(0.5 - solid), saturate(0.9 * v.line + 0.5 - solid));
}

// An order runs along a hair that bows a little to one side, and the hair is gone behind it.
constant uint ORDER_STEPS = 13;
vertex Stroke orderVertex(const device Order* orders [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint k [[vertex_id]], uint i [[instance_id]]) {
    const Order o = orders[i / ORDER_STEPS];
    const uint piece = i % ORDER_STEPS;
    const float2 way = o.to - o.from;
    const float far = length(way), lasts = 0.22 + far / 900, t = (v.time - o.born) / lasts;
    if (t < 0 || t > 1.5 || far < 2 || v.dawn < 0.75 || v.dusk > 0.4) return noStroke();
    const float bow = (rand3(uint3(uint(o.from.x * 16), uint(o.to.y * 16), 3)).x - 0.5) * 0.34;
    const float head = t * t * (3 - 2 * min(t, 1.0)), h = min(head, 1.0);
    #define ALONG(s) (mix(o.from, o.to, s) + float2(-way.y, way.x) * bow * 4 * (s) * (1 - (s)))
    if (piece == ORDER_STEPS - 1) {
        if (t < 1) return strokeAt(ALONG(max(h - 0.03 - 5 / far, 0.0)), ALONG(h), v.line * (o.rank == 0 ? 0.95 : 0.7), 0, marked(v, inkOf(o.side, inks) * 4), k, v);
        const float2 e = float2(1.6 * v.line * (1.5 - t) * 2 / pixelsPerUnit(v), 0);
        return strokeAt(o.to - e, o.to + e, v.line * 0.4, v.line * 0.4, marked(v, inkOf(o.side, inks) * 4), k, v);
    }
    const float a = max(h * float(piece) / (ORDER_STEPS - 1), t - 0.55), b = h * float(piece + 1) / (ORDER_STEPS - 1);
    if (a >= b) return noStroke();
    return strokeAt(ALONG(a), ALONG(b), v.line * (o.rank == 0 ? 0.5 : 0.32), v.line * (o.rank == 0 ? 0.5 : 0.32), marked(v, inkOf(o.side, inks) * (o.rank == 0 ? 0.9 : 0.55)), k, v);
    #undef ALONG
}

// The news that an officer has fallen: his standard bursts, and a ring runs out through the ranks in his colour, tearing as it goes.
struct Knell { float4 at [[position]]; float2 from; float4 ink [[flat]]; float x [[flat]]; float ring [[flat]]; float seed [[flat]]; };
vertex Knell knellVertex(constant Tale& tale [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Tale::Fall f = tale.falls[i];
    const float x = (v.time - f.born) / MOURNED;
    if (f.born <= 0 || x < 0 || x >= lingers(v)) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0 };
    const float ring = newsOf(f, v.time);
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * (max(ring, 30.0) + 4 * v.line / pixelsPerUnit(v));
    return { float4(onScreen(f.at + o, v), 0, 1), o, float4(inkOf(f.side, inks), 1), x, ring, f.at.x };
}
fragment float4 knellFragment(Knell in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v), far = length(in.from), a = atan2(in.from.y, in.from.x) / 6.2831853;
    const float ray = abs(fract(a * 12 + in.seed) - 0.5) * 2 * far * 0.26, out_ = 46 * (1 - exp(-in.x * 14)), in_ = 46 * smoothstep(0.02, 0.3, in.x);
    const float shard = far > in_ && far < out_ && in.x < 0.33 ? saturate((1.6 * (1 - in.x * 3) - ray) * px + 0.5) : 0;
    const float torn = step(0.7 * in.x + 0.3, lattice(in.from / max(far, 1e-3) * 14 + in.seed, 7)), one = saturate(v.line * 0.9 * (1 - in.x) + 0.5 - abs(far - in.ring) * px) * torn;
    const float on = max(shard, one);
    return float4(marked(v, in.ink.rgb * mix(4.0, 0.6, in.x)) * on, on);
}
