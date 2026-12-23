// Neural matter. Three kinds of matter and a broth on a wrapping grid. Every speck of matter carries the weights of a small
// recurrent neural network and climbs the slope of that network's output: nothing else moves it. Rules:
//   1. a speck senses matter, signal and broth around it at several distances; its network says where to go and whether to fire
//   2. matter flows where its own network scores higher, and cannot be squeezed past a limit
//   3. a firing speck pulls harder and drinks faster: a pulse contracts a body and feeds it
//   4. it feeds on broth and wears away, faster where it is thin; how greedily it feeds is a gene, and greed costs upkeep
//   5. where matter mixes, a place takes the genome of one of the arrivals, the larger the likelier
//   6. now and then a patch's copy of its genome is imperfect
// Broth wells up in open water, in pools that drift across the slide, and half of what wears away is lost. A body feeds
// through its surface, which is why bodies stay small.

constant int IN = 5, HIDDEN = 12;
struct Genome {
    float4 w1[HIDDEN][IN];                 // inputs: matter x3 and signal at four scales; broth at two, own signal, own recovery
    float4 w2[HIDDEN];                     // outputs: the pull on each kind of matter, and on the signal
    float bias[HIDDEN];
    float4 mind;                           // the signal's self-excitation, damping by recovery, resting level, and pull of the body round it
    float4 make;                           // what new matter is made of (xyz, summing to 1); w: the neutral colour gene
    float appetite;                        // how fast it feeds, as a power of e; upkeep rises with its square
    float quick, slow;                     // ticks the signal and its recovery take, as powers of e
    float hears;                           // pull of the signals of the neighbourhood, other bodies' too
};
struct Rules {
    float pull, push, limit, most;         // affinity gain, crowding pressure, crowding density, fastest step
    float spread;                          // half-width a speck is spread over when it lands
    float eat, half_, die, thin, thinAt;   // feeding rate, broth at half rate, wear, extra when thin, and how thin
    float broth;                           // diffusion of broth
    float total;                           // matter + broth per grid cell at birth
    float feed, keep;                      // broth welling up a tick, and the share of worn matter that returns to it
    float mutation, hue, radius;           // weight noise, colour drift, radius of a mutated patch
    float scale;                           // birth: size of the random weights
    float sigma;                           // the finest scale matter senses, in grid cells
    float season;                          // how far the supply swings between pool and desert
    float current;                         // how fast the pools drift
    float swirl;                           // speed of the water's eddies, in grid cells a tick
    float tempo;                           // speeds every signal up or down together
    float squeeze, pump;                   // how much harder a firing speck pulls, and how much faster it drinks, than at rest
    uint n, seed;
};

// The water's own slow motion at a place: four crossing eddies, whole numbers of them round the wrapping world, so what flows
// in flows out.
static inline float2 water(float2 at, float2 grid, float t, float speed) {
    const float2 k[4] = { float2(2, 1), float2(-1, 2), float2(3, -2), float2(1, 3) };
    const float4 pace = float4(0.00021, -0.00016, 0.00027, -0.00023), start = float4(0.3, 2.1, 4.0, 5.2);
    float2 v = 0;
    for (int i = 0; i < 4; i++) v += float2(k[i].y / grid.y, -k[i].x / grid.x) * cos(6.2831853 * dot(k[i], at / grid) + pace[i] * t + start[i]);
    return v * speed * 260;
}

