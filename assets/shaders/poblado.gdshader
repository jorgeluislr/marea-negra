// Los edificios del poblado vistos de cerca: texturas por capa (Meshy y Poly Haven, `KitPoblado.TEXTURAS`)
// teñidas con el color de la paleta de la nación.
//
// La malla (`KitPoblado`) trae en UV las coordenadas EN METROS proyectadas en el plano de cada cara y en
// UV2.x la CAPA de material (`KitPoblado.CAPAS`): 0 color liso; 1 revoco, 2 piedra, 3 teja, 4 tablilla,
// 5 madera, 6 cal, 7 bajo de mampostería, 8 tablas pintadas, 9 HOJA, 10 tablón del muelle, 11 TESTA
// (bocas de teja del alero, recortadas por la máscara del azul del ARM), 12 y 13 PUERTA (por fuera y por
// dentro, la imagen entera como la HOJA), 14 BRONCE y 15 INTERIOR (estas dos sin textura). Cada capa se escala a su baldosa
// real y se tiñe: el color de la textura se divide por su color MEDIO (su último mip) y se multiplica por
// el color de vértice; así de la foto queda la variación —juntas, manchas, chorretones— y el tono lo pone
// la nación. La HOJA (contraventana o puerta) no se repite: sus UV van de 0 a 1 en cada hoja.
//
// Las tres texturas de cada capa van en tres pilas (`Texture2DArray`), capa N en la rebanada N − 1.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2DArray capas_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray capas_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray capas_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

// Lado de cada baldosa (m), de la capa 1 a la 8. Las de Meshy, medidas a ojo sobre la imagen: unas siete
// filas de teja árabe (≈ 0,5 m cada una), unos diez mampuestos de fuerte de lado, ocho tablas de 20 cm.
uniform float baldosa_revoco = 3.0;
// `stone_wall` de Poly Haven: 2 m en su ficha; a 5 por las piedras mayores (el usuario, 29-11-2026).
uniform float baldosa_piedra = 5.0;
// La teja de su tamaño real (`KitPoblado.TEJA_BALDOSA`, que la pone en el material): era el doble, pedida
// grande el 6-11-2026, y el 8-11-2026 el usuario la quiso real.
uniform float baldosa_teja = 1.9;
// Teja plana de tablas: 7 hileras vistas de 15 cm por baldosa (era 2,5 m: hileras de 33 cm, el usuario la
// quiso real el 8-11-2026).
uniform float baldosa_tablilla = 1.05;
uniform float baldosa_madera = 2.0;
uniform float baldosa_cal = 3.0;
uniform float baldosa_bajo = 2.5;
uniform float baldosa_tablas = 1.8;
// Veta de los tablones del muelle (rough_wood, 0,5 m real): algo mayor para que se lea de lejos.
uniform float baldosa_tablon = 1.0;
// Contra la repetición: cada capa se mezcla con ella misma a otra escala, en manchas de `mancha`
// baldosas, conservando el contraste; y una variación de tono de `tono_mancha` m. Con la baldosa sola,
// la mampostería del fuerte y el ocre se veían en cuadrícula de lejos (7-11-2026).
uniform float mancha = 1.7;
uniform float tono_mancha = 6.5;
uniform float tono_variacion = 0.12;
// Solape de las hiladas de teja (capa 3), que la malla no lleva (cada canal es una tira del alero a la
// cumbrera): cada hilada se inclina cuesta abajo, con el pie levantado sobre la de abajo, y su cabeza
// queda en la sombra de la de arriba. Hilada y fase, las de `KitPoblado.TEJA_HILADA`/`TEJA_FASE`.
uniform float teja_hilada = 0.2714286;
uniform float teja_fase = 0.2432;
uniform float solape_inclina = 0.22;
uniform float solape_sombra = 0.5;
// Fuerza del mapa de normales: los muros se ven de lejos y un relieve fuerte hace ruido.
uniform float relieve = 0.8;
// Lo que se ve por las ventanas (capa 15, interior mapping): habitación (ancho, alto y fondo, m), luz,
// y alto del alféizar (el grosor de la pared lo lleva cada hueco) sobre el suelo de la habitación.
// La luz de fuera que se ve por las ventanas de enfrente (emisión).
uniform vec3 interior_cielo : source_color = vec3(0.6, 0.66, 0.72);
uniform vec3 interior_suelo_fuera : source_color = vec3(0.42, 0.37, 0.3);
uniform float interior_luz = 1.0;

