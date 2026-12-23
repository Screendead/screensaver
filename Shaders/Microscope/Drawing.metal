// What every culture is seen through: a flat line drawing on black. Every line closes on itself, and no two outlines touch. A
// family's matter has its outline, whether it ends at open water or at another family; inside, its dense matter has one, and a
// third kind of matter a thinner one; the fill is flat and faint. No light, shading, depth or glow.

// How far inside a level's contour a place is, in picture pixels (negative outside), from the slope there in texels and the texels
// a pixel: a line drawn by it is as wide wherever it runs.
static inline float within(float h, float2 slope, float level, float fine) { return (h - level) / max(length(slope) * fine, 1e-7); }
static inline float line(float d, float width) { return saturate(0.5 * width + 0.5 - abs(d)); }
// Inside both of two shapes, with a round corner where their edges meet.
static inline float both(float a, float b, float round) {
    if (b == INFINITY) return a;
    float h = max(round - abs(a - b), 0.0) / round;
    return min(a, b) - 0.25 * h * h * round;
}

// Sixteen places of `tone` from `first`, at the lower left, on, in four quads, each gathered round the corner it meets at: the
// colour gene of each (negative: nobody's), one of the genes, and whether the others are the same, kin, or strangers.
constexpr sampler nearest(filter::nearest, address::repeat);
struct Company { float4 gene[4]; float one; bool same, strange; };
static inline float2 meeting(int quad) { return 1 + 2 * float2(quad & 1, quad >> 1); }
static inline float largest(float4 v) { return max(max(v.x, v.y), max(v.z, v.w)); }
static inline Company company(texture2d<float> tone, float2 n, float2 first) {
    Company c;
    for (int q = 0; q < 4; q++) c.gene[q] = tone.gather(nearest, (first + meeting(q)) / n, int2(0), component::x);
    c.one = c.gene[0].x;
    c.same = all(c.gene[0] == c.one) && all(c.gene[1] == c.one) && all(c.gene[2] == c.one) && all(c.gene[3] == c.one);
    c.strange = false;
    if (c.same) return c;
    for (int q = 0; q < 4; q++) c.one = max(c.one, largest(c.gene[q]));
    for (int q = 0; q < 4; q++) c.strange |= any(c.gene[q] >= 0 && abs(turn(c.gene[q], float4(c.one))) > 0.035);
    return c;
}
// What the places of a quad weigh, from its two columns and its two rows; a gather runs anticlockwise from the lower left.
static inline float4 weigh(float2 column, float2 row) { return column.xyyx * row.yyxx; }

// The shade kin have between them, each place counting by its weight.
static inline float shade(thread const Company& c, thread const float4 (&weight)[4]) {
    float sum = 0, all = 1e-6;
    for (int q = 0; q < 4; q++) {
        const float4 w = select(weight[q], 0, c.gene[q] < 0);
        sum += dot(w, turn(c.gene[q], float4(c.one)));
        all += dot(w, 1);
    }
    return c.one + sum / all;
}
// The family with most of the matter there and the one with next most, each with its matter and that matter's slope. Genes near one
// another are one family.
struct Held { float4 matter, dx, dy; };
struct Vote { float gene, rival; float3 most, next; };
static inline Vote vote(thread const Company& c, thread const Held (&held)[4]) {
    Vote v = { c.one, c.one, 0, 0 };
    float4 left[4] = { c.gene[0], c.gene[1], c.gene[2], c.gene[3] };
    float g = c.one;
    for (int k = 0; k < 4 && g >= 0; k++) {
        float3 sum = 0;
        float off = 0, next = -1;
        for (int q = 0; q < 4; q++) {
            const float4 t = turn(left[q], float4(g));
            const bool4 mine = left[q] >= 0 && abs(t) < 0.1;
            const float4 m = select(0, held[q].matter, mine);
            sum += float3(dot(m, 1), dot(select(0, held[q].dx, mine), 1), dot(select(0, held[q].dy, mine), 1));
            off += dot(m, t);
            left[q] = select(left[q], -1, mine);
            next = max(next, largest(left[q]));
        }
        const float gene = g + off / max(sum.x, 1e-9);
        if (sum.x > v.most.x) { v.next = v.most; v.rival = v.gene; v.most = sum; v.gene = gene; }
        else if (sum.x > v.next.x) { v.next = sum; v.rival = gene; }
        g = next;
    }
    return v;
}

