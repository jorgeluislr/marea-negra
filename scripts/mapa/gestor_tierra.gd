class_name GestorTierra
extends Node3D

## Pone y quita el relieve del mundo según dónde está el barco, por celdas de 1 km (`Relieve`).
##
## Dos formas de estar una celda en el mundo:
##
## - **El detalle**, a menos de `distancia_carga`: la malla de 251 × 251 alturas con el LOD que
##   genera Godot, y su colisión. Se construye entera en un HILO de `WorkerThreadPool` —leer el
##   fichero, la malla, el LOD, la forma de colisión— y el principal solo la mete en el árbol.
##   Medido con `tools/coste_relieve.tscn`: ~0,45 s por celda en el hilo y <1 ms en el principal.
## - **La silueta**, hasta `distancia_silueta`: la versión basta (26 × 26, 40 m), sin colisión.
##   Más allá la esconde la curvatura (`Horizonte`): con el planeta de este mundo un cerro de 250 m
##   se ve hasta unos 18 km. Mientras una celda tiene detalle, su silueta no se dibuja.
##
## - **La vegetación**, a menos de `distancia_vegetacion`: las plantas de la celda (`Vegetacion`), que
##   salen de sus alturas en un hilo con los buffers de sus `MultiMesh` ya escritos. El dibujo lo
##   recorta `visibility_range` por parcelas; cargar y soltar por distancia es para la MEMORIA, que en
##   un mapa de 8.000 celdas no da para tenerlas todas.
##
## Entre carga y descarga hay histéresis: un barco en el límite no pide y suelta la celda cada frame.
##
## **Nada pesado en un solo frame.** Las telas `SoftBody3D` se rompen si nacen o se asientan durante
## un tirón (ver `mar.gd`, `MARGEN_ASENTADO`): el gestor no pide nada hasta que las telas están
## asentadas, mete UNA pieza por frame y el índice del relieve se lee también en un hilo.
##
## Origen flotante: el gestor está ANCLADO AL MAPA (grupo `anclado_al_mapa`), así que en un salto
## (`Origen.llevar_a`) se mueve él con todas sus celdas, que van en coordenadas absolutas dentro.

@export var relieve: Relieve
## Las islas del mundo. El gestor no las dibuja (eso es el relieve), pero es quien las tiene a mano:
## `Origen` las busca aquí para resolver `--en "<isla>"`.
@export var archipielago: Archipielago
## Qué crece en cada celda. Sin poner, islas peladas.
@export var vegetacion: Vegetacion
## Los poblados, puertos y fortalezas (`Asentamiento`). Cada uno lo construye un `Poblado` en un hilo y
## lo mete por partes; dentro de su planta no crece vegetación.
@export var asentamientos: Array[Asentamiento] = []
## Material compartido por todo el relieve. El gestor le pone cada frame la curvatura y el nivel del
## agua: uno solo, así que una sola escritura vale para todas las celdas.
@export var material: ShaderMaterial
## A qué distancia del borde de una celda se pide su detalle, en metros.
@export var distancia_carga := 1500.0
## A qué distancia se suelta.
@export var distancia_descarga := 2000.0
## Hasta dónde se ponen siluetas, y desde dónde se quitan.
@export var distancia_silueta := 15000.0
@export var distancia_silueta_quitar := 17000.0
## Hasta dónde se ponen plantas, y desde dónde se quitan. La primera es la de los impostores.
@export var distancia_vegetacion := 2500.0
@export var distancia_vegetacion_quitar := 3000.0
## Hasta dónde se pone un poblado (del foco al borde de su círculo), y desde dónde se quita. A ras de
## agua el horizonte esconde un pueblo de 6 m pasados ~5 km (`Poblado.DISTANCIA_LEJOS`).
@export var distancia_poblado := 6000.0
@export var distancia_poblado_quitar := 7000.0
## Cada cuánto se revisa qué celdas tocan, en segundos. El barco va a 4,5 m/s.
@export var intervalo := 0.25
## Cuántas construcciones a la vez en los hilos: si se piden de golpe todas las siluetas de 15 km a
## la redonda, los hilos se llenan y el detalle cercano llega tarde.
@export var hilos_detalle := 3
@export var hilos_silueta := 6
@export var hilos_vegetacion := 2

## Sobre qué punto se decide. Sin poner, el barco activo; las pruebas y las herramientas ponen aquí
## un marcador para mover el "barco" sin navegar.
var foco: Node3D = null

