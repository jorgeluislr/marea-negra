// Terreno de las islas: arena, hierba y roca por altura y pendiente, en triplanar.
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

uniform sampler2D arena : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D hierba : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roca : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// Repeticiones por metro de cada baldosa.
uniform float rep_arena = 0.35;
uniform float rep_hierba = 0.18;
uniform float rep_roca = 0.12;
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
uniform float prob_selva_min = 0.15;
uniform float prob_selva_max = 0.75;
uniform float celda_ruido = 90.0;
// Entre estas dos distancias entra el color de la copa (y se van los impostores).
uniform float plantas_desde = 2200.0;
uniform float plantas_hasta = 2500.0;
uniform vec3 color_copa : source_color = vec3(0.10, 0.22, 0.07);
// Cuánto suelo tapa la copa con la densidad máxima.
uniform float tapa_copa = 0.9;

varying vec3 pos_mundo;
varying vec3 normal_mundo;
varying vec2 pos_absoluta;
varying float dist_camara;
// Dónde cae el cero local en el mapa absoluto (autoload `Origen`). La textura va en absoluto o
// resbalaría sobre la isla a cada recentrado, y basta con el origen MÓDULO 100 m: las tres baldosas
// (2,86, 5,56 y 8,33 m) caben un número entero de veces en 100, y el origen va en metros enteros,
// así que `mod` es exacto en precisión simple. Si cambian las repeticiones, que 100 m siga siendo
// múltiplo de todas.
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
	if (alto <= cota_orilla) {
		return prob_palmera;   // ya con la uva de playa de la orilla sumada (`aplicar_a_tierra`)
	}
	if (pendiente > pendiente_matorral) {
		return prob_matorral * 0.4;
	}
	return mix(prob_selva_min, prob_selva_max, smoothstep(0.3, 0.7, mancha));
}


vec3 triplanar(sampler2D t, vec3 p, vec3 w, float rep) {
	return texture(t, p.zy * rep).rgb * w.x
		+ texture(t, p.xz * rep).rgb * w.y
		+ texture(t, p.xy * rep).rgb * w.z;
}


void fragment() {
	vec3 n = normalize(normal_mundo);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float alto = pos_mundo.y - nivel_agua;
	float pendiente = 1.0 - n.y;

	vec3 c_arena = triplanar(arena, pos_mundo, w, rep_arena);
	vec3 c_hierba = triplanar(hierba, pos_mundo, w, rep_hierba);
	vec3 c_roca = triplanar(roca, pos_mundo, w, rep_roca);

	// La linde de la arena se rompe con la propia hierba, para que no sea una curva de nivel.
	float quiebre = (c_hierba.g - 0.3) * 1.5;
	float m_arena = 1.0 - smoothstep(cota_arena - 0.4, cota_arena + 0.6, alto + quiebre);
	float m_roca = smoothstep(pendiente_roca - 0.08, pendiente_roca + 0.08, pendiente);
	vec3 c = mix(c_hierba, c_arena, m_arena);
	c = mix(c, c_roca, m_roca);
	// Mojado junto al agua y bajo ella.
	float mojado = 1.0 - smoothstep(-0.2, 0.5, alto);
	c *= mix(vec3(1.0), tinte_mojado, mojado);
	// De lejos, la copa.
	float lejos = smoothstep(plantas_desde, plantas_hasta, dist_camara);
	if (lejos > 0.0) {
		float mancha = ruido(pos_absoluta);
		float dens = densidad_plantas(alto, pendiente, mancha) / max(prob_selva_max, 1e-3);
		c = mix(c, color_copa * (0.85 + 0.3 * mancha), clamp(dens, 0.0, 1.0) * tapa_copa * lejos);
	}

	ALBEDO = c;
	ROUGHNESS = mix(mix(0.92, 0.85, m_roca), 0.45, mojado);
	SPECULAR = 0.35;
}
