// What two fleets leave on the sea and in the air over it: wakes, splashes, smoke, shot, and the marks of a chart.

struct FleetWash { float2 at; float born, force; };
// FleetChart.Stern. force below 0: it leaves nothing.
struct FleetStern { float2 at, head; float born, force, wide, long_; uint mark, side; float seen, gone; };
constant uint FLEET_MARKS = 56;

struct FleetWake { float4 at [[position]]; float2 field; float across; float age; float along; float force; float wide [[flat]]; float long_ [[flat]]; float3 ink [[flat]]; uint craft [[flat]]; };
static inline FleetWake noWake() { return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0, 0, 0, 0 }; }
// How wide the white water is, `age` seconds behind the stern.
static inline float fleetBoil(float wide, float age) { return wide * (0.42 + 0.30 * sqrt(max(age, 0.0))); }
vertex FleetWake fleetWakeVertex(const device FleetWash* washes [[buffer(0)]], const device FleetStern* sterns [[buffer(1)]], constant Look& v [[buffer(2)]], constant float4* inks [[buffer(3)]], constant FleetWater& w [[buffer(4)]],
                                 uint corner [[vertex_id]], uint i [[instance_id]]) {
    const uint ship = i / FLEET_MARKS, k = i % FLEET_MARKS;
    const FleetStern s = sterns[ship];
    const device FleetWash* ring = washes + ship * FLEET_MARKS;
    #define MARK(j) ring[(s.mark + FLEET_MARKS * 2 - (j)) % FLEET_MARKS]
    // Joint 0 is the stern as it is now, joint j the j-th mark before it.
    const uint j = k + (corner >> 1);
    if (j >= FLEET_MARKS - 1 || MARK(k).born < 0 || (k + 1 < FLEET_MARKS && MARK(j).born < -1)) return noWake();
    const FleetWash here = j == 0 ? FleetWash{ s.at, s.born, max(s.force, 0.0) } : MARK(j - 1), next = MARK(j);
    if (next.born < 0 || here.born < 0) return noWake();
    const float2 before = j < 2 ? s.at + s.head * 2 : MARK(j - 2).at;
    if (distance(here.at, next.at) > s.long_ * 4) return noWake();
    float2 way = before - next.at;
    way = length(way) > 0.01 ? normalize(way) : s.head;
    // How far behind the stern: by the way she has made since the last mark, or all of it would step out whenever she leaves another.
    const float behind = j == 0 ? 0 : min(distance(s.at, MARK(0).at), s.long_ * 0.3) + (j - 1) * s.long_ * 0.3;
    const float age = max(w.clock - here.born, 0.0), spread = max(fleetBoil(s.wide, age), s.wide * 0.5 + min(behind, s.long_ * 2.4) * 0.36), reach = spread + 2.5 * v.line / pixelsPerUnit(v), t = corner & 1 ? 1 : -1;
    const float2 at = here.at + float2(-way.y, way.x) * t * reach;
    return { float4(onScreen(at, v), 0, 1), at, t * reach, age, behind, here.force, s.wide, s.long_, inkOf(s.side, inks) * mix(0.4, 1.0, s.seen), 0 };
    #undef MARK
}
fragment float4 fleetWakeFragment(FleetWake in [[stage_in]], constant Look& v [[buffer(0)]], constant FleetWater& w [[buffer(1)]]) {
    const float px = pixelsPerUnit(v), y = abs(in.across), core = fleetBoil(in.wide, in.age), arm = in.wide * 0.5 + in.along * 0.36, near = in.along / (in.long_ * 2.4);
    if (v.optic == STRATEGIC) {
        // Two hairs that part and fade, and the bow wave's arms beside the ship.
        const float fade = exp(-in.age * 0.13) * in.force;
        const float a = max(inked((y - core * 0.8) * px, 0.17 * v.line) * 0.55 * fade, inked((y - arm) * px, 0.15 * v.line) * 0.5 * in.force * saturate(1 - near));
        return float4(in.ink * 0.9 * a, a);
    }
    if (v.optic == THERMAL) {
        const float a = saturate((core * 1.15 - y) / (core * 0.7)) * exp(-in.age * 0.07) * in.force;
        const float arms = smoothstep(0.20, 0.0, abs(y - arm) / max(in.wide, 1.0)) * saturate(1 - near) * 0.35 * in.force;
        return float4(heatOf(0.20), 1) * max(a * 0.7, arms);
    }
    // White at first, then lace that is eaten away, then only a smooth pale road where the swell is broken.
    const float force = in.force, lace = fleetNoise(in.field / max(in.wide * 0.16, 0.55), 401, 3), broad = fleetNoise(in.field / max(in.wide * 0.6, 2.0), 411, 2);
    const float body = saturate((core * (0.8 + 0.5 * broad) - y) / (core * 0.45)), fresh = exp(-in.age * 0.55) * (FED && w.era < 4 ? 0.3 : 1.0), old = exp(-in.age * (FED ? 0.24 : 0.11));
    const float white = saturate(body * force * (1.25 * fresh + 0.75 * old) - (lace * 1.7 - 0.35) * (1 - 0.65 * fresh)) * (0.35 + 0.65 * old);
    const float rim = smoothstep(0.35, 0.0, abs(y - core * 0.92) / core) * old * force * smoothstep(0.38, 0.6, lace) * 0.5;
    // Feathers off the bow, and the crossing crests between them.
    const float crest = smoothstep(0.30, 0.0, abs(y - arm) / (in.wide * (0.35 + 0.8 * near))) * saturate(1 - near) * smoothstep(0.32, 0.55, lace) * force;
    const float foam = saturate(max(max(white, rim), crest * 0.6)), road = body * old * force * 0.30 * saturate(in.age);
    const float3 light = daylight(v, flatOf(v));
    const float a = foam * 0.92 + (1 - foam) * road;
    return float4(float3(0.88, 0.92, 0.94) * light * foam * 0.92 + float3(0.035, 0.105, 0.125) * light * (1 - foam) * road, a);
}

