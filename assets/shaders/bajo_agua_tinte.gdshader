shader_type spatial;
render_mode unshaded, blend_mul, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// La otra mitad de la vista submarina: lo que el agua APAGA, por canal (Beer-Lambert). Va antes que la niebla
// (`bajo_agua.gdshader`), que es lo que el agua AÑADE. Tapar con un color oscuro no quita el rojo: la arena de
// cerca salía parda.
#include "res://assets/shaders/bajo_agua.gdshaderinc"

// Por metro de agua entre el ojo y lo que se mira.
const vec3 APAGA = vec3(0.26, 0.035, 0.02);

void fragment() {
	vec3 rayo;
	vec3 ojo = CAMERA_POSITION_WORLD;
	float d = agua_hasta(SCREEN_UV, ojo, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, rayo);
	if (d < 0.0) {
		discard;
	}
	ALBEDO = vec3(0.72, 0.95, 1.0) * exp(-APAGA * min(d, 60.0));
}
