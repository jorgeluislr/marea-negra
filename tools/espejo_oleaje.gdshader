shader_type canvas_item;
render_mode unshaded;

// Saca por pantalla lo que dice el shader del oleaje, para poder compararlo con el espejo de
// GDScript. Es la única forma de leer una función de shader desde código: lo que el vertex
// shader hace con la malla del agua no se puede consultar.
//
// Un píxel por punto y UN valor por pasada, repartido entre el rojo y el verde para tener 16
// bits: con los 8 de un canal el paso sería de 6 cm y no se distinguiría un error de fórmula
// del redondeo. El azul y el alfa se dejan fijos —un alfa variable activaría la mezcla y lo
// que se leería ya no sería lo escrito.
//
// Va en 8 bits por canal y no en media precisión porque un `SubViewport` con `use_hdr_2d` no
// llega a pintarse (medido: devuelve basura), mientras que el de 8 bits no toca los colores
// (escrito 0,25 → leído 0,25098, que es exactamente su cuantización).
// Cada píxel es un punto suelto del mar: la espuma se lee sin mipmap (ver `agua_detalle`).
#define ESPUMA_SIN_MIP
#include "res://assets/shaders/oleaje.gdshaderinc"
#include "res://assets/shaders/agua_detalle.gdshaderinc"
#include "res://assets/shaders/agua_estela.gdshaderinc"

const int MUESTRAS = 64;
const float RANGO = 16.0;   // ±8 m: paso de 0,25 mm con los 16 bits

uniform vec2 puntos[MUESTRAS];
uniform int modo = 0;   // 0 = altura, 1 = arrastre en x, 2 = arrastre en z, 3 = normal.y
// 4 / 5 = pendiente total dibujada en x / z (ola con su LOD + relieve fino), 6 = varianza de
// pendiente que no cabe en el píxel, 7 = cuánto se aclara la cresta, 8 = espuma, 9 = espuma de la
// estela, 10 = altura de la estela, 11 = espuma del frente de la orilla, 12 = espuma del rebote, 13 = luminancia del agua somera (con el color hondo de `agua.gdshader`), 14 = luminancia del fondo marino bajo el agua y 15 = cuánto coral hay, los dos con `huella` metros de fondo. Las tres a `dist` metros de la cámara y con `huella`
// metros de píxel: es lo que decide qué se dibuja y qué pasa a la rugosidad.
uniform float dist = 0.0;
uniform float huella = 0.01;
// Rejilla: si `rejilla_paso` > 0, cada píxel es su propio punto, `rejilla_origen + píxel · paso`,
// en vez de los `puntos` de la lista. Para lo que cubre una fracción pequeña del mar (la espuma
// viva, un 0,1 %), donde 64 puntos por pasada no ven nada.
uniform vec2 rejilla_origen = vec2(0.0);
uniform float rejilla_paso = 0.0;

void fragment() {
	int i = int(floor(UV.x * float(MUESTRAS)));
	vec2 p = rejilla_paso > 0.0 ? rejilla_origen + floor(FRAGCOORD.xy) * rejilla_paso : puntos[i];
	float v = 0.0;
	if (modo == 0) {
		v = oleaje_desplaz(p).y;
	} else if (modo == 1) {
		v = oleaje_desplaz(p).x;
	} else if (modo == 2) {
		v = oleaje_desplaz(p).z;
	} else if (modo == 3) {
		v = oleaje_normal(p).y;
	} else {
		vec3 n = oleaje_normal_lod(p, dist);
		vec4 fino = agua_detalle(p, dist, huella);
		if (modo == 4) {
			v = -n.x / n.y + fino.x;
		} else if (modo == 5) {
			v = -n.z / n.y + fino.y;
		} else if (modo == 6) {
			v = fino.w;
		} else if (modo == 7) {
			v = agua_tono_cresta(oleaje_desplaz(p).y);
		} else if (modo == 8) {
			v = agua_espuma(p, dist);
		} else if (modo == 11) {
			v = agua_espuma_partes(p, dist).y;
		} else if (modo == 12) {
			v = agua_espuma_partes(p, dist).w;
		} else if (modo == 13) {
			v = dot(agua_somera(vec3(0.04, 0.16, 0.24), p, max(oleaje_costa(p).y + oleaje_desplaz(p).y, 0.0), vec2(0.0), dist,
				oleaje_pendiente(p)),
				vec3(0.2126, 0.7152, 0.0722));
		} else if (modo == 14) {
			v = dot(agua_fondo_color(p, vec2(0.0), dist, huella, 0.0), vec3(0.2126, 0.7152, 0.0722));
		} else if (modo == 15) {
			v = fondo_coral(p + origen_mundo, -huella, 0.0);
		} else if (modo == 16) {
			v = agua_racha(_marco_viento(p, ola_dir[0]));
		} else if (modo == 9) {
			v = agua_estela(p).z;
		} else {
			v = agua_estela(p).w;
		}
	}
	float x = clamp(v / RANGO + 0.5, 0.0, 1.0) * 255.0;
	float alto = floor(x);
	COLOR = vec4(alto / 255.0, x - alto, 0.0, 1.0);
}
