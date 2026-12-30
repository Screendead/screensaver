// The sheet of glass, a map of which crack runs through each unit square of it, and the lamps round it. Its own unit is a 1117th of its height.
constant uint PIECES = 16384;               // Cracks.most
constant uint ROOM = 120000;                // strips of light of each kind that there is room for: Pane.room
constant int BLOCK = 8;                     // units a side of the blocks that tell where the map is empty: Pane.block
constant float CLOSING = 0.5;               // Cracks.closing
constant float FADES = 2600;                // units over which the glass takes most of a beam

// A piece of a crack (Pane.Shard), with what it has at either end. Times are seconds since: negative, it is still to come.
struct Shard {
    packed_float2 a, b;
    float young;                            // since it broke; -1 for none
    float full[2];                          // since the melt reached either end
    float heading[2], lean[2], open[2];
    float gap, wedge, pitch, along, force;  // Cracks.Piece
    float tree;                             // which crack it is a piece of, of the last thousand or so
};
enum : uint { LASER = 0, POINT = 1, SOFT = 2 };
// `rays` of light from number `first` on, each `hues`th at the same place and of another colour.
struct Lamp { float2 at; float way, wide, hue, band, power, spread; uint kind, rays, first, hues; };
struct Moment {
    float2 out, sheet;                      // the picture in pixels, the sheet in its units
    float fine;                             // pixels a unit
    float dt;                               // seconds since the last picture
    uint lamps, rays;
    Lamp lamp[12];
};
// A strip of light, from crack to crack. It is as wide as |wide + widens * t| at t units from its beginning, and |fan + fans * t| more for the
// colours between its own and the next one's.
struct Strip { float2 at, way; float far, wide, widens, fan, fans, power, hue, pad; };

// 0 is red, 650 nm, and 1 violet, 410 nm; the colours between are bent towards neon.
static inline float3 hueOf(float l) {
    const float3 c[7] = { float3(1, 0, .16), float3(1, .26, 0), float3(1, .82, 0), float3(.08, 1, .1), float3(0, .85, 1), float3(.06, .16, 1), float3(.62, 0, 1) };
    const float k = saturate(l) * 6;
    const int i = min(int(k), 5);
    return mix(c[i], c[i + 1], k - i);
}
// How far the melt has closed a piece, `v` of the way along it.
static inline float wetness(float a, float b, float v) { return smoothstep(0.0, 0.35, mix(a, b, v)); }
// How much of a crack there is for light that has come `gone` units from its lamp. A lamp has some size, and is not all on one side of a crack and then, a
// frame later, all on the other: so a crack gives way close to one.
static inline float standing(float gone) { return smoothstep(0.0, 24.0, gone); }

kernel void wipe(device uint4* what [[buffer(0)]], uint i [[thread_position_in_grid]]) { what[i] = 0; }
