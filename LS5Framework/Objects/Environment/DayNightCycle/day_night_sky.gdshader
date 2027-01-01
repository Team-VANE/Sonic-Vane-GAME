shader_type sky;
render_mode use_half_res_pass;

uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_direction = vec3(0.0, -1.0, 0.0);
uniform vec3 zenith_color : source_color = vec3(0.12, 0.38, 0.9);
uniform vec3 horizon_color : source_color = vec3(0.62, 0.78, 1.0);
uniform vec3 ground_color : source_color = vec3(0.035, 0.028, 0.025);
uniform float ground_visibility : hint_range(0.0, 1.0) = 1.0;
uniform vec3 sun_color : source_color = vec3(1.0, 0.92, 0.78);
uniform vec3 moon_color : source_color = vec3(0.72, 0.82, 1.0);
uniform vec3 cloud_light_color : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 cloud_shadow_color : source_color = vec3(0.35, 0.42, 0.52);

uniform float rayleigh_strength : hint_range(0.0, 8.0) = 2.0;
uniform float mie_strength : hint_range(0.0, 2.0) = 0.08;
uniform float mie_eccentricity : hint_range(-0.99, 0.99) = 0.8;
uniform float turbidity : hint_range(0.1, 20.0) = 4.0;
uniform float sun_angular_radius = 0.004625;
uniform float sun_disk_intensity = 18.0;
uniform float moon_angular_radius = 0.00454;
uniform float moon_disk_intensity = 1.2;
uniform float moon_phase : hint_range(0.0, 1.0) = 0.5;
uniform float star_visibility : hint_range(0.0, 1.0) = 0.0;
uniform float star_intensity = 1.4;
uniform float star_scale = 720.0;
uniform float star_density : hint_range(0.0, 1.0) = 0.28;
uniform float star_lower_hemisphere_visibility : hint_range(0.0, 1.0) = 0.0;
uniform vec3 star_cool_color : source_color = vec3(0.62, 0.72, 1.0);
uniform vec3 star_warm_color : source_color = vec3(1.0, 0.88, 0.68);

uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.35;
uniform float cloud_density : hint_range(0.0, 1.0) = 0.82;
uniform float cloud_softness : hint_range(0.01, 0.5) = 0.12;
uniform float cloud_scale = 3.2;
uniform float cloud_detail = 0.72;
uniform float cloud_light_absorption : hint_range(0.0, 1.0) = 0.42;
uniform float cloud_volume_depth : hint_range(0.0, 4.0) = 0.0;
uniform int cloud_volume_steps : hint_range(1, 4) = 1;
uniform float cloud_optical_density : hint_range(0.1, 4.0) = 1.0;
uniform float cloud_core_shadow_strength : hint_range(0.0, 1.0) = 0.0;
uniform float cloud_edge_light_strength : hint_range(0.0, 2.0) = 1.0;
uniform vec2 cloud_offset = vec2(0.0);
uniform float lower_layer_height : hint_range(0.001, 0.25) = 0.022;
uniform float upper_layer_amount : hint_range(0.0, 1.0) = 0.12;
uniform float upper_layer_height : hint_range(0.002, 0.5) = 0.07;
uniform float upper_layer_scale : hint_range(0.1, 4.0) = 0.62;
uniform float upper_layer_wind_multiplier : hint_range(0.0, 5.0) = 1.45;
uniform float distance_fade_start : hint_range(0.0, 0.99) = 0.82;
uniform float distance_fade_end : hint_range(0.01, 1.0) = 0.995;
uniform float distance_haze_strength : hint_range(0.0, 1.0) = 0.78;
uniform bool above_horizon_clouds_enabled = true;
uniform bool below_horizon_clouds_enabled = true;
uniform float below_horizon_visibility : hint_range(0.0, 1.0) = 0.0;
uniform float below_horizon_fade_depth : hint_range(0.01, 1.0) = 0.35;
uniform float below_horizon_scale : hint_range(0.25, 8.0) = 1.0;
uniform float below_horizon_detail : hint_range(0.0, 2.0) = 1.0;
uniform float below_horizon_curvature : hint_range(0.1, 4.0) = 1.0;
uniform float below_horizon_haze_strength : hint_range(0.0, 1.0) = 0.72;

float hash13(vec3 value) {
	value = fract(value * 0.1031);
	value += dot(value, value.yzx + 33.33);
	return fract((value.x + value.y) * value.z);
}


