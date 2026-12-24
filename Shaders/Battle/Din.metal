// What there is to hear of a tick, counted where it happens: for each of DIN_ACROSS by DIN_DOWN parts of the field, DIN_COUNTS whole numbers, which add up the
// same in whatever order they come (Sources/Strata/Sound/Battle+Din.swift reads them three ticks later, as command reads the musters, and makes a Din of them).
// By sort of troops, sixteen each: who struck, who fired, who is on the move, and the sum of their speeds. Then the men in hand, running, fallen and at grips; the bursts,
// the sum of their sizes, and from bit 0, 8 and 16 how many of them were mines, magazines and rockets; and the shells that will come down DIN_AHEAD ticks on.
constant uint DIN_ACROSS = 12, DIN_DOWN = 8, DIN_COUNTS = 72;
constant uint DIN_STRUCK = 0, DIN_FIRED = 16, DIN_MOVING = 32, DIN_SPEED = 48, DIN_HAND = 64, DIN_BROKEN = 65, DIN_FELL = 66, DIN_GRIPS = 67;
constant uint DIN_BURSTS = 68, DIN_SIZE = 69, DIN_KINDS = 70, DIN_INCOMING = 71;
// A shell is heard coming for a second: the three ticks it takes to be told of it, and eight.
constant uint DIN_AHEAD = 11;

static inline void dinAdd(device atomic_uint* heard, float2 at, uint what, uint much, constant Rules& r) {
    const uint2 c = min(uint2(saturate(at / r.size) * float2(DIN_ACROSS, DIN_DOWN)), uint2(DIN_ACROSS - 1, DIN_DOWN - 1));
    atomic_fetch_add_explicit(&heard[(c.y * DIN_ACROSS + c.x) * DIN_COUNTS + what], much, memory_order_relaxed);
}
// After the men have moved: `men` are as this tick leaves them, in the order of `senses`.
kernel void dinCount(const device Soldier* men [[buffer(0)]], const device Sense* senses [[buffer(1)]], const device uint* start [[buffer(2)]], const device Burst* bursts [[buffer(3)]],
                     const device Shot* shots [[buffer(4)]], device atomic_uint* heard [[buffer(5)]], constant Rules& r [[buffer(6)]], uint i [[thread_position_in_grid]]) {
    if (i < r.bursts) {
        const Burst b = bursts[(r.n % BURST_TICKS) * r.bursts + i];
        if (b.size > 0) {
            dinAdd(heard, b.at, DIN_BURSTS, 1, r);
            dinAdd(heard, b.at, DIN_SIZE, uint(b.size + 0.5), r);
            const uint kind = b.kind & 255;
            if (kind > 0 && kind < 4) dinAdd(heard, b.at, DIN_KINDS, 1u << (8 * (kind - 1)), r);
        }
    }
    if (i < r.shots && (shots[i].burst & 1023) > 0 && shots[i].lands == r.n + DIN_AHEAD) dinAdd(heard, shots[i].to, DIN_INCOMING, 1, r);
    if (i >= start[r.cells.x * r.cells.y]) return;
    const Soldier a = men[i];
    if (!(a.mood & LIVING)) {
        // Whoever left the field alive made no sound doing so.
        if (a.health <= 0) dinAdd(heard, a.at, DIN_FELL, 1, r);
        return;
    }
    const uint kind = kindOf(a.mood), did = senses[i].did & 3;
    if (did == 1) dinAdd(heard, a.at, DIN_STRUCK + kind, 1, r);
    if (did == 2) dinAdd(heard, a.at, DIN_FIRED + kind, 1, r);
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
