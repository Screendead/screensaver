// Everything men drive, push, ride in, fly and sail, from straight above. Each is drawn once in Swift, in metres (Sources/Strata/Battle/Craft+*.swift, with
// CraftPen, whose records these are), as triangles that know which part they belong to; here the parts move, and are given their light.

// One of them (Piece, in Sources/StrataCore/Battle/Craft.swift).
struct Piece { float2 at, head, aim; float lift, scale, heat, beat, harm; uint craft, side, flags; };

struct CraftStuff { packed_float3 skin; float gloss, warmth, heat, dye, coat; };
struct CraftNode { uint parent, kind; float a, b; float2 pivot; float phase, turn; float2 shift; float gone, spare; };
struct CraftPart { uint node, stuff, kind, mask; float ink, glow, wide, thick, low, high, fine; uint when; float2 anchor; float alpha, seed; };
// out: which way it goes as the edge it is on moves out by a pixel; across: 0 inside, 1 beyond the edge, or either side of a line.
struct CraftPoint { float2 at, out, slope; float across; uint part; };
// Joint.Kind, CraftPart.Kind, CraftPart.When.
constant uint AIMS = 1, SPINS = 2, SWINGS = 3, STRIDES = 4, ROLLS = 5, CRAWLS = 6, RECOILS = 7, ROWS = 8, HURLS = 9, DRAWN = 10, SWAYS = 11;
constant uint CRAFT_FILL = 0, CRAFT_LINE = 1, CRAFT_SHADE = 2, CRAFT_BEAM = 3, CRAFT_SCAR = 4, CRAFT_SMOKE = 5;
constant uint RUNNING = 1, RESTING = 2;

struct CraftSeen { float4 at [[position]]; float2 slope; float across; float half_ [[flat]]; float4 light [[flat]]; float gloss [[flat]]; uint lit [[flat]]; };
static inline CraftSeen craftUnseen() { return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0 }; }

static inline float2 craftTurn(float2 p, float a) { const float c = cos(a), s = sin(a); return float2(c * p.x - s * p.y, s * p.x + c * p.y); }
static inline float2 craftOnto(float2 p, float2 way) { return p.x * way + p.y * float2(-way.y, way.x); }
// How far a throwing arm has swung, in radians from where it is held down: it is loosed as its beat begins, and wound back before the next.
static inline float craftHurled(float beat) { const float f = fract(beat); return 2.35 * smoothstep(0.0, 0.09, f) * (1 - smoothstep(0.35, 0.93, f)); }

