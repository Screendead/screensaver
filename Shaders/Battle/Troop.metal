// Men as a camera sees them from straight above, by day and by their warmth: the shoulders in their side's cloth, a hat, a weapon, and their shadow on the ground.
// Board.metal's soldierVertex draws the same men on the strategist's map. Before and after the age of powder they are dressed by DRESSES:
// each body is made of ovals and bars in units (0.4 m), x along the way the man looks and y across it.

// Half as long and half as wide: the body; what he rides, or 0; how high he and what he rides stand, in units, which is what his shadow goes by.
struct Bulk { float2 body, mount; float high; };
constant Bulk TROOPS[6] = { { float2(0.46, 0.80), 0, 4.4 }, { float2(0.46, 0.80), 0, 4.4 }, { float2(0.46, 0.80), float2(2.5, 0.72), 6.0 }, { float2(2.4, 0.42), float2(0.9, 1.5), 3.0 },
                            { float2(0.46, 0.78), 0, 4.2 }, { float2(0.46, 0.76), 0, 4.0 } };

struct Trooper { float4 at [[position]]; float box [[point_size]]; float reach [[flat]]; float2 along [[flat]]; float3 cloth [[flat]]; float3 own [[flat]]; float2 fire [[flat]]; float px [[flat]]; uint arm [[flat]]; float solid [[flat]]; uint dress [[flat]]; float lies [[flat]]; float3 gait [[flat]]; };
static inline Trooper noTrooper() { return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }; }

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
// How he holds himself. x: how far his feet are apart as he goes, in metres; y: 0 up, 1 on one knee, 2 flat on the ground, less than nothing if he is too small for any of it;
// z: how much he runs.
static inline float3 gaitOf(Seen s, constant Drill& d, float3 own, float px) {
    if (!FED || d.dress < 10 || DRESSES[d.dress].mount > 0 || px < 4) return float3(0, -1, 0);
    // Down by way of one knee, and up again the same way.
    if (s.pace < 7 && d.low < 1 && !(s.man.mood & BROKEN)) return float3(0, s.pace > 5 || (own.z < 0.42 && d.dress != 11) ? 1 : 2, 0);
    const float run = smoothstep(8.0, 14.0, s.pace);
    return float3((0.2 + 0.13 * run) * smoothstep(1.5, 6.0, s.pace) * sin(s.gone * 0.4 * 4.4), 0, run);
}
// The shells of an illusion have nobody inside them.
static inline bool hollow(Soldier a, constant Post& p) {
    if (p.flags & ABOARD) return true;
    if (!(p.flags & PHANTOM)) return false;
    const Row w = rowOf(a.rank, p);
    const uint file = a.rank - w.start;
    return w.row > 0 && (p.shape == RING || (file > 0 && file + 1 < w.full && w.start + w.full < p.men * (1 - lostOf(p.orders))));
}

