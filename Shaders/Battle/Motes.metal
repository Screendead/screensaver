// The small things that fly: sparks, earth, smoke, flames, embers. Each is thrown once and never touched again; where it is and what it
// looks like follow from its age alone.

struct Mote { float2 at, speed; uint born, side; float size; ushort life, kind; };     // life in ticks; size in points of `line`; 32 bytes
constant uint MOTES = 65536;
constant ushort SPARK = 0, DIRT = 1, SMOKE = 2, FLAME = 3, EMBER = 4, INK = 5, POP = 6;
constant float DRAG[7] = { 4.5, 6.0, 0.35, 1.5, 9.0, 6.0, 1.0 };

static inline void throwMote(device Mote* motes, device atomic_uint* head, Mote m) { motes[atomic_fetch_add_explicit(head, 1, memory_order_relaxed) % MOTES] = m; }
static inline float2 turned(float a) { return float2(cos(a), sin(a)); }

// Where a shot is, `t` of its way: a shell climbs up the picture and falls back to it, and a rocket wanders, but both land where they should.
static inline float2 aloft(Shot s, float t) {
    const float2 way = s.to - s.from;
    const float far = length(way), up = 4 * t * (1 - t);
    float2 at = mix(s.from, s.to, t);
    if (s.burst == 0) return at;
    at.y -= min(far * 0.11, 42.0) * up;
    if (s.burst >> 10 == 3) {
        const float3 u = rand3(uint3(s.born, uint(s.to.x * 64), uint(s.to.y * 64)));
        at += float2(-way.y, way.x) * up * (0.10 * (u.x - 0.5) + 0.022 * sin(t * (14 + 14 * u.y) + 6 * u.z));
    }
    return at;
}
// Mines and magazines go up where they lie: nothing is seen to fly there.
static inline bool flies(Shot s) { return s.burst == 0 || distance(s.from, s.to) > 4; }

