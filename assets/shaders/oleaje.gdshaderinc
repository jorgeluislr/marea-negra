// Olas de Gerstner (trocoidales): LA definición del oleaje del juego.
//
// La misma fórmula vive dos veces —aquí y en `scripts/mundo/oleaje.gd`— porque el shader
// deforma la malla y el barco necesita preguntar la altura desde GDScript, y no hay forma de
// compartir código entre los dos. Por eso los coeficientes se calculan UNA vez en GDScript y
// se envían ya masticados (k, amplitud, Q, omega): lo único que se duplica es la suma, y
// `tools/espejo_oleaje.tscn` la compara punto a punto contra el espejo de GDScript.
//
// Gerstner y no suma de senos: un seno da un rizo simétrico y las olas de verdad tienen la
// cresta afilada y el valle ancho, porque las partículas describen círculos. Cuesta lo mismo:
// además de subir y bajar, el punto se corre en horizontal hacia la cresta.

const int OLEAJE_N = 8;

uniform vec2 ola_dir[OLEAJE_N];    // hacia dónde viaja cada tren, unitaria
// GRUPOS: cada tren no sopla igual en todas partes, va y viene en trenes de olas. xy = vector
// de onda del grupo (rad/m), z = su velocidad angular, w = cuánto se hunde la amplitud (0 = el
// tren es uniforme, 1 = llega a callarse del todo).
//
// Es lo que quita el patrón. Sumar ondas planas —por muchas que sean y por muy dispares que
// tengan las longitudes— siempre deja un desplazamiento en el que todas vuelven a encajar a la
// vez: con ocho trenes el mar seguía siendo idéntico a sí mismo corrido 132 m (autocorrelación
// 0,963). Modulando cada tren con una envolvente lenta y propia, el encaje ya no puede darse
// porque la envolvente también tendría que encajar, y además es como se comporta el mar de
// verdad, donde las olas llegan en grupos.
uniform vec4 ola_grupo[OLEAJE_N];
uniform vec4 ola_coef[OLEAJE_N];   // x = k (rad/m), y = amplitud (m), z = Q, w = omega (rad/s)
// Fase añadida de cada tren: x = la de la ola, y = la de su grupo, en radianes y reducida a una
// vuelta. La lleva `Oleaje` en doble precisión, y es lo que hace que la ola siga en su sitio
// ABSOLUTO cuando el origen flotante recentra el mundo, y que el mar role alrededor del barco y no
// del cero (ver `Oleaje._girar_en_el_pivote()`). Sumar el origen aquí, en precisión simple, daría
// fases de decenas de miles de radianes con pasos de milésimas. Sin poner valen cero.
uniform vec2 ola_fase[OLEAJE_N];
// El ruido del relieve fino y de la espuma, con la misma idea: se dibuja relativo a `ruido_ref`
// (el barco, en coordenadas locales) más `ruido_acum`, el camino que ha hecho el barco en absoluto
// proyectado sobre el viento (x) y su perpendicular (y). Así no salta al recentrar ni barre al rolar
// el viento, por lejos del cero que se navegue.
uniform vec2 ruido_ref = vec2(0.0);
uniform vec2 ruido_acum = vec2(0.0);
uniform float ola_t = 0.0;         // reloj del oleaje: lo empuja `Oleaje`, no es TIME
// Entre qué distancias de la cámara se APAGA cada tren, en metros (x = empieza, y = acabada).
// Es el LOD del oleaje: una ola de 7 m sobre celdas de 3 no se dibuja, se convierte en un
// encaje de escamas que hierve (aliasing puro: el patrón que sale no tiene nada que ver con la
// ola). Apagarla donde la malla deja de resolverla es lo único que lo quita.
//
// Son DOS distancias y no una porque el apagado se nota: con un tramo corto el mar pasa de
// tener olas a estar liso de golpe y se ve la juntura. Cada tren empieza a perder amplitud
// donde la celda ya solo le da ocho puntos por ola y termina apagado donde le da tres, que es
// un degradado largo y atado a lo que la malla puede dibujar de verdad.
//
// **El LOD es solo para lo que se DIBUJA.** Lo que responde `Oleaje.altura_en()` —lo que usa
// el barco para flotar— nunca lo lleva, y a distancia cero la atenuación vale exactamente 1,
// así que junto a la cámara el mar que se ve y el que se calcula son el mismo.
// (Sin valor por defecto: GLSL no admite inicializar un array uniforme. Un alcance de cero se
// entiende como "sin LOD", así que un material al que nadie se lo fije enseña la ola entera en
// vez de quedarse en un mar plano.)
uniform vec2 ola_alcance[OLEAJE_N];

