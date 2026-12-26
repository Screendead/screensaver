// Everything men drive, push, ride in, fly and sail, from straight above. Each is drawn once in Swift, in metres (Sources/Strata/Battle/Craft+*.swift, with
// CraftPen, whose records these are), as triangles that know which part they belong to; here the parts move, and are given their light.

// One of them (Piece, in Sources/StrataCore/Battle/Craft.swift). Of a ship that goes down `lift` is CRAFT_DROWNS less how far along her, in metres from her middle, the water has come
// from her stern; or from her bow, by the 512 of her flags.
struct Piece { float2 at, head, aim; float lift, scale, heat, beat, harm; uint craft, side, flags; };

struct CraftStuff { packed_float3 skin; float gloss, warmth, heat, dye, coat; };
struct CraftNode { uint parent, kind; float a, b; float2 pivot; float phase, turn; float2 shift; float gone, hangs; };
struct CraftPart { uint node, stuff, kind, mask; float ink, glow, wide, thick, low, high, fine; uint when; float2 anchor; float alpha, seed; };
// out: which way it goes as the edge it is on moves out by a pixel; across: 0 inside, 1 beyond the edge, or either side of a line.
struct CraftPoint { float2 at, out, slope; float across; uint part; };
// Joint.Kind, CraftPart.Kind, CraftPart.When.
constant uint CRAFT_AIMS = 1, CRAFT_SPINS = 2, CRAFT_SWINGS = 3, CRAFT_STRIDES = 4, CRAFT_ROLLS = 5, CRAFT_CRAWLS = 6, CRAFT_RECOILS = 7, CRAFT_ROWS = 8, CRAFT_HURLS = 9, CRAFT_DRAWN = 10, CRAFT_SWAYS = 11;
constant uint CRAFT_FILL = 0, CRAFT_LINE = 1, CRAFT_SHADE = 2, CRAFT_BEAM = 3, CRAFT_SCAR = 4, CRAFT_SMOKE = 5;
constant uint CRAFT_RUNNING = 1, CRAFT_RESTING = 2;
constant float CRAFT_DROWNS = -1000;
// CraftSeen.lit, how a part comes by its light: by daylight, 1; of its own, 2; by its warmth, 3; a shadow, 4; smoke, 5.
constant uint CRAFT_SHADES = 4, CRAFT_SMOKES = 5;

struct CraftSeen { float4 at [[position]]; float2 slope; float across; float half_ [[flat]]; float4 light [[flat]]; float gloss [[flat]]; uint lit [[flat]]; };
static inline CraftSeen craftUnseen() { return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0 }; }

static inline float2 craftTurn(float2 p, float a) { const float c = cos(a), s = sin(a); return float2(c * p.x - s * p.y, s * p.x + c * p.y); }
static inline float2 craftOnto(float2 p, float2 way) { return p.x * way + p.y * float2(-way.y, way.x); }
// How much light there is, 1 at noon.
static inline float craftLit(constant Look& v) { return clamp(dot(daylight(v, flatOf(v)), float3(0.33)), 0.01, 1.0); }
// How far a throwing arm has swung, in radians from where it is held down: it is loosed as its beat begins, is up at 0.09 of it, and is wound back before the next.
static inline float craftHurled(float beat) { const float f = fract(beat); return 2.35 * smoothstep(0.0, 0.09, f) * (1 - smoothstep(0.35, 0.93, f)); }