var _detalle := {}        # Vector2i -> Node3D
var _pedidas := {}        # Vector2i -> bool (sigue haciendo falta)
var _siluetas := {}       # Vector2i -> MeshInstance3D
var _sil_pedidas := {}    # Vector2i -> bool
var _plantas := {}        # Vector2i -> Node3D
var _veg_pedidas := {}    # Vector2i -> bool (sigue haciendo falta)
var _poblados := {}       # índice en `asentamientos` -> Poblado
var _pob_pedidos := {}    # índice -> bool (sigue haciendo falta)
var _circulos: Array[Vector3] = []   # (x, z, radio) absolutos de cada asentamiento
## Celdas de plantas ya soltadas que se van liberando poco a poco: una celda son cientos de nodos (tres
## por especie y parcela de 125 m, más los impostores) y liberarlos de golpe daba un frame de 20 ms.
var _por_liberar: Array[Node] = []
## Muros de agrupaciones por montar, uno por frame: [nodo de la celda, datos de `poblar`].
var _muros_pendientes: Array = []
## Se suma cada vez que cambia el nivel de vegetación: lo que llegue de un hilo con otra generación se
## hizo con la densidad de antes y se tira.
var _veg_gen := 0
## Cuántos nodos de planta se liberan por frame como mucho.
const LIBERAR_POR_FRAME := 48
var _hechas: Array[Dictionary] = []
var _mutex := Mutex.new()
var _tareas: Array[int] = []     # las de WorkerThreadPool aún sin esperar
var _listo := false
var _reloj := 0.0
## Si la última revisión encontró celdas que tocan y no estaban ni puestas ni pedidas.
var _queda := true
var _revisado := false


func _ready() -> void:
	add_to_group("tierra")
	add_to_group("anclado_al_mapa")
	var o := get_node_or_null("/root/Origen")
	if o != null:
		position -= Vector3(o.x, 0.0, o.z)
	if relieve == null:
		push_warning("GestorTierra: sin relieve.")
		return
	if vegetacion != null:
		# El nivel de vegetación lo dice `Ajustes`; aquí no se guarda copia (ver `_al_cambiar_graficos`).
		var a := get_node_or_null("/root/Ajustes")
		if a != null:
			vegetacion.aplicar_calidad(a.parametros_vegetacion())
			a.graficos_cambiados.connect(_al_cambiar_graficos)
		_claros_de_poblados()
		vegetacion.preparar()
		vegetacion.aplicar_a_tierra(material)
	_tareas.append(WorkerThreadPool.add_task(relieve.cargar))
	_a_su_tiempo()


## Antes de irse espera a sus hilos: uno que siga construyendo una celda escribiría en un gestor
## liberado. Pasó al cerrar la batería (`'lado' on a null instance` y un fallo de segmentación).
func _exit_tree() -> void:
	for id in _tareas:
		WorkerThreadPool.wait_for_task_completion(id)
	_tareas.clear()


## Qué se decide desde dónde: el foco puesto o el barco activo.
func foco_actual() -> Node3D:
	if foco != null and is_instance_valid(foco):
		return foco
	return get_tree().get_first_node_in_group("barco_activo") as Node3D


## Todos los puntos alrededor de los que se carga: el foco (o el barco activo) y, si el personaje ha
## bajado del barco —a tierra o al agua—, también él. Con el barco solo, a pie a 2,8 km de la lancha
## fondeada el usuario andaba sobre siluetas, que no tienen colisión, y cayó al agua de debajo
## (26-10-2026, prueba `mapa/a_pie`). El detalle se pone alrededor de los dos: el barco necesita su
## costa para chocar y el personaje su suelo.
func focos() -> Array[Node3D]:
	var r: Array[Node3D] = []
	var f := foco_actual()
	if f == null:
		return r
	r.append(f)
	if f == foco:
		return r
	# El personaje a bordo es hijo del barco; al bajar a tierra o caer al agua deja de serlo (`Barco.
	# hombre_al_agua`). Es el mismo criterio con el que lo guarda `PartidaGuardada`.
	var j = f.get("_jugador")
	if j is Node3D and is_instance_valid(j) and (j as Node3D).is_inside_tree() and (j as Node3D).get_parent() != f:
		r.append(j as Node3D)
	return r


## "fuera", "pidiendo" o "cargada".
func estado_celda(c: Vector2i) -> String:
	if _detalle.has(c):
		return "cargada"
	if _pedidas.has(c):
		return "pidiendo"
	return "fuera"


