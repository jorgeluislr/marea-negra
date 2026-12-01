// Terreno de las islas por altura, pendiente y las manchas de la selva, en triplanar: fondo de coral bajo
// el agua, arena mojada en la orilla, arena seca, hierba, tierra roja en las cuestas y en manchas,
// hojarasca donde crece la selva, y roca en lo empinado (de costa abajo, oscura arriba).
//
// Texturas de FOTO, CC0 (Poly Haven y ambientCG, ver `assets/models/PROCEDENCIA.md`), desde el
// 28-10-2026; antes eran ruido de dos colores. Cada píxel solo lee las capas que pesan en él: con ocho
// texturas en triplanar serían 24 lecturas por píxel en toda la isla.
//
// Mismo enfoque que `AcabadoMadera`: unas pocas texturas TILEABLES compartidas por todas las
// islas, proyectadas en triplanar por coordenadas de mundo, en vez de un atlas horneado por isla.
// Una isla de 500 m con un atlas de 4096² daría un píxel cada 12 cm; la baldosa repetida da el
// detalle que se quiera en cualquier isla, y el reparto lo deciden la altura y la pendiente, que
// ya están en la malla.
//
// Se hunde con la curvatura del planeta igual que el agua (`agua.gdshader`) y que el barco
// (`Barco`): `d²/2R` con `d` la distancia HORIZONTAL a la cámara y `R` el de `Horizonte`, que lo
// pone `GestorTierra` cada frame. Si no, una isla lejana flota por encima de su propio mar.
shader_type spatial;
render_mode world_vertex_coords, cull_back, diffuse_burley, specular_schlick_ggx;

// El reparto del fondo marino entre arena y coral, el mismo que ve el agua (14-11-2026).
#include "res://assets/shaders/fondo_marino.gdshaderinc"

