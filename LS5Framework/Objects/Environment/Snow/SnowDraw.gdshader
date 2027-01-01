shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

#include "../ShelterMask.gdshaderinc"

uniform float radius;
uniform float inner;
uniform float size;
uniform float brightness;
uniform float density;
varying float opacity;

void vertex() {
	vec3 pos = (VIEW_MATRIX * MODEL_MATRIX[3]).xyz;
	float d = length(pos);
	opacity = exterior_visibility(MODEL_MATRIX[3].xyz) * COLOR.a * smoothstep(inner, inner * 1.32, d)
		* (1.0 - smoothstep(radius * 0.72, radius * 0.94, d))
		* smoothstep(COLOR.r - 0.04, COLOR.r + 0.04, density);
	if (opacity > 0.001) {
		float angle = COLOR.b * 6.283;
		vec2 axis = vec2(cos(angle), sin(angle));
		vec2 quad = VERTEX.xy * vec2(0.7 + 0.25 * sin(angle), 1.0);
		pos.xy += mat2(axis, vec2(-axis.y, axis.x)) * quad * size * (0.55 + COLOR.g);
		POSITION = PROJECTION_MATRIX * vec4(pos, 1.0);
	} else {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
}

void fragment() {
	float r = length(UV - 0.5);
	ALBEDO = vec3(0.92, 0.96, 1.0) * brightness;
	ALPHA = opacity * (1.0 - smoothstep(0.12, 0.5, r)) * 0.86;
}