// ABRIGO de la tierra (`scripts/mundo/abrigo_costa.gd`): un mapa del FETCH —metros de mar libre hacia
// barlovento— alrededor del barco, en el marco del viento (x a favor, y de través). Cada tren está
// hecho cuando el fetch llega al que lo hace ola de pico (`abrigo_satura` para la de `abrigo_largo_ref`
// y las demás según su largo a la 1,5) y por debajo el espectro lo corta en exponencial, con
// `abrigo_minimo` de suelo (JONSWAP, ver `Oleaje.ABRIGO_SATURA`): junto a una costa a sotavento el agua
// está casi lisa, las olas cortas se rehacen en un centenar de metros y las largas en kilómetros. Lo lee
// igual `Oleaje` en GDScript, así que el barco flota en este mar.
// Fuera del mapa, o sin mapa (`abrigo_activo` = 0), mar abierta.
uniform sampler2D abrigo_tex : filter_linear, repeat_disable;
uniform float abrigo_activo = 0.0;
uniform vec2 abrigo_centro = vec2(0.0);   // en coordenadas LOCALES (lo corre `Oleaje` al recentrar)
uniform vec2 abrigo_eje = vec2(1.0, 0.0);
uniform float abrigo_paso = 8.0;
uniform float abrigo_lado = 512.0;
uniform float abrigo_max = 4000.0;
uniform float abrigo_satura = 2500.0;
uniform float abrigo_largo_ref = 53.0;
uniform float abrigo_minimo = 0.12;



// OLAS DE ORILLA. Al llegar al bajo, las olas se frenan, giran hasta llegar casi paralelas a la costa,
// crecen y rompen: junto a la playa siempre van HACIA ella, sople el viento como sople. Los trenes de
// mar abierta no saben nada de eso, así que en el bajo se apagan (`oleaje_hondo`) y su ENERGÍA pasa a
// un tren de orilla con el periodo de la mar, cuyas crestas son las líneas de igual tiempo de viaje
// hasta la orilla (`AbrigoCosta.viaje`): el tiempo de viaje ya lleva la velocidad que da el fondo, así
// que la refracción y el acortarse de la ola salen solas. Su altura sube en los últimos metros (ley de
// Green, `(h0/h)^0,25` por debajo de `h0` = 0,06 de su largo) y no pasa de lo que deja el fondo: rompe
// a `orilla_rompe` veces la profundidad.
//
// La energía que recibe es la que pierden los trenes al apagarse, `Σ a²·(1 − hondo²)`, contando como
// mínimo `orilla_rodeo` de cada uno aunque el fetch los deje más bajos: la mar de fondo RODEA una isla
// y también llega a la costa de sotavento. Una amplitud fija sumada a los trenes daba el 135 % de la
// mar a 12 m de fondo, donde la de verdad está al 92 %.
uniform sampler2D orilla_tex : filter_linear, repeat_disable;   // gradiente del tiempo de viaje
uniform float orilla_omega = 1.08;     // pulsación del tren de orilla: la de la ola más larga
uniform float orilla_rodeo = 0.5;      // lo que llega a una costa abrigada, por tren
uniform float orilla_rompe = 0.25;     // amplitud máxima / profundidad (H = 0,5·h): `Oleaje.ORILLA_ROMPE`
uniform float orilla_fondo_max = 40.0;
uniform float orilla_viaje_max = 200.0;


// Lo que dice el mapa en `p`: fetch (x), profundidad (y), tiempo de viaje a la orilla (z) y
// `F^(-4/3)` (w), que es lo que el crecimiento de cada tren necesita del fetch: un solo `pow` por punto.
vec4 oleaje_costa(vec2 p) {
	vec4 abierta = vec4(abrigo_max, orilla_fondo_max, orilla_viaje_max, 0.0);
	if (abrigo_activo < 0.5) {
		return abierta;
	}
	vec2 d = p - abrigo_centro;
	vec2 uv = vec2(dot(d, abrigo_eje), dot(d, vec2(-abrigo_eje.y, abrigo_eje.x))) / abrigo_paso
		/ abrigo_lado + 0.5;
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return abierta;
	}
	vec3 c = textureLod(abrigo_tex, uv, 0.0).rgb;
	return vec4(c, c.x < abrigo_satura ? pow(max(c.x, 1.0), -4.0 / 3.0) : 0.0);
}


