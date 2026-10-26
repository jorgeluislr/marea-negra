class_name Vegetacion
extends Resource

## Qué crece en cada celda del relieve y cómo se dibuja: palmeras y manglar en la orilla, selva en
## las laderas, matorral en lo empinado y nada en la roca.
##
## Es DATO y REGLA, como `Relieve`; quien la pone en el mundo es `GestorTierra`, en el mismo anillo de
## celdas que el terreno. `poblar()` saca de las alturas de una celda todas sus plantas y deja hechos
## los `buffer` de sus `MultiMesh`: se llama desde un HILO, y al principal solo le queda copiarlos
## (montar 160.000 instancias una a una en el principal costó 75 ms, memoria presupuesto-mundo).
##
## Tres distancias:
##
## - **Cerca** (hasta `distancia_cerca`): la malla de cada especie, con sombra solo hasta
##   `distancia_sombra`, en parcelas de 125 m para que `visibility_range` las recorte (un `MultiMesh`
##   en un solo nodo es todo o nada).
## - **Media** (hasta `distancia_impostor`): un impostor —un plano de cara a la cámara con el dibujo de
##   la especie— en parcelas de 500 m, sin sombra.
## - **Lejos**: nada que dibujar. `tierra.gdshader` pinta la copa con las MISMAS reglas y el mismo
##   ruido (`aplicar_a_tierra()` le pasa los números), así que la selva no cambia de sitio al pasar
##   de impostor a color.
##
## Las reglas solo miran la altura sobre el agua y la pendiente (1 − normal.y, la misma medida con la
## que el shader de tierra pone la roca), más un ruido de manchas que es idéntico aquí y en el shader:
## un hash entero de 32 bits, no `sin()`, que en la tarjeta da otros decimales.

enum { PALMERA, MANGLE, SELVA, MATORRAL }

## Tamaño de las plantas respecto a las reales. El mapa está a 1/12 y el barco a 1:1: a escala real
## una palmera de 10 m es un cuarto del monte de Tortola (43 m). Es un número de vista, se cambia sin
## regenerar nada.
@export var escala := 0.5
## Separación de la rejilla de candidatos, en metros (cada uno con su desplazamiento al azar).
@export var separacion := 6.0
## Hasta qué altura sobre el agua es orilla (palmeras y manglar); por encima, selva.
@export var cota_orilla := 4.0
## Por debajo de esto es agua o arena mojada: nada.
@export var cota_minima := 0.6
## Pendiente (1 − normal.y) a partir de la cual no crece nada. 0,3 es la de la roca de la tierra.
@export var pendiente_max := 0.3
## Pendiente a partir de la cual la selva da paso al matorral.
@export var pendiente_matorral := 0.18
## Manglar: solo en lo más bajo y llano de la orilla.
@export var cota_mangle := 1.6
@export var pendiente_mangle := 0.02
## Probabilidad de que un candidato tenga planta, por especie.
@export var prob_palmera := 0.30
## Uva de playa en la orilla, entre las palmeras, que es donde crece. Además de la de lo empinado
## (`prob_matorral`): con solo esa, a 1/12 casi no salía ninguna (en Tortola, cero).
@export var prob_uva_orilla := 0.20
@export var prob_mangle := 0.55
@export var prob_matorral := 0.35
## La selva va en manchas: de `prob_selva_min` a `prob_selva_max` según el ruido.
@export var prob_selva_min := 0.15
@export var prob_selva_max := 0.75
## Tamaño de las manchas del ruido, en metros.
@export var celda_ruido := 90.0
## 150: medido el 24-10-2026 dentro del bosque de Tortola (`presupuesto_mundo -- vegetacion bosque`), junto
## con sombra 80 y hojas 60, +3,91 ms de GPU frente a +4,40 con 250/150/40, y en la foto de la playa no se
## nota el cambio a impostor (antes: 250 y no 400, +0,71 frente a +1,05 a 40 m de la orilla).
@export var distancia_cerca := 150.0
## Hasta dónde dan sombra las mallas de cerca: más allá la sombra de una planta ocupa pocos píxeles y
## es lo más caro de la vegetación. 80 y no 150: en el bosque, +4,13 frente a +4,40 ms.
@export var distancia_sombra := 80.0
@export var distancia_impostor := 2500.0
## Hasta dónde se dibuja el modelo de HOJAS SUELTAS (`modelos_hojas`); de ahí a `distancia_cerca`, el de
## ramilletes. Los ramilletes en planos cruzados se veían construidos al acercarse.
## 60: con las hojas en ramitos el modelo de hojas es MÁS BARATO que el de ramilletes (en el bosque, hojas
## hasta 25 m +4,75 ms, hasta 40 +4,40, hasta 60 +4,28).
@export var distancia_hojas := 60.0
## Fracción de las plantas que se quedan (1 = todas). La pone el nivel de vegetación de `Ajustes`
## (`aplicar_calidad`): las que quedan son las MISMAS que con todas, menos, no otras —se aclara por un
## hash del candidato, sin sacar números al azar de más—. En el bosque, la mitad ahorra 2,4 ms de GPU.
var densidad := 1.0
## Cuánto se ilumina la copa como una esfera (0 = cada hoja según su plano, 1 = toda la copa como una
## bola). Con las hojas planas, la copa se veía hecha de trozos con luces sin orden.
@export var esfera := 0.6
## Metros en los que una planta pasa de malla a impostor (o de con sombra a sin ella), fundiéndose
## planta a planta en el shader con un tramado.
@export var fundido := 20.0
## Modelo de cada especie (PALMERA, MANGLE, SELVA, MATORRAL), un `.glb` con UNA malla a tamaño real,
## el pie en el origen y en el alfa del color de vértice cuánto se mece cada vértice. Sin poner, el
## marcador provisional hecho aquí. La palmera la hace `blender_src/palmera.py`.
@export var modelos: Array[PackedScene] = []
## El modelo de hojas sueltas de cada especie, para muy cerca (`blender_src/plantas.py`). La palmera
## no lo necesita: sus frondas ya son hojas.
@export var modelos_hojas: Array[PackedScene] = []
## Su textura (hojas en tarjeta: lo transparente se recorta). Sin poner, blanco: color de vértice.
@export var texturas: Array[Texture2D] = []
## Su mapa de normales, con la misma disposición que la textura (la corteza; las tarjetas, planas).
@export var normales: Array[Texture2D] = []
## La imagen de impostor de cada especie: la planta de perfil, sin fondo, con el pie en el borde de
## abajo (la de Meshy pasada por `blender_src/recortar_fondo.py`). Se juntan en un atlas de cuatro
## columnas al preparar; la que falte se dibuja aquí.
@export var impostores: Array[Texture2D] = []

