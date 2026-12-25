// A raid: a place of rooms seen from straight above with the roofs off, the few people in it, and what its leader has drawn over it.
// Everything is worked out on the CPU (Sources/StrataCore/Raid); these only draw. A unit is a metre.

// What every shader of a raid is told beside the look (RaidEasel.View).
struct RaidView {
    float2 size;        // the place, in metres
    float survey;       // how far the survey has got with drawing the plan, 0 to 1
    float power;        // 1 while the mains are on
    uint goal;          // the room it is all about, counted from 1; 0 if it stands in the open
    float2 prize;       // where what the team has come for is
};
// A stroke of the plan, or of what is drawn over it. 32 bytes.
struct RaidLine { float2 a, b; float found, born; uint kind, ink; };
// Somebody. 48 bytes.
struct RaidMan { float2 at, face; float stride, fired, lit, notice; uint side, element, pose, flags; };
// A corner of something hatched: where, how far from where the hatching starts, and its light. 32 bytes.
struct RaidPoint { float2 at, uv; float4 ink; };
// Something left behind: a hand's warmth on a door, the breath of a flashbang, what burns, a light stick. 32 bytes.
struct RaidTrace { float2 at; float age, size; uint kind, ink; float2 spare; };

constant uint R_WALL = 0, R_WINDOW = 1, R_FENCE = 2, R_LOW = 3, R_KERB = 4, R_PROP = 5, R_RAIL = 6, R_SHORE = 7, R_CONTOUR = 8, R_LAMP = 9, R_TREE = 10, R_DOOR = 11, R_ROUTE = 12, R_ROUND = 13, R_CHALK = 14, R_SHOT = 15;
constant uint POSE_UP = 0, POSE_CROUCH = 1, POSE_DOWN = 2, POSE_ASLEEP = 3, POSE_YIELDS = 4, POSE_SITS = 5, POSE_PRONE = 6;
constant uint MAN_ARMED = 1, MAN_UNKNOWN = 2, MAN_TOLD = 4, MAN_TEAM = 8;
// The elements' colours, by which the leader calls them: red, blue, gold, green, grey, violet, rose, white.
constant float3 ELEMENT[8] = { float3(1, 0.06, 0.1), float3(0.1, 0.42, 1), float3(1, 0.72, 0.04), float3(0.1, 1, 0.3), float3(0.55, 0.6, 0.65), float3(0.6, 0.2, 1), float3(1, 0.35, 0.6), float3(0.9, 0.95, 1) };
static inline float3 raidInk(uint ink, constant float4* inks) { return ink < 8 ? ELEMENT[ink] : ink == 10 ? float3(0.85, 0.9, 1) : inks[ink - 8].rgb; }
// The light comes up on a raid and goes from it all at once: what a plan is drawn in has nothing to burn down.
// A photograph and a picture by warmth are brought up and taken away by the camera itself (Feed.metal).
static inline float raidFade(constant Look& v) { return v.optic == STRATEGIC ? smoothstep(0.0, 1.0, v.dawn) * (1 - smoothstep(0.0, 0.9, v.dusk)) : 1.0; }
// What a lamp adds to the light of the night, close under it: the camera's exposure for the night makes a pool of it.
constant float3 RAID_LAMP = float3(1.0, 0.78, 0.5) * 0.12;

// Moonlight, for a camera: little comes from the sky, so that what the moon does not reach is all but black.
static inline float3 raidMoon(constant Look& v, float open) { return (skylight(v) * 0.22 + sunlight(v) * flatOf(v) * open * 1.35) * 0.45; }
// How high the houses are, for a camera: in metres.
constant float RAID_TALL = 3.8;
static inline bool roofedAt(float2 p, constant RaidView& r, texture2d<float> cells) { return all(p >= 0) && all(p < r.size) && cells.read(uint2(p)).g > 0; }