vertex CraftSeen craftVertex(const device Piece* pieces [[buffer(0)]], const device Piece* before [[buffer(1)]], constant Look& v [[buffer(2)]], constant float4* inks [[buffer(3)]],
                             const device CraftPoint* points [[buffer(4)]], const device CraftPart* parts [[buffer(5)]], const device CraftNode* nodes [[buffer(6)]], constant CraftStuff* stuffs [[buffer(7)]],
                             constant uint4& asked [[buffer(8)]], uint k [[vertex_id]], uint i [[instance_id]]) {
    const CraftPoint q = points[k];
    const CraftPart part = parts[q.part];
    if (!(part.mask >> v.optic & 1)) return craftUnseen();
    Piece p = pieces[i];
    if (p.craft != asked.x || p.scale <= 0) return craftUnseen();
    if (v.part < 1) {
        const Piece b = before[i];
        if (b.craft == p.craft && b.scale > 0) {
            const float t = v.part;
            p.at = mix(b.at, p.at, t); p.head = mix(b.head, p.head, t); p.aim = mix(b.aim, p.aim, t);
            p.lift = mix(b.lift, p.lift, t); p.scale = mix(b.scale, p.scale, t); p.heat = mix(b.heat, p.heat, t); p.beat = mix(b.beat, p.beat, t); p.harm = mix(b.harm, p.harm, t);
        }
    }
    const bool drowns = p.lift < CRAFT_DROWNS / 2;
    const float water = p.lift - CRAFT_DROWNS;
    if (drowns) p.lift = 0;
    const float far = length_squared(p.head), own = length_squared(p.aim);
    p.head = far > 1e-8 ? p.head / sqrt(far) : float2(1, 0);
    p.aim = own > 1e-8 ? p.aim / sqrt(own) : p.head;
    const CraftStuff stuff = stuffs[part.stuff];
    const bool running = p.heat > 0.02 && p.harm < 0.95;
    if ((part.when == CRAFT_RUNNING && !running) || (part.when == CRAFT_RESTING && running)) return craftUnseen();

    // Pixels in one of its metres; and whether this part is large enough on the screen to be told.
    const float px = pixelsPerUnit(v), u = px * v.metre * p.scale, wreck = smoothstep(0.82, 1.0, p.harm);
    const bool chart = v.optic == STRATEGIC;
    // A part with a negative `fine` stands for one of that fineness while it is too small to be told.
    const float told = smoothstep(2.2, 4.6, abs(part.fine) * u / v.line);
    float there = part.alpha * (chart ? (part.fine < 0 ? 1 - told : told) : smoothstep(0.35, 1.1, part.fine * u));
    there *= smoothstep(0.15, 0.6, v.dawn) * (1 - smoothstep(0.45, 0.95, v.dusk));
    if (there <= 0) return craftUnseen();
    const uint who = p.flags & 255;

    if (part.kind == CRAFT_SMOKE) {
        // It drifts over the field, whichever way the craft turns.
        const float thick = smoothstep(0.15, 0.6, p.harm) * (0.35 + 0.65 * saturate(p.heat)), t = fract(v.time * 0.16 + part.seed + who * 0.37);
        if (part.seed > thick) return craftUnseen();
        const float puff = part.wide * (0.22 + 0.80 * t), size = chart ? 0.55 * v.line / u : puff, fades = min(1.0, 6 * t) * (1 - t);
        const float2 sway = float2(sin(part.seed * 40 + v.time * 0.7), cos(part.seed * 57 + v.time * 0.5)) * part.wide * 0.16 * (0.3 + t);
        const float2 at = p.at + (craftOnto(part.anchor, p.head) + (float2(0.85, -0.40) * part.wide * 2.6 * t + sway) + q.at * size) * v.metre * p.scale;
        CraftSeen o = { float4(onScreen(at, v), 0, 1), chart ? float2(0) : q.at, chart ? q.across : 0.0f, 0, 0, 0, CRAFT_SMOKES };
        o.light = v.optic == SATELLITE ? float4(daylight(v, 0.4) * mix(0.04, 0.16, t), 0.75 * fades) : chart ? float4(float3(0.20, 0.18, 0.24), fades) : float4(heatOf(0.32), 0.35 * fades);
        o.light.a *= there;
        return o;
    }

    // Where its joints put it, innermost first; `up`: how far they lift it.
    float2 at = q.at, out = q.out, slope = q.slope;
    float up = 0;
    for (uint n = part.node, deep = 0; deep < 4; deep++) {
        const CraftNode j = nodes[n];
        const float2 arm = at - j.pivot;
        const float turn = 6.2831853 * (p.beat * (j.kind == CRAFT_SPINS || j.kind == CRAFT_ROLLS ? j.a : 1.0) + j.phase);
        float angle = 0;
        switch (j.kind) {
            case CRAFT_AIMS: { const float2 to = float2(dot(p.aim, p.head), dot(p.aim, float2(-p.head.y, p.head.x))); const float2 off = craftTurn(to, -j.phase); angle = atan2(off.y, off.x); angle = j.phase + (j.a > 0 ? clamp(angle, -j.a, j.a) : angle); break; }
            case CRAFT_SPINS: angle = turn; break;
            case CRAFT_SWINGS: angle = j.a * sin(turn); break;
            case CRAFT_SWAYS: angle = j.a * sin(v.time * 2.2 + j.phase * 6.28 + who); break;
            case CRAFT_STRIDES: at += float2(j.a, j.b) * sin(turn); break;
            // About an axis along the craft: a propeller is seen edge on.
            case CRAFT_ROLLS: at.y = j.pivot.y + arm.y * cos(turn); break;
            case CRAFT_CRAWLS: { const float x = part.anchor.x - j.pivot.x, on = fract(x / j.a + p.beat * j.b) * j.a; at.x += on - x; there *= smoothstep(0.0, 0.04, on / j.a) * (1 - smoothstep(0.96, 1.0, on / j.a)); break; }
            case CRAFT_RECOILS: at.x -= j.a * smoothstep(0.7, 1.6, p.heat); break;
            // Pulled through the water and brought back over it.
            case CRAFT_ROWS: angle = j.a * cos(turn); at.y = j.pivot.y + arm.y * (0.92 + 0.08 * sin(turn)); break;
            case CRAFT_HURLS: { const float a = j.phase + craftHurled(p.beat) * j.b; at.x = j.hangs > 0 ? j.pivot.x + j.hangs * cos(a) + arm.x - j.hangs : j.pivot.x + arm.x * cos(a); up += max(-arm.x * sin(a), 0.0); break; }
            case CRAFT_DRAWN: angle = j.a * (1 - craftHurled(p.beat) / 2.35); break;
            default: break;
        }
        angle += j.turn * wreck;
        if (angle != 0) { at = j.pivot + craftTurn(at - j.pivot, angle); out = craftTurn(out, angle); slope = craftTurn(slope, angle); }
        at += j.shift * wreck;
        there *= 1 - j.gone * wreck;
        if (j.parent == n) break;
        n = j.parent;
    }
    if (there <= 0) return craftUnseen();
    // The sea closes over her from one end, along her rails first.
    if (drowns) {
        const float line = water + 0.3 * abs(at.y) + 0.6 * sin(at.y * 1.7 + who);
        at.x = p.flags & 512 ? min(at.x, -line) : max(at.x, line);
    }
    // What sinks lies over on its side.
    if (asked.z) { at.y *= 1 - 0.20 * wreck; if (part.kind <= CRAFT_LINE) slope.y += 0.55 * wreck; }
    slope = craftOnto(slope, p.head);
    out = craftOnto(out, p.head);
    float2 on = p.at + craftOnto(at, p.head) * v.metre * p.scale;

    if (part.kind == CRAFT_SHADE || part.kind == CRAFT_BEAM) {
        if (part.kind == CRAFT_SHADE) {
            // A corner of what is swept moves out with both its edges; where the sweep begins or ends, with its own and that of the sweep.
            const bool swept = part.low < part.high;
            const float own = dot(slope, SUNWARD);
            if (swept && (own > 0) != (dot(out, SUNWARD) > 0)) { const float2 side = float2(-SUNWARD.y, SUNWARD.x); out = dot(side, slope) < 0 ? -side : side; }
            out = (slope + out) / max(1 + dot(slope, out), 0.4) * (q.across - 0.5);
        }
        const float high = part.kind == CRAFT_BEAM ? mix(part.low, part.high, q.slope.x) : part.low < part.high ? (dot(slope, SUNWARD) > 0 ? part.high : part.low) : part.low;
        // glow: 1 if it falls on the ground, however high the craft flies; 0 if on the craft itself. asked.w: the ground is dark there already, and has only to be known for it.
        float2 falls = shadowOf(v);
        // What flies has nothing right beneath it for its own shadows to run out on.
        if (part.glow == 0 && p.lift > 0) falls *= min(1.0, 0.7 / max(length(falls), 1e-3));
        on += falls * ((high + up) * v.metre * p.scale + p.lift * part.glow);
        there *= min(1.0, part.thick * u);
        return { float4(onScreen(on + out / px, v), 0, 1), 0, q.across, 0, float4(asked.w && part.glow > 0 ? float3(1) : daylight(v, 0) / daylight(v, flatOf(v)), there), 0, CRAFT_SHADES };
    }

    CraftSeen o = { 0, slope, q.across, 0, 0, stuff.gloss, 1 };
    // A side that is not in the fight is nobody's: its craft are grey.
    const float3 ink = p.side < asked.y ? inkOf(p.side, inks) : float3(0.16, 0.18, 0.22);
    const float hot = stuff.heat * p.heat;
    float3 skin = stuff.skin;
    if (stuff.coat > 1) {
        const float3 paints[7] = { float3(0.46, 0.46, 0.45), float3(0.030, 0.032, 0.036), float3(0.20, 0.21, 0.22), float3(0.23, 0.032, 0.026), float3(0.045, 0.085, 0.17), float3(0.33, 0.31, 0.26), float3(0.60, 0.60, 0.58) };
        skin = paints[uint(7 * unit(pcg3(uint3(who, 11, 5)).x))];
        // Paint that has stood in the street through all of it: dust on it, and the colour half gone.
        if (FED) skin = mix(mix(float3(dot(skin, float3(0.33))), skin, 0.62), float3(0.20, 0.19, 0.17), 0.30) * (0.62 + 0.3 * unit(pcg3(uint3(who, 12, 5)).x));
    } else if (stuff.coat > 0) {
        const float3 coats[5] = { float3(0.125, 0.058, 0.028), float3(0.21, 0.095, 0.035), float3(0.055, 0.032, 0.022), float3(0.40, 0.375, 0.34), float3(0.026, 0.022, 0.021) };
        skin = coats[uint(5 * unit(pcg3(uint3(who, uint(int(round(part.anchor.y * 1.6)) + 40), 5)).x))];
    }
    if (stuff.dye > 0) skin = mix(skin, FED ? coatOf(v, ink) * 1.5 : clothOf(ink), stuff.dye);
    // No two alike, and a wreck burnt black.
    skin *= 0.90 + 0.20 * unit(pcg3(uint3(who, part.stuff, 9)).x);
    if (stuff.warmth > 0) skin *= 1 - 0.45 * wreck; else skin = mix(skin, float3(0.017, 0.014, 0.012) + skin * float3(0.16, 0.12, 0.10), smoothstep(0.45, 1.0, p.harm));

    if (part.kind == CRAFT_SCAR) {
        // It eats its way out from where it was hit.
        const float grown = smoothstep(part.seed, part.seed + 0.18, p.harm);
        if (grown <= 0) return craftUnseen();
        at = part.anchor + (q.at - part.anchor) * grown;
        on = p.at + craftOnto(at, p.head) * v.metre * p.scale;
        o.at = float4(onScreen(on + out / px, v), 0, 1);
        const float glows = saturate(p.heat) * (1 - smoothstep(0.0, 0.5, p.harm - part.seed));
        o.light = float4(chart ? float3(0) : v.optic == SATELLITE ? daylight(v, 0.6) * 0.012 : heatOf(0.12 + 0.9 * glows), there * min(1.0, part.thick * u) * (v.optic == SATELLITE ? 0.8 : 1.0));
        o.lit = 2;
        return o;
    }
    if (part.kind == CRAFT_LINE) {
        const bool seam = part.wide <= 0;
        const float wide = seam ? v.line * (chart ? 0.72 + 0.38 * smoothstep(6, 30, u) : 0.62) : part.wide * u, half_ = max(wide, 1.0) / 2;
        there *= min(1.0, wide) * (seam && !chart ? 0.45 : 1.0);
        o.half_ = half_ - 0.5;
        o.across = q.across * (half_ + 0.5);
        on += out * (half_ + 0.5) / px;
    } else {
        there *= min(1.0, part.thick * u);
        on += out * (q.across > 0 ? 1.0 : min(1.0, part.thick * u)) / px;
    }
    o.at = float4(onScreen(on, v), 0, 1);
    if (chart) {
        const float weight = part.kind == CRAFT_LINE ? part.ink : part.glow;
        float3 c = mix(ink, float3(dot(ink, float3(0.3))), 0.75 * wreck) * weight * 2.1 * mix(1.0, 0.34, smoothstep(0.5, 1.0, p.harm));
        // What is hot burns through whoever's colour it is.
        if (hot > 0.05 && weight > 0) c = mix(c, ember(saturate(1.0 - hot)) * (0.35 + 0.65 * saturate(hot)), smoothstep(0.05, 0.8, hot));
        c *= min(1.0, BRIGHTEST / max(max(c.r, max(c.g, c.b)), 1e-3));
        o.light = float4(c, there);
        o.lit = 2;
    } else if (v.optic == SATELLITE) {
        // What flies by night shows no light and has none on it: a darker shape against the ground, hardly there.
        o.light = float4(FED && p.lift > 0 && v.sun < 0 ? skin * 0.10 : skin, there);
    } else {
        // Metal under the open sky is a little colder than the ground, and its edges catch what warmth there is.
        const float hour = max(0.17 + 0.16 * smoothstep(-0.05, 0.6, v.sun), p.flags & 256 ? 0.44 : 0.0), body = stuff.warmth * (1 - 0.75 * wreck);
        // Whose it is: the breath of its side's colour that the men have (g, b and gloss carry it).
        const float3 tint = mix(float3(1), ink / max(max(ink.r, max(ink.g, ink.b)), 1e-3), 0.24);
        o.light = float4(max(hour * (part.kind == CRAFT_LINE && part.wide <= 0 ? 0.6 : 0.85 + 0.6 * dot(skin, float3(0.33))), body) + hot, tint.g, tint.b, there);
        o.gloss = tint.r;
        o.lit = 3;
    }
    return o;
}
// What a part's surface sends up to whoever looks down on it, and how much of the pixel it covers.
static inline float4 craftLight(CraftSeen in, constant Look& v) {
    const float a = in.light.a * saturate(in.half_ + 1 - abs(in.across));
    if (in.lit == 2) return float4(in.light.rgb, a);
    if (in.lit == CRAFT_SMOKES) return float4(in.light.rgb, a * pow(saturate(1 - length_squared(in.slope)), 1.5));
    const float3 n = normalize(float3(in.slope, 1));
    if (in.lit == 3) return float4(heatOf(in.light.r * (0.80 + 0.20 * n.z) + 0.10 * (1 - n.z)) * float3(in.gloss, in.light.g, in.light.b), a);
    const float z = heightOf(v), glint = saturate(dot(n, normalize(float3(-SUNWARD * sqrt(1 - z * z), z + 1))));
    return float4(min(in.light.rgb * daylight(v, facingOf(v, -in.slope)) + in.gloss * 0.55 * pow(glint, 60.0) * sunlight(v), 3.0), a);
}
fragment float4 craftFragment(CraftSeen in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float4 c = craftLight(in, v);
    return in.lit == CRAFT_SHADES ? float4(0, 0, 0, c.a * (1 - in.light.g)) : float4(c.rgb * c.a, c.a);
}
// By daylight what lies in one shadow already takes no other. The target has no room to say so, but its numbers have: what is in shadow is kept so many times
// brighter than anything can be, and what is on a shadow's edge less many times, which costs them nothing, until all is drawn (craftUnveiled). x, how many
// times by noon's light, and more in less; y, above what that shows.
constant float2 CRAFT_VEILS[3] = { float2(1, 0), float2(256, 8), float2(16384, 128) };
static inline float craftVeiling(uint veil, constant Look& v) { return veil == 0 ? 1.0 : CRAFT_VEILS[veil].x / craftLit(v); }
static inline uint craftVeil(float3 c) { const float m = max(c.r, max(c.g, c.b)); return m > CRAFT_VEILS[2].y ? 2 : m > CRAFT_VEILS[1].y ? 1 : 0; }
// What is too dark or too bright to be kept so, with room for what the target rounds off, is left as it is.
static inline float4 craftVeiled(float3 c, uint veil, constant Look& v) {
    const float times = craftVeiling(veil, v), m = max(c.r, max(c.g, c.b)) * times;
    return float4(veil > 0 && m > 1.1 * CRAFT_VEILS[veil].y && m < (veil == 1 ? CRAFT_VEILS[2].y / 1.1 : 60000) ? c * times : c, 1);
}
fragment float4 craftDayFragment(CraftSeen in [[stage_in]], float4 under [[color(0)]], constant Look& v [[buffer(0)]]) {
    const uint veil = craftVeil(under.rgb);
    const float3 there = under.rgb / craftVeiling(veil, v);
    if (in.lit == CRAFT_SHADES) {
        const float a = in.light.a * saturate(1 - abs(in.across));
        if (veil == 2 || (veil == 1 && a < 0.85)) return under;
        const float3 whole = veil == 1 ? there / mix(float3(1), in.light.rgb, 0.5) : there;
        return craftVeiled(whole * mix(float3(1), in.light.rgb, a), a >= 0.85 ? 2 : a > 0.2 ? 1 : 0, v);
    }
    const float4 c = craftLight(in, v);
    return c.a >= 0.999 ? float4(c.rgb, 1) : craftVeiled(mix(there, c.rgb, c.a), veil, v);
}
// Over all that a piece and its shadow may cover. reach: how far from its middle it goes, and how high, in metres.
vertex Whole craftCoverVertex(const device Piece* pieces [[buffer(0)]], const device Piece* before [[buffer(1)]], constant Look& v [[buffer(2)]], constant uint4& asked [[buffer(8)]], constant float2& reach [[buffer(9)]],
                              uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Piece p = pieces[i];
    if (p.craft != asked.x || p.scale <= 0) return { float4(0, 0, -9, 1) };
    const float r = reach.x * v.metre * p.scale + 2 / pixelsPerUnit(v) + (v.part < 1 ? distance(before[i].at, p.at) : 0.0);
    const float2 far = shadowOf(v) * (reach.y * v.metre * p.scale + max(p.lift, 0.0));
    // A camera may have the sun from any side (Look.sunward).
    return { float4(onScreen(p.at + mix(min(far, 0.0) - r, max(far, 0.0) + r, float2(corner & 1, corner >> 1)), v), 0, 1) };
}
fragment float4 craftUnveiled(Whole in [[stage_in]], float4 under [[color(0)]], constant Look& v [[buffer(0)]]) { return float4(under.rgb / craftVeiling(craftVeil(under.rgb), v), 1); }
// Where they let no sun through, for a fight that gathers its shadows in a pass of their own.
fragment float4 craftUmbraFragment(CraftSeen in [[stage_in]]) { return in.light.a * saturate(1 - abs(in.across)); }

// The workbench's sheet of them: plain ground, and the picture as the screen has it.
fragment float4 craftGroundFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], texture2d<float> umbra [[texture(0)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float rough = unit(pcg3(uint3(uint2(int2(floor(at * 4)) + 100000), 3)).x) * 0.5 + unit(pcg3(uint3(uint2(int2(floor(at * 0.7)) + 100000), 4)).x) * 0.5;
    return float4(seen(v, float3(0), float3(0.135, 0.125, 0.075) * (0.88 + 0.24 * rough) * daylight(v, flatOf(v) * (1 - umbra.read(uint2(in.at.xy)).r)), (0.10 + 0.25 * smoothstep(-0.05, 0.6, v.sun)) * (0.97 + 0.06 * rough)), 1);
}
kernel void craftPresent(texture2d<float> picture [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant Look& v [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const float3 c = shown(picture.read(id).rgb * exposureOf(v), v.headroom);
    out.write(float4(v.encoded ? linearToSRGB(saturate(c)) : c, 1), id);
}
