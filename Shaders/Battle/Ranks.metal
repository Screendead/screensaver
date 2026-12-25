// Before anything else in a tick the men are sorted by the ground they stand on, so that each finds those near him in one look. The dead
// drop out. Within a cell they stand in the order of their units and ranks, whatever order the GPU's threads came in, so that a battle
// is the same battle every time it is fought.

// A formation is rows of men from its front back; a ring is a hollow square,
// whose rows are squares, from the outermost in. Which row place k is in, the first
// place of that row, and how many the row holds when it is full.
struct Row { uint row, start, full; };
static inline float ringOf(const Post p) { return p.files * p.gap * 0.5642; }  // how far the middle of a ring lies behind its post
// Half a side of a square's outermost row, in gaps: so many that all its men stand four deep, or three if they are few.
static inline float halfOf(const Post p) {
    const float n = p.files * p.files, deep = n < 160 ? 3 : 4;
    return round(n / (4 * deep) + deep - 1) * 0.5;
}
// Once round a square from the middle of its back: the place t of 4 along the way, on the square whose sides are 1 from its middle, and back.
static inline float2 roundAt(float t) {
    t = fmod(t + 2.5, 4.0);
    const float f = fract(t) * 2 - 1;
    return t < 1 ? float2(f, -1) : t < 2 ? float2(1, f) : t < 3 ? float2(-f, 1) : float2(-1, -f);
}
static inline float roundOf(float2 q) {
    const float2 p = q / max(max(abs(q.x), abs(q.y)), 1e-3);
    const float t = abs(q.y) >= abs(q.x) ? (q.y < 0 ? (p.x + 1) / 2 : 2 + (1 - p.x) / 2) : (q.x > 0 ? 1 + (p.y + 1) / 2 : 3 + (1 - p.y) / 2);
    return fmod(t + 1.5, 4.0);
}
static inline Row rowOf(uint k, const Post p) {
    if (p.flags & CAMPED) return { k / CAMPFIRE, k / CAMPFIRE * CAMPFIRE, CAMPFIRE };
    if (p.shape == WEDGE) { const uint row = uint(sqrt(k + 0.5)); return { row, row * row, 2 * row + 1 }; }
    if (p.shape == RING) {
        uint start = 0;
        for (uint row = 0;; row++) {
            const uint full = uint(max(8 * (halfOf(p) - row), 4.0));
            if (k < start + full) return { row, start, full };
            start += full;
        }
    }
    const uint files = max(uint(p.files), 1u), row = k / files;
    return { row, row * files, files };
}
// Place k of n, from the unit's post: so far to its right, so far back from its front; in a ring, from its middle.
static inline float2 station(uint k, uint n, const Post p) {
    if (p.flags & CAMPED) return campPlace(k, p);
    const Row w = rowOf(k, p);
    const float men = clamp(int(n) - int(w.start), 1, int(w.full)), file = float(k - w.start);
    if (p.shape == RING) {
        return roundAt((file + 0.5) / men * 4) * max(halfOf(p) - w.row, 0.5) * p.gap;
    }
    float2 at = float2(file - (men - 1) * 0.5, w.row) * p.gap;
    if (p.shape == LOOSE) at += clamp(gauss2(uint3(k, p.first, 9)), -2.0, 2.0) * p.gap * 0.22;
    return at;
}
// The same on the ground: from a point on the unit's axis, off to the side and back. A column's axis is the way its post has come.
struct Stand { float2 from, off; };
static inline Stand standOf(float2 o, const Post p, constant float2* t) {
    float2 from = p.at, ahead = p.face;
    if (p.shape == RING) from -= ahead * ringOf(p);
    if (p.shape == COLUMN) {
        float2 next = t[0], along = from - next;
        float left = o.y, len = length(along);
        for (uint k = 1; left > len && k < TRAIL; k++) { left -= len; from = next; next = t[k]; along = from - next; len = length(along); }
        if (len > 0.5) ahead = along / len;
        from -= ahead * left;
        o.y = 0;
    }
    return { from, float2(-ahead.y, ahead.x) * o.x - ahead * o.y };
}
// How far back along the way its post has come a place is, and how far to the right of it.
static inline float2 alongTrail(float2 at, const Post p, constant float2* t) {
    float2 from = p.at, best = 0;
    float gone = 0, near = 1e9;
    for (uint k = 0; k < TRAIL; k++) {
        float2 back = from - t[k];
        const float len = length(back);
        back = len > 0.01 ? back / len : p.face;
        const float y = clamp(dot(from - at, back), k == 0 ? -1e4 : 0.0, k == TRAIL - 1 ? 1e4 : len);
        const float2 o = at - (from - back * y);
        const float far = length(o);
        if (far < near - 0.01) { near = far; best = float2(dot(o, float2(-back.y, back.x)), gone + y); }
        gone += len;
        from = t[k];
    }
    return best;
}