vertex CraftSeen craftVertex(const device Piece* pieces [[buffer(0)]], const device Piece* before [[buffer(1)]], constant Look& v [[buffer(2)]], constant float4* inks [[buffer(3)]],
                             const device CraftPoint* points [[buffer(4)]], const device CraftPart* parts [[buffer(5)]], const device CraftNode* nodes [[buffer(6)]], constant CraftStuff* stuffs [[buffer(7)]],
                             constant uint& craft [[buffer(8)]], uint k [[vertex_id]], uint i [[instance_id]]) {
    const CraftPoint q = points[k];
    const CraftPart part = parts[q.part];
    if (!(part.mask >> v.optic & 1)) return craftUnseen();
    Piece p = pieces[i];
    if (p.craft != craft || p.scale <= 0) return craftUnseen();
    if (v.part < 1) {
        const Piece b = before[i];
        if (b.craft == p.craft && b.scale > 0) {
            const float t = v.part;
            p.at = mix(b.at, p.at, t); p.head = mix(b.head, p.head, t); p.aim = mix(b.aim, p.aim, t);
            p.lift = mix(b.lift, p.lift, t); p.scale = mix(b.scale, p.scale, t); p.heat = mix(b.heat, p.heat, t); p.beat = mix(b.beat, p.beat, t); p.harm = mix(b.harm, p.harm, t);
        }
    }
    const float far = length_squared(p.head), own = length_squared(p.aim);
    p.head = far > 1e-8 ? p.head / sqrt(far) : float2(1, 0);
    p.aim = own > 1e-8 ? p.aim / sqrt(own) : p.head;
    const CraftStuff stuff = stuffs[part.stuff];
    const bool running = p.heat > 0.02 && p.harm < 0.95;
    if ((part.when == RUNNING && !running) || (part.when == RESTING && running)) return craftUnseen();

    // Pixels in one of its metres; and whether this part is large enough on the screen to be told.
    const float px = pixelsPerUnit(v), u = px * v.metre * p.scale, wreck = smoothstep(0.82, 1.0, p.harm);
    const bool chart = v.optic == STRATEGIC;
    float there = part.alpha * (chart ? smoothstep(2.2, 4.6, part.fine * u / v.line) : smoothstep(0.35, 1.1, part.fine * u));
    there *= smoothstep(0.15, 0.6, v.dawn) * (1 - smoothstep(0.45, 0.95, v.dusk));
    if (there <= 0) return craftUnseen();
    const uint who = p.flags & 255;

    if (part.kind == CRAFT_SMOKE) {
        // It drifts over the field, whichever way the craft turns.
        const float thick = smoothstep(0.15, 0.6, p.harm) * (0.35 + 0.65 * saturate(p.heat)), t = fract(v.time * 0.16 + part.seed + who * 0.37);
        if (part.seed > thick) return craftUnseen();
        const float puff = part.wide * (0.12 + 0.42 * t), size = (chart ? 0.55 * v.line / u : puff) , fades = min(1.0, 5 * t) * (1 - t);
        const float2 sway = float2(sin(part.seed * 40 + v.time * 0.7), cos(part.seed * 57 + v.time * 0.5)) * part.wide * 0.12;
        const float2 at = p.at + (craftOnto(part.anchor, p.head) + (float2(0.85, -0.40) * part.wide * 2.2 * t + sway) + q.at * size) * v.metre * p.scale;
        CraftSeen o = { float4(onScreen(at, v), 0, 1), 0, q.across, 0, 0, 0, 2 };
        o.light = v.optic == SATELLITE ? float4(daylight(v, 0.4) * 0.05, 0.5 * fades) : chart ? float4(float3(0.10, 0.085, 0.13), fades) : float4(heatOf(0.30), 0.25 * fades);
        o.light.a *= there;
        return o;
    }

    // Where its joints put it, innermost first; `up`: how far they lift it.
    float2 at = q.at, out = q.out, slope = q.slope;
    float up = 0;
    for (uint n = part.node, deep = 0; deep < 4; deep++) {
        const CraftNode j = nodes[n];
        const float2 arm = at - j.pivot;
        const float turn = 6.2831853 * (p.beat * (j.kind == SPINS || j.kind == ROLLS ? j.a : 1.0) + j.phase);
        float angle = 0;
        switch (j.kind) {
            case AIMS: { const float2 to = float2(dot(p.aim, p.head), dot(p.aim, float2(-p.head.y, p.head.x))); angle = atan2(to.y, to.x); if (j.a > 0) angle = clamp(angle, -j.a, j.a); break; }
            case SPINS: angle = turn; break;
            case SWINGS: angle = j.a * sin(turn); break;
            case SWAYS: angle = j.a * sin(v.time * 2.2 + j.phase * 6.28 + who); break;
            case STRIDES: at += float2(j.a, j.b) * sin(turn); break;
            // About an axis along the craft: a propeller is seen edge on.
            case ROLLS: at.y = j.pivot.y + arm.y * cos(turn); break;
            case CRAWLS: { const float x = part.anchor.x - j.pivot.x, on = fract(x / j.a + p.beat * j.b) * j.a; at.x += on - x; there *= smoothstep(0.0, 0.04, on / j.a) * (1 - smoothstep(0.96, 1.0, on / j.a)); break; }
            case RECOILS: at.x -= j.a * smoothstep(0.7, 1.6, p.heat); break;
            // Pulled through the water and brought back over it.
            case ROWS: angle = j.a * cos(turn); at.y = j.pivot.y + arm.y * (0.92 + 0.08 * sin(turn)); break;
            case HURLS: { const float a = j.phase + craftHurled(p.beat) * j.b; at.x = j.pivot.x + arm.x * cos(a); up += abs(arm.x) * sin(clamp(a, 0.0, M_PI_F)) * j.a; break; }
            case DRAWN: angle = j.a * (1 - craftHurled(p.beat) / 2.35); break;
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
    slope = craftOnto(slope, p.head);
    out = craftOnto(out, p.head);
    float2 on = p.at + craftOnto(at, p.head) * v.metre * p.scale;

    if (part.kind == CRAFT_SHADE || part.kind == CRAFT_BEAM) {
        const float high = part.kind == CRAFT_BEAM ? mix(part.low, part.high, q.slope.x) : part.low < part.high ? (dot(slope, SUNWARD) > 0 ? part.high : part.low) : part.low;
        // glow: 1 if it falls on the ground, however high the craft flies; 0 if on the craft itself.
        const float3 lit = daylight(v, max(v.sun, 0.3)), dark = daylight(v, 0);
        on += shadowOf(v) * ((high + up) * v.metre * p.scale + p.lift * part.glow);
        there *= saturate(1 - dark.g / max(lit.g, 1e-4)) * 0.92 * min(1.0, part.thick * u) * smoothstep(-0.02, 0.06, v.sun);
        return { float4(onScreen(on + out / px, v), 0, 1), 0, q.across, 0, float4(0, 0, 0, there), 0, 2 };
    }

    CraftSeen o = { 0, slope, q.across, 0, 0, stuff.gloss, 1 };
    const float3 ink = inkOf(p.side, inks);
    const float hot = stuff.heat * p.heat;
    float3 skin = stuff.skin;
    if (stuff.coat > 0) {
        const float3 coats[5] = { float3(0.125, 0.058, 0.028), float3(0.21, 0.095, 0.035), float3(0.055, 0.032, 0.022), float3(0.40, 0.375, 0.34), float3(0.026, 0.022, 0.021) };
        skin = coats[uint(5 * unit(pcg3(uint3(who, uint(int(round(part.anchor.y * 1.6)) + 40), 5)).x))];
    }
    if (stuff.dye > 0) { const float3 c = ink / max(max(ink.r, max(ink.g, ink.b)), 1e-3); skin = mix(skin, mix(c, float3(dot(c, float3(0.33))), 0.30) * 0.45, stuff.dye); }
    // No two alike, and a wreck burnt black.
    skin *= 0.90 + 0.20 * unit(pcg3(uint3(who, part.stuff, 9)).x);
    skin = mix(skin, float3(0.020, 0.017, 0.015) + skin * 0.12, 0.92 * smoothstep(0.55, 1.0, p.harm));

    if (part.kind == CRAFT_SCAR) {
        // It eats its way out from where it was hit.
        const float grown = smoothstep(part.seed, part.seed + 0.18, p.harm);
        if (grown <= 0) return craftUnseen();
        at = part.anchor + (q.at - part.anchor) * grown;
        on = p.at + craftOnto(at, p.head) * v.metre * p.scale;
        o.at = float4(onScreen(on + out / px, v), 0, 1);
        const float glows = saturate(p.heat) * (1 - smoothstep(0.0, 0.5, p.harm - part.seed));
        o.light = float4(chart ? ember(0.75) * glows : v.optic == SATELLITE ? daylight(v, 0.6) * 0.012 : heatOf(0.12 + 0.9 * glows), there * min(1.0, part.thick * u) * (v.optic == SATELLITE ? 0.8 : 1.0));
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
        o.light = float4(skin, there);
    } else {
        // Metal under the open sky is a little colder than the ground, and its edges catch what warmth there is.
        const float hour = 0.07 + 0.20 * smoothstep(-0.05, 0.6, v.sun), body = stuff.warmth * (1 - 0.75 * wreck);
        o.light = float4(max(hour * (0.85 + 0.5 * dot(skin, float3(0.33))), body) + hot, 0, 0, there);
        o.lit = 3;
    }
    return o;
}
fragment float4 craftFragment(CraftSeen in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float a = in.light.a * saturate(in.half_ + 1 - abs(in.across));
    if (in.lit == 2) return float4(in.light.rgb * a, a);
    const float3 n = normalize(float3(in.slope, 1));
    if (in.lit == 3) { const float w = in.light.r * (0.72 + 0.28 * n.z); return float4(heatOf(w + 0.05 * (1 - n.z)) * a, a); }
    const float z = clamp(v.sun, 0.30, 0.96);
    const float3 sun = float3(-SUNWARD * sqrt(1 - z * z), z), halfway = normalize(sun + float3(0, 0, 1));
    const float3 c = in.light.rgb * daylight(v, dot(n, sun)) + in.gloss * 0.55 * pow(max(dot(n, halfway), 0.0), 60.0) * daylight(v, 1);
    return float4(c * a, a);
}

// The workbench's sheet of them: plain ground, and the picture as the screen has it.
fragment float4 craftGroundFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float rough = unit(pcg3(uint3(uint2(int2(floor(at * 4)) + 100000), 3)).x) * 0.5 + unit(pcg3(uint3(uint2(int2(floor(at * 0.7)) + 100000), 4)).x) * 0.5;
    return float4(seen(v, float3(0), float3(0.135, 0.125, 0.075) * (0.88 + 0.24 * rough) * daylight(v, clamp(v.sun, 0.30, 0.96)), (0.10 + 0.25 * smoothstep(-0.05, 0.6, v.sun)) * (0.97 + 0.06 * rough)), 1);
}
kernel void craftPresent(texture2d<float> picture [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant Look& v [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const float3 c = shown(picture.read(id).rgb, v.headroom);
    out.write(float4(v.encoded ? linearToSRGB(saturate(c)) : c, 1), id);
}
