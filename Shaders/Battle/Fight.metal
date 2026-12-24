// What a man sees about him, and what he does about it. Wounds are whole numbers, 1024 to a life, so that they add up the same in any
// order; from bit 16 on, what they do to his nerve beside.

// Of blows, and of bullets that find a man, only so many tell, and those the harder: a fight is lively, and yet a matter of luck.
constant float TELLS = 0.4, STINGS = 0.5;
// Who is ready before a foe comes within reach has lost some time, and gets it back here.
constant float KEEN = 1.13;
constant float GALLOP = 20;         // units a second from which horse ride men over

static inline uint wound(float hurt, float shock) { return min(uint(hurt * 1024 + 0.5), 8191u) | min(uint(shock * 1024), 4095u) << 16; }

// Whom a man shoots at, one of the unit he is told to, and from where: bowmen drop their arrows over the ranks opposite, whoever sees his man picks him, and an
// engine or a turret has to have come round to its mark. False if it has not, or there is nobody.
static inline bool sight(const device Figure* men, const device Post* posts, constant Drill* drills, const device uint* numbers, const device Rig* rigs, const device Crew* crews, constant uint* rigOf,
                         const device uint* roll, constant Drill& d, uint i, uint own, uint who, float2 g, uint t, thread float2& from, thread float2& to, thread uint& meant, constant Rules& r) {
    const Figure a = men[i];
    const Post p = posts[unitIn(a.tag)];
    float2 goes = 0;
    if (t > 0) {
        const Post q = posts[t - 1];
        const uint luck = pcg3(uint3(who, d.missile == ARROW || d.missile == STONE ? r.n : r.n / 24, 7)).x;
        if (rigOf[t - 1] != NONE) {
            for (uint k = 0; k < min(q.men, 64u) && meant == 0; k++) {
                const uint one = rigOf[t - 1] + (luck + k) % q.men;
                if (crews[one].man == NONE) continue;
                meant = one + 1;
                to = rigs[one].at;
                goes = rigs[one].head * crews[one].speed;
            }
            if (meant == 0) return false;
        } else {
            const uint n = max(numbers[t - 1], 1u), files = max(uint(p.files), 1u), rank = who & 1023;
            uint k = luck % n;
            if (d.missile <= STONE && q.shape != WEDGE && q.shape != RING) {
                const uint wide = max(uint(q.files), 1u), row = (luck >> 8) % n / wide;
                k = min(row * wide + uint(saturate(1 - (rank % files + 0.5) / files + g.x * 0.1) * wide), n - 1);
            }
            const uint one = roll[q.first + k];
            if (one == NONE) return false;
            to = men[one].at;
            goes = float2(men[one].speed);
        }
    }
    if (own != NONE) {
        const Rig q = rigs[own];
        from = q.at + q.aim * d.long_ * (d.missile == BOULDER ? 0.2 : 0.95);
        if (dot(q.aim, normalize(to - q.at + 1e-3)) < (d.missile == ROCKET || d.missile == STEERED ? 0.6 : 0.95)) return false;
    }
    if (d.missile == BOULDER || d.missile == SHELL || d.missile == ROCKET) { if (distance(to, from) < 60) return false; }
    to += goes * 0.9 * distance(to, from) / d.flight;
    return true;
}
// Where a flat shot ends: at its mark, at a hill, or at the first body in its way, which shelters whoever is behind it.
static inline float2 stopped(texture2d<float> relief, const device Rig* rigs, const device Crew* crews, constant Drill* drills, const device uint* near, texture2d<float> built, uint own, float2 from, float2 to, constant Rules& r) {
    const float up = relief.sample(ground, from / r.size, level(0)).r + 2, there = relief.sample(ground, to / r.size, level(0)).r + 2, far = distance(from, to);
    const int steps = clamp(int(far / 3), 1, 400);
    for (int k = 1; k <= steps; k++) {
        const float t = float(k) / steps;
        const float2 at = mix(from, to, t);
        if (k % 4 == 0 && k < steps && relief.sample(ground, at / r.size, level(0)).r > mix(up, there, t)) return at;
        // In a city a bullet goes no further than the first wall, but for the one it is fired from and the one it is meant to come through.
        if (r.works > 1 && t * far > 14 && (1 - t) * far > 14 && builtAt(built, at, r).r > 0.6) return at;
        const uint2 by = nearby(near, at, r);
        for (uint j = 0; j < 2; j++) {
            if (by[j] == NONE || by[j] == own) continue;
            constant Drill& d = drills[crews[by[j]].kind];
            if (besides(rigs[by[j]].at, rigs[by[j]].head, float2(d.long_, d.wide), at).far < 0) return at;
        }
    }
    return to;
}

