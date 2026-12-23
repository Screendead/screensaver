// Dividing culture. Three dissolved chemicals react and diffuse; there is nothing else. Living matter V copies itself out of
// broth U, and gives off waste W that slows it. Its reaction rates are genes, carried wherever V goes and copied with errors.
// Spots of V that swell, pinch in two and drift away from their own waste are solutions of these equations, not objects.

struct Rates {
    float du, dv, dw, dt;
    float feed, kill;        // broth in, V out: the same for every lineage
    float waste, clear;      // how fast waste builds and leaves
    float cost;              // a faster copier dies faster by this much
    float mutation, hue, radius;
    float season;            // slow swing of the feed across the slide
    uint n, seed;
};
// gene: x copying rate (0 is the reference), y resistance to waste, z neutral colour, w unused.

static inline uint2 around(int2 p, int2 n) { return uint2((p + n) % n); }

kernel void seedChem(texture2d<float, access::write> chem [[texture(0)]], texture2d<float, access::write> gene [[texture(1)]],
                     constant Rates& r [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const uint tile = 36;
    uint2 t = id / tile;
    float3 u = rand3(uint3(t, r.seed)), k = rand3(uint3(t, r.seed + 9));
    float2 c = (float2(t) + 0.2 + 0.6 * u.xy) * tile;
    float on = u.z < 0.45 ? smoothstep(6.0, 3.0, length(float2(id) + 0.5 - c)) : 0;
    chem.write(float4(1 - 0.5 * on, 0.35 * on, 0, 0), id);
    gene.write(float4((k.x - 0.5) * 0.3, (k.y - 0.5) * 0.6, k.z * 2, 0), id);
}

kernel void react(texture2d<float> chem [[texture(0)]], texture2d<float> gene [[texture(1)]],
                  texture2d<float, access::write> chemOut [[texture(2)]], texture2d<float, access::write> geneOut [[texture(3)]],
                  constant Rates& r [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    int2 n = int2(chem.get_width(), chem.get_height()), p = int2(id);
    float4 c = chem.read(id), lap = -c;
    float4 g = gene.read(id);
    // What V arrives from each neighbour brings its genes; what stays keeps its own.
    float stay = c.y * (1 - r.dv * r.dt), mass = stay;
    float4 carried = g * stay;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        if (x == 0 && y == 0) continue;
        float w = x == 0 || y == 0 ? 0.2 : 0.05;
        uint2 q = around(p + int2(x, y), n);
        float4 o = chem.read(q);
        lap += w * o;
        float m = w * o.y * r.dv * r.dt;
        mass += m;
        carried += m * gene.read(q);
    }
    if (mass > 1e-7) g = carried / mass;
    float2 at = float2(id) / float2(n);
    float swing = r.season * sin(6.2831853 * (at.x + 0.7 * at.y) + float(r.n) * 0.00035);
    float feed = r.feed * (1 + swing);
    float U = c.x, V = c.y, W = c.z;
    float copy = (1 + g.x) * U * V * V;
    float die = (feed + r.kill + r.cost * g.x + W * exp(-g.y)) * V;
    U += r.dt * (r.du * lap.x - copy + feed * (1 - U));
    V += r.dt * (r.dv * lap.y + copy - die);
    W += r.dt * (r.dw * lap.z + r.waste * V - r.clear * W);
    chemOut.write(float4(max(U, 0.0), max(V, 0.0), max(W, 0.0), copy), id);
    geneOut.write(g, id);
}

struct Bump { float2 at; float2 by; float hue; float r; };
// An imperfect copy: one small patch of V has slightly different genes from here on.
kernel void bump(texture2d<float, access::read_write> gene [[texture(0)]], constant Bump& b [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    int2 n = int2(gene.get_width(), gene.get_height());
    float2 o = float2(id) - b.r;
    float w = smoothstep(b.r, b.r * 0.6, length(o));
    if (w <= 0) return;
    uint2 q = around(int2(b.at + o), n);
    gene.write(gene.read(q) + float4(b.by, b.hue, 0) * w, q);
}

kernel void showChem(texture2d<float> chem [[texture(0)]], texture2d<float> gene [[texture(1)]],
                     texture2d<float, access::write> body [[texture(2)]], texture2d<float, access::write> pigment [[texture(3)]],
                     uint2 id [[thread_position_in_grid]]) {
    float4 c = chem.read(id), g = gene.read(id);
    // Dense matter is where V is thickest; the body is everywhere broth has been turned into something else.
    float m = saturate(1 - c.x) * 1.1 * smoothstep(0.02, 0.12, c.y + 0.25 * saturate(1 - c.x));
    body.write(float4(m, smoothstep(0.22, 0.42, c.y), 0, c.x), id);
    pigment.write(float4(lineageColor(g.z) * m, 1), id);
}
