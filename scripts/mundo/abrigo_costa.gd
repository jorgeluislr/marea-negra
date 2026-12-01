class_name AbrigoCosta
extends RefCounted

## El ABRIGO de la tierra: cuánta mar libre tiene cada punto hacia barlovento (el FETCH), en un mapa
## alrededor del barco. Lo usa `Oleaje` para que cada tren de olas crezca con el fetch, en el shader y
## en GDScript a la vez (ver `oleaje_fetch()` en `oleaje.gdshaderinc`).
##
## Por qué: la mar de viento se levanta a lo largo del recorrido del viento sobre el agua. Junto a una
## costa con el viento saliendo de tierra (una costa a SOTAVENTO) el recorrido es casi cero y el agua
## está lisa; las olas crecen al alejarse, las cortas en pocos metros y las largas en kilómetros. Sin
## esto, el mar del juego no sabía que había tierra y las olas parecían nacer en la playa y salir mar
## adentro (13-11-2026, lo vio el usuario).
##
## El mapa va en el MARCO DEL VIENTO: su eje X (u) a favor del viento, el Y (v) de través, y el píxel
## 0 de cada fila es el extremo de barlovento. Así el fetch se calcula en una pasada por fila —cada
## píxel es el de su izquierda más un paso, o cero si es tierra— en vez de lanzar un rayo por píxel.
##
## Se construye en un HILO (`construir()` es estática y solo lee `Relieve`, que ya está hecho para
## hilos) y se consulta en el principal (`fetch_en()`), con la misma interpolación que el shader.

## Píxeles por lado y metros por píxel: 4 km de mapa, 2 km a cada lado del barco.
const LADO := 512
const PASO := 8.0
## Fetch que se da en mar abierta, fuera del mapa o sin tierra a barlovento dentro de él. Por encima de
## esto todas las olas del juego están ya hechas (la más larga, 53 m, a 2,5 km: `Oleaje.ABRIGO_SATURA`).
const FETCH_MAX := 4000.0
## Media anchura del suavizado, en píxeles: de través (v) y a lo largo (u). La sombra de un cabo no
## acaba en una línea: el oleaje llega abierto en abanico (unos ±30°) y la orilla de la sombra se
## difumina. Sin suavizar, cada píxel de costa dibuja un escalón en el mar.
const SUAVE_V := 3
const SUAVE_U := 1

## Profundidad que se da donde no se sabe o es más honda, en metros. Por debajo de esto ninguna ola del
## juego siente el fondo (la de 53 m empieza a sentirlo a 0,35 · 53 = 18,5 m).
const FONDO_MAX := 40.0
## Tiempo de viaje hasta la orilla que se da lejos de ella, en segundos.
const VIAJE_MAX := 200.0
## Fondo por debajo del cual las olas ya no frenan (`lentitud`): el de la línea de rompiente, ~1,6 m con la
## mar de viento 1.
const FONDO_ROMPE := 1.6

## Centro del mapa en coordenadas ABSOLUTAS (doble precisión: los `Vector2` son de 32 bits).
var centro_x := 0.0
var centro_z := 0.0
## Dirección del viento con la que se hizo (hacia dónde sopla), unitaria.
var eje := Vector2.RIGHT
## Fetch por píxel, fila a fila (`v * LADO + u`), en metros.
var datos := PackedFloat32Array()
## Profundidad del agua por píxel, en metros (0 en tierra).
var fondo := PackedFloat32Array()
## OLAS DE ORILLA: tiempo que tarda una ola del periodo de la mar en llegar a la orilla más cercana,
## yendo a la velocidad que le da el fondo (s), y su gradiente en el marco del mapa (s/m). Las crestas
## del tren de orilla son las líneas de igual tiempo de viaje: así giran hasta ir paralelas a la costa
## (REFRACCIÓN), se juntan en el bajo y van siempre hacia tierra. Ver `oleaje_orilla()`.
var viaje := PackedFloat32Array()
var grad_u := PackedFloat32Array()
var grad_v := PackedFloat32Array()
## Pendiente del fondo (tan α, m/m), suavizada: decide el TIPO de rompiente con el número de Iribarren
## (`Oleaje.iribarren`): descrestamiento en playas tendidas, voluta en las empinadas.
var pendiente := PackedFloat32Array()
## Cauce del tren de orilla (0-1): ver `_cauce()`.
var cauce := PackedFloat32Array()
## Metros en que la ola de orilla pasa de nada a entera al alejarse de una raya sin fuente (`_cauce()`).
const CAUCE_LARGO := 96.0
## Fondo que SIENTEN las olas al apagarse (`Oleaje.hondo`), en metros: el de cada píxel promediado en unos
## 100 m. Una ola responde al fondo en la escala de su largo, no al de bajo sus pies; con el fondo de cada
## píxel, en el cantil de un arrecife (de 27 a 18 m en 16 m) los trenes se apagaban y el de orilla nacía
## entero a lo largo del borde del cantil: la "onda que nace de una línea" del usuario (14-11-2026).
var fondo_ola := PackedFloat32Array()
## Media anchura, en píxeles, de cada una de las dos pasadas de caja con que se promedia `fondo_ola`.
const FONDO_OLA_RADIO := 4


