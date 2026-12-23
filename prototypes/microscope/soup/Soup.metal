// Primordial soup. A fixed number of molecules drift in thick fluid. Each living one carries a strain's genome: how strongly
// each of its five roles is drawn to each other role, and to strangers. Rules:
//   1. every molecule pushes others off at close range, and pulls or shies away further out as its genes say; no force needs
//      an equal reaction, so a cluster can drive itself along
//   2. a free molecule touching a living one may be taken up as a copy of its strain
//   3. living molecules break down to free ones, sooner with few of their own kind about them
//   4. a copy is now and then imperfect

constant int ROLES = 5;
struct Molecule { float2 at; float2 v; uint strain; uint role; float age; float near; };
struct Strain { float pull[ROLES][ROLES]; float strange[ROLES]; float reach[ROLES]; float make[ROLES]; float hue; float spare[4]; };
struct Laws {
    float2 world;
    float reach, core;            // furthest any molecule feels another; where pushing off begins
    float push, force, drag, heat;
    float touch, take, die, lone; // uptake range and chance; breakdown rate, and extra when alone
    float crowd;                  // neighbours at which uptake stops
    float mutation, hue, slip;
    int2 cells;
    uint count, n, seed, slots;
};

static inline uint cellOf(float2 p, constant Laws& l) {
    int2 c = clamp(int2(p / l.world * float2(l.cells)), int2(0), l.cells - 1);
    return uint(c.y * l.cells.x + c.x);
}

kernel void seedStrains(device Strain* s [[buffer(0)]], constant Laws& l [[buffer(1)]], uint i [[thread_position_in_grid]]) {
    Dice d(i, l.seed * 7919 + 3);
    device Strain& x = s[i];
    for (int a = 0; a < ROLES; a++) {
        for (int b = 0; b < ROLES; b++) x.pull[a][b] = d.normal() * 0.6 + (a == b ? 0.35 : 0.0);
        x.strange[a] = d.normal() * 0.5 - 0.2;
        x.reach[a] = 0.45 + 0.55 * d.uniform();
        x.make[a] = d.uniform() + 0.05;
    }
    x.hue = d.uniform() * 2;
}

kernel void seedSoup(device Molecule* m [[buffer(0)]], constant Laws& l [[buffer(1)]], uint i [[thread_position_in_grid]]) {
    Dice d(i, l.seed * 104729 + 1);
    Molecule x = {};
    x.at = float2(d.uniform(), d.uniform()) * l.world;
    // Neighbourhoods start out as one strain each, of every role; half the soup is free.
    uint2 t = uint2(x.at / 72);
    x.strain = d.uniform() < 0.5 ? 1 + pcg3(uint3(t, l.seed)).x % 512 : 0;
    x.role = uint(d.uniform() * ROLES) % ROLES;
    x.age = d.uniform();
    m[i] = x;
}

