shader_type spatial;
// Arena ground: soft checker + crisp grid lines + glowing edge band.
// On hills the color shifts with height and thin "contour lines" mark every meter,
// so you can read the shape of the land at a glance (like a map).

uniform vec3 base_color : source_color = vec3(0.26, 0.31, 0.42);
uniform vec3 high_color : source_color = vec3(0.45, 0.40, 0.56);
uniform vec3 line_color : source_color = vec3(0.38, 0.46, 0.62);
uniform vec3 contour_color : source_color = vec3(0.62, 0.58, 0.78);
uniform vec3 edge_color : source_color = vec3(1.00, 0.30, 0.45);
uniform float cell_size = 2.0;
uniform float arena_half_size = 30.0;
// Height (meters) at which the ground is fully high_color.
uniform float high_at = 3.5;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 cell = world_pos.xz / cell_size;

	float checker = mod(floor(cell.x) + floor(cell.y), 2.0);
	float height = clamp(world_pos.y / high_at, 0.0, 1.0);
	vec3 color = mix(base_color, high_color, height) * mix(1.0, 1.1, checker);

	// Anti-aliased grid lines about 1.5 pixels wide at any distance.
	vec2 grid = abs(fract(cell - 0.5) - 0.5) / fwidth(cell);
	float line = 1.0 - clamp(min(grid.x, grid.y) - 0.5, 0.0, 1.0);
	color = mix(color, line_color, line * 0.8);

	// Contour line at every whole meter of height (only where there is height).
	float y = world_pos.y;
	float contour = abs(fract(y - 0.5) - 0.5) / max(fwidth(y), 0.0001);
	float contour_line = (1.0 - clamp(contour - 0.5, 0.0, 1.0)) * step(0.5, y);
	color = mix(color, contour_color, contour_line * 0.7);

	float dist = max(abs(world_pos.x), abs(world_pos.z));
	float edge = smoothstep(arena_half_size - 0.6, arena_half_size, dist);
	color = mix(color, edge_color, edge);

	ALBEDO = color;
	ROUGHNESS = 0.9;
	EMISSION = edge_color * edge * 0.6;
}
