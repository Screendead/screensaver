// The grains. Each is carried on by a step and drawn, all in one visit. By turns, half of them at each step, they feel the air, hand it their push
// and look up how lit they are.
// A grain flies with its ball until it is shed or struck, and drifts from then on; a jet's goes the furthest. Then it is gone.
struct Grain { packed_float3 at; uint state; };             // state: one of these, and from bit 8 on how lit it is, in 255ths
enum : uint { WHOLE = 0, SHED = 1, STRUCK = 2, JET = 3, GONE = 0x80000000u };
// way: xyz its velocity, w the seconds since it was struck or shed, which run faster where the dust is thin.

static inline float2 onScreen(constant Moment& m, float3 e, float z) { return m.out * 0.5 + float2(dot(e, m.right.xyz), -dot(e, m.up.xyz)) * m.focal / z; }

// Whether a place is in none of the pictures that are taken, of whatever shape.
static inline bool unseen(constant Moment& m, float3 x) {
    const float3 e = x - m.eye.xyz;
    const float z = dot(e, m.forward.xyz), far = m.out.y / 2 + 40;
    return z < 0.5 || z > 18 || abs(dot(e, m.up.xyz)) * m.focal > far * z || abs(dot(e, m.right.xyz)) * m.focal > (far * max(m.widest, 1.0) + 40) * z;
}

// What a pixel holds: the nearest grain's nearness (16 bits), its ball (7), which of the ball's two inks (1) and how bright (8).
static inline bool hidden(device const atomic_uint* frame, constant Moment& m, int2 p, uint w) {
    return all(p >= 0) && all(p < int2(m.out)) && atomic_load_explicit(&frame[uint(p.y) * uint(m.out.x) + uint(p.x)], memory_order_relaxed) > w;
}

// What there is to draw of a grain: its pixels, side by side from its place on along its tail. None if it is not seen.
struct Speck { float2 at, tail; int size, pixels; uint ink; };
static inline Speck speck(device const atomic_uint* frame, constant Moment& m, constant Ball& b, float3 x, float3 v, uint h, float lit, float clock) {
    const Speck none = { 0, 0, 1, 0, 0 };
    const float3 e = x - m.eye.xyz;
    const float z = dot(e, m.forward.xyz);
    const float2 s = onScreen(m, e, max(z, 0.1));
    if (z < 0.5 || z > 18 || any(s < -40) || any(s > m.out + 40)) return none;
    const float r2 = float((h >> 10) & 1023u) / 1023, r3 = float(h >> 20) / 4095;
    const float fade = saturate((4 + 5 * r3 * r3 - clock) / 1.2), heat = exp(-6.5 * clock);
    const float burn = heat * (h & 0x10000u ? 0.3 : 1.0) * (0.4 + 0.6 * lit);
    // A dying speck dims to its deepest hue, never to black: it can lie in front of a bright cloud.
    const uint tone = uint(mix(0.1, mix(0.17 + 0.55 * lit, 1.0, burn), fade) * 255);
    const uint w = uint((1 - z / 18) * 65535) << 16 | b.slot << 9 | uint(r3 > 0.7) << 8 | tone;
    const int size = clamp(int((0.0042 + 0.0035 * r2 * r2) * m.focal / z + r3 * 0.9), 1, int(ceil(5 * m.fine)));
    // The way it came in the last hundredth of a second, however long the step.
    const float3 e0 = e - v * 0.01;
    float2 tail = onScreen(m, e0, max(dot(e0, m.forward.xyz), 0.5)) - s;
    float len = max(abs(tail.x), abs(tail.y));
    const float cap = (h & 0xC000u ? 3 : 26) * m.fine * max(1.0, 5 / z);
    if (len > cap) { tail *= cap / len; len = cap; }
    // One that lies behind others at both its ends is taken for hidden. Most are, once a few have been drawn.
    if (hidden(frame, m, int2(floor(s)), w) && hidden(frame, m, int2(floor(s + tail)) + size - 1, w)) return none;
    return { s, tail, size, size * size * (int(len / (float(size) * (size > 3 ? 0.5 : 1.0))) + 1), w };
}
// Grains are worked on 32 at a time, of which few are seen: all 32 draw those together, one after another, or each group would wait for its longest tail.
static inline void draw(device atomic_uint* frame, constant Moment& m, Speck own) {
    const int me = simd_prefix_exclusive_sum(1), all = simd_sum(1);
    const int2 top = int2(m.out) - 1;
    for (uint seen = uint(simd_vote::vote_t(simd_ballot(own.pixels > 0))); seen != 0; seen &= seen - 1) {
        const ushort whose = ctz(seen);
        const float2 s = simd_shuffle(own.at, whose), tail = simd_shuffle(own.tail, whose);
        const int pixels = simd_shuffle(own.pixels, whose);
        const uint w = simd_shuffle(own.ink, whose);
        const float size = simd_shuffle(own.size, whose), stamp = size * size, each = 1 / size;
        const float2 stride = tail * stamp / float(pixels);
        for (int n = me; n < pixels; n += all) {
            // Rows of `size` pixels, `size` rows to a stamp, stamps along the tail. In floats: the GPU is slow to divide whole numbers.
            const float row = floor((float(n) + 0.5) * each), along = floor((row + 0.5) * each);
            const float2 o = float2(float(n) - row * size, row - along * size);
            if (size > 3 && length_squared(o - 0.5 * (size - 1)) > 0.27 * stamp) continue;
            const int2 p = int2(floor(s + stride * along) + o);
            if (any(p < 0) || any(p > top)) continue;
            device atomic_uint& at = frame[uint(p.y) * uint(m.out.x) + uint(p.x)];
            if (atomic_load_explicit(&at, memory_order_relaxed) < w) atomic_fetch_max_explicit(&at, w, memory_order_relaxed);
        }
    }
}

