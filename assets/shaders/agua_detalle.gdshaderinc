// Detalle del agua más fino que la ola: lo que se dibuja en la normal y lo que, por no caber en
// el píxel, pasa a la rugosidad. Va en un include, y no dentro de `agua.gdshader`, para que el
// espejo de las pruebas (`tools/espejo_oleaje.gdshader`) lea exactamente la misma función.
//
// Necesita `oleaje.gdshaderinc` incluido antes.
//
// **La cuenta que manda es la de Cox y Munk (1954)**: midiendo desde avión el brillo del sol
// sobre el mar sacaron la pendiente cuadrática media de la superficie, `0,003 + 0,00512·U` con
// U en m/s. Casi toda está en olas de menos de un metro, que la malla no puede dibujar. Antes de
// esto el agua solo tenía la de los ocho trenes de Gerstner y tres rizos de 5 mm: medido, el
// **6 %** de lo que pide el viento junto a la cámara y el **0,7 %** a 600 m, sin nada en la
// rugosidad. Eso es lo que se veía como cristal.
//
// El reparto, de grande a pequeño:
// - los trenes de Gerstner dibujan lo suyo en la malla;
// - seis octavas de ruido (2,1 m a 10 cm) dibujan en la NORMAL la parte del resto que les toca
//   por la anchura de banda que cubren — en escala logarítmica, como el rango de saturación del
//   espectro, donde cada octava lleva la misma pendiente;
// - lo que queda por debajo de 10 cm, hasta el pico capilar de 1,7 cm, va siempre a la
//   rugosidad;
// - y lo que NO cabe en el píxel —una octava más corta que unos píxeles, o un tren de Gerstner
//   que el LOD ha apagado— no se pierde: pasa a la rugosidad. Si se perdiera, el mar lejano
//   volvería a ser un espejo justo donde más se nota.

// Pendiente cuadrática media que el viento pide a la superficie (Cox-Munk). La empuja `Oleaje`.
uniform float pendiente_viento = 0.0;
// Altura de la mar, pico a pico, para saber cuándo un punto está en la cresta. La empuja `Oleaje`.
uniform float ola_altura = 1.0;
// Cuánto aclara la cresta: el agua es fina allí y deja pasar la luz.
uniform float tono_cresta : hint_range(0.0, 1.0) = 0.45;

const int DETALLE_N = 6;
const float DETALLE_LARGO_MAX = 2.1;    // m
const float DETALLE_RAZON = 0.55;       // de una octava a la siguiente: no es 1/2, para no cuadrar
const float LARGO_CAPILAR = 0.017;      // m: el pico de las ondas capilares
// Pendiente cuadrática media de `ruido_d` en una celda de lado 1, MEDIDA con la batería
// (`mundo` / textura del mar), no calculada: depende del hash y del interpolante. Con 1,0 las
// seis octavas dibujaban 0,0357 donde se les pedían 0,0496.
const float RUIDO_PENDIENTE2 = 0.72;


// Coordenadas del ruido en el marco del viento (x a lo largo, y de través), relativas al barco y
// con su camino sumado: ver `ruido_ref` y `ruido_acum` en `oleaje.gdshaderinc`. Girar el viento
// gira el ruido alrededor del barco y no del cero del mundo.
//
// `ruido_acum` va en precisión simple y crece con lo navegado, y eso tiene un precio que conviene
// saber: la octava más fina mide 10 cm y tras 120 km su coordenada de ruido pasa del millón de
// celdas, donde un `float` solo distingue octavos de celda (1,2 cm). Tras 50 km son 3 mm. Se ve
// como nada; si algún día se ve, la salida es un ruido periódico con el camino reducido a su
// periodo.
vec2 _marco_viento(vec2 p, vec2 viento) {
	vec2 rel = p - ruido_ref;
	return vec2(dot(rel, viento), dot(rel, vec2(-viento.y, viento.x))) + ruido_acum;
}