func nodo_celda(c: Vector2i) -> Node3D:
	return _detalle.get(c)


func silueta_celda(c: Vector2i) -> MeshInstance3D:
	return _siluetas.get(c)


## "fuera", "pidiendo" o "cargada", como `estado_celda` pero de sus plantas.
func estado_vegetacion(c: Vector2i) -> String:
	if _plantas.has(c):
		return "cargada"
	if _veg_pedidas.has(c):
		return "pidiendo"
	return "fuera"


func vegetacion_celda(c: Vector2i) -> Node3D:
	return _plantas.get(c)


func siluetas() -> int:
	return _siluetas.size()


## Si ya está puesto todo lo que toca alrededor del foco —detalle cercano y siluetas— y no queda nada
## pedido ni a medio meter. La pantalla de carga (`Partida`) lo espera para no enseñar el mundo con
## las islas apareciendo una a una.
func al_dia() -> bool:
	if not _listo or relieve == null or not relieve.listo() or not _revisado or _queda:
		return false
	_mutex.lock()
	var hay_hechas := not _hechas.is_empty()
	_mutex.unlock()
	return _pedidas.is_empty() and _sil_pedidas.is_empty() and _veg_pedidas.is_empty() and _pob_pedidos.is_empty() and not hay_hechas


func _process(delta: float) -> void:
	_liberar_poco_a_poco()
	_poner_muros()
	if material != null:
		material.set_shader_parameter("radio_tierra",
			Horizonte.radio_tierra if Horizonte.activa else 1e12)
		material.set_shader_parameter("nivel_agua", Oleaje.nivel)
	if vegetacion != null:
		vegetacion.actualizar(Horizonte.radio_tierra if Horizonte.activa else 1e12,
			Vector2(Viento.direccion.x, Viento.direccion.z) * Viento.fuerza)
	if relieve == null or not _listo or not relieve.listo():
		return
	_recoger()
	_reloj -= delta
	if _reloj > 0.0:
		return
	_reloj = intervalo
	var fs := focos()
	if fs.is_empty():
		return
	# En ABSOLUTO: las celdas lo están, y el barco se recentra cada 2 km.
	var o := get_node_or_null("/root/Origen")
	var puntos := PackedVector2Array()
	for f in fs:
		var g: Vector3 = o.a_global(f.global_position) if o != null else f.global_position
		puntos.append(Vector2(g.x, g.z))
	_revisar(puntos)


## Revisa qué tocan los `puntos` (absolutos): cada celda cuenta por el que tenga más cerca.
func _revisar(puntos: PackedVector2Array) -> void:
	var p := puntos
	# Detalle: lo cercano primero, y como mucho `hilos_detalle` a la vez.
	var cerca := _alrededor(p, distancia_carga, _pedidas, _detalle)
	cerca.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _distancia(a, p) < _distancia(b, p))
	for c in cerca:
		if _pedidas.size() >= hilos_detalle:
			break
		_pedidas[c] = true
		_tareas.append(WorkerThreadPool.add_task(_construir_detalle.bind(c)))
	for c in _detalle.keys():
		if _distancia(c, p) > distancia_descarga:
			_soltar(c)
	for c in _pedidas.keys():
		_pedidas[c] = _distancia(c, p) <= distancia_descarga

	# Siluetas.
	var lejos := _alrededor(p, distancia_silueta, _sil_pedidas, _siluetas)
	lejos.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _distancia(a, p) < _distancia(b, p))
	for c in lejos:
		if _sil_pedidas.size() >= hilos_silueta:
			break
		_sil_pedidas[c] = true
		_tareas.append(WorkerThreadPool.add_task(_construir_silueta.bind(c)))

	# Vegetación.
	var plantas: Array[Vector2i] = []
	if vegetacion != null:
		plantas = _alrededor(p, distancia_vegetacion, _veg_pedidas, _plantas)
		plantas.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _distancia(a, p) < _distancia(b, p))
		for c in plantas:
			if _veg_pedidas.size() >= hilos_vegetacion:
				break
			_veg_pedidas[c] = true
			_tareas.append(WorkerThreadPool.add_task(_construir_vegetacion.bind(c, _veg_gen)))
		for c in _plantas.keys():
			if _distancia(c, p) > distancia_vegetacion_quitar:
				var n: Node3D = _plantas[c]
				_plantas.erase(c)
				# Se deja de dibujar YA y se libera en los frames siguientes (`_liberar_poco_a_poco`).
				n.visible = false
				_por_liberar.append(n)
		for c in _veg_pedidas.keys():
			_veg_pedidas[c] = _distancia(c, p) <= distancia_vegetacion_quitar
	var pob := _revisar_poblados(p)
	_queda = not cerca.is_empty() or not lejos.is_empty() or not plantas.is_empty() or pob
	_revisado = true
	for c in _siluetas.keys():
		if _distancia(c, p) > distancia_silueta_quitar:
			var s: Node = _siluetas[c]
			_siluetas.erase(c)
			s.queue_free()


