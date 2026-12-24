// Words on the picture (Sources/Strata/Battle/Lettering.swift): whole pixels of the sheet its letters were cut on, laid on whole pixels of the picture.

// at: units; off, size, from: pixels from there, of its box, and on the sheet. ink: and how many times that it shines, below 0.6 only half there.
struct Letter { float2 at, off, size, from; float4 ink; };
struct Lettered { float4 at [[position]]; float2 on; float3 ink [[flat]]; float there [[flat]]; uint dark [[flat]]; };
vertex Lettered letterVertex(const device Letter* letters [[buffer(0)]], constant Look& v [[buffer(1)]], constant uint& count [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Letter l = letters[i % count];
    const float2 c = float2(corner & 1, corner >> 1), at = round((l.at - v.center) / v.span * v.out + v.out / 2 + l.off) + c * l.size;
    // Its ink is let down with white, or violet and blue would be too dark to read by.
    // On a photograph, whose exposure they are not to follow, they are nearly white.
    const float3 ink = v.optic == STRATEGIC ? mix(l.ink.rgb, float3(1), 0.18) * l.ink.a : mix(l.ink.rgb, float3(1), 0.6) * 0.95 / exposureOf(v);
    return { float4((at / v.out - 0.5) * float2(2, -2), 0, 1), l.from + c * l.size, min(ink, BRIGHTEST), saturate(l.ink.a / 0.6), uint(i < count) };
}
fragment float4 letterFragment(Lettered in [[stage_in]], texture2d<float> sheet [[texture(0)]]) {
    const float2 a = sheet.read(uint2(in.on)).rg;
    if (in.dark) return float4(0, 0, 0, a.g * in.there);
    // Coverage is judged by an eye that sees light as a curve: thin strokes laid in linear light come out too fat on black.
    const float ink = pow(a.r, 1.25) * in.there;
    return float4(in.ink * ink, ink);
}
