// Men as a camera sees them from straight above, by day and by their warmth: the shoulders in their side's cloth, a hat, a weapon, and their shadow on the ground.
// Board.metal's soldierVertex draws the same men on the strategist's map. Whoever dresses them for another age changes TROOPS, and `trooperFragment` for what they carry:
// each body is made of ovals and bars in units (0.4 m), x along the way the man looks and y across it.

// Half as long and half as wide: the body; what he rides, or 0; how high he and what he rides stand, in units, which is what his shadow goes by.
struct Bulk { float2 body, mount; float high; };
constant Bulk TROOPS[6] = { { float2(0.46, 0.80), 0, 4.4 }, { float2(0.46, 0.80), 0, 4.4 }, { float2(0.46, 0.80), float2(2.5, 0.72), 6.0 }, { float2(2.4, 0.42), float2(0.9, 1.5), 3.0 },
                            { float2(0.46, 0.78), 0, 4.2 }, { float2(0.46, 0.76), 0, 4.0 } };

struct Trooper { float4 at [[position]]; float box [[point_size]]; float reach [[flat]]; float2 along [[flat]]; float3 cloth [[flat]]; float3 own [[flat]]; float2 fire [[flat]]; float px [[flat]]; uint arm [[flat]]; float solid [[flat]]; float2 flies [[flat]]; };
static inline Trooper noTrooper() { return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }; }

// Where he is seen, and which way he looks.
struct Bearing { float2 at, along; float pace; };
static inline Bearing bearingOf(Soldier a, uint arm, constant Post& p, constant Look& v) {
    Bearing b = { a.at - a.step * (1 - v.part), p.face, length(a.step) * 30 };
    if (b.pace > 3 && (a.mood & BROKEN || arm == HORSE)) b.along = a.step * 30 / b.pace;
    else if ((arm == GUNS || arm == RIFLES || arm == RANGERS) && p.aim.x >= 0) b.along = normalize(p.aim - a.at + 1e-3);
    return b;
}
// The shells of an illusion have nobody inside them.
static inline bool hollow(Soldier a, constant Post& p) {
    if (!(p.flags & PHANTOM)) return false;
    const Row w = rowOf(a.rank, p);
    const uint file = a.rank - w.start;
    return w.row > 0 && (p.shape == RING || (file > 0 && file + 1 < w.full && w.start + w.full < p.men * (1 - lostOf(p.orders))));
}

