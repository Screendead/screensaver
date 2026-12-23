// Neural matter. Three kinds of matter and a broth on a wrapping grid. Every speck of matter carries the weights of a small
// neural network and climbs the slope of that network's output: nothing else moves it. Rules:
//   1. matter flows toward what its own network scores higher (step 2), and cannot be squeezed past a limit
//   2. it feeds on broth and wears away, faster where it is thin; how greedily it feeds is a gene, and greed costs upkeep
//   3. where matter mixes, a place takes the genome of one of the arrivals, the larger the likelier
//   4. now and then a patch's copy of its genome is imperfect
// Broth wells up in pools that drift across the slide, and half of what wears away is lost, so standing still is not an option.

constant int IN = 4, HIDDEN = 8;           // inputs in float4s (3 matters + broth at 4 scales), hidden units
struct Genome {
    float4 w1[HIDDEN][IN];
    float4 w2[HIDDEN];                     // output weights: one affinity per kind of matter; w unused
    float bias[HIDDEN];
    float4 make;                           // what new matter is made of (xyz, summing to 1); w: the neutral colour gene
    float appetite;                        // how fast it feeds, as a power of e; upkeep rises with its square
    float spare[3];
};
struct Rules {
    float pull, push, limit, most;         // affinity gain, crowding pressure, crowding density, fastest step
    float spread;                          // half-width a speck is spread over when it lands
    float eat, half_, die, thin, thinAt;   // feeding rate, broth at half rate, dissolving rate, extra when thin, and how thin
    float broth;                           // diffusion of broth
    float total;                           // matter + broth per grid cell at birth
    float feed, keep;                      // broth welling up a tick, and the share of worn matter that returns to it
    float mutation, hue, radius;           // weight noise, colour drift, radius of a mutated patch
    float scale;                           // birth: size of the random weights
    float sigma;                           // the finest scale matter senses, in grid cells
    float season;                          // how far the supply swings between pool and desert
    float current;                         // how fast the pools drift
    uint n, seed;
};

kernel void birth(texture2d<float, access::write> matter [[texture(0)]], texture2d<uint, access::write> ident [[texture(1)]],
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
    matter.write(float4(a, r.total * 0.5), id);
    ident.write(uint4(on > 0 ? 1 + t.y * across + t.x : 0), id);
}

