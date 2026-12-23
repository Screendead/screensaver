// What a culture is seen as: specks, hundreds of thousands of them, that ride its currents and leave trails. Nothing glows: a
// trail does not spread as light does, it cools from its own neon towards blue and goes out.

// A flat round point `radius` pixels wide either side, solid, so it hides what it lies on and nothing mixes; one too small for the
// pixels is thinner instead, or it would wink as it crossed them.
struct Speck { float4 at [[position]]; float box [[point_size]]; float radius [[flat]]; float4 ink [[flat]]; };
static inline Speck speck(float2 at, float radius, float3 ink, constant View& v) {
    float2 o = at - v.center;
    o -= v.grid * round(o / v.grid);
    const float drawn = max(radius, 0.8);
    return { float4(o / v.span * float2(2, -2), radius > 0 ? 0 : -9, 1), 2 * drawn + 2, drawn, float4(ink, pow(radius / drawn, 2)) };
}
fragment float4 speckFragment(Speck in [[stage_in]], float2 p [[point_coord]]) {
    const float a = in.ink.a * saturate(in.radius + 0.5 - length(p - 0.5) * (2 * in.radius + 2));
    return float4(in.ink.rgb * a, a);
}

// A speck of a culture's matter. It is born where there is matter, the likelier the more there is, goes where the matter goes,
// and is lost where the matter thins out. body: r matter, g dense matter, b signal x matter (signal -1 at rest to 1 firing), a the
// colour gene, on its loop, of whoever holds the place, or -1.
struct Mote { float2 at; float age, life; half4 ink; };    // ink: a: how large
struct Drift { float2 grid; uint count, n, seed; float ticks, jitter, crowd, glow; };
kernel void drift(device Mote* m [[buffer(0)]], constant Drift& r [[buffer(1)]], texture2d<float> body [[texture(0)]], texture2d<float> flow [[texture(1)]],
                  uint i [[thread_position_in_grid]]) {
    Mote a = m[i];
    Dice d(i + r.n * r.count, r.seed + 311);
    const float2 size = float2(body.get_width(), body.get_height());
    const float2 w = a.at / r.grid;
    a.age += r.ticks / 60;
    if (a.age > a.life || body.sample(wrap, w, level(0)).r < 0.12) {
        a.life = 0;
        a.ink = 0;
        for (int k = 0; k < 6 && a.life == 0; k++) {
            const float2 u = float2(d.uniform(), d.uniform());
            const float4 b = body.read(uint2(u * size));
            if (d.uniform() * r.crowd > b.r || b.a < 0) continue;
            a.at = u * r.grid;
            a.age = 0;
            a.life = 0.6 + 2.5 * d.uniform();
        }
    } else {
        a.at += flow.sample(wrap, w, level(0)).xy * r.ticks + float2(d.normal(), d.normal()) * r.jitter * sqrt(r.ticks);
        a.at -= r.grid * floor(a.at / r.grid);
    }
    if (a.life > 0) {
        const float2 p = a.at / r.grid;
        const float4 here = body.sample(wrap, p, level(0));
        const float3 skin = lineageColor(max(body.read(uint2(p * size)).a, 0.0));
        // Dense matter shows the stain across the wheel; what fires burns in its own colour, far brighter than white, for as long as
        // it does.
        const float3 c = here.g > 0.5 ? counterstain(skin) : skin;
        const float light = mix(r.glow, BRIGHTEST, smoothstep(0.1, 0.6, here.b / max(here.r, 0.05)));
        a.ink = half4(half3(c * light), half(saturate(4 * min(a.age, a.life - a.age))));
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