uniform sampler2D arena : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D hierba : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roca : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arena_mojada : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D fondo : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tierra_roja : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D suelo_selva : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roca_costa : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// Relieve: el mapa de normales de cada capa (el usuario, 29-10-2026: primero la roca, que se veía plana,
// y luego las demás). Solo se leen donde su capa pesa. A la roca le hace falta el doble: a 1 apenas se
// notaba a la sombra.
uniform sampler2D normal_roca : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_roca_costa : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_arena : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_arena_mojada : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_hierba : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tierra_roja : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_suelo_selva : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_fondo : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float fuerza_normal_roca = 2.0;
uniform float fuerza_normal_suelo = 2.0;
// La arena (el usuario, 29-10-2026: no le gustaba la baldosa de `sand_01`): una arena fina de cerca y,
// encima, una playa fotografiada desde el aire de 20 m (`arena_grande`) que da las ondulaciones, las
// manchas y las huellas de lejos; con una sola baldosa de 2 m la repetición se ve en cuanto se mira
// a lo largo de la playa. Las fotos son de playas oscuras: `color_arena` fija el color MEDIO de la arena
// seca (el de `sand_01`, de playa caribeña) sin tocar el dibujo; `iguala_arena` 0 deja el de la foto.
uniform sampler2D arena_grande : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_arena_grande : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rep_arena_grande = 0.05;
uniform float mezcla_arena_grande = 1.0;
uniform float fuerza_normal_grande = 1.0;
uniform vec3 color_arena : source_color = vec3(0.659, 0.596, 0.443);
uniform float iguala_arena = 1.0;
// Repeticiones por metro de cada baldosa: 1 / su tamaño real, redondeado para que 100 m quepan un
// número entero de veces (ver `origen_mundo` más abajo).
uniform float rep_arena = 0.35;
uniform float rep_hierba = 0.18;
uniform float rep_roca = 0.12;
uniform float rep_arena_mojada = 0.53;
uniform float rep_fondo = 0.5;
uniform float rep_tierra_roja = 0.5;
uniform float rep_suelo_selva = 0.33;
uniform float rep_roca_costa = 0.05;
// Tierra desnuda: en las cuestas desde esta pendiente, y en manchas (ruido grande) por la hierba.
uniform float pendiente_tierra = 0.2;
uniform float manchas_tierra = 0.8;
// Cuánto tapa la tierra a la hierba (con 1 eran manchas granates lisas) y cuánto oscurece la hojarasca,
// que está a la sombra de la copa.
uniform float cubre_tierra = 0.7;
uniform float sombra_selva = 0.7;
// La roca de costa pasa a roca oscura entre estas dos cotas sobre el agua.
uniform vec2 cota_roca_alta = vec2(6.0, 20.0);
// Contra la repetición de la baldosa (el usuario, 28-10-2026: se veía en la arena y en la hojarasca):
// cada capa de suelo se lee dos veces, la segunda girada 90° y a otra escala, y un ruido de ~2 m pasa
// de una a otra; encima, el brillo varía con un ruido de ~30 m. El giro es de 90° porque cualquier otro
// ángulo haría saltar la textura en cada recentrado (ver `origen_mundo`); por lo mismo, la segunda
// escala también cumple que 100 m quepan un número entero de veces.
uniform float rompe_baldosa = 1.0;
uniform float variacion_brillo = 0.15;
uniform float rep2_arena = 0.52;
uniform float rep2_arena_mojada = 0.43;
uniform float rep2_hierba = 0.41;
uniform float rep2_tierra_roja = 0.41;
uniform float rep2_suelo_selva = 0.27;
// La arena (la de 1,6 m de `sand_01`, con conchas y huellas que se reconocían) seguía repitiéndose con las dos
// lecturas: va en mosaico ESTOCÁSTICO (Heitz y Neyret 2018, Mikkelsen 2022). Una rejilla de triángulos
// de este lado; cada vértice lleva su desplazamiento y su giro (de 90° en 90°) al azar, y en cada punto
// se mezclan las tres lecturas de su triángulo conservando el contraste. 100 m tienen que caber un
// número entero de celdas, y la rejilla da la vuelta a los 100 m como la textura.
uniform float celda_estocastica = 2.5;
// La hojarasca entra con una linde irregular: un ruido de ~3 m mueve el umbral de cota y de pendiente, y
// las hojas claras de la propia textura asoman antes que las oscuras.
uniform float linde_selva = 1.0;
// Hasta qué cota sobre el agua llega la arena, en metros.
uniform float cota_arena = 1.8;
// Pendiente (1 − normal.y) a partir de la cual asoma la roca. 0,3 son ~46°.
uniform float pendiente_roca = 0.3;
// Lo que oscurece la arena mojada y el fondo.
uniform vec3 tinte_mojado = vec3(0.55, 0.5, 0.42);
// Nivel del agua en reposo, en Y de mundo. Lo pone `GestorTierra` desde `Oleaje.nivel`.
uniform float nivel_agua = 0.0;
uniform float radio_tierra = 6371000.0;

// La vegetación de LEJOS, donde ya no se dibujan plantas (`Vegetacion`): se pinta la copa con las
// mismas reglas y el mismo ruido con que `Vegetacion.poblar()` siembra, así que la selva no cambia
// de sitio al pasar de impostor a color. Los números los pone `Vegetacion.aplicar_a_tierra()`.
uniform float cota_orilla = 4.0;
uniform float cota_minima_plantas = 0.6;
uniform float pendiente_max_plantas = 0.3;
uniform float pendiente_matorral = 0.18;
uniform float prob_palmera = 0.3;
uniform float prob_matorral = 0.35;
uniform float cota_mangle = 4.0;
uniform float pendiente_mangle = 0.03;
uniform float prob_mangle = 0.55;
uniform float prob_selva_min = 0.15;
uniform float prob_selva_max = 0.75;
uniform float celda_ruido = 90.0;
// Entre estas dos distancias entra el color de la copa (y se van los impostores).
uniform float plantas_desde = 2200.0;
uniform float plantas_hasta = 2500.0;
uniform vec3 color_copa : source_color = vec3(0.10, 0.22, 0.07);
// Cuánto suelo tapa la copa con la densidad máxima.
uniform float tapa_copa = 0.9;
// Claros de los poblados (`Vegetacion.poner_claros`): (x, z, radio) absolutos. Ahí no se pinta la copa
// lejana, igual que `Vegetacion.poblar` no siembra dentro de su planta.
uniform vec4 claros[8];
uniform int n_claros = 0;