## Construye el mapa centrado en (`cx`, `cz`) absolutos con el viento soplando hacia `eje`, para olas
## de pulsación `omega` (rad/s) en la orilla.
static func construir(rel: Relieve, cx: float, cz: float, eje_viento: Vector2,
		omega := 1.08) -> AbrigoCosta:
	var m := AbrigoCosta.new()
	m.centro_x = cx
	m.centro_z = cz
	m.eje = eje_viento.normalized()
	var lat := Vector2(-m.eje.y, m.eje.x)
	var n := LADO
	var f := PackedFloat32Array()
	f.resize(n * n)
	var h := PackedFloat32Array()
	h.resize(n * n)
	for j in n:
		var v := (j - n / 2 + 0.5) * PASO
		var antes := FETCH_MAX
		for i in n:
			var u := (i - n / 2 + 0.5) * PASO
			var px: float = cx + m.eje.x * u + lat.x * v
			var pz: float = cz + m.eje.y * u + lat.y * v
			var alt: float = rel.altura_en(Vector2(px, pz)) if rel != null else -FONDO_MAX
			var tierra := alt > 0.0
			antes = 0.0 if tierra else minf(antes + PASO, FETCH_MAX)
			f[j * n + i] = antes
			h[j * n + i] = clampf(-alt, 0.0, FONDO_MAX)
	m.datos = _suavizar(f, n)
	m.fondo = h
	m.viaje = _viaje(h, n, omega)
	var pd := PackedFloat32Array()
	pd.resize(n * n)
	for j in n:
		for i in n:
			var gu := (h[j * n + mini(i + 1, n - 1)] - h[j * n + maxi(i - 1, 0)]) / (2.0 * PASO)
			var gv := (h[mini(j + 1, n - 1) * n + i] - h[maxi(j - 1, 0) * n + i]) / (2.0 * PASO)
			pd[j * n + i] = sqrt(gu * gu + gv * gv)
	m.pendiente = _suavizar(pd, n)
	m.grad_u = PackedFloat32Array()
	m.grad_v = PackedFloat32Array()
	m.grad_u.resize(n * n)
	m.grad_v.resize(n * n)
	for j in n:
		for i in n:
			var k := j * n + i
			if h[k] <= 0.0:
				continue
			m.grad_u[k] = (m.viaje[j * n + mini(i + 1, n - 1)] - m.viaje[j * n + maxi(i - 1, 0)]) / (2.0 * PASO)
			m.grad_v[k] = (m.viaje[mini(j + 1, n - 1) * n + i] - m.viaje[maxi(j - 1, 0) * n + i]) / (2.0 * PASO)
	m.cauce = _cauce(h, m.viaje, m.grad_u, m.grad_v, n, omega)
	m.fondo_ola = _media(_media(h, n, FONDO_OLA_RADIO), n, FONDO_OLA_RADIO)
	return m


