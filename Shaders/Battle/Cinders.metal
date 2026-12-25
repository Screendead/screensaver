// The small things that fly: sparks, earth, smoke, embers. Each is thrown once and never touched again; where it is and what it
// looks like follow from its age alone.

// 32 bytes. size in points of `line`; life in thirtieths of a second, and from bit 3 of kind how long after its tick it is thrown.
struct Cinder { float2 at, speed; uint born, side; float size; ushort life, kind; };
constant uint CINDERS = 65536;
constant ushort SPARK = 0, DIRT = 1, SMOKE = 2, EMBER = 3, INK = 4;
constant float DRAG[5] = { 4.5, 6.0, 0.35, 9.0, 6.0 };

static inline void fling(device Cinder* cinders, device atomic_uint* head, Cinder m) { cinders[atomic_fetch_add_explicit(head, 1, memory_order_relaxed) % CINDERS] = m; }
static inline float2 turned(float a) { return float2(cos(a), sin(a)); }

// Where a shot is, `t` of its way: a shell climbs up the picture and falls back to it, and a rocket wanders, but both land where they should.
static inline float2 aloft(Shot s, float t) {
    const float2 way = s.to - s.from;
    const float far = length(way), up = 4 * t * (1 - t);
    float2 at = mix(s.from, s.to, t);
    const uint what = s.side >> 26;
    if (what == 1 || what == 4) { at.y -= (what == 1 ? min(far * 0.12, 24.0) : min(far * 0.2, 90.0)) * up; return at; }
    if ((s.burst & 1023) == 0 || what == 6 || what == 9 || what == 10) return at;
    at.y -= min(far * 0.11, 42.0) * up;
    if (blastOf(s.burst) == 3) {
        const float3 u = rand3(uint3(s.born, uint(s.to.x * 64), uint(s.to.y * 64)));
        at += float2(-way.y, way.x) * up * (0.10 * (u.x - 0.5) + 0.022 * sin(t * (14 + 14 * u.y) + 6 * u.z));
    }
    return at;
}
// Mines and magazines go up where they lie: nothing is seen to fly there.
static inline bool flies(Shot s) { return (s.burst & 1023) == 0 || distance(s.from, s.to) > 4; }