varying flat float capa;
// Desplazamiento de la baldosa propio de cada casa (m): las casas del mismo tipo comparten malla y sin
// él todas llevarían la misma mancha en el mismo sitio.
varying flat vec2 corrimiento;
// La habitación que se ve por una ventana (capa 15): CUSTOM0 y CUSTOM1 de `KitPoblado.sala_hueco`.
varying flat vec4 sala;
varying flat vec4 enfrente;
varying flat vec4 enfrente2;

void vertex() {
	capa = UV2.x;
	sala = CUSTOM0;
	enfrente = CUSTOM1;
	enfrente2 = CUSTOM2;
	vec2 o = MODEL_MATRIX[3].xz;
	corrimiento = fract(sin(vec2(dot(o, vec2(12.9898, 78.233)), dot(o, vec2(39.3468, 11.135)))) * 43758.5453) * 17.0;
}

float azar(vec2 v) {
	return fract(sin(dot(v, vec2(127.1, 311.7))) * 43758.5453);
}

float ruido(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(azar(i), azar(i + vec2(1.0, 0.0)), f.x), mix(azar(i + vec2(0.0, 1.0)), azar(i + vec2(1.0)), f.x), f.y);
}

vec3 a_lineal(vec3 c) {
	return mix(pow((c + vec3(0.055)) / vec3(1.055), vec3(2.4)), c / vec3(12.92), lessThan(c, vec3(0.04045)));
}

