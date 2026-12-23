// The world in small, for the operator: each block of 4x4 grid cells in eight bytes.
//   matter / 2, dense matter / 2, the share of the matter that is firing, food x 2; the colour gene (period 2) as a direction
kernel void survey(texture2d<float> body [[texture(0)]], texture2d<float> tone [[texture(1)]], device uchar4* out [[buffer(0)]],
                   uint2 id [[thread_position_in_grid]], uint2 size [[threads_per_grid]]) {
    float matter = 0, dense = 0, firing = 0, food = 0;
    float2 hue = 0;
    for (uint k = 0; k < 16; k++) {
        uint2 p = id * 4 + uint2(k & 3, k >> 2);
        float4 b = body.read(p);
        float3 t = tone.read(p).xyz;
        matter += b.r; dense += b.g; food += t.z;
        firing += b.b > 0.3 * b.r ? b.r : 0;
        hue += b.r * float2(cos(M_PI_F * t.x), sin(M_PI_F * t.x));
    }
    float each = 1 / max(matter, 1e-4);
    uint i = (id.y * size.x + id.x) * 2;
    out[i] = uchar4(saturate(float4(matter / 32, dense / 32, firing * each, food / 8)) * 255 + 0.5);
    out[i + 1] = uchar4(float4((hue * each * 0.5 + 0.5) * 255 + 0.5, 0, 0));
}