kernel void founders(device Genome* g [[buffer(0)]], constant Rules& r [[buffer(1)]], uint i [[thread_position_in_grid]]) {
    Dice d(i, r.seed * 7919 + 13);
    device Genome& x = g[i];
    for (int h = 0; h < HIDDEN; h++) {
        for (int j = 0; j < IN; j++) {
            float4 keep = float4(d.uniform(), d.uniform(), d.uniform(), d.uniform());
            x.w1[h][j] = d.normal4() * float4(1, 1, 1, 0.5) * step(0.45, keep) * r.scale;
        }
        x.bias[h] = d.normal() * 1.4;
        x.w2[h] = float4(d.normal3(), 0);
    }
    float3 m = float3(d.uniform(), d.uniform(), d.uniform()) + 0.15;
    x.make = float4(m / dot(m, 1.0), d.uniform() * 2);
    x.appetite = d.normal() * 0.5;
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

// 1. Each speck reads its surroundings at four scales and moves up the slope of its own network's output: the chain rule run
//    forward along x and y, so the network is asked where its score rises, not merely what it is.
kernel void think(texture2d<float> matter [[texture(0)]], texture2d<uint> ident [[texture(1)]],
                  texture2d<float> s0 [[texture(2)]], texture2d<float> s1 [[texture(3)]], texture2d<float> s2 [[texture(4)]], texture2d<float> s3 [[texture(5)]],
                  texture2d<float, access::write> vx [[texture(6)]], texture2d<float, access::write> vy [[texture(7)]],
                  const device Genome* g [[buffer(0)]], constant Rules& r [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    uint who = ident.read(id).r;
    float4 a = matter.read(id);
    float m = dot(a.xyz, 1.0);
    if (who == 0 || m < 1e-4) { vx.write(0, id); vy.write(0, id); return; }
    float2 n = float2(matter.get_width(), matter.get_height()), uv = (float2(id) + 0.5) / n, e = 1 / n;
    Sense s[IN] = { sense(s0, uv, e), sense(s1, uv, e), sense(s2, uv, e), sense(s3, uv, e) };
    const device Genome& x = g[who];
    float3 ux = 0, uy = 0;
    for (int h = 0; h < HIDDEN; h++) {
        float z = x.bias[h], zx = 0, zy = 0;
        for (int j = 0; j < IN; j++) { float4 w = x.w1[h][j]; z += dot(w, s[j].p); zx += dot(w, s[j].dx); zy += dot(w, s[j].dy); }
        float d = -z * exp(-0.5 * z * z);
        ux += x.w2[h].xyz * d * zx;
        uy += x.w2[h].xyz * d * zy;
    }
    // Crowding: past the limit the slope of the total density takes over.
    float crowd = saturate(pow(dot(s[0].p.xyz, 1.0), 2.0) / (r.limit * r.limit));
    float pull = r.pull * r.sigma / 1.6, push = r.push * r.sigma / 1.6;
    float3 fx = ux * pull * (1 - crowd) - push * crowd * dot(s[0].dx.xyz, 1.0);
    float3 fy = uy * pull * (1 - crowd) - push * crowd * dot(s[0].dy.xyz, 1.0);
    float3 l = sqrt(fx * fx + fy * fy) + 1e-6, k = min(1.0, r.most / l);
    vx.write(float4(fx * k, 0), id);
    vy.write(float4(fy * k, 0), id);
}

// 2 and 3. Matter lands spread over a box about where it was heading (reintegration tracking: exact in the total), one arrival
// gives the place its genome, then it feeds and dissolves.
kernel void flow(texture2d<float> matter [[texture(0)]], texture2d<uint> ident [[texture(1)]],
                 texture2d<float> vx [[texture(2)]], texture2d<float> vy [[texture(3)]],
                 texture2d<float, access::write> outMatter [[texture(4)]], texture2d<uint, access::write> outIdent [[texture(5)]],
                 const device Genome* g [[buffer(0)]], constant Rules& r [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    int2 n = int2(matter.get_width(), matter.get_height()), c = int2(id);
    float3 a = 0;
    float best = INFINITY;
    uint who = 0;
    float s = r.spread, area = 1 / (4 * s * s);
    for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) {
        uint2 q = uint2((c + int2(x, y) + n) % n);
        uint from = ident.read(q).r;
        if (from == 0) continue;
        float3 dx = float(x) + vx.read(q).xyz, dy = float(y) + vy.read(q).xyz;
        float3 ox = max(0.0, min(dx + s, 0.5) - max(dx - s, -0.5)), oy = max(0.0, min(dy + s, 0.5) - max(dy - s, -0.5));
        float3 in = matter.read(q).xyz * ox * oy * area;
        float m = dot(in, 1.0);
        if (m <= 0) continue;
        a += in;
        // The first of exponential arrivals, at rate m cubed: nearly always the largest, so strains meet at a clean front.
        float t = -log(max(rand3(uint3(id, r.n * 25 + uint((y + 2) * 5 + x + 2))).x, 1e-7)) / (m * m * m + 1e-20);
        if (t < best) { best = t; who = from; }
    }
    float b = matter.read(id).w;
    b += r.broth * (matter.read(uint2((c + int2(1, 0)) % n)).w + matter.read(uint2((c + int2(-1, 0) + n) % n)).w
                    + matter.read(uint2((c + int2(0, 1)) % n)).w + matter.read(uint2((c + int2(0, -1) + n) % n)).w - 4 * b);
    // Three slow waves cross to make the pools; whole numbers of them fit the wrapping world.
    float2 u = float2(id) / float2(n);
    float t = float(r.n) * r.current, w = 6.2831853;
    float pool = sin(w * (2 * u.x + u.y) - 3 * t) + sin(w * (u.y * 2 - u.x) + 2 * t) + sin(w * (3 * u.x - u.y) + 1.3 * t);
    b += r.feed * max(1 + r.season * pool * 0.55, 0.0);
    float m = dot(a, 1.0);
    if (who != 0) {
        // A big appetite wins where broth is plentiful and starves where it is not.
        float hunger = exp(g[who].appetite);
        float fed = min(b * 0.5, r.eat * hunger * m * b / (b + r.half_));
        float3 gone = a * min(0.5, r.die * (0.4 + 0.6 * hunger * hunger + r.thin * exp(-m / r.thinAt)));
        a += fed * g[who].make.xyz - gone;
        b += r.keep * dot(gone, 1.0) - fed;
        m = dot(a, 1.0);
    }
    if (m < 2e-3) { b += m; a = 0; who = 0; }
    outMatter.write(float4(a, b), id);
    outIdent.write(uint4(who), id);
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
// 4. One imperfect copy at a random place, if there is matter there.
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
        x.w2[h].xyz += d.normal3() * r.mutation;
        x.bias[h] += d.normal() * r.mutation;
    }
    float3 m = max(x.make.xyz + d.normal3() * r.mutation * 0.3, 0.02);
    x.make = float4(m / dot(m, 1.0), x.make.w + d.normal() * r.hue);
    x.appetite = clamp(x.appetite + d.normal() * r.mutation * 0.6, -2.5, 2.5);
}
kernel void stamp(texture2d<uint, access::read_write> ident [[texture(0)]], const device Slip& s [[buffer(0)]], constant Rules& r [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    if (s.parent == 0) return;
    int R = int(ceil(r.radius));
    int2 o = int2(id) - R, n = int2(ident.get_width(), ident.get_height());
    if (length(float2(o)) > r.radius) return;
    uint2 q = uint2((int2(s.at) + o + n) % n);
    if (ident.read(q).r == s.parent) ident.write(uint4(s.child), q);
}

// For the picture only. Matter, and the lineage that holds most of it round each place, so that lineages sharing a body meet at
// a clean edge instead of a blend. tone: x the colour gene, y whether there is any matter near.
kernel void show(texture2d<float> matter [[texture(0)]], texture2d<uint> ident [[texture(1)]],
                 texture2d<float, access::write> body [[texture(2)]], texture2d<float, access::write> tone [[texture(3)]],
                 const device Genome* g [[buffer(0)]], constant Rules& r [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    int2 n = int2(matter.get_width(), matter.get_height()), c = int2(id);
    float4 a = matter.read(id);
    body.write(float4(dot(a.xyz, 1.0), a.y, 0, a.w), id);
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
    tone.write(float4(tint, k > 0 ? 1 : 0, 0, 0), id);
}

// The shared line drawing, in one flat colour a lineage.
kernel void flat(texture2d<float> body [[texture(0)]], texture2d<float> tone [[texture(1)]],
                 texture2d<float, access::write> out [[texture(2)]], constant View& v [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / v.out, at = v.center + (uv - 0.5) * v.span;
    Drawing d = draw(body, v, at);
    if (d.fill + d.edge + d.heart <= 0) { out.write(float4(0, 0, 0, 1), id); return; }
    // The lineage with the most of the four nearest places, by nearness.
    float2 p = at - 0.5, i = floor(p), f = p - i;
    int2 n = int2(v.grid);
    float2 t[4];
    float w[4] = { (1 - f.x) * (1 - f.y), f.x * (1 - f.y), (1 - f.x) * f.y, f.x * f.y };
    for (int k = 0; k < 4; k++) { t[k] = tone.read(uint2(((int2(i) + int2(k & 1, k >> 1)) % n + n) % n)).xy; w[k] *= t[k].y; }
    float best = -1, tint = 0;
    for (int k = 0; k < 4; k++) {
        float sum = 0;
        for (int j = 0; j < 4; j++) sum += abs(t[k].x - t[j].x) < 0.05 ? w[j] : 0;
        if (sum > best) { best = sum; tint = t[k].x; }
    }
    out.write(float4(encode(paint(d, lineageColor(tint), v)), 1), id);
}
