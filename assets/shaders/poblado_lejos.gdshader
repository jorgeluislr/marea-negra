// El poblado visto de lejos (HLOD): una sola malla con el color en los vértices.
//
// Se hunde con la curvatura igual que la tierra y el agua (`d²/2R`, `Horizonte`): si no, a 3 km el
// pueblo quedaría 7 m por encima de su propia costa. `radio_tierra` lo pone el `GestorTierra` cada frame.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float radio_tierra = 637100.0;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = distance(w.xz, CAMERA_POSITION_WORLD.xz);
	// El nodo no gira ni escala: bajar en y local es bajar en y del mundo.
	VERTEX.y -= d * d / (2.0 * radio_tierra);
}

void fragment() {
	// El color de vértice es sRGB, como en el material de cerca (`vertex_color_is_srgb`).
	vec3 c = COLOR.rgb;
	ALBEDO = mix(pow((c + vec3(0.055)) / vec3(1.055), vec3(2.4)), c / vec3(12.92), lessThan(c, vec3(0.04045)));
	ROUGHNESS = 0.9;
	SPECULAR = 0.3;
}
