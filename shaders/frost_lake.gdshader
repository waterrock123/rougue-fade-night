shader_type canvas_item;

varying vec2 world_position;
varying vec4 vertex_color;

float hash(vec2 pixel) {
	return fract(sin(dot(pixel, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	vertex_color = COLOR;
}

void fragment() {
	// Atlas columns encode exposed shores: north, east, south, west.
	float mask = floor(UV.x * 16.0);
	vec2 p = floor(vec2(fract(UV.x * 16.0), UV.y) * 16.0);
	float edge = 16.0;
	if (mod(mask, 2.0) >= 1.0) { edge = min(edge, p.y); }
	if (mod(floor(mask / 2.0), 2.0) >= 1.0) { edge = min(edge, 15.0 - p.x); }
	if (mod(floor(mask / 4.0), 2.0) >= 1.0) { edge = min(edge, 15.0 - p.y); }
	if (mod(floor(mask / 8.0), 2.0) >= 1.0) { edge = min(edge, p.x); }

	vec2 world_pixel = floor(world_position);
	float grain = step(0.97, hash(floor(world_pixel / 2.0)));
	float patch = hash(floor((world_pixel + vec2(world_pixel.y * 0.45, 0.0)) / 18.0));
	vec3 ice = mix(vec3(0.36, 0.69, 0.83), vec3(0.47, 0.76, 0.87), floor(patch * 4.0) / 3.0);
	float crack_x = mod(world_pixel.x + floor(world_pixel.y * 0.62) + 11.0 * floor(world_pixel.y / 31.0), 83.0);
	float crack = (1.0 - step(1.0, crack_x)) * step(8.0, mod(world_pixel.y, 31.0));
	ice = mix(ice + grain * 0.046, vec3(0.74, 0.88, 0.94), crack * 0.75);
	if (edge < 3.0) { ice = mix(ice, vec3(0.69, 0.86, 0.93), 0.82); }
	if (edge < 1.0) { ice = vec3(0.84, 0.93, 0.97); }
	COLOR = vec4(ice, 1.0) * vertex_color;
}
