// Photons cross the sheet, slowed until they can be seen to travel. Each has a colour of its own, and at every crack it meets real optics.

// Writes each piece into the map.
kernel void lay(device const Shard* shards [[buffer(0)]], device ushort* map [[buffer(1)]], constant Moment& m [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    const Shard s = shards[i];
    if (s.young < 0 || min(s.full[0], s.full[1]) > CLOSING) return;
    const float2 a = s.a, d = float2(s.b) - a;
    const int n = int(ceil(max(length(d), 1e-3) * 3));
    for (int k = 0; k <= n; k++) {
        const int2 c = int2(floor(a + d * (float(k) / n)));
        if (all(c >= 0) && all(c < int2(m.sheet))) map[c.y * int(m.sheet.x) + c.x] = ushort(i);
    }
}

static inline float2 turned(float2 v, float a) { const float c = cos(a), s = sin(a); return float2(c * v.x - s * v.y, s * v.x + c * v.y); }

// The way a photon goes on from a crack: two faces with a thin gap of air between them. `wet`: how far the melt has closed it.
static inline float2 meet(float2 way, float hue, thread const Shard& s, float2 at, float wet, float3 dice) {
    const float2 run = normalize(float2(s.b) - float2(s.a));
    float2 n = float2(-run.y, run.x);
    const float side = sign(dot(way, n));
    if (side == 0) return way;
    // The faces are not quite flat: a fixed ripple a few units long, so that a beam comes off as a fan, and always the same one.
    n = turned(n, (unit(pcg3(uint3(int3(int2(floor(at / 4)), 7))).x) - 0.5) * 0.03);
    // Cauchy's curve for a dense flint, steepened. Liquid glass bends light as the solid does.
    const float glass = 1.5 + 0.16 * (hue * hue * 0.6 + hue * 0.4 - 0.35), air = mix(1.0, glass, wet), nm = 650 - 240 * hue;
    const float into = clamp(abs(dot(way, n)), 0.02, 1.0), gap = s.gap * smoothstep(0.0, 0.3, s.young), beyond = glass / air * sqrt(1 - into * into);
    float back;
    if (beyond >= 1) {
        // Total reflection, but for what tunnels through a gap thinner than the light is long.
        back = 1 - exp(-4 * M_PI_F * gap / nm * sqrt(beyond * beyond - 1) * air);
    } else {
        // Fresnel's at both faces, and the two reflections interfere: a soap film's colours.
        const float out = sqrt(1 - beyond * beyond), rs = (glass * into - air * out) / (glass * into + air * out), rp = (air * into - glass * out) / (air * into + glass * out);
        const float r = 0.5 * (rs * rs + rp * rp), q = sin(2 * M_PI_F * air * gap * out / nm), f = 4 * r * q * q;
        back = f / ((1 - r) * (1 - r) + f);
    }
    if (dice.x < back) return normalize(reflect(way, n));
    way = turned(way, (glass - air) * s.wedge * side);                    // through a thin prism
    if (s.pitch > 0) {                                                    // and a grating: sin(out) = sin(in) + order * wavelength / pitch
        const float order = dice.y > 0.94 ? 2 : dice.y > 0.88 ? -2 : dice.y > 0.72 ? 1 : dice.y > 0.56 ? -1 : 0;
        const float sine = dot(way, run) + order * (1 - wet) * nm * 0.001 / s.pitch;
        if (abs(sine) < 0.999) way = normalize(run * sine + float2(-run.y, run.x) * side * sqrt(1 - sine * sine));
    }
    return way;
}

kernel void fly(device Photon* photons [[buffer(0)]], device half* bright [[buffer(1)]], device const Shard* shards [[buffer(2)]], device const ushort* map [[buffer(3)]],
                device atomic_uint* ink [[buffer(4)]], device atomic_uint* patches [[buffer(5)]], constant Moment& m [[buffer(6)]], uint i [[thread_position_in_grid]]) {
    Photon p = photons[i];
    float w = bright[i], hue = float(p.mark >> 14) / 65535;
    uint last = p.mark & 0x3fff;
    float2 way = unpack_snorm2x16_to_float(p.way);
    const uint mine = pcg3(uint3(i, 1, 2)).x;
    // Each is sent out again at its own fixed beat, so that a lamp never flickers.
    if ((m.tick + mine % LIFE) % LIFE < m.ticks) {
        const float3 r = rand3(uint3(i, m.tick, 11)), q = rand3(uint3(i, m.tick, 12));
        const float pick = unit(i * 2654435769u);
        uint k = 0;
        while (k + 1 < m.lamps && pick >= m.lamp[k].share) k++;
        const Lamp l = m.lamp[k];
        const float a = l.way + (r.x + r.y - 1) * 0.004;
        way = float2(cos(a), sin(a));
        p.at = l.at + float2(-way.y, way.x) * (r.z * 2 - 1) * l.wide + way * q.x * 8;
        p.way = pack_float_to_snorm2x16(way);
        way = unpack_snorm2x16_to_float(p.way);
        hue = saturate(l.hue + (q.y - 0.5) * l.band);
        (w = l.power, last = 0);
    }
    if (w <= 0) return;
    const float3 c = hueOf(hue);
    const int2 size = int2(m.sheet);
    float left = 8 * m.ticks * (1.06 - 0.12 * hue);                       // red runs a little ahead of violet
    for (uint e = 0; e < 5 && left > 0.01; e++) {
        const float2 from = p.at, inv = 1 / max(abs(way), 1e-6);
        const float3 dice = rand3(uint3(i, m.tick, 20 + e));
        int2 cell = int2(floor(from));
        const int2 to = int2(sign(way));
        float2 next = select(from - float2(cell), float2(cell + 1) - from, way > 0) * inv;
        float far = left, along = 0;
        uint met = 0, seen = last;
        for (int k = 0; k < 40; k++) {
            if (any(cell < 0) || any(cell >= size)) {
                if (k > 2) break;
            } else {
              const uint id = map[cell.y * size.x + cell.x];
              if (id != 0 && id != seen) {
                const float2 a = shards[id].a, d = float2(shards[id].b) - a, o = a - from;
                const float across = way.x * d.y - way.y * d.x;
                if (abs(across) > 1e-6) {
                    const float t = (o.x * d.y - o.y * d.x) / across, v = (o.x * way.y - o.y * way.x) / across;
                    if (t > 0 && t < far && v > -0.12 && v < 1.12) { far = t; along = saturate(v); met = id; break; }
                }
                seen = id;
              }
            }
            if (min(next.x, next.y) >= left) break;
            if (next.x < next.y) { next.x += inv.x; cell.x += to.x; } else { next.y += inv.y; cell.y += to.y; }
        }
        p.at = from + way * far;
        left -= far;
        {   // A hard line of pixels from where it was to where it is.
            const float2 a = from * m.fine, d = p.at * m.fine - a;
            const int n = max(1, int(max(abs(d.x), abs(d.y))));
            for (int k = 0; k < n; k++) drop(ink, m, int2(floor(a + d * (float(k) / n))), c * w * 9, fract(dice.z + k * 0.618034));
        }
        if (met == 0) break;
        const Shard s = shards[met];
        const float wet = smoothstep(0.0, 0.35, mix(s.full[0], s.full[1], along));
        drop(ink, m, int2(floor(p.at * m.fine)), c * w * 150 * (1 - 0.85 * wet), dice.z);  // a face scatters a little of what meets it out of the sheet
        way = meet(way, hue, s, p.at, wet, dice);
        p.way = pack_float_to_snorm2x16(way);
        way = normalize(unpack_snorm2x16_to_float(p.way));
        w *= 0.93;
        last = met;
    }
    // Squeezed glass bends light more, and scatters it.
    const float3 q = sound(m, p.at, 30);
    if (q.z > 0.02) {
        way = normalize(turned(way, 0.10 * q.z * m.ticks * (way.x * q.y - way.y * q.x)));
        p.way = pack_float_to_snorm2x16(way);
        drop(ink, m, int2(floor(p.at * m.fine)), c * w * 170 * q.z * m.ticks, 0.5);
    }
    const int2 patch = int2(floor(p.at / PATCH)), all_ = (size + PATCH - 1) / PATCH;
    if (all(patch >= 0) && all(patch < all_)) {
        const uint3 v = uint3(c * w * 32 + rand3(uint3(i, m.tick, 31)));
        const uint k = uint(patch.y * all_.x + patch.x) * 3;
        for (uint j = 0; j < 3; j++) if (v[j]) atomic_fetch_add_explicit(&patches[k + j], v[j], memory_order_relaxed);
    }
    w *= m.ticks == 1 ? 0.992 : 0.984064;
    if (any(p.at < -6) || any(p.at > m.sheet + 6)) w = 0;
    p.mark = last | uint(hue * 65535 + 0.5) << 14;
    photons[i] = p;
    bright[i] = half(w);
}