varying vec3 pos_mundo;
varying vec3 normal_mundo;
varying vec2 pos_absoluta;
varying float dist_camara;
// Dónde cae el cero local en el mapa absoluto (autoload `Origen`). La textura va en absoluto o
// resbalaría sobre la isla a cada recentrado, y basta con el origen MÓDULO 100 m: las tres baldosas
// (2,86, 5,56 y 8,33 m) caben un número entero de veces en 100, y el origen va en metros enteros,
// así que `mod` es exacto en precisión simple. Si cambian las repeticiones, que 100 m siga siendo
// múltiplo de todas (100 × repeticiones por metro, entero).
global uniform vec2 origen_mundo;


void vertex() {
	pos_mundo = VERTEX + vec3(mod(origen_mundo.x, 100.0), 0.0, mod(origen_mundo.y, 100.0));
	normal_mundo = NORMAL;
	float d = distance(VERTEX.xz, CAMERA_POSITION_WORLD.xz);
	pos_absoluta = VERTEX.xz + origen_mundo;
	dist_camara = d;
	VERTEX.y -= d * d / (2.0 * radio_tierra);
}


// El hash y el ruido de `Vegetacion` (`_hash`, `ruido`), con `uint`, que da la vuelta igual que el
// `& 0xFFFFFFFF` de allí.
float hash_planta(int ix, int iz) {
	uint h = uint(ix) * 374761393u + uint(iz) * 668265263u;
	h = (h ^ (h >> 13u)) * 1274126177u;
	h = h ^ (h >> 16u);
	return float(h & 65535u) / 65535.0;
}


float ruido(vec2 p) {
	vec2 q = p / celda_ruido;
	vec2 i = floor(q);
	vec2 f = q - i;
	f = f * f * (3.0 - 2.0 * f);
	int ix = int(i.x);
	int iz = int(i.y);
	float a = mix(hash_planta(ix, iz), hash_planta(ix + 1, iz), f.x);
	float b = mix(hash_planta(ix, iz + 1), hash_planta(ix + 1, iz + 1), f.x);
	return mix(a, b, f.y);
}


// Probabilidad de planta en un sitio: la de `Vegetacion.especie_en()` sin la tirada.
float densidad_plantas(float alto, float pendiente, float mancha) {
	if (alto < cota_minima_plantas || pendiente > pendiente_max_plantas) {
		return 0.0;
	}
	// Zonas (14-11-2026): la playa (donde se pinta arena) con palmeras y uva; detrás, lo bajo y llano
	// con manglar; las laderas con cactus y maguey.
	if (alto <= cota_arena) {
		return prob_palmera;   // ya con la uva de playa sumada (`aplicar_a_tierra`)
	}
	if (alto <= cota_mangle && pendiente <= pendiente_mangle) {
		return prob_mangle;
	}
	if (pendiente > pendiente_matorral) {
		return prob_matorral * 0.4;   // el cactus y el maguey (`aplicar_a_tierra`)
	}
	return mix(prob_selva_min, prob_selva_max, smoothstep(0.3, 0.7, mancha));
}


// Solo se leen los ejes que pesan: en el suelo casi llano solo el de arriba, una lectura por capa en vez
// de tres (los pesos vienen ya sin los ejes despreciables, ver `fragment`). Con `textureGrad` y las
// derivadas calculadas FUERA de los `if`: dentro de un `if` que no toman igual los cuatro píxeles de un
// bloque, las derivadas implícitas de `texture` no valen y el mip sale mal en las lindes entre capas.
//
// Cada lectura de color va con la de su mapa de normales en el MISMO sitio, con el mismo giro y
// desplazamiento (si no, el relieve no casaría con el dibujo). `fz` es la fuerza; con 0 no se lee. La
// normal sale en el plano de la proyección (`nt`), y `triplanar` la pasa al mundo.

// La pendiente del mapa de normales en `uv` (ya escalado), x-y entre −1 y 1.
vec2 lee_n(sampler2D t, vec2 uv, vec2 dx, vec2 dy) {
	return textureGrad(t, uv, dx, dy).rg * 2.0 - 1.0;
}


