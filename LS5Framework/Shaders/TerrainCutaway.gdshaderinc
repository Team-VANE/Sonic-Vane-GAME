instance uniform vec4 cutaway_focus = vec4(0.0);
instance uniform bool cutaway_blocked = false;
const float radius = 0.42;
const float depth_margin = 0.055;

uniform sampler2D base_texture : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D pixel_texture : source_color, hint_default_white, filter_nearest_mipmap, repeat_enable;
uniform bool pixel_filter = false;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec4 uv_transform = vec4(1.0, 1.0, 0.0, 0.0);
uniform bool use_vertex_color = false;
uniform vec3 glow : source_color = vec3(0.0);
uniform float glow_energy = 0.0;
uniform float roughness = 1.0;
uniform float metallic = 0.0;
uniform int culling = 0;
uniform float alpha_cutoff = 0.0;

#ifdef CUTAWAY_MAPPED
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_strength = 0.0;
uniform sampler2D surface_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 roughness_mask = vec4(0.0);
uniform vec4 metallic_mask = vec4(0.0);
#endif

void vertex() {
	UV = UV * uv_transform.xy + uv_transform.zw;
}

void fragment() {
	if ((culling == 0 && !FRONT_FACING) || (culling == 1 && FRONT_FACING)) { discard; }
	float opening = cutaway_focus.w;
	if (opening > 0.0) {
		vec3 focus = (VIEW_MATRIX * vec4(cutaway_focus.xyz, 1.0)).xyz;
		float z = -VERTEX.z;
		float player_z = -focus.z;
		if (player_z > 0.1 && z < player_z - depth_margin) {
			// Project both points in units of viewport height.
			float focal = abs(PROJECTION_MATRIX[1][1]) * 0.5;
			vec2 offset = (VERTEX.xy / max(z, 0.001) - focus.xy / player_z) * focal;
			float core = clamp(1.5 * focal / player_z, 0.12, 0.39);
			float t = smoothstep(0.0, 1.0, opening);
			float inner = max(cutaway_blocked ? core : 0.0, max(core, radius * 0.57) * t);
			float outer = max(inner + 0.04, max(radius, core + 0.09) * sqrt(t));
			float cut = 1.0 - smoothstep(inner, outer, length(offset));
			float threshold = fract(52.982 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
			cut *= smoothstep(depth_margin, 0.62, player_z - z);
			if (cut > threshold) { discard; }
		}
	}
	vec4 base = tint * (pixel_filter ? texture(pixel_texture, UV) : texture(base_texture, UV));
	if (use_vertex_color) { base *= COLOR; }
	if (base.a < alpha_cutoff) { discard; }
#ifdef CUTAWAY_ALPHA
	ALPHA = base.a;
#endif
	ALBEDO = base.rgb;
	ROUGHNESS = roughness;
	METALLIC = metallic;
#ifdef CUTAWAY_MAPPED
	NORMAL_MAP = texture(normal_texture, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	vec4 surface = texture(surface_texture, UV);
	ROUGHNESS *= 1.0 + dot(surface - vec4(1.0), roughness_mask);
	METALLIC *= 1.0 + dot(surface - vec4(1.0), metallic_mask);
#endif
	EMISSION = glow * glow_energy;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
