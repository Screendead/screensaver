// What hangs in the air over a battle, and what a battle does to the ground: two maps of the field, two units to a cell, that every tick adds to (Reek.swift). They are kept
// whatever the battle is seen through, and only a camera shows them.
constant float REEK = 2;

// The smoke, a tick on. r the white smoke of powder, g dust, b the black smoke of whatever burns, a the light of fire within it.
kernel void drift(texture2d<float> old [[texture(0)]], texture2d<float, access::write> reek [[texture(1)]], texture2d<float> blaze [[texture(2)]], constant Rules& r [[buffer(0)]],
                  constant float2& wind [[buffer(1)]], constant float& seconds [[buffer(2)]], uint2 id [[thread_position_in_grid]]) {
    const float2 at = (float2(id) + 0.5) * REEK;
    const float dt = 1 / r.pace;
    // The wind is not the same everywhere, and turns in itself: along a potential, so that it heaps nothing up.
    #define SWIRL(p) (lattice((p) / 62 - wind * seconds * 0.006, 61) * 46 + lattice((p) / 23 + 7.7 - wind * seconds * 0.02, 62) * 13)
    const float a = SWIRL(at), b = SWIRL(at + float2(2, 0)), c = SWIRL(at + float2(0, 2));
    #undef SWIRL
    const float2 blows = wind * 0.8 + float2(c - a, a - b) * 2.4, from = (at - blows * dt) / r.size, cell = REEK / r.size;
    float4 s = old.sample(ground, from), all = 0;
    for (int k = 0; k < 4; k++) all += old.sample(ground, from + float2(k & 1 ? 1.2 : -1.2, k & 2 ? 1.2 : -1.2) * cell);
    s = mix(s, all / 4, 0.12) * exp(-dt / float4(14, 5, 22, 0.35));
    const float burns = blaze.sample(ground, at / r.size).r;
    s.b += burns * dt * (0.15 + 0.75 * lattice(at / 9 + seconds * 0.7, 63));
    s.a += burns * dt * 1.5;
    reek.write(select(s, float4(0), s < 0.002), id);
}

struct Whiff { float4 at [[position]]; float box [[point_size]]; float4 of [[flat]]; };
// What each man adds in a tick: smoke as he fires, dust as he runs over dry ground.
vertex Whiff whiffVertex(const device Soldier* men [[buffer(0)]], constant Rules& r [[buffer(1)]], constant Post* posts [[buffer(2)]], constant float2& dry [[buffer(3)]], constant Drill* drills [[buffer(4)]],
                         texture2d<float> wet [[texture(0)]], uint i [[vertex_id]]) {
    const Soldier a = men[i];
    const uint arm = drills[kindOf(a.mood)].arm, flash = flashOf(a.mood);
    const float pace = length(a.step) * 30;
    if (!(a.mood & LIVING) || posts[a.unit].flags & (PHANTOM | ABOARD)) return { float4(0, 0, -9, 1), 0, 0 };
    const float3 u = rand3(uint3(i, r.n, 44));
    constant Drill& drill = drills[kindOf(a.mood)];
    if (flash == 12 && quiet(drill)) return { float4(0, 0, -9, 1), 0, 0 };
    if (flash == 12 && drill.missile != BALL) {
        // Powder that hardly smokes.
        const bool rifle = drill.missile == BULLET;
        const float2 to = normalize(posts[a.unit].aim - a.at + 1e-3);
        return { float4(((a.at + to * (drill.long_ + 3)) / r.size - 0.5) * float2(2, -2), 0, 1), rifle ? 2.0 : 6.0, rifle ? float4(0.03, 0, 0, 0.1) : float4(drill.missile == SHELL || drill.missile == GUN ? 0.35 : 0.55, 0.12, 0, 0.8) };
    }
    if (flash == 12) {
        const bool gun = arm == GUNS;
        const float2 to = normalize(posts[a.unit].aim - a.at + 1e-3);
        return { float4(((a.at + to * (gun ? 9.0 : 3.5)) / r.size - 0.5) * float2(2, -2), 0, 1), gun ? 7.0 : 3.0, float4(gun ? 0.8 : 0.15 + 0.13 * u.x, 0, 0, gun ? 0.8 : 0.15) };
    }
    if (pace < 7 || dry.x <= 0 || u.x > 0.4 || wet.sample(ground, a.at / r.size, level(0)).r > -3) return { float4(0, 0, -9, 1), 0, 0 };
    return { float4((a.at / r.size - 0.5) * float2(2, -2), 0, 1), 3, float4(0, dry.x * (arm == HORSE ? 0.045 : 0.006) * smoothstep(8, 45, pace) * 2.5, 0, 0) };
}
fragment float4 whiffFragment(Whiff in [[stage_in]], float2 p [[point_coord]]) { return in.of * saturate(1 - length_squared(p - 0.5) * 4); }
// And each burst: earth thrown up, smoke, and fire for a moment.
vertex Whiff burstWhiffVertex(const device Burst* bursts [[buffer(0)]], constant Rules& r [[buffer(1)]], constant float2& dry [[buffer(3)]], uint i [[vertex_id]]) {
    const Burst b = shown(bursts[(r.n % BURST_TICKS) * r.bursts + i]);
    if (b.size <= 0) return { float4(0, 0, -9, 1), 0, 0 };
    return { float4((b.at / r.size - 0.5) * float2(2, -2), 0, 1), b.size * 1.6 / REEK + 2, float4(0.35, 0.9, b.kind == 0 ? 0.35 : 1.1, 0.8) };
}

