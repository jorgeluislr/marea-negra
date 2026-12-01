shader_type spatial;
render_mode cull_disabled, depth_draw_always, world_vertex_coords;

// Agua del juego. La FORMA de la ola no está aquí: está en `oleaje.gdshaderinc`, que es la
// misma definición que responde el autoload `Oleaje` a quien pregunte desde GDScript. Aquí
// solo se deforma la malla con ella y se pinta.
//
// `world_vertex_coords` porque el oleaje se evalúa en coordenadas de MUNDO: la malla del agua
// persigue a la cámara, y si la ola dependiera de la posición local viajaría con ella — el mar
// se quedaría quieto respecto al barco por mucho que el barco navegue.
//
// Desde el 29-11-2026 el agua se ve POR DENTRO y por debajo: ver `agua_optica.gdshaderinc` (refracción,
// reflejo propio y destellos) y `bajo_agua.gdshader` (la niebla submarina). La estela la dibuja `agua_estela.gdshaderinc`
// con el rastro que lleva `mar.gd` (ver `Estela`).
#include "res://assets/shaders/oleaje.gdshaderinc"
#include "res://assets/shaders/agua_detalle.gdshaderinc"
#include "res://assets/shaders/agua_estela.gdshaderinc"
#include "res://assets/shaders/agua_optica.gdshaderinc"

uniform vec4 color_agua : source_color = vec4(0.04, 0.16, 0.24, 1.0);
uniform vec4 color_cresta : source_color = vec4(0.07, 0.30, 0.32, 1.0);
uniform float rugosidad : hint_range(0.0, 0.4) = 0.05;
// El color de la niebla submarina y la luz que le llega a la hondura de la cámara; los pone `BajoAgua`.
uniform vec3 color_niebla : source_color = vec3(0.13, 0.36, 0.42);
uniform vec3 luz_dentro = vec3(1.0);
uniform float especular : hint_range(0.0, 1.0) = 0.5;
uniform float metalico : hint_range(0.0, 1.0) = 0.0;

// Cuánto tapa la espuma de la estela el agua donde la hay. DÓNDE la hay lo decide
// `agua_estela()`.
uniform float espuma_intensidad : hint_range(0.0, 1.0) = 0.75;
// Cuánto tapa la espuma de las crestas el agua donde la hay. DÓNDE la hay lo decide
// `agua_espuma()`: cuando la ola se afila hasta romper, no cuando está alta.
uniform float espuma_cresta : hint_range(0.0, 1.0) = 0.9;
// A partir de dónde se apaga el relieve de la estela en la normal, en metros. Mismo motivo que
// `ola_alcance`: lejos, una ola corta dibujada solo en la normal no es relieve sino un encaje que
// hierve con la cámara.
uniform float alcance_fino = 150.0;
// El relieve por debajo de la ola (`agua_detalle`). Lo apaga el nivel bajo del mar de `Ajustes`:
// a pie de playa ahorra ~0,6 ms de GPU.
uniform bool detalle_superficie = true;
// Curvatura de la Tierra: el agua lejana se hunde `d²/2R`. Es lo que hace que el disco de agua
// no se acabe en un canto visible —a 20 km cae 31 m, que desde la altura de un palo es
// exactamente donde está el horizonte— y lo que obliga a que todo lo que flote lejos se hunda
// igual, o flotaría por encima de su propia agua. Lo pone `mar.gd` desde el autoload
// `Horizonte`, que es quien lleva el número.
uniform float radio_tierra = 6371000.0;

// ── Recorte del casco ────────────────────────────────────────────────────────
// Quita (discard) el agua que cae dentro de la BODEGA del barco, que es el único sitio por donde
// se ve —sus escotillas—. Es una caja, en ejes del barco, medida de la propia malla de la bodega
// y enviada por mar.gd; el barco la gira consigo, así que aquí no hay pose que reconstruir.
//
// Que la caja sea la bodega y no el contorno del casco no es un detalle: la bodega deja medio
// metro de holgura hasta el forro por cada banda, y como caja y casco están los dos en ejes del
// barco no pueden desplazarse el uno respecto al otro, se incline como se incline. Y su techo y
// su suelo hacen de límite vertical, en lugar de los cinco metros que había: al levantarse el
// casco sobre una ola el agua queda por debajo de la caja y deja de recortarse, que es justo
// cuando el hueco se vería desde fuera porque ya no hay casco delante.
uniform bool recorte_activo = false;
uniform mat4 barco_inv = mat4(1.0);         // mundo -> ejes del barco
uniform vec3 recorte_min = vec3(0.0);
uniform vec3 recorte_max = vec3(0.0);

