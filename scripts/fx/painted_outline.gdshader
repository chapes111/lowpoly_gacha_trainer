shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled, specular_disabled;
// Thin dark outline: the inverted hull, pushed out a constant width in pixels along the vertex normal. Fades to
// nothing between fade_start and fade_end metres. A next_pass of the painted material when Settings > Outlines is on.
// (A smoothed normal baked into TANGENT can't work: Godot makes tangents perpendicular to the normal, which pushed
// the hull sideways and lost the outline on the left.)

uniform vec4 outline_color : source_color = vec4(0.07, 0.05, 0.04, 1.0);
uniform float width_px = 2.2;
uniform float fade_start = 12.0;
uniform float fade_end = 25.0;

varying float v_fade;

void vertex() {
	vec3 n = NORMAL;
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec3 vn = normalize(mat3(MODELVIEW_MATRIX) * n);
	v_fade = 1.0 - smoothstep(fade_start, fade_end, -view.z);
	vec4 clip = PROJECTION_MATRIX * view;
	vec2 dir = (PROJECTION_MATRIX * vec4(vn, 0.0)).xy;
	dir = dir / max(length(dir), 1e-5);
	clip.xy += dir * width_px * 2.0 / VIEWPORT_SIZE * clip.w * v_fade;
	POSITION = clip;
}

void fragment() {
	if (v_fade <= 0.001) {
		discard;
	}
	ALBEDO = outline_color.rgb;
}
