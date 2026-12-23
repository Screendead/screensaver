// The microscope's shaders, a library of their own (Microscope.metallib): cultures that grow by local rules alone, and the flat
// line drawing they are seen through. Nothing here knows what a cell is.
#include <metal_stdlib>
using namespace metal;

#include "../Common/Color.metal"
#include "Common.metal"
#include "Drawing.metal"
#include "Specks.metal"
#include "Water.metal"
#include "Survey.metal"
#include "Neural.metal"
#include "Dividing.metal"
#include "Soup.metal"
#include "../Passes/Capture.metal"
