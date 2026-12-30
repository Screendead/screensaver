// What there is to hear of a tick, counted where it happens (Sources/Strata/Sound/Battle+Din.swift reads it as soon as the tick's work is done, and makes a Din
// of it; it is no part of the battle, and nothing a man does depends on it). Whole numbers, which add up the same in whatever order they come.
// For each of DIN_ACROSS by DIN_DOWN parts of the field, DIN_COUNTS numbers. By sort of troops, sixteen each: who struck, who fired, who is on the move, and the
// sum of their speeds. Then the men in hand, running, fallen and at grips; the bursts, the sum of their sizes, and from bit 0, 8 and 16 how many of them were
// mines, magazines and rockets; the shells that will come down DIN_AHEAD ticks on; and of arrows, the ticks that those loosed there will fly, added up, and how many come down there.
// After those, what is heard singly from above, each with the moment of the tick it is seen at: every gun, engine and burst, and of small arms as many as an ear can keep
// apart. How many there are, then for each of at most DIN_EVENTS where it is (two floats), what it is (a burst: 1 and its kind, and from bit 8 its size; whoever fires: 16 and
// his sort of troops, and from bit 8 his unit), and its moment, 0 to 1. And last, for what it costs: how often each side's men have fired, by sort of troops.
constant uint DIN_ACROSS = 12, DIN_DOWN = 8, DIN_COUNTS = 74;
constant uint DIN_STRUCK = 0, DIN_FIRED = 16, DIN_MOVING = 32, DIN_SPEED = 48, DIN_HAND = 64, DIN_BROKEN = 65, DIN_FELL = 66, DIN_GRIPS = 67;
constant uint DIN_BURSTS = 68, DIN_SIZE = 69, DIN_KINDS = 70, DIN_INCOMING = 71, DIN_FLIGHT = 72, DIN_LANDED = 73;
constant uint DIN_EVENTS = 96, DIN_EVENT = DIN_ACROSS * DIN_DOWN * DIN_COUNTS, DIN_GUN = 16, DIN_SPENT = DIN_EVENT + 1 + DIN_EVENTS * 4;
// A shell is heard coming for the last second before it bursts.
constant uint DIN_AHEAD = 8;

static inline void dinAdd(device atomic_uint* heard, float2 at, uint what, uint much, constant Rules& r) {
    const uint2 c = min(uint2(saturate(at / r.size) * float2(DIN_ACROSS, DIN_DOWN)), uint2(DIN_ACROSS - 1, DIN_DOWN - 1));
    atomic_fetch_add_explicit(&heard[(c.y * DIN_ACROSS + c.x) * DIN_COUNTS + what], much, memory_order_relaxed);
}
// Whether he has a machine gun (Battle.quick).
static inline bool quickOf(constant Drill& d) { return d.missile == BULLET && (d.rounds > 4 || d.load < 20); }
// The order they come in is the order the threads came in: whoever reads them sorts them.
static inline void dinEvent(device atomic_uint* heard, float2 at, uint what, float moment) {
    const uint k = atomic_fetch_add_explicit(&heard[DIN_EVENT], 1, memory_order_relaxed);
    if (k >= DIN_EVENTS) return;
    device atomic_uint* e = heard + DIN_EVENT + 1 + k * 4;
    atomic_store_explicit(&e[0], as_type<uint>(at.x), memory_order_relaxed);
    atomic_store_explicit(&e[1], as_type<uint>(at.y), memory_order_relaxed);
    atomic_store_explicit(&e[2], what, memory_order_relaxed);
    atomic_store_explicit(&e[3], as_type<uint>(moment), memory_order_relaxed);
}
// After the men have moved: `men` are as this tick leaves them, in the order of `senses`. `odds`: how likely a single shot of small arms is to be told of, and a machine gun's.
kernel void dinCount(const device Soldier* men [[buffer(0)]], const device Sense* senses [[buffer(1)]], const device uint* start [[buffer(2)]], const device Burst* bursts [[buffer(3)]],
                     const device Shot* shots [[buffer(4)]], device atomic_uint* heard [[buffer(5)]], constant Drill* drills [[buffer(6)]], constant Rules& r [[buffer(7)]],
                     constant float2& odds [[buffer(8)]], uint i [[thread_position_in_grid]]) {
    if (i < r.bursts) {
        const Burst b = bursts[(r.n % BURST_TICKS) * r.bursts + i];
        if (b.size > 0) {
            dinAdd(heard, b.at, DIN_BURSTS, 1, r);
            dinAdd(heard, b.at, DIN_SIZE, uint(b.size + 0.5), r);
            const uint kind = b.kind & 255;
            if (kind > 0 && kind < 4) dinAdd(heard, b.at, DIN_KINDS, 1u << (8 * (kind - 1)), r);
            // It is drawn from the moment of whoever fired it (Blast.metal).
            dinEvent(heard, b.at / r.size, 1 + min(kind, 3u) + (min(uint(b.size + 0.5), 1023u) << 8), momentOf(b.seed));
        }
    }
    if (i < r.shots && (shots[i].burst & 1023) > 0 && shots[i].lands == r.n + DIN_AHEAD) dinAdd(heard, shots[i].to, DIN_INCOMING, 1, r);
    if (i < r.shots && shots[i].lands >= r.n && drills[kindBy(shots[i].side)].missile == ARROW) {
        if (shots[i].born == r.n) dinAdd(heard, shots[i].from, DIN_FLIGHT, shots[i].lands - r.n, r);
        if (shots[i].lands == r.n) dinAdd(heard, shots[i].to, DIN_LANDED, 1, r);
    }
    if (i >= start[r.cells.x * r.cells.y]) return;
    const Soldier a = men[i];
    if (!(a.mood & LIVING)) {
        // Whoever left the field alive made no sound doing so.
        if (a.health <= 0) dinAdd(heard, a.at, DIN_FELL, 1, r);
        return;
    }
    const uint kind = kindOf(a.mood), did = senses[i].did & 3;
    if (did == 1) dinAdd(heard, a.at, DIN_STRUCK + kind, 1, r);
    if (did == 2) {
        dinAdd(heard, a.at, DIN_FIRED + kind, 1, r);
        atomic_fetch_add_explicit(&heard[DIN_SPENT + (sideOf(a.mood) & 3) * 16 + kind], 1, memory_order_relaxed);
        // Whatever fires what bursts is a gun, what throws a bolt or a stone an engine; and each is seen to fire at its man's own moment.
        constant Drill& d = drills[kind];
        const uint who = a.unit << 10 | a.rank;
        const bool shoots = d.missile == BALL || d.missile == BULLET;
        if (d.burst > 0 || d.missile == BOLT || d.missile == BOULDER || (shoots && rand3(uint3(who, r.n, 61)).x < (quickOf(d) ? odds.y : odds.x))) dinEvent(heard, a.at / r.size, (DIN_GUN + kind) | uint(a.unit) << 8, momentOf(who));
    }
    const float speed = length(a.speed);
    // Men who only shift where they stand are not on the move.
    if (speed > 8) {
        dinAdd(heard, a.at, DIN_MOVING + kind, 1, r);
        dinAdd(heard, a.at, DIN_SPEED + kind, uint(speed + 0.5), r);
    }
    if (a.mood & BROKEN) { dinAdd(heard, a.at, DIN_BROKEN, 1, r); return; }
    dinAdd(heard, a.at, DIN_HAND, 1, r);
    if (senses[i].near < 5) dinAdd(heard, a.at, DIN_GRIPS, 1, r);
}