uint _hash_u(uvec2 q) {
	q = q * uvec2(1597334673u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334673u;
	n ^= n >> 16u;
	n *= 2246822519u;
	n ^= n >> 13u;
	return n;
}


vec2 _gradiente(ivec2 c) {
	uint h = _hash_u(uvec2(c));
	float a = float(h & 65535u) / 65535.0 * 6.2831853;
	return vec2(cos(a), sin(a));
}


// Ruido de gradiente con su derivada analítica (x = valor, yz = gradiente). Analítica para no
// evaluarlo tres veces por diferencias finitas.
vec3 ruido_d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	ivec2 c = ivec2(i);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	vec2 du = 30.0 * f * f * (f * (f - 2.0) + 1.0);
	vec2 ga = _gradiente(c);
	vec2 gb = _gradiente(c + ivec2(1, 0));
	vec2 gc = _gradiente(c + ivec2(0, 1));
	vec2 gd = _gradiente(c + ivec2(1, 1));
	float va = dot(ga, f);
	float vb = dot(gb, f - vec2(1.0, 0.0));
	float vc = dot(gc, f - vec2(0.0, 1.0));
	float vd = dot(gd, f - vec2(1.0, 1.0));
	float k = va - vb - vc + vd;
	float v = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
	vec2 d = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
		+ du * (u.yx * k + vec2(vb, vc) - va);
	return vec3(v, d);
}


// Pendiente cuadrática media que dan los trenes de Gerstner a amplitud plena: Σ ½(k·A)².
float _pendiente2_gerstner() {
	float s = 0.0;
	for (int i = 0; i < OLEAJE_N; i++) {
		float ka = ola_coef[i].x * ola_coef[i].y;
		s += 0.5 * ka * ka;
	}
	return s;
}


// Las CALMAS y los RIZOS de la racha: cuánto de la textura fina le toca a este sitio, con media 1
// (29-11-2026, el usuario: que el brillo "no se vea tan parejo"). Cox-Munk da la media del mar; en el agua
// de verdad el viento la reparte a manchas alargadas que corren con él, y las calmas espejean mientras los
// rizos apagan el reflejo. `mv` va en el marco del viento.
float agua_racha(vec2 mv) {
	vec2 q = vec2(mv.x - 3.0 * ola_t, mv.y);
	float v = 0.65 * ruido_d(q * vec2(0.020, 0.055) + vec2(91.7, 13.3)).x
		+ 0.35 * ruido_d(q * vec2(0.09, 0.16) + vec2(5.9, 47.1)).x;
	return mix(0.10, 1.90, smoothstep(-0.24, 0.24, v));
}


// Gradiente del relieve fino en `p` (xy) y las dos varianzas de pendiente (z = la que se
// dibuja, w = la que no cabe en el píxel y hay que llevar a la rugosidad).
//
// `huella` es lo que mide un píxel sobre el agua, en metros.
vec4 agua_detalle_c(vec2 p, float dist, float huella, OlaCosta c) {
	vec2 viento = ola_dir[0];
	vec2 mv = _marco_viento(p, viento);
	float resto = max(pendiente_viento - _pendiente2_gerstner(), 0.0) * agua_racha(mv);
	float largo_min = DETALLE_LARGO_MAX * pow(DETALLE_RAZON, float(DETALLE_N - 1));
	float banda = log(DETALLE_LARGO_MAX / largo_min) / log(DETALLE_LARGO_MAX / LARGO_CAPILAR);
	float por_octava = resto * banda / float(DETALLE_N);
	float oculta = resto * (1.0 - banda);
	float dibujada = 0.0;

	vec2 g = vec2(0.0);
	float largo = DETALLE_LARGO_MAX;
	for (int o = 0; o < DETALLE_N; o++) {
		// Cada octava va en su dirección, abierta en abanico alrededor del viento, y a la
		// velocidad de fase de agua profunda de su longitud: unas olas adelantan a otras.
		float ang = float(o) * 2.39996 - 0.6;   // ángulo áureo: no se repiten
		vec2 dir = normalize(viento * cos(ang * 0.45) + vec2(-viento.y, viento.x) * sin(ang * 0.45));
		vec2 lat = vec2(-dir.y, dir.x);
		float frec = 1.0 / largo;
		float vel = sqrt(9.81 * largo / 6.2831853);
		// El marco de la octava es el del viento girado `b`: se gira `mv` y no el punto.
		float b = ang * 0.45;
		vec2 mo = vec2(mv.x * cos(b) + mv.y * sin(b), mv.y * cos(b) - mv.x * sin(b));
		vec2 q = vec2(mo.x - vel * ola_t, mo.y) * frec + vec2(float(o) * 17.3, float(o) * 5.1);
		// Se ve entera si cubre seis píxeles, y nada por debajo de dos: lo que no cabe, a la
		// rugosidad.
		float w = smoothstep(2.0 * huella, 6.0 * huella, largo);
		// Pendiente pedida = (a·frec)²·RUIDO_PENDIENTE2 → a·frec = sqrt(por_octava / RUIDO).
		float af = sqrt(por_octava / RUIDO_PENDIENTE2);
		vec2 d = ruido_d(q).yz * af;
		g += (dir * d.x + lat * d.y) * w;
		dibujada += por_octava * w * w;
		oculta += por_octava * (1.0 - w * w);
		largo *= DETALLE_RAZON;
	}

	// Lo que el LOD ha quitado a los trenes de Gerstner tampoco se pierde.
	float cede = 0.0;
	for (int i = 0; i < OLEAJE_N; i++) {
		float k = ola_coef[i].x;
		float a0 = oleaje_amp(i, p, 0.0, c, cede);
		float a1 = oleaje_amp(i, p, dist, c, cede);
		oculta += 0.5 * k * k * max(a0 * a0 - a1 * a1, 0.0);
	}
	return vec4(g, dibujada, oculta);
}


