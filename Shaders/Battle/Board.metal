// The men, the ground's record of those who fell, and what they fire; then all of it onto the screen.

// When in the dawn and the dusk a man's light comes and goes: rank by rank.
static inline float turnOf(uint unit_, uint rank, float files) { return 0.62 * unit(pcg3(uint3(unit_, 6, 6)).x) + 0.30 * saturate(floor(rank / max(files, 1.0)) / 22) + 0.03 * unit(pcg3(uint3(unit_, rank, 6)).x); }

struct Man { float4 at [[position]]; float box [[point_size]]; float reach [[flat]]; float2 along [[flat]]; float4 bar [[flat]]; float round_ [[flat]]; float4 ink [[flat]]; float2 held [[flat]]; };
static inline Man noMan() { return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0, 0 }; }

// The fallen lie as they fell, small and dark, in their own colour.
vertex Man graveVertex(const device Grave* graves [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant float& toll [[buffer(3)]], uint i [[vertex_id]]) {
    const Grave g = graves[i];
    const float3 u = rand3(uint3(i, g.born, 2));
    if ((v.dusk > 0 && 0.35 + 0.6 * u.x < v.dusk) || 0.5 + 0.5 * u.x > v.dawn) return noMan();
    const float age = since(g.born, v) - u.z / v.rate;
    // A gun that is lost stays where it was knocked over.
    if (g.side & GUN_LOST) {
        if (age < 0) return noMan();
        const float4 gun = float4(1.5, 0.30, 0.34, 0.95) * max(v.line, 1.1 * pixelsPerUnit(v));
        const float3 ink = inkOf(g.side & 255, inks);
        return { float4(onScreen(g.at, v), 0, 1), 2 * length(gun.xy) + 2, length(gun.xy) + 1, turned(6.2831853 * u.y), gun, 0, float4(mix(ink, float3(dot(ink, float3(0.3))), 0.75) * mix(0.55, 1.4, exp(-max(age, 0.0) * 1.2)), 0.8), 0 };
    }
    const float there = lies(age, toll, u.x);
    if (age < 0 || there <= 0) return noMan();
    const float2 bar = max(float2(0.62, 0.24) * v.line, 0.5);
    return { float4(onScreen(g.at, v), 0, 1), 2 * length(bar) + 2, length(bar) + 1, turned(6.2831853 * u.y), float4(bar, 0, 0), 0,
             float4(inkOf(g.side, inks) * mix(0.26 + 0.14 * u.z, 0.8, exp(-max(age, 0.0) * 1.2)), there * 0.62 * 0.24 * v.line * v.line / (bar.x * bar.y)), 0 };
}

vertex Man soldierVertex(const device Soldier* men [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant Post* posts [[buffer(3)]],
                         constant Tale& tale [[buffer(4)]], constant float2* stir [[buffer(5)]], constant Drill* drills [[buffer(6)]], uint i [[vertex_id]]) {
    const Soldier a = men[i];
    if (!(a.mood & LIVING)) return noMan();
    constant Post& p = posts[a.unit];
    if (p.flags & ABOARD) return noMan();
    constant Drill& kind = drills[kindOf(a.mood)];
    if (kind.long_ > 0) return noMan();
    const uint arm = kind.arm, flash = flashOf(a.mood), hurt = hurtOf(a.mood);
    const bool broken = a.mood & BROKEN;
    const float3 own = rand3(uint3(a.unit, a.rank, 3));
    const float hue = unit(pcg3(uint3(a.unit, 12, 3)).x);
    float2 at = a.at - a.step * (1 - v.part), along = p.face;
    const float pace = length(a.step) * 30;
    // No smaller than can be seen, and from near by as large as life.
    const float point = max(v.line, 1.1 * pixelsPerUnit(v));
    float4 bar = float4(kind.bars) * point;
    float light = 1.4 * (0.84 + 0.32 * own.x) * (0.94 + 0.12 * hue), pale = 0;
    float3 ink = inkOf(p.colours, inks);

    if (broken) { light = 0.42; pale = 0.35; bar *= 0.86; }
    else light *= mix(0.30, 1.0, smoothstep(0.0, 0.55, a.nerve));
    // A horse looks where it goes, once it goes anywhere.
    if (pace > 3 && (broken || arm == HORSE)) along = normalize(mix(along, a.step * 30 / pace, broken ? 1.0 : smoothstep(5, 14, pace)) + 1e-3);
    else if ((arm == GUNS || arm == RIFLES) && p.aim.x >= 0) along = normalize(p.aim - a.at + 1e-3);
    // One under false colours shows his own for a moment, now and then, as it runs down the ranks.
    if (p.colours != p.side && fract(v.time / 7 + hue - a.rank * 0.0002) < 0.022) { ink = inkOf(p.side, inks); light = 2.6; }
    // stir: how much his unit has on its hands, and how much of its light it has. Those who only stand leave the light to those who fight, and those the story is not about to the others.
    if (!broken) light *= p.flags & HIDDEN && stir[a.unit].x < 0.5 ? 0.45 : mix(0.62, 1.2, stir[a.unit].x);
    light *= stir[a.unit].y;
    if (p.flags & PHANTOM) {
        // An empty shell: whoever looks on sees that there is nobody inside the ranks.
        const Row w = rowOf(a.rank, p);
        const uint file = a.rank - w.start;
        if (w.row > 0 && (p.shape == RING || (file > 0 && file + 1 < w.full && w.start + w.full < p.men * (1 - lostOf(p.orders))))) return noMan();
        light *= 0.8;
    }
    // Over the top: for as long as they are out there nothing is brighter.
    if (p.flags & LEVEL && !broken) { light *= 1.6; bar *= 1.45; }
    // Hit; striking; firing, with fire at the muzzle.
    const float sore = hurt ? (6 - float(hurt) + v.part - own.y) / v.rate : -1;
    if (sore >= 0) light = max(light, 3.6 * exp(-9 * sore));
    const bool fires = flash > 8;
    const float ago = flash ? ((fires ? 12.0 : 4.0) - flash + v.part - own.z) / v.rate : -1;
    if (ago >= 0 && ago < 0.16) {
        light = max(light, fires && quiet(kind) ? 1.9 : ago < 0.07 ? 4.0 : 2.4);
        // Who strikes throws himself at his man.
        if (!fires) at += normalize(a.speed + p.face) * 1.1 * sin(M_PI_F * ago / 0.16);
        if (fires && p.aim.x >= 0 && ago < 0.07 && !quiet(kind)) { const float out = arm == GUNS ? 1.6 : 1.0; bar.x += out * v.line; at += along * out * v.line / pixelsPerUnit(v); }
    }
    for (uint k = 0; k < 4; k++) {
        const Tale::Fall f = tale.falls[k];
        if (f.born <= 0 || f.side != p.side || v.time > f.born + MOURNED) continue;
        // The news dims those it has passed, and it passes as a flash.
        const float d = newsOf(f, v.time) - distance(f.at, a.at);
        if (d > 0) light *= d < 7 ? 2.2 : mix(0.4, 1.0, smoothstep(0.25, 1.0, (v.time - f.born) / MOURNED));
    }
    const float turn = turnOf(a.unit, a.rank, p.files);
    if (v.dawn < 1) {
        const float up = (v.dawn - 0.22) / 0.76 - turn;
        if (up < 0) return noMan();
        light = mix(4.0, light, smoothstep(0.0, 0.05, up));
    }
    if (p.flags & VICTOR) {
        const float d = distance(a.at, tale.heart) / 150 - v.time * 1.1, crest = 1 - abs(fract(d) - 0.5) * 2;
        ink = inkOf(p.side, inks);
        light = 1.1 + 2.9 * smoothstep(0.72, 0.95, crest);
        if (v.dusk > 0 && (v.dusk - 0.55) / 0.4 > turn) return noMan();
    } else if (v.dusk > 0) {
        // The beaten go out as embers do.
        const float x = v.dusk / 0.62 - 0.9 * own.y;
        if (x > 0.25) return noMan();
        if (x > 0) { ink = ember(0.35 + 2.2 * x) / 3; light = 3 * (0.6 + 0.4 * sin(v.time * 30 + own.z * 40)); pale = 0; }
    }

    float3 c = mix(ink, float3(dot(ink, float3(0.3))), pale) * light;
    c *= min(1.0, BRIGHTEST / max(max(c.r, max(c.g, c.b)), 1e-3));
    // From near by he can be seen to have a shield, or what he shoots with.
    float2 held = 0;
    if (kind.dress > 0 && pixelsPerUnit(v) > 2.2 && kind.bars[2] <= 0) {
        constant Dress& w = DRESSES[kind.dress];
        const float2 half_ = w.shield.x > 0 ? w.shield : w.bow > 0 ? float2(0.07, w.bow) : w.arms;
        if (half_.x > 0) { bar.zw = max(half_ * 1.15 * pixelsPerUnit(v), 0.5); held = (w.shield.x > 0 ? w.held : w.bow > 0 ? float2(0.85, 0) : w.grip) * 1.15 * pixelsPerUnit(v); }
    }
    // What is thinner than the pixels is fainter instead.
    const float4 drawn = select(max(bar, float4(0.5)), float4(0), bar <= 0);
    const float thin = bar.x * bar.y / (drawn.x * drawn.y), reach = max(max(length(drawn.xy), length(drawn.zw) + length(held)), 1.0) + 1;
    return { float4(onScreen(at, v), 0, 1), 2 * reach, reach, along, drawn, kind.round_ * point * (broken ? 0.86 : 1.0), float4(c, thin), held };
}
static inline float inBar(float2 q, float2 half_, float round_) {
    const float2 d = abs(q) - half_ + round_;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - round_;
}
fragment float4 soldierFragment(Man in [[stage_in]], float2 p [[point_coord]]) {
    const float2 o = (p - 0.5) * 2 * in.reach, q = float2(dot(o, in.along), dot(o, float2(-in.along.y, in.along.x)));
    float d = inBar(q, in.bar.xy, min(in.round_, in.bar.y));
    if (in.bar.z > 0) d = min(d, inBar(q - in.held, in.bar.zw, 0));
    const float a = in.ink.a * saturate(0.5 - d);
    return float4(in.ink.rgb * a, a);
}
// The spears, pikes and lances of those who have them: levelled by the first ranks when there is an enemy to level them at, upright otherwise, and then hardly seen
// from above.
vertex Stroke poleVertex(const device Soldier* men [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant Post* posts [[buffer(3)]],
                         constant float2* stir [[buffer(5)]], constant Drill* drills [[buffer(6)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Soldier a = men[i];
    constant Drill& kind = drills[kindOf(a.mood)];
    if (!(a.mood & LIVING) || a.mood & BROKEN || kind.pole <= 0) return noStroke();
    constant Post& p = posts[a.unit];
    if (p.flags & (PHANTOM | HIDDEN)) return noStroke();
    const float3 own = rand3(uint3(a.unit, a.rank, 3));
    const uint row = rowOf(a.rank, p).row;
    const float turn = turnOf(a.unit, a.rank, p.files), there = smoothstep(0.7 + 0.2 * turn, 0.9 + 0.1 * turn, v.dawn) * (1 - smoothstep(0.0, 0.3, v.dusk)), pace = length(a.step) * 30;
    // How far each has come down.
    const float down = there * smoothstep(0.12 + 0.05 * row, 0.4 + 0.05 * row, stir[a.unit].x) * (row * 2.4 < kind.pole ? 1 : 0);
    if (down <= 0.02) return noStroke();
    float2 way = p.shape == RING ? normalize(a.at - (p.at - p.face * ringOf(p)) + 1e-3) : p.face;
    if (engagedOf(p.orders) > 0.02 && pace > 1) way = normalize(way + 0.8 * normalize(a.speed + 1e-3) + 0.3 * (own.xy - 0.5));
    way = normalize(way + 0.12 * (own.yz - 0.5));
    const float2 at = a.at - a.step * (1 - v.part), side = float2(-way.y, way.x) * 0.5;
    return strokeAt(at + side - way * kind.pole * 0.12, at + side + way * kind.pole * 0.88 * down, v.line * 0.26, v.line * 0.26, seen(v, inkOf(p.colours, inks) * 0.75, float3(0.11, 0.075, 0.04) * daylight(v, 0.8), 0.15), corner, v);
}
// What the fast and the fleeing leave behind them. A marching block leaves nothing, or it would fill in.
vertex Speck wakeVertex(const device Soldier* men [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant Post* posts [[buffer(3)]],
                         constant float2* stir [[buffer(5)]], uint i [[vertex_id]]) {
    const Soldier a = men[i];
    // A charge on foot leaves one too.
    const float pace = length(a.step) * 30, fast = posts[a.unit].flags & CHARGE && stir[a.unit].x > 0.5 ? smoothstep(13, 26, pace) : smoothstep(24, 46, pace);
    const bool broken = a.mood & BROKEN;
    if (!(a.mood & LIVING) || (fast <= 0 && !broken) || pace < 6 || posts[a.unit].flags & (HIDDEN | PHANTOM)) return speckAt(0, 0, 0);
    const float3 c = inkOf(posts[a.unit].colours, inks);
    return speckAt(onScreen(a.at - a.step * (1 - v.part), v), 0.34 * v.line, broken ? mix(c, float3(dot(c, float3(0.3))), 0.55) * 0.26 : c * 0.55 * fast);
}

vertex Stroke shotVertex(const device Shot* shots [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant float& tail [[buffer(3)]], constant uint& cools [[buffer(4)]],
                         uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Shot s = shots[i];
    const float lasts = float(s.lands - s.born), t = (since(s.born, v) * v.rate - momentOf(s.side >> 5)) / lasts;
    // No camera is quick enough for a bullet.
    if (s.lands <= s.born || t <= 0 || t > lingers(v) || !flies(s) || (v.optic != STRATEGIC && s.burst == 0) || (cools & 2 && s.burst == 0 && i % 3 != 0)) return noStroke();
    const bool wake = tail > 1;
    // What comes from guns that nobody sees is seen the longer on its way.
    const float back = max(t - (s.side >> 26 == STRIKES ? max(tail, 2.6) : tail) / lasts, 0.0);
    const float3 c = inkOf(s.side & 3, inks);
    const uint what = s.side >> 26;
    // Of shells on their way a camera catches one in three, thin and dim.
    if (FED && !cools && what != BALL && what != BULLET && i % 3 != 0) return noStroke();
    if (FED && !cools && (what == BALL || what == STRIKES || what == BULLET || what == GUN || what == SHELL || what == STEERED)) {
        // Whatever burns on its way burns itself into the picture; a round shot is a grey streak, and either is broad enough to be followed.
        const float far = max(distance(s.from, s.to), 0.1), up = 4 * t * (1 - t);
        const bool arcs = what == BALL || what == STRIKES || what == SHELL;
        // From near, tracer is a short dash that goes where it was aimed, and not a stick: no longer in the picture than from far.
        const float near = pixelsPerUnit(v) * 1728 / v.out.x;
        const float gone = max(t - (what == GUN ? min(46.0, 80 / near) : what == BULLET ? min(16.0, 26 / near) : what == STEERED ? 12.0 : what == BALL ? 7.0 : 9.0) / far, 0.0), wide = v.line * (what == BULLET || what == GUN ? (near > 3 ? 0.5 : 0.7) : what == BALL ? 0.8 + 0.6 * up : 0.45 + 0.25 * up);
        return strokeAt(arcs ? aloft(s, gone) : mix(s.from, s.to, gone), arcs ? aloft(s, t) : mix(s.from, s.to, t), wide, wide * 0.12, what == BALL && blastOf(s.burst) != 3 ? float3(0.42) * daylight(v, flatOf(v)) : v.optic == THERMAL ? heatOf(what == BULLET || what == GUN ? 1.6 : 0.9) : (what == BULLET && near > 3 ? float3(3.0, 1.8, 0.7) : what == BULLET || what == GUN ? float3(3.2, 2.5, 1.5) : float3(0.9, 0.7, 0.45)) / exposureOf(v), corner, v);
    }
    if (what != BALL && what != STRIKES && blastOf(s.burst) != 3) {
        // Drawn among the trails, to cool there, or as it flies.
        const bool wake = cools & 1;
        const float far = max(distance(s.from, s.to), 0.1), px = v.line / pixelsPerUnit(v), up = 4 * t * (1 - t);
        const float3 pale = mix(c, float3(dot(c, float3(0.33))), 0.45);
        // How long each is drawn, in units; how wide, at its head and its tail, in points; and what light it has.
        switch (what) {
            case ARROW: if (wake) return noStroke(); return strokeAt(aloft(s, max(t - 3.4 * px / far, 0.0)), aloft(s, t), v.line * 0.42, v.line * 0.2, seen(v, pale * 1.5, float3(0.02), 0.1), corner, v);
            case STONE: if (wake) return noStroke(); return strokeAt(mix(s.from, s.to, max(t - 1.2 * px / far, 0.0)), mix(s.from, s.to, t), v.line * 0.6, v.line * 0.5, seen(v, pale * 1.1, float3(0.05), 0.15), corner, v);
            case BOLT: if (wake) return noStroke(); return strokeAt(mix(s.from, s.to, max(t - 9 / far, 0.0)), mix(s.from, s.to, t), v.line * 0.8, v.line * 0.3, seen(v, c * 3.4, float3(0.03), 0.15), corner, v);
            case BOULDER: {
                if (wake) return noStroke();
                const float wide = max(v.line * 1.6, 2.2 * pixelsPerUnit(v)) * (1 + 0.8 * up);
                // On the map one sees whose stone it is and where it comes from.
                if (v.optic == STRATEGIC) return strokeAt(aloft(s, max(t - 13 * px / far, 0.0)), aloft(s, t), wide * 0.6, v.line * 0.12, c * 3.0, corner, v);
                return strokeAt(aloft(s, max(t - 0.7 * px / far, 0.0)), aloft(s, t), wide, wide, seen(v, pale * 2.6, float3(0.12) * daylight(v, 0.8), 0.2), corner, v);
            }
            case BULLET: return strokeAt(mix(s.from, s.to, max(t - (wake ? 30 : 13) / far, 0.0)), mix(s.from, s.to, t), v.line * (wake ? 0.3 : 0.5), v.line * 0.1, wake ? seen(v, c * 0.10, float3(0), 0) : seen(v, c * 3.4, float3(1.2, 0.8, 0.4), 1.2), corner, v);
            case GUN: return strokeAt(mix(s.from, s.to, max(t - (wake ? 90 : 40) / far, 0.0)), mix(s.from, s.to, t), v.line * (wake ? 0.5 : 1.0), v.line * 0.15, wake ? seen(v, c * 0.35, float3(0), 0) : seen(v, mix(c * 4, float3(4.0, 3.4, 2.4), 0.5), float3(3, 2.2, 1.2), 2.5), corner, v);
            case SHELL: return strokeAt(aloft(s, back), aloft(s, t), v.line * (wake ? 0.42 : 0.6 + 0.8 * up), v.line * 0.3, wake ? seen(v, c * 0.16, float3(0), 0) : seen(v, c * 3.2, float3(0.03), 0.7), corner, v);
            case STEERED: return strokeAt(mix(s.from, s.to, max(t - (wake ? 20 : 8) / far, 0.0)), mix(s.from, s.to, t), v.line * (wake ? 0.9 : 1.1), v.line * 0.3, wake ? seen(v, float3(0.5, 0.42, 0.40), float3(0), 0) : seen(v, float3(4.0, 3.0, 1.4), float3(3, 2, 1), 2.8), corner, v);
            // It weaves as it looks for its man, and drops on him at the end.
            default: {
                const float2 way = (s.to - s.from) / far, own = rand3(uint3(s.born, s.side >> 5, 5)).xy;
                const float back_ = max(t - (wake ? 9 : 2.0) * px / far, 0.0);
                #define WEAVES(k) (mix(s.from, s.to, (k)) + float2(-way.y, way.x) * (sin((k) * far * 0.028 + 6.3 * own.x) * 9 + sin((k) * far * 0.071 + 6.3 * own.y) * 3) * min(1.0, 6 * (k)) * min(1.0, 5 * (1 - (k))))
                const float2 a = WEAVES(back_), b = WEAVES(t);
                #undef WEAVES
                const float wide = max(v.line * 1.7, 1.3 * pixelsPerUnit(v));
                return strokeAt(a, b, wake ? v.line * 0.5 : wide, wake ? v.line * 0.2 : wide, wake ? seen(v, c * 0.30, float3(0), 0) : seen(v, mix(c, float3(1), 0.35) * 3.2, float3(0.34) * daylight(v, 1), 0.8), corner, v);
            }
        }
    }
    if (s.burst == 0) return strokeAt(mix(s.from, s.to, back), mix(s.from, s.to, t), v.line * 0.42, v.line * (wake ? 0.42 : 0.1), c * (wake ? 0.20 : 3.6), corner, v);
    if (blastOf(s.burst) == 3) return strokeAt(aloft(s, back), aloft(s, t), v.line * (wake ? 0.5 : 1.0), v.line * 0.4, seen(v, wake ? float3(0.9, 0.16, 0.02) : float3(4.0, 2.6, 0.8), float3(2.4, 1.3, 0.4) / exposureOf(v), 2.4), corner, v);
    const float up = 4 * t * (1 - t);
    return strokeAt(aloft(s, back), aloft(s, t), v.line * (wake ? 0.42 : 0.7 + 1.2 * up), v.line * (wake ? 0.42 : 0.45 + 0.8 * up), seen(v, c * (wake ? 0.22 : 3.4), float3(0.03) * daylight(v, flatOf(v)), 0.9), corner, v);
}

// The trails, cooling where they lie.
fragment float4 coolFragment(Whole in [[stage_in]], constant float& lost [[buffer(0)]]) { return lost; }
fragment float4 trailFragment(Whole in [[stage_in]], texture2d<float> trail [[texture(0)]]) {
    const float3 c = trail.read(uint2(in.at.xy)).rgb;
    return float4(c, saturate(3 * max(c.r, max(c.g, c.b))));
}
// Whole pixels are moved, never mixed, so that what is bent stays as sharp as it was.
kernel void present(texture2d<float> picture [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], texture2d<float> bend [[texture(2)]], constant Look& v [[buffer(0)]],
                    uint2 id [[thread_position_in_grid]]) {
    const float2 push = bend.sample(ground, (float2(id) + 0.5) / v.out).xy;
    float3 c = picture.read(uint2(clamp(int2(id) - int2(round(push)), int2(0), int2(v.out) - 1))).rgb;
    // `shown` turns what will not fit towards white; the less room there is, the sooner a flash is held down to keep its hue instead.
    c *= min(1.0, mix(1.9, BRIGHTEST, saturate((v.headroom - 1) / 3)) / max(max(c.r, max(c.g, c.b)), 1e-3));
    c = shown(c, v.headroom) * lit(v);
    out.write(float4(v.encoded ? linearToSRGB(saturate(c)) : c, 1), id);
}