// Fetch en el punto de reposo `p`, en metros.
float oleaje_fetch(vec2 p) {
	return oleaje_costa(p).x;
}


// Gradiente del tiempo de viaje en `p`, en el marco del MUNDO (s/m): apunta mar adentro.
// Pendiente del fondo (tan α) en `p`; cero fuera del mapa o sin él. Espejo de `Oleaje.pendiente_en()`.
float oleaje_pendiente(vec2 p) {
	vec2 d = p - abrigo_centro;
	vec2 uv = vec2(dot(d, abrigo_eje), dot(d, vec2(-abrigo_eje.y, abrigo_eje.x))) / abrigo_paso
		/ abrigo_lado + 0.5;
	if (abrigo_activo < 0.5 || uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return 0.0;
	}
	return textureLod(abrigo_tex, uv, 0.0).a;
}


// Número de Iribarren de la rompiente con la pendiente `tanb`, el fondo `h` y lo que le sobra a la ola
// para romper `w`: espejo de `Oleaje.iribarren()`, que explica qué decide.
float oleaje_iribarren(float tanb, float h, float w) {
	return tanb / sqrt(max(2.0 * w * orilla_rompe * h, 0.05) / abrigo_largo_ref);
}


vec2 oleaje_gradiente(vec2 p) {
	vec2 d = p - abrigo_centro;
	vec2 uv = vec2(dot(d, abrigo_eje), dot(d, vec2(-abrigo_eje.y, abrigo_eje.x))) / abrigo_paso
		/ abrigo_lado + 0.5;
	if (abrigo_activo < 0.5 || uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return vec2(0.0);
	}
	vec2 g = textureLod(orilla_tex, uv, 0.0).rg;
	return abrigo_eje * g.x + vec2(-abrigo_eje.y, abrigo_eje.x) * g.y;
}


// Lo que cada tren necesita de la costa, calculado UNA vez en `Oleaje.aplicar()` y no por píxel:
// x = `F_i^(4/3)`, y = el fondo en que se apaga del todo (0,1 de su largo), z = el fondo en que está
// entero (0,5), w = `F_i`, el fetch con el que es ola de pico. Con dos `pow` por tren y por suma, el mar
// pasó de 3 a 6-12 ms de GPU (13-11-2026).
uniform vec4 ola_costa[OLEAJE_N];


// Cuánto ha crecido el tren `i` con el fetch de `costa` (x), de `abrigo_minimo` a 1. Hecho a partir de
// `F_i`; por debajo, el corte exponencial del espectro. `costa.w` = `F^(-4/3)`.
float oleaje_crece(int i, vec4 costa) {
	if (costa.x >= ola_costa[i].w) {
		return 1.0;
	}
	return max(abrigo_minimo, exp(-0.625 * (ola_costa[i].x * costa.w - 1.0)));
}


// Cuánto queda del tren `i` con el fondo de `costa` (y): entero hasta media longitud de onda (donde
// empieza a sentir el fondo y a girar), nada a una décima.
float oleaje_hondo(int i, vec4 costa) {
	if (costa.y >= ola_costa[i].z) {
		return 1.0;
	}
	return smoothstep(ola_costa[i].y, ola_costa[i].z, costa.y);
}


// Todo lo que la costa dice de un punto, para que cada suma lo use sin volver a calcularlo. Se calcula
// UNA vez por vértice (`oleaje_costa_en`) y el fragmento lo recibe interpolado: el crecimiento por
// fetch lleva una `exp` por tren, y repetida en cada suma del fragmento (normal, detalle dos veces,
// espuma) costaba 0,6 ms de GPU (13-11-2026, medido quitándola).
struct OlaCosta {
	vec4 costa;   // fetch, fondo, tiempo de viaje, F^(-4/3): `oleaje_costa()`
	vec2 g;       // gradiente del tiempo de viaje, en el mundo (s/m); cero en mar honda
	vec4 fa;      // crece · hondo de los trenes 0-3 (lo que queda de cada uno)
	vec4 fb;      // ... y de los 4-7
	vec4 ra;      // max(crece, rodeo)² · (1 − hondo²) de los trenes 0-3: la parte de a² que cede
	vec4 rb;      // ... y de los 4-7
	float tanb;   // pendiente del fondo (tan α): el tipo de rompiente, `oleaje_iribarren`
};