## Alto y ancho reales de cada especie, en metros (a `escala` 1).
const ALTO := [11.0, 5.0, 14.0, 2.5]
## Ancho del impostor. Tiene que guardar con el alto la proporción de SU imagen, la que imprime
## `blender_src/recortar_fondo.py ... auto`: la columna del atlas (1:2) la aprieta y el plano la vuelve
## a abrir, así que solo sale sin estirar si las dos proporciones son la misma. Palmera 0,500; mangle
## 1,470 (con 8 m de ancho, como estaba, salía tres veces más ancho); selva (caoba) 1,271; matorral
## (uva de playa) 1,777.
const ANCHO := [5.5, 7.35, 17.8, 4.44]
## Columna del atlas de impostores, en píxeles.
const COLUMNA := Vector2i(256, 512)
## 125 y no 250: el nodo se recorta por el centro de su parcela y lleva su media diagonal de holgura;
## con 250 m esa holgura (177 m) hacía calcular los vértices de muchas plantas fuera de su tramo, y
## solo la sombra de esos vértices costaba ~0,45 ms a pie de playa.
const PARCELA := 125.0
const PARCELA_IMPOSTOR := 500.0
## Lo que puede estar una planta más lejos que el centro de su parcela: la media diagonal. El nodo se
## recorta por la distancia a SU CENTRO, así que su tope lleva esto encima, y es el shader el que
## decide planta a planta.
const MEDIA_DIAGONAL := PARCELA * 0.7072
const MEDIA_DIAGONAL_IMPOSTOR := PARCELA_IMPOSTOR * 0.7072
## Floats por instancia en el buffer: transformación 3D (12) + datos propios (4).
const STRIDE := 16

