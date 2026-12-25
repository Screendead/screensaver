// Men as a camera sees them from straight above, by day and by their warmth: the shoulders in their side's cloth, a hat, a weapon, and their shadow on the ground.
// Board.metal's soldierVertex draws the same men on the strategist's map. Before and after the age of powder they are dressed by DRESSES:
// each body is made of ovals and bars in units (0.4 m), x along the way the man looks and y across it.

// Half as long and half as wide: the body; what he rides, or 0; how high he and what he rides stand, in units, which is what his shadow goes by.
struct Bulk { float2 body, mount; float high; };
constant Bulk TROOPS[6] = { { float2(0.46, 0.80), 0, 4.4 }, { float2(0.46, 0.80), 0, 4.4 }, { float2(0.46, 0.80), float2(2.5, 0.72), 6.0 }, { float2(2.4, 0.42), float2(0.9, 1.5), 3.0 },
                            { float2(0.46, 0.78), 0, 4.2 }, { float2(0.46, 0.76), 0, 4.0 } };

// What they wear and carry in the other ages (StrataCore's Dress). A shield, half as thick and half as wide, where it is held, and how round; what covers the head, and
// how wide; what the shoulders are covered with, and how much of it is their side's cloth; and what is in their hands, half as long and half as wide, and where.
struct Dress { float2 shield, held; float round_; float hat; float3 metal, coat; float cloth; float2 arms, grip; float bow, mount; };
constant float3 BRONZE = float3(0.20, 0.125, 0.045), IRON = float3(0.13, 0.13, 0.14), WOOD = float3(0.10, 0.07, 0.04), KHAKI = float3(0.085, 0.080, 0.045);
constant Dress DRESSES[16] = {
    { 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0 },
    { float2(0.17, 0.78), float2(0.68, -0.06), 0.1, 0.34, BRONZE, float3(0.124, 0.093, 0.062), 0.4, 0, 0, 0, 0 },                                              // tower shield
    { float2(0.13, 0.40), float2(0.52, -0.52), 1, 0.34, BRONZE, float3(0.13, 0.0806, 0.0496), 0.5, float2(0.75, 0.07), float2(0.85, 0.48), 0, 0 },              // axe
    { 0, 0, 0, 0.30, float3(0.045, 0.03, 0.022), float3(0.143, 0.105, 0.0682), 0.65, 0, 0, 0.95, 0 },                                                          // bow
    { float2(0.15, 0.62), float2(0.60, -0.20), 0, 0.33, IRON, float3(0.105, 0.0992, 0.093), 0.35, float2(0.55, 0.06), float2(0.75, 0.62), 0, 0 },               // legionary
    { float2(0.16, 0.50), float2(0.50, -0.25), 1, 0.34, BRONZE, float3(0.174, 0.155, 0.118), 0.45, 0, 0, 0, 0 },                                               // phalangite
    { 0, 0, 0, 0.30, float3(0.05, 0.035, 0.025), float3(0.155, 0.124, 0.0868), 0.7, float2(0.5, 0.03), float2(0.6, 0.6), 0, 0 },                                // slinger
    { 0, 0, 0, 0.36, float3(0.211, 0.211, 0.217), float3(0.167, 0.167, 0.174), 0.5, float2(0.85, 0.055), float2(0.95, 0.35), 0, 0 },                              // plate
    { 0, 0, 0, 0.44, IRON, float3(0.124, 0.105, 0.0744), 0.75, 0, 0, 0, 0 },                                                                                    // pikeman's jack and kettle hat
    { float2(0.11, 0.80), float2(1.05, 0), 0, 0.42, IRON, float3(0.105, 0.0806, 0.0558), 0.7, float2(0.5, 0.07), float2(0.55, 0.2), 0.55, 0 },                   // crossbow behind its pavise
    { 0, 0, 0, 0.42, float3(0.075, 0.075, 0.055), KHAKI, 0.28, float2(1.25, 0.075), float2(0.95, 0.42), 0, 0 },                                             // rifle and steel helmet
    { 0, 0, 0, 0.42, float3(0.075, 0.075, 0.055), KHAKI, 0.28, float2(1.5, 0.12), float2(1.35, 0), 0, 0 },                                                  // machine gun, and the two who serve it
    { 0, 0, 0, 0.40, float3(0.08, 0.085, 0.055), float3(0.075, 0.075, 0.05), 0.25, float2(1.0, 0.075), float2(0.85, 0.42), 0, 0 },                        // squad
    { 0, 0, 0, 0.40, float3(0.08, 0.085, 0.055), float3(0.075, 0.075, 0.05), 0.25, float2(1.5, 0.21), float2(0.9, 0.35), 0, 0 },                          // a tube on the shoulder, or a case of drones
    { 0, 0, 0, 0.34, BRONZE, float3(0.136, 0.105, 0.0744), 0.7, 0, 0, 0, 1 },                                                                                   // rider
    { 0, 0, 0, 0.36, float3(0.211, 0.211, 0.217), float3(0.167, 0.167, 0.174), 0.55, 0, 0, 0, 2 },                                                                // knight, his horse in his colours
};

