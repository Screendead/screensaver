// Where the light goes. Every ray is followed to its end within the frame, since light is that fast, and splits at each crack it meets. It
// carries how wide a strip of its beam it stands for and how fast that widens, so a curved crack focuses the light and fans it out exactly.

// Writes each piece into the map.
kernel void lay(device const Shard* shards [[buffer(0)]], device ushort* map [[buffer(1)]], device uchar* blocks [[buffer(2)]], constant Moment& m [[buffer(3)]], uint i [[thread_position_in_grid]]) {
    const Shard s = shards[i];
    if (s.young < 0 || min(s.full[0], s.full[1]) > CLOSING) return;
    const float2 a = s.a, d = float2(s.b) - a;
    const int n = int(ceil(max(length(d), 0.01) * 6)), across = (int(m.sheet.x) + BLOCK - 1) / BLOCK;
    for (int k = 0; k <= n; k++) {
        const int2 c = int2(floor(a + d * (float(k) / n)));
        if (any(c < 0) || any(c >= int2(m.sheet))) continue;
        map[c.y * int(m.sheet.x) + c.x] = ushort(i);
        blocks[c.y / BLOCK * across + c.x / BLOCK] = 1;
    }
}

static inline float crossed(float2 a, float2 b) { return a.x * b.y - a.y * b.x; }

struct Hit { float far, v; uint id; };
// The first crack on the way, or the border: block by block, and square by square only where there is something in one.
static inline Hit next(device const Shard* shards, device const ushort* map, device const uchar* blocks, float2 sheet, float2 at, float2 way, uint last) {
    const int2 size = int2(sheet), grid = (size + BLOCK - 1) / BLOCK, to = int2(sign(way));
    const float2 inv = 1 / select(way, float2(1e-7), abs(way) < 1e-7), edge = (select(float2(0), sheet, way > 0) - at) * inv;
    Hit hit = { max(min(edge.x, edge.y), 0.0), 0, 0 };
    const float far = hit.far, tree = shards[last].tree, along = shards[last].along;
    uint seen = last;
    float t = 0;
    for (int j = 0; j < 700 && t < far; j++) {
        const float2 p = at + way * (t + 1e-3);
        const int2 b = int2(floor(p / BLOCK));
        if (any(b < 0) || any(b >= grid)) break;
        const float2 away = (select(float2(b), float2(b + 1), way > 0) * BLOCK - at) * inv;
        const float out = min(away.x, away.y);
        if (blocks[b.y * grid.x + b.x]) {
            int2 c = int2(floor(p));
            float2 n = (select(float2(c), float2(c + 1), way > 0) - at) * inv;
            for (int k = 0; k < 24; k++) {
                if (all(c >= 0) && all(c < size)) {
                    const uint id = map[c.y * size.x + c.x];
                    if (id != 0 && id != seen) {
                        const Shard s = shards[id];
                        const float2 d = float2(s.b) - float2(s.a), o = float2(s.a) - at;
                        const float x = crossed(way, d);
                        if (abs(x) > 1e-6) {
                            // A little beyond its ends as well, or light would slip through where two pieces join.
                            const float q = crossed(o, d) / x, v = crossed(o, way) / x, slack = 0.8 / max(length(d), 0.5);
                            const bool joins = last != 0 && q < 1.6 && s.tree == tree && abs(s.along - along) < 14;
                            if (q > 0.02 && !joins && q < hit.far && v > -slack && v < 1 + slack) hit = { q, saturate(v), id };
                        }
                        seen = id;
                    }
                }
                const float e = min(n.x, n.y);
                if (e >= out || e > hit.far + 1.5) break;
                if (n.x < n.y) { n.x += abs(inv.x); c.x += to.x; } else { n.y += abs(inv.y); c.y += to.y; }
            }
            if (hit.id != 0 && hit.far <= out + 1.5) return hit;
        }
        t = max(out, t + 1e-3);
    }
    return hit;
}

