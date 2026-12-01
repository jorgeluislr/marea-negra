extends Node

## Carga una partida guardada A PIE y hace andar al personaje por la tierra con sus teclas, contando
## las veces que se cuela por el suelo. Es el síntoma que vio el usuario en Cuba: grietas en la arena
## baja y una caída a través de la tierra hasta el agua.
##
##     godot --path . --max-fps 60 tools/caer_por_tierra.tscn -- [partida=<ruta.json>] [fotos=<etiqueta>]
##
## Sin `partida`, la más reciente de `user://partidas/`. La partida se COPIA a `user://partidas_prueba/`
## (que se borra al acabar) y se carga desde el menú como lo haría el jugador. Mide:
##
## - al cargar: en qué celda cae el personaje, si esa celda y sus vecinas tienen el DETALLE cargado
##   (es lo que lleva la colisión) o solo la silueta, a cuánto está el barco y si hay suelo debajo;
## - con `fotos`, la vista del propio personaje a `fuentes/fotos_costuras/<etiqueta>.png`;
## - andando: lo deja de pie sobre el suelo donde estaba y lo hace correr ocho tramos (W + Mayúscula,
##   girando 45° entre tramo y tramo), alejándose del barco. Una CAÍDA es quedarse con el centro de la
##   cápsula por debajo del suelo que se dibuja (más de `HUNDIDO` m) donde el suelo está sobre el agua.
##
## Devuelve 1 si hubo alguna caída o el personaje acabó sin suelo bajo los pies.

const MENU := "res://scenes/ui/menu_principal.tscn"
const GUARDADA := "res://scripts/mundo/partida_guardada.gd"
const CARPETA_PRUEBA := "user://partidas_prueba/"
## Lo que el centro de la cápsula puede quedar bajo el suelo antes de contarlo como caída. De pie
## queda 0,9 m POR ENCIMA; en una ladera un poco menos.
const HUNDIDO := 0.3
const TRAMOS := 8
const SEGUNDOS_TRAMO := 25.0


func _ready() -> void:
	var c := Conductor.new()
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("partida="):
			c.archivo = s.substr(8)
		elif s.begins_with("fotos="):
			c.fotos = s.substr(6)
	get_tree().root.add_child.call_deferred(c)