## Media por caja de media anchura `r` píxeles, igual en los dos ejes. Los bordes se repiten.
static func _media(f: PackedFloat32Array, n: int, r: int) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(n * n)
	var b := PackedFloat32Array()
	b.resize(n * n)
	var ancho := float(2 * r + 1)
	for j in n:
		var s := 0.0
		for k in range(-r, r + 1):
			s += f[j * n + clampi(k, 0, n - 1)]
		for i in n:
			a[j * n + i] = s / ancho
			s += f[j * n + mini(i + r + 1, n - 1)] - f[j * n + maxi(i - r, 0)]
	for i in n:
		var s := 0.0
		for k in range(-r, r + 1):
			s += a[clampi(k, 0, n - 1) * n + i]
		for j in n:
			b[j * n + i] = s / ancho
			s += a[mini(j + r + 1, n - 1) * n + i] - a[maxi(j - r, 0) * n + i]
	return b


## Lentitud (s/m, la inversa de la velocidad de fase) de una ola de pulsación `omega` con `h` metros de
## fondo. El número de onda, por la aproximación de Eckart (1952) a `ω² = g·k·tanh(k·h)`, con error
## menor del 5 %: `k = k0 / sqrt(tanh(k0·h))`.
##
## Por debajo de `FONDO_ROMPE` no frena más: la ola ya ha roto y el agua blanca sigue hacia la arena con la
## velocidad que traía. Con la de fondo somero hasta el final, en el último palmo iban a la mitad (1,8 m/s
## contra 3,8 en la rompiente) y se veían frenar al llegar (14-11-2026, el usuario).
static func lentitud(h: float, omega: float) -> float:
	var k0 := omega * omega / 9.81
	var k := k0 / sqrt(tanh(k0 * maxf(h, FONDO_ROMPE)))
	return k / omega


## Tiempo de viaje hasta la orilla por píxel: distancia de chaflán (ocho vecinos, dos pasadas, dos
## vueltas) con la lentitud del fondo como coste. La tierra es la fuente (0 s).
static func _viaje(h: PackedFloat32Array, n: int, omega: float) -> PackedFloat32Array:
	var t := PackedFloat32Array()
	t.resize(n * n)
	var s := PackedFloat32Array()
	s.resize(n * n)
	for k in n * n:
		t[k] = 0.0 if h[k] <= 0.0 else VIAJE_MAX
		s[k] = lentitud(h[k], omega)
	var diag := PASO * sqrt(2.0)
	for vuelta in 2:
		for j in n:
			for i in n:
				var k := j * n + i
				if t[k] == 0.0:
					continue
				var mejor := t[k]
				if i > 0:
					mejor = minf(mejor, t[k - 1] + PASO * 0.5 * (s[k] + s[k - 1]))
				if j > 0:
					mejor = minf(mejor, t[k - n] + PASO * 0.5 * (s[k] + s[k - n]))
					if i > 0:
						mejor = minf(mejor, t[k - n - 1] + diag * 0.5 * (s[k] + s[k - n - 1]))
					if i < n - 1:
						mejor = minf(mejor, t[k - n + 1] + diag * 0.5 * (s[k] + s[k - n + 1]))
				t[k] = mejor
		for j in range(n - 1, -1, -1):
			for i in range(n - 1, -1, -1):
				var k := j * n + i
				if t[k] == 0.0:
					continue
				var mejor := t[k]
				if i < n - 1:
					mejor = minf(mejor, t[k + 1] + PASO * 0.5 * (s[k] + s[k + 1]))
				if j < n - 1:
					mejor = minf(mejor, t[k + n] + PASO * 0.5 * (s[k] + s[k + n]))
					if i < n - 1:
						mejor = minf(mejor, t[k + n + 1] + diag * 0.5 * (s[k] + s[k + n + 1]))
					if i > 0:
						mejor = minf(mejor, t[k + n - 1] + diag * 0.5 * (s[k] + s[k + n - 1]))
				t[k] = mejor
	return t


## Media por caja, separable: de través y luego a lo largo. Los bordes se repiten.
static func _suavizar(f: PackedFloat32Array, n: int) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(n * n)
	for j in n:
		for i in n:
			var s := 0.0
			for k in range(-SUAVE_V, SUAVE_V + 1):
				s += f[clampi(j + k, 0, n - 1) * n + i]
			a[j * n + i] = s / (2 * SUAVE_V + 1)
	var b := PackedFloat32Array()
	b.resize(n * n)
	for j in n:
		for i in n:
			var s := 0.0
			for k in range(-SUAVE_U, SUAVE_U + 1):
				s += a[j * n + clampi(i + k, 0, n - 1)]
			b[j * n + i] = s / (2 * SUAVE_U + 1)
	return b


