// Where a man goes: to his place in the ranks, at a foe within reach, or, once his nerve has gone, off the field.

// Built into whoever calls it: whether a function is or is not changes the last bits of what it finds, and with them the battle.
#define INTO [[gnu::always_inline]] static inline

static inline float going(texture2d<float> land, float2 at, constant Rules& r) { return land.sample(ground, at / r.size, level(0)).r * 1.25; }
// How far it is to the nearest place no man can stand, below 0 in it, and the way from there.
static inline float room(texture2d<float> shore, float2 at, constant Rules& r) { return shore.sample(ground, at / r.size, level(0)).r; }
static inline float2 inland(texture2d<float> shore, float2 at, constant Rules& r) {
    const float2 o = float2(room(shore, at + float2(2, 0), r) - room(shore, at - float2(2, 0), r), room(shore, at + float2(0, 2), r) - room(shore, at - float2(0, 2), r));
    return o / max(length(o), 0.01);
}
// How far a man can walk straight from one place towards another, 1 for all the way.
INTO float walk(texture2d<float> shore, float2 a, float2 b, float least, constant Rules& r) {
    const float far = distance(a, b);
    float t = 0;
    for (int k = 0; k < 24 && t < far; k++) {
        const float free = room(shore, mix(a, b, t / far), r);
        if (free < least && t > 1) return (t - 1) / far;
        t += max(free, 1.0);
    }
    return min(t / max(far, 0.01), 1.0);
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
static inline uint squareOf(float2 at, constant Rules& r) {
    const int2 q = clamp(int2(at / r.size * float2(r.squares)), int2(0), r.squares - 1);
    return q.y * r.squares.x + q.x;
}
// The way a man runs. Each has his own, off to one side or the other of straight home and away from whatever foes are about, and holds to it as
// far as the ground lets him, so long as it brings him nearer the edge of the field: so a rout spreads as it goes.
INTO float2 flee(texture2d<float> shore, const device ushort* roads, const device float2* stands, const device uint* hosts, float2 at, float2 home, uint side, uint self,
                          constant Rules& r) {
    const int2 c = int2(at / HOST), most = (r.cells + 1) / 2 - 1;
    float2 fear = 0;
    for (int y = max(c.y - 3, 0); y <= min(c.y + 3, most.y); y++) for (int x = max(c.x - 3, 0); x <= min(c.x + 3, most.x); x++) {
        const device uint* h = hosts + hostOf(int2(x, y), r);
        const float2 o = at - (float2(x, y) + 0.5) * HOST;
        fear += o * float(h[0] + h[1] + h[2] + h[3] - h[side]) / (dot(o, o) + 16);
    }
    const float2 on = home + fear * min(1.0, 0.7 / max(length(fear), 0.01));
    const float own = atan2(on.y, on.x) + (float(self) / 255 - 0.5) * 1.4;
    if (r.open) return at + float2(cos(own), sin(own)) * 40;
    const device ushort* far = roads + (r.goals.x * r.goals.y + side) * r.squares.x * r.squares.y;
    const float here = far[squareOf(at, r)] / 8.0;
    for (int k = 0; k < 9; k++) {
        const float a = own + (k & 1 ? 1 : -1) * ((k + 1) / 2) * 0.35;
        const float2 to = at + float2(cos(a), sin(a)) * 40;
        if (any(to < 4) || any(to > r.size - 4)) { if (dot(to - at, home) > 20) return to; continue; }
        const ushort there = far[squareOf(to, r)];
        if (there != 65535 && here - there / 8.0 > 6 && walk(shore, at, to, 0.1, r) >= 1) return to;
    }
    return seek(shore, roads, stands, at, r.goals.x * r.goals.y + side, self, r);
}
static inline uint goalOf(float2 at, constant Rules& r) {
    const int2 g = clamp(int2(at / r.size * float2(r.squares)) / 2, int2(0), r.goals - 1);
    return g.y * r.goals.x + g.x;
}

// Where to look for a foe further off than he sees: near, with few friends about it already, so that a fight spreads round its ends and into
// its gaps, and, for some moments, wherever everyone else is going: so knots form.
INTO float2 prey(const device uint* hosts, texture2d<float> shore, float2 at, uint side, uint3 who, int wide, constant Rules& r) {
    const int2 c = int2(at / HOST), most = (r.cells + 1) / 2 - 1;
    float best = 0;
    float2 to = 0;
    for (int y = max(c.y - wide, 0); y <= min(c.y + wide, most.y); y++) for (int x = max(c.x - wide, 0); x <= min(c.x + wide, most.x); x++) {
        const device uint* h = hosts + hostOf(int2(x, y), r);
        const uint foes = h[0] + h[1] + h[2] + h[3] - h[side];
        if (!foes) continue;
        const float3 luck = rand3(uint3(who.x, who.y, y << 12 | x) + who.z), rumour = rand3(uint3(x, y, who.z));
        const float2 o = (float2(x, y) + luck.yz) * HOST - at;
        const float worth = min(float(foes), 8.0) / (1 + 0.5 * h[side]) / (length(o) + 6) * (0.4 + luck.x) * (0.3 + 1.7 * rumour.x * rumour.x);
        if (worth > best) { best = worth; to = o; }
    }
    return best > 0 && (r.open || walk(shore, at, at + to, 0.1, r) >= 1) ? to : 0;
}
// How unevenly men keep their places on the move: the body ripples, each man has a gait of his own, and some fall behind and catch up.
INTO float2 ragged(float2 o, uint self, uint unit, float gap, constant Rules& r) {
    const float t = r.n * DT, turn = unit * 1.7;
    const float3 u = rand3(uint3(self, unit, 21));
    const float2 wave = float2(sin(o.y * 0.31 + t * 1.3 + turn) + 0.7 * sin(o.x * 0.17 - t * 0.9 + 2 * turn),
                               1.4 * sin(o.x * 0.12 + t * 1.7 + turn) + 0.9 * sin(o.x * 0.37 - t * 2.3 + 3 * turn) + 0.6 * sin(o.y * 0.23 + t * 1.1));
    const uint k = r.n + self * 5, beat = k / 45;
    const float2 own = mix(gauss2(uint3(self, unit, beat)), gauss2(uint3(self, unit, beat + 1)), smoothstep(0.0, 1.0, (k % 45) / 45.0));
    const float behind = u.x < 0.12 ? (5 + 26 * u.y) * (0.5 + 0.5 * sin(t * 0.5 + 6.2831853 * u.z)) : 0;
    return (wave * float2(0.9, 1.5) + clamp(own, -2.0, 2.0) * 0.8) * gap + float2(0, behind);
}

// What a man remembers of his way, beside the ticks until he can strike: whether he must go round, which way, how far out towards his
// place in the ranks his unit's ground lets him go, that he has run once and come back, and is not so easily
// carried off again; that he makes for foes further off than he sees; and, from bit 26, how long he still runs from where a shell came down.
constant uint ROUND = 1 << 8, HEADING = 0x1fe00, REACH = 0xfe0000, RALLIED = 1 << 24, HUNTS = 1 << 25, SCARED = 26;
static inline uint headed(float2 o) { return (uint(atan2(o.y, o.x) / (2 * M_PI_F) * 256 + 256.5) & 255) << 9; }
static inline float2 headingOf(uint wait) { const float a = float((wait >> 9) & 255) * (2 * M_PI_F / 256); return float2(cos(a), sin(a)); }

// How hot it burns where a man stands or means to go.
static inline float heatAt(texture2d<float> blaze, float2 at) { return blaze.read(uint2(clamp(at / HEARTH, float2(0), float2(blaze.get_width(), blaze.get_height()) - 1))).r; }
// Which way he goes who has fire before him or about him: out of it by the shortest way, sooner against the wind than with it, and otherwise round it.
static inline float2 shun(texture2d<float> blaze, texture2d<float> shore, constant Rules& r, float2 at, float2 want, float2 wind, float ahead, float rush, uint who) {
    const float go = length(want);
    if (heatAt(blaze, at) > AFIRE) {
        float best = 1e9;
        float2 out = 0;
        for (int k = 0; k < 16; k++) {
            const float a = k * M_PI_F / 8;
            const float2 way = float2(cos(a), sin(a));
            for (int far = 1; far <= 12; far++) {
                if (!r.open && room(shore, at + way * far * HEARTH, r) < 1) break;
                if (heatAt(blaze, at + way * far * HEARTH) > AFIRE) continue;
                const float cost = far * (1 + 0.25 * dot(way, wind)) - (go > 1 ? 1.5 * dot(way, want / go) : 0);
                if (cost < best) { best = cost; out = way; }
                break;
            }
        }
        return best < 1e9 ? out * rush : want;
    }
    if (go < 1 || heatAt(blaze, at + want / go * ahead) <= AFIRE) return want;
    for (int k = 1; k <= 10; k++) {
        const float a = ((k + who) & 1 ? 1 : -1) * ((k + 1) / 2) * 0.5;
        const float2 way = float2(cos(a) * want.x - sin(a) * want.y, sin(a) * want.x + cos(a) * want.y);
        if (heatAt(blaze, at + way / go * ahead) <= AFIRE) return way;
    }
    return 0;
}

// FIRE: whether they mind what burns.
template <bool RICH, bool FIRE>
kernel void moveOf(const device Soldier* sorted [[buffer(0)]], device Soldier* men [[buffer(1)]], const device uint* start [[buffer(2)]], constant Post* posts [[buffer(3)]],
                 constant Drill* drills [[buffer(4)]], const device Sense* senses [[buffer(5)]], const device uint* wounds [[buffer(6)]], const device Burst* bursts [[buffer(7)]],
                 constant float2* trails [[buffer(8)]], constant float2* flights [[buffer(9)]], device atomic_int* musters [[buffer(10)]], const device uint* numbers [[buffer(11)]],
                 device Grave* graves [[buffer(12)]], device atomic_uint* heads [[buffer(13)]], const device ushort* roads [[buffer(14)]], const device float2* stands [[buffer(15)]],
                 constant Post* before [[buffer(16)]], const device uint* hosts [[buffer(17)]],
                 const device Rig* rigs [[buffer(18)]], device Rig* driven [[buffer(19)]], device Crew* crews [[buffer(20)]], constant uint* rigOf [[buffer(21)]], device Shot* shots [[buffer(22)]],
                 constant Rules& r [[buffer(23)]], texture2d<float> land [[texture(0)]], texture2d<float> shore [[texture(1)]], texture2d<float> lodge [[texture(2)]], texture2d<float> lanes [[texture(3)]], texture2d<float> blaze [[texture(4)]], constant float2& wind [[buffer(24)]],
                 uint i [[thread_position_in_grid]]) {
    if (i >= start[r.cells.x * r.cells.y]) { men[i].mood = 0; return; }
    Soldier a = sorted[i];
    const Sense s = senses[i];
    constant Post& p = posts[a.unit];
    const uint kind = kindOf(a.mood), arm = drills[kind].arm, side = sideOf(a.mood), self = selfOf(a.mood), did = s.did & 3;
    constant Drill& d = drills[kind];
    const float shelter = 1 - 0.5 * land.sample(ground, a.at / r.size, level(0)).g;
    float hurt = (wounds[i] & 0xffff) / 1024.0 / d.health, shock = (wounds[i] >> 16) / 1024.0;
    const bool rides = RICH && d.long_ > 0;
    float2 thrown = rides ? 0 : float2(s.thrown), fled = 0;
    const uint own = rides ? rigOf[a.unit] + self : 0;
    // Those who lie down are hard for a burst to find.
    const float lies = RICH && d.low < 1 && length_squared(a.speed) < 25 ? mix(1.0, d.low, 0.7) : 1;
    // Trodden down by horse.
    hurt += length(thrown) * 0.0011 / d.health;
    shock += length(thrown) * 0.0012;
    for (uint k = 0; k < r.bursts; k++) {
        const device Burst& b = bursts[(r.n % BURST_TICKS) * r.bursts + k];
        if (b.size <= 0) break;
        const float2 o = a.at - b.at;
        if (rides) {
            // What bursts beside a body does little to it if it is not made for that.
            const float gap = max(besides(rigs[own].at, rigs[own].head, float2(d.long_, d.wide), b.at).far, 0.0) / b.size;
            if (gap > 1.5) continue;
            hurt += b.hurt * max(1 - gap * gap, 0.0) * through(b.kind >> 8 ? drills[(b.kind >> 8) - 1].pierce : ABOVE[min(b.kind, 4u)], d, b.kind >> 8 ? dot(normalize(o + 1e-3), rigs[own].head) : 1) / d.health;
            shock += r.shock * 0.12 * max(1 - gap, 0.0);
            continue;
        }
        const float far = length(o) / b.size;
        if (far > 3) continue;
        hurt += b.hurt * max(1 - far * far, 0.0) * shelter * lies / d.health;
        thrown += (far > 0.01 ? o / (far * b.size) : float2(1, 0)) * r.blast * max(1.3 - far, 0.0) / d.weight;
        shock += r.shock * (1 - far / 3);
        fled = o;
    }
    if (p.flags & ABOARD) { hurt = shock = 0; thrown = fled = 0; }
    if (p.flags & PHANTOM && (hurt > 0 || s.near < 2.8)) hurt = 9;
    a.health -= hurt;
    bool broken = a.mood & BROKEN, back = false;
    const bool off = broken && (any(a.at < 5) || any(a.at > r.size - 5));
    if (a.health <= 0 || off) {
        if (rides) {
            // It lies where it stood; what carries powder goes up.
            driven[own] = rigs[own];
            driven[own].harm = off ? 0 : 1;
            driven[own].scale = off || p.flags & PHANTOM ? 0 : rigs[own].scale;
            crews[own].died = r.n;
            crews[own].speed = 0;
            if (!off && d.armour > 1.5 && d.missile != BALL) {
                driven[own].heat = 1.6;
                shots[atomic_fetch_add_explicit(&heads[0], 1, memory_order_relaxed) % r.shots] = { a.at, a.at, r.n, r.n + 1 + self % 3, side | (a.unit << 10 | 512 | self) << 5 | STRIKES << 26, unit(pcg3(uint3(own, r.seed, 61)).x) < 0.45 ? 9u : 4u };
            }
        } else if (!off && !(p.flags & PHANTOM)) graves[atomic_fetch_add_explicit(&heads[2], 1, memory_order_relaxed)] = { a.at, r.n, side | (arm == GUNS ? GUN_LOST : 0) };
        a.mood = 0;
        men[i] = a;
        return;
    }

    // Nerve: it goes with wounds, with bursts close by, with blows from behind, when foes outnumber friends, as the unit bleeds, and when
    // friends run; it comes back in quiet. Some men stand longer than others, and some never come back.
    const float lost = lostOf(p.orders), running = runningOf(p.orders), crowd = s.friends + 1;
    const float grit = 0.55 + 0.9 * unit(pcg3(uint3(self, a.unit, 11)).x), rout = rides ? 0.0f : s.fleeing / crowd;
    uint proven = a.wait & RALLIED;
    float drain = hurt * 0.4 + shock * (1 + 3 * lost) + DT * r.dread * max(rout - 0.08, 0.0) * (broken ? 0 : proven ? 0.1 : 1);
    if (s.foes > 0) drain += DT * r.fear * (max(s.foes / crowd - 1, 0.0) + 4 * smoothstep(0.12, 0.55, lost));
    drain += DT * r.fear * smoothstep(0.25, 0.8, running) * (broken ? 0 : 1);
    // Who fights from afar and lying down has his fill of it when enough of his unit lies still.
    if (RICH && d.low < 1 && !broken) drain += DT * r.fear * 4.5 * smoothstep(0.3, 0.7, lost);
    // Cut off from home, a man has no quiet to come back in.
    const bool cut = p.flags & (CUT | BESET);
    if (cut && !broken) drain += DT * r.cut * (p.flags & BESET ? 2.6 : 1);
    a.nerve = min(a.nerve - drain / grit + (s.foes == 0 && !cut && (broken || rout < 0.4) ? DT * r.calm * (broken ? 1.4 : 1) : 0), 1.0);
    bool fresh = false;
    if (!broken && a.nerve < 0) { broken = true; fresh = true; a.nerve = -0.4; }
    if (broken) {
        a.nerve = max(a.nerve, -1.0);
        if (a.nerve > 0.4 && self % 16 < 13) { broken = false; back = true; proven = RALLIED; }
    }
    if (p.flags & BEATEN) { fresh |= !broken; broken = true; }
    if (p.flags & (VICTOR | PHANTOM)) { broken = false; a.nerve = 1; }

    const float free = r.open ? 99 : room(shore, a.at, r), ease = max(going(land, a.at, r), 0.3);
    const bool turn = (r.n + self) % 8 == 0 || back, looks = turn && !r.open;
    uint way = a.wait & (ROUND | HEADING | REACH | HUNTS), scared = a.wait >> SCARED;
    if (length_squared(fled) > 0 && !broken && arm != GUNS && !rides && (!RICH || d.low >= 1)) { scared = 14 + self % 24; way = (way & REACH) | headed(fled); }
    float2 want;
    bool bold = false;
    const bool charging = arm == HORSE && !rides && length_squared(a.speed) > GALLOP * GALLOP;
    if (broken) {
        scared = 0;
        if (turn || fresh) way = ROUND | headed(flee(shore, roads, stands, hosts, a.at, flights[side], side, self, r) - a.at);
        want = headingOf(way);
        if (s.near < 6 && !(p.flags & BEATEN && s.near > 3)) { want -= 1.2 * s.foe / max(s.near, 0.1); want /= max(length(want), 0.3); }
        want += 0.2 * gauss2(uint3(a.unit << 8 | self, (r.n + self) / 14, 3));
        want *= d.pace * (1.1 + 0.4 * unit(pcg3(uint3(self, a.unit, 12)).x));
    } else {
        // His place in the ranks. Those who waver give ground.
        float2 o = station(a.rank, max(numbers[a.unit], 1u), p);
        const float shy = s.foes > 0 || a.nerve < 0.35 ? max(0.45 - a.nerve, 0.0) : 0;
        if (p.shape == RING) o *= 1 - 0.5 * shy; else o.y += 14 * shy;
        // On the march a unit opens its ranks and keeps them, a little ragged; the faster it goes the looser it gets, until in a charge there are none.
        const float busy = engagedOf(p.orders);
        float2 drift = (p.at - before[a.unit].at) / DT;
        drift = busy > 0.02 ? 0 : drift * min(1.0, p.pace / max(length(drift), 0.01));
        const float gait = length(drift), haste = saturate(gait / d.rush), loose = arm == GUNS || rides ? 0 : haste * mix(0.22, 1.0, smoothstep(0.7, 0.95, haste)) * (p.shape == RING ? 0.6 : 1);
        if (p.shape != RING && p.shape != LOOSE && arm != GUNS) o.y *= 1 + 0.3 * smoothstep(0.1, 0.5, haste);
        // Whoever goes over the top keeps his place in the line.
        if (RICH && p.flags & LEVEL) o += ragged(o, self, a.unit, p.gap, r) * 0.42; else
        if (loose > 0.02) o += ragged(o, self, a.unit, p.gap, r) * loose * (p.shape == COLUMN ? float2(0.6, 1) : 1);
        const Stand stand = standOf(o, p, trails + a.unit * TRAIL);
        const float2 from = stand.from;
        float2 place = stand.off;
        // Men who stay where they are get down into the trench beside them, or to the windows of the house (Fronts.lodgings).
        if (lodge.get_width() > 1 && gait < 4 && !(p.flags & CHARGE) && arm != HORSE)
            place += lodge.sample(ground, (from + place) / r.size, level(0)).xy + 1.3 * (rand3(uint3(self, a.unit, 15)).xy * 2 - 1);
        if (looks && scared == 0) {
            // Those whose place is over the water crowd in among the others.
            const float some = walk(shore, from, from + place, 0.7, r);
            const uint reach = uint((some < 1 ? some * (0.3 + 0.7 * unit(pcg3(uint3(self, a.rank, 13)).x)) : 1) * 127);
            const float2 there = from + place * (reach / 127.0);
            way = reach << 17 | (way & HUNTS ? way & (HUNTS | HEADING) : 0);
            if (distance(there, a.at) > 5 && walk(shore, a.at, there, 0.1, r) < 1) {
                const float2 o = seek(shore, roads, stands, a.at, goalOf(there, r), self, r) - a.at;
                if (length_squared(o) > 1) way = reach << 17 | ROUND | headed(o);
            }
        } else if (r.open) way = 127 << 17 | (way & (HUNTS | HEADING));
        float2 to = from + place * (((way >> 17) & 127) / 127.0);
        want = to - a.at;
        const float far = length(want), hurry = p.pace * (0.9 + 0.25 * unit(pcg3(uint3(self, a.unit, 14)).x)) * (far > 25 ? 1.25 : 1);
        // Once bodies have met, ranks dissolve: every man near the seam goes for a foe of his own, and the bold press on past the first they meet.
        const bool hand = arm != GUNS && !rides && !(p.flags & (PHANTOM | VICTOR)), through = arm == HORSE && (charging || far > 20);
        // Nor does anyone who fights hand to hand stand and look on while the enemy is close by.
        const bool eager = busy > (d.range > 0 ? 0.12 : 0.02) || p.flags & CHARGE, brawls = hand && !through && p.shape != RING && far < 70 && (eager || d.range == 0);
        if (!brawls) way &= ~HUNTS;
        else if ((r.n + self) % 8 == 0 && scared == 0) {
            const float2 o = prey(hosts, shore, a.at, side, uint3(self, a.unit, r.n / 40), eager ? 4 : 3, r);
            if (length_squared(o) > 0) way = (way & REACH) | HUNTS | headed(o); else if (way & HUNTS) way &= REACH;
        }
        bold = brawls && way & HUNTS && unit(pcg3(uint3(self, a.unit, (r.n + self) / 50)).x) < 0.12;
        if (scared > 0) {
            scared--;
            want = headingOf(way) * d.rush * 0.7;
        } else if (hand && !through && s.near < 6 && did != 2 && !bold && (p.flags & CHARGE || s.near < 5)) {
            const float2 u = s.foe / max(s.near, 0.1);
            const float gap = s.near - (d.reach + d.wide) * 0.62;
            // Two who fight lean on each other, and go round each other, and so does the knot they are in. The draw takes his speed for the way he strikes.
            const uint2 knot = uint2(a.at / 26 + 0.4 * sin(r.n * 0.006 + a.at.yx * 0.05));
            want = u * clamp(gap * 6, 7.0, d.rush) + float2(-u.y, u.x) * (pcg3(uint3(knot, r.seed)).x & 1 ? 5 : -5) * (s.near < 5);
            way &= ~ROUND;
        } else if (way & HUNTS) want = headingOf(way) * d.rush * (0.7 + 0.4 * unit(pcg3(uint3(self, a.unit, 14)).x));
        else if (way & ROUND) want = headingOf(way) * hurry;
        else if (FIRE && rides && arm == HORSE && d.turn < 1.2) {
            // What beasts draw or carry cannot turn on the spot: it keeps the pace of its file, bears over to its place in it rather than making for it, and stands where the
            // file stands, near enough.
            const float2 ahead = p.shape == COLUMN && abs(o.x) > 0.5 ? float2(stand.off.y, -stand.off.x) / o.x : gait > 2 ? drift / gait : p.face;
            const float2 bear = want + ahead * 34;
            want = gait < 2 && far < 45 ? 0 : normalize(bear) * clamp(gait + dot(want, ahead) * 1.1, far > 60 ? d.pace : 0.0, hurry);
        }
        else {
            want = drift * (p.shape == COLUMN ? 0.0 : 1.0) + want * min(hurry, min(sqrt(d.limber * far), far * 4)) / max(far, 0.01);
            want *= min(1.0, hurry * 1.1 / max(length(want), 0.01));
        }
        if (p.flags & VICTOR && !rides) want += 7 * gauss2(uint3(a.unit << 8 | self, r.n / 7, 6));
    }
    if (FIRE && !(p.flags & ABOARD)) want = shun(blaze, rides ? lanes : shore, r, a.at, want, wind, rides ? d.long_ + 14 : 11, d.rush, a.unit);
    want *= ease;
    if (rides) {
        Rig q = rigs[own];
        float v = crews[own].speed;
        const float2 to = float2(s.thrown);
        const float go = length(want);
        // Round who is in the way.
        if (go > 1 && length_squared(to) > 0.01) want = normalize(want / go + to * 1.6) * go;
        const bool aims = p.aim.x >= 0 && !(p.flags & HOLD_FIRE);
        const float2 mark = aims ? normalize(p.aim - a.at + 1e-3) : s.near < 14 ? normalize(s.foe + 1e-3) : d.swing > 0 ? q.head : p.face;
        drive(q, v, want, d.swing > 0 || !aims ? p.face : mark, mark, s.did >> 2, s.fleeing, d);
        float2 next = a.at + q.head * v * DT + s.push * min(1.0, 1.2 / max(length(s.push), 0.01));
        if (!r.open) for (int k = -1; k <= 1; k++) {
            // Neither its nose nor its tail goes where nobody can stand.
            const float2 end = next + q.head * d.long_ * 0.8 * k;
            const float free = room(lanes, end, r), least = d.wide * 0.8;
            if (free >= least) continue;
            const float2 out = inland(lanes, end, r);
            next += out * min(least - free, 1.5);
            if (dot(q.head, out) * v < 0) v *= 0.8;
            q.head = normalize(q.head + out * 0.03 * sign(v + 0.01));
        }
        next = clamp(next, float2(2.01), r.size - 2.01);
        a.step = next - a.at;
        a.at = next;
        a.speed = q.head * v;
        q.at = next;
        q.side = p.colours;
        q.harm = min(1 - a.health, 0.75f);
        if (FIRE) q.flags = (q.flags & ~SMOKING) | (p.flags & SCREENED ? SMOKING : 0);
        const bool engine = d.armour > 1.5;
        q.heat = clamp((q.heat - (engine ? 0.25 : 0.0)) * 0.93 + (engine ? 0.25 : 0.0) + (did == 2 ? d.missile >= BULLET ? 0.7 : d.missile == BALL ? 1.0 : 0.0 : 0.0), 0.0, 1.8);
        if (d.missile == BOULDER || d.missile == BOLT) q.beat = did == 2 ? floor(q.beat) + 1.09 : min(q.beat + 1 / d.load, floor(q.beat) + 0.97);
        else q.beat += v * DT / (engine ? 9.0 : 11.0);
        driven[own] = q;
        crews[own].speed = v;
    } else {
    float2 change = want - a.speed;
    const float most = d.limber * DT * (dot(want, a.speed) < 0 ? 1.6 : 1.0);
    a.speed += change * min(1.0, most / max(length(change), 1e-4)) + thrown;
    // No one walks through a foe, and horse lose their impetus on each man they ride down.
    const float crush = s.did >> 2;
    if (charging) a.speed *= 1 - min(crush * 0.03, 0.6);
    else if (s.near < 6 && !bold) { const float2 u = s.foe / max(s.near, 0.01); a.speed -= u * max(dot(a.speed, u) - max((s.near - 2.2) * 14, 7.0), 0.0); }
    float2 step = a.speed * DT + s.push * r.shove;
    step *= min(1.0, 4.0 / max(length(step), 0.01));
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
    // Who comes by air comes down here or there about his unit's post.
    if (p.flags & ABOARD) { a.at = clamp(p.at + 13 * clamp(gauss2(uint3(a.rank, a.unit, 5)), -2.0, 2.0), float2(3), r.size - 3); a.speed = 0; }
    a.step = p.flags & ABOARD ? 0 : a.at - was;
    // A man held up by the press leans on it less.
    const float went = length(a.step) * (1 / DT), meant = length(a.speed);
    if (went < meant && !charging) a.speed *= mix(1.0, went / meant, 0.4);
    }
    a.wait = (did == 1 ? uint(d.beat) : max(a.wait & 255, 1u) - 1) | way | proven | scared << SCARED;
    // A shot is seen from 12 down to 9, a blow from 4 down to 1.
    const uint faded = max(flashOf(a.mood), 1u) - 1, flash = did ? (did == 1 ? 4 : 12) : faded == 8 ? 0 : faded, sore = hurt > 0.02 ? 6 : max(hurtOf(a.mood), 1u) - 1;
    a.mood = LIVING | (broken ? BROKEN : 0) | side << 2 | kindBits(kind) | flash << 8 | sore << 16 | self << 24;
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

template [[host_name("move")]] kernel decltype(moveOf<false, false>) moveOf<false, false>;
template [[host_name("moveRich")]] kernel decltype(moveOf<true, false>) moveOf<true, false>;
template [[host_name("moveField")]] kernel decltype(moveOf<true, true>) moveOf<true, true>;

// The armies as they are drawn up.
kernel void enlist(device Soldier* men [[buffer(0)]], const device uint* unitOf [[buffer(1)]], constant Post* posts [[buffer(2)]], constant Drill* drills [[buffer(3)]],
                   constant Rules& r [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    const uint u = unitOf[i];
    constant Post& p = posts[u];
    // Who has a body is known by it.
    const uint self = drills[p.kind & 15].long_ > 0 ? (i - p.first) & 255 : pcg3(uint3(i, r.seed, 2)).x & 255;
    const uint rank = i - p.first;
    const float2 o = station(rank, p.men, p);
    Soldier a = {};
    a.at = clamp(p.at - (p.shape == RING ? p.face * ringOf(p) : 0) + float2(-p.face.y, p.face.x) * o.x - p.face * o.y, float2(3), r.size - 3);
    a.health = 1;
    a.nerve = 0.8 + 0.2 * rand3(uint3(i, r.seed, 1)).x;
    a.unit = u;
    a.rank = rank;
    a.wait = i % 20 | 127 << 17;
    a.mood = LIVING | p.side << 2 | kindBits(p.kind) | self << 24;
    men[i] = a;
}