// Dónde hay CAUCE para el tren de orilla (x, 0-1) y qué fondo SIENTEN las olas (y, m). Las crestas del tren
// de orilla valen solo donde el tiempo de viaje crece mar adentro al ritmo de la ola: en la cresta del mapa
// entre dos costas y en el tope de `orilla_viaje_max`, no, porque la ola nacería de esa raya; ahí los
// trenes no ceden su energía y la ola de orilla crece de a poco al alejarse de ella. Y los trenes se apagan
// con el fondo promediado en unos 100 m, no con el de bajo el punto: con este, en el cantil de un arrecife
// la ola de orilla nacía entera a lo largo del borde. Los dos los calcula el mapa (`AbrigoCosta._cauce()` y
// `fondo_ola`, canales b y a de `orilla_tex`). Espejo de `Oleaje.ola_en()`.
vec2 oleaje_cauce(vec2 p) {
	vec2 d = p - abrigo_centro;
	vec2 uv = vec2(dot(d, abrigo_eje), dot(d, vec2(-abrigo_eje.y, abrigo_eje.x))) / abrigo_paso
		/ abrigo_lado + 0.5;
	if (abrigo_activo < 0.5 || uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return vec2(0.0, orilla_fondo_max);
	}
	return textureLod(orilla_tex, uv, 0.0).ba;
}


OlaCosta oleaje_costa_en(vec2 p) {
	OlaCosta c;
	c.costa = oleaje_costa(p);
	vec2 ola = oleaje_cauce(p);
	bool somero = min(c.costa.y, ola.y) < ola_costa[0].z;
	c.g = somero ? oleaje_gradiente(p) : vec2(0.0);
	c.tanb = c.costa.y < ola_costa[0].z ? oleaje_pendiente(p) : 0.0;
	vec4 siente = vec4(c.costa.x, ola.y, c.costa.zw);
	for (int i = 0; i < OLEAJE_N; i++) {
		float crece = oleaje_crece(i, c.costa);
		float hondo = 1.0 - ola.x * (1.0 - oleaje_hondo(i, siente));
		float llega = max(crece, orilla_rodeo);
		float f = crece * hondo;
		float r = llega * llega * (1.0 - hondo * hondo);
		if (i < 4) {
			c.fa[i] = f;
			c.ra[i] = r;
		} else {
			c.fb[i - 4] = f;
			c.rb[i - 4] = r;
		}
	}
	return c;
}


// Amplitud del tren `i` en el punto `p` y a `dist` metros de la cámara: la suya, hundida por su
// grupo, apagada por el LOD y por lo que diga la costa (`c`). En `cede` suma la energía (a²) que el
// bajo le quita y pasa al tren de orilla.
float oleaje_amp(int i, vec2 p, float dist, OlaCosta c, inout float cede) {
	float a = ola_coef[i].y;
	vec4 g = ola_grupo[i];
	if (g.w > 0.0) {
		a *= 1.0 - g.w * (0.5 + 0.5 * sin(dot(g.xy, p) + ola_fase[i].y - g.z * ola_t));
	}
	vec2 alc = ola_alcance[i];
	if (alc.y > 0.0) {
		a *= 1.0 - smoothstep(alc.x, alc.y, dist);
	}
	float f = i < 4 ? c.fa[i] : c.fb[i - 4];
	float r = i < 4 ? c.ra[i] : c.rb[i - 4];
	cede += a * a * r;
	return a * f;
}


