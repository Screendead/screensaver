// What a man sees about him, and what he does about it. Wounds are whole numbers, 1024 to a life, so that they add up the same in any order.

// How well an arm's blows tell on another's: pikes stop horse, horse rides down whoever has none.
constant float VERSUS[6][6] = {
    { 1.0, 1.3, 1.7, 1.5, 1.2, 1.0 },
    { 0.8, 1.0, 0.7, 1.0, 1.0, 1.0 },
    { 0.8, 1.7, 1.0, 2.0, 1.6, 1.4 },
    { 0.5, 0.5, 0.5, 0.5, 0.5, 0.5 },
    { 0.8, 1.0, 0.6, 1.4, 1.0, 1.0 },
    { 1.0, 1.5, 0.9, 3.0, 1.3, 1.0 },
};
// How much room a man takes up, either side.
constant float BODY[6] = { 0.95, 0.95, 1.45, 2.2, 0.95, 0.95 };

kernel void fight(const device Soldier* men [[buffer(0)]], const device uint* start [[buffer(1)]], const device Post* posts [[buffer(2)]], constant Drill* drills [[buffer(3)]],
                  device Sense* senses [[buffer(4)]], device atomic_uint* wounds [[buffer(5)]], device Shot* shots [[buffer(6)]], device atomic_uint* heads [[buffer(7)]],
                  constant Rules& r [[buffer(8)]], texture2d<float> relief [[texture(0)]], uint i [[thread_position_in_grid]]) {
    Sense s = { 0, 0, 99, 0, 0, 0, 0 };
    if (i >= start[r.cells.x * r.cells.y]) return;
    const Soldier a = men[i];
    const uint side = sideOf(a.mood), arm = armOf(a.mood);
    const int2 c = clamp(int2(a.at / CELL), int2(0), r.cells - 1);
    uint mark = 0;
    float best = 1e9;
    for (int y = max(c.y - 1, 0); y <= min(c.y + 1, r.cells.y - 1); y++) {
        const uint from = start[y * r.cells.x + max(c.x - 1, 0)], to = start[y * r.cells.x + min(c.x + 1, r.cells.x - 1) + 1];
        for (uint j = from; j < to; j++) {
            if (j == i) continue;
            const uint mood = men[j].mood;
            const float2 d = men[j].at - a.at;
            const float far = length(d);
            if (far > 6) continue;
            const float room = BODY[arm] + BODY[armOf(mood)];
            if (far < room) {
                const float mine = drills[arm].weight, his = drills[armOf(mood)].weight;
                s.push -= (far > 0.01 ? d / far : float2(i < j ? 1 : -1, 0)) * (room - far) * (2 * his / (mine + his));
            }
            if (sideOf(mood) == side) {
                s.friends++;
                if (mood & BROKEN) s.fleeing++;
            } else {
                if (!(mood & BROKEN)) s.foes++;
                const float cost = far + (mood & BROKEN ? 2 : 0);
                if (cost < best) { best = cost; mark = j; s.foe = d; s.near = far; }
            }
        }
    }
    constant Drill& d = drills[arm];
    const Post p = posts[a.unit];
    if (!(a.mood & BROKEN) && !(p.flags & (PHANTOM | BEATEN))) {
        const float3 luck = rand3(uint3(a.unit << 10 | a.rank, r.n, r.seed));
        if (best < 1e8 && s.near <= d.reach + BODY[armOf(men[mark].mood)] && a.wait == 0) {
            const Soldier foe = men[mark];
            const float2 to = s.foe / max(s.near, 0.01);
            const uint his = armOf(foe.mood);
            float blow = d.blow * VERSUS[arm][his] * (0.5 + luck.x);
            // From behind; with the weight of a charge; from above.
            blow *= 1 + smoothstep(0.1, 0.8, dot(posts[foe.unit].face, to));
            blow *= 1 + r.wrath * max(dot(a.speed, to) - 16, 0.0) * (his == FOOT && posts[foe.unit].shape == RING ? 0 : 1);
            blow *= clamp(1 + 0.12 * (relief.sample(ground, a.at / r.size, level(0)).r - relief.sample(ground, foe.at / r.size, level(0)).r), 0.7, 1.4);
            atomic_fetch_add_explicit(&wounds[mark], uint(blow * 1024), memory_order_relaxed);
            s.did = 1;
        } else if (d.range > 0 && p.aim.x >= 0 && !(p.flags & HOLD_FIRE) && best > 5) {
            // Volleys roll back through the ranks; troops in open order fire as each is ready.
            const uint load = uint(d.load), phase = p.shape == LOOSE || arm == GUNS ? pcg3(uint3(a.unit, a.rank, 5)).x : a.unit * 37 + a.rank / uint(p.files) * 6;
            if ((r.n + phase) % load == 0 && luck.y < 0.9) {
                const float2 g = gauss2(uint3(a.rank, a.unit, r.n + 77)), h = gauss2(uint3(a.unit, a.rank, r.n + 78));
                float2 to = p.aim + g * p.around * 0.5;
                const float far = distance(to, a.at);
                if (far < d.range * 1.15) {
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
                    shots[k] = { a.at, clamp(to, float2(1), r.size - 1), r.n, r.n + max(uint(distance(to, a.at) / d.flight * 30), 2u), side | arm << 2, uint(d.burst) };
                    s.did = 2;
                }
            }
        }
    }
    senses[i] = s;
}

// Every shot that comes down in this tick.
kernel void land(device Shot* shots [[buffer(0)]], const device Soldier* men [[buffer(1)]], const device uint* start [[buffer(2)]], constant Drill* drills [[buffer(3)]],
                 device atomic_uint* wounds [[buffer(4)]], device Burst* bursts [[buffer(5)]], device atomic_uint* heads [[buffer(6)]], constant Rules& r [[buffer(7)]],
                 texture2d<float> land [[texture(0)]], uint i [[thread_position_in_grid]]) {
    const Shot s = shots[i];
    if (s.lands != r.n || s.born >= r.n) return;
    const float hurt = drills[s.side >> 2].shot;
    if (s.burst > 0) {
        const uint k = atomic_fetch_add_explicit(&heads[1], 1, memory_order_relaxed);
        if (k < r.bursts) bursts[(r.n % BURST_TICKS) * r.bursts + k] = { s.to, float(s.burst & 1023), hurt, r.n, s.side & 3, i, s.burst >> 10 };
        return;
    }
    const int2 c = clamp(int2(s.to / CELL), int2(0), r.cells - 1);
    float best = 1.7;
    uint hit = ~0u;
    for (int y = max(c.y - 1, 0); y <= min(c.y + 1, r.cells.y - 1); y++) {
        const uint from = start[y * r.cells.x + max(c.x - 1, 0)], to = start[y * r.cells.x + min(c.x + 1, r.cells.x - 1) + 1];
        for (uint j = from; j < to; j++) {
            const float far = distance(men[j].at, s.to);
            if (far < best) { best = far; hit = j; }
        }
    }
    if (hit != ~0u) atomic_fetch_add_explicit(&wounds[hit], uint(1024 * hurt * (1 - 0.6 * land.sample(ground, s.to / r.size, level(0)).g)), memory_order_relaxed);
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