vec3 una(sampler2D t, sampler2D tn, float fz, vec2 uv, vec2 dx, vec2 dy, float rep, float rep2, float f, out vec2 nt) {
	vec3 a = vec3(0.0);
	nt = vec2(0.0);
	if (f < 0.99) {
		a = textureGrad(t, uv * rep, dx * rep, dy * rep).rgb;
		// El relieve, solo de la lectura que domina: leer los dos mapas costaba una lectura más por capa y
		// en la franja de paso no se nota.
		if (fz > 0.0 && f < 0.5) {
			nt = lee_n(tn, uv * rep, dx * rep, dy * rep);
		}
	}
	if (f > 0.01) {
		// La segunda lectura, girada 90° (u, v) → (v, −u) y a otra escala.
		vec2 g = vec2(uv.y, -uv.x) * rep2 + vec2(0.37, 0.61);
		vec2 gx = vec2(dx.y, -dx.x) * rep2;
		vec2 gy = vec2(dy.y, -dy.x) * rep2;
		a = mix(a, textureGrad(t, g, gx, gy).rgb, f);
		if (fz > 0.0 && f >= 0.5) {
			// Su pendiente vuelve al plano sin girar: (x, y) → (−y, x).
			vec2 b = lee_n(tn, g, gx, gy);
			nt = vec2(-b.y, b.x);
		}
	}
	nt *= fz;
	return a;
}


// Giro de `k` cuartos de vuelta.
vec2 gira90(vec2 v, int k) {
	if (k == 1) {
		return vec2(v.y, -v.x);
	}
	if (k == 2) {
		return -v;
	}
	if (k == 3) {
		return vec2(-v.y, v.x);
	}
	return v;
}


// El mosaico estocástico de la arena, en el plano `uv` (metros).
vec3 estocastica(sampler2D t, sampler2D tn, float fz, vec2 uv, vec2 dx, vec2 dy, float rep, out vec2 nt) {
	vec2 q = uv / celda_estocastica;
	vec2 i = floor(q);
	vec2 f = q - i;
	// Cada celda, dos triángulos; sus vértices y sus pesos baricéntricos.
	vec2 v1 = f.x > f.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
	vec3 b = f.x > f.y ? vec3(1.0 - f.x, f.x - f.y, f.y) : vec3(1.0 - f.y, f.y - f.x, f.x);
	vec2 vs[3] = { vec2(0.0), v1, vec2(1.0) };
	int n = int(round(100.0 / celda_estocastica));
	vec3 media = textureLod(t, vec2(0.5), 12.0).rgb;
	vec3 suma = vec3(0.0);
	vec2 suma_n = vec2(0.0);
	float w2 = 0.0;
	float wt = 0.0;
	vec3 cs[3];
	vec2 ns[3];
	vec3 ws;
	for (int k = 0; k < 3; k++) {
		ivec2 id = ivec2(i + vs[k]);
		id = ((id % n) + n) % n;
		float h1 = hash_planta(id.x, id.y);
		float h2 = hash_planta(id.x + 977, id.y + 331);
		int giro = int(h1 * 4.0) % 4;
		vec2 c_uv = gira90(uv * rep, giro) + vec2(h1 * 7.31, h2 * 3.77);
		vec2 c_dx = gira90(dx * rep, giro);
		vec2 c_dy = gira90(dy * rep, giro);
		cs[k] = textureGrad(t, c_uv, c_dx, c_dy).rgb;
		// La pendiente, desgirada al plano de `uv`.
		ns[k] = fz > 0.0 ? gira90(lee_n(tn, c_uv, c_dx, c_dy), (4 - giro) % 4) : vec2(0.0);
		// Pesos afilados (si no, todo sale borroso en el centro del triángulo) y algo más para la lectura
		// más contrastada, que es la que se vería encima.
		ws[k] = pow(b[k], 5.0) * (0.5 + length(cs[k] - media));
		wt += ws[k];
	}
	ws /= max(wt, 1e-5);
	for (int k = 0; k < 3; k++) {
		suma += ws[k] * (cs[k] - media);
		suma_n += ws[k] * ns[k];
		w2 += ws[k] * ws[k];
	}
	// Con la varianza: mezclar tres lecturas apaga el contraste (y el relieve), se les devuelve.
	float k_var = 1.0 / sqrt(max(w2, 1e-5));
	nt = suma_n * k_var * fz;
	return media + suma * k_var;
}


