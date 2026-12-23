// What is on the ground: men, what they fire, what it does, and those it did it to.

static inline float3 inkOf(uint side, constant float4* inks) { return inks[side].rgb; }

vertex Speck graveVertex(const device Grave* graves [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint i [[vertex_id]]) {
    const Grave g = graves[i];
    const float age = (float(v.n) + v.part - float(g.born)) / 30;
    return speckAt(onScreen(g.at, v), 0.36 * v.line, inkOf(g.side, inks) * mix(0.16, 0.9, exp(-age * 1.5)));
}
struct Tree { float2 at; float size, shade; };
vertex Speck treeVertex(const device Tree* trees [[buffer(0)]], constant Look& v [[buffer(1)]], uint i [[vertex_id]]) {
    const Tree t = trees[i];
    return speckAt(onScreen(t.at, v), t.size * 0.42 * pixelsPerUnit(v), mix(float3(0.00, 0.045, 0.022), float3(0.01, 0.10, 0.03), t.shade));
}

vertex Speck soldierVertex(const device Soldier* men [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant Post* posts [[buffer(3)]],
                           constant bool& trails [[buffer(4)]], uint i [[vertex_id]]) {
    const Soldier a = men[i];
    const uint arm = armOf(a.mood);
    const bool broken = a.mood & BROKEN;
    if (!(a.mood & LIVING)) return speckAt(0, 0, 0);
    const uint flags = posts[a.unit].flags;
    const float size = arm == GUNS ? 1.5 : arm == HORSE ? 0.72 : 0.5;
    const float2 at = a.at - a.step * (1 - v.part);
    float3 c = inkOf(posts[a.unit].colours, inks);
    const float own = 0.8 + 0.4 * unit(pcg3(uint3(a.unit, a.rank, 3)).x);
    if (broken) c = mix(c, float3(dot(c, float3(0.3))), 0.55) * 0.55;
    else c *= 1.35 * own * mix(0.55, 1.0, saturate(a.nerve * 2));
    if (flags & HIDDEN) c *= 0.3;
    if (flags & PHANTOM) c *= 0.35 + 0.4 * step(0.5, fract(v.time * 7 + own * 9));
    if (trails) {
        // Only what moves fast leaves a trail, or a marching block would fill in.
        const float fast = smoothstep(18, 40, length(a.step) * 30);
        return speckAt(onScreen(at, v), fast > 0 || broken ? size * 0.8 * v.line : 0, c * (broken ? 0.35 : 0.5 * fast));
    }
    if (hurtOf(a.mood)) c = mix(c, float3(BRIGHTEST), 0.5);
    if (flashOf(a.mood)) c = c / max(max(c.r, c.g), c.b) * BRIGHTEST;
    return speckAt(onScreen(at, v), size * v.line, c);
}

// A straight stroke from a to b with square ends, `wide` pixels across.
struct Stroke { float4 at [[position]]; float across; float half_ [[flat]]; float4 ink [[flat]]; };
static inline Stroke strokeAt(float2 a, float2 b, float wide, float3 ink, uint corner, constant Look& v) {
    const float2 px = v.out / v.span;
    float2 along = (b - a) * px;
    const float far = length(along);
    along = far > 0.01 ? along / far : float2(1, 0);
    const float reach = wide * 0.5 + 1;
    const float side = corner & 1 ? 1 : -1;
    const float2 p = (corner & 2 ? b + along * 0.5 / px : a - along * 0.5 / px) + float2(-along.y, along.x) * side * reach / px;
    return { float4(onScreen(p, v), 0, 1), side * reach, wide * 0.5, float4(ink, 1) };
}
fragment float4 strokeFragment(Stroke in [[stage_in]]) {
    const float a = in.ink.a * saturate(in.half_ + 0.5 - abs(in.across));
    return float4(in.ink.rgb * a, a);
}

vertex Stroke shotVertex(const device Shot* shots [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant float& tail [[buffer(3)]],
                         uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Shot s = shots[i];
    const float now = float(v.n) + v.part - 1, t = (now - float(s.born)) / float(s.lands - s.born);
    if (s.lands <= s.born || t <= 0 || t > 1) return { float4(0, 0, -9, 1), 0, 0, 0 };
    const float back = max(t - tail / float(s.lands - s.born), 0.0);
    const float3 c = inkOf(s.side & 3, inks);
    if (s.burst > 0) {
        const float up = 4 * t * (1 - t);
        return strokeAt(mix(s.from, s.to, back), mix(s.from, s.to, t), v.line * (0.8 + 0.7 * up), mix(c, float3(1, 0.7, 0.35), 0.5) * (tail > 1 ? 0.5 : 2.6), corner, v);
    }
    return strokeAt(mix(s.from, s.to, back), mix(s.from, s.to, t), v.line * 0.5, mix(c, float3(1), 0.25) * (tail > 1 ? 0.35 : 2.4), corner, v);
}

// White heat to nothing, as it cools: x 0 to 1.
static inline float3 ember(float x) {
    const float3 a = mix(float3(4.0, 3.2, 1.7), float3(4.0, 1.3, 0.12), smoothstep(0.0, 0.3, x));
    return mix(a, mix(float3(1.3, 0.12, 0.02), float3(0.06, 0.0, 0.02), smoothstep(0.55, 1.0, x)), smoothstep(0.2, 0.6, x));
}
struct Blast { float4 at [[position]]; float2 from; float ring [[flat]]; float wide [[flat]]; float disc [[flat]]; float4 ink [[flat]]; float4 core [[flat]]; };
vertex Blast blastVertex(const device Burst* bursts [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Burst b = bursts[i];
    const float age = (float(v.n) + v.part - float(b.born)) / 30, px = pixelsPerUnit(v);
    if (b.size <= 0 || age < 0 || age > 0.6) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0 };
    const float ring = b.size * (0.5 + 2.4 * (1 - exp(-age * 5.5))) * px, reach = ring + 3 * v.line;
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * reach;
    return { float4(onScreen(b.at + o / px, v), 0, 1), o, ring, v.line * mix(1.1, 0.3, age / 0.6), age < 0.09 ? b.size * 0.75 * px * smoothstep(-0.04, 0.05, age) : 0,
             float4(ember(0.15 + age * 1.2), pow(1 - age / 0.6, 1.5)), float4(float3(4.0, 3.4, 2.2), 1) };
}
fragment float4 blastFragment(Blast in [[stage_in]]) {
    const float far = length(in.from);
    const float core = saturate(in.disc + 0.5 - far), ring = in.ink.a * saturate(in.wide + 0.5 - abs(far - in.ring));
    const float a = max(core, ring);
    return float4(core > ring ? in.core.rgb * core : in.ink.rgb * ring, a);
}
constant uint SPLINTERS = 48;
vertex Speck splinterVertex(const device Burst* bursts [[buffer(0)]], constant Look& v [[buffer(1)]], uint k [[vertex_id]], uint i [[instance_id]]) {
    const Burst b = bursts[i];
    const float age = (float(v.n) + v.part - float(b.born)) / 30;
    const float3 u = rand3(uint3(b.seed, k, b.born)), w = rand3(uint3(b.seed, k, b.born + 7));
    const float life = 0.35 + 1.0 * u.x * u.x;
    if (b.size <= 0 || age < 0 || age > life) return speckAt(0, 0, 0);
    const float a = 6.2831853 * u.y, far = b.size * (0.25 + 2.3 * u.z * u.z) * (1 - exp(-age * 5));
    return speckAt(onScreen(b.at + far * float2(cos(a), sin(a)), v), v.line * mix(0.62, 0.3, age / life) * (0.7 + 0.7 * w.x), ember(age / life));
}

// The trails, cooling where they lie.
kernel void cool(texture2d<float> old [[texture(0)]], texture2d<float, access::write> trail [[texture(1)]], constant float4& c [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    trail.write(float4(max(old.read(id).rgb * c.rgb - c.a, 0.0), 1), id);
}
fragment float4 trailFragment(Whole in [[stage_in]], texture2d<float> trail [[texture(0)]]) {
    const float3 c = trail.read(uint2(in.at.xy)).rgb;
    return float4(c, saturate(3 * max(c.r, max(c.g, c.b))));
}
kernel void present(texture2d<float> picture [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant Look& v [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const float3 c = shown(picture.read(id).rgb * v.fade, v.headroom);
    out.write(float4(v.encoded ? linearToSRGB(saturate(c)) : c, 1), id);
}