## Dos materiales por especie sobre las MISMAS plantas: hasta `distancia_sombra`, con sombra; de ahí a
## `distancia_cerca`, sin ella. Cada planta la dibuja uno solo (lo decide el shader por su distancia).
var _mat_planta: Array[ShaderMaterial] = []
var _mat_planta_lejos: Array[ShaderMaterial] = []
var _mat_hojas: Array[ShaderMaterial] = []
var _mallas_hojas: Array[Mesh] = []
var _mat_impostor: ShaderMaterial
var _mallas: Array[Mesh] = []
var _impostor: Mesh


## Crea mallas y materiales. En el hilo principal, una vez.
func preparar() -> void:
	if _mat_impostor != null:
		return
	var sombreador := load("res://assets/shaders/vegetacion.gdshader") as Shader
	_mat_impostor = ShaderMaterial.new()
	_mat_impostor.shader = load("res://assets/shaders/vegetacion_impostor.gdshader")
	_mat_impostor.set_shader_parameter("atlas", _atlas())
	_mat_impostor.set_shader_parameter("fundido", fundido)
	_mallas.clear()
	_mat_planta.clear()
	_mat_planta_lejos.clear()
	_mat_hojas.clear()
	_mallas_hojas.clear()
	for e in 4:
		var m: Mesh = null
		if e < modelos.size() and modelos[e] != null:
			m = _malla_de(modelos[e])
		_mallas.append(m if m != null else _malla_provisional(e))
		var mat := ShaderMaterial.new()
		mat.shader = sombreador
		if e < texturas.size() and texturas[e] != null:
			mat.set_shader_parameter("textura", texturas[e])
		if e < normales.size() and normales[e] != null:
			mat.set_shader_parameter("normales", normales[e])
		mat.set_shader_parameter("fundido", fundido)
		mat.set_shader_parameter("esfera", esfera if e != PALMERA else esfera * 0.6)
		mat.set_shader_parameter("centro_copa", _centro_copa(_mallas[e]))
		# Las hojas de las plantas con ramas se mecen con su ramita (ver `vegetacion.gdshader`).
		mat.set_shader_parameter("hojas_con_madera", e != PALMERA)
		var mh: Mesh = null
		if e < modelos_hojas.size() and modelos_hojas[e] != null:
			mh = _malla_de(modelos_hojas[e])
		_mallas_hojas.append(mh)
		var hojas := mat.duplicate() as ShaderMaterial
		var lejos := mat.duplicate() as ShaderMaterial
		# De cerca la sombra la da este modelo (el de hojas sueltas no proyecta): ver `vegetacion.gdshader`.
		mat.set_shader_parameter("sombra_cerca", mh != null)
		_mat_planta.append(mat)
		_mat_planta_lejos.append(lejos)
		_mat_hojas.append(hojas)
	_impostor = _quad()
	_fijar_distancias()


## Las distancias de cada tramo, en los materiales que ya hay.
func _fijar_distancias() -> void:
	if _mat_impostor == null:
		return
	_mat_impostor.set_shader_parameter("desde", distancia_cerca)
	for e in _mat_planta.size():
		var hay_hojas := _mallas_hojas[e] != null and distancia_hojas > 0.0
		_mat_hojas[e].set_shader_parameter("desde", 0.0)
		_mat_hojas[e].set_shader_parameter("hasta", distancia_hojas)
		_mat_planta[e].set_shader_parameter("desde", distancia_hojas if hay_hojas else 0.0)
		_mat_planta[e].set_shader_parameter("hasta", distancia_sombra)
		# Con la sombra más corta que las hojas sueltas (vegetación media), los ramilletes empiezan donde
		# acaban las hojas: si no, de la sombra a las hojas se dibujarían los dos modelos.
		_mat_planta_lejos[e].set_shader_parameter("desde", maxf(distancia_sombra, distancia_hojas if hay_hojas else 0.0))
		_mat_planta_lejos[e].set_shader_parameter("hasta", distancia_cerca)


## Lo que pide el nivel de vegetación de `Ajustes` (`Ajustes.VEGETACION`): `densidad` y distancias.
## Lo que no viene vuelve a lo del recurso. Actualiza los materiales; las celdas ya puestas las rehace
## quien las puso (`GestorTierra`). Devuelve si cambió algo.
var _de_recurso := {}
func aplicar_calidad(cambios: Dictionary) -> bool:
	if _de_recurso.is_empty():
		for k in ["densidad", "distancia_sombra", "distancia_hojas", "distancia_cerca", "distancia_impostor"]:
			_de_recurso[k] = get(k)
	var cambia := false
	for k in _de_recurso:
		var v = cambios.get(k, _de_recurso[k])
		if not is_equal_approx(float(get(k)), float(v)):
			set(k, v)
			cambia = true
	if cambia:
		_fijar_distancias()
	return cambia


