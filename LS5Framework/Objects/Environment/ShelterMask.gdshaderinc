uniform int water_count = 0;
uniform vec4 water_types;
uniform vec4 water_rows[12];
uniform int shelter_sectors = 0;
uniform vec3 shelter_origin;
uniform float shelter_edges[16];

float exterior_visibility(vec3 world_position) {
	for (int i = 0; i < water_count; i++) {
		vec4 p = vec4(world_position, 1.0);
		vec3 q = vec3(dot(water_rows[i*3], p), dot(water_rows[i*3+1], p), dot(water_rows[i*3+2], p));
		if (all(lessThanEqual(abs(q), vec3(1.0)))) {
			if (water_types[i] == 0.0 || (water_types[i] == 1.0 ? dot(q,q) : dot(q.xz,q.xz)) <= 1.0) {
				return 0.0;
			}
		}
	}
	if (shelter_sectors == 0) {
		return 1.0;
	}
	vec2 offset = world_position.xz - shelter_origin.xz;
	float radius = length(offset);
	if (shelter_sectors < 0 || radius < 0.1) {
		return 0.0;
	}
	float angle = atan(offset.y, offset.x) / TAU;
	float coordinate = angle * float(shelter_sectors);
	float nearest = floor(coordinate + 0.5);
	int sector = int(mod(nearest, float(shelter_sectors)));
	float edge = shelter_edges[sector];
	float offset_angle = coordinate - nearest;
	int adjacent = (sector + (offset_angle < 0.0 ? shelter_sectors - 1 : 1)) % shelter_sectors;
	float neighbor = shelter_edges[adjacent];
	float fade = 1.0;
	if (neighbor < 9999.0 && edge < 9999.0) {
		edge = mix(edge, neighbor, abs(offset_angle));
	} else {
		fade = 1.0 - smoothstep(0.38, 0.5, abs(offset_angle));
	}
	return fade * smoothstep(edge, edge + 1.25, radius);
}