## Las celdas con relieve a menos de `radio` de alguno de los `puntos` que no están ni en `puestas` ni
## en `pedidas`.
func _alrededor(puntos: PackedVector2Array, radio: float, pedidas: Dictionary, puestas: Dictionary) -> Array[Vector2i]:
	var r: Array[Vector2i] = []
	# Con varios puntos los cuadrados se pisan y una celda saldría dos veces. Con uno no hace falta
	# llevar la cuenta: las siluetas recorren ~960 celdas en cada revisión.
	var varios := puntos.size() > 1
	var vistas := {}
	var n := int(ceil(radio / relieve.celda))
	for q in puntos:
		var c0 := relieve.celda_de(q)
		for dz in range(-n, n + 1):
			for dx in range(-n, n + 1):
				var c := c0 + Vector2i(dx, dz)
				if varios:
					if vistas.has(c):
						continue
					vistas[c] = true
				if relieve.tiene(c) and not puestas.has(c) and not pedidas.has(c) \
						and _distancia(c, puntos) <= radio:
					r.append(c)
	return r


## Distancia en planta del rectángulo de la celda `c` al más cercano de los `puntos`; 0 dentro.
func _distancia(c: Vector2i, puntos: PackedVector2Array) -> float:
	var x0 := c.x * relieve.celda
	var z0 := c.y * relieve.celda
	var mejor := INF
	for p in puntos:
		var dx := maxf(maxf(x0 - p.x, 0.0), p.x - (x0 + relieve.celda))
		var dz := maxf(maxf(z0 - p.y, 0.0), p.y - (z0 + relieve.celda))
		mejor = minf(mejor, Vector2(dx, dz).length())
	return mejor


## Mete en el árbol UNA pieza terminada por frame, el detalle antes que las siluetas.
func _recoger() -> void:
	# Las terminadas se ESPERAN (vuelve en el acto) y se olvidan: Godot pide esperar cada tarea.
	var vivas: Array[int] = []
	for id in _tareas:
		if WorkerThreadPool.is_task_completed(id):
			WorkerThreadPool.wait_for_task_completion(id)
		else:
			vivas.append(id)
	_tareas = vivas
	_mutex.lock()
	if _hechas.is_empty():
		_mutex.unlock()
		return
	var k := 0
	var mejor := 9
	for i in _hechas.size():
		var orden: int = {"detalle": 0, "vegetacion": 1, "poblado": 1}.get(_hechas[i]["tipo"], 2)
		if orden < mejor:
			mejor = orden
			k = i
	var h: Dictionary = _hechas.pop_at(k)
	_mutex.unlock()
	var c: Vector2i = h["c"]
	var esquina := Vector3(c.x * relieve.celda, Oleaje.nivel, c.y * relieve.celda)
	if h["tipo"] == "poblado":
		var i: int = h["i"]
		var sigue_p: bool = _pob_pedidos.get(i, false)
		_pob_pedidos.erase(i)
		if sigue_p:
			var pob := Poblado.new()
			add_child(pob)
			pob.montar(h["plan"])
			_poblados[i] = pob
		return
	if h["tipo"] == "vegetacion":
		var sigue_v: bool = _veg_pedidas.get(c, false)
		_veg_pedidas.erase(c)
		if sigue_v and h["gen"] == _veg_gen:
			_poner_plantas(c, esquina, h["datos"])
	elif h["tipo"] == "detalle":
		var sigue: bool = _pedidas.get(c, false)
		_pedidas.erase(c)
		if not sigue:
			return
		var n := Node3D.new()
		n.name = "Celda_%d_%d" % [c.x, c.y]
		n.position = esquina
		var mi := MeshInstance3D.new()
		mi.mesh = h["malla"]
		mi.material_override = material
		n.add_child(mi)
		# La colisión es la rejilla de alturas tal cual, escalada UNIFORME por el paso (la única
		# escala que admite una forma sin quejarse) y centrada en la celda.
		var cuerpo := StaticBody3D.new()
		cuerpo.collision_layer = 1
		cuerpo.collision_mask = 0
		var cs := CollisionShape3D.new()
		cs.shape = h["forma"]
		cs.scale = Vector3.ONE * relieve.paso
		cs.position = Vector3(relieve.celda * 0.5, 0.0, relieve.celda * 0.5)
		cuerpo.add_child(cs)
		n.add_child(cuerpo)
		add_child(n)
		_detalle[c] = n
		var s: Node3D = _siluetas.get(c)
		if s != null:
			s.visible = false
	else:
		_sil_pedidas.erase(c)
		var s := MeshInstance3D.new()
		s.name = "Silueta_%d_%d" % [c.x, c.y]
		s.mesh = h["malla"]
		s.material_override = material
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.position = esquina
		s.visible = not _detalle.has(c)
		add_child(s)
		_siluetas[c] = s


