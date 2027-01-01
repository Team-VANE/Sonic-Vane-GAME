shader_type spatial;
render_mode cull_disabled;

uniform vec4 pulse_color : source_color;

void fragment() {
	float intensity = 1.375 + 0.625 * sin(TIME * TAU / 0.65);
	ALBEDO = pulse_color.rgb * 0.25;
	EMISSION = pulse_color.rgb * intensity;
}
