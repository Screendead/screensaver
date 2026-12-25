// What men have built (Work, in Sources/StrataCore/Battle/Work.swift). Battle.metal takes this file in twice: first what works are to the soldiers,
// which the kernels of their tick need; then, further down, how works are drawn, which needs the look and the optics.
#ifndef WORKS_FOR_SOLDIERS
#define WORKS_FOR_SOLDIERS

// Field.built, laid by Works.swift: of each cell of the ground, r, how much of what is shot across it never arrives; g, how it shelters whoever stands in
// it; b, how it hinders horse; a, how high men stand on it, of 4 units. Nobody asks unless Rules.works says that something is built.
constexpr sampler worksCells(filter::nearest, address::clamp_to_edge);
static inline float4 builtAt(texture2d<float> built, float2 at, constant Rules& r) { return built.sample(worksCells, at / r.size, level(0)); }
// How much of a shot does its work on a man: whatever stands across the last 16 units of its way may stop it, and what he stands in shelters him
// (Field.through says the same to the staff).
static float shotThrough(texture2d<float> built, float2 from, float2 to, constant Rules& r) {
    const float2 d = to - from;
    const float far = length(d);
    float stops = 0;
    for (float back = 2; back <= min(16.0, far - 3); back += 2) stops = max(stops, builtAt(built, to - d / far * back, r).r);
    return (1 - stops) * (1 - builtAt(built, to, r).g);
}
// What the men's own kernel asks where something is built, each in place of a number it works out itself where nothing is. They are called, not
// built into it, and give whole values back: so the sums of a battle without works stay to the last bit what they were before there were any.
// How far a man shoots from where he stands, and how much a blow tells from above or below.
[[gnu::noinline]] static float worksReach(texture2d<float> built, float2 at, float range, constant Rules& r) { return range * 1.15 * (1 + 0.4 * builtAt(built, at, r).a); }
[[gnu::noinline]] static float worksBlow(texture2d<float> built, texture2d<float> relief, float2 at, float2 other, constant Rules& r) {
    const float lift = 4 * (builtAt(built, at, r).a - builtAt(built, other, r).a), above = relief.sample(ground, at / r.size, level(0)).r - relief.sample(ground, other / r.size, level(0)).r + lift;
    // In a siege (works 3) whoever stands on a wall has far the better of whoever climbs it.
    return clamp(1 + 0.2 * above, 0.6, 1.5) * (r.works == 3 ? (lift > 2 ? 1.5 : lift < -2 ? 0.6 : 1.0) : 1.0);
}
// All else that works do to men is done by kernels of their own, which run only where something is built, between the men's kernels and on what those
// read: nothing in the men's own is changed for it.
// Before the shots of a tick come down: those that something stops go no further than the muzzle, where nobody is hit.
kernel void ward(device Shot* shots [[buffer(0)]], constant Rules& r [[buffer(1)]], texture2d<float> built [[texture(0)]], uint i [[thread_position_in_grid]]) {
    const Shot s = shots[i];
    if (s.lands != r.n || (s.burst & 1023) > 0) return;
    if (rand3(uint3(s.side, s.born, r.seed ^ 0x57a11)).y >= shotThrough(built, s.from, s.to, r)) shots[i].to = s.from;
}
// Before the men move: whoever stands in shelter is given beforehand what the bursts of the tick would take from him and his shelter spares him; horse that
// ride onto stakes, or into wire, are stopped there, and the faster they came the worse for them; and foot are held up by what is harder to cross than
// any ground.
// In two makes, as the men's own (Fight.metal).
template <bool RICH>
kernel void shieldOf(device Soldier* men [[buffer(0)]], const device uint* start [[buffer(1)]], constant Drill* drills [[buffer(2)]], const device Burst* bursts [[buffer(3)]],
                   constant Rules& r [[buffer(4)]], texture2d<float> built [[texture(0)]], texture2d<float> land [[texture(1)]], uint i [[thread_position_in_grid]]) {
    if (i >= start[r.cells.x * r.cells.y]) return;
    Soldier a = men[i];
    const float4 here = builtAt(built, a.at, r), lies = land.sample(ground, a.at / r.size, level(0));
    if (all(here == 0)) return;
    constant Drill& d = drills[kindOf(a.mood)];
    const uint arm = d.arm;
    // A tank rolls over what men have dug and strung.
    if (RICH && d.long_ > 0 && d.armour > 1.5) return;
    if (here.g > 0) {
        float spared = 0;
        for (uint k = 0; k < r.bursts; k++) {
            const device Burst& b = bursts[(r.n % BURST_TICKS) * r.bursts + k];
            if (b.size <= 0) break;
            const float far = distance(a.at, b.at) / b.size;
            if (far < 1) spared += b.hurt * (1 - far * far) * (1 - 0.5 * lies.g) * (RICH && d.low < 1 && length_squared(a.speed) < 25 ? mix(1.0, d.low, 0.7) : 1.0) / d.health;
        }
        a.health += spared * here.g;
    }
    if (arm == HORSE && here.b > 0) {
        a.health -= here.b * 0.004 * max(length(a.speed) - 10, 0.0) / d.health;
        a.speed *= 1 - 0.9 * here.b;
    } else if (lies.r * 1.25 < 0.3) a.speed *= max(lies.r * 1.25 / 0.3, 0.2);
    men[i] = a;
}

template [[host_name("shield")]] kernel decltype(shieldOf<false>) shieldOf<false>;
template [[host_name("shieldRich")]] kernel decltype(shieldOf<true>) shieldOf<true>;