// El tren de orilla con lo que dice la costa (`c`) y la energía `cede` que le dan los trenes:
// x = amplitud, y = número de onda local, z = Q, w = cuánto le sobra para romper (amplitud que llevaría
// sin romper / la que deja el fondo; de 1 en adelante, rompe). `dir` es hacia dónde va (hacia tierra).
vec4 oleaje_orilla(OlaCosta c, float cede, out vec2 dir) {
	dir = vec2(0.0);
	float h = c.costa.y;
	float lento = length(c.g);
	if (cede <= 0.0 || h <= 0.0 || lento <= 1e-5) {
		return vec4(0.0);
	}
	dir = -c.g / lento;
	float k = orilla_omega * lento;
	float h0 = 0.06 * abrigo_largo_ref;
	float green = h < h0 ? min(pow(h0 / max(h, 0.05), 0.25), 2.5) : 1.0;
	float libre = sqrt(cede) * green;
	float tope = orilla_rompe * h;
	float a = min(libre, tope);
	float q = min(clamp(libre / max(tope, 1e-4), 0.35, 0.9), 0.95 / max(k * a, 1e-4));
	return vec4(a, k, q, libre / max(tope, 1e-4));
}


// Fase del tren de orilla hace `antes` segundos. Va hacia donde baja el tiempo de viaje.
float oleaje_orilla_fase(OlaCosta c, float antes) {
	return -orilla_omega * (c.costa.z + ola_t - antes);
}


// Todas las sumas vienen en dos formas: la que recibe la costa ya calculada (`_c`) —el fragmento la
// recibe del vértice, interpolada— y la que la calcula ella, para el vértice y el espejo.

// Dónde acaba el punto de superficie que en reposo estaba en `p` (horizontal, mundo).
// Devuelve el DESPLAZAMIENTO, no la posición: y = altura, xz = arrastre hacia la cresta.
vec3 oleaje_desplaz_c(vec2 p, float dist, OlaCosta c) {
	vec3 d = vec3(0.0);
	float cede = 0.0;
	for (int i = 0; i < OLEAJE_N; i++) {
		float k = ola_coef[i].x;
		float a = oleaje_amp(i, p, dist, c, cede);
		if (k <= 0.0 || a <= 0.0) {
			continue;
		}
		float f = k * dot(ola_dir[i], p) + ola_fase[i].x - ola_coef[i].w * ola_t;
		d.y += a * sin(f);
		d.xz += ola_dir[i] * (ola_coef[i].z * a * cos(f));
	}
	vec2 dir;
	vec4 o = oleaje_orilla(c, cede, dir);
	if (o.x > 0.0) {
		float f = oleaje_orilla_fase(c, 0.0);
		d.y += o.x * sin(f);
		d.xz += dir * (o.z * o.x * cos(f));
	}
	return d;
}


vec3 oleaje_desplaz_lod(vec2 p, float dist) {
	return oleaje_desplaz_c(p, dist, oleaje_costa_en(p));
}


// Sin LOD: la ola entera, que es la que hay que comparar contra el espejo de GDScript.
vec3 oleaje_desplaz(vec2 p) {
	return oleaje_desplaz_lod(p, 0.0);
}


// Normal analítica en el punto de reposo `p` (GPU Gems 1, cap. 1). Analítica y no por
// diferencias finitas porque el punto se desplaza también en horizontal: restar dos alturas
// medidas en x y en x+e no da la pendiente de la superficie, que es lo que se ve.
vec3 oleaje_normal_c(vec2 p, float dist, OlaCosta c) {
	vec3 n = vec3(0.0, 1.0, 0.0);
	float cede = 0.0;
	for (int i = 0; i < OLEAJE_N; i++) {
		float k = ola_coef[i].x;
		float a = oleaje_amp(i, p, dist, c, cede);
		if (k <= 0.0 || a <= 0.0) {
			continue;
		}
		float f = k * dot(ola_dir[i], p) + ola_fase[i].x - ola_coef[i].w * ola_t;
		n.xz -= ola_dir[i] * (k * a * cos(f));
		n.y -= ola_coef[i].z * k * a * sin(f);
	}
	vec2 dir;
	vec4 o = oleaje_orilla(c, cede, dir);
	if (o.x > 0.0) {
		float f = oleaje_orilla_fase(c, 0.0);
		n.xz -= dir * (o.y * o.x * cos(f));
		n.y -= o.z * o.y * o.x * sin(f);
	}
	return normalize(n);
}


vec3 oleaje_normal_lod(vec2 p, float dist) {
	return oleaje_normal_c(p, dist, oleaje_costa_en(p));
}


vec3 oleaje_normal(vec2 p) {
	return oleaje_normal_lod(p, 0.0);
}