varying vec3 world_pos;
// Dónde estaba este punto ANTES de que la ola lo arrastrase. Hace falta guardarlo porque en
// Gerstner el punto se corre también en horizontal: la normal y la espuma se evalúan en el
// punto de reposo, no donde acabó.
varying vec2 reposo;
// Distancia horizontal a la cámara: es lo que decide cuánta ola se puede dibujar aquí.
varying float lejania;
// Lo que la ola ha subido este punto: decide el tono de la cresta.
varying float alto_ola;
// Lo que la costa dice de este punto (`OlaCosta`: el mapa, el gradiente del tiempo de viaje y lo que
// queda y lo que cede cada tren), calculado UNA vez por vértice. El fragmento lo usa interpolado: el
// mapa tiene píxeles de 8 m y la malla celdas de 0,6 a 13 m, así que no se pierde nada, y calcularlo
// en cada suma del fragmento (normal, detalle y espuma) costaba hasta +1 ms de GPU (13-11-2026).
varying vec4 costa_v;
varying vec2 grad_v;
varying vec4 fa_v;
varying vec4 fb_v;
varying vec4 ra_v;
varying vec4 rb_v;
varying float tanb_v;
// Para `light()`: lo que mide un píxel sobre el agua, y la normal de la lámina (vista).
varying float huella_v;
// 1 en la cara de arriba, 0 en la de debajo: vista desde abajo, la lámina no lleva el brillo del sol.
varying float cara;


void vertex() {
	reposo = VERTEX.xz;
	lejania = distance(reposo, CAMERA_POSITION_WORLD.xz);
	OlaCosta c = oleaje_costa_en(reposo);
	costa_v = c.costa;
	grad_v = c.g;
	fa_v = c.fa;
	fb_v = c.fb;
	ra_v = c.ra;
	rb_v = c.rb;
	tanb_v = c.tanb;
	vec3 d_ola = oleaje_desplaz_c(reposo, lejania, c);
	alto_ola = d_ola.y;
	VERTEX += d_ola;
	VERTEX.y -= lejania * lejania / (2.0 * radio_tierra);
	world_pos = VERTEX;
}


