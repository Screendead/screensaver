// Messages on their way (Couriers.Trace): strokes of whoever carries them, what he raises behind him, and the lines and rings that nobody carries.
struct Trace { float2 a, b; float4 ink; float wide, tip; uint kind, spare; };
constant uint TRACE_DUST = 1, TRACE_LINE = 2;
// Drawn twice over a photograph, the first time as the dark edge that keeps a mark clear of smoke and snow.
vertex Stroke traceVertex(const device Trace* traces [[buffer(0)]], constant Look& v [[buffer(1)]], constant uint& count [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Trace t = traces[i % count];
    const float light = min(t.ink.a, BRIGHTEST);
    if (v.optic == STRATEGIC) return strokeAt(t.a, t.b, t.wide, t.tip, t.ink.rgb * light, corner, v);
    const bool line = t.kind == TRACE_LINE, dark = i < count;
    // What a rider raises lies in the field; he himself, and what nobody carries, are an analyst's marks on the picture of it, which its exposure leaves alone.
    const float3 c = t.kind == TRACE_DUST && v.optic == SATELLITE ? daylight(v, flatOf(v)) * float3(0.78, 0.70, 0.56) : mix(t.ink.rgb, float3(1), line ? 0.35 : 0.5) * 0.95 / exposureOf(v);
    const float wide = t.wide * (line ? 1.7 : 1.0), edge = dark ? 1.3 * v.line : 0;
    Stroke s = strokeAt(t.a, t.b, wide + edge, t.tip > 0 ? t.tip * (line ? 1.7 : 1.0) + edge : 0, dark ? float3(0) : c, corner, v);
    s.ink.a *= saturate(light / (line ? 0.7 : 1.6)) * (dark ? 0.6 : 1.0);
    return s;
}