class Conductor extends Node:
	var archivo := ""
	var fotos := ""
	var fallos := 0
	var _guardada: Script

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().create_timer(600.0, true, false, true).timeout.connect(func():
			push_error("caer_por_tierra: se acabó el tiempo"); get_tree().quit(1))
		if archivo == "":
			archivo = _mas_reciente("user://partidas/")
		var texto := FileAccess.get_file_as_string(archivo)
		if not _ver(texto != "", "se lee %s" % archivo):
			_terminar()
			return
		_guardada = load(GUARDADA)
		_guardada.set("carpeta", CARPETA_PRUEBA)
		_borrar_carpeta()
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CARPETA_PRUEBA))
		var f := FileAccess.open(CARPETA_PRUEBA + "1.json", FileAccess.WRITE)
		f.store_string(texto)
		f.close()
		get_tree().change_scene_to_file(MENU)
		await _esperar(1.0)
		await _tecla(KEY_CTRL)
		await _esperar(2.5)
		if await _clic_en(get_tree().current_scene, "Navegar") \
				and await _clic_en(get_tree().current_scene, "CargarPartida") \
				and await _clic_en(get_tree().current_scene, "Ranura_1") \
				and await _esperar_carga():
			await _medir()
		_borrar_carpeta()
		_terminar()

	func _medir() -> void:
		var b := get_tree().get_first_node_in_group("barco_activo") as Node3D
		var j := b.get("_jugador") as CharacterBody3D if b != null else null
		if not _ver(j != null and is_instance_valid(j), "el personaje está fuera del barco al cargar"):
			return
		var g := get_tree().get_first_node_in_group("tierra")
		var rel: Relieve = g.get("relieve")
		# Que el gestor ponga lo que vaya a poner.
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 20000 and not g.al_dia():
			await get_tree().process_frame
		await _esperar(1.0)
		var p := Origen.a_global(j.global_position)
		var c := rel.celda_de(Vector2(p.x, p.z))
		var estados := ""
		for dz in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				var v: Vector2i = c + Vector2i(dx, dz)
				estados += " %s:%s" % [v, g.estado_celda(v) if rel.tiene(v) else "sin datos"]
		var suelo := rel.altura_en(Vector2(p.x, p.z))
		print("AL CARGAR: personaje en (%.2f, %.2f) absoluto, y = %.2f, suelo %.2f, %s; barco a %.0f m" % [
			p.x, p.z, j.global_position.y, suelo, "nadando" if j.call("nadando") else "de pie",
			j.global_position.distance_to(b.global_position)])
		print("  celdas alrededor:%s" % estados)
		print("  el foco del gestor es %s" % (g.call("foco_actual") as Node).name)
		_ver(g.estado_celda(c) == "cargada", "la celda del personaje tiene el detalle (y su colisión)",
			g.estado_celda(c))
		if fotos != "":
			await _foto(fotos)
		await _andar(j, g, rel)

	## Lo pone de pie donde estaba y lo hace correr con sus teclas.
	func _andar(j: CharacterBody3D, g: Node, rel: Relieve) -> void:
		var p := Origen.a_global(j.global_position)
		j.global_position.y = Oleaje.nivel + rel.altura_en(Vector2(p.x, p.z)) + 1.0
		j.velocity = Vector3.ZERO
		await get_tree().physics_frame
		var caidas := 0
		var primera := ""
		var sin_detalle := 0
		var pasos := 0
		var hundido := false
		var recorrido := 0.0
		var ant := j.global_position
		for tramo in TRAMOS:
			j.rotate_y(deg_to_rad(45.0))
			_pulsar(KEY_SHIFT, true)
			_pulsar(KEY_W, true)
			var t := 0.0
			while t < SEGUNDOS_TRAMO:
				await get_tree().physics_frame
				t += get_physics_process_delta_time()
				pasos += 1
				var q := Origen.a_global(j.global_position)
				var s := rel.altura_en(Vector2(q.x, q.z)) + Oleaje.nivel
				recorrido += Vector2(j.global_position.x - ant.x, j.global_position.z - ant.z).length()
				ant = j.global_position
				if g.estado_celda(rel.celda_de(Vector2(q.x, q.z))) != "cargada":
					sin_detalle += 1
				var bajo := s > Oleaje.nivel + 0.3 and j.global_position.y < s - HUNDIDO
				if bajo and not hundido:
					caidas += 1
					if primera == "":
						primera = "tramo %d a %.1f s, (%.1f, %.1f) absoluto, celda %s (%s), suelo %.2f, y %.2f" % [
							tramo, t, q.x, q.z, rel.celda_de(Vector2(q.x, q.z)),
							g.estado_celda(rel.celda_de(Vector2(q.x, q.z))), s, j.global_position.y]
				hundido = bajo
			_pulsar(KEY_W, false)
			_pulsar(KEY_SHIFT, false)
			# Si se coló, se le vuelve a poner encima para que el resto del recorrido siga contando.
			if hundido:
				var q := Origen.a_global(j.global_position)
				j.global_position.y = Oleaje.nivel + rel.altura_en(Vector2(q.x, q.z)) + 1.0
				j.velocity = Vector3.ZERO
				hundido = false
			await get_tree().physics_frame
		print("ANDANDO: %d pasos de física, %.0f m recorridos; %d pasos sobre celdas sin detalle" % [
			pasos, recorrido, sin_detalle])
		_ver(caidas == 0, "el personaje no se cuela por el suelo", "%d caídas%s" % [caidas,
			"" if primera == "" else "; la primera: " + primera])

	func _foto(etiqueta: String) -> void:
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var carpeta := ProjectSettings.globalize_path("res://fuentes/fotos_costuras")
		DirAccess.make_dir_recursive_absolute(carpeta)
		img.save_png(carpeta + "/%s.png" % etiqueta)
		print("  foto: %s/%s.png" % [carpeta, etiqueta])

	# ── Utilidades (como en `guardado_ida_vuelta`) ──────────────────────────────

	func _mas_reciente(carpeta: String) -> String:
		var mejor := ""
		var t := -1
		for f in DirAccess.get_files_at(carpeta):
			if f.ends_with(".json") and FileAccess.get_modified_time(carpeta + f) > t:
				t = FileAccess.get_modified_time(carpeta + f)
				mejor = carpeta + f
		return mejor

	func _esperar_carga() -> bool:
		var carga := Partida.find_child("PantallaCarga", true, false) as Control
		var t0 := Time.get_ticks_msec()
		while not carga.visible and Time.get_ticks_msec() - t0 < 3000:
			await get_tree().process_frame
		while carga.visible and Time.get_ticks_msec() - t0 < 60000:
			await get_tree().process_frame
		return _ver(not carga.visible, "la partida carga (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))

	func _clic_en(raiz: Node, nombre: String) -> bool:
		var c: Control = null
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 3000:
			c = raiz.find_child(nombre, true, false) as Control
			if c != null and c.is_visible_in_tree():
				break
			await get_tree().process_frame
		if not _ver(c != null and c.is_visible_in_tree(), "se ve el botón %s" % nombre):
			return false
		await get_tree().process_frame
		await get_tree().process_frame
		var p := c.get_global_rect().get_center()
		for pulsado in [true, false]:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = pulsado
			e.position = p
			e.global_position = p
			Input.parse_input_event(e)
			await get_tree().process_frame
		await _esperar(0.3)
		return true

	func _pulsar(k: int, pulsada: bool) -> void:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = pulsada
		Input.parse_input_event(e)

	func _tecla(k: int) -> void:
		for pulsada in [true, false]:
			_pulsar(k, pulsada)
			await get_tree().process_frame
		await _esperar(0.3)

	func _esperar(s: float) -> void:
		await get_tree().create_timer(s, true, false, true).timeout

	func _ver(si: bool, que: String, detalle := "") -> bool:
		print("%s %s%s" % ["OK   " if si else "FALLO", que, "" if detalle == "" else "  (%s)" % detalle])
		if not si:
			fallos += 1
		return si

	func _terminar() -> void:
		print("CAER POR TIERRA: %s" % ("sin caídas" if fallos == 0 else "%d fallos" % fallos))
		get_tree().quit(1 if fallos > 0 else 0)

	func _borrar_carpeta() -> void:
		var abs := ProjectSettings.globalize_path(CARPETA_PRUEBA)
		var d := DirAccess.open(abs)
		if d == null:
			return
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(abs)