void fragment() {
	// Recorte del casco: si este punto del agua cae dentro de la silueta del barco,
	// no se dibuja → se ve el interior real de la lancha, nunca el mar dentro.
	if (recorte_activo) {
		vec3 en_barco = (barco_inv * vec4(world_pos, 1.0)).xyz;
		if (all(greaterThan(en_barco, recorte_min)) && all(lessThan(en_barco, recorte_max))) {
			discard;
		}
	}

	// Normal de la ola: analítica, no por diferencias finitas. El punto se desplaza también en
	// horizontal, así que restar dos alturas medidas en x y en x+e no da la pendiente que se ve.
	OlaCosta costa;
	costa.costa = costa_v;
	costa.g = grad_v;
	costa.fa = fa_v;
	costa.fb = fb_v;
	costa.ra = ra_v;
	costa.rb = rb_v;
	costa.tanb = tanb_v;
	vec3 n_ola = oleaje_normal_c(reposo, lejania, costa);
	vec2 pendiente = -n_ola.xz / n_ola.y;
	// El detalle por debajo de la ola, en el punto de REPOSO para que viaje con el agua. Lo que
	// mide un píxel sobre el agua decide qué se dibuja aquí y qué pasa a la rugosidad.
	float huella = max(length(dFdx(world_pos.xz)), length(dFdy(world_pos.xz)));
	vec4 detalle = detalle_superficie ? agua_detalle_c(reposo, lejania, huella, costa) : vec4(0.0);
	pendiente += detalle.xy;
	// Encima, la estela del barco: en el punto donde ESTÁ el agua, porque el rastro está en el
	// mundo, no en el agua que la ola ha corrido.
	vec4 estela = agua_estela(world_pos.xz);
	float fino = 1.0 - smoothstep(alcance_fino * 0.5, alcance_fino, lejania);
	pendiente += estela.xy * fino;
	vec3 n_mundo = normalize(vec3(-pendiente.x, 1.0, -pendiente.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_mundo, 0.0)).xyz);
	vec3 arriba = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	// Una cara de rizo vista de lado no puede reflejar hacia debajo del horizonte (ahí no hay cielo: salía
	// negra): se endereza lo justo para que su reflejo quede rasando el agua.
	if (FRONT_FACING) {
		vec3 va = reflect(-VIEW, NORMAL);
		float sube = dot(va, arriba);
		if (sube < 0.06) {
			NORMAL = normalize(normalize(va + arriba * (0.06 - sube + max(-sube, 0.0) * 0.5)) + VIEW);
		}
	}
	huella_v = sqrt(max(length(dFdx(world_pos.xz)) * length(dFdy(world_pos.xz)), 1e-6));

	cara = FRONT_FACING ? 1.0 : 0.0;
	if (!FRONT_FACING) {
		// Desde DEBAJO: por la ventana de Snell se ve lo de fuera; más de lado el agua refleja entera y lo que
		// se ve es el propio mar. La niebla la pone encima `bajo_agua.gdshader`.
		// Con la ola y solo parte de los rizos: con todos, lo de fuera se rompía en manchas.
		vec3 n = -normalize(mix(NORMAL, (VIEW_MATRIX * vec4(n_ola, 0.0)).xyz, 0.6));
		vec3 fuera = refract(-VIEW, n, IOR);
		// Lo que refleja el techo es la MISMA niebla, mirada hacia donde rebota: con un color propio más oscuro
		// había una raya en el horizonte (30-11-2026).
		vec3 rebota = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, n), 0.0)).xyz;
		vec3 propio = color_niebla * luz_dentro * agua_luz_dentro(min(rebota.y, 0.0));
		ALBEDO = vec3(0.0);
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
		vec3 ve = propio;
		if (dot(fuera, fuera) > 0.0 && transparente) {
			vec2 uv = _a_pantalla(VERTEX + fuera * 5.0, PROJECTION_MATRIX);
			float f = agua_fresnel(clamp(dot(fuera, -n), 0.0, 1.0));
			ve = mix(textureLod(pantalla, clamp(uv, vec2(0.002), vec2(0.998)), 0.0).rgb, propio, f);
		}
		EMISSION = ve;
	} else {

	// La cresta es agua fina y deja pasar la luz: se aclara hacia `color_cresta`.
	// Junto a la orilla el agua deja ver el fondo (`agua_somera`); la ola lo corre un poco, como la refracción.
	// Con la ALTURA de la ola: la cresta es más agua y deja ver menos fondo, el seno menos y deja ver más.
	// Es lo que hace que en lo somero se vea cada ola sin espuma (14-11-2026, el usuario: "no genera ninguna
	// sombra que nos diga que hay una ola").
	float h_fondo = max(costa.costa.y + alto_ola, 0.0);
	vec3 base = agua_somera(color_agua.rgb, reposo, h_fondo, -n_mundo.xz * min(h_fondo, 3.0) * 0.25, lejania,
		costa.tanb);
	vec3 col = mix(base, color_cresta.rgb, agua_tono_cresta(alto_ola));
	// Dos espumas: la de la cresta que rompe y la del rastro del barco.
	float espuma = agua_espuma_c(reposo, lejania, costa) * espuma_cresta;
	espuma = max(espuma, estela.z * espuma_intensidad);
	col = mix(col, vec3(0.85, 0.92, 1.0), espuma);

	// Lo que se ve A TRAVÉS del agua, de verdad: el fondo, el casco, quien nade. Donde lo hay, el agua solo
	// pone el color que le falta (`1 − pasa`) en vez del fondo pintado, que queda para donde no hay nada
	// dibujado debajo o la vista ya es tan rasante que da igual.
	vec3 emite = vec3(0.0);
	if (transparente && lejania < alcance_transparente) {
		vec3 pasa;
		// Agitan la ola y solo parte de los rizos: con todos, lo sumergido se veía roto por los bordes.
		vec3 n_refr = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(n_ola, 0.0)).xyz, 0.65));
		vec4 tras = agua_a_traves(SCREEN_UV, VERTEX, n_refr, VIEW, arriba, PROJECTION_MATRIX,
			INV_PROJECTION_MATRIX, pasa);
		float cuanto = tras.a * (1.0 - smoothstep(0.7, 1.0, lejania / alcance_transparente));
		vec3 cuerpo = mix(agua_velo(color_agua.rgb, fondo_activo < 0.5 ? 1e3 : h_fondo), color_cresta.rgb,
			agua_tono_cresta(alto_ola)) * (1.0 - pasa);
		col = mix(col, mix(cuerpo, vec3(0.85, 0.92, 1.0), espuma), cuanto);
		emite = tras.rgb * (1.0 - agua_fresnel(dot(NORMAL, VIEW))) * (1.0 - espuma) * cuanto;
	}
	EMISSION = emite;
	ALBEDO = col;
	// La pendiente que no se ha dibujado es rugosidad: en GGX α² hace de pendiente cuadrática
	// media, y Godot toma α = rugosidad².
	float alfa = sqrt(pow(rugosidad, 4.0) + detalle.w);
	// La espuma es aire y agua revueltos: mate, no refleja como la lámina.
	ROUGHNESS = mix(sqrt(alfa), 0.85, espuma);
	METALLIC = metalico;
	SPECULAR = especular;
	// El reflejo de lo que hay encima. El SSR del entorno no ve lo transparente, así que es propio; con la
	// normal algo aplanada, que con la entera salía deshecho.
	if (refleja && lejania < 600.0 && espuma < 0.6) {
		// Y más cuanto más mide un píxel: de lejos cada uno tiene un rizo distinto y el reflejo del casco o de la
		// orilla salía en motas negras (30-11-2026, en la captura del usuario).
		vec3 n_ref = normalize(mix(NORMAL, arriba, mix(0.35, 0.65, smoothstep(0.02, 0.15, huella))));
		vec4 ref = agua_reflejo(VERTEX, reflect(-VIEW, n_ref), arriba, PROJECTION_MATRIX, INV_PROJECTION_MATRIX);
		// Se va poco a poco en los dos límites: cortado, la mancha de espuma y los 600 m dibujaban un borde.
		RADIANCE = vec4(ref.rgb, ref.a * (1.0 - smoothstep(0.1, 0.6, espuma)) * (1.0 - smoothstep(400.0, 600.0, lejania)));
	}
	}
}


