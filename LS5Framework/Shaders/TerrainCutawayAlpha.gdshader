shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;

#define CUTAWAY_ALPHA
#include "res://LS5Framework/Shaders/TerrainCutaway.gdshaderinc"