// Una capa en triplanar: devuelve el color y deja en `nw` su normal de mundo, con la mezcla «whiteout»
// (Golus 2017: la normal de la cara se suma a la del mapa en el plano de cada proyección). `est` pone el
// eje de arriba en mosaico estocástico.
vec3 triplanar(sampler2D t, sampler2D tn, float fz, vec3 p, vec3 dx, vec3 dy, vec3 w, float rep, float rep2,
		float f, bool est, vec3 n, out vec3 nw) {
	vec3 c = vec3(0.0);
	vec2 m;
	nw = vec3(0.0);
	if (w.x > 0.0) {
		c += una(t, tn, fz, p.zy, dx.zy, dy.zy, rep, rep2, f, m) * w.x;
		nw += vec3(sqrt(max(1.0 - dot(m, m), 0.0)) * n.x, m.y + n.y, m.x + n.z) * w.x;
	}
	if (w.y > 0.0) {
		c += (est ? estocastica(t, tn, fz, p.xz, dx.xz, dy.xz, rep, m) : una(t, tn, fz, p.xz, dx.xz, dy.xz, rep, rep2, f, m)) * w.y;
		nw += vec3(m.x + n.x, sqrt(max(1.0 - dot(m, m), 0.0)) * n.y, m.y + n.z) * w.y;
	}
	if (w.z > 0.0) {
		c += una(t, tn, fz, p.xy, dx.xy, dy.xy, rep, rep2, f, m) * w.z;
		nw += vec3(m.x + n.x, m.y + n.y, sqrt(max(1.0 - dot(m, m), 0.0)) * n.z) * w.z;
	}
	nw = normalize(nw);
	return c;
}