// FleetChart.Dart.
struct FleetDart { float2 from, to; float born, lands; uint side, kind; };
constant uint DART_ARROWS = 0, DART_BALL = 1, DART_SHELL = 2, DART_QUICK = 3, DART_TRACER = 5;
vertex Stroke fleetDartVertex(const device FleetDart* darts [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant FleetWater& w [[buffer(3)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const FleetDart d = darts[i];
    const float lasts = max(d.lands - d.born, 0.01), t = (w.clock - d.born) / lasts, up = 4 * t * (1 - t), far = distance(d.from, d.to);
    if (t < 0 || t > 1) return noStroke();
    const float3 own = inkOf(d.side, inks);
    float tail, wide;
    float3 ink = own * 3, skin = float3(0.05);
    float warmth = 0.5;
    switch (d.kind) {
        case DART_ARROWS: tail = 5.5 / far; wide = 0.42; ink = own * 1.7; skin = float3(0.10, 0.08, 0.06); warmth = 0.12; break;
        case DART_BALL: tail = 6.0 / far; wide = 0.8; ink = own * 3.6; skin = float3(0.02); warmth = 1.0; break;
        case DART_SHELL: tail = 11 / far; wide = 0.9 + 0.7 * up; ink = own * 3.8; skin = float3(0.03); warmth = 1.1; break;
        case DART_TRACER: tail = 9 / far; wide = 0.6; ink = mix(own, float3(1, 0.7, 0.25), 0.5) * 3.6; skin = float3(2.4, 1.4, 0.5) / exposureOf(v); warmth = 1.8; break;
        default: tail = 7 / far; wide = 0.62; ink = own * 3.4; skin = float3(0.03); warmth = 1.0;
    }
    return strokeAt(mix(d.from, d.to, max(t - tail, 0.0)), mix(d.from, d.to, t), v.line * wide, v.line * wide * 0.3, seen(v, min(ink, BRIGHTEST), skin, warmth), corner, v);
}
// A torpedo's bubbles, brightest behind it: ten pieces of the straight line it has run.
vertex Stroke fleetTrackVertex(const device FleetDart* tracks [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant FleetWater& w [[buffer(3)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const FleetDart d = tracks[i / 10];
    const float k = i % 10, far = distance(d.from, d.to), run = min(far, 150.0);
    if (far < 0.5) return noStroke();
    const float2 back = (d.from - d.to) / far * run, a = d.to + back * ((k + 1) / 10), b = d.to + back * (k / 10);
    const float x = 1 - k / 10;
    const float3 ink = inkOf(d.side, inks) * (k == 0 ? 3.6 : 1.5 * x * x), skin = float3(0.62, 0.70, 0.72) * daylight(v, flatOf(v));
    Stroke s = strokeAt(a, b, v.line * (k == 0 ? 0.9 : 0.5) + (v.optic == STRATEGIC ? 0.0 : (1 - x) * 1.6 * pixelsPerUnit(v)), v.line * 0.5 + (v.optic == STRATEGIC ? 0.0 : (1 - x + 0.1) * 1.6 * pixelsPerUnit(v)), seen(v, ink, skin, 0.24), corner, v);
    if (v.optic != STRATEGIC) s.ink.a *= x * (FED ? 0.32 : 0.75);
    return s;
}

// Armada.Puff.
struct FleetPuff { float2 at, drift; float born, life, size; uint kind; };
constant uint PUFF_POWDER = 0, PUFF_COAL = 1, PUFF_FIRE = 2, PUFF_STEAM = 3, PUFF_SCREEN = 4, PUFF_CORDITE = 5, PUFF_EXHAUST = 6;
// Thrown out, it stops in a second or so, and from then on the wind has it.
static inline float2 fleetDrift(FleetPuff p, float age, constant FleetWater& w) { return p.at + p.drift * (1 - exp(-1.5 * age)) / 1.5 + w.wind * 0.62 * (age - (1 - exp(-0.7 * age)) / 0.7); }
// The colour of each kind, and how much it hides.
constant float4 FLEET_SMOKE[7] = { float4(0.56, 0.555, 0.54, 0.80), float4(0.075, 0.068, 0.062, 0.36), float4(0.035, 0.032, 0.032, 0.85), float4(0.62, 0.63, 0.65, 0.75), float4(0.42, 0.43, 0.44, 0.72), float4(0.27, 0.22, 0.155, 0.72), float4(0.20, 0.19, 0.18, 0.35) };

// The same for the camera: how pale, how brown, and how much it hides.
constant float4 FLEET_AIR[7] = { float4(0.25, 0.08, 0, 0.55), float4(0.070, 0.25, 0, 0.36), float4(0.034, 0.10, 0, 0.80), float4(0.40, 0, 0, 0.30), float4(0.22, 0, 0, 0.50), float4(0.21, 0.80, 0, 0.62), float4(0.19, 0.20, 0, 0.35) };

constant float FLEET_REACH = 50;    // Armada.reach
struct FleetHaze { float4 at [[position]]; float2 p; float x [[flat]]; float age [[flat]]; float2 seed [[flat]]; uint kind [[flat]]; float2 way [[flat]]; float half_ [[flat]]; };
vertex FleetHaze fleetPuffVertex(const device FleetPuff* puffs [[buffer(0)]], constant Look& v [[buffer(1)]], constant FleetWater& w [[buffer(3)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const FleetPuff p = puffs[i];
    const float age = v.time - p.born, x = age / p.life;
    float r = p.size * (0.45 + 0.75 * sqrt(age + 0.02) * (p.kind == PUFF_STEAM ? 0.6 : 1.0));
    if (age < 0 || x >= 1) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0, 0 };
    const float3 u = rand3(uint3(as_type<uint>(p.at.x), as_type<uint>(p.at.y), 7));
    // Of a trail each puff goes back to the one before.
    const float back = p.kind == PUFF_STEAM ? length(p.drift) * FLEET_REACH : 0;
    const float2 way = back > 0 ? normalize(p.drift) : float2(1, 0), q = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * float2(1.15 + 0.5 * back / r, 1.15);
    float2 at = fleetDrift(p, age, w);
    // The hotter a fire the higher its smoke goes, up into more wind: seen from above it is drawn out into a plume.
    if (FED && p.kind == PUFF_FIRE) { r = p.size * (0.42 + 0.36 * sqrt(age + 0.02)); at += w.wind * 0.085 * p.size * (age - (1 - exp(-0.5 * age)) / 0.5); }
    return { float4(onScreen(at - way * back * 0.5 + (way * q.x + float2(-way.y, way.x) * q.y) * r, v), 0, 1), q, x, age, u.xy * 90, p.kind, way, 0.5 * back / r };
}
fragment float4 fleetPuffFragment(FleetHaze in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float2 off = float2(sign(in.p.x) * max(abs(in.p.x) - in.half_, 0.0), in.p.y);
    const float far = length(off);
    if (far > 1.12) return 0;
    const float n = 0.62 * lattice(in.p * 1.7 + in.seed, 421) + 0.38 * lattice(in.p * 4.1 + in.seed.yx + in.age * 0.12, 422);
    const float a = smoothstep(0.0, FED ? 0.95 : 0.55, 1.0 - far * far + (n - 0.55) * 1.25 - 0.9 * in.x * in.x) * (1 - smoothstep(0.55, 1.0, in.x));
    const float4 stuff = FLEET_SMOKE[min(in.kind, 6u)];
    if (v.optic == THERMAL) {
        // Warm as it comes out, and soon no warmer than the air: then it can hardly be seen.
        const float hot = exp(-in.age * (in.kind == PUFF_FIRE ? 0.35 : in.kind == PUFF_COAL || in.kind == PUFF_EXHAUST ? 0.5 : 1.6)) * (in.kind == PUFF_FIRE ? 1.1 : in.kind == PUFF_SCREEN ? 0.35 : 0.8);
        const float b = a * saturate(0.08 + hot) * 0.75;
        return float4(heatOf(0.12 + hot) * b, b);
    }
    const float light = 0.66 + 0.55 * dot(in.way * off.x + float2(-in.way.y, in.way.x) * off.y, -SUNWARD) + 0.75 * (n - 0.5);
    if (FED) {
        // For the camera a puff says only what is there: r how pale, g how brown, b the heat of a fire, a how much is hidden. fleetHazeFragment gives all of it one shape and one light.
        const float4 made = FLEET_AIR[min(in.kind, 6u)];
        if (in.kind == PUFF_STEAM) { const float b = a * made.a * (1 - in.x) * (1 - in.x); return float4(made.x * daylight(v, flatOf(v) * (0.8 + 0.4 * light)) * b, b); }
        const float hides = a * made.a * (in.kind == PUFF_COAL || in.kind == PUFF_EXHAUST ? 0.25 + 0.75 * smoothstep(0.3, 1.8, in.age) : in.kind == PUFF_FIRE ? 1 - 0.7 * in.x : 1.0);
        return float4(made.xy * hides, in.kind == PUFF_FIRE ? exp(-in.age * 1.9) * smoothstep(0.95, 0.15, far) : 0.0, hides);
    }
    // Funnel smoke thickens as it leaves the ship, which it would hide.
    const float b = a * stuff.a * (in.kind == PUFF_COAL || in.kind == PUFF_EXHAUST ? 0.25 + 0.75 * smoothstep(0.3, 1.8, in.age) : 1.0);
    // Fire lights its own smoke from below while it is young.
    const float3 c = stuff.rgb * daylight(v, flatOf(v) * light * 1.15) + (in.kind == PUFF_FIRE ? float3(1.9, 0.55, 0.08) * exp(-in.age * 2.0) / exposureOf(v) : float3(0));
    return float4(c * b, b);
}
// Smoke swells in lumps, each of them round: x how high it is at p, 0 to 1, yz how far p is from the middle of its lump.
static inline float3 fleetLumps(float2 p, uint seed) {
    const int2 i = int2(floor(p));
    float all = 0;
    float2 off = 0;
    for (int k = 0; k < 9; k++) {
        const int2 c = i + int2(k % 3 - 1, k / 3 - 1);
        const float2 o = p - float2(c) - 0.5 - 0.85 * (rand3(uint3(uint2(c + 32768), seed)).xy - 0.5);
        const float near = exp(-9 * dot(o, o));
        all += near;
        off += o * near;
    }
    return float3(saturate(1 + log(max(all, 1e-4)) / 5), off / max(all, 1e-4));
}
// Smoke as a camera has it: one cloud, however many puffs it is made of, whose billows go with the wind, lit from the sun's side; and where something burns, flames that lick out of it.
static inline float4 fleetSmoke(float2 uv, constant Look& v, constant FleetWater& w, texture2d<float> haze) {
    const float2 at = v.center + (uv - 0.5) * v.span, blown = at - w.wind * 0.62 * v.time;
    const float2 ahead = SUNWARD * 7 / v.span, side = float2(-SUNWARD.y, SUNWARD.x) * 7 / v.span;
    const float past = haze.sample(ground, uv + ahead).a, before = haze.sample(ground, uv - ahead).a;
    const float dark = haze.sample(ground, uv - shadowOf(v) * 5 / v.span).a * 0.42 * smoothstep(0.0, 0.2, v.sun);
    if (past + before + dark + haze.sample(ground, uv).a + haze.sample(ground, uv + side).a + haze.sample(ground, uv - side).a < 0.004) return 0;
    const float2 bent = float2(lattice(blown / 17, 454), lattice(blown / 17 + 31, 455)) - 0.5, frayed = float2(lattice(blown / 5.5 + 3 * bent.y, 456), lattice(blown / 5.5 + 3 * bent.x + 13, 457)) - 0.5;
    const float4 c = haze.sample(ground, uv + (8 * bent + 3.5 * frayed) / v.span);
    const float3 great = fleetLumps((blown + 9 * bent) / 11.5, 451), small = fleetLumps((blown + 5 * frayed) / 4.7 + 0.8 * great.yz + 0.03 * v.time, 452);
    const float swell = 0.62 * great.x + 0.38 * small.x, rise = -dot(0.60 * great.yz + 0.40 * small.yz, SUNWARD), pale = c.r / max(c.a, 1e-3), brown = c.g / max(c.a, 1e-3);
    // What burns boils up black and hard; powder and a screen lie on the water, a pale bank with hardly a crease.
    const float bank = smoothstep(0.08, 0.19, pale), hides = 1 - pow(1 - min(c.a, 0.985), mix(0.45 + 1.4 * swell, 0.60 + 0.65 * swell, bank));
    const float facing = flatOf(v) + mix(1.7, 0.32, bank) * rise + mix(0.45, 0.20, bank) * (past - before);
    const float3 skin = pale * mix(float3(1.0, 0.99, 0.97), float3(1.22, 1.0, 0.70), brown);
    float4 out = float4(skin * (skylight(v) * mix(0.5 + 0.7 * swell, 1.0, bank) + sunlight(v) * saturate(facing) * mix(0.6 + 0.55 * swell, 0.80 + 0.12 * swell, bank)) * hides, hides);
    if (c.b > 0.01) {
        const float lick = 0.5 * lattice(at / 2.9 + float2(0.6, -2.0) * v.time, 458) + 0.32 * lattice(at / 1.3 + float2(-1.7, -2.9) * v.time, 459) + 0.18 * lattice(at / 0.6 + float2(2.6, 3.7) * v.time, 460);
        const float hot = c.b * (0.05 + 1.75 * lick), flame = smoothstep(0.50, 0.62, hot);
        out.rgb += float3(0.45, 0.12, 0.015) * c.b * swell * hides / exposureOf(v);
        out = mix(out, float4(mix(float3(1.15, 0.26, 0.03), float3(2.1, 0.95, 0.22), smoothstep(0.6, 1.15, hot)) / exposureOf(v), 1), flame);
    }
    return float4(out.rgb, out.a + (1 - out.a) * dark);
}
// All smoke at once, with its shadow on the water.
fragment float4 fleetHazeFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant FleetWater& w [[buffer(1)]], texture2d<float> haze [[texture(0)]]) {
    const float2 uv = in.at.xy / v.out;
    if (FED) return fleetSmoke(uv, v, w, haze);
    const float4 c = haze.sample(ground, uv);
    if (v.optic == THERMAL) return c;
    const float shade = haze.sample(ground, uv - shadowOf(v) * 5 / v.span).a * 0.42 * smoothstep(0.0, 0.2, v.sun);
    return float4(c.rgb, c.a + (1 - c.a) * shade);
}
// On the chart smoke is a drift of grains.
vertex Stroke fleetGrainVertex(const device FleetPuff* puffs [[buffer(0)]], constant Look& v [[buffer(1)]], constant FleetWater& w [[buffer(3)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const FleetPuff p = puffs[i / 3];
    const float age = v.time - p.born, x = age / p.life;
    const float3 u = rand3(uint3(as_type<uint>(p.at.x), as_type<uint>(p.at.y), i % 3)), c[7] = { float3(0.20, 0.18, 0.25), float3(0.075, 0.062, 0.088), float3(0.11, 0.035, 0.022), float3(0.22, 0.26, 0.34), float3(0.13, 0.14, 0.18), float3(0.16, 0.10, 0.06), float3(0.055, 0.055, 0.07) };
    if (age < 0 || x >= 1 || (p.kind != PUFF_POWDER && p.kind != PUFF_FIRE && p.kind != PUFF_STEAM && i % 3 > 0)) return noStroke();
    const float r = p.size * (0.45 + 0.75 * sqrt(age + 0.02));
    const float2 at = fleetDrift(p, age, w) + turned(6.2831853 * u.x) * r * sqrt(u.y);
    const float s = v.line * (0.26 + 0.26 * u.z) * min(1.0, 8 * x) * min(1.0, 2.2 * (1 - x)), e = max(s, 0.3) / pixelsPerUnit(v);
    const float3 ink = c[min(p.kind, 6u)] * 0.85 + (p.kind == PUFF_FIRE ? float3(2.2, 0.7, 0.06) * exp(-age * 1.3) : p.kind == PUFF_POWDER ? float3(2.6, 1.7, 0.7) * exp(-age * 4.5) + float3(0.10, 0.09, 0.12) * exp(-age * 0.4) : float3(0));
    return strokeAt(at - float2(e, 0), at + float2(e, 0), s * 2, s * 2, ink, corner, v);
}

// Armada.Bang: one thing that happens at one place, and is over in a few seconds.
struct FleetBang { float2 at, way; float born, size; uint side, kind, gun, light; };
constant uint BANG_MUZZLE = 0, BANG_HIT = 2, BANG_SPLASH = 3, BANG_FLAK = 6, BANG_RAM = 7, BANG_BOIL = 8, BANG_MELEE = 9, BANG_PLUME = 10, BANG_ARROWS = 11, BANG_LAUNCH = 13;
static inline float fleetLasts(uint kind) {
    switch (kind) { case BANG_MUZZLE: return 0.32; case BANG_HIT: return 0.55; case BANG_SPLASH: return 3.6; case BANG_FLAK: return 1.6; case BANG_RAM: return 0.9; case BANG_BOIL: return 6; case BANG_MELEE: return 0.28; case BANG_PLUME: return 5; case BANG_ARROWS: return 0.25; case BANG_LAUNCH: return 0.7; default: return 9; }
}
struct FleetFlash { float4 at [[position]]; float2 p; float3 ink [[flat]]; float2 way [[flat]]; float size [[flat]]; float age [[flat]]; float x [[flat]]; float seed [[flat]]; uint kind [[flat]]; };
vertex FleetFlash fleetBangVertex(const device FleetBang* bangs [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const FleetBang b = bangs[i];
    const float age = v.time - b.born, x = age / fleetLasts(b.kind);
    if (age < 0 || x >= 1 || v.dusk > 0.6) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0, 0, 0 };
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * (b.size * 1.7 + 3 * v.line / pixelsPerUnit(v));
    const float2 way = length(b.way) > 0.1 ? normalize(b.way) : float2(0, 1);
    return { float4(onScreen(b.at + o, v), 0, 1), o, inkOf(b.side, inks), way, b.size, age, x, fract(b.at.x * 7.31 + b.at.y * 3.17 + b.born) * 97, b.kind };
}
fragment float4 fleetBangFragment(FleetFlash in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v), far = length(in.p), turn = atan2(in.p.y, in.p.x);
    const float2 q = float2(dot(in.p, in.way), dot(in.p, float2(-in.way.y, in.way.x)));
    const float3 light = daylight(v, flatOf(v)), fire = float3(4.0, 2.4, 0.7);
    const float ragged = lattice(in.p / max(far, 1e-3) * 3.2 + in.seed, 431), fine = lattice(in.p / max(far, 1e-3) * 8.5 + in.seed, 432);
    switch (in.kind) {
        case BANG_MUZZLE: {
            // A tongue of fire out of the barrel.
            const float reach = in.size * (0.7 + 0.5 * ragged) * (1 - in.x * 0.5), wide = in.size * 0.30 * (1 - q.x / reach) * smoothstep(-0.05, 0.25, q.x / reach);
            const float a = saturate((wide - abs(q.y)) * px + 0.5) * step(0.0, q.x) * step(q.x, reach) * (1 - in.x);
            return float4(seen(v, fire, float3(3.4, 2.3, 0.9) / exposureOf(v), 3.0) * a, a);
        }
        case BANG_HIT: case BANG_RAM: {
            if (FED) {
                // No camera sees splinters fly: a light with no shape for a moment where a shell went home, and what was thrown up, in bits that fall back.
                const float lit = in.kind == BANG_HIT ? saturate((in.size * 0.35 * (0.6 + 0.8 * ragged) - far) * px * 0.5 + 0.5) * step(in.age, 0.07) : 0;
                const float bits = step(0.74, lattice(in.p * 2.3 + in.seed, 433)) * smoothstep(1.0, 0.3, far / (in.size * (0.5 + 0.9 * in.x) * (0.6 + 0.6 * ragged))) * (1 - in.x) * 0.7;
                return float4(mix(float3(0.30, 0.25, 0.19) * light * bits, float3(3.0, 1.8, 0.7) / exposureOf(v), lit), max(bits, lit));
            }
            // Splinters, flung on along the way it came.
            const float n = in.kind == BANG_RAM ? 15 : 9, ray = abs(fract(turn / 6.2831853 * n + in.seed) - 0.5) * 2 * far * 3.1416 / n, out_ = in.size * 1.5 * (1 - exp(-in.age * 9)) * (0.4 + fine), in_ = in.size * 1.6 * smoothstep(0.1, 1.0, in.x);
            float a = saturate((0.45 * v.line / px * (1 - in.x) - ray) * px + 0.5) * step(in_, far) * step(far, out_);
            const float flash = saturate((in.size * 0.35 * (0.6 + 0.8 * ragged) - far) * px + 0.5) * step(in.age, 0.07);
            const float3 ink = flash > 0 ? fire : mix(in.ink * 3.4, float3(0.9, 0.35, 0.1), in.x), skin = flash > 0 && in.kind == BANG_HIT ? float3(3.0, 1.8, 0.7) / exposureOf(v) : mix(float3(0.42, 0.33, 0.22), float3(0.8), 0.25) * light;
            a = max(a, flash);
            return float4(seen(v, ink, skin, flash > 0 ? 2.4 : 0.5 * (1 - in.x)) * a, a);
        }
        case BANG_MELEE: case BANG_ARROWS: {
            // A sign for the map: steel on a deck and arrows in the air are not seen from so high.
            if (FED) return 0;
            const float a = saturate((in.size * 0.16 * (1 - in.x) - min(abs(in.p.x), abs(in.p.y)) * 1.6 - far * 0.25) * px + 0.5) * step(far, in.size);
            return float4(seen(v, in.ink * 3.8, float3(1.1, 1.0, 0.9) * light, 0.9) * a, a);
        }
        case BANG_LAUNCH: {
            const float a = saturate((in.size * (0.2 + 0.9 * sqrt(in.x)) * (0.55 + 0.6 * ragged) - far) * px + 0.5) * (1 - in.x);
            return float4(seen(v, mix(fire, float3(1.4, 0.3, 0.03), in.x), mix(float3(3.0, 2.0, 1.0) / exposureOf(v), float3(0.8) * light, smoothstep(0.0, 0.35, in.x)), 3.0 * (1 - in.x)) * a, a);
        }
        case BANG_FLAK: {
            const float r = in.size * (0.35 + 0.5 * sqrt(in.x)) * (0.6 + 0.6 * ragged), flash = step(in.age, 0.06), a = saturate((r - far) * px + 0.5) * (1 - smoothstep(0.35, 1.0, in.x)), ring = inked((far - r) * px, 0.22 * v.line) * (1 - in.x);
            if (v.optic == STRATEGIC) { const float b = max(ring, flash * saturate((in.size * 0.45 - far) * px + 0.5)); return float4(mix(in.ink * 1.1, fire, flash) * b, b); }
            return float4(seen(v, 0, mix(float3(0.07, 0.065, 0.06) * (0.6 + light), float3(3.0, 2.0, 1.0) / exposureOf(v), flash), flash * 2.5 + 0.35 * exp(-in.age * 3)) * a * 0.8, a * 0.8);
        }
        default: break;
    }
    // What falls into the water, or comes up out of it: a column that stands and drops, a ring, and foam that lies a while.
    const bool boil = in.kind == BANG_BOIL, plume = in.kind == BANG_PLUME;
    const float tall = plume ? 1.35 : 1.0, up = in.kind == BANG_SPLASH || plume ? sin(M_PI_F * saturate(in.age / (1.1 * tall))) : 0;
    const float ring = in.size * (boil ? 0.35 + 1.0 * in.x : 0.25 + 1.15 * (1 - exp(-in.age * 1.3)));
    if (v.optic == STRATEGIC) {
        const float one = inked((far - ring) * px, 0.22 * v.line) * pow(1 - in.x, 2.5);
        const float n = 7 + floor(in.seed / 20), spoke = abs(fract(turn / 6.2831853 * n + in.seed) - 0.5) * 2 * far * 3.1416 / n;
        const float jet = saturate((0.3 * v.line / px - spoke) * px + 0.5) * step(far, in.size * 0.62 * up * (0.6 + 0.6 * fine)) * step(in.size * 0.16 * up, far);
        const float a = max(one, jet);
        return float4((boil ? in.ink * 0.9 : mix(in.ink, float3(0.5, 0.8, 1.0), 0.45) * (jet > 0 ? 1.6 : 1.0)) * a, a);
    }
    const float lace = fleetNoise((in.p + in.seed) / max(in.size * 0.10, 0.5), 441, 3), patch = in.size * (boil ? 0.45 + 0.6 * in.x : 0.42 + 0.30 * in.x);
    const float foam = saturate(1.5 * (1 - far / (patch * (0.7 + 0.6 * (FED ? lattice(in.p / max(in.size * 0.3, 0.5) + in.seed, 434) : ragged)))) + 0.9 - lace * 1.6 - 1.5 * in.x) * (1 - in.x);
    // The column leans on nothing: seen from above it is a white flower, and its shadow says how tall it stands.
    const float2 shadow = in.p - shadowOf(v) * in.size * 0.30 * up;
    const float column = saturate((in.size * 0.42 * up * (FED ? 0.55 + 0.5 * lattice(in.p / max(in.size * 0.26, 0.5) + in.seed, 434) + 0.35 * lattice(in.p / max(in.size * 0.09, 0.3) + in.seed, 435) : 0.45 + 0.9 * fine) - far) * (FED ? min(px * 0.6, 5.0 / in.size) : px * 0.6) + 0.5) * step(0.05, up), dark = saturate((in.size * 0.32 * up - length(shadow - SUNWARD * clamp(dot(shadow, SUNWARD), -in.size * 0.4 * up, 0.0))) * px * 0.4 + 0.5) * 0.45 * step(0.05, up) * smoothstep(0.0, 0.2, v.sun);
    if (v.optic == THERMAL) { const float a = max(foam * 0.6, column); return float4(heatOf(plume ? 0.16 + 1.2 * exp(-in.age * 5) : 0.17) * a, a); }
    const float3 white = mix(float3(0.84, 0.89, 0.92), float3(FED ? 0.80 : 1.0), column) * light * (column > 0 ? 0.85 + 0.35 * dot(in.p, -SUNWARD) / max(in.size * 0.4, 0.1) : 1.0);
    const float a = max(foam * 0.9, column);
    return float4(white * a, a + (1 - a) * dark);
}

// A wreck, as charts mark it: a hull's length crossed by three short strokes.
struct FleetWreck { float2 at, head; float born; uint side; float long_; };
struct FleetSign { float4 at [[position]]; float2 q; float3 ink [[flat]]; float long_ [[flat]]; float x [[flat]]; };
vertex FleetSign fleetWreckVertex(const device FleetWreck* wrecks [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const FleetWreck r = wrecks[i];
    const float x = smoothstep(0.0, 1.5, v.time - r.born), half_ = clamp(r.long_ * 0.3, 4.0, 11.0);
    if (x <= 0 || v.optic != STRATEGIC) return { float4(0, 0, -9, 1), 0, 0, 0, 0 };
    const float2 q = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * (half_ + 2 * v.line / pixelsPerUnit(v));
    return { float4(onScreen(r.at + r.head * q.x + float2(-r.head.y, r.head.x) * q.y, v), 0, 1), q, inkOf(r.side, inks), half_, x };
}
fragment float4 fleetWreckFragment(FleetSign in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v), x = abs(in.q.x), y = abs(in.q.y), hair = 0.2 * v.line;
    float a = inked(y * px, hair) * step(x, in.long_);
    a = max(a, inked(x * px, hair) * step(y, in.long_ * 0.5));
    a = max(a, inked((x - in.long_ * 0.5) * px, hair) * step(y, in.long_ * 0.3)) * in.x;
    return float4(in.ink * 0.42 * a, a);
}

// What is done of a plan: its arrow (planFragment draws the empty shape) fills behind those who carry it out. filled: how much of the way they have gone, 0 to 1.
fragment float4 fleetFillFragment(Ribbon in [[stage_in]], constant Look& v [[buffer(0)]], constant Sweep& w [[buffer(1)]], constant float& filled [[buffer(2)]]) {
    const float px = pixelsPerUnit(v), s = in.on.x, y = abs(in.on.y), all = w.long_, front = filled * all, gone = w.ends > 0 ? (v.time - w.ends) / CRUMBLES : 0;
    if (gone >= 1) return 0;
    const float H = min(2.5 * w.wide, 0.55 * all), N = all - H, within = (s < N ? mix(w.wide, 0.40 * w.wide, pow(saturate(s / max(N, 1.0)), 0.75)) : (all - s) * 1.18 * w.wide / H) - 2.5;
    const float inside = saturate((within - y) * px + 0.5) * step(0.8 * (w.wide - y), s) * saturate((front - s) * px + 0.5);
    const float chevron = (fract((s + 0.8 * y) / 12) - 0.5) * 12 * 0.78, edge = exp(min(s - front, 0.0) / 5);
    const float a = inside * max(max(0.13, 0.75 * inked(chevron * px, 0.42 * v.line)), 0.8 * edge) * (1 - gone) * step(v.dusk, 0.3) * smoothstep(0.0, 0.3, v.dawn);
    return float4(marked(v, in.ink * 1.15) * a, a);
}
