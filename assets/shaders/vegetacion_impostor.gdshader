// Plantas a media distancia (`Vegetacion`): un plano de cara a la cámara con el dibujo de su especie.
//
// La malla es un cuadrado de 1 × 1 con el pie en el origen; la instancia lo escala (ancho en x, alto
// en y) y aquí se gira hacia la cámara solo en horizontal, que es como se ve un árbol de lejos. El
// atlas lleva una columna por especie, y la especie viene en `INSTANCE_CUSTOM.r` (especie / `especies`).
//
// Mismo viento y mismo hundido que `vegetacion.gdshader`: a 2,5 km la curvatura baja 4,9 m.
shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, diffuse_burley, specular_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 viento = vec2(1.0, 0.0);
uniform float radio_tierra = 637100.0;
uniform float meneo = 0.35;
// Desde dónde se dibuja (lo que hay antes es de la malla), planta a planta: ver `vegetacion.gdshader`.
uniform float desde = 250.0;
uniform float fundido = 20.0;
// Cuántas especies (columnas) tiene el atlas: `Vegetacion.ESPECIES`.
uniform int especies = 4;

varying vec3 tinte;
varying float dist_planta;
// 1 = siempre impostor, también de cerca: el interior de las agrupaciones (el manglar), donde no hay
// modelos (`Vegetacion.poblar`, `INSTANCE_CUSTOM.a`).
varying float siempre;


float tramado(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}


void vertex() {
	vec3 pie = MODEL_MATRIX[3].xyz;
	dist_planta = distance(pie.xz, CAMERA_POSITION_WORLD.xz);
	float ancho = length(MODEL_MATRIX[0].xyz);
	float alto = length(MODEL_MATRIX[1].xyz);
	vec3 der = vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z);
	der = length(der) > 1e-4 ? normalize(der) : vec3(1.0, 0.0, 0.0);
	float fase = INSTANCE_CUSTOM.b * 6.2831853;
	float rafaga = 0.65 + 0.35 * sin(TIME * 1.3 + fase);
	vec3 w = pie + der * VERTEX.x * ancho + vec3(0.0, VERTEX.y * alto, 0.0);
	w.xz += viento * meneo * VERTEX.y * VERTEX.y * rafaga * alto * 0.1;
	float dist = distance(w.xz, CAMERA_POSITION_WORLD.xz);
	w.y -= dist * dist / (2.0 * radio_tierra);
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
	// Luz de copa: hacia arriba y un poco hacia la cámara.
	vec3 hacia = normalize(vec3(CAMERA_POSITION_WORLD.x - w.x, 0.0, CAMERA_POSITION_WORLD.z - w.z));
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(vec3(0.0, 1.0, 0.0) + hacia * 0.6), 0.0)).xyz);
	float n = float(especies);
	UV = vec2((UV.x + floor(INSTANCE_CUSTOM.r * n + 0.5)) / n, UV.y);
	tinte = vec3(mix(0.82, 1.15, INSTANCE_CUSTOM.g));
	siempre = INSTANCE_CUSTOM.a;
	// Más cerca que su tramo, el impostor entero se colapsa a un punto: dibujado de cerca y descartado
	// píxel a píxel costaba casi 1 ms a pie de playa, porque de cerca cada impostor ocupa mucha pantalla.
	if (dist_planta < desde - fundido && siempre < 0.5) {
		VERTEX = vec3(0.0, 0.0, 1.0);
	}
}


void fragment() {
	if (siempre < 0.5 && smoothstep(desde - fundido, desde, dist_planta) <= tramado(FRAGCOORD.xy)) {
		discard;
	}
	vec4 t = texture(atlas, UV);
	ALBEDO = t.rgb * tinte;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.9;
}
