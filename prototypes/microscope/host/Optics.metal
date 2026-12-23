// The microscope every culture is seen through: a flat line drawing on black. It knows nothing of cells. Each line is a contour,
// the places where the concentration of matter crosses one fixed level, drawn the same width whatever the slope there; inside it
// is a faint flat fill. No light, shading, depth or glow.
//   body:    r thickness, g dense matter, b unused, a broth (food)
//   pigment: rgb lineage colour x thickness

struct Contour { float line, inside; };
// h and its slope per picture pixel, against one level.
static inline Contour contour(float h, float2 slope, float level, float width) {
    float l = length(slope), d = (h - level) / max(l, 1e-7);
    // Where the matter is level to within its own noise there is no edge to draw.
    return { saturate(0.5 * width + 0.5 - abs(d)) * smoothstep(0.0003, 0.0008, l), saturate(d + 0.5) };
}

static inline float3 encode(float3 c) {
    return select(1.055 * pow(max(c, 1e-6), 1 / 2.4) - 0.055, 12.92 * c, c < 0.0031308);
}

struct Drawing { float fill, edge, inner, heart; };
// What to draw at a grid position: inside a body, on its edge, inside its dense matter, on that edge.
static inline Drawing draw(texture2d<float> body, constant View& v, float2 at) {
    float2 w = at / v.grid, e = 0.5 / v.grid;
    float perPixel = v.span.x / v.out.x;
    float4 b = cubic(body, wrap, w);
    if (b.r < 0.02) return { 0, 0, 0, 0 };
    float4 dx = (cubic(body, wrap, w + float2(e.x, 0)) - cubic(body, wrap, w - float2(e.x, 0))) * perPixel;
    float4 dy = (cubic(body, wrap, w + float2(0, e.y)) - cubic(body, wrap, w - float2(0, e.y))) * perPixel;
    Contour edge = contour(b.r, float2(dx.r, dy.r), v.skin, v.line);
    Contour heart = contour(b.g, float2(dx.g, dy.g), v.core, v.line);
    return { edge.inside, edge.line, heart.inside * edge.inside, heart.line * edge.inside };
}
// The drawing in a lineage's colour, dense matter in the opposite neon.
static inline float3 paint(Drawing d, float3 skin, constant View& v) {
    float3 core = counterstain(skin), c = skin * d.fill * v.fill;
    c = mix(c, core * v.fill * 2, d.inner);
    c = mix(c, core, d.heart);
    return mix(c, skin, d.edge);
}

kernel void microscope(texture2d<float> body [[texture(0)]], texture2d<float> pigment [[texture(1)]],
                       texture2d<float, access::write> out [[texture(2)]], constant View& v [[buffer(0)]],
                       uint2 id [[thread_position_in_grid]]) {
    float2 at = v.center + ((float2(id) + 0.5) / v.out - 0.5) * v.span;
    Drawing d = draw(body, v, at);
    float3 skin = cubic(pigment, wrap, at / v.grid).rgb;
    skin /= max(max(skin.r, max(skin.g, skin.b)), 1e-4);
    out.write(float4(encode(paint(d, skin, v)), 1), id);
}