## Libera como mucho LIBERAR_POR_FRAME nodos de las celdas de plantas soltadas, y la celda cuando se
## queda vacía.
func _liberar_poco_a_poco() -> void:
	var quedan := LIBERAR_POR_FRAME
	while quedan > 0 and not _por_liberar.is_empty():
		var n: Node = _por_liberar[0]
		var hijos := n.get_children()
		if hijos.is_empty():
			_por_liberar.pop_front()
			n.queue_free()
			quedan -= 1
			continue
		for h in hijos.slice(0, quedan):
			n.remove_child(h)
			h.queue_free()
			quedan -= 1


## Mete las plantas de una celda: un nodo por celda con un `MultiMeshInstance3D` por parcela y
## especie (cerca) y uno por parcela de impostores (media distancia). Los buffers vienen hechos del
## hilo: aquí solo se copian.
func _poner_plantas(c: Vector2i, esquina: Vector3, d: Dictionary) -> void:
	var n := Node3D.new()
	n.name = "Plantas_%d_%d" % [c.x, c.y]
	n.position = esquina
	var cerca := vegetacion.distancia_cerca
	var lejos := vegetacion.distancia_impostor
	# Las mallas, en dos tramos que comparten el MISMO MultiMesh (no se duplica memoria): con sombra
	# hasta `distancia_sombra` y sin ella hasta `distancia_cerca`. Con sombra hasta 400 m la vegetación
	# costaba +1,25 ms de GPU vista a 40 m de la orilla.
	#
	# Los nodos solo recortan a lo grueso, por la distancia al centro de su PARCELA, y por eso su tope
	# lleva la media diagonal encima. Quién se dibuja lo decide el shader planta a planta: con el
	# impostor empezando a 200 m por nodo, dentro de una parcela de 500 m cuyo centro quedaba lejos se
	# veían a la vez la malla y la imagen de las mismas plantas (lo vio el usuario el 23-10-2026).
	var sombra := vegetacion.distancia_sombra
	for e in d["cerca"]:
		var mi := _multimesh(vegetacion.malla(e["especie"]), e)
		mi.material_override = vegetacion.material_planta(e["especie"])
		mi.visibility_range_end = sombra + Vegetacion.MEDIA_DIAGONAL
		# Sin sombra (vegetación baja) este tramo no tiene nada que dibujar: solo se queda su MultiMesh.
		if sombra > 0.0:
			n.add_child(mi)
		# De muy cerca, las hojas sueltas: las mismas plantas con otra malla (un MultiMesh propio, que
		# lleva su malla, con el mismo buffer).
		var mh := vegetacion.malla_hojas(e["especie"])
		if mh != null and vegetacion.distancia_hojas > 0.0:
			var hj := _multimesh(mh, e)
			hj.material_override = vegetacion.material_hojas(e["especie"])
			hj.visibility_range_end = vegetacion.distancia_hojas + Vegetacion.MEDIA_DIAGONAL
			# Sin sombra: la da el modelo de ramilletes, más simple, también de cerca (`sombra_cerca`).
			hj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n.add_child(hj)
		var sin := MultiMeshInstance3D.new()
		sin.multimesh = mi.multimesh
		sin.position = mi.position
		sin.material_override = vegetacion.material_planta_lejos(e["especie"])
		sin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sin.visibility_range_begin = maxf(0.0, sombra - Vegetacion.MEDIA_DIAGONAL)
		sin.visibility_range_end = cerca + Vegetacion.MEDIA_DIAGONAL
		n.add_child(sin)
		if sombra <= 0.0:
			mi.free()
	# Los muros de las agrupaciones (el manglar), al frame siguiente y de uno en uno (`_poner_muros`).
	if d.has("muros_forma"):
		_muros_pendientes.append([n, d])
	for e in d["lejos"]:
		var mi := _multimesh(vegetacion.malla_impostor(), e)
		mi.material_override = vegetacion.material_impostor()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = lejos
		mi.visibility_range_end_margin = 100.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		n.add_child(mi)
	add_child(n)
	_plantas[c] = n