// Which family holds each place, for the picture: the one with most of the matter round it, so that a stray patch is lost in it
// and its edge runs smooth. raw: tone, place by place; tone may be half its size.
kernel void families(texture2d<float> raw [[texture(0)]], texture2d<float, access::write> tone [[texture(1)]], uint2 id [[thread_position_in_grid]]) {
    const float2 n = float2(raw.get_width(), raw.get_height());
    const float k = n.x / tone.get_width();
    const float2 first = float2(id) * k - 1;
    float2 here = raw.sample(wrap, (float2(id) + 0.5) * k / n).yz;
    const Company c = company(raw, n, first);
    float gene = c.one;
    if (!c.same) {
        const float4 off = float4(0, 1, 2, 3) - 0.5 * (k + 1), near = exp(-0.2 * off * off);
        float4 weight[4];
        for (int q = 0; q < 4; q++) weight[q] = weigh(q & 1 ? near.zw : near.xy, q & 2 ? near.zw : near.xy);
        if (c.strange) {
            Held held[4];
            for (int q = 0; q < 4; q++) held[q] = { raw.gather(nearest, (first + meeting(q)) / n, int2(0), component::y) * weight[q], 0, 0 };
            const Vote v = vote(c, held);
            gene = v.gene;
            // A place held by a hair counts for little, so an edge can run between two rows of them.
            here.x *= (v.most.x - v.next.x) / max(v.most.x + v.next.x, 1e-6);
        } else gene = shade(c, weight);
        gene -= 2 * floor(gene * 0.5);
    }
    tone.write(float4(gene, here, float(c.one >= 0)), id);
}

// The same at a point of the picture, the sixteen places round it weighted as a cubic spline: its family, and how far it is inside
// that family's ground, in picture pixels, where two families' matter balances. fine: places a pixel.
struct Family { float gene, within; };
static inline Family family(texture2d<float> tone, float2 w, float fine) {
    const float2 n = float2(tone.get_width(), tone.get_height()), p = w * n - 0.5, i = floor(p), f = p - i;
    const Company c = company(tone, n, i - 1);
    if (c.same) return { c.one, INFINITY };
    // Each column's and row's weight, and that weight's slope.
    const float2 b[4] = { (1 - f) * (1 - f) * (1 - f) / 6, (4 - 6 * f * f + 3 * f * f * f) / 6, (1 + 3 * f + 3 * f * f - 3 * f * f * f) / 6, f * f * f / 6 };
    const float2 d[4] = { -0.5 * (1 - f) * (1 - f), 1.5 * f * f - 2 * f, 0.5 + f - 1.5 * f * f, 0.5 * f * f };
    float4 weight[4];
    for (int q = 0; q < 4; q++) { const int x = (q & 1) * 2, y = q & 2; weight[q] = weigh(float2(b[x].x, b[x + 1].x), float2(b[y].y, b[y + 1].y)); }
    if (!c.strange) return { shade(c, weight), INFINITY };
    Held held[4];
    for (int q = 0; q < 4; q++) {
        const int x = (q & 1) * 2, y = q & 2;
        const float4 m = tone.gather(nearest, (i - 1 + meeting(q)) / n, int2(0), component::y);
        held[q] = { m * weight[q], m * weigh(float2(d[x].x, d[x + 1].x), float2(b[y].y, b[y + 1].y)), m * weigh(float2(b[x].x, b[x + 1].x), float2(d[y].y, d[y + 1].y)) };
    }
    const Vote v = vote(c, held);
    // By their shares, not their amounts, or a body's own rim would count as a wall. It is there as soon as two shades no longer blend.
    return { v.gene, v.next.x > 0 ? within(v.most.x * v.most.x - v.next.x * v.next.x, 2 * (v.next.x * v.most.yz - v.most.x * v.next.yz), 0, fine)
                                    + 40 * smoothstep(0.8, 1.0, kin(turn(v.gene, v.rival))) : INFINITY };
}

