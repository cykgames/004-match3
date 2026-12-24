shader_type canvas_item;

// Candy-special marker overlay: draws the marker texture (stripes / bomb
// frame) but clips it to the alpha of the base candy sprite, so stripes never
// spill outside non-round candy silhouettes.
uniform sampler2D mask_tex : filter_linear;

void fragment() {
	vec4 mark = texture(TEXTURE, UV);
	float mask_a = texture(mask_tex, UV).a;
	COLOR = vec4(mark.rgb, mark.a * mask_a);
}