// A shell shows for more than the ground it clears.
static inline Burst shown(Burst b) { if ((b.kind & 255) == 0) b.size *= 1.7; return b; }
// What a burst throws out. No two alike: each has a few jets of its own, and its own share of fire and earth.
static void scatter(Burst b, uint k, device Cinder* cinders, device atomic_uint* head, float2 wind, uint late) {
    const uint kind = min(b.kind & 255, 4u);
    if (b.size <= 0) return;
    // Sparks, earth, smoke, embers, sparks in the colour of whoever fired.
    const uint counts[5][5] = { { 34, 16, 5, 7, 8 }, { 170, 300, 60, 90, 0 }, { 300, 60, 50, 60, 30 }, { 10, 4, 2, 2, 14 }, { 0, 46, 14, 0, 0 } };
    const float3 own = rand3(uint3(b.seed, b.born, 1));
    const float rich = 0.55 + 0.9 * own.x;
    uint left = k, what = 0;
    for (; what < 5; what++) {
        const uint n = uint(counts[kind][what] * (what == 0 ? rich : what == 1 ? 1.9 - rich : 1.0));
        if (left < n) break;
        left -= n;
    }
    if (what == 5) return;
    const float3 u = rand3(uint3(b.seed, k, b.born)), w = rand3(uint3(b.seed, k, b.born + 7));
    const uint jets = 3 + uint(own.y * (kind == 1 ? 9 : 4));
    const uint jet = k % jets;
    const float3 aim = rand3(uint3(b.seed, jet, b.born + 9));
    const bool stray = w.y < (what == 1 ? 0.35 : 0.45);
    const float2 dir = turned(stray ? 6.2831853 * u.x : 6.2831853 * ((jet + aim.x * 0.8) / jets + own.z) + 0.22 * (u.x - 0.5));
    const float strong = stray ? 0.7 : 0.6 + 0.8 * aim.y;
    Cinder m = { b.at, 0, b.born, b.side, 1, 30, 0 };
    if (what == 0) {
        const float far = b.size * strong * (0.35 + 3.0 * u.y * u.y);
        m.speed = dir * far * DRAG[SPARK];
        m.life = ushort((8 + 30 * w.x * w.x) * (kind == 0 || kind == 3 ? 1.0 : 1.9));
        m.size = 0.28 + 0.34 * w.z;
        m.kind = SPARK;
        if (kind == 2) m.kind |= ushort(18 * u.z * u.z) << 3;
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
        m.life = ushort(50 + 80 * w.x);
        m.size = 0.4 + 0.3 * w.z;
        m.kind = SMOKE | ushort(4 + 22 * u.z) << 3;
    } else if (what == 3) {
        m.at += dir * b.size * 0.75 * sqrt(u.y);
        m.life = ushort(60 + 170 * w.x * w.x);
        m.size = 0.28 + 0.2 * w.z;
        m.kind = EMBER | 6 << 3;
    } else {
        m.speed = dir * b.size * strong * (1.2 + 2.2 * u.y) * DRAG[INK];
        m.life = ushort(8 + 16 * w.x);
        m.size = 0.34;
        m.kind = INK;
    }
    m.kind += ushort(late << 3);
    fling(cinders, head, m);
}
kernel void shatter(const device Burst* bursts [[buffer(0)]], device Cinder* cinders [[buffer(1)]], device atomic_uint* head [[buffer(2)]], constant Rules& r [[buffer(3)]],
                    constant float2& wind [[buffer(4)]], uint2 id [[thread_position_in_grid]]) {
    const Burst b = shown(bursts[(r.n % BURST_TICKS) * r.bursts + id.x]);
    scatter(b, id.y, cinders, head, wind, uint(momentOf(b.seed) * 30 / r.pace));
}
// A seat that falls: a burst for the eye alone.
kernel void ruin(device Cinder* cinders [[buffer(0)]], device atomic_uint* head [[buffer(1)]], constant Burst& b [[buffer(2)]], constant float2& wind [[buffer(3)]],
                 uint k [[thread_position_in_grid]]) { scatter(b, k, cinders, head, wind, 0); }