## Coordenada de textura (0 a 1) del punto ABSOLUTO (`ax`, `az`). Fuera del mapa sale de [0, 1].
func uv_de(ax: float, az: float) -> Vector2:
	var dx := ax - centro_x
	var dz := az - centro_z
	var u := (dx * eje.x + dz * eje.y) / PASO + LADO / 2.0
	var v := (-dx * eje.y + dz * eje.x) / PASO + LADO / 2.0
	return Vector2(u / LADO, v / LADO)


## Fetch en el punto ABSOLUTO (`ax`, `az`). Fuera del mapa, mar abierta.
func fetch_en(ax: float, az: float) -> float:
	return leer(ax, az).x


## Lo que dice el mapa en el punto ABSOLUTO (`ax`, `az`): fetch (x), profundidad (y), tiempo de viaje a
## la orilla (z) y su gradiente en el marco del MUNDO (w, como Vector2 aparte en `gradiente_en`).
## Bilineal entre centros de píxel y con los bordes repetidos: lo mismo que hace el muestreador del
## shader (`filter_linear`, `repeat_disable`). Fuera del mapa, mar abierta y honda.
func leer(ax: float, az: float) -> Vector3:
	var uv := uv_de(ax, az)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0 or datos.is_empty():
		return Vector3(FETCH_MAX, FONDO_MAX, VIAJE_MAX)
	var b := _bilineal(uv)
	return Vector3(_mezcla(datos, b), _mezcla(fondo, b), _mezcla(viaje, b))


## Gradiente del tiempo de viaje en el punto ABSOLUTO (`ax`, `az`), en el marco del MUNDO (s/m). Apunta
## mar adentro; las olas de orilla van al revés.
func gradiente_en(ax: float, az: float) -> Vector2:
	var uv := uv_de(ax, az)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0 or grad_u.is_empty():
		return Vector2.ZERO
	var b := _bilineal(uv)
	var gu := _mezcla(grad_u, b)
	var gv := _mezcla(grad_v, b)
	return eje * gu + Vector2(-eje.y, eje.x) * gv


## Los cuatro píxeles y los pesos de la interpolación: [k00, k10, k01, k11, fx, fy].
func _bilineal(uv: Vector2) -> Array:
	var x := uv.x * LADO - 0.5
	var y := uv.y * LADO - 0.5
	var x0 := floori(x)
	var y0 := floori(y)
	var i0 := clampi(x0, 0, LADO - 1)
	var i1 := clampi(x0 + 1, 0, LADO - 1)
	var j0 := clampi(y0, 0, LADO - 1)
	var j1 := clampi(y0 + 1, 0, LADO - 1)
	return [j0 * LADO + i0, j0 * LADO + i1, j1 * LADO + i0, j1 * LADO + i1, x - x0, y - y0]


static func _mezcla(d: PackedFloat32Array, b: Array) -> float:
	var a := lerpf(d[b[0]], d[b[1]], b[4])
	var c := lerpf(d[b[2]], d[b[3]], b[4])
	return lerpf(a, c, b[5])


## Pendiente del fondo en el punto ABSOLUTO (`ax`, `az`), tan α. Fuera del mapa, cero (mar honda: no rompe).
func pendiente_en(ax: float, az: float) -> float:
	var uv := uv_de(ax, az)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0 or pendiente.is_empty():
		return 0.0
	return _mezcla(pendiente, _bilineal(uv))


## La textura para el shader: fetch, profundidad, tiempo de viaje y pendiente del fondo (r, g, b, a), en 32 bits, sin
## compresión ni mipmaps.
func textura() -> ImageTexture:
	var v := PackedFloat32Array()
	v.resize(LADO * LADO * 4)
	for k in LADO * LADO:
		v[k * 4] = datos[k]
		v[k * 4 + 1] = fondo[k]
		v[k * 4 + 2] = viaje[k]
		v[k * 4 + 3] = pendiente[k]
	var img := Image.create_from_data(LADO, LADO, false, Image.FORMAT_RGBAF, v.to_byte_array())
	return ImageTexture.create_from_image(img)