## Los muros de la primera celda pendiente que siga en el mundo.
func _poner_muros() -> void:
	while not _muros_pendientes.is_empty():
		var par: Array = _muros_pendientes.pop_front()
		var n: Node3D = par[0]
		if not is_instance_valid(n) or not n.is_inside_tree() or not n.visible:
			continue
		var cuerpo := StaticBody3D.new()
		cuerpo.name = "Muros"
		cuerpo.collision_layer = 1
		cuerpo.collision_mask = 0
		var cs := CollisionShape3D.new()
		cs.shape = (par[1] as Dictionary)["muros_forma"]
		cuerpo.add_child(cs)
		n.add_child(cuerpo)
		return


static func _multimesh(malla: Mesh, e: Dictionary) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = malla
	mm.instance_count = e["n"]
	mm.buffer = e["buffer"]
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.position = e["origen"]
	return mi


## Cambió algún gráfico: si es la vegetación, materiales al día y todas las celdas de plantas otra vez
## (la densidad y los tramos de cada nodo se deciden al ponerlas). Las viejas se van poco a poco.
func _al_cambiar_graficos() -> void:
	if vegetacion == null or not vegetacion.aplicar_calidad(get_node("/root/Ajustes").parametros_vegetacion()):
		return
	vegetacion.aplicar_a_tierra(material)
	_veg_gen += 1
	for c in _plantas:
		var n: Node3D = _plantas[c]
		n.visible = false
		_por_liberar.append(n)
	_plantas.clear()
	_reloj = 0.0


func _soltar(c: Vector2i) -> void:
	var n: Node3D = _detalle[c]
	_detalle.erase(c)
	# La silueta vuelve ANTES de quitar el detalle: si no, habría un frame sin tierra.
	var s: Node3D = _siluetas.get(c)
	if s != null:
		s.visible = true
	remove_child(n)
	n.queue_free()


# ── Poblados ─────────────────────────────────────────────────────────────────────────────────────

## Los claros que dejan los poblados en la vegetación, ANTES de sembrar ninguna celda: el polígono de
## cada planta para `Vegetacion.poblar` y su círculo para la copa lejana de la tierra.
func _claros_de_poblados() -> void:
	_circulos.clear()
	var polis: Array[PackedVector2Array] = []
	var circ := PackedVector4Array()
	for a in asentamientos:
		if a == null or archipielago == null:
			_circulos.append(Vector3(INF, INF, 0.0))
			continue
		var c := a.circulo(archipielago)
		_circulos.append(c)
		polis.append(a.planta(archipielago))
		circ.append(Vector4(c.x, c.y, c.z, 0.0))
	if vegetacion != null:
		vegetacion.poner_claros(polis, circ)


## Pide los poblados que tocan y suelta los que se quedan lejos. Devuelve si quedó alguno por pedir.
func _revisar_poblados(puntos: PackedVector2Array) -> bool:
	var queda := false
	for i in asentamientos.size():
		if i >= _circulos.size() or asentamientos[i] == null:
			continue
		var c := _circulos[i]
		var d := INF
		for q in puntos:
			d = minf(d, q.distance_to(Vector2(c.x, c.y)) - c.z)
		if _poblados.has(i):
			if d > distancia_poblado_quitar:
				(_poblados[i] as Node).queue_free()
				_poblados.erase(i)
		elif _pob_pedidos.has(i):
			_pob_pedidos[i] = d <= distancia_poblado_quitar
		elif d <= distancia_poblado:
			_pob_pedidos[i] = true
			queda = true
			_tareas.append(WorkerThreadPool.add_task(_construir_poblado.bind(i)))
	return queda


func poblado(i: int) -> Poblado:
	return _poblados.get(i)


# ── En los hilos ─────────────────────────────────────────────────────────────────────────────────

