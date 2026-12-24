// What a man sees about him, and what he does about it. Wounds are whole numbers, 1024 to a life, so that they add up the same in any
// order; from bit 16 on, what they do to his nerve beside.

// How well an arm's blows tell on another's: pikes stop horse, horse rides down whoever has none.
constant float VERSUS[6][6] = {
    { 1.0, 1.3, 1.3, 1.5, 1.2, 1.0 },
    { 0.8, 1.0, 0.7, 1.0, 1.0, 1.0 },
    { 0.8, 1.7, 1.3, 2.0, 1.6, 1.4 },
    { 0.5, 0.5, 0.5, 0.5, 0.5, 0.5 },
    { 0.8, 1.0, 0.6, 1.4, 1.0, 1.0 },
    { 1.0, 1.5, 0.9, 3.0, 1.3, 1.0 },
};
// How much room a man takes up, either side.
constant float BODY[6] = { 0.95, 0.95, 1.45, 2.2, 0.95, 0.95 };
// Of blows, and of bullets that find a man, only so many tell, and those the harder: a fight is lively, and yet a matter of luck.
constant float TELLS = 0.4, STINGS = 0.5;
// Who is ready before a foe comes within reach has lost some time, and gets it back here.
constant float KEEN = 1.13;
constant float GALLOP = 20;         // units a second from which horse ride men over

static inline uint wound(float hurt, float shock) { return min(uint(hurt * 1024 + 0.5), 8191u) | min(uint(shock * 1024), 4095u) << 16; }

