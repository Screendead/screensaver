// Primordial soup. A fixed number of molecules drift in black water. Each living one carries a strain's genome. Rules:
//   1. living molecules push each other off at close range and pull a little further out, as strongly as one role's genes say
//      it is drawn to the other's; each has only so many bonds to share out, and the pull need not be returned, so a cluster can drive itself along
//   2. each has a badge, a point on a colour wheel. Near badges hold as kin, others count as strangers, and a badge can digest
//      those a quarter turn ahead of it: a digested molecule is rebuilt as its eater's strain
//   3. living molecules leak a scent that spreads and fades. Each role climbs or shuns the scents of the crowd, of prey and of
//      free matter as its genes say, and pushes along with, or against, the way its kin around it are already moving
//   4. a free molecule touching a living one may be taken up as a copy, but not where the crowd's scent is thick, its own
//      kind's above all; living ones break down, sooner when alone, when they live fast or too slowly to mend, and what is left
//      of them is no use to anyone for a while
//   5. a copy is now and then imperfect
// Lengths are in world units (600 across), rates per tick of a sixtieth of a second.

constant int ROLES = 5;
struct Molecule {
    float2 at, v, seen;           // seen: where it is drawn, trailing its thermal tremble by a few ticks
    half4 show;                   // colour and size as drawn, which follow the truth slowly so that nothing pops
    ushort strain, role;
    half badge, rest;             // rest: seconds until a broken-down molecule is of use again
    half size, near, shine;
    ushort id;                    // its own for good, so that a neighbourhood can always be listed in one order
};
struct Strain {
    float pull[ROLES][ROLES];
    float strange[ROLES], shy[ROLES], nose[ROLES], hunger[ROLES], drive[ROLES];
    float size[ROLES], make[ROLES], shine[ROLES];
    float badge, haste, bite, spare;
};
struct Laws {
    float2 world;
    float reach, core, push, pull, drag, stir, heat, wander;
    float touch, take, die, lone, rest, digest, eat, spark;
    float shy, nose, hunger, leak, spread, fade;
    float mutation, hue, slip, top, room, drive, own, fang, bonds, settle;
    int cellsX, cellsY;
    uint count, n, seed, slots;
};

static inline uint cellOf(float2 p, constant Laws& l) {
    int2 n = int2(l.cellsX, l.cellsY), c = clamp(int2(p / l.world * float2(n)), int2(0), n - 1);
    return uint(c.y * n.x + c.x);
}
static inline float2 apart(float2 o, constant Laws& l) { return o - l.world * round(o / l.world); }

static inline void invent(device Strain& x, thread Dice& d) {
    for (int a = 0; a < ROLES; a++) {
        for (int b = 0; b < ROLES; b++) x.pull[a][b] = 1 + 0.55 * d.normal() + (a == b ? 0.15 : 0.0);
        x.strange[a] = 0.4 * d.normal() - 0.25;
        x.shy[a] = 1 + 0.5 * d.normal();
        x.nose[a] = 0.5 * d.normal();
        x.hunger[a] = 0.5 * d.normal();
        x.drive[a] = 0.4 + 0.5 * d.normal();
        x.size[a] = exp(0.18 * d.normal());
        x.make[a] = 1.1 * d.normal();
        x.shine[a] = d.normal() - 0.4;
    }
    x.badge = d.uniform();
    x.haste = 0.4 + 0.25 * d.normal();
    x.bite = 0.25 * d.normal();
    x.spare = 0;
}

kernel void seedStrains(device Strain* s [[buffer(0)]], constant Laws& l [[buffer(1)]], uint i [[thread_position_in_grid]]) {
    Dice d(i, l.seed * 7919 + 3);
    invent(s[i], d);
}

static inline void become(thread Molecule& a, uint strain, uint role, const device Strain* s) {
    a.strain = ushort(strain); a.role = ushort(role);
    a.badge = half(s[strain].badge); a.size = half(clamp(s[strain].size[role], 0.7, 1.5));
}
static inline uint recipe(const device Strain& x, float u) {
    float sum = 0;
    for (int k = 0; k < ROLES; k++) sum += exp(x.make[k]);
    u *= sum;
    for (int k = 0; k < ROLES; k++) { float w = exp(x.make[k]); if (u < w) return uint(k); u -= w; }
    return ROLES - 1;
}

