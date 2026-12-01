extends Node
## Cuánto cuesta el barco del jugador fondeado con el jugador lejos, a pie o nadando, y de qué.
##
##     godot --path . --max-fps 150 --windowed tools/barco_dormido.tscn [-- distancia=4000]
##
## La balandra al ancla en la salida y el personaje a `distancia` metros (4 km por defecto, lo que
## midió la sesión de cortes en el terreno a pie en Cuba). Mide el tiempo de FÍSICA por paso con su
## propio reloj de pared y lo desglosa apagando las partes una detrás de otra, de lo más fino a lo
## más grueso: el guion de las telas, sus áreas de viento, su solver, la flotación, las averías, las
## colisiones del barco y, al final, el barco entero.
##
## **El reloj.** `Performance.TIME_PHYSICS_PROCESS` es el PEOR paso del último segundo, no la media
## (Godot lo publica una vez por segundo con el máximo), así que no sirve para repartir. Aquí cada
## paso se cronometra desde la señal `physics_frame` —lo primero que emite el árbol en el paso— hasta
## el siguiente `physics_frame` o el `process_frame` del frame, lo que llegue antes: eso abarca los
## `_physics_process` de todos y el paso del servidor (`PhysicsServer3D.step`), que va detrás. El
## guion solo (sin el servidor) se lee de un nodo con la última prioridad de física.
##
## Imprime solo al final: cada `print` cuesta 15-45 ms aquí (memoria consola-cuesta-frames).

const SEGUNDOS := 5.0

var _lineas: PackedStringArray = []
var _crono: Crono


class Crono extends Node:
	var pasos: PackedFloat32Array = []
	var guion: PackedFloat32Array = []
	var _t0 := 0
	var _abierto := false

	func _ready() -> void:
		process_physics_priority = 1 << 30
		get_tree().physics_frame.connect(_empieza)
		get_tree().process_frame.connect(_acaba)

	func _empieza() -> void:
		var ahora := Time.get_ticks_usec()
		if _abierto:
			pasos.append((ahora - _t0) / 1000.0)
		_t0 = ahora
		_abierto = true

	func _physics_process(_d: float) -> void:
		guion.append((Time.get_ticks_usec() - _t0) / 1000.0)

	func _acaba() -> void:
		if _abierto:
			pasos.append((Time.get_ticks_usec() - _t0) / 1000.0)
			_abierto = false

	func vaciar() -> void:
		pasos.clear()
		guion.clear()


func _ready() -> void:
	get_tree().create_timer(600.0).timeout.connect(func():
		push_error("barco_dormido: se acabó el tiempo"); get_tree().quit(1))
	var distancia := 4000.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("distancia="):
			distancia = float(a.substr(10))
	add_child((load("res://scenes/world/main_world.tscn") as PackedScene).instantiate())
	_crono = Crono.new()
	add_child(_crono)
	await get_tree().create_timer(8.0).timeout
	var b := get_tree().get_first_node_in_group("barco_activo") as Barco
	b.set_ancla(true)
	b.alternar_modo()
	for i in 30:
		await get_tree().physics_frame
	var j := b.get("_jugador") as CharacterBody3D
	b.hombre_al_agua(j)
	j.set_physics_process(false)
	j.global_position = b.global_position + Vector3(distancia, 2.0, 0.0)
	j.velocity = Vector3.ZERO
	# Que se asiente todo: la tierra alrededor del personaje, el disco fino del mar, las telas.
	await get_tree().create_timer(20.0).timeout
	_t("─── Balandra al ancla, el personaje a %.0f m ───" % j.global_position.distance_to(b.global_position))
	_t("  ms por paso de física: media | p50 | p95 | solo guiones (media)   → lo que cuesta lo quitado")

	var telas: Array[TelaFisica] = []
	for h in b.get_children():
		if h is TelaFisica and h.get("_cuerpo") != null:
			telas.append(h)
	var prev := await _medir("todo")
	prev = await _quitar("sin el guion de las telas", prev, func():
		for t in telas:
			t.set_physics_process(false))
	prev = await _quitar("sin sus áreas de viento", prev, func():
		for t in telas:
			var ar := t.get("_area") as Area3D
			ar.get_parent().remove_child(ar))
	prev = await _quitar("sin su solver (fuera del espacio)", prev, func():
		for t in telas:
			PhysicsServer3D.soft_body_set_space(t.get("_rid"), RID()))
	prev = await _quitar("sin la flotación (Barco._physics_process)", prev, func():
		b.set_physics_process(false))
	prev = await _quitar("sin averías", prev, func():
		var av := b.get_node_or_null("Averias")
		if av != null:
			av.set_physics_process(false))
	prev = await _quitar("sin colisiones (cuerpos estáticos del barco)", prev, func():
		for n in b.find_children("*", "CollisionObject3D", true, false):
			if n == b:
				continue
			if n is PhysicsBody3D:
				PhysicsServer3D.body_set_space((n as CollisionObject3D).get_rid(), RID())
			else:
				PhysicsServer3D.area_set_space((n as CollisionObject3D).get_rid(), RID()))
	prev = await _quitar("sin el barco (fuera del árbol)", prev, func():
		b.get_parent().remove_child(b))
	print("\n".join(_lineas))
	get_tree().quit()


func _quitar(que: String, prev: Dictionary, accion: Callable) -> Dictionary:
	accion.call()
	var r := await _medir(que)
	_t("      → %+.3f ms por paso, %+.3f de guion" % [prev.media - r.media, prev.guion - r.guion])
	return r


func _medir(que: String) -> Dictionary:
	await get_tree().create_timer(1.0).timeout
	_crono.vaciar()
	await get_tree().create_timer(SEGUNDOS).timeout
	var p := _crono.pasos.duplicate()
	p.sort()
	var r := {
		"media": _media(_crono.pasos),
		"p50": p[p.size() / 2] if p.size() > 0 else 0.0,
		"p95": p[int(p.size() * 0.95)] if p.size() > 0 else 0.0,
		"guion": _media(_crono.guion),
	}
	_t("  %-44s %6.3f | %6.3f | %6.3f | %6.3f   (%d pasos)" % [que, r.media, r.p50, r.p95, r.guion, p.size()])
	return r


func _media(a: PackedFloat32Array) -> float:
	var s := 0.0
	for x in a:
		s += x
	return s / maxf(a.size(), 1)


func _t(s: String) -> void:
	_lineas.append(s)
