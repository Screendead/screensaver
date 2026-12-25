// What is about whatever flies: its fire, its trails, what falls from it and what bursts beside it (SkiesLayer.swift has the records).

struct Wisp { float2 a, b, lift; float born, life, size; uint kind, side, seed; };
constant uint TRACER = 0, CONTRAIL = 1, SMOULDER = 2, PLUME = 3, FLARE = 4, GRAZE = 5, WASH = 6, CABLE = 99;

vertex Stroke wispVertex(const device Wisp* wisps [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Wisp w = wisps[i];
    const float3 own = inkOf(w.side, inks);
    if (w.kind == CABLE) return strokeAt(w.a, w.b, v.line * w.size, v.line * w.size, seen(v, own * 0.7, float3(0.05), 0.3), corner, v);
    const float age = v.time - w.born, x = age / max(w.life, 1e-3);
    if (w.life <= 0 || x < 0 || x >= lingers(v)) return noStroke();
    const float3 u = rand3(uint3(w.seed, w.kind, 29));
    const float wide = w.size * v.line;
    float2 a = w.a, b = w.b;
    float broad = wide, tip = wide, there = 1, warm = 1;
    float3 ink = own, skin = 1;
    switch (w.kind) {
        case TRACER: {
            // A short burst: the shot itself, and a hair of light behind it.
            const float far = max(distance(a, b), 1.0), back = min(26 / far, 0.6);
            const float2 from = mix(w.a, w.b, saturate(x * (1 + back) - back)), to = mix(w.a, w.b, saturate(x * (1 + back)));
            a = from; b = to;
            tip = wide * 0.3;
            ink = mix(own, 1, 0.25) * 3.4; skin = float3(1.6, 1.1, 0.5); warm = 2.2;
            break;
        }
        case CONTRAIL: {
            const float2 drift = float2(6, 4) * age * (w.life > 3 ? 0.35 : 0.0);
            a += drift; b += drift;
            broad = tip = wide * (0.5 + 1.9 * x);
            there = (1 - x) * (1 - x) * smoothstep(0.0, 0.10, x) * (v.optic == SATELLITE ? 0.22 : 1.0);
            ink = mix(own, 0.6, 0.35) * 0.42; skin = daylight(v, 0.9) * 0.95; warm = 0.42;
            break;
        }
        case SMOULDER: {
            const float2 drift = (u.xy - 0.5) * 7 * x + float2(5, 3.5) * age, on = (b - a) * 0.25 * x;
            a += drift - on; b += drift + on;
            broad = tip = wide * (0.8 + 1.1 * min(x * 4, 1.0)) * (1 - 0.5 * x);
            there = min(1.0, 2.2 * (1 - x));
            ink = x < 0.22 ? ember(x * 3.2) * (0.6 + 0.5 * u.z) : mix(float3(0.20, 0.05, 0.10), float3(0.055, 0.05, 0.085), saturate(x * 1.6));
            skin = daylight(v, 0.6) * 0.05 + (x < 0.12 ? float3(1.4, 0.5, 0.08) : 0); warm = mix(2.4, 0.45, saturate(x * 3));
            break;
        }
        case PLUME: {
            const float2 drift = float2(4, 3) * age + (FED ? 0 : (u.xy - 0.5) * 2 * x), on = (b - a) * (FED ? 0.0 : 0.12);
            // The camera sees one trail and not its pieces: each end goes where the next one's begins, astray in the air more the older it is.
            #define FRAYS(p) (((float2(lattice((p) / 46, 71), lattice((p) / 46 + 9, 71)) - 0.5) * 26 + (float2(lattice((p) / 13, 72), lattice((p) / 13 + 5, 72)) - 0.5) * 11) * x)
            a += drift - on + (FED ? FRAYS(w.a) : 0); b += drift + on + (FED ? FRAYS(w.b) : 0);
            #undef FRAYS
            broad = tip = wide * (FED ? 1.5 + 7 * x : 0.8 + 0.9 * x);
            there = FED ? 0.62 * pow(1 - x, 1.4) : (1 - x) * (1 - 0.3 * x);
            ink = x < 0.05 ? float3(4, 3, 1.4) : mix(float3(0.62, 0.55, 0.60), own * 0.22, saturate(x * 1.7));
            skin = x < 0.04 ? float3(3, 2.4, 1.4) : daylight(v, 0.95) * 0.6; warm = mix(2.8, 0.42, saturate(x * 6));
            break;
        }
        case FLARE: {
            const float2 at = w.a + w.b * (1 - exp(-1.9 * age)) / 1.9, now = w.b * exp(-1.9 * age);
            b = at; a = at - now * 0.05;
            if (distance(a, b) * pixelsPerUnit(v) < wide) a = b - float2(1, 0) * wide / pixelsPerUnit(v) * 0.9;
            const float flick = 0.75 + 0.25 * sin(age * 70 + 40 * u.x);
            broad = wide * (1 - 0.55 * x) * flick; tip = broad * 0.5;
            ink = float3(4, 3.0, 1.5) * (1 - 0.5 * x); skin = float3(3.2, 2.8, 2.2); warm = 4 * (1 - 0.6 * x);
            break;
        }
        case GRAZE: {
            const float2 out = turned(6.2831853 * u.x) * (10 + 24 * u.y) + w.b * 0.7, at = w.a + out * (1 - exp(-7 * age)) / 7;
            b = at; a = at - out * exp(-7 * age) / 40;
            broad = max(wide * (1 - x), 0.2); tip = broad * 0.5;
            ink = ember(x * 0.8); skin = daylight(v, 0.7) * float3(0.55, 0.45, 0.33); warm = 1.8 * (1 - x);
            break;
        }
        default: {
            // The grass laid flat and the dust that runs out under a rotor.
            const float2 dir = turned(6.2831853 * u.x), at = w.a + dir * (9 + 34 * (1 - exp(-2.2 * age))) + w.b * 5 * age;
            const float2 round_ = float2(-dir.y, dir.x);
            b = at + round_ * 2.2; a = at - round_ * 2.2;
            broad = tip = wide * (1 - 0.6 * x);
            there = smoothstep(0.0, 0.15, x) * (1 - x) * 0.9;
            ink = mix(float3(0.42, 0.34, 0.40), own * 0.5, 0.4); skin = daylight(v, 0.9) * float3(0.62, 0.52, 0.38); warm = 0.42;
        }
    }
    // Smoke has no edge for a camera, which its half width says by being less than nothing.
    const bool soft = FED && (w.kind == CONTRAIL || w.kind == SMOULDER || w.kind == PLUME);
    Stroke s = strokeAt(a, b, broad * (soft ? 1.7 : 1.0), tip * (soft ? 1.7 : 1.0), seen(v, ink, skin, warm), corner, v);
    s.ink.a *= saturate(there);
    if (soft) s.half_ = -s.half_;
    return s;
}
fragment float4 wispFragment(Stroke in [[stage_in]]) {
    const float off = in.across / min(in.half_, -0.5), a = in.ink.a * (in.half_ < 0 ? pow(saturate(1 - off * off), 1.5) : saturate(in.half_ + 0.5 - abs(in.across)));
    return float4(in.ink.rgb * a, a);
}

// Flak: a flash, and then a black tuft that hangs, comes apart and drifts off. On the map it is a ragged hole with a few sparks of the battery's colour round it.
struct Tuft { float2 at, wind; float lift, born, size; uint side, seed, spare; };
struct Puffed { float4 at [[position]]; float2 from; float age [[flat]]; float size [[flat]]; float3 own [[flat]]; uint seed [[flat]]; };
constant float HANGS = 3.4;
vertex Puffed tuftVertex(const device Tuft* tufts [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Tuft t = tufts[i];
    const float age = v.time - t.born;
    if (t.size <= 0 || age < 0 || age > HANGS * lingers(v)) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0 };
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1) * t.size * 2.1;
    return { float4(onScreen(t.at + t.wind * 7 * age + o, v), 0, 1), o, age, t.size, inkOf(t.side, inks), t.seed };
}
fragment float4 tuftFragment(Puffed in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v), far = length(in.from), x = in.age / HANGS;
    const float3 own = rand3(uint3(in.seed, 8, 2));
    const float2 dir = in.from / max(far, 1e-3);
    if (v.optic == THERMAL) {
        // A wink, and a scrap of warm smoke that is cold and gone within two seconds.
        const float open = in.size * (0.35 + 0.40 * (1 - exp(-in.age * 6)) + 0.12 * in.age) * (0.6 + 0.8 * lattice(dir * 2.6 + own.zx * 30, in.seed + 2)), torn = 0.6 * lattice(in.from / 2.0 + own.xy * 60, in.seed) + 0.4 * lattice(in.from / 0.8 + own.yz * 60, in.seed + 1);
        const float thick = smoothstep(1.05, 0.10, far / open + 1.2 * (torn - 0.5)), hot = exp(-in.age * 3.5), a = thick * pow(saturate(1 - in.age / 2.0), 1.5) * (0.45 + 0.55 * hot);
        const float glare = far * (0.5 + 1.2 * torn) / in.size, flash = exp(-in.age / 0.03) * exp(-3 * glare * glare / 0.12);
        return mix(float4(heatOf(0.36 + 1.0 * hot * thick), 1) * a, float4(heatOf(2.2), 1), saturate(flash * 1.5));
    }
    if (in.age < 0.09) {
        const float n = 6 + floor(own.x * 4), saw = abs(fract(atan2(dir.y, dir.x) / 6.2831853 * n + own.y) - 0.5) * 2, edge = in.size * (0.32 + 1.1 * pow(saw, 3.0));
        const float a = saturate((edge - far) * px * 0.7 + 0.5);
        return float4(seen(v, float3(4, 2.8, 1.0), float3(2.6, 1.7, 0.7), 3) * a, a);
    }
    const float open = 0.62 + 0.38 * (1 - exp(-in.age * 5)) + 0.25 * x, rough = lattice(in.from / 2.3 + own.xy * 60, in.seed) * 0.6 + lattice(in.from / 1.1 + own.yz * 60, in.seed + 1) * 0.4;
    const float edge = in.size * open * (0.45 + 0.75 * lattice(dir * 2.6 + own.zx * 30, in.seed + 2));
    // It is eaten away from within, a scrap at a time.
    const float body = saturate((edge - far) * px * 0.8 + 0.5) * step(x * 1.25 - 0.18, rough), rim = body * saturate(1.6 - (edge - far) * px / max(v.line, 1.0));
    if (body <= 0) return 0;
    const float hot = saturate(1 - in.age * 3);
    const float3 ink = mix(float3(0.030, 0.018, 0.045), in.own * 0.75 * (1 - 0.7 * x), rim) + float3(1.6, 0.35, 0.04) * hot * rough;
    const float3 skin = daylight(v, 0.8) * 0.045 + float3(1.2, 0.4, 0.05) * hot * rough;
    const float a = body;
    return float4(seen(v, ink, skin, mix(0.4, 1.8, hot)) * a, a);
}

