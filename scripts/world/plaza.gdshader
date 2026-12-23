// A town square's paving on a flat plane (tools/maps/<id>.py plaza(); the same shape as its plaza_d()): a rounded
// rectangle (superellipse) with a wobbling rim, darker towards the edge, and broken up cobble by cobble where the
// road comes in, so the dirt road runs into the stones instead of ending at a straight line.
shader_type spatial;
render_mode cull_back;

uniform sampler2D cobbles : source_color, filter_linear_mipmap, repeat_enable;
uniform float tiles_per_metre = 0.34;
uniform vec2 half_size = vec2(15.0, 12.0);
uniform float exponent = 3.0;
// Rim wobble: amplitude, frequency, phase of two waves round the rim.
uniform vec3 wobble_a = vec3(0.045, 3.0, 0.7);
uniform vec3 wobble_b = vec3(0.03, 5.0, 2.1);
// The road across the square: its z in the plane's space, its half width, and how far in its cobbles break up.
uniform float road_z = 2.0;
uniform float road_half = 4.5;
uniform float ragged = 3.0;

varying vec2 p;

void vertex() {
	p = VERTEX.xz;
}

float hash(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 q = p / half_size;
	float a = atan(q.y, q.x);
	float r = pow(pow(abs(q.x), exponent) + pow(abs(q.y), exponent), 1.0 / exponent);
	float e = 1.0 - wobble_a.x * (0.5 + 0.5 * sin(wobble_a.y * a + wobble_a.z))
		- wobble_b.x * (0.5 + 0.5 * sin(wobble_b.y * a + wobble_b.z));
	float d = (e - r) * length(vec2(half_size.x * cos(a), half_size.y * sin(a)));  // metres inside the rim
	if (d < 0.0) {
		discard;
	}
	float road = 1.0 - smoothstep(road_half - 1.5, road_half, abs(p.y - road_z));
	if (road > 0.0 && d < ragged * road * hash(floor(p * 2.2))) {
		discard;  // whole cobbles missing, ever more towards the rim
	}
	vec3 col = texture(cobbles, p * tiles_per_metre).rgb;
	col *= mix(0.8, 1.0, smoothstep(0.0, 1.4, d));
	ALBEDO = col;
	ROUGHNESS = 1.0;
}