func materiales() -> Array[ShaderMaterial]:
	var r: Array[ShaderMaterial] = []
	if _mat_impostor != null:
		r.append_array(_mat_planta)
		r.append_array(_mat_planta_lejos)
		r.append_array(_mat_hojas)
		r.append(_mat_impostor)
	return r


## El de cerca, con sombra.
func material_planta(especie: int) -> ShaderMaterial:
	return _mat_planta[especie]


## El de más allá de la sombra.
func material_planta_lejos(especie: int) -> ShaderMaterial:
	return _mat_planta_lejos[especie]


## El del modelo de hojas sueltas.
func material_hojas(especie: int) -> ShaderMaterial:
	return _mat_hojas[especie]


## El modelo de hojas sueltas, o null si la especie no tiene.
func malla_hojas(especie: int) -> Mesh:
	return _mallas_hojas[especie] if especie < _mallas_hojas.size() else null


## Centro de la copa en el espacio del modelo: la media de los vértices de hoja (meneo ≥ 0,6). Es el
## centro de la esfera con la que se iluminan las hojas.
static func _centro_copa(m: Mesh) -> Vector3:
	var suma := Vector3.ZERO
	var n := 0
	for s in m.get_surface_count():
		var arr := m.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var col = arr[Mesh.ARRAY_COLOR]
		if col == null:
			continue
		for k in v.size():
			if (col as PackedColorArray)[k].a >= 0.6:
				suma += v[k]
				n += 1
	return suma / n if n > 0 else m.get_aabb().get_center()


func material_impostor() -> ShaderMaterial:
	return _mat_impostor


## La primera malla del modelo. Con la caja algo holgada: el shader la mece y la hunde.
static func _malla_de(escena: PackedScene) -> Mesh:
	var raiz := escena.instantiate()
	var m: Mesh = null
	for n in raiz.find_children("*", "MeshInstance3D", true, false):
		m = (n as MeshInstance3D).mesh
		break
	raiz.free()
	if m != null:
		m.custom_aabb = m.get_aabb().grow(1.0)
	return m


func malla(especie: int) -> Mesh:
	return _mallas[especie]


func malla_impostor() -> Mesh:
	return _impostor


## Lo que cambia cada frame: la curvatura y el viento (dirección × fuerza, en planta).
func actualizar(radio_tierra: float, viento: Vector2) -> void:
	for m in materiales():
		m.set_shader_parameter("radio_tierra", radio_tierra)
		m.set_shader_parameter("viento", viento)


## Le pasa al material de la tierra las reglas, para que pinte de lejos la selva que ya no se dibuja.
func aplicar_a_tierra(m: ShaderMaterial) -> void:
	if m == null:
		return
	m.set_shader_parameter("cota_orilla", cota_orilla)
	m.set_shader_parameter("cota_minima_plantas", cota_minima)
	m.set_shader_parameter("pendiente_max_plantas", pendiente_max)
	m.set_shader_parameter("pendiente_matorral", pendiente_matorral)
	m.set_shader_parameter("prob_palmera", prob_palmera + prob_uva_orilla)
	m.set_shader_parameter("prob_matorral", prob_matorral)
	m.set_shader_parameter("prob_selva_min", prob_selva_min)
	m.set_shader_parameter("prob_selva_max", prob_selva_max)
	m.set_shader_parameter("celda_ruido", celda_ruido)
	m.set_shader_parameter("plantas_desde", distancia_impostor - 300.0)
	m.set_shader_parameter("plantas_hasta", distancia_impostor)


