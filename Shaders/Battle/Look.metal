// How one display looks at a fight (Look, in Sources/Strata/Battle/Look.swift).
struct Look {
    float2 center, span;        // units
    float2 out;                 // picture pixels
    float line;                 // a point of a 1728-point screen and a quarter, in picture pixels
    float part;                 // how far on from the last tick towards the next
    float time;                 // seconds since the battle began, for whoever looks on
    float dawn, dusk;           // how far the battle has come up out of the dark, and gone back into it, each 0 to 1
    float headroom;             // how many times white the screen can show, 1 if no more than white
    uint encoded;               // the target holds sRGB-encoded numbers, not linear light
    uint n;                     // the last tick
    float rate;                 // ticks a second, for whoever looks on
    uint optic;                  // STRATEGIC, SATELLITE, THERMAL (Optic.metal)
    float sun;                  // how high the sun stands: 1 at noon, 0 on the horizon, below that it is night
    float metre;                // units in a metre
    float2 sunward;             // for a camera: which way the light travels over the field
    float warm;                 // for the thermal sight: how far it sets its black by the ground the day has warmed, 0 to 1, so that what lives stands out
    float dark;                 // how far the light has been taken away while something goes by that is not shown, 0 to 1
};
// Seconds since something came about in tick `born`, for whoever looks on: what happens in a tick is seen between the last one and it.
static inline float since(uint born, constant Look& v) { return (float(v.n) + v.part - float(born)) / v.rate; }
static inline float lit(constant Look& v) { return pow(1 - smoothstep(0.0, 1.0, v.dark), 2.0); }
static inline float2 onScreen(float2 at, constant Look& v) { return (at - v.center) / v.span * float2(2, -2); }
static inline float pixelsPerUnit(constant Look& v) { return v.out.x / v.span.x; }

struct Whole { float4 at [[position]]; };
vertex Whole wholeVertex(uint i [[vertex_id]]) { return { float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1) }; }
