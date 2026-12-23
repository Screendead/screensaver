// Where a man goes: to his place in the ranks, at a foe within reach, or, once his nerve has gone, off the field.

// How quickly he changes his pace, in units a second each second: horse in full career turn wide.
constant float LIMBER[6] = { 55, 55, 34, 14, 70, 70 };

static inline float going(texture2d<float> land, float2 at, constant Rules& r) { return land.sample(ground, at / r.size, level(0)).r * 1.25; }
// How far it is to the nearest place no man can stand, below 0 in it, and the way from there.
static inline float room(texture2d<float> shore, float2 at, constant Rules& r) { return shore.sample(ground, at / r.size, level(0)).r; }
static inline float2 inland(texture2d<float> shore, float2 at, constant Rules& r) {
    const float2 o = float2(room(shore, at + float2(2, 0), r) - room(shore, at - float2(2, 0), r), room(shore, at + float2(0, 2), r) - room(shore, at - float2(0, 2), r));
    return o / max(length(o), 0.01);
}
// How far a man can walk straight from one place towards another, 1 for all the way.
static inline float walk(texture2d<float> shore, float2 a, float2 b, float least, constant Rules& r) {
    const float far = distance(a, b);
    float t = 0;
    for (int k = 0; k < 24 && t < far; k++) {
        const float free = room(shore, mix(a, b, t / far), r);
        if (free < least && t > 1) return (t - 1) / far;
        t += max(free, 1.0);
    }
    return 1;
}
// The place to make for on the way to `goal`: of the squares he can walk straight to, the one it is nearest from.
static inline float2 seek(texture2d<float> shore, const device ushort* roads, const device float2* stands, float2 at, uint goal, uint self, constant Rules& r) {
    const int2 c = clamp(int2(at / r.size * float2(r.squares)), int2(0), r.squares - 1);
    const device ushort* far = roads + goal * r.squares.x * r.squares.y;
    float cost[25];
    float2 where[25];
    const float2 own = (float2(self & 15, self >> 4) / 7.5 - 1) * 6;
    for (int k = 0; k < 25; k++) {
        const int2 q = c + int2(k % 5 - 2, k / 5 - 2);
        cost[k] = 1e9;
        if (any(q < 0) || any(q >= r.squares)) continue;
        const uint s = q.y * r.squares.x + q.x;
        if (far[s] == 65535) continue;
        where[k] = stands[s];
        cost[k] = far[s] / 8.0 + distance(where[k], at);
    }
    // He may brush a corner, which turns him aside; and the square he has reached is no place to make for.
    for (int tries = 0; tries < 16; tries++) {
        int k = 0;
        for (int j = 1; j < 25; j++) if (cost[j] < cost[k]) k = j;
        if (cost[k] >= 1e9) break;
        const float2 to = where[k] + own * saturate((room(shore, where[k], r) - 1) / 8);
        cost[k] = 1e9;
        if (distance(where[k], at) > 5 && walk(shore, at, to, 0.1, r) >= 1) return to;
    }
    return at + inland(shore, at, r) * 4;
}
static inline uint goalOf(float2 at, constant Rules& r) {
    const int2 g = clamp(int2(at / r.size * float2(r.squares)) / 2, int2(0), r.goals - 1);
    return g.y * r.goals.x + g.x;
}

// What a man remembers of his way, beside the ticks until he can strike: whether he must go round, which way, how far out towards his
// place in the ranks his unit's ground lets him go, and that he has run once and come back, and is not so easily carried off again.
constant uint ROUND = 1 << 8, RALLIED = 1 << 24;
static inline float2 headingOf(uint wait) { const float a = float((wait >> 9) & 255) * (2 * M_PI_F / 256); return float2(cos(a), sin(a)); }