float value_noise(vec3 position) {
	vec3 cell = floor(position);
	vec3 local = fract(position);
	local = local * local * (3.0 - 2.0 * local);

	float n000 = hash13(cell + vec3(0.0, 0.0, 0.0));
	float n100 = hash13(cell + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(cell + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(cell + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(cell + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(cell + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(cell + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(cell + vec3(1.0, 1.0, 1.0));

	float x00 = mix(n000, n100, local.x);
	float x10 = mix(n010, n110, local.x);
	float x01 = mix(n001, n101, local.x);
	float x11 = mix(n011, n111, local.x);
	return mix(mix(x00, x10, local.y), mix(x01, x11, local.y), local.z);
}


float cloud_fbm(vec3 position) {
	float sum = 0.0;
	float weight = 0.55;
	mat3 rotation = mat3(
		vec3(0.00, 0.80, 0.60),
		vec3(-0.80, 0.36, -0.48),
		vec3(-0.60, -0.48, 0.64)
	);
	for (int octave = 0; octave < 4; octave++) {
		sum += value_noise(position) * weight;
		position = rotation * position * 2.03 + vec3(7.1, 3.8, 5.4);
		weight *= 0.5;
	}
	return sum;
}


vec4 cloud_shell_sample(vec3 direction, float layer_height, float layer_scale, float wind_multiplier) {
	float safe_height = max(layer_height, 0.001);
	float shell_radius = 1.0 + safe_height;
	vec3 ray_origin = vec3(0.0, 1.0, 0.0);
	float origin_projection = dot(ray_origin, direction);
	float intersection_term = origin_projection * origin_projection - dot(ray_origin, ray_origin) + shell_radius * shell_radius;
	float travel_distance = -origin_projection + sqrt(max(intersection_term, 0.0));
	vec3 shell_normal = (ray_origin + direction * max(travel_distance, 0.0)) / shell_radius;
	float horizon_distance = sqrt(max(2.0 * safe_height + safe_height * safe_height, 0.0001));
	float footprint_scale = 1.0 / horizon_distance;
	vec3 tangent_coordinates = vec3(shell_normal.x, shell_normal.y - 1.0, shell_normal.z) * footprint_scale;
	vec3 coordinates = tangent_coordinates * cloud_scale * layer_scale + vec3(cloud_offset.x, 0.0, cloud_offset.y) * wind_multiplier;
	float distance_ratio = clamp(travel_distance / horizon_distance, 0.0, 1.0);
	return vec4(coordinates, distance_ratio);
}


vec4 cloud_deck_sample(vec3 direction, float layer_height, float layer_scale, float wind_multiplier) {
	vec3 mirrored_direction = vec3(direction.x, abs(direction.y), direction.z);
	float curved_layer_height = max(layer_height * below_horizon_curvature, 0.001);
	return cloud_shell_sample(mirrored_direction, curved_layer_height, layer_scale * below_horizon_scale, wind_multiplier);
}


float rayleigh_phase(float cosine) {
	return 0.0596831 * (1.0 + cosine * cosine);
}


float mie_phase(float cosine, float eccentricity) {
	float g2 = eccentricity * eccentricity;
	float denominator = pow(max(1.0 + g2 - 2.0 * eccentricity * cosine, 0.001), 1.5);
	return 0.1193662 * (1.0 - g2) * (1.0 + cosine * cosine) / ((2.0 + g2) * denominator);
}


vec3 atmosphere_color(vec3 direction) {
	float above_horizon = clamp(direction.y, 0.0, 1.0);
	float horizon_blend = pow(above_horizon, 0.32);
	vec3 base_sky = mix(horizon_color, zenith_color, horizon_blend);
	float view_air_mass = 1.0 / max(0.08, above_horizon + 0.12);
	float sun_cosine = clamp(dot(direction, sun_direction), -1.0, 1.0);
	float sun_height = smoothstep(-0.16, 0.08, sun_direction.y);
	float haze = mie_phase(sun_cosine, mie_eccentricity) * mie_strength * turbidity;
	float molecular = rayleigh_phase(sun_cosine) * rayleigh_strength;
	vec3 extinction = exp(-vec3(0.12, 0.07, 0.035) * view_air_mass * turbidity * 0.12);
	vec3 scattered = base_sky * extinction;
	scattered += zenith_color * molecular * 0.15 * sun_height;
	scattered += sun_color * haze * 0.18 * sun_height;
	return max(scattered, vec3(0.0));
}


float star_field(vec3 direction) {
	vec3 cell = floor(direction * star_scale);
	float star = hash13(cell);
	float threshold = mix(1.0, 0.975, star_density);
	float brightness = pow(max(star - threshold, 0.0) / max(1.0 - threshold, 0.0001), 6.0);
	float twinkle = 0.72 + hash13(cell + 19.7) * 0.55;
	return brightness * twinkle;
}


vec3 celestial_color(vec3 direction, vec3 sky_color) {
	float sun_cosine = dot(direction, sun_direction);
	float sun_inner = cos(sun_angular_radius);
	float sun_outer = cos(sun_angular_radius * 1.35);
	float sun_disk = smoothstep(sun_outer, sun_inner, sun_cosine);
	float sun_glow = pow(max(sun_cosine, 0.0), 512.0) * smoothstep(-0.12, 0.02, sun_direction.y);
	vec3 result = sky_color + sun_color * (sun_disk * sun_disk_intensity + sun_glow * 0.75 * min(sun_disk_intensity, 1.0));

	float moon_cosine = dot(direction, moon_direction);
	float moon_inner = cos(moon_angular_radius);
	float moon_outer = cos(moon_angular_radius * 1.18);
	float moon_disk = smoothstep(moon_outer, moon_inner, moon_cosine);
	vec3 tangent = normalize(cross(abs(moon_direction.y) > 0.95 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0), moon_direction));
	vec3 bitangent = cross(moon_direction, tangent);
	vec2 moon_local = vec2(dot(direction, tangent), dot(direction, bitangent)) / max(sin(moon_angular_radius), 0.0001);
	float phase_angle = moon_phase * TAU;
	float phase_facing = -cos(phase_angle);
	float phase_side = sin(phase_angle) < 0.0 ? -1.0 : 1.0;
	float terminator = phase_facing + moon_local.x * phase_side * sqrt(max(1.0 - moon_local.y * moon_local.y, 0.0));
	float lit_face = smoothstep(-0.035, 0.035, terminator);
	float lunar_detail = 0.78 + value_noise(direction * 180.0) * 0.22;
	result += moon_color * moon_disk * moon_disk_intensity * mix(0.035, lunar_detail, lit_face);

	float hemisphere_mask = mix(smoothstep(-0.08, 0.12, direction.y), 1.0, star_lower_hemisphere_visibility);
	float stars = star_field(direction) * star_visibility * hemisphere_mask;
	result += mix(star_cool_color, star_warm_color, hash13(floor(direction * star_scale) + 3.1)) * stars * star_intensity;
	return result;
}


vec4 cloud_volume_sample(
	vec3 coordinates,
	float threshold,
	float softness,
	float layer_density,
	float detail_influence,
	vec3 broad_offset,
	vec3 fine_offset,
	vec3 light_direction
) {
	int sample_count = clamp(cloud_volume_steps, 1, 4);
	float sample_count_float = float(sample_count);
	float accumulated_opacity = 0.0;
	float accumulated_density = 0.0;
	float accumulated_shape = 0.0;
	float accumulated_lit_density = 0.0;
	float density_weight = 0.0;
	float light_transmittance = 1.0;
	vec3 volume_axis = normalize(light_direction + vec3(0.0001));
	for (int sample_index = 0; sample_index < 4; sample_index++) {
		if (sample_index >= sample_count) {
			break;
		}
		float slice_position = sample_count > 1 ? 0.5 - float(sample_index) / float(sample_count - 1) : 0.0;
		vec3 sample_coordinates = coordinates + volume_axis * slice_position * cloud_volume_depth;
		float broad_shape = cloud_fbm(sample_coordinates + broad_offset);
		float fine_shape = broad_shape;
		if (detail_influence > 0.001) {
			fine_shape = value_noise(sample_coordinates * 4.7 + fine_offset);
		}
		float shape = mix(broad_shape, broad_shape * 0.78 + fine_shape * 0.32, detail_influence);
		float density = smoothstep(threshold - softness, threshold + softness, shape);
		float base_opacity = clamp(density * layer_density, 0.0, 0.9999);
		float sample_opacity = 1.0 - pow(1.0 - base_opacity, cloud_optical_density / sample_count_float);
		accumulated_opacity += (1.0 - accumulated_opacity) * sample_opacity;
		accumulated_density += density / sample_count_float;
		accumulated_shape += shape / sample_count_float;
		accumulated_lit_density += density * light_transmittance;
		density_weight += density;
		light_transmittance *= 1.0 - sample_opacity;
	}
	float light_visibility = density_weight > 0.0001 ? accumulated_lit_density / density_weight : 1.0;
	return vec4(accumulated_opacity, accumulated_density, accumulated_shape, clamp(light_visibility, 0.0, 1.0));
}


vec4 cloud_layer(vec3 direction) {
	float standard_horizon_mask = smoothstep(-0.015, 0.025, direction.y);
	float upper_horizon_mask = smoothstep(0.0, 0.025, direction.y);
	float lower_hemisphere_depth = max(-direction.y, 0.0);
	float lower_visibility = below_horizon_clouds_enabled ? below_horizon_visibility : 0.0;
	float lower_layer_enabled = smoothstep(0.0, 0.001, lower_visibility);
	float above_mask = mix(standard_horizon_mask, upper_horizon_mask, lower_layer_enabled);
	above_mask *= above_horizon_clouds_enabled ? 1.0 : 0.0;
	float below_mask = smoothstep(0.0, max(below_horizon_fade_depth, 0.01), lower_hemisphere_depth) * lower_visibility;
	if (max(above_mask, below_mask) <= 0.0 || cloud_coverage <= 0.001 || cloud_density <= 0.001) {
		return vec4(0.0);
	}

	float sun_height = smoothstep(-0.18, 0.1, sun_direction.y);
	float moon_height = smoothstep(-0.12, 0.08, moon_direction.y);
	float moon_light_weight = moon_height * (1.0 - sun_height);
	float celestial_light_weight = sun_height + moon_light_weight;
	vec3 volume_light_vector = sun_direction * sun_height + moon_direction * moon_light_weight;
	vec3 volume_light_direction = length(volume_light_vector) > 0.0001 ? normalize(volume_light_vector) : vec3(0.0, 1.0, 0.0);
	vec3 volume_light_color = (sun_color * sun_height + moon_color * moon_light_weight) / max(celestial_light_weight, 0.0001);
	float celestial_light_amount = clamp(celestial_light_weight, 0.0, 1.0);
	float threshold = mix(0.88, 0.27, cloud_coverage);
	float upper_threshold = mix(0.94, 0.5, cloud_coverage);
	float sun_forward_light = pow(max(dot(direction, sun_direction), 0.0), 8.0) * sun_height;
	float moon_forward_light = pow(max(dot(direction, moon_direction), 0.0), 8.0) * moon_light_weight;
	float forward_light = max(sun_forward_light, moon_forward_light);
	float diffuse_light = 0.32 + 0.68 * max(sun_direction.y, 0.0) * sun_height;
	vec3 day_cloud = mix(cloud_shadow_color, cloud_light_color, diffuse_light);
	day_cloud += sun_color * sun_forward_light * (1.0 - cloud_light_absorption) * 0.55;
	vec3 night_cloud = mix(cloud_shadow_color * 0.24, moon_color * 0.42, moon_height);

	vec4 above_cloud = vec4(0.0);
	if (above_mask > 0.0) {
		float safe_fade_end = max(distance_fade_end, distance_fade_start + 0.001);
		vec4 lower_sample = cloud_shell_sample(direction, lower_layer_height, 1.0, 1.0);
		vec4 lower_volume = cloud_volume_sample(
			lower_sample.xyz,
			threshold,
			cloud_softness,
			cloud_density,
			clamp(cloud_detail, 0.0, 2.0) * 0.5,
			vec3(0.0),
			vec3(12.7, 4.3, 8.9),
			volume_light_direction
		);
		float lower_opacity = lower_volume.x * (1.0 - smoothstep(distance_fade_start, safe_fade_end, lower_sample.w));
		vec4 upper_sample = cloud_shell_sample(direction, upper_layer_height, upper_layer_scale, upper_layer_wind_multiplier);
		vec4 upper_volume = cloud_volume_sample(
			upper_sample.xyz,
			upper_threshold,
			cloud_softness * 1.35,
			cloud_density * upper_layer_amount,
			0.0,
			vec3(19.3, 7.1, 31.7),
			vec3(4.8, 23.1, 15.7),
			volume_light_direction
		);
		float upper_opacity = upper_volume.x * (1.0 - smoothstep(distance_fade_start, safe_fade_end, upper_sample.w));
		vec3 lower_color = mix(night_cloud, day_cloud, sun_height);
		vec3 upper_color = mix(night_cloud * 1.08, day_cloud * 1.06, sun_height);
		float lower_depth = smoothstep(threshold, threshold + cloud_softness * 3.0, lower_volume.z);
		float upper_depth = smoothstep(upper_threshold, upper_threshold + cloud_softness * 3.0, upper_volume.z);
		lower_color *= mix(1.0, 0.58, lower_depth * cloud_light_absorption);
		upper_color *= mix(1.0, 0.72, upper_depth * cloud_light_absorption);
		lower_color *= 1.0 - (1.0 - lower_volume.w) * cloud_core_shadow_strength * celestial_light_amount * 0.55;
		upper_color *= 1.0 - (1.0 - upper_volume.w) * cloud_core_shadow_strength * celestial_light_amount * 0.4;
		float edge_illumination = celestial_light_amount * 0.14 + forward_light * 0.66;
		float visible_upper = upper_opacity * (1.0 - lower_opacity);
		float layer_opacity = lower_opacity + visible_upper;
		vec3 layer_color = (lower_color * lower_opacity + upper_color * visible_upper) / max(layer_opacity, 0.0001);
		float combined_edge = sqrt(max(layer_opacity * (1.0 - layer_opacity), 0.0));
		layer_color += volume_light_color * combined_edge * edge_illumination * (1.0 - cloud_light_absorption) * 0.82 * cloud_edge_light_strength;
		float distance_haze = (lower_sample.w * lower_opacity + upper_sample.w * visible_upper) / max(layer_opacity, 0.0001);
		layer_color = mix(layer_color, horizon_color, clamp(distance_haze * distance_haze_strength, 0.0, 1.0));
		above_cloud = vec4(max(layer_color, vec3(0.0)), layer_opacity * above_mask);
	}

	vec4 below_cloud = vec4(0.0);
	if (below_mask > 0.0) {
		vec4 lower_sample = cloud_deck_sample(direction, lower_layer_height, 1.0, 1.0);
		vec4 lower_volume = cloud_volume_sample(
			lower_sample.xyz,
			threshold,
			cloud_softness,
			cloud_density,
			clamp(cloud_detail * below_horizon_detail, 0.0, 2.0) * 0.5,
			vec3(0.0),
			vec3(12.7, 4.3, 8.9),
			volume_light_direction
		);
		vec4 upper_sample = cloud_deck_sample(direction, upper_layer_height, upper_layer_scale, upper_layer_wind_multiplier);
		vec4 upper_volume = cloud_volume_sample(
			upper_sample.xyz,
			upper_threshold,
			cloud_softness * 1.35,
			cloud_density * upper_layer_amount,
			0.0,
			vec3(19.3, 7.1, 31.7),
			vec3(4.8, 23.1, 15.7),
			volume_light_direction
		);
		float lower_opacity = lower_volume.x;
		float upper_opacity = upper_volume.x;
		float top_surface_light = max(volume_light_direction.y, 0.0) * celestial_light_amount;
		vec3 lower_color = mix(night_cloud, day_cloud, sun_height);
		vec3 upper_color = mix(night_cloud * 1.08, day_cloud * 1.06, sun_height);
		lower_color += volume_light_color * top_surface_light * (1.0 - cloud_light_absorption) * 0.28;
		upper_color += volume_light_color * top_surface_light * (1.0 - cloud_light_absorption) * 0.36;
		float lower_depth = smoothstep(threshold, threshold + cloud_softness * 3.0, lower_volume.z);
		float upper_depth = smoothstep(upper_threshold, upper_threshold + cloud_softness * 3.0, upper_volume.z);
		lower_color *= mix(1.0, 0.68, lower_depth * cloud_light_absorption);
		upper_color *= mix(1.0, 0.76, upper_depth * cloud_light_absorption);
		lower_color *= 1.0 - (1.0 - lower_volume.w) * cloud_core_shadow_strength * celestial_light_amount * 0.42;
		upper_color *= 1.0 - (1.0 - upper_volume.w) * cloud_core_shadow_strength * celestial_light_amount * 0.34;
		float edge_illumination = celestial_light_amount * 0.1 + top_surface_light * 0.56;
		float visible_lower = lower_opacity * (1.0 - upper_opacity);
		float layer_opacity = upper_opacity + visible_lower;
		vec3 layer_color = (upper_color * upper_opacity + lower_color * visible_lower) / max(layer_opacity, 0.0001);
		float combined_edge = sqrt(max(layer_opacity * (1.0 - layer_opacity), 0.0));
		layer_color += volume_light_color * combined_edge * edge_illumination * (1.0 - cloud_light_absorption) * 0.9 * cloud_edge_light_strength;
		float deck_distance = (upper_sample.w * upper_opacity + lower_sample.w * visible_lower) / max(layer_opacity, 0.0001);
		float deck_haze = smoothstep(0.45, 1.0, deck_distance) * below_horizon_haze_strength;
		layer_color = mix(layer_color, horizon_color, deck_haze);
		below_cloud = vec4(max(layer_color, vec3(0.0)), layer_opacity * below_mask);
	}

	float opacity = above_cloud.a + below_cloud.a * (1.0 - above_cloud.a);
	vec3 cloud_color = (above_cloud.rgb * above_cloud.a + below_cloud.rgb * below_cloud.a * (1.0 - above_cloud.a)) / max(opacity, 0.0001);
	return vec4(max(cloud_color, vec3(0.0)), opacity);
}


uniform int sky_layer_count = 0;
uniform ivec2 sky_stage_ends = ivec2(0);
uniform float sky_layer_strength = 1.0;
uniform vec2 sky_preview_rotation = vec2(1.0, 0.0);
uniform vec2 sky_layer_rotation[8];
uniform int sky_debug_view = 0;
uniform vec4 sky_boundary_info[8];
uniform vec4 sky_layer_data[72];
uniform vec4 sky_motion = vec4(0.0);
uniform vec4 sky_layer_lighting[16];
uniform float sky_solid_alpha[8];
uniform float sky_lightning = 0.0;
uniform sampler2D sky_image_0 : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D sky_image_1 : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D sky_image_2 : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D sky_image_3 : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D sky_image_4 : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D sky_image_5 : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D sky_image_6 : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D sky_image_7 : source_color, filter_linear_mipmap, repeat_disable;

float layer_wrap(float coord, int mode) {
	if (mode == 0) return fract(coord);
	if (mode == 1) return 1.0 - abs(mod(coord, 2.0) - 1.0);
	return clamp(coord, 0.0, 1.0);
}

vec4 sample_sky_image(int slot, vec2 uv) {
	if (slot == 0) return texture(sky_image_0, uv);
	if (slot == 1) return texture(sky_image_1, uv);
	if (slot == 2) return texture(sky_image_2, uv);
	if (slot == 3) return texture(sky_image_3, uv);
	if (slot == 4) return texture(sky_image_4, uv);
	if (slot == 5) return texture(sky_image_5, uv);
	if (slot == 6) return texture(sky_image_6, uv);
	return texture(sky_image_7, uv);
}

vec3 rotate_layer(vec3 direction, vec2 rotation) {
	direction.xz = mat2(rotation, vec2(-rotation.y, rotation.x)) * direction.xz;
	return direction;
}

vec3 composite_layers(vec3 color, vec3 direction, int first, int end_index, bool occlude, inout vec3 celestial) {
	for (int i = first; i < end_index; i++) {
		int base = 9 * i;
		vec4 axis_x = sky_layer_data[base];
		vec4 lighting = sky_layer_lighting[i * 2];
		float solid = sky_solid_alpha[i];
		if (lighting.a <= 0.0 && solid <= 0.0 && sky_debug_view == 0) continue;
		vec4 axis_y = sky_layer_data[base + 1];
		vec4 axis_z = sky_layer_data[base + 2];
		vec4 transform_uv = sky_layer_data[base + 3];
		vec4 wrap = sky_layer_data[base + 4];
		vec4 tint = sky_layer_data[base + 5];
		if (tint.a <= 0.0 && sky_debug_view == 0) continue;
		vec4 options = sky_layer_data[base + 6];
		vec4 mapping = sky_layer_data[base + 7];
		vec4 motion = sky_layer_data[base + 8];
		float clock_value = motion.w == 1.0 ? sky_motion.y : sky_motion.x;
		vec2 drift = motion.xy * (motion.w == 2.0 ? sky_motion.zw : vec2(clock_value));
		vec3 view_ray = motion.z != 0.0 ? rotate_layer(direction, sky_layer_rotation[i]) : direction;
		vec3 ray = view_ray * mat3(axis_x.xyz, axis_y.xyz, axis_z.xyz);
		float height = axis_z.w;
		float coverage = 1.0;
		vec2 coords;
		if (options.w >= 3.0) {
			float depth = ray.y * mapping.y;
			if (depth < mapping.z) continue;
			if (mapping.w > mapping.z) coverage = smoothstep(mapping.z, mapping.w, depth);
			// Perspective plane or angle-preserving stereographic cap.
			coords = ray.xz * 0.5 / (options.w == 3.0 ? max(depth, 0.0001) : 1.0 + depth);
		} else if (options.w == 2.0) {
			if (ray.z >= -0.000001) continue;
			coords = vec2(ray.x, -ray.y) / (-ray.z * vec2(mapping.x, height));
			if (any(greaterThan(abs(coords), vec2(0.5)))) continue;
			if (mapping.y > 0.0) coverage *= smoothstep(0.0, mapping.y, 0.5 - abs(coords.x));
		} else {
			float latitude = asin(clamp(ray.y, -1.0, 1.0)) - axis_y.w;
			if (height < 0.0 && abs(latitude) >= PI * 0.5) continue;
			coords.y = height < 0.0 ? tan(latitude) / height : -latitude / height;
			if (abs(coords.y) > 0.500001) continue;
			coords.y = clamp(coords.y, -0.5, 0.5);
			coords.x = dot(ray.xz, ray.xz) < 1e-12 ? 0.0 : atan(ray.x, -ray.z) / TAU;
		}
		float v = coords.y + 0.5;
		vec2 uv = coords * transform_uv.xy + 0.5 + transform_uv.zw + drift;
		if ((wrap.x == 2.0 && (uv.x < 0.0 || uv.x > 1.0)) ||
			(wrap.y == 2.0 && (uv.y < 0.0 || uv.y > 1.0))) continue;
		uv = vec2(layer_wrap(uv.x, int(wrap.x)), layer_wrap(uv.y, int(wrap.y)));
		uv = mix(uv, 1.0 - uv, options.yz);
		vec4 texel = sample_sky_image(i, uv);
		if (sky_debug_view != 0) {
			if (sky_debug_view == 1) color = texel.rgb;
			if (sky_debug_view == 2) color = vec3(texel.a);
			if (sky_debug_view == 3) color = vec3(uv, 0.0);
			continue;
		}
		coverage *= sky_layer_strength * tint.a * (options.x == 4.0 ? 1.0 : texel.a);
		if (options.w < 3.0 && wrap.z > 0.0) coverage *= smoothstep(0.0, wrap.z, v);
		if (options.w < 3.0 && wrap.w > 0.0) coverage *= smoothstep(0.0, wrap.w, 1.0 - v);
		float weight = coverage * lighting.a;
		vec4 scatter = sky_layer_lighting[i * 2 + 1];
		vec3 illumination = lighting.rgb + vec3(0.78, 0.88, 1.0) * scatter.a * sky_lightning;
		vec3 image_color = texel.rgb * tint.rgb * illumination + scatter.rgb;
		if (occlude) {
			if (solid >= 0.0) {
				celestial *= 1.0 - coverage * solid;
			} else if (options.x == 2.0) {
				celestial *= mix(vec3(1.0), image_color, weight);
			} else if (options.x == 3.0) {
				celestial -= weight * image_color * (clamp(color + celestial, 0.0, 1.0) - clamp(color, 0.0, 1.0));
			} else if (options.x != 1.0) {
				celestial *= 1.0 - weight;
			}
		}
		if (options.x == 1.0) image_color += color;
		if (options.x == 2.0) image_color *= color;
		if (options.x == 3.0) image_color = color + image_color * (1.0 - clamp(color, 0.0, 1.0));
		color = mix(color, image_color, weight);
	}
	return color;
}

vec3 boundary_view(vec3 direction) {
	vec3 result = vec3(0.012);
	int priority = 0;
	for (int i = 0; i < sky_layer_count; i++) {
		int base = i * 9;
		vec4 x = sky_layer_data[base];
		vec4 y = sky_layer_data[base + 1];
		vec4 z = sky_layer_data[base + 2];
		vec4 mapping = sky_layer_data[base + 7];
		float projection = sky_layer_data[base + 6].w;
		vec4 motion = sky_layer_data[base + 8];
		vec3 view_ray = motion.z != 0.0 ? rotate_layer(direction, sky_layer_rotation[i]) : direction;
		vec3 ray = view_ray * mat3(x.xyz, y.xyz, z.xyz);
		float latitude = degrees(asin(clamp(ray.y, -1.0, 1.0)));
		float half_span = degrees(z.w < 0.0 ? atan(-0.5 * z.w) : 0.5 * z.w);
		float lower = degrees(y.w) - half_span;
		float upper = degrees(y.w) + half_span;
		bool side = false;
		if (projection >= 3.0) {
			float cutoff = degrees(asin(clamp(mapping.z, -1.0, 1.0)));
			lower = mapping.y > 0.0 ? cutoff : -90.0;
			upper = mapping.y > 0.0 ? 90.0 : -cutoff;
		} else if (projection == 2.0) {
			if (ray.z >= -0.000001) continue;
			float horizontal = degrees(atan(ray.x, -ray.z));
			float width = degrees(atan(0.5 * mapping.x));
			if (abs(horizontal) > width + 0.25) continue;
			latitude = degrees(atan(ray.y, -ray.z));
			upper = degrees(atan(0.5 * z.w));
			lower = -upper;
			side = abs(abs(horizontal) - width) < 0.25 && abs(latitude) <= upper;
		}
		vec4 link = sky_boundary_info[i];
		float edge = link.w > 0.0 ? lower : upper;
		bool linked = link.w != 0.0;
		if (abs(link.w) > 1.5 && abs(latitude - edge) <= 0.55) {
			result = vec3(0.8, 0.04, 1.0);
			priority = 5;
		} else if (priority < 4 && (abs(latitude - upper) < 0.25 || abs(latitude - lower) < 0.25 || side)) {
			result = side ? vec3(0.85) : (abs(latitude - upper) < 0.25 ? vec3(0.05, 1.0, 0.2) : vec3(0.05, 0.32, 1.0));
			priority = 4;
		} else if (priority < 3 && linked && latitude >= min(edge, link.z) && latitude <= max(edge, link.z)) {
			bool gap = (edge - link.z) * link.w > 0.0;
			result = gap ? vec3(1.0, 0.025, 0.01) : vec3(1.0, 0.7, 0.025);
			priority = gap ? 3 : 2;
		} else if (priority < 2 && latitude >= lower && latitude <= upper) {
			result += vec3(0.04, 0.065, 0.085);
		}
	}
	return result;
}

void sky() {
	vec3 direction = normalize(EYEDIR);
	if (AT_HALF_RES_PASS) {
		vec4 clouds = cloud_layer(direction);
		COLOR = clouds.rgb;
		ALPHA = clouds.a;
	} else if (sky_debug_view == 4) {
		COLOR = boundary_view(rotate_layer(direction, sky_preview_rotation));
	} else {
		float ground_mask = smoothstep(-0.08, 0.02, direction.y);
		vec3 sky_color = atmosphere_color(direction);
		vec3 grounded_color = mix(ground_color, sky_color, ground_mask);
		vec3 color = mix(sky_color, grounded_color, ground_visibility);
		vec3 celestial = vec3(0.0);
		if (sky_debug_view != 0) color = vec3(0.0);
		bool layers_enabled = sky_layer_strength > 0.0;
		vec3 layer_direction = rotate_layer(direction, sky_preview_rotation);
		if (layers_enabled && sky_stage_ends.x > 0) {
			color = composite_layers(color, layer_direction, 0, sky_stage_ends.x, false, celestial);
		}
		if (sky_debug_view == 0) celestial = celestial_color(direction, vec3(0.0));
		if (layers_enabled && sky_stage_ends.y > sky_stage_ends.x) {
			color = composite_layers(color, layer_direction, sky_stage_ends.x, sky_stage_ends.y, true, celestial);
		}
		if (sky_debug_view == 0) {
			color = mix(color, HALF_RES_COLOR.rgb, HALF_RES_COLOR.a);
			celestial *= 1.0 - HALF_RES_COLOR.a;
		}
		if (layers_enabled && sky_layer_count > sky_stage_ends.y) {
			color = composite_layers(color, layer_direction, sky_stage_ends.y, sky_layer_count, true, celestial);
		}
		COLOR = color + celestial;
	}
}
