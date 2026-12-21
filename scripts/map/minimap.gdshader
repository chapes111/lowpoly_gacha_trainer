shader_type canvas_item;
// Round minimap: a window onto the baked map texture (no 3D render). Minimap sets the uniforms each frame.

uniform sampler2D map_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform bool has_tex = true;
uniform vec2 center_uv = vec2(0.5);   // the player, in map UV
uniform vec2 half_span_uv = vec2(0.06); // UV from the centre to the rim (x and y)
uniform float angle = 0.0;            // map turn (0 = north up)
uniform vec4 rim_color : source_color = vec4(0.18, 0.13, 0.08, 1.0);
uniform vec4 rim_light : source_color = vec4(0.78, 0.64, 0.38, 1.0);
uniform vec4 outside_color : source_color = vec4(0.78, 0.70, 0.52, 1.0);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float aa = fwidth(r);
	float inside = 1.0 - smoothstep(1.0 - aa, 1.0, r);
	float c = cos(angle);
	float s = sin(angle);
	vec2 q = vec2(c * p.x - s * p.y, s * p.x + c * p.y);
	vec2 uv = center_uv + q * half_span_uv;
	vec4 col = outside_color;
	if (has_tex && uv.x >= 0.0 && uv.y >= 0.0 && uv.x <= 1.0 && uv.y <= 1.0) {
		col = texture(map_tex, uv);
	}
	// frame: a dark rim with a thin light line inside it
	float rim = smoothstep(0.90 - aa, 0.90, r);
	col.rgb = mix(col.rgb, rim_color.rgb, rim);
	float line = smoothstep(0.93 - aa, 0.93, r) * (1.0 - smoothstep(0.955, 0.955 + aa, r));
	col.rgb = mix(col.rgb, rim_light.rgb, line);
	COLOR = vec4(col.rgb, inside);
}
