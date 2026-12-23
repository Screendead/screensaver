// Dividing culture. Three dissolved chemicals react and diffuse; there is nothing else. Living matter V copies itself out of
// broth U, and gives off waste W that slows it. Its reaction rates are genes, carried wherever V goes and copied with errors.
// Spots of V that swell, pinch in two and drift away from their own waste are solutions of these equations, not objects.

struct Rates {
    float du, dv, dw, dt;
    float rate;              // the pace of every reaction against diffusion: a slower one makes larger, calmer spots
    float feed, kill;        // broth in, V out: the same for every lineage
    float waste, clear, harm; // how fast waste builds and leaves, and how much it slows
    float zeal, cost, strain; // how fast V copies, and what copying faster and any extreme cost in death
    float thrift, ease;      // how much longer matter lasts that spreads faster, that flees faster
    float flee;              // how fast V runs from waste
    float girth, haste, dread; // how far each gene can move its trait: spreading, copying, running
    float season, drift;     // two slow swells of the feed cross the slide, and never line up the same way twice
    float copy0, girth0, flee0, spread; // the founders' genes
    float stale, crowd;      // the waste sown with each founder, and how many of its places are sown
    uint n, seed;
};
// gene: x copying, y girth (how fast V spreads), z neutral colour, w flight from waste.
// Expression saturates, as an enzyme does: tanh of the gene.