## Cauce del tren de orilla (x, 0-1) y fondo que sienten las olas (y, `fondo_ola`) en el punto ABSOLUTO
## (`ax`, `az`). Fuera del mapa, sin cauce y mar honda.
func ola_en(ax: float, az: float) -> Vector2:
	var uv := uv_de(ax, az)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0 or cauce.is_empty():
		return Vector2(0.0, FONDO_MAX)
	var b := _bilineal(uv)
	return Vector2(_mezcla(cauce, b), _mezcla(fondo_ola, b))


## El gradiente del tiempo de viaje (r, g), en el marco del MAPA, el cauce (b) y `fondo_ola` (a).
func textura_gradiente() -> ImageTexture:
	var v := PackedFloat32Array()
	v.resize(LADO * LADO * 4)
	for k in LADO * LADO:
		v[k * 4] = grad_u[k]
		v[k * 4 + 1] = grad_v[k]
		v[k * 4 + 2] = cauce[k]
		v[k * 4 + 3] = fondo_ola[k]
	var img := Image.create_from_data(LADO, LADO, false, Image.FORMAT_RGBAF, v.to_byte_array())
	return ImageTexture.create_from_image(img)


## Dónde hay CAUCE para el tren de orilla (0-1, ver `Oleaje.cauce()`): lejos de los píxeles SIN FUENTE,
## donde el tiempo de viaje no crece mar adentro al ritmo de la ola (menos de la mitad de la lentitud del
## fondo: la cresta del mapa entre dos costas, donde el gradiente centrado se anula) o ha topado con
## `VIAJE_MAX`. Va de 0 en esos píxeles a 1 a `CAUCE_LARGO` metros de ellos: la ola de orilla crece de a
## poco al salir de la raya, como la ola que se forma, en vez de salir entera de ella. Es la AMPLITUD la que
## sigue la rampa suave `s`: la energía que ceden los trenes va con `2c − c²`, así que `c = 1 − √(1 − s²)`;
## con la rampa en la energía, la amplitud iba con su raíz y crecía de golpe en los primeros metros.
static func _cauce(h: PackedFloat32Array, t: PackedFloat32Array, gu: PackedFloat32Array,
		gv: PackedFloat32Array, n: int, omega: float) -> PackedFloat32Array:
	var d := PackedFloat32Array()
	d.resize(n * n)
	for k in n * n:
		var sin_fuente := false
		if h[k] > 0.0:
			var lento := sqrt(gu[k] * gu[k] + gv[k] * gv[k])
			sin_fuente = t[k] >= VIAJE_MAX * 0.98 or lento < 0.5 * lentitud(h[k], omega)
		d[k] = 0.0 if sin_fuente else CAUCE_LARGO
	var diag := PASO * sqrt(2.0)
	for j in n:
		for i in n:
			var k := j * n + i
			if d[k] == 0.0:
				continue
			var mejor := d[k]
			if i > 0:
				mejor = minf(mejor, d[k - 1] + PASO)
			if j > 0:
				mejor = minf(mejor, d[k - n] + PASO)
				if i > 0:
					mejor = minf(mejor, d[k - n - 1] + diag)
				if i < n - 1:
					mejor = minf(mejor, d[k - n + 1] + diag)
			d[k] = mejor
	for j in range(n - 1, -1, -1):
		for i in range(n - 1, -1, -1):
			var k := j * n + i
			if d[k] == 0.0:
				continue
			var mejor := d[k]
			if i < n - 1:
				mejor = minf(mejor, d[k + 1] + PASO)
			if j < n - 1:
				mejor = minf(mejor, d[k + n] + PASO)
				if i < n - 1:
					mejor = minf(mejor, d[k + n + 1] + diag)
				if i > 0:
					mejor = minf(mejor, d[k + n - 1] + diag)
			d[k] = mejor
	for k in n * n:
		var s := smoothstep(0.0, CAUCE_LARGO, d[k])
		d[k] = 1.0 - sqrt(1.0 - s * s)
	return d
