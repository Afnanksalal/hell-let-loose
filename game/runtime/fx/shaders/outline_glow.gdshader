shader_type canvas_item;
// Thick outline around a sprite's alpha edge plus an optional soft rim glow.

uniform vec4 outline_color : source_color = vec4(0.114, 0.075, 0.188, 1.0);
uniform float outline_width : hint_range(0.0, 12.0) = 3.0;
uniform vec4 glow_color : source_color = vec4(0.36, 0.95, 0.77, 1.0);
uniform float glow_strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	vec2 px = TEXTURE_PIXEL_SIZE * outline_width;
	float edge = 0.0;
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.785398;
		edge = max(edge, texture(TEXTURE, UV + vec2(cos(a), sin(a)) * px).a);
	}
	vec4 ring = vec4(outline_color.rgb, edge * outline_color.a);
	vec4 result = mix(ring, base, base.a);
	float rim = (1.0 - base.a) * edge * glow_strength;
	result.rgb = mix(result.rgb, glow_color.rgb, rim);
	result.a = max(result.a, rim);
	COLOR = result * COLOR;
}
