// The microscope every culture is seen through: a flat line drawing on black. It knows nothing of cells. Each line is a contour,
// the places where the concentration of matter crosses one fixed level, drawn the same width whatever the slope there; inside it
// is a faint flat fill. No light, shading, depth or glow.
//   body:    r thickness, g dense matter, b unused, a broth (food)
//   pigment: rgb lineage colour x thickness

struct Contour { float line, inside; };
// h and its slope per picture pixel, against one level.
static inline Contour contour(float h, float2 slope, float level, float width) {
    float l = length(slope), d = (h - level) / max(l, 1e-6);
    // Where the matter is level to within a pixel's rounding there is no edge to draw.
    return { saturate(0.5 * width + 0.5 - abs(d)) * smoothstep(0.0015, 0.004, l), saturate(d + 0.5) };
}

static inline float3 encode(float3 c) {
    return select(1.055 * pow(max(c, 1e-6), 1 / 2.4) - 0.055, 12.92 * c, c < 0.0031308);
}

kernel void microscope(texture2d<float> body [[texture(0)]], texture2d<float> pigment [[texture(1)]],
                       texture2d<float, access::write> out [[texture(2)]], constant View& v [[buffer(0)]],
                       uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / v.out;
    float2 w = (v.center + (uv - 0.5) * v.span) / v.grid, e = 0.5 / v.grid;
    float perPixel = v.span.x / v.out.x;

    float4 b = cubic(body, wrap, w);
    float4 dx = (cubic(body, wrap, w + float2(e.x, 0)) - cubic(body, wrap, w - float2(e.x, 0))) * perPixel;
    float4 dy = (cubic(body, wrap, w + float2(0, e.y)) - cubic(body, wrap, w - float2(0, e.y))) * perPixel;
    float3 skin = cubic(pigment, wrap, w).rgb / max(b.r, 0.02);
    skin /= max(max(skin.r, max(skin.g, skin.b)), 1e-3);
    float3 core = counterstain(skin);

    Contour edge = contour(b.r, float2(dx.r, dy.r), v.skin, v.line);
    Contour heart = contour(b.g, float2(dx.g, dy.g), v.core, v.line);
    heart.line *= edge.inside;
    heart.inside *= edge.inside;

    float3 c = skin * edge.inside * v.fill;
    c = mix(c, core * v.fill * 2, heart.inside);
    c = mix(c, core, heart.line);
    c = mix(c, skin, edge.line);
    out.write(float4(encode(c), 1), id);
}