// `gone`: how far it has come from its lamp.
struct Ray { float2 at, way; float wide, widens, fan, fans, power; uint last; float gone; };
// Cauchy's curve for a dense flint, steepened.
static inline float indexOf(float hue) { return 1.5 + 0.16 * (hue * hue * 0.6 + hue * 0.4 - 0.35); }

// A crack where a ray meets it: two faces with a thin gap of air between them, or of melt. `along`: the way it runs, `bend` how fast that turns
// per unit, `flat` square to the straight piece that stands for it.
struct Face {
    float2 along, flat;
    float bend, gap, wedge, pitch, wet, stands;
    float shut() const thread { return 1 - (1 - wet) * stands; }    // how little it does to what goes through
};

// The part of the light that is turned back.
static inline float turned(thread const Face& f, float into, float hue) {
    const float glass = indexOf(hue), air = mix(1.0, glass, f.wet), nm = 650 - 240 * hue, beyond = glass / air * sqrt(max(1 - into * into, 0.0));
    // Total reflection, but for what tunnels through a gap thinner than the light is long.
    if (beyond >= 1) return f.stands * (1 - exp(-4 * M_PI_F * f.gap / nm * sqrt(beyond * beyond - 1) * air));
    // Fresnel's at both faces, and the two reflections interfere: a soap film's colours.
    const float out = sqrt(1 - beyond * beyond), rs = (glass * into - air * out) / (glass * into + air * out), rp = (air * into - glass * out) / (air * into + glass * out);
    const float r = 0.5 * (rs * rs + rp * rp), q = sin(2 * M_PI_F * air * f.gap * out / nm), k = 4 * r * q * q;
    return f.stands * k / ((1 - r) * (1 - r) + k);
}
// How square to the crack a ray comes, 0 along it and 1 straight at it; and on which side of it.
static inline float2 meeting(thread const Face& f, float2 way) {
    const float side = dot(way, f.flat) > 0 ? 1 : -1;
    return float2(max(dot(way, float2(-f.along.y, f.along.x)) * side, 0.03), side);
}
// The unit of the crack that a unit across the beam covers.
static inline float footing(thread const Face& f, float2 way) { const float x = crossed(way, f.along); return 1 / (x < 0 ? min(x, -0.03) : max(x, 0.03)); }

// Turned back by a mirror that bends: twice its bend goes into how the strip widens. `r` is at the crack already.
static inline Ray mirrored(Ray r, thread const Face& f) {
    const float2 n = float2(-f.along.y, f.along.x), side = meeting(f, r.way);
    const float2 way = r.way - 2 * dot(r.way, n) * n;
    const float over = dot(way, f.flat) * side.y;
    r.widens = 2 * f.bend * r.wide * footing(f, r.way) - r.widens;
    (r.wide = -r.wide, r.fan = -r.fan, r.fans = -r.fans);
    // Never through the straight piece that the bent mirror stands for.
    r.way = over > -0.01 ? normalize(way - f.flat * side.y * (over + 0.01)) : way;
    return r;
}
// Let through: by the order that the ribs on the faces throw it into, sin(out) = sin(in) + order * wavelength / pitch, and through a thin prism.
// `step`: how far its colour is from the next one's. False if there is no such order.
static inline bool passed(thread Ray& r, thread const Face& f, float hue, float step, int order) {
    const float glass = indexOf(hue), shut = f.shut(), air = mix(1.0, glass, shut), nm = 650 - 240 * hue;
    const float2 n = float2(-f.along.y, f.along.x), m = meeting(f, r.way);
    const float push = order == 0 ? 0 : order * (1 - shut) * 0.001 / f.pitch, sine = dot(r.way, f.along) + push * nm;
    if (abs(sine) > 0.995) return false;
    const float out = sqrt(1 - sine * sine), narrows = m.x / out, turn = (glass - air) * f.wedge * m.y, foot = r.wide * footing(f, r.way);
    float2 way = f.along * sine + n * m.y * out;
    way = float2(cos(turn) * way.x - sin(turn) * way.y, sin(turn) * way.x + cos(turn) * way.y);
    const float over = dot(way, f.flat) * m.y;
    r.widens = narrows * (r.widens - f.bend * foot) + f.bend * foot;
    r.fans = narrows * r.fans + m.y * push * 240 * step / out + 0.16 * (1.2 * hue + 0.4) * (1 - shut) * f.wedge * m.y * step;
    (r.wide /= narrows, r.fan /= narrows);
    r.way = over < 0.01 ? normalize(way + f.flat * m.y * (0.01 - over)) : way;
    return true;
}

