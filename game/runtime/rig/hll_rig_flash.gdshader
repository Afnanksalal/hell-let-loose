shader_type canvas_item;
// Hit flash for HllRig: mixes every part toward one colour, keeping alpha, so the
// silhouette flashes without a second texture. Set on the rig node only while flashing;
// every part uses the parent material.

uniform vec4 flash_color : source_color = vec4(1.0);
uniform float flash : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	c.rgb = mix(c.rgb, flash_color.rgb, flash);
	COLOR = c;
}
