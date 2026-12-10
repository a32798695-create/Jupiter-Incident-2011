shader_type spatial;
// Opaque ship architecture surface: tintable tiling PBR + baked AO/dirt + edge wear.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/ship/ship_surface.gdshaderinc"
