// What is seen of a man beyond what the battle knows of him. A battle goes in ticks, eight to a second of whoever looks on, and whatever is drawn of a man must be the same as a tick
// ends and as the next begins, or he jumps. His place in the ranks is another whenever they are dressed, his record's place among the others in every tick, and his heading is
// whichever way his last step took him. So each carries this with him, and nothing in the battle reads it.
struct Guise {
    half2 was, looks;               // which way he looked as the last tick ended, and which way he does as this one ends
    half2 pace, pike;               // how fast he goes, units a second, evened out, and how far his pike is down, or how warm his gun's barrel is, or how much of him there is to see if he
                                    // is an illusion, at the same two moments
    float gone, moment;             // how far he has walked; and his moment (momentOf) in the tick in which he last struck or fired, or falls
    uint who;                       // the same number from first to last, and from bit 24 what selfOf says
};
constant uint WHO = 0xffffff;
// Where the colours of a unit were as the last tick ended and are as this one does, and the tick in which somebody last had them; and who has them.
struct Colours { float2 was, at; uint n; };
struct Bearer { float2 at, step; uint n; };

// Whoever has a dress of his own is a man on foot or on a horse, whatever his unit is for.
static inline uint armOf(constant Drill& d) { return d.dress == 0 ? d.arm : DRESSES[d.dress].mount > 0 ? HORSE : d.arm == RANGERS ? RANGERS : RIFLES; }
// The moment in tick n at which somebody falls who stood at `at`: as the shell bursts, if it was a shell.
static inline float fallsAt(float2 at, uint n, const device Burst* bursts, uint most) {
    for (uint k = 0; k < most; k++) {
        const device Burst& b = bursts[(n % BURST_TICKS) * most + k];
        if (b.size <= 0) break;
        if (distance(at, b.at) < b.size) return momentOf(b.seed);
    }
    return rand3(uint3(as_type<uint2>(at), n)).x;
}