// The ground: r how trodden it is, b what is left of the warmth of feet, a of the heat of bursts. Everything on it cools, and then the tick's feet and bursts are added.
fragment float4 coolingFragment(Whole in [[stage_in]]) { return 0; }
vertex Whiff treadVertex(const device Soldier* men [[buffer(0)]], constant Rules& r [[buffer(1)]], constant Post* posts [[buffer(2)]], constant Drill* drills [[buffer(4)]], uint i [[vertex_id]]) {
    const Soldier a = men[i];
    if (!(a.mood & LIVING) || posts[a.unit].flags & (PHANTOM | ABOARD)) return { float4(0, 0, -9, 1), 0, 0 };
    const uint arm = drills[kindOf(a.mood)].arm;
    const float gone = length(a.step), heavy = arm == HORSE ? 3.0 : arm == GUNS ? 5.0 : 1.0;
    return { float4((a.at / r.size - 0.5) * float2(2, -2), 0, 1), 1, float4((0.00006 + 0.0021 * min(gone, 2.0)) * heavy, 0, 0.02 + 0.03 * min(gone, 2.0), 0) };
}
fragment float4 treadFragment(Whiff in [[stage_in]]) { return in.of; }
vertex Whiff scorchVertex(const device Burst* bursts [[buffer(0)]], constant Rules& r [[buffer(1)]], uint i [[vertex_id]]) {
    const Burst b = bursts[(r.n % BURST_TICKS) * r.bursts + i];
    return { float4((b.at / r.size - 0.5) * float2(2, -2), b.size > 0 ? 0 : -9, 1), max(b.size * 1.3 / REEK, 2.0), float4(0.5, 0, 0, 1.1) };
}