// A rocket burns as it flies.
kernel void trail(const device Shot* shots [[buffer(0)]], device Cinder* cinders [[buffer(1)]], device atomic_uint* head [[buffer(2)]], constant Rules& r [[buffer(3)]],
                  uint i [[thread_position_in_grid]]) {
    const Shot s = shots[i];
    if ((blastOf(s.burst) != 3 && s.side >> 26 != 9) || s.lands <= r.n || s.born >= r.n || !flies(s)) return;
    // Thirty sparks to a second of whoever looks on.
    const uint sparks = max(uint(30 / r.pace + 0.5), 1u);
    const float lasts = float(s.lands - s.born), d = 1 / (lasts * sparks);
    for (uint k = 0; k < sparks; k++) {
        const float3 u = rand3(uint3(i, r.n * 32 + k, 5));
        const float t = (float(r.n - s.born) - momentOf(s.side >> 5)) / lasts + k * d;
        if (t < 0 || t > 1) continue;
        const float2 at = aloft(s, t), on = (at - aloft(s, max(t - d, 0.0))) * 30;
        fling(cinders, head, { at, on * 0.25 + 26 * (u.xy - 0.5), r.n, s.side & 3, 0.3f + 0.25f * u.z, ushort(5 + 14 * u.z), ushort(SPARK | k << 3) });
    }
}
// A man's end, in his own colour; an illusion's is a pop. What `move` leaves of the dead is there for one tick only, so it is told once.
kernel void mourn(device Soldier* men [[buffer(0)]], constant Post* posts [[buffer(1)]], device Cinder* cinders [[buffer(2)]], device atomic_uint* head [[buffer(3)]],
                  constant Rules& r [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    if (men[i].mood & LIVING || men[i].health > 0) return;
    men[i].health = 1;
    const bool phantom = posts[men[i].unit].flags & PHANTOM;
    const uint late = uint(rand3(uint3(i, r.n, 6)).x * 30 / r.pace);
    for (uint k = 0; k < (phantom ? 5 : 2); k++) {
        const float3 u = rand3(uint3(i, k, r.n));
        fling(cinders, head, { men[i].at, turned(6.2831853 * (phantom ? (k + 0.3 * u.x) / 5 : u.x)) * (phantom ? 34 : 14 + 30 * u.y), r.n, posts[men[i].unit].side, 0.3, ushort(phantom ? 6 : 6 + 8 * u.z), ushort(INK | late << 3) });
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

// What part of its time a thing that is soon over has, before the dawn is out and once the dusk is well on.
static inline float lingers(constant Look& v) { return smoothstep(0.5, 1.0, v.dawn) * (1 - smoothstep(0.5, 0.95, v.dusk)); }
static inline float3 inkOf(uint side, constant float4* inks) { return inks[side].rgb; }
// White heat to nothing, as it cools: x 0 to 1.
static inline float3 ember(float x) {
    const float3 a = mix(float3(4.0, 3.2, 1.7), float3(4.0, 1.3, 0.12), smoothstep(0.0, 0.3, x));
    return mix(a, mix(float3(1.3, 0.12, 0.02), float3(0.10, 0.0, 0.02), smoothstep(0.55, 1.0, x)), smoothstep(0.2, 0.6, x));
}

vertex Stroke cinderVertex(const device Cinder* cinders [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Cinder m = cinders[i];
    const uint kind = m.kind & 7;
    const float age = since(m.born, v) - (m.kind >> 3) / 30.0, life = m.life / 30.0, x = age / life;
    // A camera sees the smoke that Reek.metal has in the air, and no man's colours fly from him.
    if (m.life == 0 || age < 0 || (v.optic != STRATEGIC && (kind == SMOKE || kind == INK))) return noStroke();
    const float3 u = rand3(uint3(i, m.born, 17));
    if (u.z < v.dusk * 1.6 || x >= lingers(v)) return noStroke();
    const float drag = DRAG[kind], gone = exp(-drag * age), dot_ = m.size * v.line;
    const float2 at = m.at + m.speed * (1 - gone) / drag, now = m.speed * gone;
    // A dot is as long as it is wide; what is fast is drawn as far as it goes in a sixtieth.
    const float2 near = float2(1, 0) * max(dot_ * 0.9, 0.2) / pixelsPerUnit(v);
    const float2 streak = length(now) / 60 * pixelsPerUnit(v) > dot_ * 1.5 ? now / 60 : near;
    switch (kind) {
        case SPARK: return strokeAt(at - streak * 1.4, at, dot_ * 2 * mix(1.0, 0.6, x), dot_ * 0.4, seen(v, ember(x), ember(x) * 0.6 / exposureOf(v), 1.8 * (1 - x)), corner, v);
        case INK: return strokeAt(at - streak, at, dot_ * 2, dot_, inkOf(m.side, inks) * mix(3.6, 0.5, x), corner, v);
        case DIRT: return strokeAt(at - streak, at, dot_ * 2 * min(1.0, 3 * (1 - x)), dot_ * 2 * min(1.0, 3 * (1 - x)), seen(v, mix(float3(0.62, 0.11, 0.05), float3(0.13, 0.045, 0.085), saturate(age * 2)), float3(0.075, 0.055, 0.038) * daylight(v, flatOf(v)), mix(1.0, 0.25, saturate(age * 0.9))), corner, v);
        case SMOKE: { const float s = dot_ * min(1.0, 6 * x) * min(1.0, 2.5 * (1 - x)); return strokeAt(at - near, at, s * 2, s * 2, mix(float3(0.10, 0.075, 0.13), float3(0.045, 0.045, 0.075), x), corner, v); }
        default: {
            const float glow = 0.55 + 0.45 * sin(v.time * (5 + 9 * u.x) + 40 * u.y);
            return strokeAt(at - near, at, dot_ * 2, dot_ * 2, seen(v, mix(float3(2.6, 0.75, 0.06), float3(0.35, 0.02, 0.02), saturate(x * 1.3)) * glow, float3(0.9, 0.28, 0.04) * glow * (1 - x) / exposureOf(v), 1.1 * glow * (1 - x)), corner, v);
        }
    }
}
