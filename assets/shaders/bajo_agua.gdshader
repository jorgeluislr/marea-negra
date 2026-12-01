shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// La NIEBLA de debajo del agua (29-11-2026, el usuario: "que solo se pueda ver una cantidad limitada de
// distancia, como una niebla oscura que no permite ver más lejos"). Un cuadro a pantalla completa que pone
// `BajoAgua` delante de la cámara cuando está en el agua o rozándola: tapa cada píxel según los metros de
// AGUA que hay hasta él, y a `vista` metros ya no se ve nada.
//
// Se decide píxel a píxel si el ojo está bajo la lámina (el punto del plano cercano contra el plano de la
// ola en la cámara): con la cámara a medias se ve la línea del agua cruzando la pantalla.
//
// Mezcla por alfa y no lee la pantalla: la copia de la pantalla se hace ANTES de los transparentes y en
// ella no está el mar. Por lo mismo la profundidad tampoco lo tiene, y mirando hacia arriba la distancia
// a la superficie se calcula con el plano.

#include "res://assets/shaders/bajo_agua.gdshaderinc"

void fragment() {
	vec3 rayo;
	vec3 ojo = CAMERA_POSITION_WORLD;
	float d = agua_hasta(SCREEN_UV, ojo, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, rayo);
	if (d < 0.0) {
		discard;
	}
	// Ya pegado al ojo hay agua que tiñe; luego se cierra despacio, y al final del todo.
	float tapa = 1.0 - 0.78 * exp(-1.4 * d / vista);
	tapa = mix(tapa, 1.0, smoothstep(0.4, 1.0, d / vista));
	// Más oscura cuanto más hondo y hacia abajo: la luz llega de arriba.
	float honda = max(ola_y - ojo.y, 0.0);
	float arriba = mix(0.25, 1.0, smoothstep(-0.7, 0.9, rayo.y));
	ALBEDO = color_niebla * luz * exp(-0.07 * honda) * arriba;
	ALPHA = tapa;
}