void fragment() {
	vec3 n = normalize(normal_mundo);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	// Los ejes que pesan menos del 3 % se quitan (y se reparte su peso): no se nota y ahorra lecturas.
	w = max(w - 0.03, vec3(0.0));
	w /= (w.x + w.y + w.z);
	float alto = pos_mundo.y - nivel_agua;
	float pendiente = 1.0 - n.y;

	float mancha = ruido(pos_absoluta);
	vec3 dpx = dFdx(pos_mundo);
	vec3 dpy = dFdy(pos_mundo);
	// Cuál de las dos lecturas de cada capa manda aquí (ruido de ~2 m, menos que la baldosa más grande de
	// suelo: con 4 m la hojarasca, de 3 m, apenas cambiaba), con una franja de paso ancha.
	float f2 = smoothstep(0.3, 0.7, ruido(pos_absoluta * (celda_ruido / 2.0) + vec2(17.0, 71.0))) * rompe_baldosa;
	// Pesos de cada capa, de abajo arriba. La linde de la arena se rompe con un ruido fino para que no
	// sea una curva de nivel.
	float quiebre = (ruido(pos_absoluta * 7.0 + vec2(311.0, 97.0)) - 0.5) * 1.2;
	float m_fondo = 1.0 - smoothstep(-0.6, -0.1, alto);
	float m_mojada = (1.0 - m_fondo) * (1.0 - smoothstep(0.15, 0.7, alto + quiebre * 0.3));
	float m_arena = 1.0 - smoothstep(cota_arena - 0.4, cota_arena + 0.6, alto + quiebre);
	float m_roca = smoothstep(pendiente_roca - 0.08, pendiente_roca + 0.08, pendiente);
	// La hojarasca donde la selva es espesa (mismas reglas y ruido que siembran los árboles); la tierra
	// roja en las cuestas y en manchas sueltas por la hierba.
	// Antes era un corte: `alto > cota_orilla && pendiente <= pendiente_matorral`, y en una malla de
	// triángulos la pendiente es lineal a trozos, así que la linde salía en línea recta.
	float borde = (ruido(pos_absoluta * 30.0 + vec2(41.0, 7.0)) - 0.5) * linde_selva;
	float m_selva = smoothstep(0.45, 0.7, mancha)
		* smoothstep(cota_orilla - 1.0, cota_orilla + 1.0, alto + quiebre * 0.5 + borde * 2.0)
		* (1.0 - smoothstep(pendiente_matorral - 0.04, pendiente_matorral + 0.06, pendiente + borde * 0.12));
	float m_tierra = max(smoothstep(pendiente_tierra, pendiente_tierra + 0.08, pendiente),
		smoothstep(manchas_tierra, manchas_tierra + 0.06, ruido(pos_absoluta * 1.7 + vec2(53.0, 17.0))));
	m_tierra *= 1.0 - m_selva;

	// Solo se lee la textura de una capa si pesa algo en este píxel. `nn` es la normal de mundo, que se
	// mezcla capa a capa como el color.
	vec3 nn;
	vec3 nc;
	// De lejos el relieve no se ve y cuesta lo mismo: el del suelo se apaga entre 25 y 45 m, el de la roca
	// (de rasgos más grandes) entre 60 y 100. Con normales en todo, el bosque a pie subía 0,86 ms de GPU.
	float fz_suelo = fuerza_normal_suelo * (1.0 - smoothstep(25.0, 45.0, dist_camara));
	float fz_roca = fuerza_normal_roca * (1.0 - smoothstep(60.0, 100.0, dist_camara));
	// La hierba es la base, pero donde otra capa la tapa del todo (dentro del bosque, en la playa, en la
	// roca) no se lee: eran cuatro lecturas tiradas en cada píxel de hojarasca.
	vec3 c = vec3(0.0);
	nn = n;
	if (max(max(m_selva, m_arena), max(m_mojada, max(m_fondo, m_roca))) < 0.999) {
		c = triplanar(hierba, normal_hierba, fz_suelo, pos_mundo, dpx, dpy, w, rep_hierba, rep2_hierba, f2, false, n, nn);
	}
	float r = 0.95;
	if (m_selva > 0.001) {
		vec3 c_selva = triplanar(suelo_selva, normal_suelo_selva, fz_suelo, pos_mundo, dpx, dpy, w, rep_suelo_selva, rep2_suelo_selva, f2, false, n, nc);
		// En la franja de paso, las hojas claras ganan y las oscuras (el hueco entre hojas) pierden: la
		// linde sigue el dibujo de la hojarasca en vez de ser un degradado.
		float claro = dot(c_selva, vec3(0.3, 0.59, 0.11));
		float m_hoja = clamp(m_selva + (claro - 0.3) * 2.0 * m_selva * (1.0 - m_selva) * 4.0 * linde_selva, 0.0, 1.0);
		c = mix(c, c_selva * sombra_selva, m_hoja);
		nn = mix(nn, nc, m_hoja);
	}
	if (m_tierra > 0.001) {
		c = mix(c, triplanar(tierra_roja, normal_tierra_roja, fz_suelo, pos_mundo, dpx, dpy, w, rep_tierra_roja, rep2_tierra_roja, f2, false, n, nc), m_tierra * cubre_tierra);
		nn = mix(nn, nc, m_tierra * cubre_tierra);
	}
	// La playa grande, solo en el eje de arriba (la playa es llana), para la arena seca y la mojada.
	vec3 k_grande = vec3(1.0);
	vec2 n_grande = vec2(0.0);
	if ((m_arena > 0.001 || m_mojada > 0.001 || m_fondo > 0.001) && mezcla_arena_grande > 0.0) {
		vec2 uv_g = pos_mundo.xz * rep_arena_grande;
		vec3 g = textureGrad(arena_grande, uv_g, dpx.xz * rep_arena_grande, dpy.xz * rep_arena_grande).rgb;
		k_grande = mix(vec3(1.0), g / max(textureLod(arena_grande, vec2(0.5), 12.0).rgb, vec3(1e-3)), mezcla_arena_grande);
		n_grande = lee_n(normal_arena_grande, uv_g, dpx.xz * rep_arena_grande, dpy.xz * rep_arena_grande)
			* fuerza_normal_grande * (1.0 - smoothstep(60.0, 100.0, dist_camara)) * w.y;
	}
	if (m_arena > 0.001) {
		vec3 c_arena = triplanar(arena, normal_arena, fz_suelo, pos_mundo, dpx, dpy, w, rep_arena, rep2_arena, f2, true, n, nc);
		c_arena *= mix(vec3(1.0), color_arena / max(textureLod(arena, vec2(0.5), 12.0).rgb, vec3(1e-3)), iguala_arena);
		c = mix(c, c_arena * k_grande, m_arena);
		nn = mix(nn, normalize(nc + vec3(n_grande.x, 0.0, n_grande.y)), m_arena);
		r = mix(r, 0.9, m_arena);
	}
	if (m_mojada > 0.001) {
		c = mix(c, triplanar(arena_mojada, normal_arena_mojada, fz_suelo, pos_mundo, dpx, dpy, w, rep_arena_mojada, rep2_arena_mojada, f2, true, n, nc) * k_grande, m_mojada);
		nn = mix(nn, normalize(nc + vec3(n_grande.x, 0.0, n_grande.y)), m_mojada);
		r = mix(r, 0.45, m_mojada);
	}
	if (m_fondo > 0.001) {
		// El fondo marino: ARENA (la de la playa, con sus ondulaciones grandes) o CORAL y roca, en manchas,
		// con roca en las cuestas y arena junto a la playa (`fondo_coral`, el mismo reparto que ve el agua), y
		// los dos en mosaico estocástico. Hasta el 14-11-2026 era solo coral, en baldosas de 2 m sin mosaico:
		// se veía repetido al asomar el lecho entre olas y al bucear.
		float coral = fondo_coral(pos_absoluta, alto, pendiente);
		vec3 c_f = vec3(0.0);
		vec3 n_f = n;
		if (coral < 0.999) {
			c_f = triplanar(arena, normal_arena, fz_suelo, pos_mundo, dpx, dpy, w, rep_arena, rep2_arena, f2, true, n, nc)
				* k_grande;
			n_f = normalize(nc + vec3(n_grande.x, 0.0, n_grande.y));
		}
		if (coral > 0.001) {
			vec3 c_coral = triplanar(fondo, normal_fondo, fz_suelo, pos_mundo, dpx, dpy, w, rep_fondo, rep_fondo, 0.0, true, n, nc);
			c_f = mix(c_f, c_coral, coral);
			n_f = normalize(mix(n_f, nc, coral));
		}
		c = mix(c, c_f, m_fondo);
		nn = mix(nn, n_f, m_fondo);
		r = mix(r, mix(0.8, 0.6, coral), m_fondo);
	}
	if (m_roca > 0.001) {
		float alta = smoothstep(cota_roca_alta.x, cota_roca_alta.y, alto);
		vec3 c_roca = vec3(0.0);
		vec3 n_roca = n;
		if (alta < 0.999) {
			c_roca = triplanar(roca_costa, normal_roca_costa, fz_roca, pos_mundo, dpx, dpy, w, rep_roca_costa, rep_roca_costa, 0.0, false, n, n_roca);
		}
		if (alta > 0.001) {
			c_roca = mix(c_roca, triplanar(roca, normal_roca, fz_roca, pos_mundo, dpx, dpy, w, rep_roca, rep_roca, 0.0, false, n, nc), alta);
			n_roca = mix(n_roca, nc, alta);
		}
		c = mix(c, c_roca, m_roca);
		nn = mix(nn, n_roca, m_roca);
		r = mix(r, 0.85, m_roca);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(nn), 0.0)).xyz);
	// El brillo varía a ~30 m, también contra la repetición (se ve de lejos, donde la baldosa ya es pequeña).
	c *= 1.0 + variacion_brillo * (ruido(pos_absoluta * 3.0 + vec2(5.0, 29.0)) * 2.0 - 1.0);
	// Mojada, más oscura: en la orilla, que es donde se ve en el aire. Bajo el agua vuelve a ser clara desde el
	// 29-11-2026: el mar se ve POR DENTRO y lo que el agua apaga ya lo apaga ella; con el tinte también, la
	// arena del fondo salía gris y a media luz.
	float mojado = (1.0 - smoothstep(-1.0, 0.0, alto)) * smoothstep(-0.9, -0.25, alto);
	c *= mix(vec3(1.0), tinte_mojado, mojado);
	// De lejos, la copa.
	float lejos = smoothstep(plantas_desde, plantas_hasta, dist_camara);
	if (lejos > 0.0) {
		float dens = densidad_plantas(alto, pendiente, mancha) / max(prob_selva_max, 1e-3);
		for (int k = 0; k < n_claros; k++) {
			dens *= smoothstep(claros[k].z * 0.85, claros[k].z, distance(pos_absoluta, claros[k].xy));
		}
		c = mix(c, color_copa * (0.85 + 0.3 * mancha), clamp(dens, 0.0, 1.0) * tapa_copa * lejos);
	}

	ALBEDO = c;
	ROUGHNESS = r;
	SPECULAR = 0.35;
}
