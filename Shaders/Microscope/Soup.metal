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
    half4 show;                   // badge as a direction, shine and presence as drawn, which follow the truth slowly so that nothing
                                  // pops; the badge is the mean of the kin around it, so that a body has one colour
    ushort strain, role;
    half badge, rest;             // rest: seconds until a broken-down molecule is of use again
    half size, near;
    ushort id;                    // its own for good, so that a neighbourhood can always be listed in one order
    half heat;                    // 1 when it has just come to life or changed hands, and soon over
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
    float mutation, hue, slip, top, room, drive, own, fang, bonds, settle, cool;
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
    a.heat = 1;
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
        int2 q = t + int2(b, a), w = int2(onto(q, n));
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
    float2 f = 0, flow = 0, shade = 0;
    float kin = 0, weight = 1e-4, best = 1e9, threat = 0, worst = 0;
    uint donor = 0, eater = 0;
    if (alive || a.rest <= 0) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        int2 q = int2(onto(c + int2(x, y), n));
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
            shade += same * float2(m[j].show.xy);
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
    // A free one is drawn far behind its tremble, and catches up as it comes to life, not at a dart.
    a.seen += apart(a.at - a.seen, l) * l.settle * (alive ? 0.1 + 0.9 * float(a.show.a * a.show.a) : 0.1);
    a.seen -= l.world * floor(a.seen / l.world);
    a.near = half(kin);
    a.heat *= half(l.cool);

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
        shade += 0.4 * float2(cos(6.2831853 * float(a.badge)), sin(6.2831853 * float(a.badge)));
        const half3 is = half3(float3(shade / max(length(shade), 1e-3), 1 / (1 + exp(-4 * s[a.strain].shine[a.role]))));
        a.show.xyz = mix(a.show.xyz, is, a.show.a < 0.03h ? 1.0h : half3(0.09h, 0.09h, 0.03h));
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
        side += a.read(onto(p + o, n));
        corner += a.read(onto(p + int2(o.x - o.y, o.x + o.y), n));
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

// The culture as a picture's fields (View in Common.metal), each molecule spread wide enough to meet its neighbours. body: r
// thickness, g its shining part. shade: xy the thickness as directions of colour, z free matter. nearest: the nearest molecule's
// colour gene, under a whole number that is larger the nearer it is, so that the largest wins.
struct Dot { float4 at [[position]]; float size [[point_size]]; float2 body [[flat]]; float3 shade [[flat]]; float2 gene [[flat]]; };
vertex Dot dotVertex(const device Molecule* m [[buffer(0)]], constant Laws& l [[buffer(1)]], constant float2& look [[buffer(2)]], uint i [[vertex_id]]) {
    const Molecule a = m[i];
    const float2 p = a.seen / l.world * 2 - 1, way = normalize(float2(a.show.xy) + float2(1e-4, 0));
    const float k = a.show.a > 0.01h ? float(a.show.a) : 0;
    return { float4(p.x, -p.y, 0, 1), look.x * (k > 0 ? float(a.size) : 1.0), k * look.y * float2(1, 1.15 * float(a.show.z)),
             float3(k * look.y * way, a.strain == 0 && a.rest <= 0 ? 0.3 * look.y : 0), float2(0.999 * fract(atan2(way.y, way.x) / 6.2831853), 1000 * k) };
}
struct Maps { float4 body [[color(0)]]; float4 shade [[color(1)]]; float nearest [[color(2)]]; };
fragment Maps dotFragment(Dot in [[stage_in]], float2 p [[point_coord]]) {
    const float near = max(1 - length_squared(p * 2 - 1), 0.0), nearer = floor(in.gene.y * near);
    return { float4(in.body, 0, 0) * near * near, float4(in.shade, 0) * near * near, nearer > 0 ? nearer + in.gene.x : 0 };
}
// Each place goes to one of the families whose molecules are nearest there or next to it, and is held by as much as that one
// outweighs the next: that passes through nothing as a place changes hands, where the nearest molecule changes at a stroke.
kernel void showSoup(texture2d<float> body [[texture(0)]], texture2d<float> shade [[texture(1)]], texture2d<float> nearest [[texture(2)]],
                     texture2d<float, access::write> tone [[texture(3)]], uint2 id [[thread_position_in_grid]]) {
    const int2 n = int2(body.get_width(), body.get_height());
    const float3 here = shade.read(id).xyz;
    float genes[9], gene = -1, best = -INFINITY, held = body.read(id).r;
    for (int i = 0; i < 9; i++) {
        const float c = nearest.read(onto(int2(id) + int2(i % 3, i / 3) - 1, n)).r;
        genes[i] = c > 0 ? 2 * fract(c) : -1;
        const float d = dot(here.xy, float2(cospi(genes[i]), sinpi(genes[i])));
        if (genes[i] >= 0 && d > best) { best = d; gene = genes[i]; }
    }
    const float2 way = float2(cospi(gene), sinpi(gene));
    for (int i = 0; i < 9; i++) {
        if (genes[i] < 0 || kin(turn(gene, genes[i])) > 0.8) continue;
        const float2 other = float2(cospi(genes[i]), sinpi(genes[i]));
        held = min(held, dot(here.xy, way - other) / max(1 - dot(way, other), 1e-3));
    }
    tone.write(float4(gene, max(held, 0.0), here.z, 0), id);
}

// Each molecule is a speck: a living one in its family's colour, or the one across the wheel if it shines, burning far brighter than
// white just after it has come to life or been taken by another strain; a fifth of the free ones as grains of broth.
struct Glow { float rest, shine; };
vertex Speck moleculeVertex(texture2d<float> tone [[texture(0)]], const device Molecule* m [[buffer(0)]], constant Laws& l [[buffer(1)]],
                            constant View& v [[buffer(2)]], constant Glow& g [[buffer(3)]], uint i [[vertex_id]]) {
    const Molecule a = m[i];
    const float2 at = a.seen / l.world;
    if (a.show.a > 0.03h) {
        // Larger the closer the view, but not as fast as the gaps between them.
        const float size = 0.45 * sqrt(v.line * v.out.x / v.span.x * v.grid.x / l.world.x) * float(a.size) * sqrt(float(a.show.a));
        const float3 skin = lineageColor(tone.read(uint2(at * float2(tone.get_width(), tone.get_height()))).x);
        const bool shines = a.show.z > 0.5h;
        const float light = mix(shines ? g.shine : g.rest, BRIGHTEST, a.strain != 0 ? smoothstep(0.1, 0.8, float(a.heat)) : 0);
        return speck(at * v.grid, size, (shines ? counterstain(skin) : skin) * light, v);
    }
    return speck(at * v.grid, a.id % 5 == 0 && a.rest <= 0 ? 0.7 * v.line : 0, BROTH * v.food, v);
}
