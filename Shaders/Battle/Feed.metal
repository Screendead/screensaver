// The camera that looks down on a fight: what an aircraft's sensor makes of a picture that until now is light alone (Feed.swift). First what reaches the sensor, each of whose
// pixels is some way across, and the signal it sends; then that signal on the screen.

constexpr sampler sensed(filter::linear, mip_filter::linear, address::clamp_to_edge);
constant float3 GREYS = float3(0.30, 0.59, 0.11);

// Something soft without a grain or a direction to it, 0 to 1.
static inline float bankOf(float2 p, uint seed) {
    const float2 q = float2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8) * 2.1;
    return 0.55 * lattice(p + 0.35 * lattice(q, seed + 9), seed) + 0.28 * lattice(q, seed + 1) + 0.17 * lattice(p * 4.7, seed + 2);
}

// How deep each place is in the shadow of a cloud, and in haze. Neither has an edge, so a small map of them does for the whole picture.
kernel void overcast(texture2d<float, access::write> sky [[texture(0)]], constant Look& v [[buffer(0)]], constant float4& air [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    const float2 where = v.center + ((float2(id) + 0.5) / float2(sky.get_width(), sky.get_height()) - 0.5) * v.span, drift = float2(0.8, -0.35) * v.time;
    sky.write(float4(air.x * smoothstep(-0.02, 0.2, v.sun) * smoothstep(0.44, 0.64, bankOf((where - drift * 7) / air.z, 401)), air.y > 0 ? air.y * smoothstep(0.42, 0.75, bankOf((where - drift * 10) / 340 + 40, 402)) : 0, 0, 0), id);
}

// `air`: how dark the shadows of clouds are, how thick the mist lies, how many units across a bank of cloud is, and how much of the light the air lets through.
// `across`: how many of the screen's pixels one of the sensor's is across. rgb: the signal, 0 to 1 as a screen takes it. a: how far the light was past what the sensor can hold.
kernel void sense(texture2d<float> picture [[texture(0)]], texture2d<float, access::write> signal [[texture(1)]], texture2d<float> sky [[texture(2)]], constant Look& v [[buffer(0)]], constant float& across [[buffer(1)]],
                  constant float4& air [[buffer(2)]], constant float& grain [[buffer(3)]], uint2 id [[thread_position_in_grid]]) {
    const float2 size = v.out, at = (float2(id) + 0.5) * across, off = at / size - 0.5;
    // No lens is quite sharp, and less so towards its corners.
    const float far = 4 * dot(off, off), soft = (v.optic == THERMAL ? 1.15 : 0.80) * (1 + 0.3 * far) * across;
    float3 c = 0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) c += picture.sample(sensed, (at + float2(x, y) * soft) / size, level(0)).rgb * (x ? 1.0 : 2.0) * (y ? 1.0 : 2.0) / 16;
    if (v.optic == THERMAL) {
        // It has one channel, and what it holds is warmth. A cooled sensor is quiet, but its columns are never quite alike; and what is hotter than it was set for is flat white.
        // It sets its black by the ground, whatever that is.
        c *= smoothstep(-0.10, 0.30, dot(c, GREYS));
        const float past = max(dot(c, GREYS) - 1.0, 0.0);
        c = linearToSRGB(saturate(c * (1 - 0.16 * far)));
        c = saturate(0.02 + 1.04 * c);
        const uint frame = uint(max(v.time, 0.0) * 30);
        c += grain * (0.013 * gauss2(uint3(id, frame)).x + 0.006 * gauss2(uint3(id.x, 7, 9)).x);
        signal.write(float4(saturate(c), min(past, 3.0)), id);
        return;
    }
    c *= exposureOf(v) * 1.25;
    const float2 over = air.x > 0 ? sky.sample(sensed, at / size, level(0)).rg : float2(0);
    // The shadows of clouds, hundreds of metres wide, go over all of it, and fires burn on in them.
    c *= mix(float3(1), float3(0.66, 0.70, 0.77), over.r * saturate(2 - dot(c, GREYS)));
    const float past = max(dot(c, GREYS) - 1.1, 0.0);
    // Thousands of feet of air: it takes some of the light on its way up, and sends up the sky's instead, more so where the camera looks through more of it.
    // It is nowhere even, and towards the sun it shines.
    const float clear_ = air.w + 0.08 * off.y - 0.06 * over.g;
    c = c * clear_ + (skylight(v) * float3(1.0, 0.98, 0.92) + (air.y > 0 ? air.y * sunlight(v) * 0.05 * saturate(0.45 - dot(off, SUNWARD)) : 0)) * exposureOf(v) * 1.25 * (1 - clear_);
    c *= 1 - 0.13 * far;
    const float day = smoothstep(-0.10, 0.12, v.sun), grey = dot(c, GREYS);
    c = mix(float3(grey), c, mix(0.30, 0.78, day));
    // It holds a short range of light: a soft shoulder, and then flat white.
    const float knee = 0.55;
    c = select(knee + (1 - knee) * (1 - exp(-(c - knee) / (1 - knee) * 1.25)), c, c < knee);
    c = linearToSRGB(saturate(c));
    // Set for the middle of what it sees, and harder than the eye.
    c = saturate(0.40 + 1.22 * (c - 0.385));
    // Its grain, new in every frame of thirty a second: strongest where there is little light.
    const uint frame = uint(max(v.time, 0.0) * 30);
    const float dark = 1 - dot(c, GREYS), often = (0.008 + 0.014 * dark * dark) * mix(1.8, 1.0, day) * (air.x < 0 ? 0.45 : 1.0);
    const float2 one = gauss2(uint3(id, frame)), two = gauss2(uint3(id, frame + 0x40000000u));
    c += grain * often * (0.9 * one.x + 0.45 * float3(one.y, two.x, two.y));
    signal.write(float4(saturate(c), min(past, 3.0)), id);
}

// The same signal on the screen: colour coarser than brightness, the camera's own sharpening, which leaves a faint rim along strong edges, and what was too bright spilling a little.
kernel void feed(texture2d<float> signal [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant Look& v [[buffer(0)]], constant float& across [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    const float2 q = (float2(id) + 0.5) / v.out;
    const float4 here = across > 1 ? smoothAt(signal, q, float2(1)) : signal.read(id), near = signal.sample(sensed, q, level(1.2));
    const float bright = dot(here.rgb, GREYS), about = dot(near.rgb, GREYS);
    const float3 hue = signal.sample(sensed, q, level(1.6)).rgb;
    const float sharp = bright + clamp(0.6 * (bright - about), -0.10, 0.10);
    const float spill = 0.30 * near.a + 0.35 * signal.sample(sensed, q, level(2.2)).a + 0.25 * signal.sample(sensed, q, level(3.2)).a;
    float3 c = srgbToLinear(saturate(sharp + hue - dot(hue, GREYS)));
    c += spill * (v.optic == THERMAL ? float3(0.5) : float3(1.0, 0.93, 0.80));
    // White is white; only what burnt the sensor out is a little more, where the screen has room.
    c = min(c, 1 + saturate(here.a) * (min(v.headroom, 1.8) - 1));
    const float open = smoothstep(0.0, 1.0, v.dawn) * (1 - smoothstep(0.0, 0.95, v.dusk));
    c *= open * open * lit(v);
    out.write(float4(v.encoded ? linearToSRGB(saturate(c)) : c, 1), id);
}
