shader_type spatial;
// Alpha-scissor variant (floor grates, vent grilles, cable trays), double sided.
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

#define CUTOUT
#include "res://shaders/ship/ship_surface.gdshaderinc"