// The crack's own smooth curve, and the shallow waves that a running crack leaves on its faces.
static inline Face faceOf(device const Shard* shards, uint id, float v, float gone) {
    const Shard s = shards[id];
    const float2 d = float2(s.b) - float2(s.a);
    const float len = max(length(d), 0.01), run = s.along + v * len, wet = wetness(s.full[0], s.full[1], v), high = 0.03 * (1 - wet), f = s.tree * 1.7;
    const float turn = mix(s.heading[0], s.heading[1], v) + high * (0.7 * sin(run / 13 + f) + 0.3 * sin(run / 4.3 + f * 2.3));
    const float bend = (s.heading[1] - s.heading[0]) / len + high * (0.7 / 13 * cos(run / 13 + f) + 0.3 / 4.3 * cos(run / 4.3 + f * 2.3));
    return { float2(cos(turn), sin(turn)), float2(-d.y, d.x) / len, bend, s.gap * smoothstep(0.0, 0.05, s.young), s.wedge, s.pitch, wet, standing(gone) };
}

// A ray as it leaves its lamp, and its colour. The same number has the same place in the beam for good: as the lamp turns, all of its light turns.
static inline Ray sent(constant Lamp& l, uint j, uint k, thread float& hue) {
    const uint place = j / l.hues, places = l.rays / l.hues;
    const float f = (place + 0.5) / places, q = f - 0.5;
    hue = l.hues > 1 ? saturate(l.hue + ((float(j % l.hues) + fract(place * 0.618034)) / l.hues - 0.5) * l.band) : l.hue;
    Ray r = { l.at, 0, 0, 0, 0, 0, l.power / l.rays, 0, 0 };
    float a = l.way;
    if (k == LASER) {                       // brightest in the middle, as a laser is
        a += q * l.spread;
        r.at += float2(-sin(a), cos(a)) * q * l.wide;
        (r.wide = l.wide / places, r.widens = l.spread / places, r.power *= 1.6 * exp(-q * q * 9));
    } else if (k == POINT) {
        (a += f * 2 * M_PI_F, r.widens = 2 * M_PI_F / places);
    } else {                                // from all along a glowing bar, and most of it straight on
        const float x = fract(j * 0.7548776662) - 0.5, y = fract(j * 0.5698402910) - 0.5, k = 1 - 4 * x * x, c = cos(M_PI_F * y);
        r.at += float2(-sin(a), cos(a)) * x * l.wide;
        a += y * l.spread;
        (r.wide = 20, r.widens = 0.024, r.power *= k * k * c * c * 5);
    }
    r.way = float2(cos(a), sin(a));
    return r;
}
// Takes a ray that begins outside the sheet to where it comes in. False if it never does.
static inline bool entered(thread Ray& r, float2 sheet) {
    const float2 inv = 1 / select(r.way, float2(1e-7), abs(r.way) < 1e-7), p = -r.at * inv, q = (sheet - r.at) * inv, near = min(p, q), away = max(p, q);
    const float in = max(near.x, near.y);
    if (in <= 0) return true;
    r.at += r.way * in;
    r.wide += r.widens * in;
    return in < min(away.x, away.y);
}