// Lo mismo, leyendo el mapa de la costa aquí (para el espejo de las pruebas).
vec4 agua_detalle(vec2 p, float dist, float huella) {
	return agua_detalle_c(p, dist, huella, oleaje_costa_en(p));
}


// Cuánto se aclara el agua por estar en la cresta (0 en el valle). `alto` es lo que la ola ha
// subido este punto sobre la lámina en reposo.
//
// Satura al 30 % de la altura nominal y no a la mitad, que sería la cresta de un tren solo: los
// ocho se cruzan y se cancelan, y en 80 m de mar con viento 1 la cresta más alta llega a 0,59 m
// de los 1,04 de media altura. Saturando ahí, la menos clara de las crestas sacaba 0,15.
float agua_tono_cresta(float alto) {
	return smoothstep(0.0, 0.3 * max(ola_altura, 0.01), alto) * tono_cresta;
}


// --- Agua somera: se ve el fondo -----------------------------------------------------------------
//
// Junto a la orilla el agua deja ver el fondo (14-11-2026, el usuario: "más cristalina, que se vea la
// arena"). El mar es OPACO a propósito —el recorte de la bodega, el coste y el orden de dibujo cuentan con
// ello—, así que no se vuelve transparente: PINTA el fondo que tiene debajo, la misma textura que pone la
// tierra bajo el agua (`fondo` de tierra.gdshader, a su misma escala y en la misma posición del mundo), y
// encima lo que absorbe la columna de agua de ida y de vuelta (Beer-Lambert): mucho rojo, poco verde y
// casi nada de azul, que es lo que hace turquesa el agua clara sobre arena. La profundidad sale del mapa de
// la costa (`OlaCosta`, y), así que a 25 m o fuera del mapa el agua es la de siempre. No se ven las rocas
// de verdad, solo arena: junto a las playas es lo que hay.

#include "res://assets/shaders/fondo_marino.gdshaderinc"