kernel void fight(const device Figure* men [[buffer(0)]], const device uint* start [[buffer(1)]], const device Post* posts [[buffer(2)]], constant Drill* drills [[buffer(3)]],
                  device Sense* senses [[buffer(4)]], device atomic_uint* wounds [[buffer(5)]], device Shot* shots [[buffer(6)]], device atomic_uint* heads [[buffer(7)]],
                  const device Soldier* whole [[buffer(8)]], const device uint* numbers [[buffer(9)]],
                  constant float2* trails [[buffer(10)]], const device Post* before [[buffer(11)]], constant Rules& r [[buffer(12)]], texture2d<float> relief [[texture(0)]],
                  texture2d<float> built [[texture(1)]], uint i [[thread_position_in_grid]]) {
    if (i >= start[r.cells.x * r.cells.y]) return;
    const Figure a = men[i];
    const uint arm = armIn(a.tag);
    const int2 c = clamp(int2(a.at / CELL), int2(0), r.cells - 1);
    float body[6], heft[6];
    for (uint k = 0; k < 6; k++) { body[k] = BODY[arm] + BODY[k]; heft[k] = 2 * drills[k].weight / (drills[arm].weight + drills[k].weight); }
    float2 push = 0, thrown = 0, foe = 0;
    uint friends = 0, foes = 0, fleeing = 0, mark = ~0u;
    float best = 1e9, crush = 0, pressed = 0;
    const float2 speed = float2(a.speed);
    for (int y = max(c.y - 1, 0); y <= min(c.y + 1, r.cells.y - 1); y++) {
        const uint from = start[y * r.cells.x + max(c.x - 1, 0)], to = start[y * r.cells.x + min(c.x + 1, r.cells.x - 1) + 1];
        for (uint j = from; j < to; j++) {
            const Figure b = men[j];
            const float2 d = b.at - a.at;
            const float square = dot(d, d);
            if (square > 36 || j == i) continue;
            const float far = sqrt(square);
            const uint his = armIn(b.tag);
            const bool hostile = against(a.tag, b.tag);
            const float2 to = far > 0.01 ? d / far : float2(i < j ? 1 : -1, 0);
            const float over = body[his] + (hostile ? 0.25 : 0.0) - far;
            if (over > 0) { push -= to * over * heft[his]; pressed += over > 0.05; }
            if (hostile) {
                const bool runs = b.tag & RUNS;
                foes += !(b.tag & (RUNS | UNREAL));
                const float cost = far + (runs ? 2 : 0);
                if (cost < best) { best = cost; mark = j; foe = d; }
                if (over > -1.2) {
                    crush += b.tag & BRACED ? 5 : his == HORSE ? 3 : 1;
                    const float2 v = float2(b.speed);
                    const float ride = length(v);
                    // Ridden down: out of the horse's way, and on with it.
                    if (his == HORSE && arm != HORSE && ride > GALLOP && dot(v, to) < 0) thrown += (v * 0.3 - to * ride * 0.36) * (a.tag & BRACED ? 0.12 : 1.0) / drills[arm].weight;
                }
            } else {
                friends++;
                fleeing += (b.tag & RUNS) ? ((b.tag ^ a.tag) & 1023 ? 1 : 3) : 0;
                // Men who meet head on each give way to their right.
                const float closing = dot(speed - float2(b.speed), to);
                if (closing > 12 && far < 4.5) push += float2(-to.y, to.x) * 0.012 * closing;
            }
        }
    }
    Sense s;
    // In a press each gives way a little to all: more would throw him about.
    s.push = push * min(1.0, 4 / max(pressed, 1.0));
    s.foe = foe;
    s.near = mark == ~0u ? 99 : length(foe);
    s.thrown = half2(thrown * min(1.0, 60 / max(length(thrown), 1.0)));
    s.friends = friends; s.foes = foes; s.fleeing = fleeing / 3;
    s.did = 0;
    constant Drill& d = drills[arm];
    const Post p = posts[unitIn(a.tag)];
    if (!(a.tag & (RUNS | UNREAL)) && !(p.flags & BEATEN)) {
        const uint rank = whole[i].rank, who = unitIn(a.tag) << 10 | rank;
        const bool ready = (whole[i].wait & 255) == 0;
        if (mark != ~0u && s.near <= d.reach + BODY[armIn(men[mark].tag)]) {
            if (ready) {
                const float3 luck = rand3(uint3(who, r.n, r.seed));
                const uint his = armIn(men[mark].tag);
                const Post q = posts[unitIn(men[mark].tag)];
                const float2 to = foe / max(s.near, 0.01);
                const bool ring = q.shape == RING, runs = men[mark].tag & RUNS;
                float blow = d.blow / TELLS * VERSUS[arm][his] * (0.5 + luck.x);
                // From the side and from behind; with the weight of a charge, or against it; from above.
                // Once a unit is in the thick of it, no way is its front.
                const float behind = ring ? 0 : runs ? 1 : smoothstep(-0.35, 0.75, dot(q.face, to)) * (1 - 0.92 * smoothstep(0.12, 0.55, engagedOf(q.orders)));
                blow *= 1 + 1.2 * behind;
                if (arm == HORSE) blow *= 1 + (ring ? 0 : r.wrath) * max(dot(speed, to) - 24, 0.0);
                // Few of a square's men are on the side that is attacked, and they make up for it.
                if (p.shape == RING) blow *= his == HORSE ? 4.0 : 1.7;
                else if (his == HORSE && length_squared(float2(men[mark].speed)) > GALLOP * GALLOP) blow *= 0.4;
                // A man in close order fights to his front.
                if (p.shape != RING && p.shape != LOOSE && arm != HORSE) blow *= mix(mix(0.45, 1.0, smoothstep(0.15, 0.6, engagedOf(p.orders))), 1.0, smoothstep(-0.5, 0.3, dot(p.face, to)));
                blow *= clamp(1 + 0.2 * (relief.sample(ground, a.at / r.size, level(0)).r - relief.sample(ground, men[mark].at / r.size, level(0)).r + (r.works ? aboveOn(built, a.at, men[mark].at, r) : 0.0)), 0.6, 1.5);
                if (luck.z < TELLS * KEEN) atomic_fetch_add_explicit(&wounds[mark], wound(blow, 1.1 * behind * (arm == HORSE ? 2 : 1)), memory_order_relaxed);
                s.did = 1;
            }
        } else if (d.range > 0 && p.aim.x >= 0 && !(p.flags & HOLD_FIRE) && best > 5) {
            // A volley runs along the line, a rank at a time; guns and men in open order fire as each is ready.
            const uint load = uint(d.load) * (p.flags & CUT ? 2 : 1), files = max(uint(p.files), 1u);
            const uint phase = p.shape == LOOSE || arm == GUNS ? pcg3(uint3(p.first, rank, 5)).x : p.first * 37 + load * 4 - (rank % files) / 3 + (rank / files) * (load - load / 4);
            if ((r.n + phase) % load == 0 && rand3(uint3(who, r.n, r.seed)).y < 0.9) {
                const float2 g = gauss2(uint3(rank, unitIn(a.tag), r.n + 77)), h = gauss2(uint3(unitIn(a.tag), rank, r.n + 78));
                float2 to = p.aim + g * p.around * 0.6;
                const uint t = targetOf(p.orders);
                if (t > 0) {
                    // At the man of the other unit who stands opposite, or near him, in whichever of its rows.
                    const Post q = posts[t - 1];
                    const uint n = max(numbers[t - 1], 1u), wide = max(uint(q.files), 1u), row = uint(rand3(uint3(who, r.n, 7)).x * n) / wide;
                    const float across = saturate(1 - (rank % files + 0.5) / files + g.x * 0.12);
                    const uint k = q.shape == WEDGE || q.shape == RING ? uint(rand3(uint3(who, r.n, 7)).y * n) : min(row * wide + uint(across * wide), n - 1);
                    const Stand stand = standOf(station(k, n, q), q, trails + (t - 1) * TRAIL);
                    // They aim ahead of men on the move, though not quite far enough.
                    const float2 goes = (q.at - before[t - 1].at) / DT;
                    to = stand.from + stand.off;
                    to += goes * min(1.0, q.pace / max(length(goes), 0.01)) * 0.8 * distance(to, a.at) / d.flight;
                }
                const float far = distance(to, a.at);
                if (far < d.range * 1.15 * (r.works ? reachOn(built, a.at, r) : 1.0)) {
                    to += h * far * d.stray;
                    if (d.burst == 0) {
                        // A straight shot stops at the first hill in its way.
                        const float from = relief.sample(ground, a.at / r.size, level(0)).r + 2, there = relief.sample(ground, to / r.size, level(0)).r + 2;
                        for (int k = 1; k < 8; k++) {
                            const float2 at = mix(a.at, to, k / 8.0);
                            if (relief.sample(ground, at / r.size, level(0)).r > mix(from, there, k / 8.0)) { to = at; break; }
                        }
                    }
                    const uint k = atomic_fetch_add_explicit(&heads[0], 1, memory_order_relaxed) % r.shots;
                    const uint lands = r.n + max(uint(distance(to, a.at) / d.flight * 30 + 0.5), 1u);
                    shots[k] = { a.at, clamp(to, float2(1), r.size - 1), r.n, lands, sideIn(a.tag) | arm << 2 | who << 5, uint(d.burst) };
                    s.did = 2;
                }
            }
        }
    }
    s.did |= ushort(min(crush, 60.0)) << 2;
    senses[i] = s;
}