// `seen_`: how many times his true size a man is drawn, where there are few and the camera would lose them; and how ragged the ranks stand, 1 as drilled men do, less than nothing to
// draw only the fire at their muzzles.
vertex Trooper trooperVertex(const device Soldier* men [[buffer(0)]], const device Guise* guises [[buffer(1)]], const device uint* roll [[buffer(2)]], constant Look& v [[buffer(3)]],
                             constant float4* inks [[buffer(4)]], constant Post* posts [[buffer(5)]], constant Drill* drills [[buffer(6)]], constant float2& seen_ [[buffer(7)]], uint k [[vertex_id]]) {
    const Seen s = seenMan(k, men, guises, roll, posts, v);
    if (!s.there) return noTrooper();
    const Soldier a = s.man;
    constant Post& p = posts[a.unit];
    if (hollow(a, p)) return noTrooper();
    constant Drill& drill = drills[kindOf(a.mood)];
    if (drill.long_ > 0) return noTrooper();
    const uint dress = drill.dress, arm = armOf(drill), flash = flashOf(a.mood);
    const float3 own = ownOf(a);
    const float px = pixelsPerUnit(v) * seen_.x, ago = flash ? ((flash > 8 ? 12.0 : 4.0) - flash + v.part - s.moment) / v.rate : -1;
    float2 at = s.at, along = s.looks;
    // No rank is as straight as a map has it, nobody stands quite still, and no two look quite the same way.
    if (arm != GUNS) { at += strayOf(s.at, own.xy, v, seen_); along = normalize(along + (FED && dress >= 10 && px >= 4 ? 0.15 : 0.35) * (own.yz - 0.5)); }
    // Who strikes throws himself at his man.
    if (ago >= 0 && ago < 0.3 && flash <= 8) at += s.looks * 0.9 * sin(M_PI_F * ago / 0.3);
    float3 gait = gaitOf(s, drill, own, px);
    // Where the thermal sight draws men larger, because they are few, it has them brighter too, and more of their side's colour: gait.z says by how much.
    if (!FED && seen_.x > 1) gait.z = saturate((seen_.x - 1) / 0.7);
    const bool fires = ago >= 0 && ago < 0.075 && flash > 8 && !quiet(drill);
    // Of whoever is under a roof the camera sees the fire at his muzzle and nothing else.
    if (FED && seen_.y < 0 && !fires) return noTrooper();
    // Who has learnt to lie down does so wherever he stops.
    const float lies = drill.low < 1 && !(a.mood & BROKEN) ? 1 - smoothstep(3, 9, s.pace) : 0;
    const float reach = gait.y >= 0 ? 4.4 + (fires ? 1.6 : 0.0) : dress && arm != HORSE ? (px > 1.5 ? 2.9 : 1.5) + (fires ? 2.0 : 0.0) : (arm == HORSE ? 2.7 : arm == GUNS ? 3.6 : px > 3 ? 2.4 : 1.0) + (fires ? 2.0 : 0.0);
    return { float4(onScreen(at, v), 0, 1), 2 * (reach * px + 1), reach + 1 / px, along, coatOf(v, inkOf(p.colours, inks)) * (FED ? 0.55 + 0.9 * own.x : 0.80 + 0.4 * own.x), own,
             float2(fires ? 1 - ago / 0.075 : 0, arm == GUNS ? s.pike : 0), px, arm, FED && seen_.y < 0 ? 0.0 : p.flags & PHANTOM ? 0.45 : 1.0, dress, lies, gait };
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
        const float3 dye = FED ? in.cloth : mix(float3(dot(in.cloth, float3(0.33))), in.cloth, 0.80) * 0.62, dyed = mix(w.coat * (0.7 + 0.6 * in.own.y), dye, FED ? max(w.cloth, 0.6) : w.cloth);
        // From a height a hat is a speck of light or dark on its man, and not half of him.
        const float3 hat = FED ? mix(w.metal, dye, 0.7) : w.metal;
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
        LAY(ovalOf(q - float2(0.06 + 0.85 * in.lies, 0), near ? w.hat * 0.74 : w.hat, px), hat * (0.85 + 0.3 * in.own.z) * (near ? 1.7 : 1.0), in.dress >= 10 ? 0.66 : 0.74);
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
        LAY(ovalOf(q - float2(0.06, 0), 0.34, px), FED ? in.cloth * 0.55 : in.arm == RANGERS ? float3(0.05, 0.055, 0.03) : float3(0.030, 0.028, 0.028), 0.80);
    }
    #undef LAY
    // On a roof the sun is on him, whatever the street below lies in (Entry.metal).
    const float3 l = FED && in.lies < 0 ? float3(1, 0, 0) : lie.read(uint2(in.at.xy)).rgb;
    // A low sun is on one shoulder, and the other is all but black: so a man in drab is found on pale ground and on dark.
    if (FED && in.dress >= 10) skin *= in.gait.y >= 0 ? mix(0.30, 2.3, smoothstep(-0.9, 0.9, -dot(o, SUNWARD))) : mix(0.18, 2.6, smoothstep(-0.40, 0.55, -dot(o, SUNWARD)));
    // To a thermal camera one man is like another: he is given a breath of his side's colour.
    float3 c = v.optic == THERMAL ? heatOf(warm * (1 + 0.5 * in.gait.z)) * mix(float3(1), in.cloth / max(max(in.cloth.r, max(in.cloth.g, in.cloth.b)), 1e-3), 0.21 + 0.2 * in.gait.z) : skin * (skylight(v) + sunlight(v) * l.r * (0.35 + 0.65 * flatOf(v)));
    if (in.solid < 1 && v.optic == THERMAL) c *= 0.25;
    a *= in.solid * (1 - 0.92 * l.g);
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

