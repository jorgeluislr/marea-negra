// Plantas de cerca (`Vegetacion`, en MultiMesh): color de vértice, meneo con el viento y hundido con
// la curvatura.
//
// El meneo va entero aquí, sin CPU: el viento llega como un solo uniform (`viento`, dirección ×
// fuerza de `Viento`) que pone `GestorTierra` cada frame, y cada planta lo desfasa con su propio
// número (`INSTANCE_CUSTOM.b`). El alfa del color de vértice dice cuánto se mueve cada vértice: 0 en
// el pie, 1 en la copa.
//
// Se hunde `d²/2R` como el agua, la tierra y el barco: a 400 m son 13 cm, pero si no lo hiciera la
// planta quedaría por encima de su propio suelo.
shader_type spatial;
// Sin recorte de caras: las frondas son tarjetas de una sola cara.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Hojas en tarjeta: lo transparente se recorta. Sin textura (los marcadores), blanco. Se REPITE: la
// corteza de los árboles va a lo largo con u pasando de 1 (ver `blender_src/plantas_comun.py`).
uniform sampler2D textura : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// Mapa de normales de la corteza (Poly Haven, convención OpenGL como la de Godot); plano en las
// tarjetas. Necesita las tangentes del .glb.
uniform sampler2D normales : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float recorte = 0.5;

uniform vec2 viento = vec2(1.0, 0.0);
uniform float radio_tierra = 637100.0;
// Metros que se desplaza la copa de una planta de 10 m con viento 1.
uniform float meneo = 0.35;
// Entre qué distancias se dibuja cada planta (de la CÁMARA a su pie), fundida en `fundido` metros con
// un tramado. El nodo va por parcelas y la distancia de un nodo es la de su centro: el relevo con el
// impostor (o entre el material con sombra y el de sin ella) tiene que ser planta a planta.
uniform float desde = 0.0;
uniform float hasta = 250.0;
uniform float fundido = 20.0;
// Las hojas (meneo ≥ 0,6) se iluminan como si la copa fuera una esfera con centro en `centro_copa`
// (espacio del modelo), mezclado con la normal de su plano en la proporción `esfera`. Así la copa
// tiene un lado al sol y otro en sombra, en vez de planos sueltos cada uno con su luz.
uniform float esfera = 0.0;
uniform vec3 centro_copa = vec3(0.0, 5.0, 0.0);
// En las plantas con ramas (mangle, caoba, uva de playa) el alfa de una hoja es 0,6 + el meneo de la
// madera donde nace: se le resta el 0,6 y se mece con su ramita. Sin esto se movía hasta una hoja
// entera más que ella y se veía suelta del tallo. La palmera no lo usa: sus frondas se mecen de 0,6 a 1.
uniform bool hojas_con_madera = false;
// La sombra de cerca: el material de ramilletes la proyecta también donde no se ve (por debajo de
// `desde`, donde se ven las hojas sueltas, que no dan sombra). Un modelo más simple para la sombra que
// el que se ve: la sombra era lo más caro de la vegetación en el bosque (~1,6 de 5,2 ms, 24-10-2026).
uniform bool sombra_cerca = false;
// Los ramilletes giran cada tarjeta de hojas hacia la cámara principal (de perfil se veía que eran
// planos, el usuario, 4-11-2026): 1 = de cara del todo, 0 = como se modeló. Solo en mallas que traen en
// UV2 el desplazamiento de cada vértice en su tarjeta (`plantas_comun.Malla.desplazamiento`); las
// frondas de las palmas y las hojas sueltas nacen de su tallo y no lo llevan (0).
uniform float encarar = 0.0;

varying vec3 tinte;
varying float dist_planta;
varying vec3 normal_hoja;
varying float es_hoja;
varying float pase_sombra;


// Tramado de ruido por píxel (interleaved gradient noise), el mismo en `vegetacion_impostor.gdshader`:
// con el mismo umbral, malla e impostor se reparten los píxeles sin dibujar nunca los dos.
float tramado(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}


// La base de una tarjeta que sale solo de su normal: la misma que en `plantas_comun.Malla.desplazamiento`.
void base_tarjeta(vec3 n, out vec3 l, out vec3 u) {
	l = cross(vec3(0.0, 1.0, 0.0), n);
	l = length(l) > 0.01 ? normalize(l) : vec3(1.0, 0.0, 0.0);
	u = cross(n, l);
}