// What a burst throws out. No two alike: each has a few jets of its own, and its own share of fire and earth.
kernel void shatter(const device Burst* bursts [[buffer(0)]], device Mote* motes [[buffer(1)]], device atomic_uint* head [[buffer(2)]], constant Rules& r [[buffer(3)]],
                    constant float2& wind [[buffer(4)]], uint2 id [[thread_position_in_grid]]) {
    const Burst b = bursts[(r.n % BURST_TICKS) * r.bursts + id.x];
    const uint k = id.y, kind = min(b.kind, 3u);
    if (b.size <= 0) return;
    // Sparks, earth, smoke, embers, sparks in the colour of whoever fired, pops.
    const uint counts[4][6] = { { 34, 16, 5, 7, 8, 0 }, { 170, 300, 60, 90, 0, 0 }, { 300, 60, 50, 60, 30, 12 }, { 10, 4, 2, 2, 14, 0 } };
    const float3 own = rand3(uint3(b.seed, b.born, 1));
    const float rich = 0.55 + 0.9 * own.x;
    uint left = k, what = 0;
    for (; what < 6; what++) {
        const uint n = uint(counts[kind][what] * (what == 0 ? rich : what == 1 ? 1.9 - rich : 1.0));
        if (left < n) break;
        left -= n;
    }
    if (what == 6) return;
    const float3 u = rand3(uint3(b.seed, k, b.born)), w = rand3(uint3(b.seed, k, b.born + 7));
    const uint jets = 3 + uint(own.y * (kind == 1 ? 9 : 4));
    const uint jet = k % jets;
    const float3 aim = rand3(uint3(b.seed, jet, b.born + 9));
    const bool stray = w.y < (what == 1 ? 0.35 : 0.45);
    const float2 dir = turned(stray ? 6.2831853 * u.x : 6.2831853 * ((jet + aim.x * 0.8) / jets + own.z) + 0.22 * (u.x - 0.5));
    const float strong = stray ? 0.7 : 0.6 + 0.8 * aim.y;
    Mote m = { b.at, 0, r.n, b.side, 1, 30, 0 };
    if (what == 0) {
        const float far = b.size * strong * (0.35 + 3.0 * u.y * u.y);
        m.speed = dir * far * DRAG[SPARK];
        m.life = ushort((8 + 30 * w.x * w.x) * (kind == 0 || kind == 3 ? 1.0 : 1.9));
        m.size = 0.28 + 0.34 * w.z;
        m.kind = SPARK;
        if (kind == 2) m.born += uint(18 * u.z * u.z);
    } else if (what == 1) {
        const float far = b.size * strong * (0.5 + 1.7 * u.y);
        m.at += dir * b.size * 0.25 * u.z;
        m.speed = dir * far * DRAG[DIRT];
        m.life = ushort(24 + 80 * w.x * w.x);
        m.size = (kind == 1 ? 0.45 : 0.34) + 0.5 * w.z * w.z;
        m.kind = DIRT;
    } else if (what == 2) {
        m.at += dir * b.size * (0.2 + 0.8 * sqrt(u.y));
        m.speed = wind * (0.5 + 0.8 * w.y) + dir * b.size * 0.1;
        m.born += uint(4 + 22 * u.z);
        m.life = ushort(50 + 80 * w.x);
        m.size = 0.4 + 0.3 * w.z;
        m.kind = SMOKE;
    } else if (what == 3) {
        m.at += dir * b.size * 0.75 * sqrt(u.y);
        m.born += 6;
        m.life = ushort(60 + 170 * w.x * w.x);
        m.size = 0.28 + 0.2 * w.z;
        m.kind = EMBER;
    } else if (what == 4) {
        m.speed = dir * b.size * strong * (1.2 + 2.2 * u.y) * DRAG[INK];
        m.life = ushort(8 + 16 * w.x);
        m.size = 0.34;
        m.kind = INK;
    } else {
        m.at += dir * b.size * (0.4 + 1.5 * u.y);
        m.born += 5 + uint(40 * u.z);
        m.life = ushort(4 + 4 * w.x);
        m.size = b.size * (0.16 + 0.24 * w.z);
        m.kind = POP;
    }
    throwMote(motes, head, m);
}
// A rocket burns as it flies.
kernel void trail(const device Shot* shots [[buffer(0)]], device Mote* motes [[buffer(1)]], device atomic_uint* head [[buffer(2)]], constant Rules& r [[buffer(3)]],
                  uint i [[thread_position_in_grid]]) {
    const Shot s = shots[i];
    if (s.burst >> 10 != 3 || s.lands <= r.n || s.born >= r.n || !flies(s)) return;
    const float3 u = rand3(uint3(i, r.n, 5));
    const float t = float(r.n - s.born) / float(s.lands - s.born), d = 1.0 / float(s.lands - s.born);
    const float2 at = aloft(s, t), on = (at - aloft(s, max(t - d, 0.0))) * 30;
    throwMote(motes, head, { at, on * 0.25 + 26 * (u.xy - 0.5), r.n, s.side & 3, 0.3f + 0.25f * u.z, ushort(5 + 14 * u.z), SPARK });
}
// A man's end, in his own colour; an illusion's is a pop. What `move` leaves of the dead is there for one tick only, so it is told once.
kernel void mourn(device Soldier* men [[buffer(0)]], constant Post* posts [[buffer(1)]], device Mote* motes [[buffer(2)]], device atomic_uint* head [[buffer(3)]],
                  constant Rules& r [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    if (men[i].mood & LIVING || men[i].health > 0) return;
    men[i].health = 1;
    const bool phantom = posts[men[i].unit].flags & PHANTOM;
    for (uint k = 0; k < (phantom ? 5 : 2); k++) {
        const float3 u = rand3(uint3(i, k, r.n));
        throwMote(motes, head, { men[i].at, turned(6.2831853 * (phantom ? (k + 0.3 * u.x) / 5 : u.x)) * (phantom ? 34 : 14 + 30 * u.y), r.n, posts[men[i].unit].side, 0.3, ushort(phantom ? 6 : 6 + 8 * u.z), INK });
    }
}

// A straight stroke from a to b with square ends, `wide` pixels across at b and `tip` at a.
struct Stroke { float4 at [[position]]; float across; float half_; float4 ink [[flat]]; };
static inline Stroke strokeAt(float2 a, float2 b, float wide, float tip, float3 ink, uint corner, constant Look& v) {
    const float2 px = v.out / v.span;
    float2 along = (b - a) * px;
    const float far = length(along);
    along = far > 0.01 ? along / far : float2(1, 0);
    // What is thinner than the pixels is fainter instead.
    const float drawn = max(wide, 1.0), half_ = 0.5 * (corner & 2 ? drawn : max(tip, 0.0)), reach = drawn * 0.5 + 1, side = corner & 1 ? 1 : -1;
    const float2 p = (corner & 2 ? b + along * 0.5 / px : a - along * 0.5 / px) + float2(-along.y, along.x) * side * reach / px;
    return { float4(onScreen(p, v), 0, 1), side * reach, half_, float4(ink, wide / drawn) };
}
static inline Stroke noStroke() { return { float4(0, 0, -9, 1), 0, 0, 0 }; }
fragment float4 strokeFragment(Stroke in [[stage_in]]) {
    const float a = in.ink.a * saturate(in.half_ + 0.5 - abs(in.across));
    return float4(in.ink.rgb * a, a);
}

static inline float3 inkOf(uint side, constant float4* inks) { return inks[side].rgb; }
// White heat to nothing, as it cools: x 0 to 1.
static inline float3 ember(float x) {
    const float3 a = mix(float3(4.0, 3.2, 1.7), float3(4.0, 1.3, 0.12), smoothstep(0.0, 0.3, x));
    return mix(a, mix(float3(1.3, 0.12, 0.02), float3(0.10, 0.0, 0.02), smoothstep(0.55, 1.0, x)), smoothstep(0.2, 0.6, x));
}

vertex Stroke moteVertex(const device Mote* motes [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Mote m = motes[i];
    const float age = (float(v.n) - 1 + v.part - float(m.born)) / 30, life = m.life / 30.0, x = age / life;
    if (m.life == 0 || age < 0 || x >= 1) return noStroke();
    const float3 u = rand3(uint3(i, m.born, 17));
    if (v.dusk > 0 && u.z < v.dusk * 1.6) return noStroke();
    const float drag = DRAG[m.kind], gone = exp(-drag * age), dot_ = m.size * v.line;
    const float2 at = m.at + m.speed * (1 - gone) / drag, now = m.speed * gone;
    // A dot is as long as it is wide; what is fast is drawn as far as it goes in a sixtieth.
    const float2 near = float2(1, 0) * max(dot_ * 0.9, 0.2) / pixelsPerUnit(v);
    const float2 streak = length(now) / 60 * pixelsPerUnit(v) > dot_ * 1.5 ? now / 60 : near;
    switch (m.kind) {
        case SPARK: return strokeAt(at - streak * 1.4, at, dot_ * 2 * mix(1.0, 0.6, x), dot_ * 0.4, ember(x), corner, v);
        case INK: return strokeAt(at - streak, at, dot_ * 2, dot_, inkOf(m.side, inks) * mix(3.6, 0.5, x), corner, v);
        case DIRT: return strokeAt(at - streak, at, dot_ * 2 * min(1.0, 3 * (1 - x)), dot_ * 2 * min(1.0, 3 * (1 - x)), mix(float3(0.55, 0.20, 0.07), float3(0.13, 0.07, 0.06), saturate(age * 2)), corner, v);
        case SMOKE: { const float s = dot_ * min(1.0, 6 * x) * min(1.0, 2.5 * (1 - x)); return strokeAt(at - near, at, s * 2, s * 2, mix(float3(0.10, 0.075, 0.13), float3(0.045, 0.045, 0.075), x), corner, v); }
        case FLAME: {
            // A tongue that leans with the wind, broad at its foot.
            const float tall = m.size * (0.35 + 1.1 * x) * (1 - x * x);
            const float2 lean = normalize(m.speed + float2(14 * (u.x - 0.5), -15)) * tall;
            return strokeAt(at + lean, at + lean * 0.25 * x, max(m.size * 0.27 * (1 - x) * pixelsPerUnit(v), 1.2), 0,
                            u.y + x < 0.5 ? float3(4.0, 2.5, 0.45) : u.y + x < 1.05 ? float3(3.8, 0.95, 0.03) : float3(1.7, 0.10, 0.03), corner, v);
        }
        case EMBER: {
            const float glow = 0.55 + 0.45 * sin(v.time * (5 + 9 * u.x) + 40 * u.y);
            return strokeAt(at - near, at, dot_ * 2, dot_ * 2, mix(float3(2.6, 0.75, 0.06), float3(0.35, 0.02, 0.02), saturate(x * 1.3)) * glow, corner, v);
        }
        default: { const float s = m.size * pixelsPerUnit(v) * (1 - x * x); return strokeAt(at - float2(s, 0) / pixelsPerUnit(v), at + float2(s, 0) / pixelsPerUnit(v), s * 1.4, 0, x < 0.4 ? float3(4.0, 3.0, 1.2) : float3(4.0, 1.1, 0.08), corner, v); }
    }
}