// The spears, pikes and lances of those who have them, in their hands: levelled by the first ranks when there is an enemy to level them at, upright otherwise, and then hardly seen from
// above. Board.metal's poleVertex draws them on the strategist's map.
vertex Stroke pikeVertex(const device Soldier* men [[buffer(0)]], const device Guise* guises [[buffer(1)]], const device uint* roll [[buffer(2)]], constant Look& v [[buffer(3)]],
                         constant float4* inks [[buffer(4)]], constant Post* posts [[buffer(5)]], constant Drill* drills [[buffer(6)]], constant float2& seen_ [[buffer(7)]], constant float2* stir [[buffer(8)]],
                         uint corner [[vertex_id]], uint k [[instance_id]]) {
    const Seen s = seenMan(k, men, guises, roll, posts, v);
    if (!s.there || s.pike <= 0.02) return noStroke();
    const Soldier a = s.man;
    constant Drill& kind = drills[kindOf(a.mood)];
    if (kind.pole <= 0) return noStroke();
    const float3 own = ownOf(a);
    const float down = smoothstep(0.75, 1.0, v.dawn) * (1 - smoothstep(0.0, 0.3, v.dusk)) * smoothstep(0.1 + 0.15 * own.x, 0.4 + 0.15 * own.x, stir[a.unit].x) * s.pike;
    if (down <= 0.02) return noStroke();
    const float2 way = normalize(s.looks + 0.2 * (own.yz - 0.5)), at = s.at + strayOf(s.at, own.xy, v, seen_) + float2(-way.y, way.x) * 0.5;
    return strokeAt(at - way * kind.pole * 0.12, at + way * kind.pole * 0.88 * down, v.line * 0.26, v.line * 0.26, seen(v, 0, float3(0.11, 0.075, 0.04) * daylight(v, 0.8), 0.15), corner, v);
}

// Each unit's colours, for the satellite: over the heads of the men in the middle of its front.
struct Flag { float4 at [[position]]; float box [[point_size]]; float reach [[flat]]; float2 flies [[flat]]; float3 cloth [[flat]]; float own [[flat]]; float px [[flat]]; float solid [[flat]]; };
vertex Flag flagVertex(const device Colours* colours [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant Post* posts [[buffer(3)]], constant float2& wind [[buffer(4)]],
                       constant float2& seen_ [[buffer(5)]], uint u [[vertex_id]]) {
    const Colours c = colours[u];
    constant Post& p = posts[u];
    if (c.n == 0 || v.n - c.n > STANDS || p.flags & ABOARD) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0, 0 };
    const float2 at = mix(c.was, c.at, v.part);
    const float px = pixelsPerUnit(v) * seen_.x, reach = 7.5, own = rand3(uint3(u, 7, 3)).x;
    return { float4(onScreen(at + strayOf(at, 0.5, v, seen_), v), 0, 1), 2 * (reach * px + 1), reach + 1 / px, wind / max(length(wind), 1e-3), coatOf(v, inkOf(p.colours, inks)) * (0.55 + 0.9 * own), own, px, p.flags & PHANTOM ? 0.45 : 1.0 };
}
fragment float4 flagFragment(Flag in [[stage_in]], constant Look& v [[buffer(0)]], texture2d<float> lie [[texture(7)]], float2 p [[point_coord]]) {
    // It streams from its staff, and the folds run down it.
    const float2 o = (p - 0.5) * 2 * in.reach;
    const float px = in.px, s = dot(o, in.flies) - 0.2, t = dot(o, float2(-in.flies.y, in.flies.x)), beat = s * 1.7 - v.time * 8 + in.own * 30, wave = 0.34 * sin(beat) * saturate(s * 0.4);
    const float a = in.solid * saturate(s * px + 0.5) * saturate((5.6 - s) * px + 0.5) * saturate((1.7 - abs(t - wave)) * px + 0.5);
    const float3 skin = mix(in.cloth * 1.1, float3(0.30), step(s, 1.2)) * (0.86 + 0.2 * cos(beat));
    return float4(skin * (skylight(v) + sunlight(v) * lie.read(uint2(in.at.xy)).r * (0.35 + 0.65 * flatOf(v))), 1) * a;
}

