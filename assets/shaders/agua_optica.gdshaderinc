// La ÓPTICA del agua (29-11-2026, el usuario: que se vea "tanto el reflejo como lo que hay debajo", y que
// el brillo no sea mate ni parejo): lo que se ve a través de ella, lo que refleja y los destellos.
// Necesita `agua_detalle.gdshaderinc` antes (usa `agua_pasa`, `ola_t` y `_hash_u`).
//
// El mar dejó de ser OPACO: lee la pantalla (lo ya dibujado: fondo, casco, nadador) y eso lo lleva a la
// pasada de transparentes. Dos consecuencias que se pagan aquí:
// - el SSR del WorldEnvironment solo mira la pasada opaca, así que el mar hace su propio rayo
//   (`agua_reflejo`) y lo entrega por `RADIANCE`, que el motor pesa con su Fresnel como al cielo;
// - sin prepasada, la profundidad la escribe con `depth_draw_always` (lo transparente de detrás, como el
//   humo, se sigue tapando).
// Sigue escribiendo color con alfa 1: no es un cristal mezclado, es agua que PINTA lo que ve.

uniform sampler2D pantalla : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D hondura : hint_depth_texture, filter_nearest, repeat_disable;
// Los apaga el nivel bajo del mar de `Ajustes` y la opción «reflejos».
uniform bool transparente = true;
uniform bool refleja = true;
// Hasta dónde se mira a través del agua (m): más lejos la vista es tan rasante que solo hay reflejo.
uniform float alcance_transparente = 350.0;

const float IOR = 1.333;
const int REFLEJO_PASOS = 20;
const float REFLEJO_PRIMERO = 0.06;
const float REFLEJO_CRECE = 1.52;   // 20 pasos: de 6 cm a unos 170 m
// Parte del brillo del sol que va a destellos, de cerca y de lejos.
const vec2 CHISPA = vec2(0.65, 0.35);


// La luz de la niebla submarina según hacia dónde se mira (la altura del rayo): llega de arriba. Es la
// MISMA cuenta de `bajo_agua.gdshader`: si una cambia, vuelve la raya del horizonte.
float agua_luz_dentro(float ry) {
	return mix(0.25, 1.0, smoothstep(-0.7, 0.9, ry));
}


float agua_fresnel(float cos_v) {
	return 0.02 + 0.98 * pow(1.0 - clamp(cos_v, 0.0, 1.0), 5.0);
}


vec3 _de_pantalla(vec2 uv, mat4 inv_proy) {
	vec4 v = inv_proy * vec4(uv * 2.0 - 1.0, textureLod(hondura, uv, 0.0).r, 1.0);
	return v.xyz / v.w;
}


vec2 _a_pantalla(vec3 v, mat4 proy) {
	vec4 c = proy * vec4(v, 1.0);
	return c.xy / c.w * 0.5 + 0.5;
}


// Lo que se ve a través de la lámina en `v` (vista), con la normal `n` y el ojo en `ojo` (los dos en vista):
// rgb = el color ya apagado por el agua, a = cuánto vale (0: no hay nada o está muy hondo). `pasa` es lo que
// deja pasar el agua, por canal: lo que falta hasta 1 es agua.
//
// El fondo se ve DONDE ESTÁ, sin correrlo, y lo agitan solo los rizos. Refractarlo de verdad corre la imagen
// entera hacia sitios que la pantalla no tiene —debajo de su borde, detrás del muelle o del casco—, y no hay
// manera buena de taparlo (30-11-2026, tres intentos): cambiar de golpe a mirar recto son líneas, y encoger el
// desvío poco a poco deforma el fondo en una zona que se mueve con la vista (una marca quieta se corría 4,8°
// al girar la cámara). Lo que se pierde, que el fondo parezca algo más cerca, no lo echa de menos nadie.
// El camino de la luz sí es el refractado: bajar hasta el objeto y volver al ojo, `hv` metros en vertical y
// `hv / baja` por el rayo, que dentro del agua es más empinado que la vista.
const float TRAS_HONDO = 14.0;   // de aquí para abajo ya es agua honda (`agua_somera`)
const float TRAS_LEJOS = 40.0;   // metros de agua en línea recta a los que ya no se ve a través
const float RIZO_MAX = 0.018;    // lo más que un rizo corre la imagen, en pantallas


vec4 agua_a_traves(vec2 uv, vec3 v, vec3 n, vec3 ojo, vec3 arriba, mat4 proy, mat4 inv_proy, out vec3 pasa) {
	pasa = vec3(1.0);
	float d = textureLod(hondura, uv, 0.0).r;
	if (d <= 0.0) {
		return vec4(0.0);
	}
	vec3 tras = _de_pantalla(uv, inv_proy);
	float hv = dot(v - tras, arriba);
	// El rizo: cada cara tuerce el rayo un cuarto de su inclinación (1 − 1/1,333) por los metros que baja.
	vec3 tuerce = (n - arriba * dot(n, arriba)) * 0.25 * clamp(hv, 0.0, 3.0);
	vec2 va = _a_pantalla(tras - tuerce, proy) - uv;
	float largo = length(va);
	va *= RIZO_MAX / (RIZO_MAX + largo);
	// Que no se salga de la pantalla ni caiga en algo que asoma: ahí el rizo no se nota, y sin él no hay salto,
	// porque la imagen no está corrida.
	vec2 hasta = mix(uv, 1.0 - uv, step(0.0, va)) / max(abs(va), vec2(1e-6));
	va *= clamp(0.5 * min(hasta.x, hasta.y), 0.0, 1.0);
	for (int i = 0; i < 2; i++) {
		vec2 uv2 = uv + va;
		vec3 otro = _de_pantalla(uv2, inv_proy);
		float hv2 = dot(v - otro, arriba);
		if (textureLod(hondura, uv2, 0.0).r > 0.0 && hv2 > 0.0 && otro.z < v.z) {
			uv = uv2;
			hv = hv2;
			break;
		}
		va *= 0.4;
	}
	// A través de una cresta se ve lo que asoma detrás (el casco), y se pierde con la distancia.
	float a = mix(1.0, exp(-0.4 * length(tras - v)), smoothstep(0.0, 0.3, -hv));
	hv = max(hv, 0.0);
	float baja = max(-dot(refract(-ojo, n, 1.0 / IOR), arriba), 0.2);
	pasa = agua_pasa(hv + hv / baja);
	a *= 1.0 - smoothstep(0.55, 0.95, hv / TRAS_HONDO);
	// Y con los metros de agua que cruza la mirada: más allá manda el fondo pintado. Sin esto, la silueta de una
	// loma sumergida (delante fondo de verdad, detrás nada dibujado) era una curva que se movía con la vista.
	a *= 1.0 - smoothstep(TRAS_LEJOS * 0.3, TRAS_LEJOS, length(tras - v));
	return vec4(textureLod(pantalla, uv, 0.0).rgb * pasa, a);
}