func _construir_poblado(i: int) -> void:
	var plan := Poblado.planificar(asentamientos[i], archipielago, relieve)
	_mutex.lock()
	_hechas.append({"tipo": "poblado", "c": Vector2i.ZERO, "i": i, "plan": plan})
	_mutex.unlock()


func _construir_detalle(c: Vector2i) -> void:
	var h := relieve.leer(c)
	var malla := _malla(h, relieve.lado, relieve.paso, true)
	var forma := HeightMapShape3D.new()
	forma.map_width = relieve.lado
	forma.map_depth = relieve.lado
	var datos := PackedFloat32Array()
	datos.resize(h.size())
	for k in h.size():
		datos[k] = h[k] / relieve.paso
	forma.map_data = datos
	_mutex.lock()
	_hechas.append({"tipo": "detalle", "c": c, "malla": malla, "forma": forma})
	_mutex.unlock()


func _construir_vegetacion(c: Vector2i, gen: int) -> void:
	var d := vegetacion.poblar(relieve, c)
	# La forma de los muros de las agrupaciones, también aquí en el hilo (como la forma del terreno en
	# `_construir_detalle`).
	var muros: PackedVector3Array = d.get("muros", PackedVector3Array())
	if not muros.is_empty():
		var forma := ConcavePolygonShape3D.new()
		forma.set_faces(muros)
		forma.backface_collision = true
		d["muros_forma"] = forma
	_mutex.lock()
	_hechas.append({"tipo": "vegetacion", "c": c, "datos": d, "gen": gen})
	_mutex.unlock()


func _construir_silueta(c: Vector2i) -> void:
	var malla := malla_silueta(relieve, c)
	_mutex.lock()
	_hechas.append({"tipo": "silueta", "c": c, "malla": malla})
	_mutex.unlock()


