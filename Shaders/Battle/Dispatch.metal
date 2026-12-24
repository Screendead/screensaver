// Messages on their way (Couriers.Trace): strokes of whoever carries them, what he raises behind him, and the lines and rings that nobody carries.
struct Trace { float2 a, b; float4 ink; float wide, tip; uint kind, spare; };
constant uint TRACE_BODY = 0, TRACE_DUST = 1;
vertex Stroke traceVertex(const device Trace* traces [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const Trace t = traces[i];
    const float light = t.ink.a;
    // Seen from above, a rider is dark and his dust is pale; a line on the map is a line on the photograph too.
    const float3 skin = t.kind == TRACE_BODY ? mix(t.ink.rgb, float3(0.95), 0.6) : t.kind == TRACE_DUST ? daylight(v, 0.9) * float3(0.62, 0.53, 0.40) : mix(t.ink.rgb, float3(0.9), 0.7);
    Stroke s = strokeAt(t.a, t.b, t.wide, t.tip, seen(v, t.ink.rgb * min(light, BRIGHTEST), skin, t.kind == TRACE_BODY ? 1.2 : t.kind == TRACE_DUST ? 0.6 : 0.9), corner, v);
    if (v.optic != STRATEGIC) s.ink.a *= saturate(light / 1.6);
    return s;
}