// The smoke over a picture: billows that turn as they go, lit from the sun's side and grey in their own shade.
fragment float4 reekFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant Rules& r [[buffer(1)]], constant float2& wind [[buffer(2)]], constant float4& dust [[buffer(3)]],
                             texture2d<float> before [[texture(0)]], texture2d<float> now [[texture(1)]], texture2d<float> grain [[texture(2)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span, blown = at - wind * 0.8 * v.time;
    #define HANGS(p) mix(before.sample(ground, (p) / r.size), now.sample(ground, (p) / r.size), v.part)
    float4 s = HANGS(at);
    float near = s.r + s.g + s.b;
    if (FED) for (int k = 0; k < 4; k++) near = max(near, dot(HANGS(at + float2(k & 1 ? 15 : -15, k & 2 ? 15 : -15)).rgb, float3(1)));
    if (near < 0.006) discard_fragment();
    const float4 n1 = grainAt(grain, blown + float2(0, v.time * 0.4), 210), n2 = grainTurned(grain, blown - float2(v.time * 0.7, 0), 96), n3 = grainAt(grain, blown + float2(v.time * 0.5, v.time * 0.3) + 9 * (n2.rg - 0.5), 37);
    // What goes up all at once goes up round; a cloud as thick as that is torn the more, or a camera has a ball.
    s = HANGS(at + (FED ? 1 + 1.7 * smoothstep(0.7, 2.2, near) : 1.0) * (16 * (n1.rg - 0.5) + 7 * (n2.gr - 0.5)));
    // Round where it swells, with creases between.
    const float puffs = saturate(0.18 + 1.10 * abs(2 * n1.g - 1) + 0.70 * abs(2 * n2.r - 1) + 0.26 * abs(2 * n3.r - 1)), thick = s.r + s.g + s.b, body = thick * (0.42 + 1.25 * puffs);
    const float4 ahead = HANGS(at - SUNWARD * 6), past = HANGS(at + SUNWARD * 6);
    #undef HANGS
    if (v.optic == SATELLITE) {
        // Dust is no smoke: it starts at the feet and hangs low, thin enough to see the men through it, is drawn out along the wind, and is the ground's own colour, a little
        // paler, with the sun on the side it comes from. Smoke stands in it as it would anywhere.
        const float2 way = wind / max(length(wind), 1e-3), along = float2(dot(blown, way), dot(blown, float2(-way.y, way.x)));
        const float streaks = grain.sample(again, along / float2(310, 64)).r + 0.6 * (grain.sample(again, along / float2(120, 23) + 0.4).g - 0.5), smoke = s.r + s.b;
        const float veil = 0.30 * (1 - exp(-1.5 * s.g * saturate(1.7 * streaks - 0.25))), pall = 0.70 - 0.70 * exp(-1.5 * max(smoke * (0.42 + 1.25 * puffs) - 0.09 * (1 - puffs), 0.0));
        const float3 sky = skylight(v), sun = sunlight(v) * mix(0.28, 1.0, flatOf(v));
        const float towards = saturate(0.55 + 2.5 * (past.g - ahead.g)), lit = saturate(0.50 + 1.1 * (puffs - 0.40) + 0.9 * clamp((past.r + past.b) - (ahead.r + ahead.b), -0.5, 0.5));
        const float3 pale = mix(float3(dot(dust.rgb, GREYS)), dust.rgb, 0.55) * 0.78 * (sky + sun * (0.55 + 0.45 * towards));
        float3 dark = (s.r * float3(0.78, 0.78, 0.77) + s.b * float3(0.075, 0.070, 0.066)) / max(smoke, 1e-3) * (sky * (0.75 + 0.5 * puffs) + sun * (0.30 + 0.70 * lit));
        dark += float3(1.3, 0.36, 0.04) / exposureOf(v) * min(s.a, 1.0) * smoothstep(0.45, 0.9, puffs + 0.5 * (n3.g - 0.5)) * 0.35 * step(0.25, dust.a);
        return float4(dark * pall + pale * veil * (1 - pall), pall + veil * (1 - pall));
    }
    // Thin smoke is torn to wisps; thick smoke hides what is under it.
    float a = 0.94 - 0.94 * exp(-1.9 * max(body - 0.09 * (1 - puffs), 0.0));
    const float3 parts = s.rgb / max(thick, 1e-3), skin = parts.r * float3(0.78, 0.78, 0.77) + parts.g * dust.rgb + parts.b * float3(0.075, 0.070, 0.066);
    const float rises = (past.r + past.b + 0.5 * past.g) - (ahead.r + ahead.b + 0.5 * ahead.g), lit = saturate(0.50 + 1.1 * (puffs - 0.40) + 0.9 * clamp(rises, -0.5, 0.5));
    float3 c = skin * (skylight(v) * (0.75 + 0.5 * puffs) + sunlight(v) * (0.30 + 0.70 * lit) * mix(0.28, 1.0, flatOf(v)));
    // Fire shows from within.
    c += float3(1.3, 0.36, 0.04) / exposureOf(v) * min(s.a, 1.0) * smoothstep(0.45, 0.9, puffs + 0.5 * (n3.g - 0.5)) * 0.35;
    if (v.optic == THERMAL) {
        // Smoke hides little from it, and is a little warm where it is fresh.
        a *= 0.10 * parts.r + 0.25 * parts.g + 0.30 * parts.b;
        c = heatOf(0.24 + 0.8 * min(s.a, 1.0));
        a = max(a, 0.5 * min(s.a, 1.0) * smoothstep(0.4, 0.9, puffs));
    }
    return float4(c * a, a);
}

// Woods on fire, as a camera sees them: sheets of flame between the crowns, white in the middle, that tear and close as they are blown along.
fragment float4 pyreFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant Rules& r [[buffer(1)]], constant float2& wind [[buffer(2)]], texture2d<float> blaze [[texture(0)]], texture2d<float> grain [[texture(1)]], texture2d<float> was [[texture(2)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    if (max(blaze.sample(ground, at / r.size).r, was.sample(ground, at / r.size).r) < 0.02) discard_fragment();
    const float2 way = wind / max(length(wind), 1e-3), side = float2(-way.y, way.x);
    const float4 n1 = grainAt(grain, at - way * v.time * 6, 47), n2 = grainTurned(grain, at - way * v.time * 10 + side * v.time * 3, 24);
    const float2 licks = at + 7 * (n1.rg - 0.5) + 5 * (n2.gr - 0.5);
    const float burns = mix(smoothAt(was, licks, r.size).r, smoothAt(blaze, licks, r.size).r, v.part);
    const float hot = 0.72 * burns + 1.0 * (n1.r - 0.5) + 0.9 * (n2.g - 0.5) + 0.8 * (n2.b - 0.45) - 0.52, a = smoothstep(0.0, 0.05, hot) * smoothstep(0.02, 0.10, burns);
    const float3 fire = mix(float3(0.95, 0.20, 0.02), mix(float3(2.0, 0.85, 0.14), float3(3.2, 2.3, 0.95), smoothstep(0.26, 0.55, hot)), smoothstep(0.02, 0.24, hot));
    // What has burnt out cools: by its warmth a wood that burnt a minute ago is embers, warm and no more, and only what still burns is white.
    return float4(seen(v, 0, fire / exposureOf(v), mix(1.0 + 2.0 * hot, mix(0.42, 1.0 + 2.0 * hot, smoothstep(0.25, 0.7, burns)), v.warm)) * a, a);
}
