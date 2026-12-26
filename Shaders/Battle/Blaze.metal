// Fire in the woods, 8 units a cell: r how hot it burns, 0 to 1; g what is left to burn; b ash, 0 to 1. What it does follows from the seed,
// the tick and the bursts alone.
struct Hearth { uint cell; float heat; };
constant uint TONGUES = 22;

kernel void burn(texture2d<float> old [[texture(0)]], texture2d<float, access::write> blaze [[texture(1)]], const device Burst* bursts [[buffer(0)]], device Cinder* cinders [[buffer(1)]],
                 device atomic_uint* head [[buffer(2)]], device Hearth* hearths [[buffer(3)]], device atomic_uint* lit [[buffer(4)]],
                 constant Rules& r [[buffer(5)]], constant float2& wind [[buffer(6)]], uint2 id [[thread_position_in_grid]]) {
    float4 c = old.read(id);
    const float2 at = (float2(id) + 0.5) * HEARTH;
    // An aircraft that came down, a dump that went up: it burns where it lies, wherever that is, and men and engines go round it.
    if (r.tinder) for (uint k = 0; k < r.bursts; k++) {
        const Burst b = bursts[(r.n % BURST_TICKS) * r.bursts + k];
        if (b.size <= 0) break;
        if ((b.kind & 255) == 2 && b.size >= 11 && distance(b.at, at) < b.size * 0.55) { c.g = max(c.g, 0.9); c.r = max(c.r, 0.3); }
    }
    if (c.g <= 0 && c.r <= 0) { blaze.write(c, id); return; }
    const float2 downwind = wind / max(length(wind), 1e-3);
    const uint cell = id.y * blaze.get_width() + id.x;
    const float3 luck = rand3(uint3(cell, r.n, r.seed + 31));
    if (c.r <= 0.02 && c.g > 0.05) {
        float near = 0;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
            const int2 q = int2(id) + int2(x, y);
            if ((x == 0 && y == 0) || any(q < 0) || q.x >= int(blaze.get_width()) || q.y >= int(blaze.get_height())) continue;
            near += old.read(uint2(q)).r * max(0.25 - 0.9 * dot(normalize(float2(x, y)), downwind), 0.04);
        }
        bool caught = luck.x < near * c.g * 0.022;
        for (uint k = 0; k < r.bursts; k++) {
            const Burst b = bursts[(r.n % BURST_TICKS) * r.bursts + k];
            if (b.size <= 0) break;
            if (distance(b.at, at) < b.size + HEARTH * 0.5 && luck.y < ((b.kind & 255) == 0 ? 0.3 : 0.6)) caught = true;
        }
        if (caught) c.r = 0.05;
    } else if (c.r > 0) {
        c.g = max(c.g - (0.6 + 0.8 * luck.z) * DT * 0.13, 0.0);
        c.b = min(c.b + DT * 0.13, 1.0);
        c.r = c.g > 0 ? min(c.r + DT * 0.9, 0.35 + 0.65 * saturate(c.g * 2)) : max(c.r - DT * 0.35, 0.0);
    }
    blaze.write(c, id);
    if (c.r <= 0.04) return;
    const float3 u = rand3(uint3(cell, r.n, 71)), w = rand3(uint3(cell, r.n, 72));
    const float2 here = at + (u.xy - 0.5) * HEARTH * 1.2;
    hearths[atomic_fetch_add_explicit(&lit[1], TONGUES, memory_order_relaxed) / TONGUES] = { cell, c.r };
    // So many a second of whoever looks on.
    const float often = 30 / r.pace;
    const uint late = uint(w.y * often);
    if (w.z < 0.05 * often) fling(cinders, head, { here + wind * 0.3, wind * (0.7 + 0.9 * u.x) + (w.xy - 0.5) * 3, r.n, 0, 0.4f + 0.35f * w.x, ushort(70 + 90 * w.y), ushort(SMOKE | late << 3) });
    if (w.z > 1 - 0.015 * often) fling(cinders, head, { here, wind * 2.6 + (u.xy - 0.4) * 34, r.n, 0, 0.3f, ushort(18 + 26 * u.x), ushort(SPARK | late << 3) });
}