// After the men have moved, in a siege: whoever has a wall to keep goes no further than its middle, whomever he is after; and who has been carried out over it comes
// back at a run. `corners`: of the wall, in order round it.
kernel void hem(device Soldier* men [[buffer(0)]], const device Post* posts [[buffer(1)]], constant float2* corners [[buffer(2)]], constant Rules& r [[buffer(3)]], constant uint& n [[buffer(4)]],
                uint i [[thread_position_in_grid]]) {
    Soldier a = men[i];
    if (!(a.mood & LIVING) || !(posts[a.unit].flags & HEMMED)) return;
    bool in = false;
    float near = 1e9;
    float2 to = 0;
    for (uint k = 0, j = n - 1; k < n; j = k++) {
        const float2 p = corners[k], q = corners[j], along = q - p, on = p + along * saturate(dot(a.at - p, along) / dot(along, along));
        const float far = distance(a.at, on);
        if (far < near) { near = far; to = on; }
        if ((p.y > a.at.y) != (q.y > a.at.y) && a.at.x < along.x * (a.at.y - p.y) / along.y + p.x) in = !in;
    }
    if (in) return;
    const float2 back = (to - a.at) / max(near, 0.01);
    a.at += back * min(near + 0.1, 1.2);
    a.step += back * min(near + 0.1, 1.2);
    a.speed -= back * min(dot(a.speed, back), 0.0);
    men[i] = a;
}

// A work as the GPU is told of it (Works.Laid). kind: Work.Kind, and from bit 8 that it is open, that it is down, that it carries men over.
struct Laid { float2 a, b; float half_, stands; uint kind, side; };
constant uint WORK_OPEN = 256, WORK_FALLEN = 512, WORK_CARRIES = 1024, WORK_ELSEWHERE = 2048, WORK_FLANK = 4096;
// What the bursts of this tick do to each work, in 256ths of a field gun's shell (Command.battered): whole numbers, which add up the same in any order.
kernel void batter(const device Burst* bursts [[buffer(0)]], const device Laid* works [[buffer(1)]], device atomic_uint* worn [[buffer(2)]], constant Rules& r [[buffer(3)]],
                   uint2 id [[thread_position_in_grid]]) {
    const Burst b = bursts[(r.n % BURST_TICKS) * r.bursts + id.y];
    if (b.size <= 0) return;
    const Laid w = works[id.x];
    const float2 ab = w.b - w.a;
    const float t = saturate(dot(b.at - w.a, ab) / max(dot(ab, ab), 1e-6)), off = max(distance(b.at, w.a + ab * t) - w.half_, 0.0);
    if (off < b.size) atomic_fetch_add_explicit(&worn[id.x], uint(b.hurt * b.size / 4 * (1 - off / b.size) * 256 + 0.5), memory_order_relaxed);
}

#else

// How works are drawn: thin and crisp on the strategist's map, solid with their shadows from the satellite, as warm as earth, timber or stone in thermal.
constant uint W_PARAPET = 0, W_TRENCH = 1, W_PIT = 2, W_STAKES = 3, W_WIRE = 4, W_BARRICADE = 5, W_BRIDGE = 6, W_WALL = 7, W_TOWER = 8, W_GATE = 9, W_HOUSE = 10, W_RUBBLE = 11;
// How high each kind stands, in units, for its shadow.
constant float W_HIGH[12] = { 2.5, 0, 0, 2.5, 2, 3.5, 0.6, 11, 17, 11, 8, 2 };
// What an age builds of (WorksLook.era, the number of the Era): mud brick, pale stone, grey stone, brick and turf; later ages, concrete.
constant float3 W_STONE[8] = { float3(0.46, 0.35, 0.24), float3(0.50, 0.46, 0.38), float3(0.38, 0.37, 0.35), float3(0.40, 0.30, 0.25), float3(0.36, 0.35, 0.33), float3(0.36, 0.35, 0.33), float3(0.36, 0.35, 0.33), float3(0.36, 0.35, 0.33) };
struct WorksLook { uint count, era; };

