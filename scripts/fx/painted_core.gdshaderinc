// The painted character look (included by painted_character.gdshader and painted_character_2s.gdshader).
// Hand-painted, no PBR: albedo (colour x texture) x baked vertex AO (COLOR.r, tools/import/character_ao.gd) x a
// subtle object-space painted detail; a soft banded light ramp with tinted shadows; a warm rim; no specular.
// Per body (instance uniforms, set by PaintedLook): flash (white hit flash, 0..1) and status_tint (rgb, a = amount).

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_nearest, hint_default_white;
uniform sampler2D detail_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float detail_scale = 1.5;        // tiles per metre
uniform float detail_strength = 0.55;    // 0 = none, 1 = the full +/-10 % of the preset
uniform float ao_strength = 0.85;
uniform float band_edge = 0.32;          // where shadow turns to light (lit = N.L x shadow)
uniform float band_mid = 0.62;           // where the half-lit band turns full
uniform float band_soft = 0.07;
uniform float mid_level = 0.72;
uniform vec3 shadow_tint : source_color = vec3(0.42, 0.40, 0.58);   // what the light leaves in the shade (cool)
uniform float shadow_level = 0.32;
uniform vec3 rim_color : source_color = vec3(1.0, 0.80, 0.55);
uniform float rim_strength = 0.28;
uniform float rim_power = 3.2;

instance uniform float flash = 0.0;
instance uniform vec4 status_tint : source_color = vec4(0.0);

varying vec3 v_obj;
varying vec3 v_objn;

void vertex() {
	v_obj = VERTEX * length(MODEL_MATRIX[0].xyz);  // metres, sticking to the (skinned) surface
	v_objn = NORMAL;
}

float detail_at(vec3 p, vec3 n) {
	vec3 w = pow(abs(normalize(n)), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float x = texture(detail_tex, p.zy * detail_scale).r;
	float y = texture(detail_tex, p.xz * detail_scale).r;
	float z = texture(detail_tex, p.xy * detail_scale).r;
	return x * w.x + y * w.y + z * w.z;
}

void fragment() {
	vec3 col = albedo_color.rgb * texture(albedo_tex, UV).rgb;
	col *= mix(1.0, COLOR.r, ao_strength);
	col *= mix(1.0, detail_at(v_obj, v_objn) * 2.0, detail_strength);
	col = mix(col, col * status_tint.rgb * 1.5 + status_tint.rgb * 0.08, status_tint.a);
	col = mix(col, vec3(1.0), flash * 0.45);
	ALBEDO = col;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	EMISSION = rim_color * rim * rim_strength * (0.35 + dot(col, vec3(0.3, 0.5, 0.2)))
		+ vec3(1.0, 0.95, 0.85) * flash * 0.8 + status_tint.rgb * status_tint.a * 0.12;
}

void light() {
	float lit = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float a = smoothstep(band_edge - band_soft, band_edge + band_soft, lit);
	float b = smoothstep(band_mid - band_soft, band_mid + band_soft, lit);
	vec3 ramp = mix(shadow_tint * shadow_level, vec3(mid_level), a);
	ramp = mix(ramp, vec3(1.0), b);
	DIFFUSE_LIGHT += ramp * LIGHT_COLOR / PI;
}