// Every man's shadow, from his feet to that of his hat.
struct Shade { float4 at [[position]]; float2 on; float2 size [[flat]]; float px [[flat]]; float4 man [[flat]]; };
vertex Shade trooperShadeVertex(const device Soldier* men [[buffer(0)]], const device Guise* guises [[buffer(1)]], const device uint* roll [[buffer(2)]], constant Look& v [[buffer(3)]],
                                constant Post* posts [[buffer(5)]], constant Drill* drills [[buffer(6)]], constant float2& seen_ [[buffer(7)]], uint corner [[vertex_id]], uint k [[instance_id]]) {
    const Shade none = { float4(0, 0, -9, 1), 0, 0, 0 };
    const Seen s = seenMan(k, men, guises, roll, posts, v);
    if (!s.there) return none;
    const Soldier a = s.man;
    constant Drill& drill = drills[kindOf(a.mood)];
    if (posts[a.unit].flags & (PHANTOM | ABOARD) || drill.long_ > 0) return none;
    const uint arm = armOf(drill);
    const float px = pixelsPerUnit(v), wide = (FED ? seen_.x : 1.0) * (arm == HORSE ? 1.5 : arm == GUNS ? 1.4 : FED && seen_.x > 1.4 ? 0.48 : 0.72);
    const float3 own = ownOf(a);
    const float2 along = SUNWARD, side = float2(-along.y, along.x);
    // From high up what is seen of men is their coats, and not what lies beside them: no shadow of theirs is longer than they are.
    float2 falls = (FED ? SUNWARD * min(length(shadowOf(v)), 0.75) : shadowOf(v) * 1.0) * TROOPS[arm].high * (drill.low < 1 ? mix(0.3, 1.0, smoothstep(3.0, 9.0, s.pace)) : 1.0);
    // The shadow of a man who is near is a man's: legs, shoulders and a head, as long as he stands high. `man`: units to a metre of his; how he holds himself; how far his
    // feet are apart, and how broad his shoulders are, seen from where the sun is.
    float4 man = 0;
    float reach = wide + 0.6 / px;
    if (FED && seen_.y >= 0) {
        const float3 gait = gaitOf(s, drill, own, px * seen_.x);
        if (gait.y >= 0) {
            const float square = abs(dot(s.looks, along));
            man = float4(MAN * seen_.x, gait.y, 0.02 + abs(gait.x) * (1 - square), mix(0.14, 0.27, square));
            falls = shadowOf(v) * man.x * (gait.y > 1.5 ? 0.3 : gait.y > 0.5 ? 1.1 : 1.76);
            reach = 0.5 * man.x + 0.6 / px;
        }
    }
    const float long_ = length(falls);
    const float2 on = float2(corner & 2 ? long_ + reach : -reach, corner & 1 ? reach : -reach), at = s.at + (arm == GUNS ? 0 : strayOf(s.at, own.xy, v, seen_));
    return { float4(onScreen(at + along * on.x + side * on.y, v), 0, 1), on, float2(long_, wide), px, man };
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
    return (FED ? 0.8 : 1.0) * saturate((wide - length(float2(in.on.x - clamp(in.on.x, 0.0, in.size.x), in.on.y))) * in.px + 0.5);
}

// How much there is to be seen of one who fell so many seconds ago: he is seen to fall, and then no more until it is over (toll, 0 to 1: Fight.toll).
static inline float lies(float age, float toll, float own) { return max(saturate((1.6 - age) / 0.9), saturate(toll * 1.7 - 0.7 * own)); }
// The fallen lie as they fell, in the cloth they wore, and cool within a minute or two.
vertex Trooper fallenVertex(const device Grave* graves [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], const device Burst* bursts [[buffer(3)]], constant uint& most [[buffer(4)]],
                            constant float& toll [[buffer(5)]], uint i [[vertex_id]]) {
    const Grave g = graves[i];
    const float3 u = rand3(uint3(i, g.born, 2));
    // Until his moment comes he is among the living (seenMan).
    const float age = since(g.born, v) - (g.born == v.n ? fallsAt(g.at, g.born, bursts, most) / v.rate : 0), px = pixelsPerUnit(v);
    const float there = lies(age, toll, u.x);
    if (age < 0 || there <= 0) return noTrooper();
    return { float4(onScreen(g.at + (FED ? strayOf(g.at, 0.5, v, 1) : float2(0)), v), 0, 1), 2 * (2.3 * px + 1), 2.3 + 1 / px, turned(6.2831853 * u.y), mix(coatOf(v, inkOf(g.side, inks)), float3(0.06, 0.05, 0.04), 0.5) * (0.42 + 0.22 * u.x), u, float2(age, there), px, 9, 1 };
}
fragment float4 fallenFragment(Trooper in [[stage_in]], constant Look& v [[buffer(0)]], texture2d<float> lie [[texture(7)]], float2 p [[point_coord]]) {
    const float2 o = (p - 0.5) * 2 * in.reach, q = float2(dot(o, in.along), dot(o, float2(-in.along.y, in.along.x)));
    const float body = max(ovalOf(q - float2(0.4, 0), float2(0.75, 0.48), in.px), 0.85 * barOf(q + float2(0.95, 0.16 * (in.own.x - 0.5)), float2(0.85, 0.27), in.px)), head = ovalOf(q - float2(1.35, 0.2 * (in.own.z - 0.5)), 0.30, in.px), a = max(body, head);
    const float3 l = lie.read(uint2(in.at.xy)).rgb;
    // As warm as the ground, in the end.
    const float ground_ = v.sun > 0 ? 0.22 : 0.10, warm = mix(ground_, 0.58, exp(-in.fire.x / 45));
    const float3 skin = mix(in.cloth, float3(0.09, 0.06, 0.045), head);
    const float on = in.fire.y * a * (1 - 0.92 * l.g) * (l.b > 0 ? 0.45 : 1.0) * (v.optic == THERMAL ? saturate(exp(-in.fire.x / 60) * 3) : 1);
    return float4((v.optic == THERMAL ? heatOf(warm) : skin * (skylight(v) + sunlight(v) * l.r * flatOf(v))) * on, on);
}