struct Trooper { float4 at [[position]]; float box [[point_size]]; float reach [[flat]]; float2 along [[flat]]; float3 cloth [[flat]]; float3 own [[flat]]; float2 fire [[flat]]; float px [[flat]]; uint arm [[flat]]; float solid [[flat]]; float2 flies [[flat]]; uint dress [[flat]]; float lies [[flat]]; float3 gait [[flat]]; };
static inline Trooper noTrooper() { return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }; }

// A man from straight above, limb by limb, in metres of his own, x the way he faces and y to his left: how far it is to his feet, his body and his head. The raids' men
// (Raid.metal) and the camera's, where it is near enough, are made of these. `flat`: he lies; `low`: he crouches; `swing`: how far each foot is before or behind him.
struct Limbs { float feet, body, head; };
static inline float raidBox(float2 p, float2 mid, float2 half_, float round_) {
    const float2 d = abs(p - mid) - half_ + round_;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - round_;
}
static inline Limbs limbsOf(float2 p, bool flat, bool low, float swing) {
    return { min(length(p - float2(swing, 0.11)), length(p - float2(-swing, -0.11))) - 0.075,
             flat ? raidBox(p, float2(-0.2, 0), float2(0.5, 0.17), 0.15) : raidBox(p, float2(low ? -0.05 : 0.0, 0), float2(low ? 0.17 : 0.12, 0.26), 0.11),
             length(p - float2(flat ? 0.42 : 0.03, 0)) - 0.115 };
}
// What he carries, on the right.
static inline float rifleOf(float2 p, bool flat) { return raidBox(p, float2(flat ? 0.8 : 0.38, -0.13), float2(0.3, 0.028), 0); }
// For the camera, where a man is so near that he has limbs: so many units to a metre of his, a little more than life.
constant float MAN = 3;
// How he holds himself, from what his record says. x: how far his feet are apart as he goes, in metres; y: 0 up, 1 on one knee, 2 flat on the ground, less than nothing if he is
// too small for any of it; z: how much he runs.
static inline float3 gaitOf(Soldier a, float2 at, float2 along, float pace, constant Drill& d, float3 own, float px) {
    if (!FED || d.dress < 10 || DRESSES[d.dress].mount > 0 || px < 4) return float3(0, -1, 0);
    if (pace < 6 && d.low < 1 && !(a.mood & BROKEN)) return float3(0, own.z < 0.42 && d.dress != 11 ? 1 : 2, 0);
    const float run = smoothstep(8.0, 14.0, pace);
    return float3((0.2 + 0.13 * run) * smoothstep(1.5, 6.0, pace) * sin(dot(at, along) * 0.4 * 4.4), 0, run);
}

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
    if (p.flags & ABOARD) return true;
    if (!(p.flags & PHANTOM)) return false;
    const Row w = rowOf(a.rank, p);
    const uint file = a.rank - w.start;
    return w.row > 0 && (p.shape == RING || (file > 0 && file + 1 < w.full && w.start + w.full < p.men * (1 - lostOf(p.orders))));
}