// Cuánto apaga una sombra la luz de DENTRO del agua. La luz que sale de ella ha entrado por todo el alrededor
// y no hay suelo que reciba la sombra: entera, el nadador llevaba una mancha negra a los pies (30-11-2026).
const float SOMBRA_AGUA = 0.45;


// La luz del sol: la de siempre (Lambert y GGX) salvo que el brillo va a DESTELLOS (`agua_destellos`).
void light() {
	float nl = dot(NORMAL, LIGHT) * cara;
	float dentro = LIGHT_IS_DIRECTIONAL ? mix(1.0, ATTENUATION, SOMBRA_AGUA) : ATTENUATION;
	if (nl > 0.0 && SPECULAR_AMOUNT > 0.0) {
		vec3 hv = normalize(VIEW + LIGHT);
		float nh = clamp(dot(NORMAL, hv), 0.0, 1.0);
		float nv = max(dot(NORMAL, VIEW), 1e-3);
		float a = max(ROUGHNESS * ROUGHNESS, 1e-3);
		float a2 = a * a;
		float den = nh * nh * (a2 - 1.0) + 1.0;
		float relativo = a2 * a2 / (den * den);   // D entre su máximo: 1 en el centro del lóbulo
		float d = relativo / (3.14159265 * a2);
		float v = 0.5 / mix(2.0 * nl * nv, nl + nv, a);
		float f = agua_fresnel(dot(VIEW, hv));
		float chispa = agua_destellos(reposo, huella_v, relativo);
		DIFFUSE_LIGHT += nl * dentro * LIGHT_COLOR / PI;
		SPECULAR_LIGHT += min(d * v * f * nl * chispa, 60.0) * ATTENUATION * LIGHT_COLOR * SPECULAR_AMOUNT / PI;
	} else if (nl > 0.0) {
		DIFFUSE_LIGHT += nl * dentro * LIGHT_COLOR / PI;
	}
}