constant uint FALLEN = 1024;        // room for the bursts of a tick as they come in
// Every shot that comes down in this tick.
kernel void land(device Shot* shots [[buffer(0)]], const device Figure* men [[buffer(1)]], const device uint* start [[buffer(2)]], constant Drill* drills [[buffer(3)]],
                 device atomic_uint* wounds [[buffer(4)]], device Burst* fallen [[buffer(5)]], device atomic_uint* heads [[buffer(6)]], constant Rules& r [[buffer(7)]],
                 texture2d<float> land [[texture(0)]], texture2d<float> built [[texture(1)]], uint i [[thread_position_in_grid]]) {
    if (shots[i].lands != r.n) return;
    const Shot s = shots[i];
    const uint arm = (s.side >> 2) & 7;
    const float hurt = drills[arm].shot;
    if (s.burst > 0) {
        const uint k = atomic_fetch_add_explicit(&heads[1], 1, memory_order_relaxed), kind = s.burst >> 10;
        const uint seed = s.side >> 5 ^ s.born << 20;
        if (k < FALLEN) fallen[k] = { s.to, float(s.burst & 1023), hurt * (kind ? 2.5 : 1), r.n, s.side & 3, seed, kind };
        return;
    }
    const int2 c = clamp(int2(s.to / CELL), int2(0), r.cells - 1);
    const uint mine = (s.side & 3) << 13;
    float best = 1.1;
    uint hit = ~0u;
    for (int y = max(c.y - 1, 0); y <= min(c.y + 1, r.cells.y - 1); y++) {
        const uint from = start[y * r.cells.x + max(c.x - 1, 0)], to = start[y * r.cells.x + min(c.x + 1, r.cells.x - 1) + 1];
        for (uint j = from; j < to; j++) {
            const float far = distance(men[j].at, s.to);
            if (far < best && against(mine, men[j].tag) && !(men[j].tag & UNSEEN)) { best = far; hit = j; }
        }
    }
    if (hit != ~0u && rand3(uint3(s.side, s.born, r.seed)).x < STINGS) atomic_fetch_add_explicit(&wounds[hit], wound(hurt / STINGS * (1 - 0.6 * land.sample(ground, s.to / r.size, level(0)).g) * (r.works ? shotThrough(built, s.from, s.to, r) : 1.0), 0.1), memory_order_relaxed);
}
// The bursts of a tick, in the order of who fired them: they throw men and dig the ground in floats, whose sums depend on it.
kernel void fall(const device Burst* fallen [[buffer(0)]], device Burst* bursts [[buffer(1)]], const device uint* heads [[buffer(2)]], constant Rules& r [[buffer(3)]],
                 uint t [[thread_position_in_grid]]) {
    device Burst* b = bursts + (r.n % BURST_TICKS) * r.bursts;
    uint n = 0;
    for (uint i = 0; i < min(heads[1], FALLEN); i++) {
        const Burst a = fallen[i];
        if (n == r.bursts) { if (a.seed > b[n - 1].seed) continue; n--; }
        uint j = n++;
        while (j > 0 && b[j - 1].seed > a.seed) { b[j] = b[j - 1]; j--; }
        b[j] = a;
    }
}
// What command sets off itself.
kernel void launch(constant Shot* strikes [[buffer(0)]], device Shot* shots [[buffer(1)]], device atomic_uint* heads [[buffer(2)]], constant Rules& r [[buffer(3)]],
                   uint i [[thread_position_in_grid]]) {
    shots[atomic_fetch_add_explicit(&heads[0], 1, memory_order_relaxed) % r.shots] = strikes[i];
}
kernel void newTick(device uint* heads [[buffer(0)]], device Burst* bursts [[buffer(1)]], constant Rules& r [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    if (i == 0) heads[1] = 0;
    bursts[(r.n % BURST_TICKS) * r.bursts + i].size = 0;
}
