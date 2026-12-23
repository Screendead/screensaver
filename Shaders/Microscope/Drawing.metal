// What every culture is seen through: a flat line drawing on black. Each line is a contour, the places where the concentration
// of matter crosses one fixed level, drawn the same width whatever the slope there; inside it is a faint flat fill. No light,
// shading, depth or glow.

struct Contour { float line, inside; };
// h against one level, from its slope per grid cell and the cells to a picture pixel.
static inline Contour contour(float h, float2 slope, float level, float width, float perPixel) {
    float steep = length(slope), d = (h - level) / max(steep * perPixel, 1e-7);
    // Where the matter is level to within its own noise there is no edge to draw, whatever the picture's size.
    return { saturate(0.5 * width + 0.5 - abs(d)) * smoothstep(0.0012, 0.003, steep), saturate(d + 0.5) };
}

// The colour gene holding most of the sixteen places round a point, weighted as a cubic spline: one flat colour, and a curve
// rather than the grid's steps where two families meet.
static inline float lineage(texture2d<float> tone, float2 at, float2 n) {
    constexpr sampler nearest(filter::nearest, address::repeat);
    float2 p = at - 0.5, i = floor(p), f = p - i, w[4];
    w[0] = (1 - f) * (1 - f) * (1 - f) / 6; w[1] = (4 - 6 * f * f + 3 * f * f * f) / 6;
    w[3] = f * f * f / 6; w[2] = 1 - w[0] - w[1] - w[3];
    float gene[16], held[16], low = INFINITY, high = -INFINITY, first = 0;
    // Four at a time, round the corner they meet at; a gather runs anticlockwise from the lower left.
    const int2 corner[4] = { int2(0, 1), int2(1, 1), int2(1, 0), int2(0, 0) };
    for (int q = 0; q < 4; q++) {
        const int2 four = int2(q & 1, q >> 1) * 2;
        const float2 meet = (i + float2(four)) / n;
        const float4 x = tone.gather(nearest, meet, int2(0), component::x), y = tone.gather(nearest, meet, int2(0), component::y);
        for (int j = 0; j < 4; j++) {
            const int k = q * 4 + j;
            const int2 o = four + corner[j];
            gene[k] = x[j];
            held[k] = y[j] * w[o.x].x * w[o.y].y;
            if (held[k] <= 0) continue;
            if (low == INFINITY) first = x[j];
            low = min(low, x[j]);
            high = max(high, x[j]);
        }
    }
    // One family all round, as nearly everywhere.
    if (high - low < 0.05) return first;
    float best = -1, tint = 0;
    for (int k = 0; k < 16; k++) {
        float sum = 0;
        for (int j = 0; j < 16; j++) sum += abs(gene[k] - gene[j]) < 0.05 ? held[j] : 0;
        if (held[k] > 0 && sum > best) { best = sum; tint = gene[k]; }
    }
    return tint;
}

// Lines are contours of matter; a firing place has a brighter flat fill.
kernel void drawing(texture2d<float> body [[texture(0)]], texture2d<float> tone [[texture(1)]],
                    texture2d<float, access::write> out [[texture(2)]], constant View& v [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 at = v.center + ((float2(id) + 0.5) / v.out - 0.5) * v.span, w = at / v.grid, e = 0.5 / v.grid;
    float perPixel = v.span.x / v.out.x;
    float4 b = cubic(body, wrap, w);
    float3 c = 0;
    // How far from a level a line can still reach: nothing changes by much more than 1 in a grid cell.
    const float reach = (0.5 * v.line + 0.5) * perPixel;
    if (b.r > max(v.skin - reach, 0.02)) {
        // The signal itself, not signal times matter.
        const float s = b.b / max(b.r, 0.05);
        Contour edge = { 0, float(b.r > v.skin) }, heart = { 0, float(b.g > v.core) }, organ = { 0, 0 };
        float fires = s > v.firing;
        if (min(min(abs(b.r - v.skin), abs(b.g - v.core)), min(v.organ > 0 ? abs(b.a - v.organ) : INFINITY, abs(s - v.firing))) < reach) {
            float4 x1 = cubic(body, wrap, w + float2(e.x, 0)), x0 = cubic(body, wrap, w - float2(e.x, 0));
            float4 y1 = cubic(body, wrap, w + float2(0, e.y)), y0 = cubic(body, wrap, w - float2(0, e.y));
            float4 dx = x1 - x0, dy = y1 - y0;
            edge = contour(b.r, float2(dx.r, dy.r), v.skin, v.line, perPixel);
            heart = contour(b.g, float2(dx.g, dy.g), v.core, v.line, perPixel);
            if (v.organ > 0) organ = contour(b.a, float2(dx.a, dy.a), v.organ, v.line * 0.7, perPixel);
            float2 ds = float2(x1.b / max(x1.r, 0.05) - x0.b / max(x0.r, 0.05), y1.b / max(y1.r, 0.05) - y0.b / max(y0.r, 0.05)) * perPixel;
            fires = saturate((s - v.firing) / max(length(ds), 1e-4) + 0.5);
        }
        float tint = lineage(tone, at, v.grid);
        float3 skin = lineageColor(tint), core = counterstain(skin), third = lineageColor(tint + 0.62);
        float fill = mix(v.fill, v.lit, fires);
        float3 in = skin * fill;
        in = mix(in, core * fill * 1.5, heart.inside);
        in = mix(in, third * 0.55, organ.line * (1 - heart.inside));
        in = mix(in, core, heart.line);
        c = mix(c, in, edge.inside);
        c = mix(c, skin, edge.line);
    }
    out.write(float4(v.encoded ? linearToSRGB(c * v.fade) : c * v.fade, 1), id);
}

// Broth is a stipple that thins as it is eaten: one grain to each 8x8 square of water, as large as there is broth, carried by the
// water for a few seconds at a time.
struct Grain { float4 at [[position]]; float box [[point_size]]; float radius [[flat]]; float4 ink [[flat]]; };
vertex Grain grainVertex(texture2d<float> body [[texture(0)]], texture2d<float> tone [[texture(1)]], constant View& v [[buffer(0)]], uint i [[vertex_id]]) {
    const float life = 9;
    uint across = uint(v.grid.x) / 8;
    uint2 home = uint2(i % across, i / across);
    float3 u = rand3(uint3(home, v.seed + 41));
    float age = fract(v.time / life + u.z * 7.13);
    float2 from = (float2(home) + 0.5 + (u.xy - 0.5) * 0.7) * 8;
    float2 p = from + water(from, v.grid, v.time * 60, v.swirl) * (age - 0.5) * life * 60, o = p - v.center;
    o -= v.grid * round(o / v.grid);
    float broth = tone.sample(wrap, p / v.grid, level(0)).z;
    bool hidden = body.sample(wrap, p / v.grid, level(0)).r > v.skin * 0.9;
    Grain g;
    g.radius = hidden ? 0 : 0.9 * v.line * sqrt(saturate((broth - 0.10 - 0.16 * u.z) * 3.2)) * saturate(4 * min(age, 1 - age));
    g.box = 2 * g.radius + 2;
    g.at = float4(o / v.span * float2(2, -2), g.radius > 0 ? 0 : -9, 1);
    g.ink = float4(float3(0.62, 0.70, 1.0) * v.food * v.fade, float(v.encoded));
    return g;
}
fragment float4 grainFragment(Grain in [[stage_in]], float2 p [[point_coord]]) {
    float3 c = in.ink.rgb * saturate(in.radius + 0.5 - length(p - 0.5) * (2 * in.radius + 2));
    return float4(in.ink.w > 0 ? linearToSRGB(c) : c, 0);
}