// How lit a grain is.
static inline float lighting(constant Moment& m, constant Ball& b, texture3d<float> light, texture3d<float> cast, float3 x, bool whole, float r2) {
    // Beyond the box a ball is lit as a plain sphere, and the two are blended near the faces so that it enters without a jump.
    const float3 out = (x - middle(b, b.at.w)) / b.way.w;
    float lit = whole ? 0.42 + 0.5 * dot(out, m.lamp.xyz) : 0.75;
    const float3 q = within(x), far = min(q, 1 - q) * float3(GRID) / 12;
    const float in = min(far.x, min(far.y, far.z));
    // What is outside lies in the same shadow as the nearest place within.
    if (in < 1) { const float2 past = cast.sample(smooth3, q, level(0)).rg; lit *= min(1.0, 1.02 * past.x + 0.3 * past.y); }
    if (in > 0) lit = mix(lit, light.sample(smooth3, q, level(0)).r, min(1.0, in));
    // A ball's own lumps are finer than the air's cells: what stands out of it is lit, and what lies between is not.
    if (whole) lit *= mix(0.15, 1.12, smoothstep(0.55, 1.2, length(out)));
    return saturate(lit * (0.8 + 0.4 * r2));
}

// A ball as it is let go: lumpy, and trailing a comet's ragged tail.
kernel void pack(device Grain* grains [[buffer(0)]], device half4* ways [[buffer(1)]], constant Ball& b [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    uint r = pcg(i + b.seed * 7919u);
    #define DRAW unit(r = pcg(r))
    const float z = DRAW * 2 - 1, a = DRAW * 6.2831853;
    const float3 dir = float3(sqrt(1 - z * z) * float2(cos(a), sin(a)), z);
    const float lump = 0.86 + 0.55 * gnoise(dir * 1.7 + b.lumps) + 0.35 * gnoise(dir * 5.1 - b.lumps);
    float3 q = dir * b.way.w * lump * pow(DRAW, 0.42);
    // Some grains lag behind the ball, nearer its axis the further back they are.
    if (DRAW < 0.3) {
        const float3 d = normalize(b.way.xyz);
        const float lag = -log(max(DRAW, 1e-4)) * 0.75 * b.way.w;
        q = q * (0.45 + 0.6 * exp(-lag / b.way.w)) - d * lag;
    }
    #undef DRAW
    grains[i] = { middle(b, b.at.w) + q, WHOLE };
    ways[i] = half4(half3(b.way.xyz), 1);
}

// One grain's step. False if there is no more of it.
template <bool SHOWN>
static inline bool carry(uint i, constant Moment& m, constant Ball& b, device Grain* grains, device half4* ways, device atomic_int* given, device const atomic_uint* frame,
                         texture3d<float> air, texture3d<float> light, texture3d<float> eddy, texture3d<float> cast, thread Speck& seen) {
    seen.pixels = 0;
    const Grain g = grains[i];
    if (g.state & GONE) return false;
    // All that are worked on together have their turn together.
    const bool turn = (i / 32 + m.turn) % 2 == 0;
    const uint was = g.state & 3u;
    uint state = was, lit = g.state >> 8;
    const float3 x0 = g.at;
    float3 v = float3(ways[i].xyz), x = x0;
    float clock = ways[i].w;
    const uint h = pcg(i + b.seed * 104729u), rr = pcg(h ^ (m.tick * 0x9E3779B9u));
    const float r1 = float(h & 1023u) / 1023, r2 = float((h >> 10) & 1023u) / 1023, r3 = float(h >> 20) / 4095, chance = unit(pcg(rr));
    // How long the air takes to stop a grain: fine dust, middling, and heavy grit.
    float tau = r1 > 1 - b.grit ? mix(0.6, 3.0, r2 * r2) : r1 > 0.68 ? mix(0.09, 0.35, r2) : mix(0.018, 0.06, r2);
    if (state == JET) tau = max(tau * 7, 0.3);
    const float3 q0 = within(x0);
    const bool inside = all(q0 > 0) && all(q0 < 1);
    const float s = b.at.w, R = b.way.w;
    if (state == WHOLE) {
        v = b.way.xyz + float3(0, -GRAVITY * s, 0);
        x += v * m.dt;
        if (chance < b.drift.w * m.dt * (0.4 + 1.6 * r2)) { state = SHED; clock = 1 + 1.5 * r2; v = v * 0.93 + hash3(int3(int(i), 1, 2)) * 0.25; }
    } else {
        if (turn) {
            float3 a = m.draught.xyz;
            float thin = 1;
            if (inside) {
                const float4 w = air.sample(smooth3, q0, level(0));
                const float3 e = eddy.sample(wrap3, x0 * 0.42 + float3(0, m.stir, 0), level(0)).xyz + 0.5 * eddy.sample(wrap3, x0 * 1.13, level(0)).xyz;
                a += w.xyz + e * min(length(w.xyz), 3.0) * 0.22;
                thin = 1 / (1 + w.w * 1.2);
            } else tau = max(tau, 1.2);     // no air to carry it: it keeps its way, or it would pile up against the face and fall as a sheet
            // Old dust gathers and settles faster, so the air clears downwards.
            const float fall = GRAVITY * (tau + 0.10 + 0.10 * max(0.0, clock - 2) * (0.4 + r3));
            v += (a + float3(0, -fall, 0) - v) * (1 - exp(-m.span / tau));
            // What has hung for five seconds makes room for what comes.
            clock += m.span * (1 + (tau > 0.25 ? 10.0 : 3.0) * thin * step(0.6, clock) + 1.5 * max(s - 5, 0.0));
        }
        x += v * m.dt;
    }
    // Struck: a grain that reaches the plane where the balls meet, inside the other ball's outline, is thrown aside.
    if (state < STRUCK && s > -0.2 && s < 0.7) {
        const float3 D = b.axis.xyz, rel = x - b.at.xyz - b.drift.xyz * s;
        const float n = dot(rel, D);
        const float3 lat = rel - D * n;
        if (n > -0.3 * R * r3 && length(lat - b.facing.xyz) < b.facing.w && n < 1.5 * R) {
            // Clumps of some hundred grains leave together, one way and not quite at one speed: each becomes a ray, with black between it and the next.
            const float3 local = (x - middle(b, s)) / R;
            const int3 cell = int3(floor(local * 7 + b.lumps)), lobe = int3(floor(local * 2.6 + b.lumps * 1.7 + 0.12 * hash3(cell)));
            const float3 k = 0.5 * hash3(cell) + 0.4 * hash3(lobe), w = mix(hash3(lobe + 71), hash3(cell + 71), float3(0.55, 1, 0.55)) * 0.5 + 0.5;
            float3 out = (float3(cell) + 0.5 - b.lumps) / 7 + k * 0.7;
            out = normalize(out - D * dot(out, D) + 1e-4);
            const bool jet = w.y > 1 - b.jets;
            const float fast = 0.12 + 1.15 * w.x * w.x * w.x + (jet ? 0.8 : 0), along = mix(jet || r1 > 1 - b.grit ? 0.2 : 0.6, 1.0, sqrt(chance)), S = b.axis.w * b.gain;
            const float3 j = hash3(int3(int(i), int(rr & 1023u), 5));
            float3 u = out * fast * b.spread - D * b.aside.w * (0.12 + 0.88 * w.z * w.z * w.z) * (1.1 - 0.6 * min(1.0, length(lat) / R));
            if (b.plane.w < 1) {
                // Several balls that meet leave each other no way out but back and to the sides: each has the wedge that it came by.
                const float3 T = cross(b.plane.xyz, D);
                const float back = -dot(u, D), aside = dot(u, T), turn = clamp(atan2(aside, back), -M_PI_2_F, M_PI_2_F) * b.plane.w, far = length(float2(back, aside));
                u = b.plane.xyz * dot(u, b.plane.xyz) + (T * sin(turn) - D * cos(turn)) * far;
            }
            v = b.drift.xyz + u * along * S + j * 0.012 * S;
            state = jet ? JET : STRUCK;
            clock = 0;
        } else if (state == WHOLE && n > R) { state = SHED; clock = 1; }
    }
    if (clock >= 4 + 5 * r3 * r3 || (state == WHOLE && s > 1.5) || x.y < -6 || abs(x.x) > 12 || x.y > 9 || (state > WHOLE && !inside && unseen(m, x))) {
        grains[i].state = GONE;
        return false;
    }
    if (turn) {
        lit = uint(lighting(m, b, light, cast, x, state == WHOLE, r2) * 255 + 0.5);
        // Half of them push the air each time, with twice the weight; the jitter stands in for trilinear weights.
        const uint coin = pcg(h + m.tick);
        const float3 j = float3(uint3(coin, pcg(h ^ (m.tick * 31u)), pcg(h + 77u * m.tick)) >> 8) / 16777216;
        const int3 c = int3(floor(within(x) * float3(GRID) - 0.5 + j));
        if ((coin & 1) && all(c >= 0) && all(c < GRID)) {
            const int k = cellAt(c) * 4;
            const float w = 0.6 * (1 - exp(-m.span / max(tau, 0.018))) * 4096;
            const int4 push = int4(int(w), int3(w * v));
            for (int d = 0; d < 4; d++) atomic_fetch_add_explicit(&given[k + d], push[d], memory_order_relaxed);
        }
    }
    grains[i] = { x, state | lit << 8 };
    if (turn || state != was) ways[i] = half4(half3(v), half(clock));
    if (SHOWN) seen = speck(frame, m, b, x, v, h, float(lit) / 255, clock);
    return true;
}

// left: how many grains of each ball there still are.
static inline void count(device atomic_uint* left, constant Ball& b, bool here) {
    const uint n = simd_sum(uint(here));
    if (n > 0 && simd_is_first()) atomic_fetch_add_explicit(&left[b.slot], n, memory_order_relaxed);
}
kernel void carryUnseen(device Grain* grains [[buffer(0)]], device half4* ways [[buffer(1)]], device atomic_int* given [[buffer(2)]], device atomic_uint* left [[buffer(3)]],
                        constant Moment& m [[buffer(4)]], constant Ball& b [[buffer(5)]],
                        texture3d<float> air [[texture(0)]], texture3d<float> light [[texture(1)]], texture3d<float> eddy [[texture(2)]], texture3d<float> cast [[texture(3)]], uint i [[thread_position_in_grid]]) {
    Speck none;
    count(left, b, carry<false>(i, m, b, grains, ways, given, nullptr, air, light, eddy, cast, none));
}
kernel void carryShown(device Grain* grains [[buffer(0)]], device half4* ways [[buffer(1)]], device atomic_int* given [[buffer(2)]], device atomic_uint* left [[buffer(3)]],
                       device atomic_uint* frame [[buffer(4)]], constant Moment& m [[buffer(5)]], constant Ball& b [[buffer(6)]],
                       texture3d<float> air [[texture(0)]], texture3d<float> light [[texture(1)]], texture3d<float> eddy [[texture(2)]], texture3d<float> cast [[texture(3)]], uint i [[thread_position_in_grid]]) {
    Speck seen;
    count(left, b, carry<true>(i, m, b, grains, ways, given, frame, air, light, eddy, cast, seen));
    draw(frame, m, seen);
}
// The grains as they are, for a picture of another shape.
kernel void look(device const Grain* grains [[buffer(0)]], device const half4* ways [[buffer(1)]], device atomic_uint* frame [[buffer(2)]], constant Moment& m [[buffer(3)]],
                 constant Ball& b [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    const Grain g = grains[i];
    const half4 w = ways[i];
    Speck seen;
    seen.pixels = 0;
    if (!(g.state & GONE)) seen = speck(frame, m, b, g.at, float3(w.xyz), pcg(i + b.seed * 104729u), float(g.state >> 8) / 255, w.w);
    draw(frame, m, seen);
}
