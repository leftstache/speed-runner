shader_type canvas_item;

uniform float amount : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec4 orig = texture(TEXTURE, UV);
	float luma = dot(orig.rgb, vec3(0.299, 0.587, 0.114));

	// Almost black-and-white (~82% desaturated) so faint hints of color remain.
	vec3 desaturated = mix(orig.rgb, vec3(luma), 0.82);

	// Gently soften contrast and lift shadows for a faded, washed-out practice look
	// while keeping crisp pixel legibility.
	vec3 washed = mix(vec3(0.5), desaturated, 0.86) * vec3(0.96, 0.95, 0.98) + vec3(0.03);
	COLOR = vec4(mix(orig.rgb, clamp(washed, 0.0, 1.0), amount), orig.a);
}
