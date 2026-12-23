// Where a man goes: to his place in the ranks, at a foe within sight if he is told to charge, or, once his nerve has gone, home.

// His place from his unit's post: files to its right, ranks back from its front.
static inline float2 station(uint rank, constant Post& p, uint seed) {
    const float files = max(p.files, 1.0);
    if (p.shape == WEDGE) {
        const float row = floor(sqrt(float(rank)));
        return float2(float(rank) - row * row - row, row) * p.gap;
    }
    if (p.shape == RING) {
        const float r = sqrt((rank + 0.5) / M_PI_F) * p.gap, a = rank * 2.39996323;
        return float2(cos(a) * r, sin(a) * r + files / sqrt(M_PI_F) * p.gap);
    }
    const float row = floor(rank / files);
    float2 at = float2(rank - row * files - (files - 1) * 0.5 + (fmod(row, 2) * 0.5 - 0.25), row) * p.gap;
    if (p.shape == LOOSE) at += gauss2(uint3(rank, seed, 9)) * p.gap * 0.3;
    return at;
}
static inline float going(texture2d<float> land, float2 at, constant Rules& r) {
    return any(at < 2) || any(at > r.size - 2) ? 0 : land.read(uint2(at / r.size * float2(land.get_width(), land.get_height()))).r;
}

