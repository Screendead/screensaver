// Before anything else in a tick the men are sorted by the ground they stand on, so that each finds those near him in one look. The dead
// drop out. Within a cell they stand in the order of their units and ranks, whatever order the GPU's threads came in, so that a battle
// is the same battle every time it is fought.

// The rolls of each unit: a bit for each rank whose man is in hand, and one for each whose man has broken.
constant uint ROLL = 32;

kernel void tally(const device Soldier* men [[buffer(0)]], device atomic_uint* tallies [[buffer(1)]], constant Rules& r [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    if (men[i].mood & LIVING) atomic_fetch_add_explicit(&tallies[cellOf(men[i].at, r)], 1, memory_order_relaxed);
}
// Where each cell's men begin: along each row of cells, over the rows, and along each row again.
kernel void rowSum(const device uint* tallies [[buffer(0)]], device uint* rows [[buffer(1)]], constant Rules& r [[buffer(2)]], uint y [[thread_position_in_grid]]) {
    uint sum = 0;
    for (int x = 0; x < r.cells.x; x++) sum += tallies[y * r.cells.x + x];
    rows[y] = sum;
}
kernel void rowScan(device uint* rows [[buffer(0)]], device uint* start [[buffer(1)]], constant Rules& r [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    uint sum = 0;
    for (int y = 0; y < r.cells.y; y++) { const uint here = rows[y]; rows[y] = sum; sum += here; }
    start[r.cells.x * r.cells.y] = sum;
}
kernel void rowFill(device uint* tallies [[buffer(0)]], const device uint* rows [[buffer(1)]], device uint* start [[buffer(2)]], constant Rules& r [[buffer(3)]],
                    uint y [[thread_position_in_grid]]) {
    uint sum = rows[y];
    for (int x = 0; x < r.cells.x; x++) {
        const uint c = y * r.cells.x + x;
        start[c] = sum;
        sum += tallies[c];
        tallies[c] = 0;
    }
}
// Every second or so a unit closes up: its men in hand take the ranks from the front on, and those who have broken the ones after.
kernel void place(const device Soldier* men [[buffer(0)]], device Soldier* sorted [[buffer(1)]], device atomic_uint* tallies [[buffer(2)]], const device uint* start [[buffer(3)]],
                  const device uint* rolls [[buffer(4)]], constant Rules& r [[buffer(5)]], uint i [[thread_position_in_grid]]) {
    Soldier a = men[i];
    if (!(a.mood & LIVING)) return;
    if ((r.n + a.unit * 7) % 32 == 0) {
        const device uint* roll = rolls + a.unit * 2 * ROLL;
        const bool broken = a.mood & BROKEN;
        const uint word = a.rank / 32;
        uint before = 0;
        for (uint w = 0; w < (broken ? ROLL : word); w++) before += popcount(roll[w]);
        if (broken) for (uint w = 0; w < word; w++) before += popcount(roll[ROLL + w]);
        a.rank = before + popcount(roll[(broken ? ROLL : 0) + word] & ((1u << (a.rank % 32)) - 1));
    }
    const uint c = cellOf(a.at, r);
    sorted[start[c] + atomic_fetch_add_explicit(&tallies[c], 1, memory_order_relaxed)] = a;
}
static inline uint key(const device Soldier& a) { return a.unit << 10 | a.rank; }
kernel void order(device Soldier* men [[buffer(0)]], const device uint* start [[buffer(1)]], uint c [[thread_position_in_grid]]) {
    const uint from = start[c], to = start[c + 1];
    for (uint i = from + 1; i < to; i++) {
        const Soldier a = men[i];
        const uint k = a.unit << 10 | a.rank;
        uint j = i;
        while (j > from && key(men[j - 1]) > k) { men[j] = men[j - 1]; j--; }
        if (j != i) men[j] = a;
    }
}
kernel void wipe(device uint* a [[buffer(0)]], uint i [[thread_position_in_grid]]) { a[i] = 0; }
