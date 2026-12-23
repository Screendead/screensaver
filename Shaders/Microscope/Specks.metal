// What a culture is seen as: specks, hundreds of thousands of them, that ride its currents and leave trails. Nothing glows: a
// trail does not spread as light does, it cools from its own neon towards blue and falls apart into grains.

// A speck of a culture's matter. It is born where there is matter, the likelier the more there is, goes where the matter goes,
// and is lost where the matter thins out.
struct Mote { float2 at; float age, life; half4 ink; };    // ink: a: how large
struct Drift { uint count, n; float ticks, jitter, crowd, rest; };
kernel void drift(device Mote* m [[buffer(0)]], constant View& v [[buffer(1)]], constant Drift& r [[buffer(2)]],
                  texture2d<float> body [[texture(0)]], texture2d<float> tone [[texture(1)]], texture2d<float> flow [[texture(2)]], uint i [[thread_position_in_grid]]) {
    Mote a = m[i];
    Dice d(i + r.n * r.count, v.seed + 311);
    float2 w = a.at / v.grid;
    float4 b = body.sample(wrap, w, level(0));
    a.age += r.ticks / 60;
    if (a.age > a.life || b.r < 0.12) {
        a.life = 0;
        a.ink = 0;
        for (int k = 0; k < 6 && a.life == 0; k++) {
            float2 u = float2(d.uniform(), d.uniform());
            float m = body.sample(wrap, u, level(0)).r;
            if (d.uniform() * r.crowd > m) continue;
            float g = tone.read(uint2(u * float2(tone.get_width(), tone.get_height()))).x;
            if (g < 0) continue;
            a.at = u * v.grid;
            a.age = 0;
            a.life = 0.6 + 2.5 * d.uniform();
        }
    } else {
        a.at += flow.sample(wrap, w, level(0)).xy * r.ticks + float2(d.normal(), d.normal()) * r.jitter * sqrt(r.ticks);
        a.at -= v.grid * floor(a.at / v.grid);
    }
    if (a.life > 0) {
        float2 p = a.at / v.grid;
        float4 here = body.sample(wrap, p, level(0));
        float g = tone.read(uint2(p * float2(tone.get_width(), tone.get_height()))).x, s = here.b / max(here.r, 0.05);
        float3 c = lineageColor(max(g, 0.0));
        // Dense matter shows the stain across the wheel; what fires burns in its own colour, far brighter than white, for as long as
        // it does.
        c = mix(c, counterstain(c), step(v.core, here.g));
        c *= mix(r.rest, BRIGHTEST, smoothstep(v.firing - 0.2, v.firing + 0.3, s));
        a.ink = half4(half3(c), half(saturate(4 * min(a.age, a.life - a.age))));
    }
    m[i] = a;
}
vertex Speck moteVertex(const device Mote* m [[buffer(0)]], constant View& v [[buffer(1)]], uint i [[vertex_id]]) {
    const Mote a = m[i];
    return speck(a.at, a.life > 0 ? 0.62 * v.line * float(a.ink.a) : 0, float3(a.ink.rgb), v);
}

// The trails as they were a frame ago, a little cooler. The view moves by whole pixels (Dish.draw), so each comes from one other and
// a trail stays as sharp as it was drawn.
struct Trail { float2 center, span; packed_float3 cool; float ticks, floor; };
kernel void fade(texture2d<float> old [[texture(0)]], texture2d<float, access::write> trail [[texture(1)]], constant View& v [[buffer(0)]],
                 constant Trail& t [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float2 d = v.center + ((float2(id) + 0.5) / v.out - 0.5) * v.span - t.center;
    d -= v.grid * round(d / v.grid);
    const float2 from = (d / t.span + 0.5) * v.out;
    const float3 c = all(from >= 0) && all(from < v.out) ? old.read(uint2(from)).rgb : 0;
    trail.write(float4(max(c * pow(float3(t.cool), t.ticks) - t.floor * t.ticks, 0), 1), id);
}