kernel void drawing(texture2d<float> body [[texture(0)]], texture2d<float> tone [[texture(1)]],
                    texture2d<float, access::write> out [[texture(2)]], constant View& v [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const float2 n = float2(body.get_width(), body.get_height()), e = 0.5 / n;
    const float2 w = (v.center + ((float2(id) + 0.5) / v.out - 0.5) * v.span) / v.grid;
    const float across = v.span.x / v.grid.x / v.out.x, fine = across * n.x;
    const float4 b = tone.sample(wrap, w).w > 0 ? cubic(body, w) : 0;
    float3 c = 0;
    // How far from its level a line can still reach: nothing changes by much more than 1 in a texel.
    const float reach = (0.5 * v.line + 0.5) * fine;
    if (b.r > max(v.skin - reach, 0.02)) {
        const Family f = family(tone, w, across * tone.get_width());
        // The signal itself, not signal times matter.
        const float s = b.b / max(b.r, 0.05);
        float edge = b.r > v.skin ? INFINITY : -INFINITY, heart = b.g > v.core ? INFINITY : -INFINITY, organ = INFINITY, fires = s > v.firing, firm = 1;
        // A wall rounds the corners it makes and keeps what is inside clear, up to ten widths of a line away.
        if (f.within < 10 * v.line || min(min(abs(b.r - v.skin), abs(b.g - v.core)), min(v.organ > 0 ? abs(b.a - v.organ) : INFINITY, abs(s - v.firing))) < reach) {
            const float4 x1 = cubic(body, w + float2(e.x, 0)), x0 = cubic(body, w - float2(e.x, 0));
            const float4 y1 = cubic(body, w + float2(0, e.y)), y0 = cubic(body, w - float2(0, e.y)), dx = x1 - x0, dy = y1 - y0;
            // At a wall each family's outline keeps to its own side, and what is inside keeps clear of it; the skin lies outside them anyway.
            const float wall = f.within - 1.2 * v.line, clear = wall - 3 * v.line;
            edge = both(within(b.r, float2(dx.r, dy.r), v.skin, fine), wall, 5 * v.line);
            heart = both(within(b.g, float2(dx.g, dy.g), v.core, fine), clear, 5 * v.line);
            if (v.organ > 0) organ = both(within(b.a, float2(dx.a, dy.a), v.organ, fine), clear, 5 * v.line);
            const float2 ds = float2(x1.b / max(x1.r, 0.05) - x0.b / max(x0.r, 0.05), y1.b / max(y1.r, 0.05) - y0.b / max(y0.r, 0.05));
            fires = saturate(within(s, ds, v.firing, fine) + 0.5);
            // Where the matter is level to within its own noise there is no edge to draw, whatever the picture's size.
            firm = smoothstep(0.0012, 0.003, length(float2(dx.r, dy.r)));
        }
        const float3 outer = lineageColor(f.gene), inner = counterstain(outer);
        const float fill = mix(v.fill, v.lit, fires);
        c = mix(outer * fill, inner * fill * 1.5, saturate(heart + 0.5));
        c = mix(c, lineageColor(f.gene + 0.62) * 0.55, line(organ, 0.7 * v.line));
        c = mix(c, inner, line(heart, v.line));
        c = mix(c * saturate(edge + 0.5), outer, line(edge, v.line) * firm);
    }
    out.write(float4(v.encoded ? linearToSRGB(c * v.fade) : c * v.fade, 1), id);
}

// A speck: a flat round point `radius` pixels wide either side; one too small for the pixels is fainter instead, or it would wink
// as it crossed them. The brighter of it and what it lies on is kept, so nothing glows.
struct Speck { float4 at [[position]]; float box [[point_size]]; float radius [[flat]]; float4 ink [[flat]]; };
static inline Speck speck(float2 at, float radius, float3 ink, constant View& v) {
    float2 o = at - v.center;
    o -= v.grid * round(o / v.grid);
    const float drawn = max(radius, 0.8);
    return { float4(o / v.span * float2(2, -2), radius > 0 ? 0 : -9, 1), 2 * drawn + 2, drawn, float4(ink * v.fade * pow(radius / drawn, 2), float(v.encoded)) };
}
fragment float4 speckFragment(Speck in [[stage_in]], float2 p [[point_coord]]) {
    float3 c = in.ink.rgb * saturate(in.radius + 0.5 - length(p - 0.5) * (2 * in.radius + 2));
    return float4(in.ink.w > 0 ? linearToSRGB(c) : c, 0);
}
constant float3 BROTH = float3(0.62, 0.70, 1.0);

// Broth is a stipple that thins as it is eaten: one grain to each 8x8 square of water, as large as there is broth, carried by the
// water for a few seconds at a time.
vertex Speck grainVertex(texture2d<float> body [[texture(0)]], texture2d<float> tone [[texture(1)]], constant View& v [[buffer(0)]], uint i [[vertex_id]]) {
    const float life = 9;
    uint across = uint(v.grid.x) / 8;
    uint2 home = uint2(i % across, i / across);
    float3 u = rand3(uint3(home, v.seed + 41));
    float age = fract(v.time / life + u.z * 7.13);
    float2 from = (float2(home) + 0.5 + (u.xy - 0.5) * 0.7) * 8;
    float2 p = from + water(from, v.grid, v.time * 60, v.swirl) * (age - 0.5) * life * 60;
    float broth = tone.sample(wrap, p / v.grid, level(0)).z;
    bool hidden = body.sample(wrap, p / v.grid, level(0)).r > v.skin * 0.9;
    float size = sqrt(saturate((broth - 0.10 - 0.16 * u.z) * 3.2)) * saturate(4 * min(age, 1 - age));
    return speck(p, hidden ? 0 : 0.9 * v.line * size, BROTH * v.food, v);
}