// Where a man is seen to stand, from his place in the rank: a pace this way or that, and with those beside him where the ground bends the rank.
static inline float2 strayOf(float2 at, float2 own, constant Look& v, float2 seen_) {
    if (!FED) return (own - 0.5) * 0.5;
    if (seen_.y < 0) return (own - 0.5) * 1.3 * seen_.x + 4.0 * (float2(lattice(at / 11, 201), lattice(at / 11, 202)) - 0.5) + 1.6 * (float2(lattice(at / 3.7, 203), lattice(at / 3.7, 204)) - 0.5);
    return (own - 0.5) * 1.3 * seen_.x * seen_.y + (seen_.y - 1) * 1.5 * (float2(lattice(at / 1.3, 205), lattice(at / 1.3, 206)) - 0.5) + 4.0 * (float2(lattice(at / 11, 201), lattice(at / 11, 202)) - 0.5) + 1.6 * (float2(lattice(at / 3.7, 203), lattice(at / 3.7, 204)) - 0.5);
}
vertex Trooper trooperVertex(const device Soldier* men [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant Post* posts [[buffer(3)]],
                             constant Drill* drills [[buffer(4)]], constant float2& wind [[buffer(5)]], constant float2& seen_ [[buffer(6)]], uint i [[vertex_id]]) {
    const Soldier a = men[i];
    if (!(a.mood & LIVING)) return noTrooper();
    constant Post& p = posts[a.unit];
    if (hollow(a, p)) return noTrooper();
    constant Drill& drill = drills[kindOf(a.mood)];
    if (drill.long_ > 0) return noTrooper();
    // Whoever has a dress of his own is a man on foot or on a horse, whatever his unit is for.
    const uint dress = drill.dress, arm = dress == 0 ? drill.arm : DRESSES[dress].mount > 0 ? HORSE : drill.arm == RANGERS ? RANGERS : RIFLES, flash = flashOf(a.mood);
    const float3 own = rand3(uint3(a.unit, a.rank, 3));
    const Bearing b = bearingOf(a, arm, p, v);
    const float px = pixelsPerUnit(v) * seen_.x, ago = flash ? ((flash > 8 ? 12.0 : 4.0) - flash + v.part - own.z) / v.rate : -1;
    float2 at = b.at, along = b.along;
    // No rank is as straight as a map has it, and nobody stands quite still.
    if (arm != GUNS) { at += strayOf(a.at, own.xy, v, seen_); along = normalize(along + 0.35 * (own.yz - 0.5)); }
    // Seen from near, whoever goes looks where he is going.
    if (FED && dress >= 10 && px >= 4 && b.pace > 3) along = normalize(a.step * 30 / b.pace + 0.12 * (own.yz - 0.5));
    float3 gait = gaitOf(a, b.at, along, b.pace, drill, own, px);
    // Where the thermal sight draws men larger, because they are few, it has them brighter too, and more of their side's colour: gait.z says by how much.
    if (!FED && seen_.x > 1) gait.z = saturate((seen_.x - 1) / 0.7);
    if (ago >= 0 && ago < 0.16 && flash <= 8) at += normalize(a.speed + p.face) * 1.1 * sin(M_PI_F * ago / 0.16);
    const bool fires = ago >= 0 && ago < 0.075 && flash > 8 && !quiet(drill);
    // Of whoever is under a roof the camera sees the fire at his muzzle and nothing else.
    if (FED && seen_.y < 0 && !fires) return noTrooper();
    // How warm his barrel still is: a gun's cools for as long as it takes to load, and longer.
    const uint load = max(uint(drill.load) * (p.flags & CUT ? 2 : 1), 1u);
    const float left = arm == GUNS && p.aim.x >= 0 ? exp(-(float((v.n + pcg3(uint3(p.first, a.rank, 5)).x) % load) + v.part) / v.rate / 5) : 0;
    // In the middle of its front each unit has its colours.
    const bool colours = arm != GUNS && arm != RANGERS && a.rank == uint(p.files) / 2 && !(a.mood & BROKEN) && p.men > 100;
    // Who has learnt to lie down does so wherever he stops.
    const float lies = drill.low < 1 && !(a.mood & BROKEN) ? 1 - smoothstep(3, 9, b.pace) : 0;
    const float reach = colours ? 7.5 : gait.y >= 0 ? 4.4 + (fires ? 1.6 : 0.0) : dress && arm != HORSE ? (px > 1.5 ? 2.9 : 1.5) + (fires ? 2.0 : 0.0) : (arm == HORSE ? 2.7 : arm == GUNS ? 3.6 : px > 3 ? 2.4 : 1.0) + (fires ? 2.0 : 0.0);
    return { float4(onScreen(at, v), 0, 1), 2 * (reach * px + 1), reach + 1 / px, along, coatOf(v, inkOf(p.colours, inks)) * (FED ? 0.55 + 0.9 * own.x : 0.80 + 0.4 * own.x), own, float2(fires ? 1 - ago / 0.075 : 0, left), px, arm, FED && seen_.y < 0 ? 0.0 : p.flags & PHANTOM ? 0.45 : 1.0, colours ? wind / max(length(wind), 1e-3) : float2(0), dress, lies, gait };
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
    } else if (in.gait.y >= 0) {
        // Near enough for the camera to see how he is made: legs that go, a pack between his shoulders, his rifle across him as he runs and at his shoulder otherwise,
        // and his helmet the smallest and the brightest of him.
        constant Dress& w = DRESSES[in.dress];
        const float3 dye = mix(float3(dot(in.cloth, float3(0.33))), in.cloth, 0.80) * 0.62, dyed = mix(w.coat * (0.7 + 0.6 * in.own.y), dye, w.cloth);
        const float2 m = q / MAN;
        const float mp = px * MAN, swing = in.gait.x;
        const bool flat = in.gait.y > 1.5, low = in.gait.y > 0.5 && !flat;
        const Limbs l = limbsOf(m, flat, low, swing);
        #define ON(d) saturate(0.5 - (d) * mp)
        const float legs = flat ? min(offLine(m, float2(-0.66, 0.09), float2(-1.06, 0.21)), offLine(m, float2(-0.66, -0.09), float2(-1.06, -0.21))) - 0.062
                         : low ? min(length(m - float2(0.21, 0.13)) - 0.085, offLine(m, float2(-0.12, -0.12), float2(-0.46, -0.13)) - 0.068)
                         : min(offLine(m, float2(0, 0.11), float2(swing, 0.11)), offLine(m, float2(0, -0.11), float2(-swing, -0.11))) - 0.072;
        LAY(ON(legs), dyed * 0.62, 0.52);
        // The crew of a machine gun, or of whatever is fired from the shoulder: a second man, on one knee beside it.
        if (in.dress == 11 || in.dress == 13) {
            const float2 o = m - float2(-0.25 - 0.2 * in.own.x, in.own.y < 0.5 ? 0.62 : -0.62);
            const Limbs second = limbsOf(o, false, true, 0);
            LAY(ON(second.body), dyed * 0.92, 0.58);
            LAY(ON(second.head), w.metal * 1.5, 0.66);
        }
        LAY(ON(l.body), dyed, 0.58);
        LAY(ON(raidBox(m, float2(flat ? -0.24 : -0.16, 0), float2(flat ? 0.17 : 0.085, 0.135), 0.05)), dyed * 0.36 + 0.004, 0.50);
        // His hands on it.
        const float2 grip = flat ? float2(0.62, -0.13) : in.gait.z > 0.5 ? float2(0.17, -0.08) : float2(0.30, -0.13), fore = flat ? float2(0.86, -0.12) : in.gait.z > 0.5 ? float2(0.22, 0.14) : float2(0.50, -0.11);
        LAY(ON(min(offLine(m, float2(flat ? 0.2 : 0.02, -0.24), grip), offLine(m, float2(flat ? 0.2 : 0.02, 0.24), fore)) - 0.05), dyed * 0.9, 0.58);
        float gun;
        if (in.dress == 11) gun = min(raidBox(m, float2(flat ? 1.0 : 0.5, -0.06), float2(0.52, 0.04), 0), flat ? offLine(m, float2(1.25, -0.24), float2(1.25, 0.12)) - 0.02 : 9.0);
        else if (in.dress == 13) gun = raidBox(m, float2(0.02, -0.22), float2(0.52, 0.062), 0.03);
        else if (in.gait.z > 0.5 && in.fire.x <= 0) { const float2 o = m - float2(0.19, 0.02); gun = raidBox(float2(0.50 * o.x + 0.866 * o.y, -0.866 * o.x + 0.50 * o.y), 0, float2(0.38, 0.03), 0); }
        else gun = raidBox(m, float2(flat ? 0.82 : 0.42, -0.13), float2(0.36, 0.03), 0);
        LAY(ON(gun), float3(0.030), 0.2 + 0.8 * in.fire.y);
        // A helmet is dark between two shoulders that the sun is on, but for where it shines.
        const float2 top = m - float2(flat ? 0.42 : 0.03, 0), sun = float2(dot(SUNWARD, in.along), dot(SUNWARD, float2(-in.along.y, in.along.x)));
        LAY(ON(l.head + 0.005), w.metal * (0.85 + 0.3 * in.own.z) * mix(0.42, 2.6, smoothstep(0.02, 0.09, -dot(top, sun))), 0.66);
        #undef ON
    } else if (in.dress > 0) {
        constant Dress& w = DRESSES[in.dress];
        const float3 dye = mix(float3(dot(in.cloth, float3(0.33))), in.cloth, 0.80) * 0.62, dyed = mix(w.coat * (0.7 + 0.6 * in.own.y), dye, w.cloth);
        if (w.mount > 0) {
            const float3 coat = in.own.y < 0.45 ? float3(0.085, 0.045, 0.024) : in.own.y < 0.75 ? float3(0.045, 0.028, 0.020) : in.own.y < 0.92 ? float3(0.022) : float3(0.30, 0.29, 0.27);
            LAY(ovalOf(q, b.mount, px), w.mount > 1 ? dye : coat, w.mount > 1 ? 0.50 : 0.66);
            LAY(ovalOf(q - float2(2.1, 0), float2(0.85, 0.30), px), coat * 0.8, 0.72);
        }
        if (in.lies > 0.5) {
            // Flat on his face, his legs apart, his weapon before him.
            for (int k = -1; k <= 1; k += 2) LAY(barOf(q - float2(-1.45, k * 0.30), float2(1.0, 0.17), px), dyed * 0.8, 0.52);
            LAY(ovalOf(q - float2(-0.1, 0), float2(0.95, 0.56), px), dyed, 0.58);
        } else LAY(ovalOf(q, b.body, px), dyed, 0.58);
        // Seen from near a man has shoulders and something in his hands, and his helmet is the smallest and the brightest of him.
        const bool near = FED && in.dress >= 10;
        if (w.arms.x > 0) LAY(barOf(q - w.grip - float2(in.lies * 0.5, -0.3 * in.lies * w.grip.y), near ? max(w.arms, float2(0, 0.13)) : w.arms, px), in.dress >= 10 ? float3(0.035) : in.dress == 9 ? WOOD : IRON, 0.2 + 0.8 * in.fire.y);
        if (w.bow > 0) { const float2 o = q - float2(0.75 - 0.45 * (q.y / w.bow) * (q.y / w.bow), 0); LAY(barOf(float2(o.x, q.y), float2(0.05, w.bow), px), WOOD * 1.3, 0.2); }
        if (in.dress == 11 || in.dress == 13) { const float2 at = float2(-0.5 - 0.5 * in.own.x, in.own.y < 0.5 ? 1.45 : -1.45); LAY(ovalOf(q - at, float2(0.75, 0.52), px), dyed, 0.58); LAY(ovalOf(q - at - float2(0.4, 0), w.hat * 0.9, px), w.metal, 0.6); }
        LAY(ovalOf(q - float2(0.06 + 0.85 * in.lies, 0), near ? w.hat * 0.74 : w.hat, px), w.metal * (0.85 + 0.3 * in.own.z) * (near ? 1.7 : 1.0), in.dress >= 10 ? 0.66 : 0.74);
        if (w.shield.x > 0) {
            const float2 o = q - w.held;
            LAY(w.round_ > 0.5 ? ovalOf(o, float2(w.shield.x * 1.5, w.shield.y), px) : barOf(o, w.shield, px), mix(dye, WOOD * 1.6, 0.25 + 0.3 * step(0.7, in.own.y)) * (0.95 + 0.4 * in.own.x), 0.22);
            LAY(ovalOf(o + float2(0.02, 0), float2(0.14, 0.13), px), w.metal * 1.3, 0.22);
        }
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
    // On a roof the sun is on him, whatever the street below lies in (Entry.metal).
    const float3 l = FED && in.lies < 0 ? float3(1, 0, 0) : lie.read(uint2(in.at.xy)).rgb;
    // A low sun is on one shoulder, and the other is all but black: so a man in drab is found on pale ground and on dark.
    if (FED && in.dress >= 10) skin *= in.gait.y >= 0 ? mix(0.30, 2.3, smoothstep(-0.9, 0.9, -dot(o, SUNWARD))) : mix(0.18, 2.6, smoothstep(-0.40, 0.55, -dot(o, SUNWARD)));
    // To a thermal camera one man is like another: he is given a breath of his side's colour.
    float3 c = v.optic == THERMAL ? heatOf(warm * (1 + 0.5 * in.gait.z)) * mix(float3(1), in.cloth / max(max(in.cloth.r, max(in.cloth.g, in.cloth.b)), 1e-3), 0.21 + 0.2 * in.gait.z) : skin * (skylight(v) + sunlight(v) * l.r * (0.35 + 0.65 * flatOf(v)));
    if (in.solid < 1 && v.optic == THERMAL) c *= 0.25;
    a *= in.solid * (1 - 0.92 * l.g * (1 - flag));
    c *= a;
    if (in.fire.x > 0) {
        // Fire at the muzzle: a tongue of it, that is gone before the smoke is seen.
        const float2 m = q - (in.gait.y >= 0 ? float2(in.gait.y > 1.5 ? 3.9 : 2.7, -0.39) : float2(in.arm == GUNS ? 3.6 : 1.9, 0));
        const float on = saturate((1 - length(m / (in.arm == GUNS ? float2(2.0, 0.8) : float2(1.1, 0.42)) / (0.5 + 0.5 * in.fire.x))) * px + 0.3);
        c = mix(c, v.optic == THERMAL ? float3(3.2) : float3(3.4, 2.1, 0.7) / exposureOf(v), on);
        a = max(a, on);
    }
    return float4(c, a);
}

// `seen_`: how many times his true size a man is drawn, where there are few and the camera would lose them; and how ragged the ranks stand, 1 as drilled men do, less than nothing to draw only the fire at their muzzles.
// Every man's shadow, from his feet to that of his hat.
struct Shade { float4 at [[position]]; float2 on; float2 size [[flat]]; float px [[flat]]; float4 man [[flat]]; };
vertex Shade trooperShadeVertex(const device Soldier* men [[buffer(0)]], constant Look& v [[buffer(1)]], constant Post* posts [[buffer(3)]], constant Drill* drills [[buffer(4)]], constant float2& seen_ [[buffer(6)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Soldier a = men[i];
    if (!(a.mood & LIVING) || posts[a.unit].flags & (PHANTOM | ABOARD)) return { float4(0, 0, -9, 1), 0, 0, 0 };
    constant Drill& drill = drills[kindOf(a.mood)];
    const uint arm = drill.dress == 0 ? drill.arm : DRESSES[drill.dress].mount > 0 ? HORSE : RIFLES;
    if (drills[kindOf(a.mood)].long_ > 0) return { float4(0, 0, -9, 1), 0, 0, 0 };
    const float px = pixelsPerUnit(v), wide = (FED ? seen_.x : 1.0) * (arm == HORSE ? 1.5 : arm == GUNS ? 1.4 : FED && seen_.x > 1.4 ? 0.48 : 0.72);
    const float3 rand_ = rand3(uint3(a.unit, a.rank, 3));
    const float pace = length(a.step) * 30;
    float2 falls = shadowOf(v) * (FED ? seen_.x : 1.0) * TROOPS[arm].high * (drill.low < 1 && length_squared(a.speed) < 36 ? 0.3 : 1.0), along = SUNWARD, side = float2(-along.y, along.x);
    const float2 own = arm == GUNS ? float2(0.5) : rand_.xy;
    // The shadow of a man who is near is a man's: legs, shoulders and a head, as long as he stands high. `man`: units to a metre of his; how he holds himself; how far his
    // feet are apart, and how broad his shoulders are, seen from where the sun is.
    float4 man = 0;
    float reach = wide + 0.6 / px;
    if (FED && seen_.y >= 0) {
        const float2 faces = pace > 3 ? a.step * 30 / pace : posts[a.unit].face;
        const float3 gait = gaitOf(a, a.at - a.step * (1 - v.part), normalize(faces + 0.12 * (rand_.yz - 0.5)), pace, drill, rand_, px * seen_.x);
        if (gait.y >= 0) {
            const float square = abs(dot(faces, along));
            man = float4(MAN * seen_.x, gait.y, 0.02 + abs(gait.x) * (1 - square), mix(0.14, 0.27, square));
            falls = shadowOf(v) * man.x * (gait.y > 1.5 ? 0.3 : gait.y > 0.5 ? 1.1 : 1.76);
            reach = 0.5 * man.x + 0.6 / px;
        }
    }
    const float long_ = length(falls);
    const float2 on = float2(corner & 2 ? long_ + reach : -reach, corner & 1 ? reach : -reach);
    return { float4(onScreen(a.at - a.step * (1 - v.part) + strayOf(a.at, own, v, seen_) + along * on.x + side * on.y, v), 0, 1), on, float2(long_, wide), px, man };
}
static inline float manShade(Shade in) {
        // h: how high on him the light was stopped that would have come here, of his height; y: how far from his middle, in metres.
        const float h = in.on.x / in.size.x, y = abs(in.on.y) / in.man.x, tall = in.man.y > 1.5 ? 0.3 : in.man.y > 0.5 ? 1.1 : 1.76;
        float d;
        if (in.man.y > 1.5) d = length(float2(max(abs(h - 0.5) - 0.5, 0.0) * in.size.x / in.man.x, y)) - 0.24;
        else {
            const float hips = in.man.y > 0.5 ? 0.12 : 0.47, neck = in.man.y > 0.5 ? 0.74 : 0.83, mid = in.man.y > 0.5 ? 0.87 : 0.92;
            const float t = saturate(h / hips), legs = abs(y - 0.075 - in.man.z * (1 - t)) - 0.068, trunk = y - mix(0.15, in.man.w, smoothstep(hips, neck - 0.1, h)), head = length(float2(y, (h - mid) * tall)) - 0.125;
            d = h < 0 ? 9.0 : min(h < hips ? legs : h < neck ? trunk : h < mid ? y - 0.07 : 9.0, head);
        }
        return saturate(0.5 - d * in.man.x * in.px);
}
fragment float4 trooperShadeFragment(Shade in [[stage_in]]) {
    if (FED && in.man.x > 0) return manShade(in);
    const float x = saturate(in.on.x / in.size.x), wide = in.size.y * mix(1.0, 0.62, smoothstep(0.75, 0.95, x));
    return saturate((wide - length(float2(in.on.x - clamp(in.on.x, 0.0, in.size.x), in.on.y))) * in.px + 0.5);
}

// The fallen lie as they fell, in the cloth they wore, and cool within a minute or two.
vertex Trooper fallenVertex(const device Grave* graves [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint i [[vertex_id]]) {
    const Grave g = graves[i];
    const float3 u = rand3(uint3(i, g.born, 2));
    const float age = since(g.born, v) - u.z / v.rate, px = pixelsPerUnit(v);
    if (age < 0) return noTrooper();
    return { float4(onScreen(g.at, v), 0, 1), 2 * (2.3 * px + 1), 2.3 + 1 / px, turned(6.2831853 * u.y), mix(coatOf(v, inkOf(g.side, inks)), float3(0.06, 0.05, 0.04), 0.5) * (0.42 + 0.22 * u.x), u, float2(age, 0), px, 9, 1, 0 };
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