## Todas las plantas de la celda `c`. Para un HILO: lee las alturas y monta los buffers.
##
## Devuelve `puntos` (relativos a la esquina de la celda; y = altura sobre el agua en reposo) y
## `especies`, que son la verdad que comprueban las pruebas, y los buffers ya listos: `cerca`, uno por
## parcela de 250 m y especie, y `lejos`, uno por parcela de 500 m con todas las especies.
func poblar(relieve: Relieve, c: Vector2i) -> Dictionary:
	var r := {"puntos": PackedVector3Array(), "especies": PackedByteArray(), "cerca": [], "lejos": []}
	var h := relieve.leer(c)
	if h.is_empty():
		return r
	var hay := false
	for k in h.size():
		if h[k] > cota_minima:
			hay = true
			break
	if not hay:
		return r
	var lado := relieve.lado
	var paso := relieve.paso
	var celda := relieve.celda
	var esquina := Vector2(c.x, c.y) * celda
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(c) ^ 0x5eed
	var pts := PackedVector3Array()
	var esp := PackedByteArray()
	var n := int(celda / separacion)
	for j in n:
		for i in n:
			# Los números al azar se sacan SIEMPRE, haya planta o no: así una regla cambiada no mueve
			# las plantas del resto de la celda.
			var x := (i + rng.randf()) * separacion
			var z := (j + rng.randf()) * separacion
			var tirada := rng.randf()
			if densidad < 1.0 and _hash(c.x * n + i, c.y * n + j + 7919) >= densidad:
				continue
			var alto := _altura(h, lado, paso, x, z)
			if alto < cota_minima:
				continue
			var hx := _altura(h, lado, paso, x + paso, z) - _altura(h, lado, paso, x - paso, z)
			var hz := _altura(h, lado, paso, x, z + paso) - _altura(h, lado, paso, x, z - paso)
			var pend := 1.0 - Vector3(-hx, 4.0 * paso, -hz).normalized().y
			var e := especie_en(alto, pend, ruido(esquina + Vector2(x, z)), tirada)
			if e < 0:
				continue
			pts.append(Vector3(x, alto, z))
			esp.append(e)
	r["puntos"] = pts
	r["especies"] = esp
	_buffers(r, rng)
	return r


## Qué especie sale en un sitio, o −1. `tirada` es el número al azar del candidato, entre 0 y 1.
func especie_en(alto: float, pend: float, mancha: float, tirada: float) -> int:
	if alto < cota_minima or pend > pendiente_max:
		return -1
	if alto <= cota_orilla:
		if alto <= cota_mangle and pend <= pendiente_mangle:
			return MANGLE if tirada < prob_mangle else -1
		if tirada < prob_palmera:
			return PALMERA
		return MATORRAL if tirada < prob_palmera + prob_uva_orilla else -1
	if pend > pendiente_matorral:
		return MATORRAL if tirada < prob_matorral else -1
	var p := lerpf(prob_selva_min, prob_selva_max, smoothstep(0.3, 0.7, mancha))
	return SELVA if tirada < p else -1


## Ruido de manchas en el punto ABSOLUTO `p`, entre 0 y 1. Idéntico en `tierra.gdshader` (`ruido()`).
func ruido(p: Vector2) -> float:
	var q := p / celda_ruido
	var ix := floori(q.x)
	var iz := floori(q.y)
	var fx := q.x - ix
	var fz := q.y - iz
	fx = fx * fx * (3.0 - 2.0 * fx)
	fz = fz * fz * (3.0 - 2.0 * fz)
	var a := lerpf(_hash(ix, iz), _hash(ix + 1, iz), fx)
	var b := lerpf(_hash(ix, iz + 1), _hash(ix + 1, iz + 1), fx)
	return lerpf(a, b, fz)


## Hash entero de 32 bits: el del shader es el mismo con `uint`, que da la vuelta igual.
static func _hash(ix: int, iz: int) -> float:
	var h := (ix * 374761393 + iz * 668265263) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0


static func _altura(h: PackedFloat32Array, lado: int, paso: float, x: float, z: float) -> float:
	var u := x / paso
	var v := z / paso
	var i := clampi(int(floor(u)), 0, lado - 2)
	var j := clampi(int(floor(v)), 0, lado - 2)
	var fx := clampf(u - i, 0.0, 1.0)
	var fz := clampf(v - j, 0.0, 1.0)
	var a := lerpf(h[j * lado + i], h[j * lado + i + 1], fx)
	var b := lerpf(h[(j + 1) * lado + i], h[(j + 1) * lado + i + 1], fx)
	return lerpf(a, b, fz)


