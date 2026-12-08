shader_type canvas_item;
// Pushes colors toward violet-teal shadows. amount 0 is day, 1 is night.

uniform vec4 shadow_tint : source_color = vec4(0.23, 0.18, 0.48, 1.0);
uniform vec4 light_tint : source_color = vec4(0.66, 0.78, 1.0, 1.0);
uniform float amount : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	float luma = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	vec3 toned = mix(shadow_tint.rgb, light_tint.rgb, luma) * (0.55 + luma * 0.6);
	c.rgb = mix(c.rgb, toned, amount * 0.75);
	COLOR = c;
}