// The founders: a drop of one random strain here and there in free matter.
kernel void seedSoup(device Molecule* m [[buffer(0)]], const device Strain* s [[buffer(1)]], constant Laws& l [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    Dice d(i, l.seed * 104729 + 1);
    Molecule x = {};
    x.id = ushort(i);
    x.at = x.seen = float2(d.uniform(), d.uniform()) * l.world;
    int2 n = int2(l.world / 110), t = int2(x.at / l.world * float2(n));
    for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) {
        int2 q = t + int2(b, a), w = (q + n) % n;
        float3 r = rand3(uint3(uint2(w), l.seed)), k = rand3(uint3(uint2(w), l.seed + 999));
        uint strain = 1 + uint(w.y * n.x + w.x) % (l.slots - 1);
        if (k.x < 0.75 && length(apart((float2(q) + r.xy) * l.world / float2(n) - x.at, l)) < 16 + 26 * r.z)
            become(x, strain, recipe(s[strain], d.uniform()), s);
    }
    m[i] = x;
}

// A counting sort by cell, so neighbours sit together in memory.
kernel void tally(const device Molecule* m [[buffer(0)]], device atomic_uint* n [[buffer(1)]], constant Laws& l [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    atomic_fetch_add_explicit(&n[cellOf(m[i].at, l)], 1, memory_order_relaxed);
}
kernel void offsets(device uint* n [[buffer(0)]], device uint* start [[buffer(1)]], constant Laws& l [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    uint sum = 0, cells = uint(l.cellsX * l.cellsY);
    for (uint c = 0; c < cells; c++) { start[c] = sum; sum += n[c]; n[c] = start[c]; }
    start[cells] = sum;
}
kernel void place(const device Molecule* m [[buffer(0)]], device Molecule* out [[buffer(1)]], device atomic_uint* n [[buffer(2)]], constant Laws& l [[buffer(3)]], uint i [[thread_position_in_grid]]) {
    out[atomic_fetch_add_explicit(&n[cellOf(m[i].at, l)], 1, memory_order_relaxed)] = m[i];
}

// Molecules land in a cell in whatever order the GPU ran; forces add up differently in another order, and a living world magnifies
// that. Listed by id, a seed grows the same world every time.
kernel void order(device Molecule* m [[buffer(0)]], const device uint* start [[buffer(1)]], uint cell [[thread_position_in_grid]]) {
    for (uint i = start[cell] + 1; i < start[cell + 1]; i++) {
        Molecule a = m[i];
        uint j = i;
        for (; j > start[cell] && m[j - 1].id > a.id; j--) m[j] = m[j - 1];
        m[j] = a;
    }
}

kernel void interact(const device Molecule* m [[buffer(0)]], device Molecule* out [[buffer(1)]], const device uint* start [[buffer(2)]],
                     const device Strain* s [[buffer(3)]], constant Laws& l [[buffer(4)]], texture2d<float> scent [[texture(0)]], uint i [[thread_position_in_grid]]) {
    Molecule a = m[i];
    Dice d(i + l.n * l.count, l.seed + 77);
    const bool alive = a.strain != 0;
    const device Strain& me = s[a.strain];
    const int2 n = int2(l.cellsX, l.cellsY), c = int2(a.at / l.world * float2(n));
    const float pull = l.pull * min(1.0, l.bonds / max(float(a.near), 1.0));
    const float far = alive ? l.reach : l.touch;
    float2 f = 0, flow = 0;
    float kin = 0, weight = 1e-4, best = 1e9, threat = 0, worst = 0;
    uint donor = 0, eater = 0;
    if (alive || a.rest <= 0) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        int2 q = (c + int2(x, y) + n) % n;
        uint k = uint(q.y * n.x + q.x);
        for (uint j = start[k]; j < start[k + 1]; j++) {
            if (m[j].strain == 0 || j == i) continue;
            float2 o = apart(m[j].at - a.at, l);
            float r2 = dot(o, o);
            if (r2 >= far * far || r2 < 1e-8) continue;
            float r = sqrt(r2);
            if (!alive) { if (r < best) { best = r; donor = m[j].strain; } continue; }
            float turn = float(m[j].badge) - float(a.badge); turn -= round(turn);
            float same = 1 - smoothstep(0.07, 0.15, abs(turn));
            float core = l.core * 0.5 * float(a.size + m[j].size);
            float g;
            if (r < core) g = -l.push * (1 - r / core);
            else {
                float t = (r - core) / (l.reach - core);
                g = pull * 4 * t * (1 - t) * mix(clamp(me.strange[a.role], -1.0, 1.0), clamp(me.pull[a.role][m[j].role], -1.0, 2.0), same);
            }
            f += o / r * g;
            float w = (1 - r / l.reach) * same;
            flow += m[j].v * w; weight += w; kin += same;
            float prey = smoothstep(0.5, 0.9, sin(-6.2831853 * turn));
            if (r < l.touch && prey > 0) {
                float b = prey * exp(s[m[j].strain].bite);
                threat += b;
                if (b > worst) { worst = b; eater = m[j].strain; }
            }
        }
    }
    if (alive) {
        float2 at = a.at / l.world, e = 1.5 / float2(scent.get_width(), scent.get_height());
        float4 sx = scent.sample(wrap, at + float2(e.x, 0)) - scent.sample(wrap, at - float2(e.x, 0));
        float4 sy = scent.sample(wrap, at + float2(0, e.y)) - scent.sample(wrap, at - float2(0, e.y));
        float th = 6.2831853 * float(a.badge);
        float2 crowd = float2(sx.r, sy.r), food = float2(sx.a, sy.a);
        float2 prey = float2(sx.b, sy.b) * cos(th) - float2(sx.g, sy.g) * sin(th);
        f += -crowd * l.shy * me.shy[a.role] + prey * l.nose * me.nose[a.role] + food * l.hunger * me.hunger[a.role];
        flow /= weight;
        f += l.drive * me.drive[a.role] * flow / (length(flow) + 0.03);
        f += float2(d.normal(), d.normal()) * l.heat;
        a.v = mix(a.v, flow, l.stir * weight / (weight + 0.5)) * l.drag + f;
        a.v *= min(1.0, l.top / max(length(a.v), 1e-6));
    } else a.v = float2(d.normal(), d.normal()) * l.wander;
    a.at += a.v;
    a.at -= l.world * floor(a.at / l.world);
    a.seen += apart(a.at - a.seen, l) * (alive || a.show.a > 0.03h ? l.settle : 1.0);
    a.seen -= l.world * floor(a.seen / l.world);
    a.near = half(kin);

    const float u = d.uniform();
    if (!alive) {
        a.rest = max(a.rest - half(1.0 / 60), 0.0h);
        if (donor != 0) {
            float4 w = scent.sample(wrap, a.at / l.world);
            float th = 6.2831853 * s[donor].badge, foul = w.r + l.own * (w.g * cos(th) + w.b * sin(th));
            if (u < l.take * exp(s[donor].haste) / (1 + exp((foul - l.room) / 0.03))) become(a, donor, recipe(s[donor], d.uniform()), s);
        }
    } else if (eater != 0 && u < l.eat * threat / (1 + kin * 0.1)) {
        if (d.uniform() < l.digest) become(a, eater, recipe(s[eater], d.uniform()), s);
        else { a.strain = 0; a.rest = half(l.rest); }
    } else if (d.uniform() < l.die * (exp(1.6 * me.haste) + 0.15 * exp(-2 * me.haste)) * (1 + l.fang * exp(me.bite)) / (1 + l.fang) * (1 + l.lone * exp(-kin / 8))) {
        a.strain = 0; a.rest = half(l.rest * (0.5 + d.uniform()));
    }
    if (a.strain != 0) {
        half shine = half(1 / (1 + exp(-4 * s[a.strain].shine[a.role]))), k = a.show.a < 0.03h ? 1.0h : 0.03h;
        a.show.rgb = mix(a.show.rgb, half3(lineageColor(2 * float(a.badge))), k);
        a.shine = mix(a.shine, shine, k);
        a.show.a = mix(a.show.a, 1.0h, 0.025h);
    } else a.show.a *= 0.965h;
    out[i] = a;
}

// The scents: r the crowd, 1 deep inside a wide sheet of tissue, gb its badges as a sum of points on the wheel, a free matter.
struct Puff { float4 at [[position]]; float size [[point_size]]; float4 what [[flat]]; };
vertex Puff puffVertex(const device Molecule* m [[buffer(0)]], constant Laws& l [[buffer(1)]], uint i [[vertex_id]]) {
    float2 p = m[i].at / l.world * 2 - 1;
    float th = 6.2831853 * float(m[i].badge);
    Puff o;
    o.at = float4(p.x, -p.y, 0, 1);
    o.size = 1;
    o.what = (m[i].strain != 0 ? float4(1, cos(th), sin(th), 0) : float4(0, 0, 0, m[i].rest <= 0 ? 1 : 0)) * l.leak;
    return o;
}
fragment float4 puffFragment(Puff in [[stage_in]]) { return in.what; }
kernel void spread(texture2d<float> a [[texture(0)]], texture2d<float, access::write> b [[texture(1)]], constant Laws& l [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    int2 n = int2(a.get_width(), a.get_height()), p = int2(id);
    float4 c = a.read(id), side = 0, corner = 0;
    for (int k = 0; k < 4; k++) {
        int2 o = k == 0 ? int2(1, 0) : k == 1 ? int2(-1, 0) : k == 2 ? int2(0, 1) : int2(0, -1);
        side += a.read(uint2((p + o + n) % n));
        corner += a.read(uint2((p + int2(o.x - o.y, o.x + o.y) + n) % n));
    }
    b.write((c + l.spread * (side * 4 + corner - 20 * c) / 6) * (1 - l.fade), id);
}

// The strains still alive, and so which genome slots are free.
kernel void strainCount(const device Molecule* m [[buffer(0)]], device atomic_uint* n [[buffer(1)]], uint i [[thread_position_in_grid]]) {
    atomic_fetch_add_explicit(&n[m[i].strain], 1, memory_order_relaxed);
}
kernel void strainFree(device uint* n [[buffer(0)]], device uint* freed [[buffer(1)]], constant Laws& l [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    uint k = 0;
    for (uint s = 1; s < l.slots; s++) if (n[s] == 0) freed[1 + k++] = s;
    freed[0] = k;
}
// One molecule in the soup miscopies its genome; those of its strain close by take the new one. Now and then free matter
// falls together into a strain of its own.
struct Copy { float2 at; uint parent, child; };
kernel void miscopy(const device Molecule* m [[buffer(0)]], device Strain* s [[buffer(1)]], device uint* freed [[buffer(2)]], device Copy& c [[buffer(3)]], constant Laws& l [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    Dice d(l.n, l.seed * 31 + 5);
    uint k = min(uint(d.uniform() * l.count), l.count - 1);
    c.child = 0;
    uint from = m[k].strain;
    if (freed[0] == 0 || (from == 0 ? d.uniform() > l.spark : m[k].near < 6)) return;
    uint to = freed[freed[0]--];
    c = { m[k].at, from, to };
    device Strain& x = s[to];
    if (from == 0) { invent(x, d); return; }
    x = s[from];
    for (int a = 0; a < ROLES; a++) {
        for (int b = 0; b < ROLES; b++) x.pull[a][b] += d.normal() * l.mutation;
        x.strange[a] += d.normal() * l.mutation;
        x.shy[a] += d.normal() * l.mutation;
        x.nose[a] += d.normal() * l.mutation;
        x.hunger[a] += d.normal() * l.mutation;
        x.drive[a] += d.normal() * l.mutation;
        x.size[a] *= exp(d.normal() * l.mutation * 0.3);
        x.make[a] += d.normal() * l.mutation;
        x.shine[a] += d.normal() * l.mutation;
    }
    x.haste += d.normal() * l.mutation;
    x.bite += d.normal() * l.mutation;
    x.badge = fract(x.badge + d.normal() * l.hue);
}
kernel void adopt(device Molecule* m [[buffer(0)]], const device Copy& c [[buffer(1)]], const device Strain* s [[buffer(2)]], constant Laws& l [[buffer(3)]], uint i [[thread_position_in_grid]]) {
    if (c.child == 0 || m[i].strain != c.parent || length(apart(m[i].at - c.at, l)) > l.slip) return;
    Molecule a = m[i];
    become(a, c.child, c.parent != 0 ? uint(a.role) : recipe(s[c.child], rand3(uint3(i, l.n, 9)).x), s);
    m[i] = a;
}

// The maps. body: r thickness and g its shining part, each molecule spread wide enough to meet its neighbours; b shine x bead.
// pigment: rgb colour x bead, a bead, where a bead is the molecule itself, narrower than the gap to the next.
struct Dot { float4 at [[position]]; float size [[point_size]]; float4 pigment [[flat]]; float2 body [[flat]]; };
vertex Dot dotVertex(const device Molecule* m [[buffer(0)]], constant Laws& l [[buffer(1)]], constant float2& look [[buffer(2)]], uint i [[vertex_id]]) {
    Molecule a = m[i];
    Dot o;
    float2 p = a.seen / l.world * 2 - 1;
    float k = a.show.a > 0.01h ? float(a.show.a) : 0;
    o.at = float4(p.x, -p.y, k > 0 ? 0 : -9, 1);
    o.size = look.x * float(a.size);
    o.body = float2(k * look.y, float(a.shine));
    o.pigment = float4(float3(a.show.rgb), 1) * k;
    return o;
}
struct Maps { float4 body [[color(0)]]; float4 pigment [[color(1)]]; };
fragment Maps dotFragment(Dot in [[stage_in]], float2 p [[point_coord]]) {
    float2 q = p * 2 - 1;
    float r2 = dot(q, q), wide = max(1 - r2, 0.0), bead = max(1 - 11 * r2, 0.0);
    wide *= wide; bead *= bead;
    return { float4(in.body.x * wide * float2(1, 1.15 * in.body.y), in.pigment.a * bead * in.body.y, 0), in.pigment * bead };
}

// Flat line art on black: one thin line where the thickness of matter crosses a level, one in the neon across the wheel where
// its shining part does, and each molecule a small faint flat dot. No light, shading or glow.
constant float BEAD = 0.45, SOFT = 2;
static inline float3 saturated(float3 c) {
    float low = min(c.r, min(c.g, c.b)), high = max(c.r, max(c.g, c.b));
    c = (c - low) / max(high - low, 1e-4);
    c.g += 0.2 * c.b * pow(1 - c.r, 3) * (1 - c.g);   // pure blue is too dark for a thin line on black
    return c;
}
kernel void drawSoup(texture2d<float> body [[texture(0)]], texture2d<float> pigment [[texture(1)]],
                    texture2d<float, access::write> out [[texture(2)]], constant View& v [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 w = (v.center + ((float2(id) + 0.5) / v.out - 0.5) * v.span) / v.grid, e = 0.5 / v.grid, E = 2 / v.grid;
    float perPixel = v.span.x / v.out.x;
    float4 b = cubic(body, wrap, w, SOFT), stain = cubic(pigment, wrap, w, 2);
    float2 dx = (cubic(body, wrap, w + float2(E.x, 0), SOFT).rg - cubic(body, wrap, w - float2(E.x, 0), SOFT).rg) * perPixel * 0.25;
    float2 dy = (cubic(body, wrap, w + float2(0, E.y), SOFT).rg - cubic(body, wrap, w - float2(0, E.y), SOFT).rg) * perPixel * 0.25;
    float4 p = cubic(pigment, wrap, w);
    float2 g = float2(cubic(pigment, wrap, w + float2(e.x, 0)).a - cubic(pigment, wrap, w - float2(e.x, 0)).a,
                      cubic(pigment, wrap, w + float2(0, e.y)).a - cubic(pigment, wrap, w - float2(0, e.y)).a) * perPixel;
    // A stray molecule or two hovers at the line's level and would blink, so a line needs matter around it.
    float company = smoothstep(0.12, 0.28, cubic(body, wrap, w, 4).r);
    float shine = cubic(body, wrap, w).b / max(p.a, 1e-3);

    float3 skin = saturated(stain.rgb), heart = saturated(1 - skin);
    Contour edge = contour(b.r, float2(dx.r, dy.r), v.skin, v.line), core = contour(b.g, float2(dx.g, dy.g), v.core, v.line);
    // Against the local crowding, so that packed molecules stay separate dots.
    float dot = contour(p.a, g, max(BEAD, stain.a + min(0.45 * stain.a, 0.06)), v.line).inside * edge.inside;
    edge.line *= company; edge.inside *= company; dot *= company;
    core.line *= edge.inside; core.inside *= edge.inside;

    float3 c = mix(skin * edge.inside, heart * 2, core.inside) * v.fill;
    c = mix(c, mix(skin, heart, step(0.5, shine)), dot * 0.4);
    c = mix(c, heart, core.line);
    c = mix(c, skin, edge.line);
    out.write(float4(v.encoded ? linearToSRGB(c * v.fade) : c * v.fade, 1), id);
}

// The world in small for the operator (Survey.metal): the soup's maps hold colours where the other cultures' hold genes.
kernel void surveySoup(texture2d<float> body [[texture(0)]], texture2d<float> pigment [[texture(1)]], texture2d<float> scent [[texture(2)]],
                       device uchar4* out [[buffer(0)]], uint2 id [[thread_position_in_grid]], uint2 size [[threads_per_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(size);
    float4 b = body.sample(wrap, uv, level(2));
    float3 c = pigment.sample(wrap, uv, level(2)).rgb;
    float2 hue = float2(c.r - 0.5 * (c.g + c.b), 0.866 * (c.g - c.b));
    hue /= max(length(hue), 1e-4);
    uint i = (id.y * size.x + id.x) * 2;
    out[i] = uchar4(saturate(float4(b.r / 2, b.g / 2, 0, scent.sample(wrap, uv).a)) * 255 + 0.5);
    out[i + 1] = uchar4(float4((hue * 0.5 + 0.5) * 255 + 0.5, 0, 0));
}