kernel void birth(texture2d<float, access::write> matter [[texture(0)]], texture2d<uint, access::write> ident [[texture(1)]],
                  texture2d<float, access::write> mind [[texture(2)]], texture2d<float, access::write> felt [[texture(3)]],
                  constant Rules& r [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    // Half the stuff of the world starts as scattered drops, each with its own random genome, and half as broth.
    uint2 size = uint2(matter.get_width(), matter.get_height());
    uint tile = uint(r.sigma * 15);
    uint2 t = id / tile;
    float R = r.sigma * 5.5;
    float3 u = rand3(uint3(t, r.seed));
    float2 c = (float2(t) + 0.5) * tile + (u.xy - 0.5) * (tile - 1.6 * R);
    float each = 1.3 * M_PI_F * R * R * 0.72 / float(tile * tile);
    float on = u.z < 0.5 * r.total / each ? smoothstep(R, 0.7 * R, length(float2(id) + 0.5 - c)) : 0;
    float3 a = on * rand3(uint3(id, r.seed + 1)) * 0.87;
    uint across = (size.x + tile - 1) / tile;
    float2 s = on > 0 ? rand3(uint3(t, r.seed + 2)).xy * 2 - 1 : float2(0);
    matter.write(float4(a, r.total * 0.5), id);
    ident.write(uint4(on > 0 ? 1 + t.y * across + t.x : 0), id);
    mind.write(float4(s, 0, 0), id);
    felt.write(float4(a, s.x * dot(a, 1.0)), id);
}

// Each world has a few neons that belong together, as places on lineageColor's loop; its founders start near one of them, and
// drift takes the families away from there.
static inline float palette(uint seed, thread Dice& d) {
    const float moods[7][4] = { { 0.04, 0.04, 0.30, 0.56 }, { 0.04, 0.56, 0.66, 0.91 }, { 0.04, 0.18, 0.56, 0.78 }, { 0.04, 0.44, 0.56, 0.85 },
                                { 0.04, 0.20, 0.31, 0.90 }, { 0.31, 0.43, 0.56, 0.67 }, { 0.04, 0.32, 0.66, 0.77 } };
    float t = moods[pcg3(uint3(seed, 11, 5)).x % 7][min(uint(d.uniform() * 4), 3u)];
    return 2 * (t + d.normal() * 0.012);
}

kernel void founders(device Genome* g [[buffer(0)]], constant Rules& r [[buffer(1)]], uint i [[thread_position_in_grid]]) {
    Dice d(i, r.seed * 7919 + 13);
    device Genome& x = g[i];
    for (int h = 0; h < HIDDEN; h++) {
        for (int j = 0; j < IN; j++) {
            float4 keep = float4(d.uniform(), d.uniform(), d.uniform(), d.uniform());
            float4 size = j < 4 ? float4(1, 1, 1, 0.6) : float4(1.5, 1.5, 0.5, 0.3);
            x.w1[h][j] = d.normal4() * size * step(0.45, keep) * r.scale;
        }
        x.bias[h] = d.normal() * 1.4;
        x.w2[h] = d.normal4() * float4(0.82, 0.82, 0.82, 0.4);
    }
    x.mind = float4(3.2, 2.3, -0.64, 1.3) + d.normal4() * float4(0.3, 0.3, 0.08, 0.5);
    x.hears = 0.7 + d.normal() * 0.5;
    float3 m = float3(d.uniform(), d.uniform(), d.uniform()) + 0.15;
    x.make = float4(m / dot(m, 1.0), palette(r.seed, d));
    x.appetite = d.normal() * 0.5;
    x.quick = log(9.0) + d.normal() * 0.3;
    x.slow = log(62.0) + d.normal() * 0.4;
}

struct Blur { float2 step; float sigma; int radius; };
// One axis of a Gaussian, two taps a sample.
kernel void blur(texture2d<float> src [[texture(0)]], texture2d<float, access::write> dst [[texture(1)]],
                 constant Blur& b [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 n = float2(dst.get_width(), dst.get_height()), uv = (float2(id) + 0.5) / n;
    float4 sum = src.sample(wrap, uv, level(0));
    float w = 1, k = -0.5 / (b.sigma * b.sigma);
    for (int i = 1; i <= b.radius; i += 2) {
        float a = exp(k * i * i), c = exp(k * (i + 1) * (i + 1)), t = a + c;
        float2 o = b.step * (i + c / t);
        sum += t * (src.sample(wrap, uv + o, level(0)) + src.sample(wrap, uv - o, level(0)));
        w += 2 * t;
    }
    dst.write(sum / w, id);
}

struct Sense { float4 p, dx, dy; };
static inline Sense sense(texture2d<float> t, float2 uv, float2 e) {
    return { t.sample(wrap, uv, level(0)),
             (t.sample(wrap, uv + float2(e.x, 0), level(0)) - t.sample(wrap, uv - float2(e.x, 0), level(0))) * 0.5,
             (t.sample(wrap, uv + float2(0, e.y), level(0)) - t.sample(wrap, uv - float2(0, e.y), level(0))) * 0.5 };
}

// 1. The network runs forward along x and y as well (the chain rule), so it is asked where its score rises, not merely what it
//    is. The step each kind of matter wants to take, with the new signal and recovery in w.
kernel void think(texture2d<float> matter [[texture(0)]], texture2d<uint> ident [[texture(1)]], texture2d<float> mind [[texture(2)]],
                  texture2d<float> s0 [[texture(3)]], texture2d<float> s1 [[texture(4)]], texture2d<float> s2 [[texture(5)]], texture2d<float> s3 [[texture(6)]],
                  texture2d<float> b0 [[texture(7)]], texture2d<float> b1 [[texture(8)]],
                  texture2d<float, access::write> vx [[texture(9)]], texture2d<float, access::write> vy [[texture(10)]],
                  const device Genome* g [[buffer(0)]], constant Rules& r [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    uint who = ident.read(id).r;
    if (who == 0) { vx.write(0, id); vy.write(0, id); return; }
    float2 n = float2(matter.get_width(), matter.get_height()), uv = (float2(id) + 0.5) / n, e = 1 / n;
    float2 own = mind.read(id).xy;
    Sense near = sense(b0, uv, e), far = sense(b1, uv, e);
    Sense s[IN] = { sense(s0, uv, e), sense(s1, uv, e), sense(s2, uv, e), sense(s3, uv, e),
                    { float4(near.p.w, far.p.w, own), float4(near.dx.w, far.dx.w, 0, 0), float4(near.dy.w, far.dy.w, 0, 0) } };
    const device Genome& x = g[who];
    float3 ux = 0, uy = 0;
    float drive = 0;
    for (int h = 0; h < HIDDEN; h++) {
        float z = x.bias[h], zx = 0, zy = 0;
        for (int j = 0; j < IN; j++) { float4 w = x.w1[h][j]; z += dot(w, s[j].p); zx += dot(w, s[j].dx); zy += dot(w, s[j].dy); }
        float bump = exp(-0.5 * z * z), slope = -z * bump;
        ux += x.w2[h].xyz * slope * zx;
        uy += x.w2[h].xyz * slope * zy;
        drive += x.w2[h].w * bump;
    }
    // Crowding: past the limit the slope of the total density takes over.
    float crowd = saturate(pow(dot(s[0].p.xyz, 1.0), 2.0) / (r.limit * r.limit));
    float pull = r.pull * r.sigma / 1.6 * (1 + r.squeeze * (own.x + 0.64)), push = r.push * r.sigma / 1.6;
    float3 fx = ux * pull * (1 - crowd) - push * crowd * dot(s[0].dx.xyz, 1.0);
    float3 fy = uy * pull * (1 - crowd) - push * crowd * dot(s[0].dy.xyz, 1.0);
    float3 l = sqrt(fx * fx + fy * fy) + 1e-6, k = min(1.0, r.most / l);
    float2 swept = water(float2(id), n, float(r.n), r.swirl);
    // The signal excites itself and spreads; recovery builds for as long as it is above rest, so whatever sets it off it always
    // goes out again: single flashes, heartbeats, or waves where a body is large enough.
    float body = s[1].p.w / max(dot(s[1].p.xyz, 1.0), 0.05), crowdsay = s[3].p.w / max(dot(s[3].p.xyz, 1.0), 0.05);
    float to = tanh(x.mind.x * own.x - x.mind.y * own.y + x.mind.w * (body - own.x) + x.hears * (crowdsay - own.x) + drive);
    float signal = own.x + (to - own.x) * min(r.tempo * exp(-x.quick), 0.5);
    float recovery = clamp(own.y + (own.x - x.mind.z - 0.05 * own.y) * min(r.tempo * exp(-x.slow), 0.5), -3.0, 3.0);
    vx.write(float4(fx * k + swept.x, signal), id);
    vy.write(float4(fy * k + swept.y, recovery), id);
}

// 2 to 5. Matter lands spread over a box about where it was heading (reintegration tracking), its signal with it; one arrival
// gives the place its genome; then it feeds and wears away.
kernel void flow(texture2d<float> matter [[texture(0)]], texture2d<uint> ident [[texture(1)]],
                 texture2d<float> vx [[texture(2)]], texture2d<float> vy [[texture(3)]],
                 texture2d<float, access::write> outMatter [[texture(4)]], texture2d<uint, access::write> outIdent [[texture(5)]],
                 texture2d<float, access::write> outMind [[texture(6)]], texture2d<float, access::write> outFelt [[texture(7)]],
                 const device Genome* g [[buffer(0)]], constant Rules& r [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    int2 n = int2(matter.get_width(), matter.get_height()), c = int2(id);
    float3 a = 0;
    float2 mind = 0;
    float best = INFINITY, arrived = 0;
    uint who = 0;
    float s = r.spread, area = 1 / (4 * s * s);
    for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) {
        uint2 q = uint2((c + int2(x, y) + n) % n);
        uint from = ident.read(q).r;
        if (from == 0) continue;
        float4 wx = vx.read(q), wy = vy.read(q);
        float3 dx = float(x) + wx.xyz, dy = float(y) + wy.xyz;
        float3 ox = max(0.0, min(dx + s, 0.5) - max(dx - s, -0.5)), oy = max(0.0, min(dy + s, 0.5) - max(dy - s, -0.5));
        float3 in = matter.read(q).xyz * ox * oy * area;
        float m = dot(in, 1.0);
        if (m <= 0) continue;
        a += in;
        mind += m * float2(wx.w, wy.w);
        arrived += m;
        // The first of exponential arrivals, at rate m cubed: nearly always the largest, so strains meet at a clean front.
        float t = -log(max(rand3(uint3(id, r.n * 25 + uint((y + 2) * 5 + x + 2))).x, 1e-7)) / (m * m * m + 1e-20);
        if (t < best) { best = t; who = from; }
    }
    mind /= max(arrived, 1e-6);
    float4 here = matter.read(id);
    float b = matter.sample(wrap, (float2(id) + 0.5 - water(float2(id), float2(n), float(r.n), r.swirl)) / float2(n), level(0)).w;
    b += r.broth * (matter.read(uint2((c + int2(1, 0)) % n)).w + matter.read(uint2((c + int2(-1, 0) + n) % n)).w
                    + matter.read(uint2((c + int2(0, 1)) % n)).w + matter.read(uint2((c + int2(0, -1) + n) % n)).w - 4 * here.w);
    // Three slow waves cross to make the pools; whole numbers of them fit the wrapping world. Only open water is fed.
    float2 u = float2(id) / float2(n);
    float t = float(r.n) * r.current, w = 6.2831853;
    float pool = sin(w * (2 * u.x + u.y) - 3 * t) + sin(w * (u.y * 2 - u.x) + 2 * t) + sin(w * (3 * u.x - u.y) + 1.3 * t);
    b += r.feed * max(1 + r.season * pool * 0.55, 0.0) * saturate(1 - 2 * dot(here.xyz, 1.0));
    float m = dot(a, 1.0);
    if (who != 0) {
        // A big appetite wins where broth is plentiful and starves where it is not; a pulse pumps.
        float hunger = exp(g[who].appetite);
        float fed = min(b * 0.5, r.eat * hunger * (1 + r.pump * (mind.x + 0.64)) * m * b / (b + r.half_));
        float3 gone = a * min(0.5, r.die * (0.4 + 0.6 * hunger * hunger + r.thin * exp(-m / r.thinAt)));
        a += fed * g[who].make.xyz - gone;
        b += r.keep * dot(gone, 1.0) - fed;
        m = dot(a, 1.0);
    }
    if (m < 2e-3) { b += m; a = 0; who = 0; m = 0; mind = 0; }
    outMatter.write(float4(a, b), id);
    outIdent.write(uint4(who), id);
    outMind.write(float4(mind, 0, 0), id);
    outFelt.write(float4(a, mind.x * m), id);
}

// The strains still alive, and so which genome slots are free.
kernel void census(texture2d<uint> ident [[texture(0)]], device atomic_uint* count [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    atomic_fetch_add_explicit(&count[ident.read(id).r], 1, memory_order_relaxed);
}
kernel void recycle(device uint* count [[buffer(0)]], device uint* freed [[buffer(1)]], constant uint& slots [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    uint n = 0;
    for (uint s = 1; s < slots; s++) if (count[s] == 0) freed[1 + n++] = s;
    freed[0] = n;
}

struct Slip { uint2 at; uint parent, child; };
// 6. One imperfect copy at a random place, if there is matter there.
kernel void slip(texture2d<float> matter [[texture(0)]], texture2d<uint> ident [[texture(1)]],
                 device Genome* g [[buffer(0)]], constant Rules& r [[buffer(1)]], device uint* freed [[buffer(2)]], device Slip& s [[buffer(3)]], uint i [[thread_position_in_grid]]) {
    s.parent = 0;
    float3 u = rand3(uint3(r.n, r.seed, 5));
    uint2 at = uint2(u.xy * float2(matter.get_width(), matter.get_height()));
    uint who = ident.read(at).r;
    if (who == 0 || dot(matter.read(at).xyz, 1.0) < 0.15 || freed[0] == 0) return;
    uint to = freed[freed[0]--];
    s = { at, who, to };
    Dice d(r.n, r.seed * 31 + 7);
    device Genome& x = g[to];
    x = g[who];
    for (int h = 0; h < HIDDEN; h++) {
        for (int j = 0; j < IN; j++) x.w1[h][j] += d.normal4() * r.mutation;
        x.w2[h] += d.normal4() * r.mutation;
        x.bias[h] += d.normal() * r.mutation;
    }
    x.mind += d.normal4() * r.mutation * float4(0.5, 0.5, 0.15, 0.5);
    x.mind.z = clamp(x.mind.z, -0.92, -0.35);
    x.hears += d.normal() * r.mutation * 0.5;
    float3 m = max(x.make.xyz + d.normal3() * r.mutation * 0.3, 0.02);
    x.make = float4(m / dot(m, 1.0), x.make.w + d.normal() * r.hue);
    x.appetite = clamp(x.appetite + d.normal() * r.mutation * 0.6, -2.5, 2.5);
    x.quick = clamp(x.quick + d.normal() * r.mutation * 0.4, 1.2, 5.0);
    x.slow = clamp(x.slow + d.normal() * r.mutation * 0.4, 3.6, 6.0);
}
kernel void stamp(texture2d<uint, access::read_write> ident [[texture(0)]], const device Slip& s [[buffer(0)]], constant Rules& r [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    if (s.parent == 0) return;
    int R = int(ceil(r.radius));
    int2 o = int2(id) - R, n = int2(ident.get_width(), ident.get_height());
    if (length(float2(o)) > r.radius) return;
    uint2 q = uint2((int2(s.at) + o + n) % n);
    if (ident.read(q).r == s.parent) ident.write(uint4(s.child), q);
}

// For the picture only. body: total matter, dense matter, signal x matter, the third kind. tone: the colour gene of the lineage
// holding most of the matter round each place (so lineages sharing a body meet at a clean edge), whether there is any, broth.
kernel void show(texture2d<float> matter [[texture(0)]], texture2d<uint> ident [[texture(1)]], texture2d<float> mind [[texture(2)]],
                 texture2d<float, access::write> body [[texture(3)]], texture2d<float, access::write> tone [[texture(4)]],
                 const device Genome* g [[buffer(0)]], constant Rules& r [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    int2 n = int2(matter.get_width(), matter.get_height()), c = int2(id);
    float4 a = matter.read(id);
    float m = dot(a.xyz, 1.0);
    body.write(float4(m, a.y, mind.read(id).x * m, a.z), id);
    float hue[25], held[25];
    int k = 0;
    for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) {
        uint2 q = uint2((c + int2(x, y) + n) % n);
        uint who = ident.read(q).r;
        if (who == 0) continue;
        hue[k] = g[who].make.w;
        held[k++] = dot(matter.read(q).xyz, 1.0) * exp(-0.2 * float(x * x + y * y));
    }
    float best = 0, tint = 0;
    for (int i = 0; i < k; i++) {
        float sum = 0;
        for (int j = 0; j < k; j++) sum += abs(hue[i] - hue[j]) < 0.05 ? held[j] : 0;
        if (sum > best) { best = sum; tint = hue[i]; }
    }
    tone.write(float4(tint, k > 0 ? 1 : 0, a.w, 0), id);
}

// The colour gene holding most of the sixteen places round a point, weighted as a cubic spline: one flat colour, and a curve
// rather than the grid's steps where two families meet.
static inline float lineage(texture2d<float> tone, float2 at, int2 n) {
    float2 p = at - 0.5, i = floor(p), f = p - i, w[4];
    w[0] = (1 - f) * (1 - f) * (1 - f) / 6; w[1] = (4 - 6 * f * f + 3 * f * f * f) / 6;
    w[3] = f * f * f / 6; w[2] = 1 - w[0] - w[1] - w[3];
    float gene[16], held[16];
    for (int k = 0; k < 16; k++) {
        float2 t = tone.read(uint2(((int2(i) - 1 + int2(k & 3, k >> 2)) % n + n) % n)).xy;
        gene[k] = t.x;
        held[k] = t.y * w[k & 3].x * w[k >> 2].y;
    }
    float best = -1, tint = 0;
    for (int k = 0; k < 16; k++) {
        float sum = 0;
        for (int j = 0; j < 16; j++) sum += abs(gene[k] - gene[j]) < 0.05 ? held[j] : 0;
        if (held[k] > 0 && sum > best) { best = sum; tint = gene[k]; }
    }
    return tint;
}

struct Look { float firing, lit, food, organ, swirl; };   // the signal that shows as firing, its fill, food's brightness, the third kind's level, the water

// Flat line art. Lines are contours of matter; a firing place has a brighter flat fill; food is a stipple that thins as it is eaten.
kernel void flat(texture2d<float> body [[texture(0)]], texture2d<float> tone [[texture(1)]],
                 texture2d<float, access::write> out [[texture(2)]], constant View& v [[buffer(0)]], constant Look& look [[buffer(1)]],
                 uint2 id [[thread_position_in_grid]]) {
    float2 at = v.center + ((float2(id) + 0.5) / v.out - 0.5) * v.span, w = at / v.grid, e = 0.5 / v.grid;
    float perPixel = v.span.x / v.out.x;
    float4 b = cubic(body, wrap, w);
    int2 n = int2(v.grid);
    float3 c = 0;
    if (b.r < v.skin * 0.9) {
        // One grain of food to a square of water, as large as there is broth, carried by the water for a few seconds at a time.
        const float square = 7.5, life = 9;
        for (int k = 0; k < 4; k++) {
            float2 q = floor(at / square - 0.5) + float2(k & 1, k >> 1);
            float2 per = round(v.grid / square), home = q - per * floor(q / per);
            float3 u = rand3(uint3(uint2(home), v.seed + 41));
            float age = fract(v.time / life + u.z * 7.13);
            float2 home0 = (q + 0.5 + (u.xy - 0.5) * 0.7) * square;
            float2 p = home0 + water(home0, v.grid, v.time * 60, look.swirl) * (age - 0.5) * life * 60;
            float broth = tone.read(uint2((int2(floor(p)) % n + n) % n)).z;
            float size = 0.9 * v.line * sqrt(saturate((broth - 0.10 - 0.16 * u.z) * 3.2)) * saturate(4 * min(age, 1 - age));
            c = max(c, look.food * saturate(size + 0.5 - length(at - p) / perPixel) * float3(0.62, 0.70, 1.0));
        }
    }
    if (b.r > 0.02) {
        float4 x1 = cubic(body, wrap, w + float2(e.x, 0)), x0 = cubic(body, wrap, w - float2(e.x, 0));
        float4 y1 = cubic(body, wrap, w + float2(0, e.y)), y0 = cubic(body, wrap, w - float2(0, e.y));
        float4 dx = (x1 - x0) * perPixel, dy = (y1 - y0) * perPixel;
        Contour edge = contour(b.r, float2(dx.r, dy.r), v.skin, v.line);
        Contour heart = contour(b.g, float2(dx.g, dy.g), v.core, v.line);
        Contour organ = contour(b.a, float2(dx.a, dy.a), look.organ, v.line * 0.7);
        // The signal itself, not signal times matter.
        float s = b.b / max(b.r, 0.05);
        float2 ds = float2(x1.b / max(x1.r, 0.05) - x0.b / max(x0.r, 0.05), y1.b / max(y1.r, 0.05) - y0.b / max(y0.r, 0.05)) * perPixel;
        float fires = saturate((s - look.firing) / max(length(ds), 1e-4) + 0.5);

        float tint = lineage(tone, at, n);
        float3 skin = lineageColor(tint), core = counterstain(skin), third = lineageColor(tint + 0.62);
        float fill = mix(v.fill, look.lit, fires);
        float3 in = skin * fill;
        in = mix(in, core * fill * 1.5, heart.inside);
        in = mix(in, third * 0.55, organ.line * (1 - heart.inside) * step(0.001, look.organ));
        in = mix(in, core, heart.line);
        c = mix(c, in, edge.inside);
        c = mix(c, skin, edge.line);
    }
    out.write(float4(encode(c), 1), id);
}
