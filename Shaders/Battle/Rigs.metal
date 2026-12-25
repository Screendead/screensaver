// What fights with a body longer than a man's: chariots, elephants, engines, guns and tanks. Its crew is one soldier like any other, sorted with them, and hurt,
// frightened and counted as they are; its body has a place of its own here for as long as the battle lasts, whether it drives or lies where it was knocked out.

// Laid out as Piece is (Craft.metal), which draws it.
struct Rig { float2 at, head, aim; float lift, scale, heat, beat, harm; uint craft, side, flags; };
// man: where its crew stands among the sorted men, ~0 if there is none; died: the tick it was knocked out, or 0; speed: along its head, units a second.
struct Crew { uint man, kind, died; float speed; };
constant uint NONE = ~0u;
// What its shots are and how they fly (StrataCore's Missile). What bursts throws earth, not fire, if it is a stone.
constant uint BALL = 0, ARROW = 1, STONE = 2, BOLT = 3, BOULDER = 4, BULLET = 5, GUN = 6, SHELL = 7, ROCKET = 8, STEERED = 9, COPTER = 10, STRIKES = 15;
constant uint DUST = 4;
constant uint SMOKING = 1 << 30;     // of a Rig: it lays smoke before it
constant float WARY = 7;            // units about a body within which men mind it

// How far a place is from a body, below 0 in it, and which way is out.
struct Beside { float far; float2 out; };
static inline Beside besides(float2 at, float2 head, float2 half_, float2 p) {
    const float2 right = float2(-head.y, head.x), o = p - at, l = float2(dot(o, head), dot(o, right)), d = abs(l) - half_, s = float2(l.x < 0 ? -1 : 1, l.y < 0 ? -1 : 1);
    float2 n = d.x > d.y ? float2(s.x, 0) : float2(0, s.y);
    float far = max(d.x, d.y);
    if (d.x > 0 && d.y > 0) { far = length(d); n = d / far * s; }
    return { far, n.x * head + n.y * right };
}
// How far two bodies have run into each other, along the way that parts them soonest; 0 if they have not.
static inline float2 parted(float2 a, float2 ahead, float2 ahalf, float2 b, float2 bhead, float2 bhalf) {
    const float2 o = a - b, ways[4] = { ahead, float2(-ahead.y, ahead.x), bhead, float2(-bhead.y, bhead.x) };
    float least = 1e9;
    float2 best = 0;
    for (int k = 0; k < 4; k++) {
        const float2 w = ways[k];
        const float reach = abs(dot(ahead, w)) * ahalf.x + abs(dot(ways[1], w)) * ahalf.y + abs(dot(bhead, w)) * bhalf.x + abs(dot(ways[3], w)) * bhalf.y, off = dot(o, w), deep = reach - abs(off);
        if (deep <= 0) return 0;
        if (deep < least) { least = deep; best = w * (off < 0 ? -deep : deep); }
    }
    return best;
}
// What strikes of command's own go through, by their kind (Strike.Kind); they come from above or below, where armour is thin.
constant float ABOVE[5] = { 1.5, 3.2, 2.4, 3.2, 1.5 };
// What of a shot gets through: all, if it was made for such armour, and nothing if it is far from it; a body has less behind.
static inline float through(float pierce, constant Drill& on, float behind) {
    const float a = on.armour - pierce - (on.long_ > 0 ? 0.8 * smoothstep(0.2, 0.7, behind) : 0);
    return a <= 0 ? 1.0 : a > 1.6 ? 0.0 : exp2(-1.7 * a);
}