// To dress its ranks a unit's men in hand are numbered afresh by where they stand: row by row from the front, and along each row, so that
// no man crosses another's way. Those who have broken get the numbers after.
kernel void stand(const device Soldier* men [[buffer(0)]], device float2* places [[buffer(1)]], constant Post* posts [[buffer(2)]], constant float2* trails [[buffer(3)]],
                  uint i [[thread_position_in_grid]]) {
    const Soldier a = men[i];
    if (!(a.mood & LIVING)) return;
    const Post p = posts[a.unit];
    if (!(p.orders & 1)) return;
    const float2 o = a.at - p.at;
    float2 q = float2(dot(o, float2(-p.face.y, p.face.x)), -dot(o, p.face));
    if (p.shape == COLUMN) q = alongTrail(a.at, p, trails + a.unit * TRAIL);
    places[p.first + a.rank] = float2(q.x, a.mood & BROKEN ? 1e6 : q.y);
}
constant float NOBODY = 1e9;
// A place as its unit is ordered by it: along a row, and from the front back. A ring's men are ordered about their own middle.
struct About { float2 middle, turn; };
static inline About about(const device float2* places, const Post p) {
    if (p.shape != RING) return { 0, float2(1, 0) };
    float3 sum = 0;
    for (uint j = p.first; j < p.first + p.men; j++) if (places[j].y < 1e6) sum += float3(places[j], 1);
    const float2 middle = sum.xy / max(sum.z, 1.0);
    // A square that wheels keeps every man his place: how far they all lag behind it is taken off before they are ordered.
    float3 lag = 0;
    for (uint j = p.first; j < p.first + p.men; j++) {
        if (places[j].y >= 1e6) continue;
        const float2 was = station(j - p.first, uint(sum.z), p), is = places[j] - middle;
        lag += float3(dot(was, is), was.x * is.y - was.y * is.x, length(was) * length(is));
    }
    const float whole = length(lag.xy);
    return { middle, whole > 0.9 * lag.z && whole > 1 ? lag.xy / whole : float2(1, 0) };
}
// One body for every call: were it built into each loop its last bits could differ between them, and two men would be given one place.
[[gnu::noinline]] static float2 ordered(float2 q, About a, const Post p) {
    if (p.shape != RING || q.y >= 1e6) return q;
    q -= a.middle;
    q = float2(q.x * a.turn.x + q.y * a.turn.y, q.y * a.turn.x - q.x * a.turn.y);
    return float2(roundOf(q), -max(abs(q.x), abs(q.y)));
}
kernel void rows(const device float2* places [[buffer(0)]], const device uint* unitOf [[buffer(1)]], constant Post* posts [[buffer(2)]], device uint2* ranks [[buffer(3)]],
                 device uint* numbers [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    constant Post& p = posts[unitOf[i]];
    if (!(p.orders & 1)) return;
    ranks[i] = uint2(~0u, 0);
    if (places[i].y >= NOBODY) return;
    const About middle = about(places, p);
    const float mine = ordered(places[i], middle, p).y;
    uint k = 0, n = 0;
    for (uint j = p.first; j < p.first + p.men; j++) {
        const float his = ordered(places[j], middle, p).y;
        k += his < mine || (his == mine && j < i);
        n += his < 1e6;
    }
    ranks[i] = uint2(k, mine < 1e6 ? rowOf(k, p).row : 65536 + k);
    if (k == 0) numbers[unitOf[i]] = n;
}
kernel void files(const device float2* places [[buffer(0)]], const device uint* unitOf [[buffer(1)]], constant Post* posts [[buffer(2)]], const device uint2* ranks [[buffer(3)]],
                  device uint* dressed [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    constant Post& p = posts[unitOf[i]];
    if (!(p.orders & 1) || ranks[i].x == ~0u) return;
    const uint2 mine = ranks[i];
    if (mine.y >= 65536) { dressed[i] = mine.x; return; }
    const About middle = about(places, p);
    const float x = ordered(places[i], middle, p).x;
    uint k = rowOf(mine.x, p).start;
    for (uint j = p.first; j < p.first + p.men; j++) {
        if (ranks[j].y != mine.y || ranks[j].x == ~0u) continue;
        const float his = ordered(places[j], middle, p).x;
        k += his < x || (his == x && j < i);
    }
    dressed[i] = k;
}
kernel void clearPlaces(device float2* places [[buffer(0)]], uint i [[thread_position_in_grid]]) { places[i] = NOBODY; }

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
// Who stands where: his unit and rank, by which he is ordered, and where his record is.
kernel void place(const device Soldier* men [[buffer(0)]], device uint2* order [[buffer(1)]], device atomic_uint* tallies [[buffer(2)]], const device uint* start [[buffer(3)]],
                  constant Post* posts [[buffer(4)]], const device uint* dressed [[buffer(5)]], constant Rules& r [[buffer(6)]], uint i [[thread_position_in_grid]]) {
    if (!(men[i].mood & LIVING)) return;
    const uint c = cellOf(men[i].at, r), u = men[i].unit;
    constant Post& p = posts[u];
    const uint rank = p.orders & 1 ? dressed[p.first + men[i].rank] : men[i].rank;
    order[start[c] + atomic_fetch_add_explicit(&tallies[c], 1, memory_order_relaxed)] = uint2(u << 10 | rank, i);
}
kernel void settle(device uint2* order [[buffer(0)]], const device uint* start [[buffer(1)]], device uint* tallies [[buffer(2)]], uint c [[thread_position_in_grid]]) {
    const uint from = start[c], to = start[c + 1];
    if (tallies[c]) tallies[c] = 0;
    for (uint i = from + 1; i < to; i++) {
        const uint2 a = order[i];
        uint j = i;
        while (j > from && (order[j - 1].x > a.x || (order[j - 1].x == a.x && order[j - 1].y > a.y))) { order[j] = order[j - 1]; j--; }
        if (j != i) order[j] = a;
    }
}
// How many men of each side, or who seem to be, stand in each square of HOST units: what draws a man into a fight beyond his own sight.
constant float HOST = 8;
static inline uint hostOf(int2 q, constant Rules& r) { return uint(q.y * ((r.cells.x + 1) / 2) + q.x) * 4; }
kernel void host(const device Figure* men [[buffer(0)]], const device uint* start [[buffer(1)]], device atomic_uint* hosts [[buffer(2)]], constant Rules& r [[buffer(3)]],
                 uint i [[thread_position_in_grid]]) {
    if (i >= start[r.cells.x * r.cells.y] || men[i].tag & RUNS) return;
    const int2 q = clamp(int2(men[i].at / HOST), int2(0), (r.cells + 1) / 2 - 1);
    atomic_fetch_add_explicit(&hosts[hostOf(q, r) + ((men[i].tag >> 16) & 3)], 1, memory_order_relaxed);
}
kernel void wipe(device uint* a [[buffer(0)]], uint i [[thread_position_in_grid]]) { a[i] = 0; }
kernel void gather(const device Soldier* men [[buffer(0)]], const device uint2* order [[buffer(1)]], device Soldier* sorted [[buffer(2)]], device Figure* figures [[buffer(3)]],
                   device uint* wounds [[buffer(4)]], const device uint* start [[buffer(5)]], constant Post* posts [[buffer(6)]], constant Rules& r [[buffer(7)]],
                   uint i [[thread_position_in_grid]]) {
    if (i >= start[r.cells.x * r.cells.y]) return;
    Soldier a = men[order[i].y];
    a.rank = order[i].x & 1023;
    sorted[i] = a;
    wounds[i] = 0;
    constant Post& p = posts[a.unit];
    const uint side = sideOf(a.mood);
    const bool covert = p.colours != side && !(p.flags & CHARGE);
    // Who is still in the air is nowhere, for whoever stands here.
    figures[i] = { p.flags & ABOARD ? float2(-400) : a.at, half2(a.speed), a.unit | (kindOf(a.mood) & 7) << 10 | (kindOf(a.mood) & 8) << 12 | side << 13 | (covert ? p.colours : side) << 16 | (a.mood & BROKEN || p.flags & ABOARD ? RUNS : 0)
        | (p.flags & PHANTOM ? UNREAL : 0) | (p.flags & HIDDEN ? UNSEEN : 0) | (p.shape == RING ? BRACED : 0) | (covert ? COVERT : 0) };
}