kernel void move(const device Soldier* sorted [[buffer(0)]], device Soldier* men [[buffer(1)]], const device uint* start [[buffer(2)]], constant Post* posts [[buffer(3)]],
                 constant Drill* drills [[buffer(4)]], const device Sense* senses [[buffer(5)]], const device uint* wounds [[buffer(6)]], const device Burst* bursts [[buffer(7)]],
                 constant float2* trails [[buffer(8)]], constant float2* flights [[buffer(9)]], device atomic_int* musters [[buffer(10)]], const device uint* numbers [[buffer(11)]],
                 device Grave* graves [[buffer(12)]], device atomic_uint* heads [[buffer(13)]], const device ushort* roads [[buffer(14)]], const device float2* stands [[buffer(15)]],
                 constant Rules& r [[buffer(16)]], texture2d<float> land [[texture(0)]], texture2d<float> shore [[texture(1)]], uint i [[thread_position_in_grid]]) {
    if (i >= start[r.cells.x * r.cells.y]) { men[i].mood = 0; return; }
    Soldier a = sorted[i];
    const Sense s = senses[i];
    constant Post& p = posts[a.unit];
    const uint arm = armOf(a.mood), side = sideOf(a.mood), self = selfOf(a.mood), did = s.did & 3;
    constant Drill& d = drills[arm];
    const float shelter = 1 - 0.5 * land.sample(ground, a.at / r.size, level(0)).g;
    float hurt = (wounds[i] & 0xffff) / 1024.0 / d.health, shock = (wounds[i] >> 16) / 1024.0;
    float2 thrown = float2(s.thrown);
    // Trodden down by horse.
    hurt += length(thrown) * 0.003 / d.health;
    shock += length(thrown) * 0.0015;
    for (uint k = 0; k < r.bursts; k++) {
        const device Burst& b = bursts[(r.n % BURST_TICKS) * r.bursts + k];
        if (b.size <= 0) break;
        const float2 o = a.at - b.at;
        const float far = length(o) / b.size;
        if (far > 3) continue;
        hurt += b.hurt * max(1 - far * far, 0.0) * shelter / d.health;
        thrown += (far > 0.01 ? o / (far * b.size) : float2(1, 0)) * r.blast * max(1.3 - far, 0.0) / d.weight;
        shock += r.shock * (1 - far / 3);
    }
    if (p.flags & PHANTOM && (hurt > 0 || s.near < 2.8)) hurt = 9;
    a.health -= hurt;
    bool broken = a.mood & BROKEN;
    const bool off = broken && (any(a.at < 5) || any(a.at > r.size - 5));
    if (a.health <= 0 || off) {
        if (!off && !(p.flags & PHANTOM)) graves[atomic_fetch_add_explicit(&heads[2], 1, memory_order_relaxed)] = { a.at, r.n, side };
        a.mood = 0;
        men[i] = a;
        return;
    }

    // Nerve: it goes with wounds, with bursts close by, with blows from behind, when foes outnumber friends, as the unit bleeds, and when
    // friends run; it comes back in quiet. Some men stand longer than others, and some never come back.
    const float lost = lostOf(p.orders), running = runningOf(p.orders), crowd = s.friends + 1;
    const float grit = 0.55 + 0.9 * unit(pcg3(uint3(self, a.unit, 11)).x), rout = s.fleeing / crowd;
    uint proven = a.wait & RALLIED;
    float drain = hurt * 0.4 + shock * (1 + 3 * lost) + DT * r.dread * max(rout - 0.08, 0.0) * (broken ? 0 : proven ? 0.1 : 1);
    if (s.foes > 0) drain += DT * r.fear * (max(s.foes / crowd - 1, 0.0) + 4 * smoothstep(0.12, 0.55, lost));
    drain += DT * r.fear * smoothstep(0.25, 0.8, running) * (broken ? 0 : 1);
    a.nerve = min(a.nerve - drain / grit + (s.foes == 0 && (broken || rout < 0.4) ? DT * r.calm : 0), 1.0);
    if (!broken && a.nerve < 0) { broken = true; a.nerve = -0.4; }
    if (broken) {
        a.nerve = max(a.nerve, -1.0);
        if (a.nerve > 0.4 && self % 16 < 10) { broken = false; proven = RALLIED; }
    }
    if (p.flags & BEATEN) broken = true;
    if (p.flags & (VICTOR | PHANTOM)) { broken = false; a.nerve = 1; }

    const float free = r.open ? 99 : room(shore, a.at, r), ease = max(going(land, a.at, r), 0.3);
    const bool looks = (r.n + self) % 8 == 0 && !r.open;
    uint way = a.wait & 0xffff00;
    float2 want;
    const bool charging = arm == HORSE && length_squared(a.speed) > GALLOP * GALLOP;
    if (broken) {
        if (looks) { const float2 o = seek(shore, roads, stands, a.at, r.goals.x * r.goals.y + side, self, r) - a.at; way = ROUND | (uint(atan2(o.y, o.x) / (2 * M_PI_F) * 256 + 256.5) & 255) << 9; }
        want = r.open || !(way & ROUND) ? flights[side] : headingOf(way);
        if (s.near < 6 && !(p.flags & BEATEN && s.near > 3)) { want -= 1.2 * s.foe / max(s.near, 0.1); want /= max(length(want), 0.3); }
        want += 0.45 * gauss2(uint3(a.unit << 8 | self, (r.n + self) / 14, 3));
        want *= d.pace * (1.2 + 0.4 * unit(pcg3(uint3(self, a.unit, 12)).x));
    } else {
        // His place in the ranks. Those who waver give ground.
        float2 o = station(a.rank, max(numbers[a.unit], 1u), p);
        const float shy = s.foes > 0 || a.nerve < 0.35 ? max(0.45 - a.nerve, 0.0) : 0;
        if (p.shape == RING) o *= 1 - 0.5 * shy; else o.y += 14 * shy;
        const Stand stand = standOf(o, p, trails + a.unit * TRAIL);
        const float2 from = stand.from, place = stand.off;
        if (looks) {
            // Those whose place is over the water crowd in among the others.
            const float some = walk(shore, from, from + place, 0.7, r);
            const uint reach = uint((some < 1 ? some * (0.3 + 0.7 * unit(pcg3(uint3(self, a.rank, 13)).x)) : 1) * 127);
            const float2 there = from + place * (reach / 127.0);
            way = reach << 17;
            if (distance(there, a.at) > 5 && walk(shore, a.at, there, 0.1, r) < 1) {
                const float2 o = seek(shore, roads, stands, a.at, goalOf(there, r), self, r) - a.at;
                if (length_squared(o) > 1) way |= ROUND | (uint(atan2(o.y, o.x) / (2 * M_PI_F) * 256 + 256.5) & 255) << 9;
            }
        } else if (r.open) way = 127 << 17;
        float2 to = from + place * (((way >> 17) & 127) / 127.0);
        float pace = p.pace;
        bool melee = false;
        if (s.near < 6 && did != 2 && (p.flags & CHARGE || s.near < 3.6) && !(p.flags & PHANTOM) && d.range < 200) {
            melee = true;
            // Horse in full career go through whom they meet, not up to him.
            if (!charging) { to = a.at + s.foe * (1 - min((d.reach + BODY[arm]) * 0.8 / max(s.near, 0.1), 1.0)); way &= ~ROUND; pace = max(pace, d.pace); }
        }
        want = to - a.at;
        const float far = length(want);
        if (!melee && far > 25) pace *= 1.25;
        if (way & ROUND) want = headingOf(way) * pace;
        else want *= min(pace, min(sqrt(LIMBER[arm] * far), far * 4)) / max(far, 0.01);
        if (p.flags & VICTOR) want += 7 * gauss2(uint3(a.unit << 8 | self, r.n / 7, 6));
    }
    want *= ease;
    float2 change = want - a.speed;
    const float most = LIMBER[arm] * DT * (dot(want, a.speed) < 0 ? 1.6 : 1.0);
    a.speed += change * min(1.0, most / max(length(change), 1e-4)) + thrown;
    // No one walks through a foe, and horse lose their impetus on each man they ride down.
    const float crush = s.did >> 2;
    if (charging) a.speed *= 1 - min(crush * 0.022, 0.6);
    else if (s.near < 3.0) { const float2 u = s.foe / max(s.near, 0.01); a.speed -= u * max(dot(a.speed, u), 0.0); }
    float2 step = a.speed * DT + s.push * r.shove;
    step *= min(1.0, 2.6 / max(length(step), 0.01));
    float2 next = a.at + step;
    if (free < 6) {
        const float ahead = room(shore, next, r);
        if (ahead < 0.7) {
            const float2 out = inland(shore, next, r);
            next += out * min(0.7 - ahead, 1.5);
            a.speed -= out * min(dot(a.speed, out), 0.0);
        }
    }
    const float2 was = a.at;
    a.at = clamp(next, float2(2.01), r.size - 2.01);
    a.step = a.at - was;
    // A man held up by the press leans on it less.
    const float went = length(a.step) * (1 / DT), meant = length(a.speed);
    if (went < meant && !charging) a.speed *= mix(1.0, went / meant, 0.4);
    a.wait = (did == 1 ? uint(d.beat) : max(a.wait & 255, 1u) - 1) | way | proven;
    const uint flash = did ? (did == 1 ? 4 : 6) : max(flashOf(a.mood), 1u) - 1, sore = hurt > 0.02 ? 6 : max(hurtOf(a.mood), 1u) - 1;
    a.mood = LIVING | (broken ? BROKEN : 0) | side << 2 | arm << 5 | flash << 8 | sore << 16 | self << 24;
    men[i] = a;

    device atomic_int* m = musters + a.unit * 8;
    if (broken) { atomic_fetch_add_explicit(&m[1], 1, memory_order_relaxed); return; }
    const int2 from = int2((a.at - p.at) * 8);
    atomic_fetch_add_explicit(&m[0], 1, memory_order_relaxed);
    atomic_fetch_add_explicit(&m[2], from.x, memory_order_relaxed);
    atomic_fetch_add_explicit(&m[3], from.y, memory_order_relaxed);
    atomic_fetch_add_explicit(&m[4], int(length_squared(float2(from)) / 64), memory_order_relaxed);
    atomic_fetch_add_explicit(&m[5], int(saturate(a.nerve) * 256), memory_order_relaxed);
    if (s.near < 5) atomic_fetch_add_explicit(&m[6], 1, memory_order_relaxed);
}

// The armies as they are drawn up.
kernel void enlist(device Soldier* men [[buffer(0)]], const device uint* unitOf [[buffer(1)]], constant Post* posts [[buffer(2)]], constant Drill* drills [[buffer(3)]],
                   constant Rules& r [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    const uint u = unitOf[i], self = pcg3(uint3(i, r.seed, 2)).x & 255;
    constant Post& p = posts[u];
    const uint rank = i - p.first;
    const float2 o = station(rank, p.men, p);
    Soldier a = {};
    a.at = clamp(p.shape == RING ? p.at - p.face * ringOf(p) + o : p.at + float2(-p.face.y, p.face.x) * o.x - p.face * o.y, float2(3), r.size - 3);
    a.health = 1;
    a.nerve = 0.8 + 0.2 * rand3(uint3(i, r.seed, 1)).x;
    a.unit = u;
    a.rank = rank;
    a.wait = i % 20 | 127 << 17;
    a.mood = LIVING | p.side << 2 | p.arm << 5 | self << 24;
    men[i] = a;
}
