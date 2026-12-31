shader_type canvas_item;

uniform float intensity : hint_range(0.0, 1.0) = 1.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = UV;
	float t = TIME;

	// Two VHS tracking bands scrolling upward to evoke tape rewind.
	float band1 = smoothstep(0.055, 0.0, abs(fract(uv.y + t * 0.65) - 0.35));
	float band2 = smoothstep(0.03, 0.0, abs(fract(uv.y + t * 1.15) - 0.78));
	float band = clamp(band1 + band2 * 0.8, 0.0, 1.0);

	// Subtle horizontal tape wobble inside tracking bands.
	float line_noise = hash12(vec2(floor(uv.y * 240.0), floor(t * 30.0))) - 0.5;
	uv.x += (line_noise * 0.018 * band + sin(uv.y * 40.0 - t * 28.0) * 0.0018) * intensity;
	uv = clamp(uv, vec2(0.001), vec2(0.999));

	// Soft 5-tap horizontal blur + subtle chromatic split.
	float blur_step = 0.0032 * intensity;
	float chroma = (0.0035 + 0.004 * band) * intensity;
	vec3 col = vec3(0.0);
	float weights[5] = float[5](0.12, 0.22, 0.32, 0.22, 0.12);
	for (int i = -2; i <= 2; i++) {
		float off = float(i) * blur_step;
		float w = weights[i + 2];
		float r = texture(TEXTURE, clamp(uv + vec2(off + chroma, 0.0), vec2(0.0), vec2(1.0))).r;
		float g = texture(TEXTURE, clamp(uv + vec2(off, 0.0), vec2(0.0), vec2(1.0))).g;
		float b = texture(TEXTURE, clamp(uv + vec2(off - chroma, 0.0), vec2(0.0), vec2(1.0))).b;
		col += vec3(r, g, b) * w;
	}

	// Black-and-white desaturation with a faint cool VCR tint.
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 mono = vec3(luma) * vec3(0.92, 0.97, 1.06);
	vec3 vhs = mix(col, mono, 0.88 * intensity);

	// Crisp scanlines + fine static snow strongest on the tracking bands.
	float scan = 1.0 - (0.14 * intensity * (0.5 + 0.5 * sin(uv.y * 480.0)));
	vhs *= scan;

	float grain = (hash12(floor(uv * vec2(256.0, 224.0)) + vec2(floor(t * 60.0), 0.0)) - 0.5);
	vhs += vec3(grain * (0.09 + 0.24 * band) * intensity);
	vhs += vec3(0.14 * band * intensity);

	vec4 orig = texture(TEXTURE, UV);
	COLOR = vec4(mix(orig.rgb, clamp(vhs, 0.0, 1.0), intensity), orig.a);
}
