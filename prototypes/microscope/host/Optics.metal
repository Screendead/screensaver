// The microscope every culture is seen through. It knows nothing of cells: each picture is a function of the culture's
// concentrations and their slopes, as light through a real specimen is.
//   body:    r thickness, g dense matter, b activity, a broth (food)
//   pigment: rgb lineage colour x thickness

// The specimen at `blur` mips out of focus, between two mips each read with the smooth kernel.
static inline float4 focused(texture2d<float> t, float2 at, float blur) {
    float l = floor(blur);
    return mix(cubic(t, wrap, at, l), cubic(t, wrap, at, l + 1), blur - l);
}

kernel void microscope(texture2d<float> body [[texture(0)]], texture2d<float> pigment [[texture(1)]],
                       texture2d<float, access::write> hdr [[texture(2)]], constant View& v [[buffer(0)]],
                       uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / v.out;
    float2 p = v.center + (uv - 0.5) * v.span;
    float2 w = p / v.grid, px = 1 / v.grid;

    // The slide is not quite flat: focus wanders across it and falls off toward the edge of the field.
    float2 q = uv - 0.5; q.x *= v.out.x / v.out.y;
    float focus = smoothNoise(p * 0.004 + v.time * 0.013, 7) - 0.5;
    float blur = clamp(2.4 * smoothstep(0.45, 1.05, length(q)) + 2.2 * max(0.0, abs(focus) - 0.22), 0.0, 3.0);
    float4 b = focused(body, w, blur);
    float2 e = px * (1.0 + 0.8 * blur);
    float4 dx = focused(body, w + float2(e.x, 0), blur) - focused(body, w - float2(e.x, 0), blur);
    float4 dy = focused(body, w + float2(0, e.y), blur) - focused(body, w - float2(0, e.y), blur);
    float4 pig = focused(pigment, w, blur);
    float3 tint = pig.rgb / max(b.r, 0.02);
    tint *= smoothstep(0.0, 0.05, b.r);

    // Optical thickness saturates, so a deep body has a flat top and a steep shoulder.
    float path = 1 - exp(-1.6 * b.r), slope = 1.6 * exp(-1.6 * b.r);
    float2 g = float2(dx.r, dy.r) * slope * 0.5;
    float2 gd = float2(dx.g, dy.g) * 0.5;
    float rim = length(g), rimd = length(gd);
    float relief = dot(g + 0.7 * gd, normalize(float2(-0.6, -0.8)));

    float3 c;
    if (v.mode == 1) {
        // Zernike phase contrast: retarded light darkens the body and the ring leaks a bright halo round it.
        float around = cubic(body, wrap, w, 4).r, near = cubic(body, wrap, w, 2.0).r;
        float wide = 1 - exp(-1.6 * (0.6 * around + 0.4 * near));
        float I = 0.36 + 0.62 * (wide - path) - 0.35 * b.g + 0.30 * rim + 1.1 * relief + 0.03 * b.a;
        c = max(I, 0.0) * mix(float3(0.62, 0.78, 0.60), float3(0.95, 0.98, 0.86), saturate(I * 1.3));
    } else if (v.mode == 2) {
        // Differential interference with a full-wave plate: slope turns into the retardation colours either side of magenta.
        float r = 551 + 900 * relief + 60 * (path - 0.3) + 220 * b.g * 0.4;
        float3 s = sin(M_PI_F * r / float3(620, 545, 455));
        c = s * s * (0.42 + 0.10 * b.a) * (1 - 0.25 * path);
        c += 0.25 * rim;
    } else {
        // Fluorescence on black: where there is no matter there is no light. Each lineage glows in its own neon, faint through
        // the body and brightest at its edge; dense matter takes the neon across the wheel.
        float lit = clamp(1 + 3.0 * relief, 0.35, 2.0);
        float shell = rim / (rim + 0.10);
        c = tint * lit * (0.20 * path * path + 2.6 * shell * shell);
        float dense = b.g / (b.g + 0.35);
        c = mix(c, counterstain(tint) * lit * (0.25 + 1.5 * dense), smoothstep(0.25, 0.75, dense));
        c += (tint * 0.7 + 0.3) * b.b * 1.5;
        c *= smoothstep(0.01, 0.08, b.r);
    }
    hdr.write(float4(c * v.gain, 1), id);
}

struct Finish { float exposure, bloom, grain, vignette; float cells; uint frame; };

// Bloom from the picture's own mips, the shoulder, vignette, grain on the light. cells > 0: STRATA's dither grid.
kernel void finish(texture2d<float> hdr [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],
                   constant Finish& f [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 n = float2(out.get_width(), out.get_height());
    float2 uv = (float2(id) + 0.5) / n;
    uint2 cell = id;
    if (f.cells > 0) {
        float s = max(1.0, round(n.x / f.cells));
        cell = uint2(float2(id) / s);
        uv = (float2(cell) + 0.5) * s / n;
    }
    float3 c = hdr.sample(edge, uv, level(f.cells > 0 ? log2(max(1.0, round(n.x / f.cells))) - 0.5 : 0)).rgb;
    float3 glow = 0;
    float weight[5] = {0.30, 0.26, 0.20, 0.14, 0.10};
    for (int i = 0; i < 5; i++) glow += weight[i] * cubic(hdr, edge, uv, 2 + i).rgb;
    c += glow * f.bloom;
    float2 q = uv - 0.5;
    c *= 1 - f.vignette * smoothstep(0.1, 0.75, dot(q, q) * 1.9);
    // The shoulder works on the strongest channel, so a bright neon keeps its hue; only the very brightest burn toward white.
    c *= f.exposure;
    float top = max(c.r, max(c.g, c.b));
    c *= (1 - exp(-top)) / max(top, 1e-5);
    c = mix(c, float3(max(c.r, max(c.g, c.b))), 0.55 * smoothstep(1.6, 6.0, top));
    float3 enc = select(1.055 * pow(max(c, 1e-6), 1 / 2.4) - 0.055, 12.92 * c, c < 0.0031308);
    if (f.cells > 0) {
        uint2 b = cell & 7u; uint x = b.x ^ b.y;
        uint bayer = ((x & 1u) << 5) | ((b.y & 1u) << 4) | ((x & 2u) << 2) | ((b.y & 2u) << 1) | ((x & 4u) >> 1) | ((b.y & 4u) >> 2);
        float th = (float(bayer) + 0.5) / 64.0;
        enc = select(floor(enc * 7.0 + th) / 7.0, floor(enc * 28.0 + th) / 28.0, enc < 2.0 / 7.0);
    } else {
        float3 r = rand3(uint3(id, f.frame));
        enc *= 1 + (r.x + r.y - 1) * f.grain;
    }
    out.write(float4(saturate(enc), 1), id);
}