kernel void trace(device const Shard* shards [[buffer(0)]], device const ushort* map [[buffer(1)]], device const uchar* blocks [[buffer(2)]], device Strip* strips [[buffer(3)]],
                  device atomic_uint* counts [[buffer(4)]], device atomic_uint* tally [[buffer(5)]], constant Moment& m [[buffer(6)]], uint i [[thread_position_in_grid]]) {
    uint li = 0;
    while (li + 1 < m.lamps && i >= m.lamp[li + 1].first) li++;
    constant Lamp& l = m.lamp[li];
    if (l.power <= 0 || i - l.first >= l.rays) return;
    float hue;
    const uint j = i - l.first;
    Ray stack[14];
    stack[0] = sent(l, j, l.kind, hue);
    if (!entered(stack[0], m.sheet)) return;
    const float whole = l.power / l.rays, cut = whole * (l.kind == LASER ? 0.02 : l.kind == POINT ? 0.08 : 0.15), step = l.hues > 1 ? l.band / l.hues : 0;
    const float3 c = hueOf(hue), dice = rand3(uint3(j, li, 3));
    int top = 1;
    for (int e = l.kind == LASER ? 24 : l.kind == POINT ? 8 : 4; e > 0 && top > 0; e--) {
        Ray r = stack[--top];
        const Hit h = next(shards, map, blocks, m.sheet, r.at, r.way, r.last);
        // What is too faint to follow fades out before it is let go, so that none of it goes out at once.
        const float power = r.power * smoothstep(cut, cut * 3, r.power);
        const uint k = atomic_fetch_add_explicit(&counts[l.kind], 1, memory_order_relaxed);
        if (k < ROOM) strips[l.kind * ROOM + k] = { r.at, r.way, h.far, r.wide, r.widens, r.fan, r.fans, power, hue, 0 };
        if (h.id == 0) continue;
        const Face f = faceOf(shards, h.id, h.v, r.gone + h.far);
        if (l.kind == LASER) {              // the washes light a crack from around it (Faces.metal)
            const uint3 v = uint3(c * power * 4e5 * (1 - f.wet) + dice);
            const uint to = h.id * 6 + (dice.x < h.v ? 3 : 0);
            for (uint q = 0; q < 3; q++) atomic_fetch_add_explicit(&tally[to + q], v[q], memory_order_relaxed);
        }
        r.at += r.way * h.far;
        (r.wide += r.widens * h.far, r.fan += r.fans * h.far, r.power *= exp(-h.far / FADES) * 0.95, r.last = h.id, r.gone += h.far);
        const float back = turned(f, meeting(f, r.way).x, hue);
        if (r.power * back > cut && top < 13) { stack[top] = mirrored(r, f); stack[top++].power *= back; }
        r.power *= 1 - back;
        const float shut = f.shut();
        const int orders = f.pitch > 0 && shut < 1 ? 2 : 0;
        for (int o = -orders; o <= orders && top < 13; o++) {
            Ray on = r;
            on.power *= orders == 0 ? 1 : o == 0 ? mix(0.62, 1.0, shut) : (abs(o) == 1 ? 0.14 : 0.05) * (1 - shut);
            if (on.power > cut && passed(on, f, hue, step, o)) stack[top++] = on;
        }
    }
}

// How many strips of each kind there are to draw.
kernel void deal(device uint* counts [[buffer(0)]], device uint4* draws [[buffer(1)]], uint i [[thread_position_in_grid]]) {
    draws[i] = uint4(4, min(counts[i], ROOM), 0, 0);
    counts[i] = 0;
}
// The laser light on either half of each piece, evened out over a thirtieth of a second.
kernel void settle(device const Shard* shards [[buffer(0)]], device uint* tally [[buffer(1)]], device float4* lit [[buffer(2)]], constant Moment& m [[buffer(3)]], uint i [[thread_position_in_grid]]) {
    const Shard s = shards[i];
    const float keep = s.young < m.dt * 1.5 ? 0 : exp(-m.dt * 30);
    for (uint h = 0; h < 2; h++) {
        const uint k = i * 6 + h * 3;
        const float3 c = float3(tally[k], tally[k + 1], tally[k + 2]) / (2e5 * max(distance(float2(s.a), float2(s.b)), 0.5));
        tally[k] = tally[k + 1] = tally[k + 2] = 0;
        lit[i * 2 + h] = float4(keep > 0 ? mix(c, lit[i * 2 + h].rgb, keep) : c, 0);
    }
}
