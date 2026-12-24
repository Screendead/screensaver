// Messages on their way (Couriers.Trace): strokes of whoever carries them, what he raises behind him, and the lines and rings that nobody carries.
struct Trace { float2 a, b; float4 ink; float wide, tip; uint kind, spare; };
constant uint TRACE_BODY = 0, TRACE_DUST = 1;
vertex Stroke traceVertex(const device Trace* traces [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Trace t = traces[i];
    const float light = t.ink.a;
    // What he raises lies in the field; he himself, and what nobody carries, are marks on the map of it, or on the photograph.
    const float3 ink = t.ink.rgb * min(light, BRIGHTEST);
    Stroke s = strokeAt(t.a, t.b, t.wide, t.tip, t.kind == TRACE_DUST ? seen(v, ink, daylight(v, flatOf(v)) * float3(0.62, 0.53, 0.40), 0.6) : t.kind == TRACE_BODY && v.optic != STRATEGIC ? mix(t.ink.rgb, float3(1), 0.4) / exposureOf(v) : marked(v, ink), corner, v);
    if (v.optic != STRATEGIC) s.ink.a *= saturate(light / 1.6);
    return s;
}