vertex Trooper trooperVertex(const device Soldier* men [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant Post* posts [[buffer(3)]],
                             constant Drill* drills [[buffer(4)]], constant float2& wind [[buffer(5)]], uint i [[vertex_id]]) {
    const Soldier a = men[i];
    if (!(a.mood & LIVING)) return noTrooper();
    constant Post& p = posts[a.unit];
    if (hollow(a, p)) return noTrooper();
    constant Drill& drill = drills[kindOf(a.mood)];
    if (drill.long_ > 0) return noTrooper();
    const uint arm = drill.arm, flash = flashOf(a.mood);
    const float3 own = rand3(uint3(a.unit, a.rank, 3));
    const Bearing b = bearingOf(a, arm, p, v);
    const float px = pixelsPerUnit(v), ago = flash ? ((flash > 8 ? 12.0 : 4.0) - flash + v.part - own.z) / v.rate : -1;
    float2 at = b.at, along = b.along;
    // No rank is as straight as a map has it, and nobody stands quite still.
    if (arm != GUNS) { at += (own.xy - 0.5) * 0.5; along = normalize(along + 0.35 * (own.yz - 0.5)); }
    if (ago >= 0 && ago < 0.16 && flash <= 8) at += normalize(a.speed + p.face) * 1.1 * sin(M_PI_F * ago / 0.16);
    const bool fires = ago >= 0 && ago < 0.075 && flash > 8;
    // How warm his barrel still is: a gun's cools for as long as it takes to load, and longer.
    const uint load = max(uint(drill.load) * (p.flags & CUT ? 2 : 1), 1u);
    const float left = arm == GUNS && p.aim.x >= 0 ? exp(-(float((v.n + pcg3(uint3(p.first, a.rank, 5)).x) % load) + v.part) / v.rate / 5) : 0;
    // In the middle of its front each unit has its colours.
    const bool colours = arm != GUNS && arm != RANGERS && a.rank == uint(p.files) / 2 && !(a.mood & BROKEN) && p.men > 100;
    const float reach = colours ? 7.5 : (arm == HORSE ? 2.7 : arm == GUNS ? 3.6 : px > 3 ? 2.4 : 1.0) + (fires ? 2.0 : 0.0);
    return { float4(onScreen(at, v), 0, 1), 2 * (reach * px + 1), reach + 1 / px, along, clothOf(inkOf(p.colours, inks)) * (0.80 + 0.4 * own.x), own, float2(fires ? 1 - ago / 0.075 : 0, left), px, arm, p.flags & PHANTOM ? 0.45 : 1.0, colours ? wind / max(length(wind), 1e-3) : float2(0) };
}
static inline float ovalOf(float2 q, float2 half_, float px) { return saturate((1 - length(q / half_)) * min(half_.x, half_.y) * px + 0.5); }
static inline float barOf(float2 q, float2 half_, float px) { const float2 d = (half_ - abs(q)) * px + 0.5; return saturate(d.x) * saturate(d.y); }
fragment float4 trooperFragment(Trooper in [[stage_in]], constant Look& v [[buffer(0)]], texture2d<float> lie [[texture(7)]], float2 p [[point_coord]]) {
    const float2 o = (p - 0.5) * 2 * in.reach, q = float2(dot(o, in.along), dot(o, float2(-in.along.y, in.along.x)));
    const float px = in.px;
    constant Bulk& b = TROOPS[in.arm];
    // Colour and warmth, from the ground up; `a` is how much of the pixel is his.
    float3 skin = 0;
    float warm = 0, a = 0;
    #define LAY(k, colour, heat) { const float on = (k); skin = mix(skin, (colour), on); warm = mix(warm, (heat), on); a = a + on - a * on; }
    if (in.arm == GUNS) {
        for (int k = -1; k <= 1; k += 2) LAY(barOf(q - float2(-0.2, k * 1.35), float2(1.1, 0.24), px), float3(0.09, 0.065, 0.045), 0.22);
        LAY(barOf(q - float2(-1.2, 0), float2(1.6, 0.30), px), float3(0.12, 0.085, 0.055), 0.22);
        LAY(barOf(q - float2(0.7, 0), float2(1.9, 0.36), px), float3(0.20, 0.145, 0.055), 0.24 + 1.0 * in.fire.y);
        // Those who serve it.
        for (int k = 0; k < 4; k++) { const float2 at = float2(-1.0 - 0.9 * (k >> 1) + 0.5 * in.own.x, (k & 1 ? 1 : -1) * (2.1 - 0.4 * (k >> 1) + 0.4 * in.own.y)); LAY(ovalOf(q - at, float2(0.5, 0.7), px), in.cloth, 0.6); LAY(ovalOf(q - at, 0.32, px), float3(0.035), 0.74); }
    } else {
        if (in.arm == HORSE) {
            const float3 coat = in.own.y < 0.45 ? float3(0.085, 0.045, 0.024) : in.own.y < 0.75 ? float3(0.045, 0.028, 0.020) : in.own.y < 0.92 ? float3(0.022) : float3(0.30, 0.29, 0.27);
            LAY(ovalOf(q, b.mount, px), coat, 0.66);
            LAY(ovalOf(q - float2(2.1, 0), float2(0.85, 0.30), px), coat * 0.8, 0.72);
        } else if (px > 3) LAY(barOf(q - float2(0.9, 0.42), float2(1.25, 0.08), px), float3(0.10, 0.085, 0.07), 0.2);
        LAY(ovalOf(q, b.body, px), in.cloth, 0.63);
        // Belts across the shoulders, and a hat.
        if (px > 3) LAY(barOf(float2(q.x, abs(q.y) - 0.36), float2(0.42, 0.07), px), float3(0.55), 0.55);
        LAY(ovalOf(q - float2(0.06, 0), 0.34, px), in.arm == RANGERS ? float3(0.05, 0.055, 0.03) : float3(0.030, 0.028, 0.028), 0.80);
    }
    float flag = 0;
    if (any(in.flies != 0)) {
        // It streams from its staff, and the folds run down it.
        const float s = dot(o, in.flies) - 0.2, t = dot(o, float2(-in.flies.y, in.flies.x)), beat = s * 1.7 - v.time * 8 + in.own.x * 30, wave = 0.34 * sin(beat) * saturate(s * 0.4);
        flag = saturate(s * px + 0.5) * saturate((5.6 - s) * px + 0.5) * saturate((1.7 - abs(t - wave)) * px + 0.5);
        LAY(flag, mix(in.cloth * 1.35, float3(0.40), step(s, 1.2)) * (0.86 + 0.2 * cos(beat)), 0.12);
    }
    #undef LAY
    const float3 l = lie.read(uint2(in.at.xy)).rgb;
    // To a thermal camera one man is like another: he is given a breath of his side's colour.
    float3 c = v.optic == THERMAL ? heatOf(warm) * mix(float3(1), in.cloth / max(max(in.cloth.r, max(in.cloth.g, in.cloth.b)), 1e-3), 0.21) : skin * (skylight(v) + sunlight(v) * l.r * (0.35 + 0.65 * flatOf(v)));
    if (in.solid < 1 && v.optic == THERMAL) c *= 0.25;
    a *= in.solid * (1 - 0.92 * l.g * (1 - flag));
    c *= a;
    if (in.fire.x > 0) {
        // Fire at the muzzle: a tongue of it, that is gone before the smoke is seen.
        const float2 m = q - float2(in.arm == GUNS ? 3.6 : 1.9, 0);
        const float on = saturate((1 - length(m / (in.arm == GUNS ? float2(2.0, 0.8) : float2(1.1, 0.42)) / (0.5 + 0.5 * in.fire.x))) * px + 0.3);
        c = mix(c, v.optic == THERMAL ? float3(3.2) : float3(3.4, 2.1, 0.7) / exposureOf(v), on);
        a = max(a, on);
    }
    return float4(c, a);
}

// Every man's shadow, from his feet to that of his hat.
struct Shade { float4 at [[position]]; float2 on; float2 size [[flat]]; float px [[flat]]; };
vertex Shade trooperShadeVertex(const device Soldier* men [[buffer(0)]], constant Look& v [[buffer(1)]], constant Post* posts [[buffer(3)]], constant Drill* drills [[buffer(4)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Soldier a = men[i];
    if (!(a.mood & LIVING) || posts[a.unit].flags & PHANTOM) return { float4(0, 0, -9, 1), 0, 0, 0 };
    const uint arm = drills[kindOf(a.mood)].arm;
    if (drills[kindOf(a.mood)].long_ > 0) return { float4(0, 0, -9, 1), 0, 0, 0 };
    const float px = pixelsPerUnit(v), wide = arm == HORSE ? 1.5 : arm == GUNS ? 1.4 : 0.72;
    const float2 falls = shadowOf(v) * TROOPS[arm].high, along = SUNWARD, side = float2(-along.y, along.x);
    const float long_ = length(falls), reach = wide + 0.6 / px;
    const float2 on = float2(corner & 2 ? long_ + reach : -reach, corner & 1 ? reach : -reach), own = arm == GUNS ? float2(0.5) : rand3(uint3(a.unit, a.rank, 3)).xy;
    return { float4(onScreen(a.at - a.step * (1 - v.part) + (own - 0.5) * 0.5 + along * on.x + side * on.y, v), 0, 1), on, float2(long_, wide), px };
}
fragment float4 trooperShadeFragment(Shade in [[stage_in]]) {
    const float x = saturate(in.on.x / in.size.x), wide = in.size.y * mix(1.0, 0.62, smoothstep(0.75, 0.95, x));
    return saturate((wide - length(float2(in.on.x - clamp(in.on.x, 0.0, in.size.x), in.on.y))) * in.px + 0.5);
}

// The fallen lie as they fell, in the cloth they wore, and cool within a minute or two.
vertex Trooper fallenVertex(const device Grave* graves [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint i [[vertex_id]]) {
    const Grave g = graves[i];
    const float3 u = rand3(uint3(i, g.born, 2));
    const float age = since(g.born, v) - u.z / v.rate, px = pixelsPerUnit(v);
    if (age < 0) return noTrooper();
    return { float4(onScreen(g.at, v), 0, 1), 2 * (2.3 * px + 1), 2.3 + 1 / px, turned(6.2831853 * u.y), mix(clothOf(inkOf(g.side, inks)), float3(0.06, 0.05, 0.04), 0.5) * (0.42 + 0.22 * u.x), u, float2(age, 0), px, 9, 1, 0 };
}
fragment float4 fallenFragment(Trooper in [[stage_in]], constant Look& v [[buffer(0)]], texture2d<float> lie [[texture(7)]], float2 p [[point_coord]]) {
    const float2 o = (p - 0.5) * 2 * in.reach, q = float2(dot(o, in.along), dot(o, float2(-in.along.y, in.along.x)));
    const float body = max(ovalOf(q - float2(0.4, 0), float2(0.75, 0.48), in.px), 0.85 * barOf(q + float2(0.95, 0.16 * (in.own.x - 0.5)), float2(0.85, 0.27), in.px)), head = ovalOf(q - float2(1.35, 0.2 * (in.own.z - 0.5)), 0.30, in.px), a = max(body, head);
    const float3 l = lie.read(uint2(in.at.xy)).rgb;
    // As warm as the ground, in the end.
    const float ground_ = v.sun > 0 ? 0.22 : 0.10, warm = mix(ground_, 0.58, exp(-in.fire.x / 45));
    const float3 skin = mix(in.cloth, float3(0.09, 0.06, 0.045), head);
    const float on = a * (1 - 0.92 * l.g) * (l.b > 0 ? 0.45 : 1.0) * (v.optic == THERMAL ? saturate(exp(-in.fire.x / 60) * 3) : 1);
    return float4((v.optic == THERMAL ? heatOf(warm) : skin * (skylight(v) + sunlight(v) * l.r * flatOf(v))) * on, on);
}