// In two makes: RICH for ages with bodies, bowmen and rifles, and without all that for the age of powder, whose every bit is as it was.
template <bool RICH>
kernel void fightOf(const device Figure* men [[buffer(0)]], const device uint* start [[buffer(1)]], const device Post* posts [[buffer(2)]], constant Drill* drills [[buffer(3)]],
                  device Sense* senses [[buffer(4)]], device atomic_uint* wounds [[buffer(5)]], device Shot* shots [[buffer(6)]], device atomic_uint* heads [[buffer(7)]],
                  const device Soldier* whole [[buffer(8)]], const device uint* numbers [[buffer(9)]],
                  constant float2* trails [[buffer(10)]], const device Post* before [[buffer(11)]], constant float* versus [[buffer(12)]],
                  const device Rig* rigs [[buffer(13)]], const device Crew* crews [[buffer(14)]], const device uint* near [[buffer(15)]], constant uint* rigOf [[buffer(16)]], const device uint* roll [[buffer(17)]],
                  constant Rules& r [[buffer(18)]], texture2d<float> relief [[texture(0)]], texture2d<float> built [[texture(1)]], uint i [[thread_position_in_grid]]) {
    if (i >= start[r.cells.x * r.cells.y]) return;
    const Figure a = men[i];
    const uint kind = kindIn(a.tag), arm = drills[kind].arm;
    const int2 c = clamp(int2(a.at / CELL), int2(0), r.cells - 1);
    float body[16], heft[16];
    for (uint k = 0; k < r.kinds; k++) { body[k] = drills[kind].wide + drills[k].wide; heft[k] = 2 * drills[k].weight / (drills[kind].weight + drills[k].weight); }
    float2 push = 0, thrown = 0, foe = 0;
    uint friends = 0, foes = 0, fleeing = 0, mark = ~0u;
    float best = 1e9, crush = 0, pressed = 0;
    const float2 speed = float2(a.speed);
    const bool rides = RICH && drills[kind].long_ > 0;
    const uint own = rides ? rigOf[unitIn(a.tag)] + selfOf(whole[i].mood) : NONE;
    if (rides) {
        // A body looks about it from its sides, not from its middle, and minds its own men in front of it.
        const Rig q = rigs[own];
        const float2 half_ = float2(drills[kind].long_, drills[kind].wide);
        const float v = crews[own].speed;
        const int wide = int(ceil((half_.x + 6) / CELL));
        for (int y = max(c.y - wide, 0); y <= min(c.y + wide, r.cells.y - 1); y++) {
            const uint from = start[y * r.cells.x + max(c.x - wide, 0)], to = start[y * r.cells.x + min(c.x + wide, r.cells.x - 1) + 1];
            for (uint j = from; j < to; j++) {
                const Figure b = men[j];
                const float2 d = b.at - a.at;
                if (j == i || drills[kindIn(b.tag)].long_ > 0 || dot(d, d) > (half_.x + 6) * (half_.x + 6)) continue;
                const Beside e = besides(q.at, q.head, half_, b.at);
                if (e.far > 6) continue;
                if (against(a.tag, b.tag)) {
                    const bool runs = b.tag & RUNS;
                    foes += !(b.tag & (RUNS | UNREAL));
                    const float cost = max(e.far, 0.0) + 1 + (runs ? 2 : 0);
                    if (cost < best) { best = cost; mark = j; foe = d / max(length(d), 0.1) * (max(e.far, 0.0) + 1); }
                    if (e.far < 0.6) crush += b.tag & BRACED ? 5 : 1;
                } else {
                    friends++;
                    fleeing += (b.tag & RUNS) ? 1 : 0;
                    if (!(b.tag & RUNS) && dot(d, q.head) * (v < 0 ? -1 : 1) > half_.x * 0.8 && abs(dot(d, float2(-q.head.y, q.head.x))) < half_.y + 1.5) pressed += 1;
                }
            }
        }
        // Bodies do not drive through each other: they part, and steer round who is in the way.
        for (uint k = 0; k < r.rigs; k++) {
            const Rig b = rigs[k];
            if (k == own || b.scale <= 0) continue;
            constant Drill& hers = drills[crews[k].kind];
            const float2 d = b.at - q.at, his = float2(hers.long_, hers.wide);
            const float far = length(d), reach = half_.x + his.x;
            if (far > reach + 34) continue;
            const bool lives = crews[k].man != NONE, hostile = lives && b.side != q.side;
            if (far < reach) push += parted(q.at, q.head, half_ + 0.6, b.at, b.head, his + 0.6) * (lives ? 2 * hers.weight / (drills[kind].weight + hers.weight) * 0.5 : 1.0);
            if (hostile) {
                const float gap = max(besides(b.at, b.head, his, q.at).far - half_.y, 0.0) + 1;
                if (gap < 12) foes += 4;
                if (gap < best) { best = gap; mark = crews[k].man; foe = d / max(far, 0.1) * gap; }
                if (gap < 1.6) crush += 6;
            } else if (lives) friends += far < reach + 8 ? 2 : 0;
            const float ahead = dot(d, q.head) * (v < 0 ? -1 : 1), side = dot(d, float2(-q.head.y, q.head.x)), broad = half_.y + mix(his.x, his.y, abs(dot(q.head, b.head))) + 1.5;
            // `thrown` tells a driver which way to steer.
            if (abs(v) > 3 && ahead > 0 && ahead < reach + 26 && abs(side) < broad && !(hostile && arm == HORSE && d.x > 1e6)) thrown += float2(-q.head.y, q.head.x) * (side > 0 || (side == 0 && k > own) ? -1 : 1) * (1 - abs(side) / broad) * (lives ? 0.6 : 1.0);
        }
    } else for (int y = max(c.y - 1, 0); y <= min(c.y + 1, r.cells.y - 1); y++) {
        const uint from = start[y * r.cells.x + max(c.x - 1, 0)], to = start[y * r.cells.x + min(c.x + 1, r.cells.x - 1) + 1];
        for (uint j = from; j < to; j++) {
            const Figure b = men[j];
            const float2 d = b.at - a.at;
            const float square = dot(d, d);
            if (square > 36 || j == i) continue;
            const float far = sqrt(square);
            const uint its = kindIn(b.tag), his = drills[its].arm;
            if (RICH && drills[its].long_ > 0) continue;
            const bool hostile = against(a.tag, b.tag);
            const float2 to = far > 0.01 ? d / far : float2(i < j ? 1 : -1, 0);
            const float over = body[its] + (hostile ? 0.25 : 0.0) - far;
            if (over > 0) { push -= to * over * heft[its]; pressed += over > 0.05; }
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
                    if (his == HORSE && arm != HORSE && ride > GALLOP && dot(v, to) < 0) thrown += (v * 0.3 - to * ride * 0.36) * (a.tag & BRACED ? 0.12 : 1.0) / drills[kind].weight;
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
    float2 out = 0;
    float trodden = 0;
    if (RICH && r.rigs > 0 && !rides) {
        const uint2 by = nearby(near, a.at, r);
        for (uint k = 0; k < 2; k++) {
            if (by[k] == NONE) continue;
            const Rig q = rigs[by[k]];
            const Crew crew = crews[by[k]];
            constant Drill& hers = drills[crew.kind];
            Beside e = besides(q.at, q.head, float2(hers.long_, hers.wide), a.at);
            const bool lives = crew.man != NONE, hostile = lives && sideIn(a.tag) != q.side && !(a.tag & COVERT);
            const float2 v = q.head * crew.speed, right = float2(-q.head.y, q.head.x), d = a.at - q.at;
            const float ride = abs(crew.speed), side = dot(d, right);
            // Under one that moves the way out is to the side.
            if (e.far < 0 && ride > 6) e.out = right * (side < 0 ? -1 : 1);
            const float over = drills[kind].wide - e.far;
            if (over > 0) out += e.out * min(over, 1.2);
            // Nobody waits for one that comes at him to arrive.
            if (ride > 8 && dot(d, v) > 0 && abs(side) < hers.wide + 2.5 && e.far < WARY) push += right * (side < 0 ? -1 : 1) * (hostile ? 0.9 : 1.4);
            if (!hostile) continue;
            if (e.far < 0.9 && ride > GALLOP && dot(v, e.out) > -0.2 * ride) thrown += (v * 0.3 + e.out * ride * 0.36) * (a.tag & BRACED ? 0.3 : 1.0) / drills[kind].weight;
            if (e.far < 0.2 && ride > 7) trodden += min(0.02 * hers.weight, 0.3);
            foes += 2;
            const float gap = max(e.far, 0.0) + 1;
            if (gap < best) { best = gap; mark = crew.man; foe = -e.out * gap; }
            if (e.far < 1.2) crush += 5;
        }
        if (trodden > 0) atomic_fetch_add_explicit(&wounds[i], wound(trodden, trodden * 0.5), memory_order_relaxed);
    }
    Sense s;
    // In a press each gives way a little to all: more would throw him about.
    s.push = push * min(1.0, 4 / max(pressed, 1.0));
    if (RICH) s.push = rides ? push : s.push + out / r.shove;
    s.foe = foe;
    s.near = mark == ~0u ? 99 : length(foe);
    s.thrown = half2(thrown * min(1.0, 60 / max(length(thrown), 1.0)));
    s.friends = friends; s.foes = foes; s.fleeing = rides ? ushort(min(pressed, 9.0)) : fleeing / 3;
    s.did = 0;
    constant Drill& d = drills[kind];
    const Post p = posts[unitIn(a.tag)];
    if (!(a.tag & (RUNS | UNREAL)) && !(p.flags & BEATEN)) {
        const uint rank = whole[i].rank, who = unitIn(a.tag) << 10 | rank;
        const bool ready = (whole[i].wait & 255) == 0;
        if (mark != ~0u && s.near <= d.reach + (RICH && (rides || drills[kindIn(men[mark].tag)].long_ > 0) ? 1.0f : drills[kindIn(men[mark].tag)].wide)) {
            if (ready) {
                const float3 luck = rand3(uint3(who, r.n, r.seed));
                const uint its = kindIn(men[mark].tag), his = drills[its].arm;
                const Post q = posts[unitIn(men[mark].tag)];
                const float2 to = foe / max(s.near, 0.01);
                const bool ring = q.shape == RING, runs = men[mark].tag & RUNS;
                float blow = d.blow / TELLS * versus[kind * 16 + its] * (0.5 + luck.x);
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
            // Bowmen loose all together, or as near as they can; and some arms fire so many rounds at a time.
            const uint phase = p.shape == LOOSE || arm == GUNS ? pcg3(uint3(p.first, rank, 5)).x : RICH && d.missile == ARROW ? p.first * 37 + pcg3(uint3(who, 5, 5)).x % 5 : p.first * 37 + load * 4 - (rank % files) / 3 + (rank / files) * (load - load / 4);
            if ((r.n + phase) % load < (RICH ? uint(d.rounds) : 1u) && rand3(uint3(who, r.n, r.seed)).y < 0.9) {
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
                float2 from_ = a.at;
                bool ready_ = true;
                uint meant = 0;
                if (RICH && d.missile != BALL) ready_ = sight(men, posts, drills, numbers, rigs, crews, rigOf, roll, d, i, own, who, g, t, from_, to, meant, r);
                const float far = distance(to, a.at);
                if (ready_ && far < d.range * 1.15 * (r.works ? reachOn(built, a.at, r) : 1.0)) {
                    to += h * far * d.stray;
                    if (RICH && (d.missile == BOLT || (d.missile >= BULLET && d.missile != SHELL && d.missile != ROCKET))) to = stopped(relief, rigs, crews, drills, near, built, own, from_, to, r);
                    else if ((!RICH || d.missile == BALL) && d.burst == 0) {
                        // A straight shot stops at the first hill in its way.
                        const float from = relief.sample(ground, a.at / r.size, level(0)).r + 2, there = relief.sample(ground, to / r.size, level(0)).r + 2;
                        for (int k = 1; k < 8; k++) {
                            const float2 at = mix(a.at, to, k / 8.0);
                            if (relief.sample(ground, at / r.size, level(0)).r > mix(from, there, k / 8.0)) { to = at; break; }
                        }
                    }
                    const uint k = atomic_fetch_add_explicit(&heads[0], 1, memory_order_relaxed) % r.shots;
                    const uint lands = r.n + max(uint(distance(to, a.at) / d.flight * 30 + 0.5), 1u);
                    shots[k] = { from_, clamp(to, float2(1), r.size - 1), r.n, lands, sideIn(a.tag) | (kind & 7) << 2 | (kind & 8) << 22 | who << 5 | (RICH ? d.missile << 26 : 0),
                                 uint(d.burst) | (RICH ? (d.missile == BOULDER ? DUST << 10 | 2 << 13 : d.missile == ROCKET ? 3 << 10 : 0) | meant << 16 : 0) };
                    s.did = 2;
                }
            }
        }
    }
    s.did |= ushort(min(crush, 60.0)) << 2;
    senses[i] = s;
}
template [[host_name("fight")]] kernel decltype(fightOf<false>) fightOf<false>;
template [[host_name("fightRich")]] kernel decltype(fightOf<true>) fightOf<true>;

constant uint FALLEN = 1024;        // room for the bursts of a tick as they come in
// Every shot that comes down in this tick.
template <bool RICH>
kernel void landOf(device Shot* shots [[buffer(0)]], const device Figure* men [[buffer(1)]], const device uint* start [[buffer(2)]], constant Drill* drills [[buffer(3)]],
                 device atomic_uint* wounds [[buffer(4)]], device Burst* fallen [[buffer(5)]], device atomic_uint* heads [[buffer(6)]],
                 const device Rig* rigs [[buffer(7)]], const device Crew* crews [[buffer(8)]], const device uint* near [[buffer(9)]], constant Rules& r [[buffer(10)]],
                 texture2d<float> land [[texture(0)]], texture2d<float> built [[texture(1)]], uint i [[thread_position_in_grid]]) {
    const uint flies_ = RICH ? shots[i].side >> 26 : BALL;
    if ((flies_ == STEERED || flies_ == COPTER) && shots[i].lands > r.n && shots[i].burst >> 16) {
        // It follows its mark for as long as there is one.
        const uint k = (shots[i].burst >> 16) - 1;
        if (crews[k].man == NONE) return;
        const float2 off = rigs[k].at + rigs[k].head * crews[k].speed * DT * float(shots[i].lands - r.n) * 0.9 - shots[i].to;
        shots[i].to += off * min(1.0, 14 / max(length(off), 0.01));
        return;
    }
    if (shots[i].lands != r.n) return;
    const Shot s = shots[i];
    constant Drill& by = drills[kindBy(s.side)];
    const float hurt = flies_ == STRIKES ? 1.12f : by.shot;
    if ((s.burst & 1023) > 0) {
        const uint k = atomic_fetch_add_explicit(&heads[1], 1, memory_order_relaxed), kind = blastOf(s.burst) | (flies_ != BALL && flies_ != STRIKES ? (kindBy(s.side) + 1) << 8 : 0);
        const uint seed = s.side >> 5 ^ s.born << 20;
        if (k < FALLEN) fallen[k] = { s.to, float(s.burst & 1023), hurt * (kind & 255 ? (kind & 255) == DUST ? 1.0 : 2.5 : 1), r.n, s.side & 3, seed, kind };
        const uint bounds = RICH ? (s.burst >> 13) & 7 : 0;
        if (bounds > 0) {
            // A great stone goes on, twice, each time less far and with less in it.
            const float2 way = s.to - s.from;
            const float far = length(way), on = min(0.22 * far, 60.0) * (bounds == 2 ? 1.0 : 1.0) * (0.7 + 0.6 * rand3(uint3(seed, r.n, 8)).x);
            const float2 to = s.to + way / max(far, 0.1) * on;
            if (all(to > 2) && all(to < r.size - 2)) shots[i] = { s.to, to, r.n, r.n + max(uint(on / by.flight * 30 * 1.6 + 0.5), 1u), s.side, max(uint((s.burst & 1023) * 0.75), 1u) | DUST << 10 | (bounds - 1) << 13 };
        }
        return;
    }
    if (RICH && r.rigs > 0) {
        const uint2 at = nearby(near, s.to, r);
        for (uint k = 0; k < 2; k++) {
            if (at[k] == NONE) continue;
            const Rig q = rigs[at[k]];
            constant Drill& on = drills[crews[at[k]].kind];
            if (besides(q.at, q.head, float2(on.long_, on.wide), s.to).far > 0.9) continue;
            // A wreck stops it as well.
            if (crews[at[k]].man != NONE && q.side != (s.side & 3)) {
                const float tells = through(by.pierce, on, dot(normalize(s.to - s.from + 1e-3), q.head));
                if (tells > 0) atomic_fetch_add_explicit(&wounds[crews[at[k]].man], wound(hurt * tells, 0.02 * tells), memory_order_relaxed);
            }
            return;
        }
    }
    const int2 c = clamp(int2(s.to / CELL), int2(0), r.cells - 1);
    const uint mine = (s.side & 3) << 13;
    if (flies_ == BOLT) {
        // It goes on through a file.
        const float2 way = normalize(s.to - s.from + 1e-3);
        for (int y = max(c.y - 3, 0); y <= min(c.y + 3, r.cells.y - 1); y++) for (uint j = start[y * r.cells.x + max(c.x - 3, 0)]; j < start[y * r.cells.x + min(c.x + 3, r.cells.x - 1) + 1]; j++) {
            const float2 o = men[j].at - s.to;
            const float along = dot(o, way);
            if (along > -2 && along < 10 && abs(o.x * way.y - o.y * way.x) < 1.0 && against(mine, men[j].tag) && drills[kindIn(men[j].tag)].long_ <= 0)
                atomic_fetch_add_explicit(&wounds[j], wound(hurt * through(by.pierce, drills[kindIn(men[j].tag)], 0), 0.15), memory_order_relaxed);
        }
        return;
    }
    float best = 1.1;
    uint hit = ~0u;
    for (int y = max(c.y - 1, 0); y <= min(c.y + 1, r.cells.y - 1); y++) {
        const uint from = start[y * r.cells.x + max(c.x - 1, 0)], to = start[y * r.cells.x + min(c.x + 1, r.cells.x - 1) + 1];
        for (uint j = from; j < to; j++) {
            const float far = distance(men[j].at, s.to);
            if (far < best && against(mine, men[j].tag) && !(men[j].tag & UNSEEN)) { best = far; hit = j; }
        }
    }
    if (hit != ~0u && flies_ != BALL) {
        constant Drill& on = drills[kindIn(men[hit].tag)];
        // Whoever lies or kneels behind what there is is hard to hit, and what goes by his ears tells on him.
        const float tells = STINGS * (length_squared(float2(men[hit].speed)) < 25 ? on.low : 1.0);
        const bool stings = on.long_ <= 0 && rand3(uint3(s.side, s.born, r.seed)).x < tells;
        atomic_fetch_add_explicit(&wounds[hit], wound(stings ? hurt / STINGS * (1 - 0.6 * land.sample(ground, s.to / r.size, level(0)).g) * through(by.pierce, on, 0) * (r.works ? shotThrough(built, s.from, s.to, r) : 1.0) : 0, stings ? 0.1 : on.low < 1 ? 0.045 : 0.004), memory_order_relaxed);
    } else if (hit != ~0u && rand3(uint3(s.side, s.born, r.seed)).x < STINGS) atomic_fetch_add_explicit(&wounds[hit], wound(hurt / STINGS * (1 - 0.6 * land.sample(ground, s.to / r.size, level(0)).g) * (r.works ? shotThrough(built, s.from, s.to, r) : 1.0), 0.1), memory_order_relaxed);
}
template [[host_name("land")]] kernel decltype(landOf<false>) landOf<false>;
template [[host_name("landRich")]] kernel decltype(landOf<true>) landOf<true>;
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
