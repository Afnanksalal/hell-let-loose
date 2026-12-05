shader_type canvas_item;
// Circle iris. Inside `radius` the screen shows through; the rim is a yellow
// ring and everything outside is plum ink.

uniform float radius : hint_range(0.0, 1.6) = 1.6;
uniform vec2 center = vec2(0.5, 0.5);
uniform float aspect = 1.7778;
uniform float ring = 0.035;
uniform vec4 ink : source_color = vec4(0.114, 0.075, 0.188, 1.0);
uniform vec4 rim : source_color = vec4(1.0, 0.824, 0.247, 1.0);

void fragment() {
	float dist = length((UV - center) * vec2(aspect, 1.0));
	if (dist < radius - ring) {
		discard;
	}
	COLOR = dist < radius ? rim : ink;
}