// Dónde cae el cero local en el mapa absoluto (autoload `Origen`, parámetro global). Lo usan el fondo
// somero y la espuma de la estela, que se dibujan en ABSOLUTO para no saltar a cada recentrado.
global uniform vec2 origen_mundo;
// La textura del fondo y su repetición: las pone `Oleaje.aplicar()`, sacadas del material de la tierra.
uniform sampler2D fondo_agua : source_color, hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rep_fondo_agua = 0.5;
uniform float fondo_activo = 0.0;
// Coeficiente de absorción del agua clara por canal (1/m), del orden del agua oceánica limpia: el rojo
// se apaga en un par de metros, el azul aguanta decenas. El 29-11-2026, más clara en verde y azul (0,09 / 0,06
// antes), que el usuario pidió más transparencia; el rojo no, que es el que hace el turquesa.
const vec3 AGUA_ABSORBE = vec3(0.45, 0.055, 0.035);
// La TURBIDEZ: lo que el agua tapa por igual en todos los colores, por metro (30-11-2026, el usuario: que se vea
// transparente "pero no tan cristalino que se vea todo el fondo"). La absorción sola quita color, no enturbia, y
// el fondo se veía nítido a diez metros. Lo que tapa lo pone el VELO del agua: verde claro en lo somero, que es
// arena en suspensión con luz, y el color del agua honda según baja. La comparten el fondo pintado y lo que
// se ve de verdad a través: con una cuenta distinta habría un borde entre los dos.
uniform float turbidez = 0.22;
const vec3 AGUA_VELO = vec3(0.008, 0.125, 0.135);


// Lo que deja pasar el agua por canal tras `camino` metros (de bajada y de vuelta).
vec3 agua_pasa(float camino) {
	return exp(-(AGUA_ABSORBE + turbidez) * max(camino, 0.0));
}


// El color del agua que tapa, con `h` metros de fondo debajo.
vec3 agua_velo(vec3 hondo, float h) {
	return mix(mix(hondo, AGUA_VELO, clamp(turbidez * 6.0, 0.0, 1.0)), hondo, smoothstep(2.0, 12.0, h));
}

#ifdef ESPUMA_SIN_MIP
#define FONDO_LEE(uv) textureLod(fondo_agua, uv, 0.0).rgb
#else
#define FONDO_LEE(uv) texture(fondo_agua, uv).rgb
#endif


// El color del agua con `h` metros de fondo debajo del punto local `p`: el del agua honda (`hondo`) donde
// no se ve el fondo, y el fondo apagado por el agua donde sí. `desvio` corre el fondo como lo haría la
// refracción de la ola.
// La arena del fondo (`arena` de la tierra, la de la playa) y su repetición: las pone `Oleaje.aplicar()`.
uniform sampler2D arena_agua : source_color, hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rep_arena_agua = 0.5;

#ifdef ESPUMA_SIN_MIP
#define FONDO_LOD 0.0
#else
#define FONDO_LOD -1.0
#endif


// El color del FONDO bajo el punto local `p` (sin el agua encima), con `h` metros de agua y la pendiente
// `tanb`: arena o coral según `fondo_coral` (el mismo reparto que la tierra, `fondo_marino.gdshaderinc`),
// cada uno en mosaico estocástico. Corrido `desvio` por la refracción y fundido a su color medio de lejos.
// Con una sola textura de coral en baldosa de 2 m, el dibujo se parecía un 41-47 % a sí mismo 2 m más allá.
vec3 agua_fondo_color(vec2 p, vec2 desvio, float dist, float h, float tanb) {
	vec2 pm = p + desvio + mod(origen_mundo, 100.0);
	float pendiente = 1.0 - inversesqrt(1.0 + tanb * tanb);
	float coral = fondo_coral(p + origen_mundo, -h, pendiente);
	float lejos = smoothstep(25.0, 110.0, dist);
	vec3 c_coral = textureLod(fondo_agua, vec2(0.5), 12.0).rgb;
	vec3 c_arena = textureLod(arena_agua, vec2(0.5), 12.0).rgb;
	vec3 c = mix(c_arena, c_coral, coral);
	if (lejos < 1.0) {
		vec3 cerca = c;
		if (coral > 0.0) {
			c_coral = fondo_estocastico(fondo_agua, pm, rep_fondo_agua, 1.25, FONDO_LOD);
		}
		if (coral < 1.0) {
			c_arena = fondo_estocastico(arena_agua, pm, rep_arena_agua, 1.25, FONDO_LOD);
		}
		c = mix(mix(c_arena, c_coral, coral), cerca, lejos);
	}
	return c;
}