// What comes down: bombs, and men under parachutes; and the shadow of each, that waits for it on the ground.
struct Falling { float2 at, head; float lift, down, size; uint kind, side, seed; };
struct Fallen { float4 at [[position]]; float2 from; float2 half_ [[flat]]; float3 own [[flat]]; float down [[flat]]; float turn [[flat]]; uint kind [[flat]]; uint shade [[flat]]; };
static Fallen fallAt(Falling f, bool shade, constant Look& v, constant float4* inks, uint corner) {
    const float px = pixelsPerUnit(v), near = 1 + 0.0012 * f.lift;
    const bool chute = f.kind == 2;
    // A canopy opens in its first moments.
    const float2 half_ = chute ? float2(3.4 * near * smoothstep(0.0, 0.09, f.down)) : max(float2(0.145, 0.045) * f.size * near, float2(1.15, 0.42) * v.line / px);
    const float2 o = (half_ + 1.5 / px) * float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1), at = f.at + (shade ? shadowOf(v) * f.lift : 0);
    if (lingers(v) < 0.5) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0, 0 };
    return { float4(onScreen(at + f.head * o.x + float2(-f.head.y, f.head.x) * o.y, v), 0, 1), o, half_, inkOf(f.side, inks), f.down, rand3(uint3(f.seed, 3, 3)).x, f.kind, shade };
}
vertex Fallen fallVertex(const device Falling* falls [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) { return fallAt(falls[i], false, v, inks, corner); }
vertex Fallen fallShadeVertex(const device Falling* falls [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) { return fallAt(falls[i], true, v, inks, corner); }
fragment float4 fallFragment(Fallen in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v);
    if (in.kind == 2) {
        const float far = length(in.from), r = in.half_.x, a = saturate((r - far) * px + 0.5);
        if (in.shade) return float4(seen(v, in.own * 0.07, float3(0.02), 0.2) * a, a) * (v.optic == THERMAL ? 0.0 : v.optic == SATELLITE ? 0.55 : 1.0);
        const float gore = abs(fract(atan2(in.from.y, in.from.x) / 6.2831853 * 8 + in.turn) - 0.5) * 2, rib = saturate(1.2 - gore * far * 0.8 * px / max(v.line, 1.0)), rim = saturate(1.3 - (r - far) * px / max(v.line * 0.8, 1.0));
        // Cold silk, thin enough to see that somebody hangs under it.
        if (v.optic == THERMAL) return float4(heatOf(mix(0.27 + 0.10 * gore, 0.66, smoothstep(0.9, 0.4, length(in.from - 0.5)))), 1) * a * mix(0.55, 1.0, smoothstep(0.9, 0.4, length(in.from - 0.5)));
        const float lit = 0.75 + 0.35 * dot(in.from / max(r, 1e-3), -SUNWARD);
        return float4(seen(v, in.own * (rim > 0.3 ? 2.6 * rim : rib > 0.4 ? 0.7 : 0.10), daylight(v, lit) * mix(float3(0.24, 0.235, 0.20), in.own, 0.10) * (0.75 + 0.25 * gore), 0.5 + 0.12 * (1 - far / r)) * a, a);
    }
    // A bomb is blunt before and has fins behind.
    const float2 q = in.from / in.half_;
    const float wide = q.x > 0.35 ? sqrt(saturate(1 - pow((q.x - 0.35) / 0.65, 2))) : q.x < -0.62 ? 1.0 : 0.72 + 0.28 * smoothstep(-0.6, 0.1, q.x), a = saturate((wide - abs(q.y)) * in.half_.y * px + 0.5) * saturate((1 - abs(q.x)) * in.half_.x * px + 0.5);
    if (in.shade) return float4(seen(v, in.own * 0.45, float3(0.015), 0.2) * a, a) * (v.optic == THERMAL ? 0.0 : v.optic == SATELLITE ? 0.6 : 1.0);
    return float4(seen(v, mix(in.own, 1, 0.35) * 2.2, daylight(v, 0.5) * 0.16, 0.45) * a, a);
}

// A net on poles over a gun, that small drones run into: a mesh that sags between its corners.
struct Netted { float4 at [[position]]; float2 on; float3 own [[flat]]; };
vertex Netted netVertex(constant float4* nets [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const float2 o = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1), way = turned(nets[i].w * 1.7);
    return { float4(onScreen(nets[i].xy + (way * o.x + float2(-way.y, way.x) * o.y) * 15, v), 0, 1), o, inkOf(uint(nets[i].z), inks) };
}
fragment float4 netFragment(Netted in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v) * 15, sag = 0.12;
    const float2 q = in.on * (1 + sag * (1 - in.on.yx * in.on.yx) * abs(in.on)), edge = 1 - abs(in.on) - sag * 0.6 * (1 - in.on.yx * in.on.yx);
    if (min(edge.x, edge.y) < 0) return 0;
    const float2 f = abs(fract(q * 4 + 0.5) - 0.5) / 4 * px;
    const float mesh = saturate(0.5 * v.line * 0.5 + 0.5 - min(f.x, f.y)) * smoothstep(9.0, 26.0, px), rim = saturate(v.line * 0.5 + 0.5 - min(edge.x, edge.y) * px);
    const float a = max(mesh * 0.45, rim * 0.6) * smoothstep(0.3, 0.7, v.dawn) * (1 - smoothstep(0.4, 0.9, v.dusk));
    return float4(seen(v, in.own * 0.8, daylight(v, 0.8) * float3(0.10, 0.12, 0.07), 0.24) * a, a);
}
// The shadow of what falls, for the pass that gathers all shadows by daylight.
fragment float fallUmbraFragment(Fallen in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float px = pixelsPerUnit(v);
    if (in.kind == 2) return saturate((in.half_.x - length(in.from)) * px + 0.5) * 0.75;
    const float2 d = in.half_ - abs(in.from);
    return saturate(min(d.x, d.y) * px + 0.5) * 0.8;
}