void fragment() {
	int c = int(capa + 0.5);
	vec3 tinte = a_lineal(COLOR.rgb);
	vec3 albedo = tinte;
	vec3 nor = vec3(0.5, 0.5, 1.0);
	vec3 arm = vec3(1.0, 0.9, 0.0);
	float metal = 0.0;
	vec3 fuera = vec3(0.0);
	if (c == 14) {
		// BRONCE (la campana): metal de un solo color en toda la pieza (el usuario, 8-11-2026: las manchas
		// de pátina salían grises y las de deslustre se veían como manchas; "el color debería ser parejo").
		// Sin textura ni mapa de normales. El tono del vértice oscurece la cara de dentro.
		float sombra = clamp(dot(tinte, vec3(1.0)) / dot(a_lineal(vec3(0.4, 0.31, 0.18)), vec3(1.0)), 0.15, 1.0);
		albedo = vec3(0.55, 0.35, 0.15) * sombra;
		metal = 1.0;
		arm = vec3(1.0, 0.38, 0.0);
	} else if (c == 15) {
		// INTERIOR (lo que se ve por una ventana o tronera; era una pantalla negra, el usuario 8-11-2026):
		// interior mapping. Desde el punto del hueco se sigue el rayo de la cámara: primero por el GROSOR
		// del muro (las jambas, el dintel y el alféizar del hueco, el grosor de SU pared) y luego por una
		// habitación de la casa (sus medidas y las ventanas de la pared de enfrente vienen en CUSTOM0 y
		// CUSTOM1). Se pinta la cara que toca: cal (o tablas) en jambas y paredes,
		// madera en suelo y techo; más oscuro hacia el fondo y en el techo. UV = posición en el hueco (m,
		// desde el centro del alféizar); UV2.y = alto del hueco; COLOR.a = su medio ancho. El marco de la
		// cara (tangente y binormal) sale de las derivadas en pantalla.
		vec3 dp1 = dFdx(VERTEX);
		vec3 dp2 = dFdy(VERTEX);
		vec2 du1 = dFdx(UV);
		vec2 du2 = dFdy(UV);
		float det = du1.x * du2.y - du2.x * du1.y;
		vec3 eje_u = normalize((dp1 * du2.y - dp2 * du1.y) / det);
		vec3 eje_v = normalize((dp2 * du1.x - dp1 * du2.x) / det);
		vec3 rayo = -VIEW;
		vec3 d = vec3(dot(rayo, eje_u), dot(rayo, eje_v), max(-dot(rayo, NORMAL), 1e-3));
		float dx = abs(d.x) < 1e-5 ? 1e-5 : d.x;
		float dy = abs(d.y) < 1e-5 ? -1e-5 : d.y;
		float aw = max(COLOR.a, 0.05);
		// UV2.y: grosor de la pared (cm, en las decenas) y alto del hueco (m, en las unidades). Pared fina
		// (< 10 cm): casa de tablas, y jambas y habitación son de tablas; si no, de cal.
		float grueso = floor(UV2.y / 10.0) / 100.0;
		float al = mod(UV2.y, 10.0);
		bool tablas = grueso < 0.1;
		float c_pared = tablas ? 7.0 : 5.0;
		float b_pared = tablas ? baldosa_tablas : baldosa_cal;
		vec3 med_pared = textureLod(capas_color, vec3(0.0, 0.0, c_pared), 12.0).rgb;
		vec3 o = vec3(UV.x, UV.y, 0.0);
		vec3 cal = textureLod(capas_color, vec3(0.0, 0.0, 5.0), 12.0).rgb;
		vec3 mad = textureLod(capas_color, vec3(0.0, 0.0, 4.0), 12.0).rgb;
		vec3 madera = a_lineal(vec3(0.45, 0.33, 0.22));
		// El grosor del muro.
		float tx = (sign(dx) * aw - o.x) / dx;
		float ty = dy > 0.0 ? (al - o.y) / dy : -o.y / dy;
		float tz = grueso / d.z;
		float t = min(min(tx, ty), tz);
		vec3 q = o + d * t;
		vec3 col;
		float luz;
		if (t < tz) {
			if (t == tx) {
				col = textureLod(capas_color, vec3(q.zy / b_pared, c_pared), 1.0).rgb / max(med_pared, vec3(0.02)) * tinte;
				luz = 0.75;
			} else {
				col = textureLod(capas_color, vec3(q.xz / b_pared, c_pared), 1.0).rgb / max(med_pared, vec3(0.02)) * tinte;
				luz = dy > 0.0 ? 0.45 : 0.95;
			}
			luz *= mix(1.0, 0.6, q.z / grueso);
		} else {
			// La habitación de la casa (`KitPoblado.sala_hueco`, CUSTOM0 y CUSTOM1): de `sala.x` a `sala.y` a lo
			// largo del muro, `sala.z` de fondo hasta la pared de enfrente, del suelo (`enfrente.w` bajo el
			// alféizar) al techo (`sala.w` sobre él). Coordenadas desde la cara de dentro del muro.
			float fondo = max(sala.z, 0.3);
			vec3 r = vec3(q.x, q.y, 0.0);
			tx = ((dx > 0.0 ? sala.y : sala.x) - r.x) / dx;
			ty = dy > 0.0 ? (sala.w - r.y) / dy : (-enfrente.w - r.y) / dy;
			tz = fondo / d.z;
			t = min(min(tx, ty), tz);
			q = r + d * t;
			if (t == tz) {
				col = textureLod(capas_color, vec3(q.xy / b_pared, c_pared), 2.0).rgb / max(med_pared, vec3(0.02)) * tinte;
				luz = 0.55;
				// Las ventanas de la pared de enfrente, en su sitio y del tamaño de esta: abiertas, la luz de
				// fuera; cerradas, la contraventana por dentro.
				for (int i = 0; i < 4; i++) {
					float xv = i == 0 ? enfrente.x : i == 1 ? enfrente.y : i == 2 ? enfrente2.x : enfrente2.y;
					if (abs(q.x - xv) < aw && q.y > 0.0 && q.y < al) {
						bool abierta = (int(enfrente.z + 0.5) & (1 << i)) != 0;
						if (abierta) {
							// Fuera: el suelo de la calle abajo y el cielo arriba (el horizonte, a la altura del ojo
							// de quien mira, más o menos a media ventana).
							float cielo = smoothstep(0.3, 0.5, q.y / al);
							fuera = mix(interior_suelo_fuera, interior_cielo * (0.85 + 0.3 * q.y / al), cielo);
							col = vec3(0.0);
						} else {
							// La contraventana cerrada, por dentro (la imagen de la hoja, de las dos hojas).
							float hx = (q.x - xv) / aw;
							vec2 uh = vec2(fract(hx > 0.0 ? 1.0 - hx : hx + 1.0), 1.0 - q.y / al);
							vec3 med_h = textureLod(capas_color, vec3(0.0, 0.0, 8.0), 12.0).rgb;
							col = textureLod(capas_color, vec3(uh, 8.0), 1.0).rgb / max(med_h, vec3(0.02))
								* a_lineal(vec3(0.24, 0.4, 0.3));
							luz = 0.5;
						}
					}
				}
			} else if (t == ty) {
				col = textureLod(capas_color, vec3(q.xz / baldosa_madera, 4.0), 2.0).rgb / max(mad, vec3(0.02)) * madera;
				luz = dy > 0.0 ? 0.3 : 0.8;
			} else {
				col = textureLod(capas_color, vec3(q.zy / b_pared, c_pared), 2.0).rgb / max(med_pared, vec3(0.02)) * tinte;
				luz = 0.65;
			}
			luz *= 0.55 * mix(1.0, 0.45, clamp(q.z / fondo, 0.0, 1.0));
		}
		albedo = col * luz * interior_luz;
		arm = vec3(1.0, 1.0, 0.0);
	} else if (c > 0) {
		float b = c == 1 ? baldosa_revoco : c == 2 ? baldosa_piedra : c == 3 ? baldosa_teja
			: c == 4 ? baldosa_tablilla : c == 5 ? baldosa_madera : c == 6 ? baldosa_cal
			: c == 7 ? baldosa_bajo : c == 8 ? baldosa_tablas : c == 10 ? baldosa_tablon : 1.0;
		// La hoja: la imagen entera una vez. UV.y va de 0 al pie a −1 en lo alto; la imagen, de 1 a 0.
		// La teja tampoco se corre: sus canales en relieve caen en las columnas del dibujo.
		vec2 m = c == 3 ? UV : UV + corrimiento;
		// La testa (11): sus UV ya son de imagen (un periodo de canal a lo ancho, la banda a lo alto).
		vec2 uv = c == 9 || c == 12 || c == 13 ? vec2(UV.x, 1.0 + UV.y) : c == 11 ? UV : m / b;
		vec3 p = vec3(uv, float(c - 1));
		vec2 dx = dFdx(uv);
		vec2 dy = dFdy(uv);
		vec3 col = textureGrad(capas_color, p, dx, dy).rgb;
		vec3 media = textureLod(capas_color, vec3(0.5, 0.5, p.z), 12.0).rgb;
		nor = textureGrad(capas_normal, p, dx, dy).rgb;
		arm = textureGrad(capas_arm, p, dx, dy).rgb;
		if (c == 3) {
			// t = 0 en el pie de la hilada, 1 en su cabeza (bajo el pie de la de arriba). UV.y baja
			// cuesta arriba, y el verde del mapa de normales (OpenGL) mira hacia arriba de la imagen:
			// restarle inclina la normal cuesta abajo.
			float t = fract((teja_fase - UV.y) / teja_hilada);
			vec3 nn = nor * 2.0 - 1.0;
			nn.y -= solape_inclina * (1.0 - smoothstep(0.85, 1.0, t));
			nor = normalize(nn) * 0.5 + 0.5;
			arm.r *= 1.0 - solape_sombra * smoothstep(0.78, 1.0, t);
		}
		if (c == 11 && arm.b < 0.5) {
			// Fuera de la teja (la máscara va en el azul del ARM): ni color ni sombra.
			discard;
		}
		// (No en la teja plana, 4: la otra lectura, a otra escala, montaba hileras de dos alturas.)
		// (Ni en la piedra, 2: montaba unas piedras sobre otras.)
		if (c != 2 && c != 3 && c != 4 && c != 9 && c != 11 && c != 12 && c != 13) {
			// Segunda lectura a otra escala y corrida, mezclada por manchas; la suma se reescala para que
			// la mezcla no quede más lisa que cada una (la varianza de dos mitades es la mitad).
			vec3 q = vec3(uv * 0.71 + vec2(0.43, 0.17), p.z);
			vec3 col2 = textureGrad(capas_color, q, dx * 0.71, dy * 0.71).rgb;
			float w = smoothstep(0.3, 0.7, ruido(m / (b * mancha)));
			col = media + ((col - media) * (1.0 - w) + (col2 - media) * w) / sqrt((1.0 - w) * (1.0 - w) + w * w);
			nor = mix(nor, textureGrad(capas_normal, q, dx * 0.71, dy * 0.71).rgb, w);
			arm = mix(arm, textureGrad(capas_arm, q, dx * 0.71, dy * 0.71).rgb, w);
		}
		albedo = clamp(col / max(media, vec3(0.02)), vec3(0.0), vec3(2.5)) * tinte;
		if (c != 9 && c != 11 && c != 12 && c != 13) {
			albedo *=1.0 + tono_variacion * (ruido(m / tono_mancha) * 2.0 - 1.0);
		}
	}
	ALBEDO = albedo;
	NORMAL_MAP = nor;
	NORMAL_MAP_DEPTH = relieve;
	AO = arm.r;
	ROUGHNESS = arm.g;
	METALLIC = metal;
	EMISSION = fuera;
	SPECULAR = 0.3;
}
