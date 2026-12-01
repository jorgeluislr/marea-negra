// El FONDO MARINO: arena o coral y roca, repartidos igual en la tierra (`tierra.gdshader`, lo que se pisa
// y lo que se ve al bucear) y en el agua (`agua_detalle.gdshaderinc`, lo que se ve a través de ella). Por
// eso vive aquí y lo incluyen los dos: si cada uno tuviera su reparto, el fondo que se ve desde la barca y
// el que se ve al sumergirse no casarían.
//
// Hasta el 14-11-2026 era una sola textura de coral en baldosas de 2 m, y el usuario: "solo de piedras o
// coral y se ve muy repetitiva". Ahora:
// - dos fondos, en MANCHAS grandes de ruido (decenas de metros), como un fondo caribeño de arena con
//   parches de arrecife; más coral y roca en las cuestas y en lo hondo, y arena junto a la playa;
// - cada textura en mosaico ESTOCÁSTICO: la rejilla de celdas lee la baldosa con un giro y un desplazamiento
//   propios por celda y las mezcla, así que no hay periodo que se repita.

// Ruido de valor, suave, con su propio hash (no depende de los de la tierra ni del agua).
float fm_hash(ivec2 c) {
	uint h = uint(c.x) * 374761393u + uint(c.y) * 668265263u;
	h = (h ^ (h >> 13u)) * 1274126177u;
	h = h ^ (h >> 16u);
	return float(h & 65535u) / 65535.0;
}


float fm_ruido(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	ivec2 c = ivec2(i);
	float a = mix(fm_hash(c), fm_hash(c + ivec2(1, 0)), f.x);
	float b = mix(fm_hash(c + ivec2(0, 1)), fm_hash(c + ivec2(1, 1)), f.x);
	return mix(a, b, f.y);
}


// Cuánto coral o roca hay (0 = arena, 1 = coral) en el punto ABSOLUTO `pa`, a `alto` metros (negativo bajo
// el agua) y con `pendiente` = 1 − n.y. Manchas de unos 25-60 m; las cuestas, de roca; y con menos de un
// metro de fondo, arena: la playa sigue bajo el agua.
float fondo_coral(vec2 pa, float alto, float pendiente) {
	float n = 0.55 * fm_ruido(pa / 60.0) + 0.3 * fm_ruido(pa / 23.0 + vec2(17.3, 5.1))
		+ 0.15 * fm_ruido(pa / 9.0 + vec2(41.7, 63.9));
	float manchas = smoothstep(0.5, 0.6, n);
	float cuesta = smoothstep(0.12, 0.3, pendiente);
	float hondo = smoothstep(0.8, 2.5, -alto);
	return clamp(max(manchas, cuesta) * hondo, 0.0, 1.0);
}


vec2 fm_gira90(vec2 v, int k) {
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


// Mosaico estocástico (Heitz y Neyret 2018, la versión de triángulos): la textura `t` en el punto `pm`
// (metros, con el periodo de la rejilla absorbido por el llamador) a `rep` vueltas por metro, en celdas de
// `celda` m. Cada vértice de la rejilla triangular lee con su giro y desplazamiento; se mezclan con pesos
// afilados y se les devuelve el contraste que la mezcla quita. `lod` < 0 deja que el mipmap lo elija.
// La rejilla se repite cada 100 m (como la textura, si `rep`·100 es entero): el que llama pasa `pm` con el
// origen reducido a `mod(origen, 100)`, y así nada salta al recentrar el origen flotante.
vec3 fondo_estocastico(sampler2D t, vec2 pm, float rep, float celda, float lod) {
	vec2 q = pm / celda;
	vec2 i = floor(q);
	vec2 f = q - i;
	vec2 v1 = f.x > f.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
	vec3 b = f.x > f.y ? vec3(1.0 - f.x, f.x - f.y, f.y) : vec3(1.0 - f.y, f.y - f.x, f.x);
	vec2 vs[3] = { vec2(0.0), v1, vec2(1.0) };
	int n = int(round(100.0 / celda));
	vec3 media = textureLod(t, vec2(0.5), 12.0).rgb;
	vec3 suma = vec3(0.0);
	float w2 = 0.0;
	float wt = 0.0;
	vec3 cs[3];
	vec3 ws;
	for (int k = 0; k < 3; k++) {
		ivec2 id = ivec2(i + vs[k]);
		id = ((id % n) + n) % n;
		float h1 = fm_hash(id);
		float h2 = fm_hash(id + ivec2(977, 331));
		int giro = int(h1 * 4.0) % 4;
		vec2 uv = fm_gira90(pm * rep, giro) + vec2(h1 * 7.31, h2 * 3.77);
		cs[k] = lod < 0.0 ? texture(t, uv).rgb : textureLod(t, uv, lod).rgb;
		ws[k] = pow(b[k], 5.0) * (0.5 + length(cs[k] - media));
		wt += ws[k];
	}
	ws /= max(wt, 1e-5);
	for (int k = 0; k < 3; k++) {
		suma += ws[k] * (cs[k] - media);
		w2 += ws[k] * ws[k];
	}
	return media + suma / sqrt(max(w2, 1e-5));
}