vec3 agua_somera(vec3 hondo, vec2 p, float h, vec2 desvio, float dist, float tanb) {
	if (fondo_activo < 0.5 || h >= 25.0) {
		return hondo;
	}
	vec3 fondo = agua_fondo_color(p, desvio, dist, h, tanb);
	// Se acaba poco a poco antes de los 25 m: con el agua más clara, cortar ahí dejaba una línea.
	vec3 pasa = agua_pasa(2.0 * h) * (1.0 - smoothstep(16.0, 25.0, h));
	return fondo * pasa + agua_velo(hondo, h) * (1.0 - pasa);
}


// --- Espuma de las crestas -----------------------------------------------------------------
//
// Sale donde la ola se PICA (`oleaje_pico`, el término que estrecha la cresta en Gerstner), no
// donde está alta, y cubre la fracción del mar que dicen Monahan y O'Muircheartaigh (1980) para
// este viento: `3,84·10⁻⁶ · U^3,41`. El umbral lo calcula `Oleaje`, que sabe cuánto se pica
// esta mar; aquí solo se compara.
//
// Antes el umbral era fijo, 0,45-0,95, y medido cubría el 0 % del mar con viento 1 Y con 1,8:
// esta mar no se pica tanto nunca.
//
// El ruido rompe la espuma en manchas y jirones en vez de pintar la cresta entera de una pieza,
// que es lo que hace que una línea de espuma se lea como dibujada.
//
// **Dos espumas, como en el mar** (13-11-2026). La cobertura de Monahan es la suma de dos fases
// que se ven distintas: la ola que ROMPE (fase A: blanca y opaca, solo en la cresta) y la espuma
// que QUEDA (fase B: jirones finos y translúcidos que se deshacen en unos segundos). La fase A es
// del orden de una décima parte del total (Monahan y Woolf, 1989). Pintarlo todo de blanco opaco,
// como se hacía, daba un mar con demasiada espuma y de aspecto de pintura.
//
// - `espuma_umbral_viva`: lo que hay que picarse para romper en blanco. Cubre la fase A.
// - `espuma_umbral`: lo que hay que picarse para dejar espuma. La que queda se mira hacia atrás
//   en el tiempo (`oleaje_pico_antes`): sigue en la gota de agua donde la ola rompió y se apaga
//   en unos segundos. Así se queda DETRÁS de la cresta, que sigue su camino.
uniform float espuma_umbral = 10.0;
uniform float espuma_umbral_viva = 10.0;
uniform float espuma_ancho = 0.01;
uniform float espuma_ruido = 0.0;

// Cuándo se mira hacia atrás (s) y cuánto queda de la espuma a esa edad. La fase B dura unos
// segundos; a los cinco ya es un velo. Dos miradas y no tres: cada una es el oleaje entero otra vez,
// y con tres el mar costaba +0,9 a +1,5 ms de GPU más que antes (`tools/coste_espuma.tscn`).
const vec2 ESPUMA_EDAD = vec2(1.8, 4.0);
const vec2 ESPUMA_QUEDA = vec2(0.8, 0.45);
// Cuánto tapa la espuma vieja en lo más denso: es translúcida, se ve el agua a través.
const float ESPUMA_VELO = 0.5;
// Rebote de la orilla: metros entre líneas de una familia (`agua_espuma_c`).
const float REBOTE_PASO = 10.0;
// Lo más blanco que llega a ser el rebote: menos que la ola que rompe (14-11-2026, el usuario).
const float REBOTE_FUERZA = 0.42;
// Marcas de espuma en la cresta de la ola de orilla: empiezan con este fondo y están todas con este (m).
const float MARCA_INICIO = 3.5;
const float MARCA_FIN = 0.5;

// El ASPECTO de la espuma: burbujas apiñadas en hebras y manchas, de 0 (agua) a 1 (espuma que tapa).
// La fabrica `blender_src/espuma_textura.py` (no hay foto de espuma CC0 que valga, y Meshy daba terrazo
// o una lámina negra con destellos). Su eje X va a favor del viento: las hebras están estiradas en X.
// La pone `Oleaje.aplicar()`. Sin textura, negro: no hay espuma, que se nota antes que un error.
uniform sampler2D espuma_tex : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
// Metros de mar que cubre una vuelta de la textura, y la segunda lectura, más fina, que rompe la
// repetición de la primera. No son múltiplos: no vuelven a casar en cientos de metros.
const float ESPUMA_TESELA = 7.0;
const float ESPUMA_TESELA_FINA = 2.9;

