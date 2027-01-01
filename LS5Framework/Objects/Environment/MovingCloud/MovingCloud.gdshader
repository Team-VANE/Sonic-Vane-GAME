shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform sampler2D cloud_texture : source_color, repeat_enable, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform float brightness : hint_range(0.0, 4.0) = 1.0;
uniform vec2 repetitions = vec2(2.0);
uniform vec2 texture_offset = vec2(0.0);
uniform float edge_fade : hint_range(0.0, 0.5) = 0.2;
uniform float density : hint_range(0.0, 2.0) = 0.8;
uniform float threshold : hint_range(0.0, 0.99) = 0.0;
uniform float softness : hint_range(0.001, 1.0) = 0.35;
instance uniform vec2 drift = vec2(0.0);

void fragment() {
	vec4 cloud = texture(cloud_texture, UV * repetitions + texture_offset + drift);
	vec2 rim = min(UV, 1.0 - UV);
	float fade = edge_fade > 0.0 ? smoothstep(0.0, edge_fade, min(rim.x, rim.y)) : 1.0;
	float mask = smoothstep(threshold, threshold + softness, cloud.a);
	ALBEDO = cloud.rgb * tint.rgb * brightness;
	ALPHA = clamp(cloud.a * mask * density, 0.0, 1.0) * tint.a * fade;
}