struct WorkStrip {
    float4 at [[position]];
    float2 p;                                   // where on the field
    float2 a [[flat]], way [[flat]], cast [[flat]];
    float long_ [[flat]], half_ [[flat]], stands [[flat]], px [[flat]], line [[flat]];
    uint kind [[flat]], seed [[flat]];
    float3 ink [[flat]];
};
// Each work twice: first its shadow, which only the satellite sees, then itself; and for the satellite between the two the side it shows, which its top is moved away from.
vertex WorkStrip workVertex(const device Laid* works [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant WorksLook& all [[buffer(3)]],
                            uint corner [[vertex_id]], uint i [[instance_id]]) {
    const bool shadow = i < all.count;
    const bool flank = FED && !shadow && i < 2 * all.count;
    const uint k = FED ? i % all.count : shadow ? i : i - all.count;
    const Laid w = works[k];
    const uint kind = w.kind & 255;
    const float px = pixelsPerUnit(v), far = distance(w.a, w.b), reach = w.half_ * 1.3 + (2 + v.line) / px + (FED && kind <= W_PIT ? 5 : 0);
    const float2 way = far > 0.01 ? (w.b - w.a) / far : float2(1, 0), left = float2(-way.y, way.x);
    const float high = W_HIGH[kind] * (w.kind & WORK_FALLEN ? 0.2 : kind >= W_WALL ? 1.0 : w.stands);
    const float2 leans = FED && kind >= W_WALL && kind != W_HOUSE ? leanOf(v, (w.a + w.b) * 0.5, high) : float2(0), cast = shadow ? shadowOf(v) * high : flank ? leans : 0;
    WorkStrip out = { float4(0, 0, -9, 1), 0, w.a, way, cast, far, w.half_, w.stands, px, v.line, w.kind, k, w.side < 4 ? inkOf(w.side, inks) : float3(0.5, 0.47, 0.42) };
    if (flank) out.kind |= WORK_FLANK;
    if (flank && !any(leans != 0)) return out;
    if (w.kind & WORK_ELSEWHERE || shadow && (v.optic != SATELLITE || high <= 0 || v.sun <= 0)) return out;
    // A shadow reaches from the work to where its top is thrown: the box round both.
    // A tower's roof, a gatehouse and the teeth of a wall stand higher than the work is counted for.
    const float2 far_ = FED && shadow ? cast * 1.6 : cast;
    const float2 low = min(min(w.a, w.b), min(w.a, w.b) + far_) - reach, top = max(max(w.a, w.b), max(w.a, w.b) + far_) + reach;
    out.p = shadow || flank ? float2(corner & 2 ? top.x : low.x, corner & 1 ? top.y : low.y) : w.a + way * (corner & 2 ? far + reach : -reach) + left * (corner & 1 ? reach : -reach);
    out.at = float4(onScreen(out.p, v), 0, 1);
    if (FED && !shadow && !flank) out.at = float4(onScreen(out.p + leans, v), 0, 1);
    return out;
}
// A speck in each cell of `size` units, for every cell that `part` of them fill: how far from it, in units.
static inline float offSpeck(float2 q, float size, float part, uint seed) {
    const float2 c = floor(q / size);
    const float3 u = rand3(uint3(uint(int(c.x) + 4096), uint(int(c.y) + 4096), seed));
    return u.z < part ? distance(q, (c + 0.25 + 0.5 * u.xy) * size) : 1e3;
}
// For the camera, what a wall, a tower and a house are from above. A tower: how far out it stands, and what is on it: 0 a walk behind battlements, 1 a roof that
// comes to a point, 2 boards where its top was shot away. The keep is the widest of them and has its battlements.
constant float W_TOOTH = 4.2, W_PARAPET_WIDE = 1.3, W_INNER_WIDE = 0.9;
static inline float2 towerOf(uint seed, float half_) {
    const float3 u = rand3(uint3(seed, 7, 3));
    return half_ > 11 ? float2(half_, 0) : float2(half_ * (0.80 + 0.34 * u.y), u.z < 0.42 ? 0 : u.z < 0.84 ? 1 : 2);
}
static inline bool toothAt(float x) { return fract(x / W_TOOTH) > 0.42; }
// Whether a box that is moved by `c` passes over a place: `o` from the box's foot, along it and across.
static inline bool workSwept(float2 o, float2 c, float long_, float half_) { return sweptOver(o - float2(long_ * 0.5, 0), c, float2(long_ * 0.5, half_)) > 0; }
// Whether no sun comes to a place on the ground for a work: the shape of what stands there, thrown as far as it is high.
static bool workShades(float2 p, WorkStrip in) {
    const float2 left = float2(-in.way.y, in.way.x), d = p - in.a, o = float2(dot(d, in.way), dot(d, left)), c = float2(dot(in.cast, in.way), dot(in.cast, left));
    const uint kind = in.kind & 255;
    switch (kind) {
        case W_TOWER: {
            const float2 t = towerOf(in.seed, in.half_);
            if (offLine(p, in.a, in.a + in.cast) < t.x) return true;
            // Its roof, up to the point.
            if (t.y == 1) for (int k = 1; k <= 5; k++) if (distance(p, in.a + in.cast * (1 + 0.1 * k)) < t.x * 1.06 * (1 - 0.2 * k + 0.1)) return true;
            // The keep's turret.
            return in.half_ > 11 && offLine(p, in.a + left * in.half_ * 0.55, in.a + left * in.half_ * 0.55 + in.cast * 1.3) < in.half_ * 0.3;
        }
        case W_WALL: {
            if (workSwept(o, c, in.long_, in.half_)) return true;
            // The teeth of its outer parapet.
            for (int k = 1; k <= 6; k++) { const float2 q = o - c * (1 + 0.035 * k); if (q.y > in.half_ - W_PARAPET_WIDE && q.y < in.half_ && q.x > 0 && q.x < in.long_ && toothAt(q.x)) return true; }
            return false;
        }
        case W_GATE: return workSwept(o, c * 1.3, in.long_, in.half_ * 1.25);
        case W_HOUSE: {
            // Walls to the eaves, and from there the roof narrows to its ridge.
            if (workSwept(o, c * 0.55, in.long_, in.half_)) return true;
            for (int k = 1; k <= 6; k++) { const float2 q = o - c * (0.55 + 0.075 * k); if (q.x > 0 && q.x < in.long_ && abs(q.y) < in.half_ * (1 - k / 6.2)) return true; }
            return false;
        }
        default: return offLine(p, in.a, in.a + in.way * in.long_) < in.half_ || workSwept(o, c, in.long_, in.half_);
    }
}
// The shadows of works, for the camera's shadow pass: 1 where no sun comes.
fragment float4 workShadeFragment(WorkStrip in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const uint kind = in.kind & 255;
    const float sunny = smoothstep(0.0, 0.12, v.sun);
    if (in.kind & WORK_FALLEN || kind <= W_PIT || kind == W_RUBBLE) {
        // What is low and broken throws a broken shadow.
        const float2 b = in.a + in.way * in.long_, c = in.cast;
        const float off = min(min(offLine(in.p, in.a, b), offLine(in.p, in.a + c, b + c)), min(offLine(in.p, in.a, in.a + c), offLine(in.p, b, b + c)));
        return saturate((in.half_ - off) * in.px + 0.5) * sunny * 0.8 * smoothstep(0.40, 0.64, 0.55 * lattice(in.p / 14, in.seed + 9) + 0.30 * lattice(in.p / 5, in.seed + 10) + 0.15 * lattice(in.p / 1.2, in.seed + 5));
    }
    float a = 0;
    const float2 taps[4] = { float2(-0.375, -0.125), float2(0.125, -0.375), float2(0.375, 0.125), float2(-0.125, 0.375) };
    for (int k = 0; k < 4; k++) a += workShades(in.p + taps[k] / in.px, in) ? 0.25 : 0;
    return a * sunny;
}

// What the camera sees of a wall, a tower, a gatehouse or a house from above: rgb what it reflects with the light of the hour on it, a how far outside it a place is, in units.
// `o`: along it and across, its outer face on the left; `far`: from its line.
static float4 workBuilt(WorkStrip in, constant Look& v, uint era, float2 o, float far) {
    const uint kind = in.kind & 255;
    const float2 left = float2(-in.way.y, in.way.x), c1 = shadowOf(v), cl = float2(dot(c1, in.way), dot(c1, left));
    const float x = o.x, y = o.y, half_ = in.half_, fine = lattice(in.p / 0.8, 91), mid = lattice(in.p / 7, 92), broad = lattice(in.p / 70, 93);
    const float3 u = rand3(uint3(in.seed, 7, 3)), sky = skylight(v), sun = sunlight(v);
    // Stone of one quarry, weathered alike: darker where damp hangs, a little lichen, nothing else.
    float3 stone = W_STONE[min(era, 7u)] * float3(1.10, 1.0, 0.84) * (0.50 + 0.14 * broad + 0.10 * mid + 0.12 * fine);
    stone = mix(stone, stone * float3(0.80, 0.84, 0.74), smoothstep(0.55, 0.75, lattice(in.p / 19, 94)) * 0.7);
    const float3 timber = float3(0.115, 0.095, 0.075);
    float shade = 0, facing = flatOf(v), out = far - half_;
    float3 skin = stone;
    if (kind == W_WALL) {
        const float outer = half_ - W_PARAPET_WIDE, inner = -half_ + W_INNER_WIDE;
        if (y > outer) { if (!toothAt(x)) { skin *= 0.86; shade = cl.x != 0 && toothAt(x - cl.x * 1.2) ? 1 : 0; } }
        else if (y > inner) {
            // The walk: lower than its parapets, which shade it, and worn pale down its middle.
            skin *= 0.84 + 0.10 * smoothstep(1.7, 0.3, abs(y - 0.5 * (outer + inner))) * (0.5 + mid);
            if (cl.y < -1e-3) { const float t = (y - outer) / cl.y; shade = t < (toothAt(x - cl.x * t) ? 2.4 : 1.0) ? 1 : 0; }
            else if (cl.y > 1e-3) shade = (y - inner) / cl.y < 1.1 ? 1 : 0;
        }
        // Here and there it was breached once and mended with newer stone, or a gallery of planks hangs over its teeth.
        const float bay = floor(x / 31 + u.y * 9), was = rand3(uint3(uint(bay + 64), in.seed, 9)).x;
        if (was > 0.86) skin = mix(skin, skin * float3(1.22, 1.17, 1.08), step(0.35, fract(x / 31 + u.y * 9)) * step(fract(x / 31 + u.y * 9), 0.8));
        if (was < 0.10 && y > outer - 1.0) { skin = timber * (0.7 + 0.6 * rand3(uint3(uint(x / 0.9 + 512), in.seed, 10)).x); shade = 0; }
    } else if (kind == W_TOWER) {
        const float2 t = towerOf(in.seed, half_), d = in.p - in.a;
        const float r = t.x, turn = atan2(d.y, d.x);
        out = far - r;
        if (t.y == 1) {
            // A roof of slate, lead or shingles, that comes to a point: each side of it has its own light.
            out = far - r * 1.06;
            const float3 roof = u.x < 0.4 ? float3(0.075, 0.080, 0.092) : u.x < 0.7 ? float3(0.150, 0.150, 0.150) : float3(0.105, 0.085, 0.065);
            const float sides = 8, face = (floor(turn / 6.2831853 * sides + u.y) + 0.5 - u.y) / sides * 6.2831853;
            skin = roof * (0.80 + 0.25 * fine + 0.2 * mid) * (1 - 0.25 * smoothstep(0.4, 0.5, abs(fract(turn / 6.2831853 * sides + u.y) - 0.5)));
            facing = max(facingOf(v, -float2(cos(face), sin(face)) * 1.1), 0.0);
            skin = mix(skin, float3(0.03), saturate((0.5 - far) * in.px + 0.5));
        } else if (t.y == 2) {
            skin = timber * (0.8 + 0.5 * rand3(uint3(uint(dot(d, in.way) / 1.1 + 512), in.seed, 11)).x) * (0.85 + 0.3 * fine);
        } else {
            // A platform behind battlements, in their shadow on the side of the sun.
            const float ring = r - W_PARAPET_WIDE;
            if (far > ring) { if (!toothAt(turn * r)) skin *= 0.86; }
            else {
                skin *= 0.82;
                shade = length(d - c1 * 2.0) > ring ? 1 : 0;
                // A hatch.
                skin = mix(skin, float3(0.03), saturate((0.9 - max(abs(d.x - r * 0.3), abs(d.y + r * 0.2))) * in.px + 0.5));
                if (half_ > 11) {
                    // The keep's stair turret, with its cap of lead.
                    const float2 q = d - left * half_ * 0.55;
                    const float on = saturate((half_ * 0.3 - length(q)) * in.px + 0.5);
                    shade = max(shade, offLine(d, left * half_ * 0.55, left * half_ * 0.55 + c1 * 5) < half_ * 0.3 ? 1.0 : 0.0) * (1 - on);
                    skin = mix(skin, float3(0.16, 0.16, 0.165) * (0.8 + 0.4 * fine) * (0.7 + 0.6 * max(facingOf(v, -q / max(length(q), 0.1)), 0.0)), on);
                }
            }
        }
    } else if (kind == W_GATE) {
        // A gatehouse: broader than the wall, a platform behind battlements all round, and the roofs of the two drums that flank its mouth.
        const float2 e = float2(in.long_ * 0.5, half_ * 1.25) - abs(float2(x - in.long_ * 0.5, y)), drum = float2(abs(x - in.long_ * 0.5) - in.long_ * 0.5, y - half_ * 0.75);
        out = -min(e.x, e.y);
        const float edge = min(e.x, e.y);
        if (edge < W_PARAPET_WIDE) { if (!toothAt(e.x < e.y ? y : x)) skin *= 0.86; }
        else { skin *= 0.80; shade = any(float2(in.long_ * 0.5, half_ * 1.25) - abs(float2(x - in.long_ * 0.5, y) - cl * 2.0) < W_PARAPET_WIDE) ? 1 : 0; }
        const float round_ = half_ * 0.5 - length(drum);
        if (round_ > -1) { out = min(out, -round_); if (round_ > 0) { skin = float3(0.085, 0.088, 0.098) * (0.8 + 0.4 * fine); shade = 0; facing = max(facingOf(v, -(in.way * drum.x + left * drum.y) / max(length(drum), 0.1) * 0.9), 0.0); } }
    } else {
        // A house: thatch gone grey, shingles, tiles that were red once; no two alike. Its roof rises from the eaves to the ridge, and at a hipped end from that side too.
        const float d = half_ - abs(y), ex = min(x, in.long_ - x);
        out = max(abs(y) - half_ - 0.4, max(-x, x - in.long_) - 0.4);
        const bool hip = u.x < 0.4 && ex < d;
        const float3 roof = u.y < 0.45 ? float3(0.250, 0.215, 0.150) : u.y < 0.75 ? float3(0.150, 0.138, 0.122) : u.y < 0.93 ? float3(0.250, 0.150, 0.105) : float3(0.130, 0.138, 0.150);
        const float run = hip ? ex : d, along = hip ? y : x;
        skin = roof * (0.62 + 0.30 * u.z + 0.25 * fine) * (0.72 + 0.5 * lattice(float2(along / 1.1, run / 4.5), in.seed)) * mix(1.0, 0.70, smoothstep(0.35, 0.75, lattice(in.p / 3.3, in.seed + 2)));
        // Moss where the sun does not dry it, and a darker line where the thatch is thick at the ridge.
        const float2 slope = hip ? in.way * (x < in.long_ * 0.5 ? 0.8 : -0.8) : left * (y < 0 ? 0.8 : -0.8);
        facing = max(facingOf(v, slope), 0.0);
        skin = mix(skin, float3(0.050, 0.062, 0.030), 0.5 * smoothstep(0.5, 0.2, facing / max(flatOf(v), 0.05)) * smoothstep(0.45, 0.7, lattice(in.p / 2.1, in.seed + 3)));
        skin *= 1 - 0.3 * saturate((0.35 - abs(y)) * in.px + 0.5) * step(u.x < 0.4 ? half_ : 0.0, ex);
        if (era == 0) {
            // In the oldest age a flat roof of beaten earth behind a low kerb, with what the household keeps up there.
            skin = W_STONE[0] * (0.50 + 0.2 * u.z + 0.14 * mid + 0.12 * fine) * (1 - 0.25 * step(min(d, ex), 0.8));
            skin = mix(skin, W_STONE[0] * 0.3, step(0.6, lattice(in.p / 2.4, in.seed + 4)) * step(1.5, min(d, ex)) * 0.6);
            facing = flatOf(v);
        }
        // Where the smoke comes out.
        const float2 hole = float2(x - in.long_ * (0.3 + 0.4 * u.z), y - half_ * 0.25);
        skin = mix(skin, float3(0.018), saturate((0.55 - length(hole)) * in.px + 0.5));
    }
    return float4(skin * (sky * (0.9 + 0.2 * fine) + sun * facing * (1 - shade)), out);
}

fragment float4 workFragment(WorkStrip in [[stage_in]], constant Look& v [[buffer(0)]], constant WorksLook& all [[buffer(1)]]) {
    // For the camera a line dug in a night wanders.
    const bool rough = FED && !(in.kind & WORK_FALLEN) && (in.kind & 255) <= W_PIT;
    const float2 left = float2(-in.way.y, in.way.x), o = in.p - in.a + (rough ? left * (6 * (lattice(in.p / 19, in.seed) - 0.5) + 3 * (lattice(in.p / 6, in.seed + 1) - 0.5)) : 0);
    const float x = dot(o, in.way), y = dot(o, left), px = in.px, line = in.line, half_ = in.half_, far = length(o - in.way * clamp(x, 0.0, in.long_));
    const uint kind = in.kind & 255;
    const bool fallen = in.kind & WORK_FALLEN, open = in.kind & WORK_OPEN, square = kind == W_HOUSE || kind == W_BRIDGE;
    // How far outside its ground a place is, in units.
    float out = square && !fallen ? max(abs(y) - half_, max(-x, x - in.long_)) : far - half_;
    // Earth that men threw up in a night has no straight edge, and is of two minds about where it ends.
    const bool dug = rough;
    const float clods = dug ? 0.6 * lattice(in.p / 3.1, in.seed) + 0.4 * lattice(in.p / 1.2, in.seed + 5) : 0.5;
    if (dug) out += (clods - 0.35) * min(half_, 3.0) * 1.5;
    // And no wall that has stood for two hundred years is as wide here as there: it has been mended, and has crumbled at its foot.
    const bool wall = FED && (kind == W_WALL || kind == W_TOWER);
    if (wall && fallen) out += 2.0 * (lattice(in.p / 13, in.seed + 20) - 0.5) + 1.5 * (lattice(in.p / 2.6, in.seed + 21) - 0.4);
    if (any(in.cast != 0)) {
        // The ground its top's shadow passes over, from the work to where it ends.
        const float2 b = in.a + in.way * in.long_, c = in.cast;
        const float s = dot(c, left) < 0 ? -1 : 1;
        const bool within = s * dot(in.p - in.a, left) > 0 && s * dot(in.p - in.a - c, left) < 0 && s * (c.x * (in.p.y - in.a.y) - c.y * (in.p.x - in.a.x)) < 0 && s * (c.x * (in.p.y - b.y) - c.y * (in.p.x - b.x)) > 0;
        const float off = within ? 0 : min(min(offLine(in.p, in.a, b), offLine(in.p, in.a + c, b + c)), min(offLine(in.p, in.a, in.a + c), offLine(in.p, b, b + c)));
        if (FED && in.kind & WORK_FLANK) {
            // Its face, with the streaks rain has run down it.
            const float2 down = normalize(c);
            const float3 face = W_STONE[min(all.era, 7u)] * mix(0.34, 0.56, lattice(float2(dot(in.p, float2(-down.y, down.x)) / 1.3, dot(in.p, down) / 9), 95)) * (skylight(v) * 0.7 + sunlight(v) * 0.45 * saturate(dot(down, SUNWARD)));
            const float on = saturate(((kind == W_TOWER ? towerOf(in.seed, half_).x : half_) - off) * px + 0.5);
            return float4(felt(v, face, 0.24) * on, on);
        }
        float a = saturate((half_ - off) * px + 0.5) * 0.62 * smoothstep(0.0, 0.12, v.sun);
        // What is low and broken throws a broken shadow.
        if (dug) a *= 0.75 * smoothstep(0.40, 0.64, 0.55 * lattice(in.p / 14, in.seed + 9) + 0.30 * lattice(in.p / 5, in.seed + 10) + 0.15 * clods);
        return float4(0, 0, 0, a);
    }
    // Dug and set up, a work grows from one end to the other as men make it; built, it wears where it is struck.
    const float made = kind >= W_WALL && kind != W_RUBBLE ? 1 : saturate((in.stands * in.long_ - x) * px + 0.5) * step(0.01, in.stands);
    const float3 u = rand3(uint3(in.seed, 7, 3));
    const float3 stone = W_STONE[min(all.era, 7u)] * (0.92 + 0.16 * u.x) * (FED ? 0.42 + 0.55 * lattice(in.p / 4.1, in.seed + 3) + 0.25 * lattice(in.p / 0.9, in.seed + 4) : 1.0), earth = float3(0.30, 0.235, 0.16), timber = float3(0.30, 0.22, 0.14), day = daylight(v, saturate(v.sun));
    const float sunny = smoothstep(-0.05, 0.3, v.sun);
    float a = 0, glow = 1, warmth = 0.3;
    float3 skin = earth * day;
    if (fallen || kind == W_RUBBLE) {
        // A heap: stones as they fell.
        const float d = min(offSpeck(in.p, 2.6, 0.75, in.seed), offSpeck(in.p + 1.3, 3.4, 0.6, in.seed + 1));
        a = saturate((0.55 - d) * px + 0.5) * step(out, 0.0) * (kind == W_RUBBLE ? made : 1.0);
        if (v.optic != STRATEGIC) { a = max(a, 0.8 * saturate(-out * px)); skin = stone * day * (0.55 + 0.45 * saturate((0.9 - d) * 2)); }
        glow = 0.55; warmth = mix(0.2, 0.4, sunny);
    } else if (v.optic != STRATEGIC) {
        // From above: what it is made of, lit by the hour.
        const float body = saturate(-out * px + 0.5) * made;
        if (FED && kind >= W_WALL && kind <= W_HOUSE) {
            const float4 built = workBuilt(in, v, all.era, float2(x, y), far);
            return float4(felt(v, built.rgb, kind == W_HOUSE ? 0.30 : 0.27), 1) * saturate(-built.a * px + 0.5);
        }
        switch (kind) {
            case W_WALL: case W_TOWER: case W_GATE: {
                // Battlements along the outer face, the walk a little lower and darker; a tower's leads; a gate's timber between its posts.
                const float merlon = step(0.5, fract(x / 4.2)) * smoothstep(half_ * 0.55, half_ * 0.62, kind == W_TOWER ? far : y);
                const bool door = kind == W_GATE && x > half_ * 0.5 && x < in.long_ - half_ * 0.5;
                skin = (door ? timber * (open ? 0.35 : 1.0) * (0.8 + 0.2 * step(0.5, fract(y / 2.2))) : stone * (kind != W_TOWER && y < -0.1 * half_ ? 0.72 : 1.0) * (1 - 0.22 * merlon)) * day;
                a = body * (door && open ? 0.5 : 1.0); warmth = door ? 0.38 : mix(0.24, 0.43, sunny); break;
            }
            case W_HOUSE: {
                // A ridged roof: one slope to the sun, the other away from it.
                float3 roof = u.y < 0.4 ? float3(0.42, 0.21, 0.13) : u.y < 0.75 ? float3(0.40, 0.34, 0.21) : float3(0.22, 0.24, 0.27);
                skin = roof * (0.9 + 0.2 * u.z) * daylight(v, saturate(v.sun + 0.35 * sign(y) * dot(left, -SUNWARD)));
                a = body; warmth = mix(0.3, 0.46, sunny); break;
            }
            case W_BRIDGE: skin = timber * 1.25 * (0.82 + 0.18 * step(0.3, fract(x / 1.6))) * day; a = body; warmth = 0.36; break;
            case W_TRENCH: case W_PIT: {
                // Dark where it is deep, with what was dug out thrown up beside it.
                const float deep = saturate((half_ * 0.55 - far) * px + 0.5);
                skin = mix(earth * 1.3, earth * 0.3, deep) * day; a = body; warmth = mix(0.32, 0.26, deep) * mix(0.6, 1.0, sunny); break;
            }
            case W_PARAPET: skin = earth * 1.3 * daylight(v, saturate(v.sun + 0.3 * sign(y) * dot(left, -SUNWARD))); a = body; warmth = mix(0.2, 0.36, sunny); break;
            case W_BARRICADE: skin = timber * (0.7 + 0.6 * rand3(uint3(uint(x / 2.5 + 64), in.seed, 5)).x) * day; a = body * step(0.2, fract(x / 2.5)); warmth = 0.36;
                if (FED) {
                    // From above a hurdle fence is a thin dark line of stakes and wattle with its shadow beside it, and gaps where it was trodden down.
                    const float gap = step(0.30, rand3(uint3(uint(x / 7 + 64), in.seed, 6)).x), bend = 0.6 * sin(x * 0.23 + in.seed) + 0.25 * sin(x * 0.9), fall = dot(shadowOf(v), left) * 1.6;
                    const float line_ = saturate((0.20 - abs(y - bend)) * px + 0.5), post = saturate((0.55 - distance(float2(fract(x / 2.5) * 2.5, y), float2(1.25, bend))) * px + 0.5), cast = 0.5 * saturate((0.28 - abs(y - bend - fall)) * px + 0.5);
                    skin = (max(line_, post) > cast ? timber * 0.42 : float3(0.012)) * day; a = max(max(line_, post), cast) * gap * made * step(0.0, x) * step(x, in.long_);
                }
                break;
            case W_STAKES: skin = timber * 0.7 * day; a = saturate((0.5 - distance(float2(fract(x / 2.4) * 2.4, y), float2(1.2, 0))) * px + 0.5) * made; warmth = 0.34; break;
            default: skin = float3(0.2) * day; a = 0.5 * inked((abs(fract(x / 6) - 0.5) * 2 - 0.5) * half_ * px - y * px, 0.2 * line) * step(out, 0.0) * made; warmth = 0.3;
        }
    } else {
        const float ends = saturate(min(x, in.long_ - x) * px + 0.5) * made;
        switch (kind) {
            case W_WALL: {
                // Its face, heavy; its battlements; the back of its walk, thin. Where it has been struck the battlements are gone.
                const float tick = floor(x / 5), whole = step(rand3(uint3(uint(tick), in.seed, 2)).x, in.stands * 1.15 - 0.1);
                a = max(inked((y - 0.82 * half_) * px, 0.42 * line), 0.5 * inked((y + half_) * px, 0.14 * line)) * ends;
                a = max(a, 0.75 * whole * inked((x - (tick + 0.5) * 5) * px, 0.16 * line) * step(0.2 * half_, y) * step(y, 0.82 * half_) * step(0.0, x) * step(x, in.long_));
                break;
            }
            case W_TOWER: a = max(inked((far - 0.9 * half_) * px, 0.5 * line), 0.6 * inked((far - 0.45 * half_) * px, 0.16 * line)); break;
            case W_GATE: {
                // Two posts, and between them its leaves, until it is thrown open.
                const float post = max(inked((far - half_) * px, 0.4 * line) * (1 - step(0.0, x) * step(x, in.long_)), max(inked(x * px, 0.4 * line), inked((x - in.long_) * px, 0.4 * line)) * step(abs(y), half_));
                const float leaves = open ? 0 : max(inked((abs(y) - 0.3 * half_) * px, 0.2 * line), 0.7 * inked((fract(x / 3) - 0.5) * 3 * px, 0.12 * line) * step(abs(y), 0.3 * half_)) * step(0.0, x) * step(x, in.long_);
                a = max(post, leaves); break;
            }
            case W_HOUSE: a = max(inked(out * px, 0.2 * line), 0.5 * inked(y * px, 0.12 * line) * step(half_ * 0.4, x) * step(x, in.long_ - half_ * 0.4)); glow = 0.6; break;
            case W_BRIDGE: a = max(inked((abs(y) - half_) * px, 0.26 * line), 0.5 * inked((fract(x / 2.5) - 0.5) * 2.5 * px, 0.12 * line) * step(abs(y), half_)) * ends; glow = 0.8; break;
            case W_PARAPET: a = max(inked(y * px, 0.3 * line), 0.6 * inked((fract(x / 5) - 0.5) * 5 * px, 0.13 * line) * step(-half_ - 1.5, y) * step(y, 0.0)) * ends; glow = 0.75; break;
            case W_TRENCH: a = inked((abs(y) - 0.7 * half_) * px, 0.17 * line) * ends; glow = 0.75; break;
            case W_PIT: a = inked((far - 0.8 * half_) * px, 0.2 * line) * step(0.25, fract(atan2(y, x - in.long_ * 0.5) / 6.2831853 + 0.5)); glow = 0.7; break;
            case W_STAKES: { const float s = fract(x / 3) * 3 - 1.5; a = inked((s - y * 0.6) * 0.86 * px, 0.14 * line) * step(abs(y), max(half_, 1.6)) * ends; glow = 0.7; break; }
            case W_WIRE: { const float s = abs(fract(x / 6) - 0.5) * 4 - 1; a = 0.55 * inked((y - s * half_) * 0.8 * px, 0.12 * line) * ends; glow = 0.6; break; }
            default: a = inked(y * px, 0.5 * line) * step(0.22, fract(x / 5.5)) * ends; glow = 0.8;
        }
    }
    // What was thrown up lies thick here and thin there.
    if (dug) {
        // Rain and grass have been at it: what is left is a low swell of the ground's own colour, dark on the side away from the sun, and open wherever men have gone through.
        const float eaten = 0.55 * lattice(in.p / 14, in.seed + 9) + 0.30 * lattice(in.p / 5, in.seed + 10) + 0.15 * clods, side = dot(left * sign(y), SUNWARD);
        skin = mix(float3(0.150, 0.122, 0.084), float3(0.082, 0.088, 0.046), smoothstep(0.45, 0.62, lattice(in.p / 7, in.seed + 11))) * (0.55 + 0.7 * clods) * daylight(v, saturate(v.sun * (1 - 0.55 * side * saturate(abs(y) / max(half_, 0.5)))));
        if (kind != W_PARAPET) skin *= mix(1.0, 0.45, saturate((half_ * 0.5 - far) / 1.5 + 0.5));
        a *= 0.72 * smoothstep(0.42, 0.66, eaten);
    }
    // Stone is pale; earth and timber wear their side's colour, dimly, so that the men stand out against them.
    const float3 ink = (kind >= W_WALL && kind != W_HOUSE ? mix(in.ink, float3(0.62, 0.6, 0.56), 0.6) * 1.1 : in.ink * 0.62) * glow;
    return float4(seen(v, ink, skin, warmth) * a, a);
}

// A wall coming down, or a mine going up (Breaches in Siege.swift): for a moment the biggest thing there is to see. Stone is thrown out before the wall and
// comes to rest, and the dust of it rolls out over the ditch and hangs there. On the map all of it is sharp: blocks, specks, and one ring going out.
struct WallFall { float2 at, way; float half_, born, mine, seed; };
struct BreachStrip {
    float4 at [[position]];
    float2 q;                                   // from the middle of what fell: along the wall, and outwards
    float half_ [[flat]], t [[flat]], mine [[flat]], px [[flat]], line [[flat]];
    uint seed [[flat]];
};
vertex BreachStrip breachVertex(const device WallFall* falls [[buffer(0)]], constant Look& v [[buffer(1)]], constant float2& place [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const WallFall f = falls[i];
    float2 outwards = float2(-f.way.y, f.way.x);
    if (dot(outwards, f.at - place) < 0) outwards = -outwards;
    const float t = since(uint(f.born), v), reach = (f.mine == 1 ? 262 : 190) + f.half_;
    const float2 q = float2(corner & 2 ? reach : -reach, corner & 1 ? reach : -reach);
    BreachStrip o = { float4(onScreen(f.at + f.way * q.x + outwards * q.y, v), 0, 1), q, f.half_, t, f.mine, pixelsPerUnit(v), v.line, uint(f.seed) + 77 };
    if (t < 0) o.at = float4(0, 0, -9, 1);
    return o;
}
fragment float4 breachFragment(BreachStrip in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const bool mine = in.mine == 1;
    const float t = in.t, big = mine ? 2.0 : 1.4, round_ = mine ? 6.28 : 2.8;
    const float2 q = in.q;
    // The stones, each a block that tumbles as it flies and lies still where it lands; after a while they are the rubble the work itself shows.
    float stone = 0;
    if (t < 5) {
        for (uint k = 0; k < 36; k++) {
            const float3 u = rand3(uint3(k, in.seed, 5)), w = rand3(uint3(k, in.seed, 6));
            const float turn = (u.y - 0.5) * round_, flown = 1 - exp(-t * (1.5 + 1.5 * w.y)), spin = (1 - flown) * 9 * (w.y - 0.5) + u.z * 6;
            const float2 at = float2((u.x * 2 - 1) * in.half_, 0) + float2(sin(turn), cos(turn)) * (14 + 84 * w.x * w.x) * big * flown;
            const float2 d = float2x2(cos(spin), -sin(spin), sin(spin), cos(spin)) * (q - at);
            stone = max(stone, saturate(0.5 + ((0.8 + 1.7 * w.z * w.z) * big - max(abs(d.x), abs(d.y))) * in.px));
        }
        stone *= 1 - smoothstep(3.5, 5.0, t);
    }
    // The dust: puffs that roll out and grow, and thin away.
    const float grown = 1 - exp(-t / 1.5), hangs = exp(-max(t - 2.5, 0.0) / 5) * smoothstep(0.0, 0.1, t);
    float cloud = 0;
    for (uint k = 0; k < 14 && !FED; k++) {
        const float3 u = rand3(uint3(k, in.seed, 7)), w = rand3(uint3(k, in.seed, 8));
        const float turn = (u.y - 0.5) * round_, r = (10 + 22 * w.y) * big * (0.25 + 0.75 * grown);
        const float2 c = float2((u.x * 2 - 1) * in.half_, 0) + float2(sin(turn), cos(turn)) * (8 + 70 * w.x) * big * grown;
        cloud += smoothstep(r, r * 0.4, distance(q, c)) * (0.5 + 0.5 * w.z);
    }
    cloud = saturate(cloud * 0.75) * hangs;
    float swell = 1;
    if (FED) {
        // For the camera it is one cloud, torn at its edges and in lumps, that thins from within.
        const float2 r = q + 30 * (float2(lattice(q / 31 + 0.12 * t, in.seed), lattice(q / 31 + 19, in.seed)) - 0.5) + 13 * (float2(lattice(q / 11 - 0.2 * t, in.seed + 1), lattice(q / 11 + 7, in.seed + 1)) - 0.5);
        float all = 0;
        for (uint k = 0; k < 14; k++) {
            const float3 u = rand3(uint3(k, in.seed, 7)), w = rand3(uint3(k, in.seed, 8));
            const float turn = (u.y - 0.5) * round_, wide = (13 + 26 * w.y) * big * (0.25 + 0.75 * grown);
            all += smoothstep(wide, 0.0, distance(r, float2((u.x * 2 - 1) * in.half_, 0) + float2(sin(turn), cos(turn)) * (6 + 52 * w.x) * big * grown)) * (0.5 + 0.5 * w.z);
        }
        swell = saturate(0.30 + 0.75 * abs(2 * lattice(r / 15, in.seed + 2) - 1) + 0.45 * abs(2 * lattice(r / 6.3, in.seed + 3) - 1));
        cloud = (1 - exp(-1.5 * all * (0.35 + swell))) * hangs;
    }
    // A mine is fire for a moment.
    const float flame = 30 * big * saturate(t / 0.15 + 0.2), fire = mine && t < 0.5 ? (v.optic == STRATEGIC ? saturate(0.5 + (flame * (1 - t / 0.5) - length(q)) * in.px) : smoothstep(flame, 0.0, length(q)) * saturate(1 - t / 0.5)) : 0;
    if (v.optic == STRATEGIC) {
        // One ring goes out from it, and is gone within two seconds.
        const float wide = (12 + 150 * (1 - exp(-t * 1.8))) * big, ring = in.mine == 2 ? 0 : saturate(1 - abs(length(q) - wide) * in.px / (2.2 * in.line)) * saturate(1 - t / 2.0);
        const float speck = saturate(0.5 + (max(0.55, 1.1 / in.px) - offSpeck(q + 400, 2.4, cloud * 0.6, in.seed)) * in.px);
        const float3 pale = float3(0.62, 0.6, 0.56);
        const float a = max(max(stone, speck * 0.9), max(ring, fire));
        const float3 ink = fire > max(stone, ring) ? float3(4.0, 1.6, 0.4) : stone >= max(speck, ring) ? pale * 3.2 : ring > speck ? pale * 2.4 : pale * 1.15;
        return float4(ink * a, a);
    }
    const float3 light = daylight(v, flatOf(v));
    const float a = max(max(stone, cloud * 0.9), fire);
    const float3 skin = fire > max(stone, cloud) ? float3(3.0, 1.7, 0.5) : stone > cloud * 0.9 ? 0.22 * light : (FED ? float3(0.36, 0.33, 0.29) * (0.55 + 0.6 * swell) : float3(0.46, 0.42, 0.36)) * light;
    const float warmth = fire > max(stone, cloud) ? BRIGHTEST : stone > cloud * 0.9 ? 0.3 : 0.44;
    return float4(seen(v, 0, skin, warmth) * a, a);
}
#endif