## Reparte las plantas en parcelas y escribe los buffers de `MultiMesh` (transformación + datos
## propios: especie, tinte, fase del meneo).
func _buffers(r: Dictionary, rng: RandomNumberGenerator) -> void:
	var pts: PackedVector3Array = r["puntos"]
	var esp: PackedByteArray = r["especies"]
	# Listas de índices en `Array`, no en `PackedInt32Array`: un Packed sacado de un diccionario es
	# una COPIA y el `append` se pierde sin avisar (salían las parcelas con 0 plantas).
	var grupos := {}      # Vector3i(px, pz, especie) -> Array[int]
	var grupos_l := {}    # Vector2i -> Array[int]
	for k in pts.size():
		var p := pts[k]
		var g := Vector3i(int(p.x / PARCELA), int(p.z / PARCELA), esp[k])
		if not grupos.has(g):
			grupos[g] = []
		(grupos[g] as Array).append(k)
		var gl := Vector2i(int(p.x / PARCELA_IMPOSTOR), int(p.z / PARCELA_IMPOSTOR))
		if not grupos_l.has(gl):
			grupos_l[gl] = []
		(grupos_l[gl] as Array).append(k)
	# Lo que varía por planta sale del índice, no del orden de llegada: mismo resultado en cada tirada.
	var giro := PackedFloat32Array()
	var tam := PackedFloat32Array()
	var tinte := PackedFloat32Array()
	giro.resize(pts.size())
	tam.resize(pts.size())
	tinte.resize(pts.size())
	for k in pts.size():
		giro[k] = rng.randf() * TAU
		tam[k] = escala * rng.randf_range(0.75, 1.25)
		tinte[k] = rng.randf()
	for g: Vector3i in grupos:
		var idx: Array = grupos[g]
		var o := Vector3(g.x * PARCELA, 0.0, g.y * PARCELA)
		var buf := PackedFloat32Array()
		buf.resize(idx.size() * STRIDE)
		for n in idx.size():
			var k: int = idx[n]
			var b := Basis(Vector3.UP, giro[k]).scaled(Vector3.ONE * tam[k])
			_escribir(buf, n, b, pts[k] - o, Color(g.z / 4.0, tinte[k], fposmod(giro[k] * 7.0, 1.0), 0.0))
		(r["cerca"] as Array).append({"parcela": Vector2i(g.x, g.y), "especie": g.z, "n": idx.size(),
			"origen": o, "buffer": buf})
	for gl: Vector2i in grupos_l:
		var idx: Array = grupos_l[gl]
		var o := Vector3(gl.x * PARCELA_IMPOSTOR, 0.0, gl.y * PARCELA_IMPOSTOR)
		var buf := PackedFloat32Array()
		buf.resize(idx.size() * STRIDE)
		for n in idx.size():
			var k: int = idx[n]
			var e := esp[k]
			var b := Basis.from_scale(Vector3(ANCHO[e], ALTO[e], ANCHO[e]) * tam[k])
			_escribir(buf, n, b, pts[k] - o, Color(e / 4.0, tinte[k], fposmod(giro[k] * 7.0, 1.0), 0.0))
		(r["lejos"] as Array).append({"parcela": gl, "n": idx.size(), "origen": o, "buffer": buf})


## Una instancia en el formato del buffer de `MultiMesh`: la base por FILAS y el origen al final de
## cada una, y después los cuatro datos propios (`INSTANCE_CUSTOM` en el shader).
static func _escribir(buf: PackedFloat32Array, n: int, b: Basis, o: Vector3, propio: Color) -> void:
	var i := n * STRIDE
	buf[i] = b.x.x; buf[i + 1] = b.y.x; buf[i + 2] = b.z.x; buf[i + 3] = o.x
	buf[i + 4] = b.x.y; buf[i + 5] = b.y.y; buf[i + 6] = b.z.y; buf[i + 7] = o.y
	buf[i + 8] = b.x.z; buf[i + 9] = b.y.z; buf[i + 10] = b.z.z; buf[i + 11] = o.z
	buf[i + 12] = propio.r; buf[i + 13] = propio.g; buf[i + 14] = propio.b; buf[i + 15] = propio.a


# ── Marcadores provisionales ─────────────────────────────────────────────────────────────────────
# Mientras llegan las de Meshy. A tamaño real (escala 1), con color de vértice: RGB el color y A
# cuánto se mece el vértice (0 en el pie, 1 en la copa).

