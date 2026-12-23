// The world in small, for the operator: each block in eight bytes.
//   matter / 2, dense matter / 2, the share of the matter that is firing, food x 2; the colour as a direction
kernel void survey(texture2d<float> body [[texture(0)]], texture2d<float> tone [[texture(1)]], device uchar4* out [[buffer(0)]],
                   uint2 id [[thread_position_in_grid]], uint2 size [[threads_per_grid]]) {
    const uint side = body.get_width() / size.x;
    float2 all = 0;
    float firing = 0;
    for (uint k = 0; k < side * side; k++) {
        float4 b = body.read(id * side + uint2(k % side, k / side));
        all += b.rg;
        firing += b.b > 0.3 * b.r ? b.r : 0;
    }
    float3 t = tone.read(uint2((float2(id) + 0.5) * float2(tone.get_width(), tone.get_height()) / float2(size))).xyz;
    uint i = (id.y * size.x + id.x) * 2;
    out[i] = uchar4(saturate(float4(all / float(side * side) / 2, firing / max(all.r, 1e-4), t.z * 2)) * 255 + 0.5);
    out[i + 1] = uchar4(float4((float2(cos(M_PI_F * t.x), sin(M_PI_F * t.x)) * 0.5 + 0.5) * 255 + 0.5, 0, 0));
}
