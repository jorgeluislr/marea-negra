shader_type sky;

// El cielo del juego: atmósfera analítica, estrellas, luna con su fase, sol y nubes procedurales.
// Lo mueve todo `Cielo` (scripts/mundo/cielo.gd): aquí no hay reloj, y la misma entrada da el mismo
// cielo. El desfase de las nubes es un parámetro GLOBAL para animarlas sin rehacer el reflejo.

global uniform vec2 nubes_desfase;

uniform vec3 sol_dir = vec3(0.3, 0.8, 0.4);
uniform vec3 luna_dir = vec3(0.0, -1.0, 0.0);
uniform vec3 luz_luna = vec3(0.0);
uniform float disco_sol = 1.0;
uniform vec2 tam_sol = vec2(1.06);    // ancho y alto del disco, grados
uniform vec2 tam_luna = vec2(1.06);
uniform mat3 cielo_local = mat3(1.0); // del mundo a ecuatoriales
uniform float cobertura = 0.45;
uniform vec4 destello = vec4(0.0, 1.0, 0.0, 0.0); // dirección del rayo e intensidad
uniform vec3 color_mar : source_color = vec3(0.04, 0.16, 0.24);
uniform int octavas = 5;
uniform bool sombra_nubes = true;
uniform sampler2D ruido : filter_linear_mipmap, repeat_enable;
uniform sampler2D estrellas : source_color, filter_linear, repeat_enable, hint_default_black;

const vec3 BETA_R = vec3(0.0488, 0.1139, 0.278);
const vec3 BETA_M = vec3(0.0040, 0.0059, 0.0099);
const vec3 NOCHE = vec3(0.0030, 0.0052, 0.0125);

float masa_aire(float y) {
	float z = acos(clamp(y, 0.0, 1.0));
	return 1.0 / (cos(z) + 0.15 * pow(max(93.885 - degrees(z), 0.001), -1.253));
}

vec3 transmitancia(float y) {
	return exp(-(BETA_R + BETA_M) * masa_aire(y));
}

// Preetham retocado: el cielo sale de cuánto sol llega al aire y cómo lo dispersa.
vec3 atmosfera(vec3 d, vec3 s) {
	d.y = max(d.y, 0.0);
	vec3 f = transmitancia(d.y);
	float c = dot(d, s);
	float fr = 0.0596831 * (1.0 + c * c);
	float fm = 0.0596831 * 0.72 / pow(1.64 - 1.6 * c, 1.5);
	vec3 sc = (BETA_R * fr + BETA_M * fm) / (BETA_R + BETA_M);
	float e = 21.0 * max(0.0, 1.0 - exp(-(1.65107 - acos(clamp(s.y, -1.0, 1.0))) / 0.5));
	vec3 l = pow(e * sc * (1.0 - f), vec3(1.25));
	l *= mix(vec3(1.0), pow(e * sc * f, vec3(0.5)), clamp(pow(1.0 - s.y, 5.0), 0.0, 1.0));
	// Sol bajo: el aire de abajo se tiñe con la luz ya enrojecida que le llega.
	float bajo = 1.0 - smoothstep(0.0, 0.28, s.y);
	float cinta = exp(-d.y * 7.0) * (0.35 + 0.65 * pow(max(c, 0.0), 3.0));
	l = mix(l, l * vec3(0.8, 0.8, 1.0) + vec3(1.5, 0.5, 0.14) * cinta * smoothstep(-0.12, 0.02, s.y), bajo);
	return l * 0.85;
}

vec3 luz_sol(vec3 s) {
	return transmitancia(max(s.y, 0.0)) * smoothstep(-0.04, 0.03, s.y) * 3.2;
}

// Coordenadas de `d` en el plano del disco del astro `a`, con la vertical hacia el cenit:
// 1 es el borde del disco, ya con su tamaño aparente y su achatado.
vec2 en_disco(vec3 d, vec3 a, vec2 tam) {
	vec3 x = normalize(cross(vec3(0.0, 1.0, 0.0), a) + vec3(1e-5, 0.0, 0.0));
	vec3 y = cross(a, x);
	return vec2(dot(d, x), dot(d, y)) / radians(tam * 0.5);
}

vec3 sol_pintado(vec3 d, vec3 s) {
	vec3 l = luz_sol(s) * disco_sol;
	float r = length(en_disco(d, s, tam_sol));
	return l * (24.0 * smoothstep(1.03, 0.97, r) + 0.5 * pow(max(dot(d, s), 0.0), 900.0));
}

// La luna es una esfera alumbrada por el sol de verdad: la fase sale sola, y de la geometría.
vec3 luna_pintada(vec3 d, vec3 l, vec3 s) {
	if (dot(d, l) < 0.998) {
		return vec3(0.0);
	}
	vec2 p = en_disco(d, l, tam_luna);
	float r2 = dot(p, p);
	if (r2 > 1.0) {
		return vec3(0.0);
	}
	vec3 x = normalize(cross(vec3(0.0, 1.0, 0.0), l) + vec3(1e-5, 0.0, 0.0));
	vec3 y = cross(l, x);
	vec3 n = x * p.x + y * p.y + l * sqrt(1.0 - r2);
	float luz = max(dot(n, s), 0.0);
	float mares = 0.62 + 0.75 * texture(ruido, p * 0.11 + vec2(0.3, 0.7)).r * texture(ruido, p * 0.03).r * 2.0;
	float borde = smoothstep(1.0, 0.94, r2);
	return (vec3(0.018, 0.02, 0.026) + vec3(1.0, 0.98, 0.93) * 1.6 * luz * mares) * borde;
}

