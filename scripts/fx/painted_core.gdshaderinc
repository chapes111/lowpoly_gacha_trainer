// The painted character look (included by painted_character.gdshader and painted_character_2s.gdshader).
// Hand-painted, no PBR: albedo (colour x texture) x baked vertex AO (COLOR.r, tools/import/character_ao.gd) x a
// subtle object-space painted detail; a soft banded light ramp with tinted shadows; a warm rim; no specular.
// Per body (instance uniforms, set by PaintedLook): flash (white hit flash, 0..1) and status_tint (rgb, a = amount).
// Clean parts (eyes, noses, teeth, claws) get no painted detail: on a Quaternius monster palette atlas
// (atlas_cells) column 0 is the dark cell (pupils, nose) and column 1 the white one (eye whites, teeth, claws); on a
// flat-colour model PaintedLook sets clean_kind from the material name (1 white, 2 dark, 3 a dark eye). Whites and
// dark eyes get one small painted highlight.

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_nearest, hint_default_white;
uniform sampler2D detail_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float detail_scale = 1.5;        // tiles per metre
uniform float detail_strength = 0.55;    // 0 = none, 1 = the full +/-10 % of the preset
uniform float detail_dark = 0.5;         // how much of the darkening half of the detail is kept
uniform bool atlas_cells = false;        // albedo_tex is a 32-column Quaternius monster palette
uniform float atlas_cols = 32.0;
uniform int clean_kind = 0;              // flat-colour models: 0 painted, 1 clean white, 2 clean dark, 3 dark eye
uniform vec3 clean_white : source_color = vec3(0.93, 0.92, 0.89);
uniform vec3 eye_dark : source_color = vec3(0.16, 0.10, 0.07);
uniform float ao_strength = 0.85;
uniform float band_edge = 0.32;          // where shadow turns to light (lit = N.L x shadow)
uniform float band_mid = 0.62;           // where the half-lit band turns full
uniform float band_soft = 0.07;
uniform float mid_level = 0.50;
uniform float lit_level = 0.62;          // the fully lit band: below 1 so the sun and the fill keep the hue
uniform vec3 shadow_tint : source_color = vec3(0.42, 0.40, 0.58);   // what the light leaves in the shade (cool)
uniform float shadow_level = 0.32;
uniform vec3 rim_color : source_color = vec3(1.0, 0.80, 0.55);
uniform float rim_strength = 0.22;
uniform float rim_power = 3.2;
uniform float max_albedo = 0.82;         // brightest channel of the painted colour (no paper-white sunlit fur)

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
	int kind = clean_kind;
	if (atlas_cells) {
		float cell = floor(fract(UV.x) * atlas_cols);
		kind = cell < 0.5 ? 2 : (cell < 1.5 ? 1 : 0);
	}
	float highlight = 0.0;
	if (kind == 1 || kind == 3) {
		col = kind == 1 ? clean_white : eye_dark;
		// One small painted highlight, up and to the left as seen from the camera.
		highlight = smoothstep(0.955, 0.975, dot(NORMAL, normalize(vec3(-0.35, 0.45, 0.82))));
		col = mix(col, vec3(1.0), highlight);
		col *= mix(1.0, COLOR.r, ao_strength * 0.4);
	} else if (kind == 2) {
		col *= mix(1.0, COLOR.r, ao_strength * 0.4);
	} else {
		float m = max(col.r, max(col.g, col.b));
		col *= m > max_albedo ? max_albedo / m : 1.0;
		col *= mix(1.0, COLOR.r, ao_strength);
		float d = detail_at(v_obj, v_objn) * 2.0 - 1.0;
		d *= d < 0.0 ? detail_dark : 1.0;
		col *= 1.0 + d * detail_strength;
	}
	col = mix(col, col * status_tint.rgb * 1.5 + status_tint.rgb * 0.08, status_tint.a);
	col = mix(col, vec3(1.0), flash * 0.45);
	ALBEDO = col;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	EMISSION = rim_color * rim * rim_strength * (0.35 + dot(col, vec3(0.3, 0.5, 0.2))) * (kind == 0 ? 1.0 : 0.3)
		+ vec3(0.25) * highlight
		+ vec3(1.0, 0.95, 0.85) * flash * 0.8 + status_tint.rgb * status_tint.a * 0.12;
}

void light() {
	float lit = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float a = smoothstep(band_edge - band_soft, band_edge + band_soft, lit);
	float b = smoothstep(band_mid - band_soft, band_mid + band_soft, lit);
	vec3 ramp = mix(shadow_tint * shadow_level, vec3(mid_level), a);
	ramp = mix(ramp, vec3(lit_level), b);
	DIFFUSE_LIGHT += ramp * LIGHT_COLOR / PI;
}