// A counting sort by cell, so neighbours sit together in memory.
kernel void tally(const device Molecule* m [[buffer(0)]], device atomic_uint* n [[buffer(1)]], constant Laws& l [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    atomic_fetch_add_explicit(&n[cellOf(m[i].at, l)], 1, memory_order_relaxed);
}
kernel void offsets(device uint* n [[buffer(0)]], device uint* start [[buffer(1)]], constant Laws& l [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    uint sum = 0, cells = uint(l.cells.x * l.cells.y);
    for (uint c = 0; c < cells; c++) { start[c] = sum; sum += n[c]; n[c] = start[c]; }
    start[cells] = sum;
}
kernel void place(const device Molecule* m [[buffer(0)]], device Molecule* out [[buffer(1)]], device atomic_uint* n [[buffer(2)]], constant Laws& l [[buffer(3)]], uint i [[thread_position_in_grid]]) {
    out[atomic_fetch_add_explicit(&n[cellOf(m[i].at, l)], 1, memory_order_relaxed)] = m[i];
}

kernel void interact(const device Molecule* m [[buffer(0)]], device Molecule* out [[buffer(1)]], const device uint* start [[buffer(2)]],
                     const device Strain* s [[buffer(3)]], constant Laws& l [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    Molecule a = m[i];
    Dice d(i + l.n * l.count, l.seed + 77);
    int2 c = int2(a.at / l.world * float2(l.cells));
    float2 f = 0;
    float kin = 0, all = 0, best = 1e9;
    uint donor = 0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        int2 q = (c + int2(x, y) + l.cells) % l.cells;
        uint k = uint(q.y * l.cells.x + q.x);
        for (uint j = start[k]; j < start[k + 1]; j++) {
            if (j == i) continue;
            float2 o = m[j].at - a.at;
            o -= l.world * round(o / l.world);
            float r2 = dot(o, o);
            if (r2 >= l.reach * l.reach || r2 < 1e-8) continue;
            float r = sqrt(r2);
            uint who = m[j].strain;
            float g = 0;
            if (r < l.core) g = -l.push * (1 - r / l.core);
            else if (a.strain != 0 && who != 0) {
                float far = mix(l.core, l.reach, s[a.strain].reach[a.role]);
                float t = 1 - abs(2 * r - far - l.core) / (far - l.core);
                g = max(t, 0.0) * (who == a.strain ? s[a.strain].pull[a.role][m[j].role] : s[a.strain].strange[a.role]);
            }
            f += o / r * g;
            all += 1;
            if (who != 0 && who == a.strain) kin += 1;
            if (a.strain == 0 && who != 0 && r < l.touch && r < best) { best = r; donor = who; }
        }
    }
    a.v = a.v * l.drag + f * l.force + float2(d.normal(), d.normal()) * l.heat * (a.strain == 0 ? 3.0 : 1.0);
    a.at += a.v;
    a.at -= l.world * floor(a.at / l.world);
    a.near = kin;
    a.age += 1;
    if (a.strain == 0) {
        if (donor != 0 && all < l.crowd && d.uniform() < l.take) {
            a.strain = donor; a.age = 0;
            // The new molecule's role follows the strain's recipe.
            float sum = 0; for (int k = 0; k < ROLES; k++) sum += s[donor].make[k];
            float u = d.uniform() * sum; a.role = 0;
            for (uint k = 0; k < uint(ROLES); k++) { if (u < s[donor].make[k]) { a.role = k; break; } u -= s[donor].make[k]; }
        }
    } else if (d.uniform() < l.die * (1 + l.lone * exp(-kin / 6))) { a.strain = 0; a.age = 0; }
    out[i] = a;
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
struct Copy { float2 at; uint parent, child; };
kernel void miscopy(const device Molecule* m [[buffer(0)]], device Strain* s [[buffer(1)]], device uint* freed [[buffer(2)]], device Copy& c [[buffer(3)]], constant Laws& l [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    Dice d(l.n, l.seed * 31 + 5);
    uint k = min(uint(d.uniform() * l.count), l.count - 1);
    c.parent = 0;
    if (m[k].strain == 0 || m[k].near < 6 || freed[0] == 0) return;
    uint to = freed[freed[0]--];
    c = { m[k].at, m[k].strain, to };
    device Strain& x = s[to];
    x = s[m[k].strain];
    for (int a = 0; a < ROLES; a++) {
        for (int b = 0; b < ROLES; b++) x.pull[a][b] += d.normal() * l.mutation;
        x.strange[a] += d.normal() * l.mutation;
        x.reach[a] = clamp(x.reach[a] + d.normal() * l.mutation * 0.3, 0.2, 1.0);
        x.make[a] = max(x.make[a] + d.normal() * l.mutation * 0.3, 0.02);
    }
    x.hue += d.normal() * l.hue;
}
kernel void adopt(device Molecule* m [[buffer(0)]], const device Copy& c [[buffer(1)]], constant Laws& l [[buffer(2)]], uint i [[thread_position_in_grid]]) {
    if (c.parent == 0 || m[i].strain != c.parent) return;
    float2 o = m[i].at - c.at;
    o -= l.world * round(o / l.world);
    if (dot(o, o) < l.slip * l.slip) m[i].strain = c.child;
}

// Every molecule spread as a soft dot into the thickness and pigment maps.
struct Dot { float4 at [[position]]; float size [[point_size]]; float4 body [[flat]]; float4 pigment [[flat]]; };
vertex Dot dotVertex(const device Molecule* m [[buffer(0)]], const device Strain* s [[buffer(1)]], constant Laws& l [[buffer(2)]], constant float2& look [[buffer(3)]], uint i [[vertex_id]]) {
    Molecule a = m[i];
    Dot o;
    float2 p = a.at / l.world * 2 - 1;
    o.at = float4(p.x, -p.y, 0, 1);
    o.size = look.x;
    bool alive = a.strain != 0;
    float k = look.y;
    o.body = alive ? float4(k, a.role == 0 ? k * 1.6 : 0, 0, 0) : float4(0, 0, 0, k * 0.8);
    o.pigment = alive ? float4(lineageColor(s[a.strain].hue + 0.10 * (float(a.role) - 2)) * k, 0) : float4(0);
    return o;
}
struct Maps { float4 body [[color(0)]]; float4 pigment [[color(1)]]; };
fragment Maps dotFragment(Dot in [[stage_in]], float2 p [[point_coord]]) {
    float2 q = p * 2 - 1;
    float w = max(1 - dot(q, q), 0.0);
    w *= w;
    return { in.body * w, in.pigment * w };
}