// Cuánto se da por hecho que lo que hay en `hay` sigue más allá del borde de la pantalla: entero hasta 6 m.
float _cercano(vec3 v, vec3 hay) {
	return 1.0 - smoothstep(6.0, 18.0, length(hay - v));
}


// Lo que refleja la lámina en `v` mirando en la dirección reflejada `r` (en vista): rgb y cuánto vale.
// Paso que crece con la distancia y al tocar se afina. No vale lo que está bajo el agua: el agua no
// refleja lo sumergido.
vec4 agua_reflejo(vec3 v, vec3 r, vec3 arriba, mat4 proy, mat4 inv_proy) {
	float t = REFLEJO_PRIMERO;
	float antes = 0.0;
	for (int i = 0; i < REFLEJO_PASOS; i++) {
		vec3 q = v + r * t;
		if (q.z > -0.05) {
			break;
		}
		vec2 uv = _a_pantalla(q, proy);
		// Al salirse de la pantalla sigue PEGADO al borde, como si lo que hay ahí continuara: borrando el reflejo,
		// su límite se movía con la vista (30-11-2026). Solo para lo cercano (un costado, un muro).
		bool fuera = any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)));
		if (fuera && t > 20.0) {
			break;
		}
		uv = clamp(uv, vec2(0.003), vec2(0.997));
		vec3 hay = _de_pantalla(uv, inv_proy);
		if (q.z < hay.z && hay.z - q.z < (t - antes) * 1.5 + 0.5) {
			float a = antes;
			float b = t;
			for (int k = 0; k < 4; k++) {
				float m = 0.5 * (a + b);
				vec3 qm = v + r * m;
				if (qm.z < _de_pantalla(clamp(_a_pantalla(qm, proy), vec2(0.003), vec2(0.997)), inv_proy).z) {
					b = m;
				} else {
					a = m;
				}
			}
			uv = clamp(_a_pantalla(v + r * b, proy), vec2(0.003), vec2(0.997));
			hay = _de_pantalla(uv, inv_proy);
			// Lo sumergido no se refleja, pero cortando justo en la lámina quedaba un hilo claro en la flotación:
			// un poco por debajo del agua sigue valiendo, que es el mismo costado.
			float seco = smoothstep(-0.45, -0.15, dot(hay - v, arriba));
			vec2 borde = smoothstep(vec2(0.0), vec2(0.22), uv) * (1.0 - smoothstep(vec2(0.78), vec2(1.0), uv));
			float lejos = 1.0 - smoothstep(0.7, 1.0, float(i) / float(REFLEJO_PASOS));
			return vec4(textureLod(pantalla, uv, 0.0).rgb, max(borde.x * borde.y, _cercano(v, hay)) * lejos * seco);
		}
		antes = t;
		t *= REFLEJO_CRECE;
	}
	return vec4(0.0);
}


// --- Destellos ------------------------------------------------------------------------------------
//
// La pendiente fina que no se dibuja es rugosidad, y una rugosidad reparte el sol en una mancha plateada
// PAREJA: mate. En el mar de verdad esa mancha son facetas sueltas que se encienden cuando les toca la
// inclinación justa. Aquí son las crestas de un ruido que se cruza consigo mismo (dos capas que corren en
// sentidos contrarios), encendida la parte que dice el lóbulo en ese punto y más viva cuanto menos lo está:
// la MEDIA es la de antes, no se añade luz. Con celdas cuadradas, la primera versión, era confeti.
float _faceta(vec2 p, float celda, float x) {
	vec2 q = p / celda;
	float n = ruido_d(q + vec2(0.9, 0.4) * ola_t).x + ruido_d(q.yx * 1.37 + vec2(-0.7, 1.1) * ola_t + 31.7).x;
	// El ruido tiene una desviación de 0,35: este umbral deja encendida del 5 al 40 %.
	float umbral = mix(0.56, 0.10, x);
	float parte = mix(0.06, 0.40, x);
	return min(smoothstep(umbral - 0.06, umbral + 0.16, n) / parte, 9.0);
}


// `huella`: lo que mide un píxel sobre el agua. Las facetas no bajan de tres píxeles, que si no hierven.
float agua_destellos(vec2 p, float huella, float x) {
	float nivel = log2(max(huella * 3.0, 0.045) / 0.045);
	float l = floor(nivel);
	float celda = 0.045 * exp2(l);
	float f = mix(_faceta(p, celda, x), _faceta(p + 7.7, celda * 2.0, x), nivel - l);
	return mix(1.0, f, mix(CHISPA.x, CHISPA.y, smoothstep(0.05, 1.2, huella)));
}