// Cuánto se está PICANDO la cresta aquí: 0 en el valle, 1 donde la ola se afila hasta
// romper. Es el término que estrecha la cresta en Gerstner, y por eso vale de espuma sin
// inventarse nada — la espuma sale donde la ola rompe, no donde está alta. Solo los trenes de mar
// abierta: la rompiente de la orilla tiene su propia espuma (ver `oleaje_pico_edades_c`).
//
// `oleaje_pico_antes` es lo mismo, pero hace `antes` segundos y en el MISMO punto de reposo `p`, que es
// la misma gota de agua (en Gerstner el punto de reposo viaja con su órbita). Sirve a la espuma que
// queda: la espuma se queda en el agua donde la ola rompió, no viaja con la cresta, así que lo que hay
// aquí ahora es lo que rompió aquí hace un rato. Los grupos se toman en el instante actual: en cinco
// segundos la envolvente avanza unos 15 m de sus 145-310, y no se nota.
//
// Es solo para dibujar: no tiene espejo en GDScript porque la flotación no lee la espuma.
float oleaje_pico_antes(vec2 p, float dist, float antes) {
	float j = 0.0;
	float t = ola_t - antes;
	OlaCosta c = oleaje_costa_en(p);
	float cede = 0.0;
	for (int i = 0; i < OLEAJE_N; i++) {
		float k = ola_coef[i].x;
		float a = oleaje_amp(i, p, dist, c, cede);
		if (k <= 0.0 || a <= 0.0) {
			continue;
		}
		float f = k * dot(ola_dir[i], p) + ola_fase[i].x - ola_coef[i].w * t;
		j += ola_coef[i].z * k * a * sin(f);
	}
	return clamp(j, 0.0, 1.0);
}


float oleaje_pico(vec2 p, float dist) {
	return oleaje_pico_antes(p, dist, 0.0);
}


// El pico ahora (x) y hace `antes.x` (y) y `antes.y` (z) segundos, de una pasada: la amplitud de cada
// tren —con su grupo y su LOD— se calcula una vez y no tres. Es lo mismo que tres `oleaje_pico_antes`.
// Devuelve además, en `orilla`, lo que la espuma de la orilla necesita saber de la ola de orilla, que sale
// de la misma pasada: x = cuánto le sobra para romper, y = fase respecto a la cresta, z = 1 si la hay,
// w = el número de su cresta.
vec3 oleaje_pico_edades_c(vec2 p, float dist, vec2 antes, OlaCosta c, out vec4 orilla) {
	vec3 j = vec3(0.0);
	float cede = 0.0;
	for (int i = 0; i < OLEAJE_N; i++) {
		float k = ola_coef[i].x;
		float a = oleaje_amp(i, p, dist, c, cede);
		if (k <= 0.0 || a <= 0.0) {
			continue;
		}
		float w = ola_coef[i].w;
		float f = k * dot(ola_dir[i], p) + ola_fase[i].x - w * ola_t;
		j += ola_coef[i].z * k * a * sin(vec3(f, f + w * antes.x, f + w * antes.y));
	}
	orilla = vec4(0.0);
	vec2 dir;
	vec4 o = oleaje_orilla(c, cede, dir);
	if (o.x > 0.0) {
		// Lo que la espuma de la orilla necesita saber de la ola: cuánto le sobra para romper (`o.w`, sube
		// sin saltos hacia la orilla) y dónde está este punto respecto a la cresta (0 en la cresta,
		// positivo hacia delante, la cara que mira a tierra). La espuma la dibuja `_espuma_orilla`.
		float f = oleaje_orilla_fase(c, 0.0);
		float s = mod(f - 1.5707963, 6.2831853);
		s = s > 3.1415927 ? s - 6.2831853 : s;
		// w: el número de la cresta de la que es este punto. La fase en la cresta no cambia mientras avanza,
		// así que es el mismo durante todo su viaje: sirve para que unas crestas rompan y otras no.
		orilla = vec4(o.w, s, 1.0, floor((f - 1.5707963 - s) / 6.2831853 + 0.5));
	}
	return clamp(j, 0.0, 1.0);
}


vec3 oleaje_pico_edades(vec2 p, float dist, vec2 antes, out vec4 orilla) {
	return oleaje_pico_edades_c(p, dist, antes, oleaje_costa_en(p), orilla);
}