// The ranks of an illusion have nobody inside them.
static inline bool hollow(Soldier a, constant Post& p) {
    const Row w = rowOf(a.rank, p);
    const uint file = a.rank - w.start;
    return w.row > 0 && (p.shape == RING || (file > 0 && file + 1 < w.full && w.start + w.full < p.men * (1 - lostOf(p.orders))));
}
// `fresh`: nobody has one yet.
kernel void guise(const device Soldier* men [[buffer(0)]], const device uint2* order [[buffer(1)]], const device uint* start [[buffer(2)]], constant Post* posts [[buffer(3)]], constant Drill* drills [[buffer(4)]],
                  const device Burst* bursts [[buffer(5)]], const device Guise* before [[buffer(6)]], device Guise* now [[buffer(7)]], device uint* roll [[buffer(8)]], device Bearer* bearers [[buffer(9)]],
                  constant Rules& r [[buffer(10)]], constant uint& fresh [[buffer(11)]], uint i [[thread_position_in_grid]]) {
    if (i >= start[r.cells.x * r.cells.y]) { now[i].who = WHO; return; }
    const Soldier a = men[i];
    constant Post& p = posts[a.unit];
    Guise g = before[order[i].y];
    if (fresh) g = { half2(p.face), half2(p.face), 0, 0, 0, 0, order[i].y | selfOf(a.mood) << 24 };
    roll[g.who & WHO] = i;
    if (!(a.mood & LIVING)) { g.was = g.looks; g.pace.x = g.pace.y; g.pike.x = g.pike.y; g.moment = fallsAt(a.at, r.n, bursts, r.bursts); now[i] = g; return; }
    constant Drill& d = drills[kindOf(a.mood)];
    const uint arm = armOf(d);
    const bool broken = a.mood & BROKEN;
    const float pace = length(a.step) * 30;
    // Who shoots looks at his mark; who rides or runs, and anybody who fights in open order, where he is going, and so does a man in a melee, more or less.
    float2 to = p.face;
    if ((arm == GUNS || arm == RIFLES || arm == RANGERS) && p.aim.x >= 0) to = normalize(p.aim - a.at + 1e-3);
    if (d.pole > 0 && p.shape == RING) to = normalize(a.at - (p.at - p.face * ringOf(p)) + 1e-3);
    const float goes = arm == HORSE || broken || d.dress >= 10 ? 1 : d.arm == FOOT && engagedOf(p.orders) > 0.02 ? 0.45 : 0;
    if (goes > 0 && pace > 0.1) { const float2 way = mix(to, a.step * 30 / pace, goes * smoothstep(1.5, 5.0, pace)); if (length_squared(way) > 0.01) to = normalize(way); }
    // He turns no faster than a man can, and on a horse no faster than that.
    const float2 was = fresh ? to : normalize(float2(g.looks));
    const float most = arm == GUNS ? 0.15 : arm == HORSE ? 0.35 : 0.7, by = clamp(0.5 * atan2(was.x * to.y - was.y * to.x, dot(was, to)), -most, most);
    const float2 u = float2(cos(by), sin(by));
    g.was = half2(was);
    g.looks = half2(float2(was.x * u.x - was.y * u.y, was.y * u.x + was.x * u.y));
    g.pace = half2(g.pace.y, mix(float(g.pace.y), pace, fresh ? 1.0 : 0.4));
    const bool levels = d.pole > 0 && !broken && !(p.flags & (PHANTOM | HIDDEN)) && rowOf(a.rank, p).row * 2.4 < d.pole;
    g.pike = half2(g.pike.y, mix(float(g.pike.y), levels ? 1.0 : 0.0, fresh ? 1.0 : 0.25));
    g.gone += pace / 30;
    const uint flash = flashOf(a.mood);
    if (flash == 12 || flash == 4) g.moment = momentOf(a.unit << 10 | a.rank);
    // It cools for as long as it takes to load, and longer.
    if (arm == GUNS) g.pike.y = flash == 12 ? 1.0 : g.pike.x * exp(-0.2 / r.pace);
    // As their ranks are dressed others of them become the shell: they come and go by and by.
    if (p.flags & PHANTOM) g.pike.y = mix(fresh ? (hollow(a, p) ? 0.0 : 1.0) : float(g.pike.x), hollow(a, p) ? 0.0 : 1.0, min(1.5 / r.pace, 1.0));
    now[i] = g;
    // In the middle of its front each unit has its colours.
    if (!broken && arm != GUNS && arm != RANGERS && d.long_ <= 0 && p.men > 100 && a.rank == uint(p.files) / 2) bearers[a.unit] = { a.at, a.step, r.n };
}
// When the ranks are dressed another man stands in the middle of the front: the colours are handed along to him, no faster than somebody runs. If he falls who has them they stand
// there until the next man takes them, unless nobody does for STANDS ticks.
constant uint STANDS = 48;
kernel void colours(const device Bearer* bearers [[buffer(0)]], const device Colours* before [[buffer(1)]], device Colours* now [[buffer(2)]], constant Rules& r [[buffer(3)]], uint u [[thread_position_in_grid]]) {
    const Bearer b = bearers[u];
    const Colours c = before[u];
    const float2 from = b.at - b.step, o = from - c.at;
    const float far = length(o);
    if (b.n != r.n) now[u] = { c.at, c.at, c.n };
    else if (c.n == 0 || r.n - c.n > STANDS || far > 80) now[u] = { from, b.at, r.n };
    else now[u] = { c.at, c.at + b.step + o * min(0.25, 1.1 / max(far, 1e-3)), r.n };
}

// A man as he is seen at this moment: number k, wherever his record is by now. Whoever falls in this tick stands until his moment has come.
struct Seen {
    Soldier man;
    float2 at, looks;
    float pace, pike, gone, moment;
    bool there;
};
static inline Seen seenMan(uint k, const device Soldier* men, const device Guise* guises, const device uint* roll, constant Post* posts, constant Look& v) {
    const uint i = roll[k];
    const Guise g = guises[i];
    Seen s;
    s.man = men[i];
    s.there = (g.who & WHO) == k;
    if (!s.there) return s;
    if (!(s.man.mood & LIVING)) {
        s.there = v.part < g.moment;
        s.man.mood = LIVING | kindBits(posts[s.man.unit].kind) | g.who >> 24 << 24;
        s.man.step = 0;
    }
    s.at = s.man.at - s.man.step * (1 - v.part);
    s.looks = normalize(mix(float2(g.was), float2(g.looks), v.part));
    s.pace = mix(float(g.pace.x), float(g.pace.y), v.part);
    s.pike = mix(float(g.pike.x), float(g.pike.y), v.part);
    s.gone = g.gone - length(s.man.step) * (1 - v.part);
    s.moment = g.moment;
    return s;
}
// What is a man's own for as long as he lives.
static inline float3 ownOf(Soldier a) { return rand3(uint3(a.unit, selfOf(a.mood), 3)); }
// How far a man stands from his place in the rank: a pace this way or that, which goes with him, and with those beside him where the ground bends the rank. `at` is where he is seen.
static inline float2 strayOf(float2 at, float2 own, constant Look& v, float2 seen_) {
    if (!FED) return (own - 0.5) * 0.5;
    return (own - 0.5) * 1.6 * seen_.x * abs(seen_.y) + 4.0 * (float2(lattice(at / 11, 201), lattice(at / 11, 202)) - 0.5);
}