// En el juego se lee con mipmaps; en el espejo de las pruebas (`tools/espejo_oleaje.gdshader`) cada
// píxel es un punto suelto del mar, las derivadas entre vecinos no significan nada y el mipmap caería
// en el nivel más borroso. Allí se define `ESPUMA_SIN_MIP` y se lee el nivel 0.
#ifdef ESPUMA_SIN_MIP
#define ESPUMA_LEE(uv) textureLod(espuma_tex, uv, 0.0).r
#else
#define ESPUMA_LEE(uv) texture(espuma_tex, uv).r
#endif


// La espuma de la ORILLA, en tres partes (x = el frente, y = el manto, z = el rebote), de lo que dice la ola
// de orilla en este punto (`orilla`, de `oleaje_pico_edades_c`: cuánto le sobra para romper `w`, su fase
// respecto a la cresta `s`). Lo que pidió el usuario (14-11-2026), y por qué así:
//
// - FRENTE: de la cresta hacia delante (la cara que mira a tierra) y nada detrás. La franja tiene un ANCHO
//   y la espuma baja a CERO justo al final de él: un degradado exponencial no llegaba nunca a cero y se
//   cortaba al dar la vuelta, y se veía la línea delantera. Ese ancho NACE en cero y crece hasta su tamaño
//   según baja el fondo, en vez de encenderse en una línea fija; y el punto donde nace varía a lo largo de
//   la costa con un ruido lento, para que no sea una curva de nivel. Llega HASTA LA ORILLA.
// - MANTO: detrás de la rompiente, tenue y quieto; y el lavado junto a la arena.
// - REBOTE: al romper contra la orilla, la ola devuelve espuma mar adentro (solo espuma: la ola reflejada
//   no se dibuja). Por las mismas líneas de tiempo de viaje que la que llega pero al revés, en dos familias
//   inclinadas ±45° que se cruzan. Más SUAVE que la ola que rompe (`REBOTE_FUERZA`), nunca encima del frente,
//   roto a trozos que cambian, y se DISIPA poco a poco al alejarse de la orilla (en `w`, al cuadrado): la
//   versión anterior era un enrejado fijo y fuerte que se acababa de golpe en una línea.
vec3 _espuma_orilla(vec2 mv, OlaCosta c, vec4 orilla, float t1, float t2) {
	if (orilla.z <= 0.0) {
		return vec3(0.0);
	}
	float w = orilla.x;
	float s = orilla.y;
	// Frente: MARCAS sobre la cresta, más y más juntas cuanto menos fondo (14-11-2026, el usuario: "que la
	// espuma se viera como pequeñas marcas según la profundidad encima de la ola, no como una línea blanco
	// intenso y muy marcada"). Hasta entonces era una franja continua que se encendía al romper, en una
	// sola raya estrecha (el fondo caía 25 m a 50 m de la orilla), y un ruido por cresta decidía si esa
	// cresta llevaba espuma o no: se veía "una línea que pasa de vez en cuando".
	//
	// - CUÁNTAS: por la profundidad, de `MARCA_INICIO` a `MARCA_FIN` (con la playa de Dean, 3 m quedan a
	//   unos 160 m de la orilla), y solo si hay ola de orilla que valga (`w`).
	// - DÓNDE: un campo de manchas que VIAJA CON LA CRESTA (a lo largo de ella, `mv.y`; por la cara, `s`;
	//   distinto en cada cresta, `id`, y cambiando despacio): cada ola lleva su dibujo de marcas, que crecen
	//   y se juntan según baja el fondo en vez de encenderse de golpe.
	// - CUÁNTO TAPAN: translúcidas (`tope`); en el último metro, junto a la arena, algo más (0,85 se veía
	//   como una raya blanca continua a lo largo de la orilla).
	float h = c.costa.y;
	// Lineal con el fondo (con `smoothstep` apenas había marcas hasta 2 m) y con poca ola ya cuenta: con 2-3 m
	// de fondo a la ola le falta la mitad para romper (`w` ≈ 0,5) y ya lleva alguna.
	float cuanto = clamp((MARCA_INICIO - h) / (MARCA_INICIO - MARCA_FIN), 0.0, 1.0) * smoothstep(0.15, 0.45, w);
	float id = floor(orilla.w);
	vec2 mc = vec2(mv.y * 0.55 + id * 7.31, s * 2.2 + id * 3.17 + ola_t * 0.15);
	float campo = 0.65 * ruido_d(mc + vec2(11.3, 4.1)).x + 0.35 * ruido_d(mc * 2.3 + vec2(2.7, 19.5)).x;
	float umbral = mix(0.5, -0.33, cuanto);
	float mancha = smoothstep(umbral, umbral + 0.22, campo) * smoothstep(0.0, 0.08, cuanto);
	float ancho = mix(0.35, 1.3, cuanto);
	float perfil = smoothstep(-0.15, 0.0, s) * pow(clamp(1.0 - s / ancho, 0.0, 1.0), 1.2);
	float tope = mix(mix(0.42, 0.6, cuanto), 0.7, 1.0 - smoothstep(0.35, 1.0, h));
	// La ola que SUBE por una playa empinada sin apenas romper (Iribarren alto, `oleaje_iribarren`): casi
	// sin espuma.
	float xi = oleaje_iribarren(c.tanb, h, w);
	float sube = smoothstep(2.8, 3.8, xi);
	float frente = perfil * mancha * mix(0.55, 1.0, max(t1, t2)) * tope * (1.0 - 0.85 * sube);
	// Manto y lavado.
	float tex_manto = mix(0.3, 1.0, max(t1, 0.7 * t2));
	// Tenue: con 0,25 + 0,2 y la playa de Dean (60 m de rompiente) era un velo gris que tapaba el fondo.
	float manto = (smoothstep(1.0, 3.0, w) * 0.08 + smoothstep(5.0, 10.0, w) * 0.2) * tex_manto;
	// Rebote. El doble de la fase de vuelta y 10 m de paso: así, en la dirección de la costa, siempre manda
	// el término que va mar adentro (2·ω/c ≥ 0,54 rad/m en la rompiente) sobre lo que le añade la
	// inclinación de las familias (como mucho 2π/10·0,71 = 0,44); con la fase sencilla las líneas se veían
	// correr hacia TIERRA. Apagarlo por el tiempo de viaje no vale (junto a la arena ya es de 8-20 s con
	// píxeles de 8 m); se apaga por `w`.
	float rebote = 0.0;
	float zona = smoothstep(1.5, 5.0, w);
	zona *= zona;
	if (zona > 0.0) {
		float vuelve = 3.0 * orilla_omega * (c.costa.z - ola_t);
		vec2 q = mv * (6.2831853 / REBOTE_PASO) * 0.7071068;
		float l1 = pow(max(cos(vuelve + q.x + q.y), 0.0), 4.0);
		float l2 = pow(max(cos(vuelve + q.x - q.y + 1.7), 0.0), 4.0);
		float trozos = smoothstep(-0.35, 0.3, ruido_d(mv * 0.11 + vec2(ola_t * 0.25, 3.7)).x);
		rebote = min(l1 + l2, 1.0) * zona * trozos * mix(0.6, 1.0, max(t1, t2)) * REBOTE_FUERZA;
		rebote *= 1.0 - frente;
	}
	return vec3(frente, manto, rebote);
}