// The ground and the floors. On the strategist's map there is none: black, but for the room it is all about. From above, what each is made of under the
// lamps and the night; through the thermal sight, how warm each keeps.
static inline float raidGrain(float2 p, uint seed) { return unit(pcg3(uint3(uint(p.x), uint(p.y), seed)).x); }
fragment float4 raidGroundFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant RaidView& r [[buffer(1)]], texture2d<float> cells [[texture(0)]], texture2d<float> glow [[texture(1)]],
                                   texture2d<float> shore [[texture(2)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    if (v.optic == STRATEGIC || at.x < 0 || at.y < 0 || at.x >= r.size.x || at.y >= r.size.y) return float4(0, 0, 0, 1);
    float4 c = cells.read(uint2(at));
    if (FED && c.g == 0) {
        // Out of doors sand, grass and scrub wear into one another, with no steps between. What was laid by hand keeps its edge, a little broken.
        #define GROWN(c) (c.g == 0 && uint(c.r * 255 + 0.5) < 3)
        const float2 bit = 0.22 * (float2(lattice(at * 3.3, 36), lattice(at * 3.3, 37)) - 0.5), far = at + bit + 5.0 * (float2(lattice(at * 0.13, 34), lattice(at * 0.13, 35)) - 0.5) + 2.0 * (float2(lattice(at * 0.47, 38), lattice(at * 0.47, 39)) - 0.5);
        const float2 off = GROWN(c) ? far : at + bit;
        if (all(off >= 0) && all(off < r.size)) { const float4 o = cells.read(uint2(off)); if (o.g == 0 && GROWN(o) == GROWN(c)) c.r = o.r; }
        #undef GROWN
    }
    uint kind = uint(c.r * 255 + 0.5);
    const uint stands = uint(c.b * 255 + 0.5);
    const float2 f = fract(at);
    // Water ends between the cells, not along their edges: what is dry in a cell of water is the ground of the cell beside it.
    bool wet = shore.sample(ground, at / r.size).r > 0.5;
    float surf = 0;
    if (FED) {
        // A coast does not go in steps: the water's edge as the sea has worn it, and a line of foam along it.
        const float2 bent = at + 3.5 * (float2(lattice(at * 0.11, 51), lattice(at * 0.11, 52)) - 0.5) + 1.2 * (float2(lattice(at * 0.45, 53), lattice(at * 0.45, 54)) - 0.5);
        float much = 0;
        for (int k = 0; k < 8; k++) much += shore.sample(ground, (bent + turned(0.7854 * k) * (k & 1 ? 5.5 : 3.0)) / r.size).r / 8;
        wet = much > 0.5;
        surf = smoothstep(0.50, 0.56, much) * smoothstep(0.68, 0.58, much) * (0.4 + 0.6 * lattice(at * 0.9, 55));
    }
    if (wet && c.g == 0) kind = 6;
    else if (!wet && kind == 6) {
        const float2 to = float2(f.x > 0.5 ? 1 : -1, f.y > 0.5 ? 1 : -1);
        const float2 next[3] = { float2(to.x, 0), float2(0, to.y), to };
        for (int k = 0; k < 3 && kind == 6; k++) kind = uint(cells.read(uint2(clamp(at + next[k], float2(0), r.size - 1))).r * 255 + 0.5);
        if (kind == 6) kind = 0;
    }
    const float fine = FED ? lattice(at * 7, 3) * 0.6 + lattice(at * 17, 4) * 0.4 : raidGrain(at * 9, 3), coarse = lattice(at * 0.35, 5), lamp = glow.sample(ground, at / r.size).r * r.power;
    float3 skin;
    float warmth;
    switch (kind) {
        case 0: skin = float3(0.40, 0.33, 0.23) * (0.8 + 0.25 * coarse + 0.1 * fine); warmth = 0.13; break;                                             // sand
        case 1: skin = float3(0.09, 0.15, 0.05) * (0.7 + 0.5 * coarse + 0.25 * fine); warmth = 0.09; break;                                             // grass
        case 2: skin = mix(float3(0.20, 0.18, 0.12), float3(0.11, 0.14, 0.07), smoothstep(0.35, 0.7, FED ? 0.45 * lattice(at * 0.13, 7) + 0.30 * lattice(at * 0.7, 8) + 0.25 * lattice(at * 2.3, 9) : lattice(at * 0.45, 7))) * (0.85 + 0.2 * fine); warmth = 0.10; break;   // scrub
        case 3: skin = float3(0.045, 0.045, 0.05) * (0.85 + 0.3 * fine); warmth = 0.17; break;                                                          // tarmac
        case 4: skin = float3(0.27, 0.27, 0.26) * (0.9 + 0.1 * fine) * (!FED && max(f.x, f.y) > 0.97 && fmod(floor(at.x) + floor(at.y), 4.0) < 1 ? 0.7 : 1.0); warmth = 0.15; break;  // concrete
        case 5: skin = float3(0.25, 0.23, 0.20) * (0.7 + 0.5 * fine); warmth = 0.12; break;                                                             // gravel
        case 6: skin = float3(0.012, 0.03, 0.05) * (0.8 + 0.6 * step(0.9, lattice(float2(at.x * 0.5, at.y * 2.2), 9))); warmth = 0.04; break;           // water
        case 7: skin = float3(0.20, 0.14, 0.08) * (fract(at.y * 5) < 0.08 ? 0.6 : 0.85 + 0.2 * raidGrain(float2(at.x * 0.4, at.y * 5), 4)); warmth = 0.13; break;  // a deck's planks
        case 8: skin = float3(0.30, 0.26, 0.21) * (fract(at.x * 4) < 0.06 ? 0.75 : 0.9 + 0.12 * raidGrain(float2(at.x * 4, at.y * 0.5), 6)); warmth = 0.2; break;  // boards indoors
        case 9: skin = float3(0.38, 0.38, 0.36) * (FED || fmod(floor(at.x * 2) + floor(at.y * 2), 2.0) < 1 ? 1.0 : 0.82); warmth = 0.18; break;               // tiles
        default: skin = float3(0.15, 0.13, 0.11) * (0.7 + 0.5 * fine) * (fract(at.x * 1.6) < 0.25 ? 0.75 : 1.0); warmth = 0.14; break;                  // the bed of a railway
    }
    if (FED && surf > 0 && c.g == 0) skin = mix(skin, float3(0.5, 0.52, 0.52), surf * 0.7);
    // Out of doors nothing is of one piece: patches of every size, down to the tuft and the stone.
    if (FED && kind < 6) skin *= 0.35 + 0.45 * lattice(at * 0.09, 31) + 0.40 * lattice(at * 0.6, 32) + 0.45 * lattice(at * 2.7, 33);
    // What stands there, seen on its top: a crate, a bed, a shelf.
    if (FED && stands == 1 && c.g == 0) {
        // Crates in the open: no two stacked alike, one under a tarpaulin, each smaller than its place.
        const float3 u = rand3(uint3(uint2(at), 41));
        const float2 e = abs(f - 0.5 - 0.1 * (u.xy - 0.5));
        if (max(e.x, e.y) < 0.24 + 0.16 * u.z) { skin = (u.x < 0.3 ? float3(0.10, 0.12, 0.08) : float3(0.24, 0.19, 0.13) * (0.5 + 0.7 * u.y)) * (0.85 + 0.25 * fine); warmth = 0.13; }
    } else if (stands > 0 && !(FED && stands > 1)) { skin = (stands > 1 ? float3(0.15, 0.16, 0.15) : float3(0.24, 0.19, 0.13)) * (0.85 + 0.25 * fine); warmth = 0.13; }
    // The houses keep the moon off what lies behind them; and out of reach of the lamps a camera sees next to nothing.
    float open = 1;
    if (FED) { const float2 cast = shadowOf(v) * RAID_TALL; for (int k = 1; k <= 40; k++) { const float2 q = at - cast * (float(k) - 0.5) / 40; if (roofedAt(q, r, cells)) { open = 0; break; } } }
    const float3 light = FED ? raidMoon(v, open) + RAID_LAMP * 1.2 * pow(lamp, 1.7) : daylight(v, flatOf(v)) + RAID_LAMP * lamp;
    return float4((v.optic == THERMAL ? felt(v, skin * daylight(v, 0.6), (c.g > 0 ? 1.25 : 2.0) * warmth) : seen(v, float3(0), skin * light, warmth)) * raidFade(v), 1);
}

// Strokes: walls as fine double lines, and the rest each in its own hand. As a stroke of the Cinders, but that it knows how far along it is, for dots and dashes.
struct RaidStroke { float4 at [[position]]; float across; float along; float half_ [[flat]]; float2 dash [[flat]]; float4 ink [[flat]]; };
static inline RaidStroke noRaidStroke() { return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0 }; }
// From a to b, `wide` pixels across, pushed `aside` pixels to its left. dash: the length of a dash and a gap together, and of the dash, in pixels; 0 for none.
static inline RaidStroke raidStroke(float2 a, float2 b, float wide, float aside, float2 dash, float3 ink, uint corner, constant Look& v) {
    const float2 px = v.out / v.span;
    float2 along = (b - a) * px;
    const float far = length(along);
    along = far > 0.01 ? along / far : float2(1, 0);
    const float drawn = max(wide, 1.0), reach = drawn * 0.5 + 1, side = corner & 1 ? 1 : -1;
    const float2 across = float2(-along.y, along.x), p = (corner & 2 ? b : a) + (across * (side * reach + aside) + along * (corner & 2 ? 0.5 : -0.5)) / px;
    return { float4(onScreen(p, v), 0, 1), side * reach, corner & 2 ? far : 0.0, drawn * 0.5, dash, float4(ink, wide / drawn) };
}
fragment float4 raidStrokeFragment(RaidStroke in [[stage_in]]) {
    float a = in.ink.a * saturate(in.half_ + 0.5 - abs(in.across));
    if (in.dash.x > 0) a *= saturate(in.dash.y * 0.5 + 0.5 - abs(fmod(in.along, in.dash.x) - in.dash.x * 0.5));
    return float4(in.ink.rgb * a, a);
}
vertex RaidStroke raidLineVertex(const device RaidLine* lines [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant RaidView& r [[buffer(3)]],
                                 texture2d<float> glow [[texture(0)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const RaidLine l = lines[i / 2];
    const bool twin = i & 1, map = v.optic == STRATEGIC;
    const float px = pixelsPerUnit(v), age = since(uint(l.born), v);
    float2 a = l.a, b = l.b, dash = 0;
    float wide = v.line * 0.8, aside = 0, warmth = 0.3;
    // The light where it lies, for a photograph of it; what is only drawn on the picture, a way in or a mark, is `marked`.
    const float3 sun = daylight(v, flatOf(v)) + RAID_LAMP * glow.sample(ground, (l.a + l.b) / 2 / r.size, level(0)).r * r.power;
    bool chart = false;
    // For a camera a fence or a low wall stands so many metres and throws a shadow: its twin stroke is that shadow, lying beside it as far as the moon throws it.
    float stands = 0;
    float fade = raidFade(v);
    float3 ink = float3(0.16, 0.34, 0.6), skin = float3(0.3) * sun;
    // The survey draws the plan a stroke at a time, its pen white hot; a photograph has it all from the first.
    float t = map && l.found >= 0 && l.kind <= R_DOOR ? saturate((r.survey - l.found) / 0.03) : 1;
    switch (l.kind) {
        case R_WALL: ink = float3(0.30, 0.62, 1.0) * 0.56; aside = (twin ? 0.11 : -0.11) * px; if (!map) { if (twin) t = 0; aside = 0; wide = max(0.26 * px, 1.0); skin = float3(0.36, 0.35, 0.33) * sun; warmth = 0.34; } if (FED) skin *= 0.5; break;
        case R_WINDOW: ink = float3(0.2, 0.9, 1.0) * 0.45; aside = (twin ? 0.07 : -0.07) * px; wide = v.line * 0.6; if (!map) { if (twin) t = 0; aside = 0; wide = max(0.12 * px, 1.0); skin = float3(0.10, 0.16, 0.2); warmth = 0.2; } if (FED) { const float2 mid = (a + b) / 2; a += leanOf(v, mid, 1.9); b += leanOf(v, mid, 1.9); wide = max(1.1 * length(leanOf(v, mid, 1.3)) * px, 1.2); skin = (float3(1.0, 0.74, 0.44) * 0.22 * min(l.found, 1.0) + float3(0.55, 0.47, 0.35) * max(l.found - 1, 0.0)) / exposureOf(v) + float3(0.02) * sun; } break;
        case R_FENCE: ink = float3(0.12, 0.3, 0.5) * 0.55; dash = float2(6, 3) * v.line; if (twin) t = 0; skin = float3(0.2) * sun; warmth = 0.24; wide = v.line * 0.6; if (FED) { dash = 0; stands = 2.2; } break;
        case R_LOW: ink = float3(0.14, 0.32, 0.55) * 0.55; if (twin) t = 0; if (!map) { wide = max(0.3 * px, 1.0); skin = float3(0.26, 0.25, 0.22) * sun; } if (FED) stands = 1.1; break;
        case R_KERB: ink = float3(0.05, 0.10, 0.18); if (twin || !map) t = 0; wide = v.line * 0.6; break;
        case R_PROP: ink = float3(0.10, 0.22, 0.4); if (twin || !map) t = 0; wide = v.line * 0.6; break;
        case R_RAIL: ink = float3(0.10, 0.2, 0.34); if (twin) t = 0; skin = float3(0.2, 0.19, 0.18) * sun; wide = v.line * 0.7; warmth = 0.3; break;
        case R_SHORE: ink = float3(0.02, 0.2, 0.7); if (twin || !map) t = 0; break;
        case R_CONTOUR: ink = float3(0.04, 0.08, 0.14); if (twin || !map) t = 0; break;
        case R_LAMP: ink = float3(1.0, 0.7, 0.2) * (0.25 + 1.2 * r.power); if (twin || FED) t = 0; skin = float3(1.0, 0.8, 0.5) * 2 * r.power / exposureOf(v); warmth = 0.3 + 0.6 * r.power; wide = v.line; break;
        case R_TREE: ink = float3(0.03, 0.2, 0.08); if (twin || !map) t = 0; break;
        // A door's leaf, where it is; and what it leaves of itself when it is blown in.
        case R_DOOR: ink = float3(0.5, 0.85, 1.0) * 0.55; if (twin) t = 0; wide = v.line * (map ? 1.0 : 0.0) + (map ? 0.0 : max(0.09 * px, 1.0)); skin = float3(0.24, 0.16, 0.09) * sun; warmth = 0.26; break;
        // The team's ways in, dashes that run towards the door; a guard's round, dotted; marks in chalk.
        case R_ROUTE: ink = raidInk(l.ink, inks) * 1.6; dash = float2(9, 5) * v.line; if (twin) t = 0; t *= saturate(age / 0.9); wide = v.line; chart = true; break;
        case R_ROUND: ink = raidInk(l.ink, inks) * 0.3; dash = float2(5, 1.4) * v.line; if (twin) t = 0; t *= saturate(age / 0.6); wide = v.line * 0.9; chart = true; break;
        case R_CHALK: ink = raidInk(l.ink, inks) * 1.5; if (twin) t = 0; t *= saturate(age / 0.4); wide = v.line * 0.9; chart = true; break;
        // A shot: a short streak that is gone before the eye has it.
        default: {
            const float far = distance(a, b), head = age * 340, tail = max(head - 9, 0.0);
            if (twin || head <= 0 || tail >= far) t = 0;
            const float2 d = (b - a) / max(far, 1e-3);
            b = a + d * min(head, far); a += d * tail;
            ink = mix(raidInk(l.ink, inks), float3(1, 0.9, 0.7), 0.4) * 3.6; skin = float3(1.6, 1.3, 0.8) / exposureOf(v); warmth = 1.3; wide = v.line * 0.9;
            // For a camera, tracer: a short dim dash on its way, never a ruled line.
            if (FED) { a = l.a + d * max(min(head, far) - 2.6, 0.0); skin = float3(0.85, 0.5, 0.2) / exposureOf(v); wide = v.line * 0.55; }
        }
    }
    if (stands > 0 && twin) {
        const float2 fall = shadowOf(v) * stands, way = normalize(b - a + 1e-4);
        // A fence of wire throws a line, a wall a band.
        a += fall * (stands > 2 ? 1.0 : 0.5); b += fall * (stands > 2 ? 1.0 : 0.5);
        wide = max((stands > 2 ? 0.28 : abs(dot(fall, float2(-way.y, way.x)))) * px, 1.0);
        skin = float3(0.003) * sun;
        t = 1;
    }
    // What the leader drew is drawn once and goes once: `found` is then the tick at which it begins to go.
    if (chart && l.found >= 0) fade *= saturate(1 - since(uint(l.found), v));
    // What the leader drew is on his map, and no camera sees it.
    if (t <= 0 || fade <= 0 || (FED && chart)) return noRaidStroke();
    if (t < 1) { b = mix(a, b, t); ink = mix(float3(4, 3.4, 2.4), ink, t * t); }
    return raidStroke(a, b, wide, aside, dash, (chart ? marked(v, ink) : seen(v, ink, skin, warmth)) * fade, corner, v);
}

// What is hatched: a guard's cone of sight, a marksman's arc, the room it is all about. Thin arcs a pace apart, or slanting lines.
struct RaidHatch { float4 at [[position]]; float2 uv; float4 ink [[flat]]; };
vertex RaidHatch raidHatchVertex(const device RaidPoint* points [[buffer(0)]], constant Look& v [[buffer(1)]], uint i [[vertex_id]]) {
    const RaidPoint p = points[i];
    return { float4(onScreen(p.at, v), 0, 1), p.uv, float4(marked(v, p.ink.rgb) * raidFade(v), p.ink.a) };
}
fragment float4 raidHatchFragment(RaidHatch in [[stage_in]], constant Look& v [[buffer(0)]]) {
    // ink.a: how far apart the lines are, in metres. uv.x is what they are counted along.
    const float px = pixelsPerUnit(v), x = in.uv.x / in.ink.a, d = abs(fract(x) - 0.5) * in.ink.a * px, a = saturate(v.line * 0.35 + 0.5 - d) * step(0.5, x);
    return float4(in.ink.rgb * a, a);
}

// People: shoulders, a head, what they carry, and feet that go. 6 to 20 pixels of each, so every part is a flat shape with a hard edge.
struct RaidBody { float4 at [[position]]; float2 p; float px [[flat]]; float stride [[flat]]; float fired [[flat]]; float notice [[flat]]; uint pose [[flat]]; uint flags [[flat]]; uint shade [[flat]];
                  float3 ink [[flat]]; float3 head [[flat]]; float3 skin [[flat]]; float lit [[flat]]; float fade [[flat]]; float time [[flat]]; };
// How many times life size a man is drawn: on the map he is what matters, and the largest thing but the walls.
static inline float raidGrown(constant Look& v) { return v.optic == STRATEGIC ? 2.25 : 1.5; }
vertex RaidBody raidManVertex(const device RaidMan* men [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant uint& shade [[buffer(3)]],
                              constant RaidView& r [[buffer(4)]], texture2d<float> glow [[texture(0)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const RaidMan m = men[i];
    // On a photograph a shadow first, thrown by the lamps' side of the night; elsewhere there is none.
    if (shade && (v.optic != SATELLITE || (!FED && m.lit < 0.05))) return { float4(0, 0, -9, 1) };
    // Of one who has fallen there is so much to be seen (RaidEasel), of all others all.
    const float fade = raidFade(v) * (m.pose == POSE_DOWN ? float((m.flags >> 8) & 255) / 255 : 1.0);
    const float2 q = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * 1.25, across = float2(-m.face.y, m.face.x);
    const float2 at = m.at + (shade ? float2(0.22, 0.3) * raidGrown(v) : float2(0)) + (m.face * q.x + across * q.y) * raidGrown(v);
    if (FED && shade) {
        // His shadow starts at his feet and runs away from the nearest lamp, or from the moon. One who lies has hardly any.
        const float2 uv = m.at / r.size, e = 1.2 / r.size;
        const float2 up = float2(glow.sample(ground, uv + float2(e.x, 0), level(0)).r - glow.sample(ground, uv - float2(e.x, 0), level(0)).r, glow.sample(ground, uv + float2(0, e.y), level(0)).r - glow.sample(ground, uv - float2(0, e.y), level(0)).r);
        const float2 dir = length(up) > 1e-4 ? -normalize(up) : SUNWARD;
        const bool lies = m.pose == POSE_DOWN || m.pose == POSE_ASLEEP || m.pose == POSE_PRONE;
        const float runs = m.pose == POSE_UP ? 2.1 : 1.2;
        const float2 p = lies ? q : float2((q.x + 1.25) / 2.5 * (runs + 0.7) - 0.35, q.y * 0.4);
        const float2 to = m.at + (lies ? dir * 0.2 + m.face * q.x + across * q.y : dir * p.x + float2(-dir.y, dir.x) * p.y) * raidGrown(v);
        return { float4(onScreen(to, v), 0, 1), p, pixelsPerUnit(v) * raidGrown(v), 0, lies ? 0 : runs, 0, m.pose, 0, shade, 0, 0, 0, m.lit, fade, v.time };
    }
    const float3 ink = m.side == 2 ? float3(0.8, 0.85, 0.9) : inks[m.side].rgb;
    const float3 cloth = m.side == 0 ? float3(0.022, 0.024, 0.026) : m.side == 1 ? float3(0.12, 0.11, 0.07) : float3(0.3, 0.26, 0.22);
    return { float4(onScreen(at, v), 0, 1), q, pixelsPerUnit(v) * raidGrown(v), m.stride, m.fired, m.notice, m.pose, m.flags, shade, ink, m.side == 0 && m.element < 8 ? ELEMENT[m.element] : ink, cloth, m.lit, fade, v.time };
}
fragment float4 raidManFragment(RaidBody in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float2 p = in.p;        // metres of his own: x the way he faces, y to his left
    const bool lies = in.pose == POSE_DOWN || in.pose == POSE_ASLEEP, low = in.pose == POSE_CROUCH || in.pose == POSE_SITS || in.pose == POSE_YIELDS;
    // His feet, one before and one behind as he goes; his body; his head; his weapon, on the right, or held up and away if he has given in.
    // One who lies behind his rifle is as long as one who has fallen, and as bright as one who stands.
    const bool flat = lies || in.pose == POSE_PRONE;
    const Limbs l = limbsOf(p, flat, low, flat ? 0.0 : 0.2 * sin(in.stride * 4.4));
    float feet = l.feet;
    const float body = l.body, head = l.head;
    float arm = in.flags & MAN_ARMED && !lies ? rifleOf(p, flat) : 9.0;
    if (in.pose == POSE_YIELDS) arm = min(length(p - float2(0.06, 0.36)), length(p - float2(0.06, -0.36))) - 0.07;
    if (flat) feet = 9;
    const float d = min(min(body, head), min(arm, feet));
    // A standing man's shadow: as wide as he is, his head at the end of it, and softer the further it is from his feet.
    if (FED && in.shade) {
        const float runs = in.fired, on = clamp(p.x, 0.0, max(runs - 0.35, 0.0)), wide = mix(0.17, 0.25, smoothstep(0.0, 0.45 * runs, on)) * (runs > 0 ? 1 - 0.45 * smoothstep(0.78 * runs, 0.86 * runs, p.x) : 1.0);
        const float off = runs > 0 ? length(p - float2(on, 0)) - wide : min(body, head);
        return float4(0, 0, 0, saturate(0.5 - off * in.px / (1 + 1.2 * saturate(p.x / 2))) * 0.82 * in.fade);
    }
    if (in.shade) { const float a = saturate(0.5 - d * in.px) * 0.55 * saturate(in.lit * 2) * in.fade; return float4(0, 0, 0, a); }
    // A flash at the muzzle for a thirtieth of a second, a hard-edged star; the barrel stays hot.
    const float2 o = p - float2(0.78, -0.13);
    // To a camera a flash has no points.
    const float star = FED ? length(o * float2(0.7, 1.3)) - 0.2 : length(o) - 0.13 - 0.3 * pow(abs(cos(atan2(o.y, o.x) * 2.5 + in.stride)), 6.0);
    float3 ink = in.ink * (lies ? 0.22 : in.pose == POSE_YIELDS ? 0.5 : in.flags & MAN_TEAM ? 2.0 : 1.4), skin = in.skin * (daylight(v, flatOf(v)) + RAID_LAMP * in.lit);
    float warmth = lies && in.pose == POSE_DOWN ? 0.5 : 0.62;
    // By night a man in the open is paler than the ground he stands on, or no camera would find him.
    if (FED) skin = max(skin, float3(0.62, 0.60, 0.56) * (raidMoon(v, 1) + RAID_LAMP * in.lit) * (lies ? 0.5 : 1.0));
    if (head < 0) { ink = mix(in.head, float3(1), 0.25) * (lies ? 0.3 : 2.4); skin *= 1.5; warmth = 0.78; }
    else if (arm < min(body, feet)) { ink = in.ink * 0.9; skin = float3(0.02) * (daylight(v, flatOf(v)) + RAID_LAMP * in.lit); warmth = 0.2 + 0.9 * exp(-in.fired / 2.5); if (in.pose == POSE_YIELDS) warmth = 0.6; }
    else if (feet < body) { ink *= 0.55; warmth = 0.5; }
    // One who is dazed flickers no more than twice a second; one who is making somebody out goes white.
    if (in.notice > 0.05 && !lies) ink = mix(ink, float3(3.2, 3.0, 2.6), saturate(in.notice) * 0.8);
    if (in.flags & MAN_UNKNOWN) ink *= 0.3;
    // Whoever acts has all his light, and whoever waits less than half of it.
    if (!lies) ink *= mix(in.flags & MAN_TEAM ? 0.6 : 0.4, 1.0, float((in.flags >> 8) & 255) / 255);
    // Whoever the line that stands is about has more than his own.
    if (in.flags & MAN_TOLD) ink = mix(in.ink, float3(1), 0.55) * 3.6;
    float a = saturate(0.5 - d * in.px);
    // He is warmest where he is thickest: his clothes keep some of it, and his edges give it to the night.
    if (v.optic == THERMAL && arm > min(body, feet)) warmth *= mix(0.62, 1.0, smoothstep(0.0, 0.13, -d)) * (0.90 + 0.2 * lattice(p * 9, uint(in.stride) + 40));
    float3 c = seen(v, ink, skin, warmth);
    // By their warmth all are alike: each has a breath of the colour he is drawn in on the map.
    if (v.optic == THERMAL) c *= mix(float3(1), in.ink / max(max(in.ink.r, max(in.ink.g, in.ink.b)), 1e-3), 0.28);
    if (in.fired < 0.045 && star < 0) { c = seen(v, float3(4, 3.2, 1.6), float3(4, 3.4, 2.2) / exposureOf(v), 2.5); a = 1; }
    return float4(c * a * in.fade, a * in.fade);
}

// What is left behind (RaidTrace).
struct RaidMark { float4 at [[position]]; float2 p; float age [[flat]]; float size [[flat]]; uint kind [[flat]]; float3 ink [[flat]]; uint seed [[flat]]; float fade [[flat]]; };
vertex RaidMark raidTraceVertex(const device RaidTrace* traces [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const RaidTrace t = traces[i];
    const float2 q = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * t.size;
    return { float4(onScreen(t.at + q, v), 0, 1), q, t.age, t.size, t.kind, raidInk(t.ink, inks), i * 7 + uint(t.at.x * 13), raidFade(v) };
}
fragment float4 raidTraceFragment(RaidMark in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float far = length(in.p), px = pixelsPerUnit(v);
    float3 ink = 0, skin = 0;
    float warmth = 0, a = 0;
    if (in.kind == 0) {
        // A hand's warmth on a door, which only the thermal sight sees, for a third of a minute.
        a = v.optic == THERMAL ? saturate((0.16 - far) * px + 0.5) * saturate(1 - in.age / 20) : 0; warmth = 0.62;
    } else if (in.kind == 1) {
        // The breath of a flashbang: hot gas that spreads and is gone, ragged at its edge.
        const float x = in.age / 5, edge = in.size * (0.35 + 0.6 * saturate(x * 3)) * (0.6 + 0.6 * lattice(in.p * 1.3 + in.age * 0.4, in.seed));
        a = saturate((edge - far) * px * 0.5 + 0.5) * saturate(1 - x) * (v.optic == THERMAL ? 0.8 : v.optic == SATELLITE ? 0.25 : 0.0);
        // By its warmth it is a glow without an edge, through which the men are seen.
        if (v.optic == THERMAL) a = 0.75 * smoothstep(1.0, 0.1, far / edge + 0.5 * (lattice(in.p * 2.9, in.seed + 3) - 0.5)) * pow(saturate(1 - x), 1.5);
        skin = float3(0.5) * daylight(v, flatOf(v)) * 3; warmth = 0.42 + 0.7 * pow(saturate(1 - x), 3.0);
    } else if (in.kind == 2) {
        // What has been blown up, burning: flat tongues of fire that break up, in steps of heat.
        const float hot = 1.15 - far / in.size * (1.2 + 0.25 * saturate(in.age / 40)) + 0.9 * (lattice(in.p * 0.9 + float2(0, -v.time * 1.7), in.seed) - 0.5) + 0.5 * (lattice(in.p * 2.3 + float2(0, -v.time * 3.1), in.seed + 1) - 0.5);
        const float3 steps[3] = { float3(1.5, 0.12, 0.01), float3(2.9, 0.62, 0.02), float3(4.0, 2.5, 0.5) };
        for (int k = 0; k < 3; k++) { const float in_ = saturate((hot - 0.25 - 0.3 * k) * in.size * px * 0.2 + 0.5); ink = mix(ink, steps[k], in_); a = max(a, in_); }
        skin = ink / exposureOf(v); warmth = 0.8 + 3 * a;
    } else if (FED && in.kind == 5) {
        // A flash behind a window, on the ground outside.
        const float near = saturate(1 - far / in.size);
        return float4(float3(1.0, 0.92, 0.78) * 0.024 * near * near * near * in.age * (0.5 + lattice(in.p * 0.9, in.seed)), 0);
    } else if (FED && in.kind == 6) {
        // What the rotor throws up: rings of dust that run outwards.
        const float2 out_ = in.p / max(far, 1.0);
        const float x = far / in.size, puff = lattice(in.p * 0.22 + float2(v.time * 0.5, 0) + out_ * 0.6, 71) * 0.6 + lattice(in.p * 0.6 - float2(0, v.time * 0.8), 72) * 0.4;
        a = 0.38 * in.age * smoothstep(1.0, 0.55, x + 0.35 * (puff - 0.5)) * smoothstep(0.05, 0.4, x) * smoothstep(0.25, 0.7, puff); skin = float3(0.30, 0.27, 0.22) * daylight(v, flatOf(v));
    } else if (in.kind == 4) {
        // A tree's crown, on a photograph and by its warmth.
        a = v.optic == STRATEGIC ? 0.0 : saturate((in.size * (0.72 + 0.26 * lattice(in.p * 1.1 + 9, in.seed)) - far) * px + 0.5);
        skin = float3(0.035, 0.06, 0.025) * (0.6 + 0.8 * lattice(in.p * 2.3, in.seed + 2)) * daylight(v, flatOf(v)); warmth = 0.11;
        if (FED) skin = float3(0.045, 0.062, 0.030) * (0.3 + 1.4 * lattice(in.p * 3.7, in.seed + 2) * (0.5 + lattice(in.p * 1.1, in.seed + 3))) * daylight(v, facingOf(v, -in.p / max(in.size, 0.1)));
    } else {
        // A light stick dropped where a room has been cleared, in the colour of whoever cleared it.
        a = saturate((0.13 - far) * px + 0.5) * saturate(in.age * 4);
        ink = in.ink * 3; skin = in.ink * 1.5 / exposureOf(v); warmth = 0.3; if (v.optic == THERMAL) a = 0;
    }
    return float4(seen(v, ink, skin, warmth) * a * in.fade, a * in.fade);
}

// The houses as a camera sees them, from outside: down from the height of the roofs, whatever stands there first. Where nothing does until the ground, nothing is drawn.
fragment float4 raidRoofFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant RaidView& r [[buffer(1)]], texture2d<float> cells [[texture(0)]], texture2d<float> glow [[texture(1)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    float high = -1;
    float2 q = at;
    for (int k = 0; k <= 10 && high < 0; k++) {
        const float h = RAID_TALL * (1 - k / 10.0);
        const float2 p = v.center + (at - v.center) / (1 + h / (1.8 * v.span.x));
        if (roofedAt(p, r, cells)) { high = h; q = p; }
    }
    if (high < 0) return 0;
    const float3 moon = raidMoon(v, 1);
    // A wall, with the lamp outside upon it.
    if (high < RAID_TALL) return float4(float3(0.27, 0.25, 0.22) * (0.6 + 0.5 * lattice(q * 1.3, 81)) * (moon * 0.7 + RAID_LAMP * r.power * 0.8 * glow.sample(ground, (at + (at - v.center) / max(length(at - v.center), 1.0) * 0.6) / r.size).r), 1);
    // Tar and grit that rain has stood on, laid in strips; a low wall round the edge.
    const float strips = smoothstep(0.03, 0.0, abs(fract(q.x / 1.1 + 0.02 * lattice(q, 82)) - 0.5) * 1.1 - 0.02);
    float3 skin = float3(0.085, 0.083, 0.082) * (0.45 + 0.55 * lattice(q * 0.16, 83) + 0.45 * lattice(q * 0.7, 84) + 0.30 * lattice(q * 4.1, 85)) * (1 - 0.25 * strips);
    skin = mix(skin, float3(0.045, 0.047, 0.052), 0.8 * smoothstep(0.60, 0.72, 0.6 * lattice(q * 0.23, 86) + 0.4 * lattice(q * 1.0, 87)));
    float lit = 1;
    const float2 e = float2(0.42, 0);
    const bool west = !roofedAt(q - e.xy, r, cells), east = !roofedAt(q + e.xy, r, cells), north = !roofedAt(q - e.yx, r, cells), south = !roofedAt(q + e.yx, r, cells);
    if (west || east || north || south) skin = float3(0.20, 0.19, 0.175) * (0.7 + 0.5 * lattice(q * 2.1, 88));
    else if (!roofedAt(q - SUNWARD * 1.1, r, cells)) lit = 0.35;
    // What stands on it: boxes that hum, vents, a tank, and here and there a cable from one to the next.
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        const float2 c = floor(q / 4.7) + float2(x, y), u = rand3(uint3(uint2(int2(c) + 512), 89)).xy, w = rand3(uint3(uint2(int2(c) + 512), 90)).xy, mid = (c + 0.25 + 0.5 * u) * 4.7;
        if (w.x > 0.42 || !roofedAt(mid - 1.3, r, cells) || !roofedAt(mid + 1.3, r, cells) || !roofedAt(mid + float2(1.3, -1.3), r, cells) || !roofedAt(mid + float2(-1.3, 1.3), r, cells)) continue;
        const bool tank = w.y > 0.82;
        const float2 half_ = tank ? float2(0.95) : w.y > 0.45 ? float2(0.75, 0.5) : float2(0.24), o = q - mid;
        const float body = tank ? length(o) - half_.x : raidBox(o, 0, half_, 0.05), falls = tank ? length(o - SUNWARD * 0.9) - half_.x : raidBox(o - SUNWARD * 0.5, 0, half_ + 0.25, 0.1);
        if (body < 0) { skin = float3(0.24, 0.245, 0.24) * (0.75 + 0.4 * w.y) * (tank ? 0.7 + 0.5 * saturate(0.5 - dot(o, SUNWARD) / 1.9) : body > -0.09 ? 0.7 : length(o - float2(0.25, 0) * step(0.45, w.y)) < 0.3 && w.y > 0.45 ? 0.35 : 1.0); lit = 1; }
        else if (falls < 0) lit = min(lit, 0.35);
        if (abs(o.y + 0.12 * sin(q.x * 1.7)) < 0.045 && o.x > 0 && o.x < 6) skin *= 0.5;
    }
    // Roofs lie open to the moon: the palest things in the night.
    return float4(skin * 1.9 * (raidMoon(v, lit) + RAID_LAMP * 0.05 * r.power), 1);
}