vec3 cielo_de_estrellas(vec3 d) {
	vec3 e = cielo_local * d;
	vec2 uv = vec2(fract(atan(e.y, e.x) / TAU), acos(clamp(e.z, -1.0, 1.0)) / PI);
	return textureLod(estrellas, uv, 0.0).rgb * 0.5 * smoothstep(0.0, 0.2, d.y);
}

float fbm(vec2 p, int n) {
	float a = 0.5, f = 0.0;
	for (int i = 0; i < n; i++) {
		f += a * texture(ruido, p).r;
		// Cada octava viaja algo distinto: la nube cambia de forma mientras se desplaza.
		p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p + vec2(0.13, 0.27) + nubes_desfase * 0.5;
		a *= 0.5;
	}
	return f / (1.0 - a);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 s = normalize(sol_dir);
	float oscuro = smoothstep(0.7, 1.0, cobertura);
	float noche = 1.0 - smoothstep(-0.2, 0.0, s.y);
	vec3 aire = (atmosfera(d, s) + NOCHE + luz_luna * 0.012) * mix(1.0, 0.3, oscuro);
	vec3 col = aire + sol_pintado(d, s);
	if (noche > 0.0 && !AT_CUBEMAP_PASS) {
		col += cielo_de_estrellas(d) * noche * (1.0 - cobertura * 0.6);
	}
	if (d.y > -0.02 && noche + smoothstep(-0.1, 0.1, -s.y + 0.1) > 0.0) {
		col += luna_pintada(d, normalize(luna_dir), s);
	}
	if (d.y > 0.005) {
		int n = AT_CUBEMAP_PASS ? min(octavas, 3) : octavas;
		vec2 p = d.xz / (d.y + 0.12) * 0.16 + nubes_desfase * 1.3;
		float dens = fbm(p, n);
		float u = (1.0 - cobertura * 0.72) * 0.86;
		float a = smoothstep(u - 0.05, u + 0.09, dens);
		// La tormenta cierra los huecos: no queda azul ni se adivina el sol.
		a = max(a, smoothstep(0.75, 0.95, cobertura));
		a *= smoothstep(0.005, 0.07, d.y);
		float luz = 0.6;
		if (sombra_nubes && !AT_CUBEMAP_PASS) {
			vec2 h = normalize(s.xz + vec2(1e-4)) * 0.012;
			float sombra = clamp((fbm(p + h, n) + fbm(p + h * 2.2, n)) * 0.5 - dens + 0.5, 0.0, 1.0);
			luz = clamp((1.0 - sombra) * 1.6 - 0.1, 0.0, 1.0);
		}
		vec3 luz_s = (luz_sol(s) + luz_luna * 0.1) * mix(1.0, 0.05, oscuro);
		vec3 amb = (atmosfera(vec3(0.0, 1.0, 0.0), s) * 1.2 + atmosfera(normalize(vec3(s.x, 0.15, s.z)), s) * 0.35
			+ NOCHE * 2.0 + luz_luna * 0.02) * mix(1.0, 0.1, oscuro);
		vec3 c = amb * mix(1.0, 0.6, cobertura) + luz_s * (0.05 + 0.5 * luz * luz);
		// La panza gruesa de la nube de tormenta casi no deja pasar nada.
		c *= mix(1.0, 0.4, oscuro * smoothstep(0.4, 0.8, dens));
		// Al sol bajo la sombra toma el malva del cielo opuesto y lo iluminado se enrojece.
		float bajo = (1.0 - smoothstep(0.0, 0.3, s.y)) * smoothstep(-0.12, 0.0, s.y);
		c = mix(c, c * vec3(1.25, 0.72, 0.62) + vec3(0.03, 0.012, 0.03) * luz_s.r, bajo * 0.8);
		// El rayo enciende la nube por dentro.
		c += vec3(0.75, 0.8, 1.0) * destello.w * (0.6 + 4.0 * pow(max(dot(d, destello.xyz), 0.0), 6.0)) * (0.4 + dens);
		col = mix(col, c, a);
		col = mix(col, aire, exp(-d.y * 14.0) * 0.8);
	}
	// El reflejo del agua y la luz ambiente salen de la pasada al cubemap: de noche se les da algo más
	// de cielo que el que se ve, o el mar y el barco se quedarían en negro plano.
	if (AT_CUBEMAP_PASS) {
		col += NOCHE * 5.0 * noche * mix(1.0, 0.5, oscuro);
	}
	vec3 mar = color_mar * (0.25 + atmosfera(vec3(0.0, 1.0, 0.0), s) + NOCHE * 4.0) * mix(1.0, 0.4, oscuro);
	COLOR = mix(mar, col, smoothstep(-0.03, 0.01, d.y));
}
