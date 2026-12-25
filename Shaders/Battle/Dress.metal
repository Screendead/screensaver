// What they wear and carry in the other ages (StrataCore's Dress). A shield, half as thick and half as wide, where it is held, and how round; what covers the head, and
// how wide; what the shoulders are covered with, and how much of it is their side's cloth; and what is in their hands, half as long and half as wide, and where.
struct Dress { float2 shield, held; float round_; float hat; float3 metal, coat; float cloth; float2 arms, grip; float bow, mount; };
constant float3 BRONZE = float3(0.20, 0.125, 0.045), IRON = float3(0.13, 0.13, 0.14), WOOD = float3(0.10, 0.07, 0.04), KHAKI = float3(0.085, 0.080, 0.045);
constant Dress DRESSES[16] = {
    { 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0 },
    { float2(0.17, 0.78), float2(0.68, -0.06), 0.1, 0.34, BRONZE, float3(0.124, 0.093, 0.062), 0.4, 0, 0, 0, 0 },                                              // tower shield
    { float2(0.13, 0.40), float2(0.52, -0.52), 1, 0.34, BRONZE, float3(0.13, 0.0806, 0.0496), 0.5, float2(0.75, 0.07), float2(0.85, 0.48), 0, 0 },              // axe
    { 0, 0, 0, 0.30, float3(0.045, 0.03, 0.022), float3(0.143, 0.105, 0.0682), 0.65, 0, 0, 0.95, 0 },                                                          // bow
    { float2(0.15, 0.62), float2(0.60, -0.20), 0, 0.33, IRON, float3(0.105, 0.0992, 0.093), 0.35, float2(0.55, 0.06), float2(0.75, 0.62), 0, 0 },               // legionary
    { float2(0.16, 0.50), float2(0.50, -0.25), 1, 0.34, BRONZE, float3(0.174, 0.155, 0.118), 0.45, 0, 0, 0, 0 },                                               // phalangite
    { 0, 0, 0, 0.30, float3(0.05, 0.035, 0.025), float3(0.155, 0.124, 0.0868), 0.7, float2(0.5, 0.03), float2(0.6, 0.6), 0, 0 },                                // slinger
    { 0, 0, 0, 0.36, float3(0.211, 0.211, 0.217), float3(0.167, 0.167, 0.174), 0.5, float2(0.85, 0.055), float2(0.95, 0.35), 0, 0 },                              // plate
    { 0, 0, 0, 0.44, IRON, float3(0.124, 0.105, 0.0744), 0.75, 0, 0, 0, 0 },                                                                                    // pikeman's jack and kettle hat
    { float2(0.11, 0.80), float2(1.05, 0), 0, 0.42, IRON, float3(0.105, 0.0806, 0.0558), 0.7, float2(0.5, 0.07), float2(0.55, 0.2), 0.55, 0 },                   // crossbow behind its pavise
    { 0, 0, 0, 0.42, float3(0.075, 0.075, 0.055), KHAKI, 0.28, float2(1.25, 0.075), float2(0.95, 0.42), 0, 0 },                                             // rifle and steel helmet
    { 0, 0, 0, 0.42, float3(0.075, 0.075, 0.055), KHAKI, 0.28, float2(1.5, 0.12), float2(1.35, 0), 0, 0 },                                                  // machine gun, and the two who serve it
    { 0, 0, 0, 0.40, float3(0.08, 0.085, 0.055), float3(0.075, 0.075, 0.05), 0.25, float2(1.0, 0.075), float2(0.85, 0.42), 0, 0 },                        // squad
    { 0, 0, 0, 0.40, float3(0.08, 0.085, 0.055), float3(0.075, 0.075, 0.05), 0.25, float2(1.5, 0.21), float2(0.9, 0.35), 0, 0 },                          // a tube on the shoulder, or a case of drones
    { 0, 0, 0, 0.34, BRONZE, float3(0.136, 0.105, 0.0744), 0.7, 0, 0, 0, 1 },                                                                                   // rider
    { 0, 0, 0, 0.36, float3(0.211, 0.211, 0.217), float3(0.167, 0.167, 0.174), 0.55, 0, 0, 0, 2 },                                                                // knight, his horse in his colours
};