func _malla_provisional(e: int) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tronco := Color(0.36, 0.27, 0.18)
	match e:
		PALMERA:
			# Tronco algo inclinado y ocho hojas que caen.
			var cima := Vector3(0.6, 9.5, 0.0)
			_tubo(st, Vector3.ZERO, cima, 0.22, 0.14, 6, tronco)
			for k in 8:
				var a := k * TAU / 8.0
				var d := Vector3(cos(a), 0.0, sin(a))
				var lado := d.cross(Vector3.UP) * 0.45
				var medio := cima + d * 2.2 + Vector3(0, 0.5, 0)
				var punta := cima + d * 4.0 + Vector3(0, -1.6, 0)
				var verde := Color(0.20, 0.42, 0.14)
				_cara(st, [cima, medio + lado, medio - lado], verde, [0.9, 1.0, 1.0])
				_cara(st, [medio + lado, punta, medio - lado], verde, [1.0, 1.0, 1.0])
		MANGLE:
			for k in 6:
				var a := k * TAU / 6.0
				_tubo(st, Vector3(cos(a), 0.0, sin(a)) * 1.6, Vector3(cos(a), 0.0, sin(a)) * 0.4 + Vector3(0, 1.6, 0),
					0.06, 0.06, 4, tronco)
			_bola(st, Vector3(0, 3.3, 0), Vector3(3.8, 1.7, 3.8), Color(0.16, 0.30, 0.12))
		SELVA:
			_tubo(st, Vector3.ZERO, Vector3(0, 8.0, 0), 0.45, 0.3, 6, tronco)
			_bola(st, Vector3(0, 10.0, 0), Vector3(5.5, 3.8, 5.5), Color(0.14, 0.31, 0.10))
			_bola(st, Vector3(1.8, 12.2, 0.8), Vector3(3.4, 2.2, 3.4), Color(0.17, 0.36, 0.12))
		_:
			_bola(st, Vector3(0, 1.1, 0), Vector3(1.8, 1.3, 1.8), Color(0.25, 0.36, 0.15))
	st.generate_normals()
	var m := st.commit()
	# Hundido y meneo mueven los vértices en el shader: la caja con algo de holgura.
	var caja := m.get_aabb()
	m.custom_aabb = caja.grow(1.0)
	return m


static func _cara(st: SurfaceTool, v: Array, c: Color, meneo: Array) -> void:
	# Las dos caras: la hoja se ve por encima y por debajo sin `cull_disabled` en el tronco. Con
	# normales PLANAS (grupo −1): suavizadas, las dos caras de la hoja se anulan entre sí.
	st.set_smooth_group(-1)
	for orden in [[0, 1, 2], [0, 2, 1]]:
		for k in orden:
			st.set_color(Color(c.r, c.g, c.b, meneo[k]))
			st.add_vertex(v[k])
	st.set_smooth_group(0)


static func _tubo(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, lados: int, c: Color) -> void:
	var eje := (b - a).normalized()
	var u := eje.cross(Vector3.FORWARD if absf(eje.y) > 0.9 else Vector3.UP).normalized()
	u = eje.cross(Vector3.RIGHT).normalized() if u.length() < 0.5 else u
	var w := eje.cross(u)
	var alto := maxf(b.y, 0.01)
	for k in lados:
		var a0 := k * TAU / lados
		var a1 := (k + 1) * TAU / lados
		var d0 := u * cos(a0) + w * sin(a0)
		var d1 := u * cos(a1) + w * sin(a1)
		var q := [a + d0 * ra, a + d1 * ra, b + d1 * rb, b + d0 * rb]
		var mn := [a.y / alto * 0.3, a.y / alto * 0.3, 0.6, 0.6]
		for i in [0, 2, 1, 0, 3, 2]:
			st.set_color(Color(c.r, c.g, c.b, pow(mn[i], 2.0)))
			st.add_vertex(q[i])