kernel void sow(texture2d<float, access::write> chem [[texture(0)]], texture2d<float, access::write> gene [[texture(1)]],
                     constant Rates& r [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const uint tile = 72;
    uint2 t = id / tile;
    float3 u = rand3(uint3(t, r.seed)), k = rand3(uint3(t, r.seed + 9)), h = rand3(uint3(t, r.seed + 17));
    float2 c = (float2(t) + 0.2 + 0.6 * u.xy) * tile;
    float on = u.z < r.crowd ? smoothstep(17.0, 9.0, length(float2(id) + 0.5 - c)) : 0;
    // Each speck is sown beside a little waste, or it would run out through the fresh broth as a ring.
    float2 aside = 13 * float2(cos(6.2831853 * h.y), sin(6.2831853 * h.y));
    float old = u.z < r.crowd ? r.stale * smoothstep(34.0, 6.0, length(float2(id) + 0.5 - c - aside)) : 0;
    chem.write(float4(1 - 0.5 * on, 0.5 * on, old, 0), id);
    Dice colours(t.x + 97 * t.y, r.seed);
    gene.write(float4(r.copy0 + (k.x - 0.5) * r.spread, r.girth0 + (k.y - 0.5) * r.spread, palette(r.seed, colours), r.flee0 + (h.x - 0.5) * r.spread), id);
}

kernel void react(texture2d<float> chem [[texture(0)]], texture2d<float> gene [[texture(1)]],
                  texture2d<float, access::write> chemOut [[texture(2)]], texture2d<float, access::write> geneOut [[texture(3)]],
                  constant Rates& r [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    int2 n = int2(chem.get_width(), chem.get_height()), p = int2(id);
    float4 c = chem.read(id), lap = -c, g = gene.read(id);
    float4 e = tanh(g);
    float spread = r.dv * exp(r.girth * e.y), flee = r.flee * exp(r.dread * e.w);
    // V leaves for each neighbour by diffusion, faster toward less waste. What arrives brings its genes, the denser the
    // stronger, so a thick centre rules the body round it and two bodies that touch keep their own.
    float gone = 0, came = 0, say = 0;
    float4 told = 0;
    // The colour does nothing, so it need not blend: a place takes that of the densest place beside it. It spreads from the core
    // of each body, and two families meet in the valley between them.
    float densest = c.y, colour = g.z;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        if (x == 0 && y == 0) continue;
        float w = x == 0 || y == 0 ? 0.2 : 0.05;
        uint2 q = onto(p + int2(x, y), n);
        float4 o = chem.read(q), h = gene.read(q);
        lap += w * o;
        gone += w * max(0.0, spread + flee * (c.z - o.z));
        float m = w * r.dt * o.y * max(0.0, r.dv * exp(r.girth * tanh(h.y)) + r.flee * exp(r.dread * tanh(h.w)) * (o.z - c.z));
        came += m;
        float voice = m * o.y * o.y * o.y;
        say += voice;
        told += voice * h;
        if (o.y > densest) { densest = o.y; colour = h.z; }
    }
    float stay = c.y * (1 - gone * r.dt);
    float own = stay * c.y * c.y * c.y, all = say + own;
    if (all > 1e-30) g = (told + g * own) / all;
    g.z = colour;
    float2 at = float2(id) / float2(n);
    float t = float(r.n) * r.drift;
    float swing = r.season * (0.6 * sin(6.2831853 * (at.x + at.y) + t) + 0.4 * sin(6.2831853 * (at.x - 2 * at.y) - 1.618 * t));
    float feed = r.feed * (1 + swing);
    float U = c.x, V = c.y, W = c.z;
    float copy = (r.zeal + r.haste * e.x) * U * V * V;
    float die = (feed + r.kill * (1 + r.cost * e.x - r.thrift * e.y - r.ease * e.w + r.strain * dot(e.xyw, e.xyw)) + r.harm * W) * V;
    float dt = r.dt * r.rate;
    U += r.dt * r.du * lap.x + dt * (feed * (1 - U) - copy);
    V = stay + came + dt * (copy - die);
    W += r.dt * r.dw * lap.z + dt * (r.waste * V - r.clear * W);
    chemOut.write(float4(max(U, 0.0), max(V, 0.0), max(W, 0.0), copy), id);
    geneOut.write(g, id);
}

struct Bump { float4 by; int2 at; float r; };
// An imperfect copy: the genes of one patch of V slide a little, over a few seconds so that no colour jumps.
kernel void bump(texture2d<float, access::read_write> gene [[texture(0)]], constant Bump& b [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    int2 n = int2(gene.get_width(), gene.get_height());
    int2 o = int2(id) - int(b.r);
    float w = smoothstep(b.r, b.r * 0.6, length(float2(o)));
    if (w <= 0) return;
    uint2 q = onto(b.at + o, n);
    gene.write(gene.read(q) + b.by * w, q);
}

// For the picture (Mote in Specks.metal). The body is everywhere broth has been turned into something else, dense where V is thickest;
// its signal is how fast it copies itself; and it goes where react() moves V, down the slope of the waste.
kernel void showDividing(texture2d<float> chem [[texture(0)]], texture2d<float> gene [[texture(1)]],
                         texture2d<float, access::write> body [[texture(2)]], texture2d<float, access::write> flow [[texture(3)]],
                         constant Rates& r [[buffer(0)]], constant float& steps [[buffer(1)]], constant float2& glow [[buffer(2)]], uint2 id [[thread_position_in_grid]]) {
    const float4 c = chem.read(id), g = gene.read(id);
    const float m = saturate(1 - c.x) * 1.1 * smoothstep(0.02, 0.12, c.y + 0.25 * saturate(1 - c.x));
    body.write(float4(m, 2 * c.y, m * (2 * smoothstep(glow.x, glow.y, c.w) - 1), m > 1e-3 ? g.z - 2 * floor(g.z * 0.5) : -1), id);
    const int2 n = int2(chem.get_width(), chem.get_height()), p = int2(id);
    const float2 waste = float2(chem.read(onto(p + int2(1, 0), n)).z - chem.read(onto(p - int2(1, 0), n)).z,
                                chem.read(onto(p + int2(0, 1), n)).z - chem.read(onto(p - int2(0, 1), n)).z) * 0.5;
    flow.write(float4(-0.6 * r.flee * exp(r.dread * tanh(g.w)) * r.dt * steps * waste, 0, 0), id);
}