// Lo que hace falta para dibujar la espuma en `p`: la de alta mar (x) y la de la orilla (yzw: frente, manto
// y rebote).
vec4 _espuma_partes(vec2 p, float dist, OlaCosta c) {
	vec2 viento = ola_dir[0];
	vec2 mv = _marco_viento(p, viento);
	float a = espuma_ancho;
	// El ruido que deforma DÓNDE rompe viaja con la cresta. Se calcula una vez y vale también para
	// las miradas atrás: recalcularlo en cada una costaba seis ruidos más por píxel y no se veía.
	vec2 q = vec2(mv.x - 4.0 * ola_t, mv.y);
	float n = 0.6 * ruido_d(q * vec2(0.18, 0.32) + vec2(31.7, 7.3)).x
		+ ruido_d(q * vec2(0.55, 0.9) + vec2(3.1, 57.9)).x
		+ 0.6 * ruido_d(q * vec2(1.6, 2.4) + vec2(13.3, 91.1)).x;
	float ruido = n * espuma_ruido;
	vec4 orilla;
	vec3 picos = oleaje_pico_edades_c(p, dist, ESPUMA_EDAD, c, orilla) + ruido;
	float jj = picos.x;
	// Fase A: la ola que rompe ahora mismo.
	float viva = smoothstep(espuma_umbral_viva - a, espuma_umbral_viva + a, jj);
	// Fase B: lo que rompió aquí hace un rato, cada vez menos. La de ahora también cuenta: la
	// orla de la rotura, que todavía no llega a blanca. El borde es ANCHO (cuatro anchos): la
	// espuma que queda se aclara hacia fuera, no acaba en un corte.
	float b = 4.0 * a;
	float resto = smoothstep(espuma_umbral - b, espuma_umbral + b, jj);
	vec2 edad = smoothstep(vec2(espuma_umbral - b), vec2(espuma_umbral + b), picos.yz) * ESPUMA_QUEDA;
	resto = max(resto, max(edad.x, edad.y));
	if (max(viva, resto) <= 0.0 && orilla.z <= 0.0) {
		return vec4(0.0);
	}
	// El DIBUJO va pegado al agua (`p` es el punto de reposo, que ya viaja con la órbita) y solo
	// deriva despacio a favor del viento. Corriendo con la cresta, como iba antes, el encaje
	// resbalaba sobre el mar como una pegatina.
	vec2 r = vec2(mv.x - 0.3 * ola_t, mv.y);
	// De lejos no hace falta nada: el mipmap ya promedia las burbujas.
	float t1 = ESPUMA_LEE(r / ESPUMA_TESELA);
	float t2 = ESPUMA_LEE(r / ESPUMA_TESELA_FINA + vec2(0.37, 0.61));
	// La vieja son las hebras de la textura, y no enteras: se deshacen a trozos, más densas aquí que
	// allí. Eso además rompe la repetición, que en una textura que se ve de cerca es lo que delata.
	float trozos = ruido_d(r * vec2(0.35, 0.7) + vec2(57.1, 13.9)).x
		+ 0.5 * ruido_d(r * vec2(1.1, 2.0) + vec2(23.3, 71.7)).x;
	float hebra = max(t1, 0.6 * t2) * smoothstep(-0.25, 0.35, trozos);
	// La viva es casi toda blanca, con las burbujas de la textura asomando; se cierra según lo fuerte
	// que rompa, pero nunca del todo.
	float fuerza = smoothstep(espuma_umbral_viva, espuma_umbral_viva + 6.0 * a, jj);
	float densa = mix(mix(0.55, 1.0, max(t1, t2)), 1.0, 0.5 * fuerza);
	float alta_mar = max(viva * densa, resto * hebra * ESPUMA_VELO);
	return vec4(alta_mar, _espuma_orilla(mv, c, orilla, t1, t2));
}


float agua_espuma_c(vec2 p, float dist, OlaCosta c) {
	vec4 e = _espuma_partes(p, dist, c);
	return max(max(e.x, e.y), max(e.z, e.w));
}


// Lo mismo, leyendo el mapa de la costa aquí (para el espejo de las pruebas).
float agua_espuma(vec2 p, float dist) {
	return agua_espuma_c(p, dist, oleaje_costa_en(p));
}


// Las partes de la espuma por separado (para el espejo de las pruebas): x = alta mar, y = el frente de la
// orilla, z = su manto, w = el rebote.
vec4 agua_espuma_partes(vec2 p, float dist) {
	return _espuma_partes(p, dist, oleaje_costa_en(p));
}
