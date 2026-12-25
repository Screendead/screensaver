// The night before a battle, as it is laid on the picture (Sources/Strata/Battle/Eve.swift): the dark, the fires of the camps and the torches of those who march.

// Night.Hour. now: the battle's clock, in seconds, below nothing until the sun is up. over: 1 if this is laid over the men, 0 under them.
struct EveHour { float2 size; float now; float over; };
// Night.Fate, of each unit: when it left its fires, by the battle's clock; whether it carries torches; how much of its light it has.
struct EveFate { float left, torch, light; };

// How far the day has come at a place, 0 to 1: the light comes over the field from the upper left, as the sun does, in the last seconds of the night.
static inline float eveDay(float2 at, constant EveHour& h) {
    return smoothstep(0.0, 0.3, (h.now + 5) / 5 * 1.3 - dot(at / h.size - 0.5, SUNWARD) / (SUNWARD.x + SUNWARD.y) - 0.5);
}

// The dark, on the strategist's map: what is drawn of the ground is this many times as bright, and what no scout of either side has seen is darker still.
// It lifts a little as the sky greys. Through the other optics the ground has the light of the hour on it already.
fragment float4 eveDarkFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant EveHour& h [[buffer(1)]], texture2d<float> opens [[texture(0)]]) {
    if (v.optic != STRATEGIC) return 1;
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float day = eveDay(at, h);
    if (h.over > 0) return float4(float3(mix(0.5, 1.0, day)), 1);
    const float known = smoothstep(0.0, 3.0, h.now - opens.sample(ground, at / h.size).r), grey = smoothstep(-12.0, -4.0, h.now);
    return float4(float3(mix(mix(0.3, 1.0, known * (1 - grey)) , 1.0, max(day, grey))), 1);
}

// A fire: a warm spark, steady, that burns down to an ember once its men have fallen in, and that the day puts out.
vertex Speck eveFireVertex(const device Post* camps [[buffer(0)]], const device uint2* fires [[buffer(1)]], const device EveFate* fates [[buffer(2)]], constant Look& v [[buffer(3)]],
                           constant EveHour& h [[buffer(4)]], uint i [[vertex_id]]) {
    const uint u = fires[i].x, f = fires[i].y;
    const Post p = camps[u];
    const float3 own = rand3(uint3(u, f, 33));
    const float2 o = campFireOf(f, p), at = p.at + float2(-p.face.y, p.face.x) * o.x - p.face * o.y;
    // They are lit one after another as the night comes up.
    const float up = saturate((v.dawn - 0.2 - 0.6 * own.x) / 0.1), day = eveDay(at, h), gone = h.now - fates[u].left - 4 * own.y;
    if (up <= 0 || day >= 1 || v.dusk > 0.3) return speckAt(0, 0, 0);
    const float burns = gone < 0 ? 1 : exp(-gone / 6), breath = 0.84 + 0.16 * sin(v.time * (0.6 + 0.9 * own.z) + 40 * own.x);
    const float3 ink = mix(float3(0.42, 0.045, 0.0), float3(4.0, 1.65, 0.26) * breath, burns) * (v.optic == STRATEGIC ? fates[u].light : 1);
    return speckAt(onScreen(at, v), v.line * mix(0.5, 1.1, burns) * up * (1 - day) * (FED ? 0.45 + 1.0 * own.x : 1.0), seen(v, ink, FED ? ink * (0.25 + 0.6 * own.y) / exposureOf(v) : ink, mix(0.8, BRIGHTEST, burns)));
}

// A torch: one man in thirty carries one while his unit is out of its camp by night, unless it is to go unseen.
vertex Speck eveTorchVertex(const device Soldier* men [[buffer(0)]], constant Post* posts [[buffer(1)]], const device EveFate* fates [[buffer(2)]], constant Look& v [[buffer(3)]],
                            constant EveHour& h [[buffer(4)]], uint i [[vertex_id]]) {
    const Soldier a = men[i];
    if (!(a.mood & LIVING) || a.mood & BROKEN || selfOf(a.mood) > 8 || posts[a.unit].flags & CAMPED || fates[a.unit].torch <= 0 || v.dawn < 1) return speckAt(0, 0, 0);
    const float2 at = a.at - a.step * (1 - v.part);
    const float day = eveDay(at, h);
    if (day >= 1) return speckAt(0, 0, 0);
    const float3 ink = float3(3.6, 1.5, 0.24) * (0.8 + 0.2 * sin(v.time * 1.3 + selfOf(a.mood) + a.unit)) * (v.optic == STRATEGIC ? fates[a.unit].light : 1);
    return speckAt(onScreen(at, v), v.line * 0.62 * (1 - day), seen(v, ink, FED ? ink * 0.35 / exposureOf(v) : ink, 2.6));
}

// What is told of any fight, as it is drawn on the map (Teller.Stroke): thin flat strokes, in ink, marked on whatever the fight is seen through.
struct EveStroke { float2 a, b; float4 ink; };
vertex Stroke eveStrokeVertex(const device EveStroke* strokes [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const EveStroke s = strokes[i];
    const float lit = lingers(v);
    if (lit <= 0) return noStroke();
    return strokeAt(s.a, s.b, s.ink.a * v.line, s.ink.a * v.line, marked(v, s.ink.rgb * lit), corner, v);
}