static func _bola(st: SurfaceTool, centro: Vector3, radio: Vector3, c: Color) -> void:
	var anillos := 5
	var lados := 8
	var punto := func(i: int, k: int) -> Vector3:
		var t := PI * i / anillos
		var a := TAU * k / lados
		return centro + Vector3(sin(t) * cos(a) * radio.x, cos(t) * radio.y, sin(t) * sin(a) * radio.z)
	for i in anillos:
		for k in lados:
			var q: Array = [punto.call(i, k), punto.call(i, k + 1), punto.call(i + 1, k + 1), punto.call(i + 1, k)]
			for j in [0, 1, 2, 0, 2, 3]:
				var v: Vector3 = q[j]
				var tono := 0.85 + 0.3 * clampf((v.y - centro.y) / radio.y * 0.5 + 0.5, 0.0, 1.0)
				st.set_color(Color(c.r * tono, c.g * tono, c.b * tono, 1.0))
				st.add_vertex(v)


## El plano del impostor: 1 × 1, pie en el origen. El shader lo pone de cara a la cámara y lo escala
## con la instancia (ancho en x, alto en y).
func _quad() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var v := [Vector3(-0.5, 0, 0), Vector3(0.5, 0, 0), Vector3(0.5, 1, 0), Vector3(-0.5, 1, 0)]
	var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for k in [0, 2, 1, 0, 3, 2]:
		st.set_uv(uv[k])
		st.set_normal(Vector3.BACK)
		st.add_vertex(v[k])
	var m := st.commit()
	# Gira hacia la cámara y se hunde con la curvatura (5 m a 2,5 km): caja redonda y holgada.
	m.custom_aabb = AABB(Vector3(-0.6, -2.0, -0.6), Vector3(1.2, 3.2, 1.2))
	return m


## El atlas de impostores: una columna por especie, de su imagen o del dibujo provisional.
func _atlas() -> Texture2D:
	var provisional := _atlas_provisional()
	var atlas := Image.create(COLUMNA.x * 4, COLUMNA.y, false, Image.FORMAT_RGBA8)
	for e in 4:
		var img: Image
		if e < impostores.size() and impostores[e] != null:
			img = impostores[e].get_image()
			if img.is_compressed():
				img.decompress()
			img.convert(Image.FORMAT_RGBA8)
		else:
			img = provisional.get_region(Rect2i(e * 64, 0, 64, 128))
		img.resize(COLUMNA.x, COLUMNA.y, Image.INTERPOLATE_LANCZOS)
		atlas.blit_rect(img, Rect2i(Vector2i.ZERO, COLUMNA), Vector2i(e * COLUMNA.x, 0))
	atlas.generate_mipmaps()
	return ImageTexture.create_from_image(atlas)


## Cuatro siluetas de 64 × 128, una por especie, con el mismo color que su marcador.
func _atlas_provisional() -> Image:
	var w := 64
	var hh := 128
	var img := Image.create(w * 4, hh, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for e in 4:
		for y in hh:
			for x in w:
				var u := (x + 0.5) / w - 0.5          # −0,5..0,5 a lo ancho
				var v := 1.0 - (y + 0.5) / hh         # 0 abajo, 1 arriba
				var c := Color(0, 0, 0, 0)
				var tronco := Color(0.36, 0.27, 0.18, 1)
				match e:
					PALMERA:
						if absf(u - v * 0.06) < 0.025 and v < 0.92:
							c = tronco
						var d := Vector2(u - 0.06, (v - 0.9) * 0.6)
						var ang := atan2(d.y, d.x)
						if d.length() < 0.42 * (0.55 + 0.45 * absf(cos(ang * 4.0))) and v > 0.72:
							c = Color(0.20, 0.42, 0.14, 1)
					MANGLE:
						if Vector2(u / 0.48, (v - 0.62) / 0.3).length() < 1.0:
							c = Color(0.16, 0.30, 0.12, 1)
						elif v < 0.4 and fposmod(u * 9.0, 1.0) < 0.15:
							c = tronco
					SELVA:
						if absf(u) < 0.04 and v < 0.6:
							c = tronco
						if Vector2(u / 0.46, (v - 0.72) / 0.27).length() < 1.0 - 0.08 * sin(u * 40.0) * cos(v * 30.0):
							c = Color(0.14, 0.31, 0.10, 1)
					_:
						if Vector2(u / 0.5, (v - 0.45) / 0.45).length() < 1.0 - 0.1 * sin(u * 30.0):
							c = Color(0.25, 0.36, 0.15, 1)
				if c.a > 0.0:
					var tono := 0.8 + 0.3 * v
					img.set_pixel(e * w + x, y, Color(c.r * tono, c.g * tono, c.b * tono, 1))
	return img
