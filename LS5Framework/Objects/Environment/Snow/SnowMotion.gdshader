shader_type particles;
render_mode disable_velocity, keep_data;

uniform float radius;
uniform vec3 volume_center;
uniform vec3 drift;
uniform bool occlusion;

float hash(float x) {
	return fract(sin(x * 17.173 + 1.3) * 43758.5453);
}

void start() {
	if (CUSTOM.w == 0.0) {
		float i = float(INDEX);
		CUSTOM = vec4(hash(i), hash(i + 917.3), hash(i + 72.2), 1.0);
		TRANSFORM = mat4(1.0);
		TRANSFORM[3].xyz = volume_center + (CUSTOM.xyz * 2.0 - 1.0) * radius;
	}
}

void process() {
	float phase = CUSTOM.x * 6.283 + TIME * (1.2 + CUSTOM.y);
	vec3 velocity = drift + vec3(sin(phase), 0.0, cos(phase * 0.73)) * 0.42;
	velocity.y *= 0.7 + CUSTOM.z * 0.6;
	vec3 center = volume_center;
	vec3 offset = TRANSFORM[3].xyz + velocity * DELTA - center;
	if (any(greaterThan(abs(offset), vec3(radius)))) {
		offset = mod(offset + radius, radius * 2.0) - radius;
		CUSTOM.w = 1.0;
	} else if (occlusion && COLLIDED) {
		CUSTOM.w = -1.0;
	}
	TRANSFORM[3].xyz = center + offset;
	COLOR = vec4(fract(CUSTOM.x * 73.0), fract(CUSTOM.z * 31.0), fract(phase / 6.283), occlusion ? max(CUSTOM.w, 0.0) : 1.0);
}