void vertex() {
	// La instancia solo gira en vertical y escala igual en los tres ejes: la inversa es la
	// traspuesta entre la escala al cuadrado.
	es_hoja = COLOR.a >= 0.6 ? 1.0 : 0.0;
	if (encarar > 0.0 && es_hoja > 0.5) {
		// El centro de la tarjeta desde este vértice, y la tarjeta montada otra vez de cara a la cámara
		// principal (también en el pase de sombra: la sombra es de lo que se ve).
		vec3 l0, u0, l1, u1;
		base_tarjeta(NORMAL, l0, u0);
		vec3 c = VERTEX - l0 * UV2.x - u0 * UV2.y;
		mat3 b0 = mat3(MODEL_MATRIX);
		float e0 = length(b0[1]);
		vec3 ojo_m = transpose(b0) * (MAIN_CAM_INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz) / (e0 * e0);
		vec3 a_cam = normalize(ojo_m - c);
		vec3 n0 = dot(NORMAL, a_cam) < 0.0 ? -NORMAL : NORMAL;
		vec3 n1 = normalize(mix(n0, a_cam, encarar));
		base_tarjeta(n1, l1, u1);
		VERTEX = c + l1 * UV2.x + u1 * UV2.y;
		NORMAL = n1;
		TANGENT = l1;
		BINORMAL = u1;
	}
	// En el pase de sombra la cámara no es la principal (es la luz).
	pase_sombra = distance(INV_VIEW_MATRIX[3].xyz, MAIN_CAM_INV_VIEW_MATRIX[3].xyz) > 0.5 ? 1.0 : 0.0;
	bool sin_desde = sombra_cerca && pase_sombra > 0.5;
	if (es_hoja > 0.5 && esfera > 0.0) {
		NORMAL = normalize(mix(NORMAL, normalize(VERTEX - centro_copa), esfera));
	}
	normal_hoja = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	mat3 base = mat3(MODEL_MATRIX);
	float esc = length(base[1]);
	float fase = INSTANCE_CUSTOM.b * 6.2831853;
	float rafaga = 0.65 + 0.35 * sin(TIME * 1.3 + fase) + 0.15 * sin(TIME * 3.7 + fase * 2.0);
	float cuanto = (hojas_con_madera && es_hoja > 0.5) ? COLOR.a - 0.6 : COLOR.a;
	vec3 d = vec3(viento.x, 0.0, viento.y) * meneo * cuanto * rafaga * esc;
	VERTEX += transpose(base) * d / (esc * esc);
	// La cámara PRINCIPAL, también en el pase de sombra (en él CAMERA_POSITION_WORLD es la luz): si no,
	// la sombra se iría con la distancia a la luz.
	vec3 ojo = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	dist_planta = distance(MODEL_MATRIX[3].xz, ojo.xz);
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float dist = distance(p.xz, ojo.xz);
	VERTEX.y -= dist * dist / (2.0 * radio_tierra) / esc;
	tinte = COLOR.rgb * mix(0.82, 1.15, INSTANCE_CUSTOM.g);
	// Fuera de su tramo, la planta entera se colapsa a un punto: ni un píxel que calcular y descartar.
	// Solo en la franja del fundido decide el tramado del fragmento.
	if (dist_planta > hasta || (desde > 0.0 && !sin_desde && dist_planta < desde - fundido)) {
		VERTEX = vec3(0.0);
	}
}


void fragment() {
	float h = tramado(FRAGCOORD.xy);
	// Entra a partir de `desde` y sale en `hasta`; justo lo contrario que el material vecino.
	if (desde > 0.0 && !(sombra_cerca && pase_sombra > 0.5) && smoothstep(desde - fundido, desde, dist_planta) <= h) {
		discard;
	}
	if (smoothstep(hasta - fundido, hasta, dist_planta) > h) {
		discard;
	}
	vec4 t = texture(textura, UV);
	ALBEDO = t.rgb * tinte;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = recorte;
	NORMAL_MAP = texture(normales, UV).rgb;
	// La normal de esfera vale para las DOS caras de la hoja: sin esto, la cara de atrás la recibe
	// volteada y media copa sale negra.
	if (es_hoja > 0.5 && esfera > 0.0) {
		NORMAL = normal_hoja;
	}
	ROUGHNESS = 0.85;
	SPECULAR = 0.3;
	BACKLIGHT = tinte * 0.4;
}