// Every body is as it was, and a little cooler, until its crew says otherwise.
kernel void rest(const device Rig* was [[buffer(0)]], device Rig* now [[buffer(1)]], device Crew* crews [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    Rig q = was[i];
    if (q.harm >= 1) q.heat *= 0.9985;
    now[i] = q;
    crews[i].man = NONE;
}
// Where every man stands among the sorted, by his unit and rank; and every crew by its body.
kernel void seat(const device Soldier* men [[buffer(0)]], const device uint* start [[buffer(1)]], constant Post* posts [[buffer(2)]], constant Drill* drills [[buffer(3)]], constant uint* rigOf [[buffer(4)]],
                 device Crew* crews [[buffer(5)]], device uint* roll [[buffer(6)]], constant Rules& r [[buffer(7)]], uint i [[thread_position_in_grid]]) {
    if (i >= start[r.cells.x * r.cells.y]) return;
    const Soldier a = men[i];
    if (!(a.mood & BROKEN)) roll[posts[a.unit].first + a.rank] = i;
    if (drills[kindOf(a.mood)].long_ > 0) crews[rigOf[a.unit] + selfOf(a.mood)].man = i;
}
kernel void unroll(device uint* a [[buffer(0)]], uint i [[thread_position_in_grid]]) { a[i] = NONE; }
// The bodies near each cell: the first and the last of them, which is as many as men can get between.
kernel void shade(const device Rig* rigs [[buffer(0)]], const device Crew* crews [[buffer(1)]], constant Drill* drills [[buffer(2)]], device atomic_uint* near [[buffer(3)]], constant Rules& r [[buffer(4)]],
                  uint i [[thread_position_in_grid]]) {
    const Rig q = rigs[i];
    if (q.scale <= 0) return;
    constant Drill& d = drills[crews[i].kind];
    const float2 half_ = float2(d.long_, d.wide), box = abs(q.head) * half_.x + abs(q.head.yx) * half_.y + WARY;
    const int2 from = clamp(int2((q.at - box) / CELL), int2(0), r.cells - 1), to = clamp(int2((q.at + box) / CELL), int2(0), r.cells - 1);
    for (int y = from.y; y <= to.y; y++) for (int x = from.x; x <= to.x; x++) {
        if (besides(q.at, q.head, half_, (float2(x, y) + 0.5) * CELL).far > WARY) continue;
        const uint c = uint(y * r.cells.x + x) * 2;
        atomic_fetch_max_explicit(&near[c], i + 1, memory_order_relaxed);
        atomic_fetch_max_explicit(&near[c + 1], 65536 - i, memory_order_relaxed);
    }
}
static inline uint2 nearby(const device uint* near, float2 at, constant Rules& r) {
    const uint c = cellOf(at, r) * 2, one = near[c], two = near[c + 1];
    if (one == 0) return NONE;
    return uint2(one - 1, 65536 - two == one - 1 ? NONE : 65536 - two);
}

// A tick of driving. `want`: which way, and how fast; `look`: which way to turn on the spot; `aim`: where its turret, or whoever shoots from it, looks.
static inline void drive(thread Rig& q, thread float& v, float2 want, float2 look, float2 aim, float crush, float held, constant Drill& d) {
    const float go = length(want);
    // A tank backs off with its face to the enemy; beasts and chariots cannot.
    const bool goes = go > 2.5, spins = d.turn >= 1.2, back = goes && spins && dot(q.head, want) < -0.35 * go && go < 0.8 * d.pace;
    const float2 to = goes ? (back ? -want : want) / go : look;
    const float off = atan2(q.head.x * to.y - q.head.y * to.x, dot(q.head, to)), most = d.turn * DT * (goes ? spins ? 1.0 : 0.25 + 0.75 * saturate(v / (0.6 * d.pace)) : spins ? 0.8 : 0.0), by = clamp(off, -most, most);
    q.head = normalize(float2(cos(by) * q.head.x - sin(by) * q.head.y, sin(by) * q.head.x + cos(by) * q.head.y));
    // It slows down into a turn, and for its own men; and every man it goes over holds it up.
    float meant = goes ? go * max(cos(min(abs(off), 1.57)), spins ? 0.0 : 0.35) * (1 - min(0.3 * held, 0.94)) * (back ? -0.6 : 1.0) : 0;
    v += clamp(meant - v, -d.limber * 1.8 * DT, d.limber * DT);
    v *= 1 - min(crush * 0.05 / max(d.weight * 0.1, 1.0), 0.6);
    const float2 at = d.swing > 0 ? aim : q.head;
    const float round_ = atan2(q.aim.x * at.y - q.aim.y * at.x, dot(q.aim, at)), swing = d.swing > 0 ? clamp(round_, -d.swing * DT, d.swing * DT) : round_;
    q.aim = normalize(float2(cos(swing) * q.aim.x - sin(swing) * q.aim.y, sin(swing) * q.aim.x + cos(swing) * q.aim.y));
}
// Its body as the battle begins.
kernel void harness(const device Soldier* men [[buffer(0)]], constant Post* posts [[buffer(1)]], constant Drill* drills [[buffer(2)]], constant uint* rigOf [[buffer(3)]], device Rig* one [[buffer(4)]],
                    device Rig* two [[buffer(5)]], device Crew* crews [[buffer(6)]], constant Rules& r [[buffer(7)]], uint i [[thread_position_in_grid]]) {
    const Soldier a = men[i];
    const uint kind = kindOf(a.mood);
    if (drills[kind].long_ <= 0) return;
    constant Post& p = posts[a.unit];
    const uint k = rigOf[a.unit] + selfOf(a.mood);
    one[k] = two[k] = { a.at, p.face, p.face, 0, p.flags & PHANTOM ? 0.0f : 1.0f, 0, fract(k * 0.618f), 0, drills[kind].craft, p.side, k & 255 };
    crews[k] = { NONE, kind, 0, 0 };
}

// What burns goes on smoking.
kernel void smoulder(const device Rig* rigs [[buffer(0)]], const device Crew* crews [[buffer(1)]], constant Drill* drills [[buffer(2)]], device Cinder* cinders [[buffer(3)]], device atomic_uint* head [[buffer(4)]],
                     constant Rules& r [[buffer(5)]], constant float2& wind [[buffer(6)]], uint i [[thread_position_in_grid]]) {
    const Rig q = rigs[i];
    if (q.scale <= 0 || drills[crews[i].kind].armour < 1.5) return;
    constant Drill& d = drills[crews[i].kind];
    const float age = (r.n - crews[i].died) / r.pace;
    if (q.harm >= 1 && age < 50) for (uint k = 0; k < 3; k++) {
        const float3 u = rand3(uint3(i, r.n, 90 + k)), w = rand3(uint3(i, r.n, 95 + k));
        if (u.z > 1.15 - age / 50) continue;
        fling(cinders, head, { q.at + q.head * d.long_ * (w.x - 0.7) * 0.8 + (w.yz - 0.5) * d.wide, wind * (0.55 + 0.7 * u.x) + 5 * (u.xy - 0.5), r.n, q.side, 0.5f + 0.5f * w.y, ushort(70 + 130 * u.y), ushort(SMOKE | uint(30 / r.pace * u.x) << 3) });
        if (w.z > 0.35 + age / 30) continue;
        fling(cinders, head, { q.at + q.head * d.long_ * (w.x - 0.8) * 0.7 + (w.yx - 0.5) * d.wide, wind * 0.4, r.n, q.side, 0.3f + 0.25f * w.y, ushort(10 + 14 * u.y), ushort(EMBER | uint(30 / r.pace * u.x) << 3) });
    }
    // The smoke it backs off behind.
    if (q.flags & SMOKING && q.harm < 1) for (uint k = 0; k < 3; k++) {
        const float3 u = rand3(uint3(i, r.n, 101 + k)), w = rand3(uint3(i, r.n, 105 + k));
        fling(cinders, head, { q.at + q.aim * (d.long_ + 8 + 16 * u.x) + float2(-q.aim.y, q.aim.x) * (u.y - 0.5) * 44, wind * 0.35 + 3 * (w.xy - 0.5), r.n, q.side, 0.75f + 0.5f * w.z, ushort(70 + 70 * u.z), ushort(SMOKE) });
    }
    // Dust behind what drives.
    const float v = abs(crews[i].speed);
    const float3 u = rand3(uint3(i, r.n, 99));
    if (q.harm < 1 && u.x < v / 90) fling(cinders, head, { q.at - q.head * d.long_ * sign(crews[i].speed) + (u.yz - 0.5) * d.wide * 2, wind * 0.4 + 4 * (u.yz - 0.5), r.n, q.side, 0.34f, ushort(26 + 40 * u.y), ushort(SMOKE) });
}