## La silueta de la celda `c`: la rejilla basta (40 m) por dentro y el BORDE a resolución fina (4 m).
##
## Con el borde basto, entre la silueta y la celda vecina con detalle se abría una grieta por la que se
## veía el mar: la silueta corta en línea recta lo que el detalle sigue cada 4 m. Medido el 26-10-2026
## (`tools/costuras_tierra.tscn`, prueba `mapa/costuras`): 12,7 m en la arena baja de la partida del
## usuario y hasta 172 m en el Caribe, así que un faldón no lo tapaba. Con el borde fino las dos casan
## exactas: el generador comparte la fila con la vecina y los LOD del detalle la conservan entera.
##
## Entre el borde fino (251 vértices por lado) y la primera fila interior basta (24) va una cremallera de
## triángulos; las cuatro se tocan en las diagonales de las esquinas.
static func malla_silueta(rel: Relieve, c: Vector2i) -> ArrayMesh:
	var hb := rel.leer_basto(c)
	var bordes := rel.leer_bordes(c)
	var nb := rel.lado_basto
	var pb := rel.paso * rel.basto
	var nf := rel.lado
	var pf := rel.paso
	var largo := (nf - 1) * pf
	var verts := PackedVector3Array()
	# Interior basto: i, j de 1 a nb − 2.
	var ni := nb - 2
	for j in range(1, nb - 1):
		for i in range(1, nb - 1):
			verts.append(Vector3(i * pb, hb[j * nb + i], j * pb))
	var dentro := func(i: int, j: int) -> int: return (j - 1) * ni + (i - 1)
	# Borde fino: N y S enteros (con las cuatro esquinas), O y E sin las esquinas.
	var base := verts.size()
	for t in nf:
		verts.append(Vector3(t * pf, bordes["N"][t], 0.0))
	for t in nf:
		verts.append(Vector3(t * pf, bordes["S"][t], largo))
	for t in range(1, nf - 1):
		verts.append(Vector3(0.0, bordes["O"][t], t * pf))
	for t in range(1, nf - 1):
		verts.append(Vector3(largo, bordes["E"][t], t * pf))
	var fino := func(s: String, t: int) -> int:
		match s:
			"N": return base + t
			"S": return base + nf + t
			"O":
				if t == 0: return base
				if t == nf - 1: return base + nf
				return base + 2 * nf + t - 1
			_:
				if t == 0: return base + nf - 1
				if t == nf - 1: return base + 2 * nf - 1
				return base + 2 * nf + (nf - 2) + t - 1
	# Un Array y no un PackedInt32Array: la lambda copiaría el empaquetado y no se vería lo añadido.
	var tris: Array[int] = []
	var tri := func(a: int, b: int, d: int) -> void:
		# Godot dibuja la cara cuyo (B−A)×(C−A) apunta EN CONTRA de la cámara: aquí hacia abajo, para
		# verla desde arriba (memoria caras-de-malla-en-godot).
		var n := (verts[b] - verts[a]).cross(verts[d] - verts[a])
		if n.y > 0.0:
			tris.append_array([a, d, b])
		else:
			tris.append_array([a, b, d])
	for j in range(1, nb - 2):
		for i in range(1, nb - 2):
			var a: int = dentro.call(i, j)
			tri.call(a, a + 1, a + ni)
			tri.call(a + 1, a + ni + 1, a + ni)
	# Cremallera de cada lado: abajo el borde fino, arriba la fila (o columna) interior que le toca. Avanza
	# por el que tenga el siguiente vértice más atrás a lo largo del lado.
	for s in ["N", "S", "O", "E"]:
		var arriba: Array[int] = []
		for k in range(1, nb - 1):
			match s:
				"N": arriba.append(dentro.call(k, 1))
				"S": arriba.append(dentro.call(k, nb - 2))
				"O": arriba.append(dentro.call(1, k))
				_: arriba.append(dentro.call(nb - 2, k))
		var a := 0
		var k := 0
		while a < nf - 1 or k < arriba.size() - 1:
			var por_abajo := k == arriba.size() - 1 or (a < nf - 1 and (a + 1) * pf <= (k + 2) * pb)
			if por_abajo:
				tri.call(fino.call(s, a), fino.call(s, a + 1), arriba[k])
				a += 1
			else:
				tri.call(fino.call(s, a), arriba[k + 1], arriba[k])
				k += 1
	var indices := PackedInt32Array(tris)
	# Normales por caras, ponderadas por área.
	var normales := PackedVector3Array()
	normales.resize(verts.size())
	for q in range(0, indices.size(), 3):
		var n := -(verts[indices[q + 1]] - verts[indices[q]]).cross(verts[indices[q + 2]] - verts[indices[q]])
		for e in 3:
			normales[indices[q + e]] += n
	for v in normales.size():
		normales[v] = normales[v].normalized()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normales
	arr[Mesh.ARRAY_INDEX] = indices
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## Malla de una rejilla de alturas cuadrada de `lado` × `lado` con `paso` metros entre ellas.
static func _malla(h: PackedFloat32Array, lado: int, paso: float, con_lod: bool) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normales := PackedVector3Array()
	verts.resize(lado * lado)
	normales.resize(lado * lado)
	for j in lado:
		for i in lado:
			var k := j * lado + i
			verts[k] = Vector3(i * paso, h[k], j * paso)
			var hx := h[j * lado + mini(i + 1, lado - 1)] - h[j * lado + maxi(i - 1, 0)]
			var hz := h[mini(j + 1, lado - 1) * lado + i] - h[maxi(j - 1, 0) * lado + i]
			normales[k] = Vector3(-hx, 2.0 * paso, -hz).normalized()
	var indices := PackedInt32Array()
	for j in lado - 1:
		for i in lado - 1:
			var a := j * lado + i
			# Godot dibuja la cara cuyo (B−A)×(C−A) apunta EN CONTRA de la cámara: aquí hacia abajo,
			# así que se ve desde arriba. Ver la memoria caras-de-malla-en-godot.
			indices.append_array([a, a + 1, a + lado, a + 1, a + lado + 1, a + lado])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normales
	arr[Mesh.ARRAY_INDEX] = indices
	if not con_lod:
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return m
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
	im.generate_lods(25.0, 60.0, [])
	return im.get_mesh()


## No pide nada hasta que las telas del barco están montadas y asentadas: mismo criterio y mismo
## margen que `mar.gd` (`_a_su_tiempo`, `MARGEN_ASENTADO`), por la misma razón.
func _a_su_tiempo() -> void:
	var t := 0.0
	while t < 1.5:
		await get_tree().process_frame
		t += get_process_delta_time()
		var b := get_tree().get_first_node_in_group("barco_activo")
		if b == null:
			continue
		var faltan := false
		for h in b.get_children():
			if h.has_method("datos_depuracion") and (h.datos_depuracion() as Dictionary).is_empty():
				faltan = true
		if not faltan:
			await get_tree().create_timer(2.5).timeout
			break
	_listo = true