kernel void move(const device Soldier* sorted [[buffer(0)]], device Soldier* men [[buffer(1)]], const device uint* start [[buffer(2)]], constant Post* posts [[buffer(3)]],
                 constant Drill* drills [[buffer(4)]], const device Sense* senses [[buffer(5)]], const device uint* wounds [[buffer(6)]], const device Burst* bursts [[buffer(7)]],
                 constant float2* trails [[buffer(8)]], constant float2* homes [[buffer(9)]], device atomic_int* musters [[buffer(10)]], device atomic_uint* rolls [[buffer(11)]],
                 device Grave* graves [[buffer(12)]], device atomic_uint* heads [[buffer(13)]], constant Rules& r [[buffer(14)]],
                 texture2d<float> land [[texture(0)]], uint i [[thread_position_in_grid]]) {
    if (i >= start[r.cells.x * r.cells.y]) { men[i].mood = 0; return; }
    Soldier a = sorted[i];
    const Sense s = senses[i];
    constant Post& p = posts[a.unit];
    const uint arm = armOf(a.mood), side = sideOf(a.mood);
    constant Drill& d = drills[arm];
    float hurt = wounds[i] / 1024.0 / d.health, shock = 0;
    float2 thrown = 0;
    for (uint k = 0; k < r.bursts; k++) {
        const device Burst& b = bursts[(r.n % BURST_TICKS) * r.bursts + k];
        if (b.size <= 0) break;
        const float2 o = a.at - b.at;
        const float far = length(o) / b.size;
        if (far > 3) continue;
        const float near = max(1 - far * far, 0.0);
        hurt += b.hurt * near / d.health;
        thrown += (far > 0.01 ? o / (far * b.size) : float2(1, 0)) * r.blast * max(1.3 - far, 0.0) / d.weight;
        shock += 0.3 * (1 - far / 3);
    }
    if (p.flags & PHANTOM && hurt > 0) hurt = 9;
    a.health -= hurt;
    if (a.health <= 0) {
        if (!(p.flags & PHANTOM)) graves[atomic_fetch_add_explicit(&heads[2], 1, memory_order_relaxed)] = { a.at, r.n, side };
        a.mood = 0;
        men[i] = a;
        return;
    }

    // Nerve: it goes with wounds, with bursts close by, when foes outnumber friends, and when friends run; it comes back in quiet.
    const float odds = float(s.foes) / (s.friends + 1.0);
    a.nerve += DT * (s.foes == 0 ? r.calm : 0.0) - hurt * 0.5 - shock - DT * r.fear * max(odds - 0.8, 0.0) - DT * r.dread * float(s.fleeing) / (s.friends + 1.0);
    a.nerve = min(a.nerve, 1.0);
    bool broken = a.mood & BROKEN;
    if (!broken && a.nerve < 0) { broken = true; a.nerve = -0.5; }
    if (broken && a.nerve > 0.55 && !(p.flags & BEATEN)) broken = false;
    if (p.flags & BEATEN) broken = true;
    if (p.flags & VICTOR) { broken = false; a.nerve = 1; }

    const float ease = going(land, a.at, r);
    float2 want;
    float pace = p.pace, grip = arm == HORSE ? 0.10 : 0.22;
    if (broken) {
        const float2 home = homes[side] - a.at;
        want = home / max(length(home), 1.0);
        if (s.near < 6) want = normalize(want - 1.5 * s.foe / max(s.near, 0.1) + 1e-3);
        want += 0.5 * gauss2(uint3(a.unit << 10 | a.rank, r.n / 12, 3));
        want *= pace = d.pace * 1.35;
    } else {
        // His place, by way of the trail his unit left if he has fallen a long way behind it.
        const float2 right = float2(-p.face.y, p.face.x);
        const float2 o = station(a.rank, p, a.unit);
        float2 to = p.at + right * o.x - p.face * o.y;
        if (p.shape == COLUMN || distance(to, a.at) > 40) {
            constant float2* t = trails + a.unit * TRAIL;
            float back = o.y / STRIDE;
            if (p.shape != COLUMN) {
                float near = 1e9;
                for (uint k = 0; k < TRAIL; k++) { const float far = distance(t[k], a.at); if (far < near) { near = far; back = max(float(k) - 3, 0.0); } }
            }
            const uint k = min(uint(back), TRAIL - 2);
            const float2 along = t[k] - t[k + 1], ahead = along / max(length(along), 0.01);
            to = mix(t[k], t[k + 1], saturate(back - k)) + float2(-ahead.y, ahead.x) * o.x - ahead * max(back - (TRAIL - 1), 0.0) * STRIDE;
        }
        if (s.near < 6 && (p.flags & CHARGE || s.near < 3.2)) to = a.at + s.foe * max(1 - (d.reach * 0.7) / max(s.near, 0.1), 0.0);
        want = to - a.at;
        const float far = length(want);
        want *= min(pace, far * 3) / max(far, 0.01);
        // Men are not machines.
        want += 0.9 * gauss2(uint3(a.unit << 10 | a.rank, r.n / 9, 4));
        if (p.flags & VICTOR) want = 6 * gauss2(uint3(a.unit << 10 | a.rank, r.n / 6, 6));
    }
    a.speed = mix(a.speed, want * max(ease, 0.3), grip) + thrown;
    float2 step = a.speed * DT + s.push * r.shove;
    step *= min(1.0, 2.4 / max(length(step), 0.01));
    // Round what cannot be crossed.
    if (ease > 0) {
        if (going(land, a.at + step, r) <= 0) {
            if (going(land, a.at + float2(step.x, 0), r) > 0) step.y = 0;
            else if (going(land, a.at + float2(0, step.y), r) > 0) step.x = 0;
            else { step = float2(-step.y, step.x) * 0.5; if (going(land, a.at + step, r) <= 0) step = 0; }
            a.speed *= 0.6;
        }
    }
    const float2 was = a.at;
    a.at = clamp(a.at + step, float2(2.01), r.size - 2.01);
    a.step = a.at - was;
    a.wait = s.did == 1 ? uint(d.beat) : a.wait > 0 ? a.wait - 1 : 0;
    const uint flash = s.did ? (s.did == 1 ? 4 : 6) : max(flashOf(a.mood), 1u) - 1, sore = hurt > 0.02 ? 6 : max(hurtOf(a.mood), 1u) - 1;
    a.mood = LIVING | (broken ? BROKEN : 0) | side << 2 | arm << 5 | flash << 8 | sore << 16;
    men[i] = a;

    device atomic_int* m = musters + a.unit * 8;
    atomic_fetch_or_explicit(&rolls[(a.unit * 2 + (broken ? 1 : 0)) * ROLL + a.rank / 32], 1u << (a.rank % 32), memory_order_relaxed);
    if (broken) { atomic_fetch_add_explicit(&m[1], 1, memory_order_relaxed); return; }
    const int2 from = int2((a.at - p.at) * 8);
    atomic_fetch_add_explicit(&m[0], 1, memory_order_relaxed);
    atomic_fetch_add_explicit(&m[2], from.x, memory_order_relaxed);
    atomic_fetch_add_explicit(&m[3], from.y, memory_order_relaxed);
    atomic_fetch_add_explicit(&m[4], int(length(float2(from))), memory_order_relaxed);
    atomic_fetch_add_explicit(&m[5], int(saturate(a.nerve) * 256), memory_order_relaxed);
    if (s.near < 5) atomic_fetch_add_explicit(&m[6], 1, memory_order_relaxed);
}

// The armies as they are drawn up.
kernel void enlist(device Soldier* men [[buffer(0)]], const device uint* unitOf [[buffer(1)]], constant Post* posts [[buffer(2)]], constant Drill* drills [[buffer(3)]],
                   constant Rules& r [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    const uint u = unitOf[i];
    constant Post& p = posts[u];
    const uint rank = i - p.first;
    const float2 o = station(rank, p, u);
    Soldier a = {};
    a.at = clamp(p.at + float2(-p.face.y, p.face.x) * o.x - p.face * o.y, float2(3), r.size - 3);
    a.health = 1;
    a.nerve = 0.75 + 0.25 * rand3(uint3(i, r.seed, 1)).x;
    a.unit = u;
    a.rank = rank;
    a.wait = i % 20;
    a.mood = LIVING | p.side << 2 | p.arm << 5;
    men[i] = a;
}
