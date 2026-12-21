// Gust ribbons above a wind lane (WindLane, chapter 2, 2026-12-21): thin
// strips that slide from the lane's upwind end (+Z) to its downwind end and
// fade in and out, so the wind's direction reads from any height. Each
// ribbon's UV2 is (its moment in the cycle, its own pace); UV.y runs from
// its head (0) to its tail (1).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform float half_length = 1.0;
uniform float strength = 1.0;   // 1 = BallPhysics.WIND_ACCEL
uniform vec4 tint : source_color = vec4(0.9, 0.96, 0.97, 1.0);
uniform float alpha = 0.42;

varying float fade;

void vertex() {
	float span = 2.0 * half_length;
	float pace = (0.9 + 0.8 * strength) * UV2.y;
	float travel = fract(UV2.x + TIME * pace / max(span, 0.5));
	VERTEX.z += half_length - travel * span;
	fade = smoothstep(0.0, 0.14, travel) * (1.0 - smoothstep(0.82, 1.0, travel));
}

void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = alpha * fade * (1.0 - UV.y) * (1.0 - UV.y * 0.5);
}