// How much of each square of the staff's map is on fire, for command to hear of (Command.smell).
kernel void alight(texture2d<float> blaze [[texture(0)]], device atomic_uint* squares [[buffer(0)]], constant Rules& r [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    if (blaze.read(id).r <= AFIRE) return;
    const int2 q = min(int2(id) / 2, r.squares - 1);
    atomic_fetch_add_explicit(&squares[q.y * r.squares.x + q.x], 1, memory_order_relaxed);
}

// The hearths of a tick, as the arguments of a draw: four corners, and TONGUES of flame to each.
kernel void rake(device uint* lit [[buffer(0)]], uint i [[thread_position_in_grid]]) { lit[0] = 4; lit[1] = lit[2] = lit[3] = 0; }

vertex Stroke flameVertex(const device Hearth* hearths [[buffer(0)]], constant Look& v [[buffer(1)]], constant float2& wind [[buffer(3)]], constant uint& across [[buffer(4)]],
                          uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Hearth h = hearths[i / TONGUES];
    const float3 own = rand3(uint3(h.cell, i % TONGUES, 21));
    const float turn = v.time / (0.22 + 0.3 * own.x) + own.y, x = fract(turn);
    const float3 u = rand3(uint3(h.cell, i % TONGUES, uint(turn) + 40)), w = rand3(uint3(h.cell, i % TONGUES, uint(turn) + 9000));
    if (w.x > 0.25 + h.heat || x >= lingers(v)) return noStroke();
    // Near enough to be seen one by one, tongues come and go with the heat and do not wink with the tick.
    const float tall = (0.7 + 3.2 * u.z * u.z * u.z + 0.6 * h.heat) * (0.4 + 1.6 * x) * (1 - x * x) * (v.optic == STRATEGIC ? 1.0 : smoothstep(0.0, 0.15, 0.25 + h.heat - w.x));
    const float2 foot = (float2(h.cell % across, h.cell / across) + 0.5 + (u.xy - 0.5) * 1.6) * HEARTH + wind * 0.05 * x, lean = normalize(wind * 0.7 + float2(9 * (w.y - 0.5), -15)) * tall;
    const float hot = u.z * 0.7 + (1 - x) * 0.45;
    const float3 ink = hot > 0.88 ? float3(4.0, 2.2, 0.25) : hot > 0.42 ? float3(3.2, 0.52, 0.015) : float3(1.5, 0.05, 0.03);
    return strokeAt(foot + lean, foot + lean * 0.3 * x, max((0.30 + 0.16 * u.z) * (1 - x), 0.12) * pixelsPerUnit(v), 0, seen(v, ink, (hot > 0.42 ? float3(1.7, 0.75, 0.14) : float3(1.1, 0.26, 0.03)) / exposureOf(v), 1.2 + 1.2 * hot), corner, v);
}

// The trees that burn, over the trees that stood there: afire, then black, with a grey stump.
struct Char { float4 at [[position]]; float box [[point_size]]; float radius [[flat]]; float stump [[flat]]; float4 ink [[flat]]; };
vertex Char charVertex(const device Tree* trees [[buffer(0)]], constant Look& v [[buffer(1)]], texture2d<float> blaze [[texture(0)]], uint i [[vertex_id]]) {
    const Tree t = trees[i];
    const float4 c = blaze.read(uint2(clamp(t.at / HEARTH, float2(0), float2(blaze.get_width(), blaze.get_height()) - 1)));
    if (c.r <= 0.02 && c.b <= 0.02) return { float4(0, 0, -9, 1), 0, 0, 0, 0 };
    const float3 u = rand3(uint3(i, uint(v.time * 14), 4));
    const float radius = max(t.size * 0.42 * pixelsPerUnit(v), 0.8) + 1;
    const bool afire = c.r > 0.08 + 0.3 * t.shade || c.b < 0.06;
    const float3 fire = u.x < 0.5 ? float3(3.2, 0.5, 0.02) : float3(1.5, 0.06, 0.03);
    return { float4(onScreen(t.at, v), 0, 1), radius * 2 + 2, radius, afire ? radius * (0.25 + 0.3 * u.y) : max(radius * 0.4, 0.7), float4(afire ? fire : float3(0.085, 0.07, 0.10), 1) };
}
fragment float4 charFragment(Char in [[stage_in]], float2 p [[point_coord]]) {
    const float far = length(p - 0.5) * (2 * in.radius + 2);
    return float4(in.ink.rgb * saturate(in.stump + 0.5 - far), saturate(in.radius + 0.5 - far));
}
