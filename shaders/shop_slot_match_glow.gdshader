shader_type canvas_item;

uniform bool occupied = false;
uniform bool hovered = false;
uniform bool pending = false;
uniform bool unaffordable = false;
uniform bool glow_enabled = false;
uniform bool frozen = false;
uniform int card_finish : hint_enum("Copper", "Silver", "Gold", "Iridescent") = 0;

float rounded_rect(vec2 point, vec2 half_extent, float radius) {
	vec2 q = abs(point) - half_extent + vec2(radius);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

// A static diagonal foil gradient adds color without flashing over the item.
vec3 foil_rim(vec2 uv) {
	float t = clamp(uv.x * 0.65 + uv.y * 0.35, 0.0, 1.0);
	vec3 rim = mix(vec3(0.70, 0.94, 0.87), vec3(0.60, 0.69, 0.92), smoothstep(0.0, 0.28, t));
	rim = mix(rim, vec3(0.79, 0.60, 0.94), smoothstep(0.22, 0.50, t));
	rim = mix(rim, vec3(0.97, 0.72, 0.63), smoothstep(0.45, 0.71, t));
	rim = mix(rim, vec3(0.58, 0.82, 0.76), smoothstep(0.71, 1.0, t));
	return rim;
}

void get_palette(vec2 uv, out vec3 tone, out vec3 rim, out vec3 footer, out vec3 halo, out vec3 selection) {
	tone = mix(vec3(0.12, 0.077, 0.053), vec3(0.25, 0.17, 0.12), uv.y);
	rim = vec3(0.67, 0.47, 0.28);
	footer = vec3(0.14, 0.085, 0.058);
	halo = vec3(0.10, 0.054, 0.020);
	selection = vec3(1.0, 0.79, 0.47);
	if (occupied && card_finish == 1) {
		tone = mix(vec3(0.105, 0.137, 0.18), vec3(0.155, 0.19, 0.23), uv.y);
		rim = mix(vec3(0.86, 0.93, 0.98), vec3(0.51, 0.60, 0.67), uv.y);
		footer = vec3(0.096, 0.13, 0.16);
		halo = vec3(0.090, 0.115, 0.15);
		selection = vec3(0.78, 0.89, 0.96);
	} else if (occupied && card_finish == 2) {
		tone = mix(vec3(0.16, 0.125, 0.056), vec3(0.225, 0.177, 0.077), uv.y);
		rim = mix(vec3(1.0, 0.89, 0.51), vec3(0.73, 0.53, 0.22), uv.y);
		footer = vec3(0.15, 0.115, 0.057);
		halo = vec3(0.19, 0.145, 0.036);
		selection = vec3(1.0, 0.86, 0.52);
	} else if (occupied && card_finish == 3) {
		rim = foil_rim(uv);
		tone = mix(vec3(0.125, 0.185, 0.22), vec3(0.21, 0.135, 0.20), uv.x * 0.65 + uv.y * 0.35);
		footer = vec3(0.14, 0.115, 0.18);
		halo = rim * 0.16;
		selection = vec3(0.91, 0.81, 0.97);
	}
}

void apply_interaction(inout vec3 tone, inout vec3 rim, inout vec3 footer, vec3 selection, float y) {
	if (!occupied) {
		tone = vec3(0.16, 0.12, 0.095);
		rim *= 0.64;
	} else if (unaffordable) {
		vec3 muted_tone = mix(vec3(0.13, 0.105, 0.117), vec3(0.25, 0.21, 0.22), y);
		tone = mix(muted_tone, tone, card_finish == 0 ? 0.0 : 0.20);
		rim = mix(vec3(0.52, 0.35, 0.36), rim, card_finish == 0 ? 0.0 : 0.70);
		footer = vec3(0.31, 0.16, 0.18);
	} else if (pending) {
		rim = card_finish == 0 ? vec3(1.0, 0.76, 0.40) : mix(rim, vec3(1.0), 0.28);
		footer = selection;
	} else if (hovered) {
		tone += card_finish == 0 ? vec3(0.05, 0.038, 0.02) : rim * 0.045;
		rim = card_finish == 0 ? vec3(0.92, 0.71, 0.42) : mix(rim, vec3(1.0), 0.17);
	}
}

float ice_facet(vec2 uv, vec2 from, vec2 tip, float width) {
	vec2 axis = tip - from;
	float t = dot(uv - from, axis) / dot(axis, axis);
	float across = length(uv - from - clamp(t, 0.0, 1.0) * axis);
	float taper = width * (1.0 - clamp(t, 0.0, 1.0));
	return (1.0 - smoothstep(taper * 0.30, taper + 0.002, across))
		* step(0.0, t) * (1.0 - step(1.0, t));
}

float frost_corner(vec2 uv) {
	if (uv.x > 0.42 || uv.y > 0.47) {
		return 0.0;
	}
	float crystal = ice_facet(uv, vec2(0.007, 0.006), vec2(0.26, 0.29), 0.022);
	crystal = max(crystal, ice_facet(uv, vec2(0.015, 0.02), vec2(0.11, 0.36), 0.018));
	crystal = max(crystal, ice_facet(uv, vec2(0.013, 0.015), vec2(0.35, 0.11), 0.021));
	crystal = max(crystal, ice_facet(uv, vec2(0.097, 0.110), vec2(0.116, 0.227), 0.010));
	crystal = max(crystal, ice_facet(uv, vec2(0.13, 0.15), vec2(0.24, 0.16), 0.012));
	crystal = max(crystal, 0.55 * (1.0 - smoothstep(0.004, 0.009, length(uv - vec2(0.14, 0.27)))));
	return crystal;
}

vec3 frost_surface(vec3 tone, vec2 uv) {
	vec2 far_corner = vec2(1.0 - uv.x, 0.875 - uv.y);
	float edges = 1.0 - min(1.0, min(length(uv), length(far_corner)) * 3.7);
	float pattern = max(frost_corner(uv), frost_corner(far_corner * vec2(0.82, 0.86)));
	tone = mix(tone, vec3(0.45, 0.74, 0.91), 0.14 + 0.16 * edges);
	return mix(tone, vec3(0.76, 0.92, 1.0), pattern * 0.66);
}

void fragment() {
	vec2 uv = UV;
	vec2 p = uv - vec2(0.5, 0.49);
	float edge = rounded_rect(p, vec2(0.496, 0.488), 0.021);
	float frame = occupied && card_finish == 3
		? smoothstep(-0.013, -0.007, edge) : smoothstep(-0.009, -0.004, edge);
	vec3 tone;
	vec3 rim;
	vec3 footer;
	vec3 halo;
	vec3 selection;
	get_palette(uv, tone, rim, footer, halo, selection);
	apply_interaction(tone, rim, footer, selection, uv.y);

	if (occupied) {
		vec2 aura = (uv - vec2(0.5, 0.55)) / vec2(0.49, 0.39);
		tone += (unaffordable ? vec3(0.052) : halo) * exp(-dot(aura, aura) * 2.0);
		float shadow = length((uv - vec2(0.5, 0.72)) / vec2(0.25, 0.032));
		tone *= mix(0.56, 1.0, smoothstep(0.5, 1.05, shadow));
	}

	vec2 edge_uv = min(uv, 1.0 - uv);
	float bracket = step(0.028, min(edge_uv.x, edge_uv.y))
		* (1.0 - step(0.034, min(edge_uv.x, edge_uv.y)))
		* (1.0 - step(0.078, max(edge_uv.x, edge_uv.y)))
		* (1.0 - step(0.5, uv.y));
	float badge = max(step(0.045, uv.x) * (1.0 - step(0.28, uv.x)),
		step(0.71, uv.x) * (1.0 - step(0.95, uv.x)));
	tone = mix(tone, rim, badge * step(0.048, uv.y) * (1.0 - step(0.169, uv.y)) * 0.15);
	tone = mix(tone, rim, bracket * 0.84);
	// Keep the original tier rim and purchase footer readable under the frost.
	if (frozen && occupied && uv.y < 0.875) {
		tone = frost_surface(tone, uv);
	}
	tone = mix(tone, footer, step(0.88, uv.y));
	tone = mix(tone, rim, step(0.875, uv.y) * (1.0 - step(0.88, uv.y)) * 0.6);
	if (glow_enabled && occupied) {
		float pulse = 0.70 + 0.30 * sin(TIME * 3.2);
		float glow = smoothstep(-0.037, -0.005, edge) * pulse * (unaffordable ? 0.45 : 0.85);
		vec3 match_light = card_finish == 0 ? vec3(0.88, 0.55, 0.17) : rim;
		tone = mix(tone, match_light, glow);
		rim = mix(rim, card_finish == 0 ? vec3(1.0, 0.79, 0.37) : vec3(1.0), glow);
	}
	float mask = 1.0 - smoothstep(-0.003, 0.001, edge);
	COLOR = vec4(mix(tone, rim, frame), mask * (occupied ? 0.98 : 0.83));
}
