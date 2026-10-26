extends Node
## Qué hay en los fotogramas lentos al cargar una partida guardada NADANDO.
##
## `tools/guardado_ida_vuelta.tscn` vio, solo en el modo nadando, un fotograma de ~60 ms a ~4,6 s de
## soltar el barco (2 de 7 ciclos). Esto repite el ciclo —partida nueva, al agua, guardar, cargar— y
## anota cada fotograma durante `SEGUNDOS` en dos tramos: nadando en la partida nueva (sin cargar
## nada) y nadando tras cargar. De cada fotograma lento dice: pared, GPU, CPU de render, scripts,
## física, compilaciones de pipeline (shaders) y qué metió o quitó el gestor de tierra.
##
##     godot --path . --max-fps 120 tools/tiron_carga.tscn [-- ciclos=4 modo=nadando|timon]
##
## Las partidas van a `user://partidas_prueba/` y se borran al acabar.

const SITIO := "18.05,-64.80"
const SEGUNDOS := 8.0
const LENTO_MS := 25.0
const CARPETA_PRUEBA := "user://partidas_prueba/"
const PIPELINES := ["PIPELINE_COMPILATIONS_CANVAS", "PIPELINE_COMPILATIONS_MESH",
	"PIPELINE_COMPILATIONS_SURFACE", "PIPELINE_COMPILATIONS_DRAW", "PIPELINE_COMPILATIONS_SPECIALIZATION"]


func _ready() -> void:
	var c := Conductor.new()
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("ciclos="):
			c.ciclos = s.substr(7).to_int()
		elif s.begins_with("modo="):
			c.modo = s.substr(5)
	get_tree().root.add_child.call_deferred(c)


class Conductor extends Node:
	var ciclos := 4
	var modo := "nadando"
	var _vp: RID
	var _monitores := {}

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().create_timer(300.0 * ciclos, true, false, true).timeout.connect(func():
			push_error("tiron_carga: se acabó el tiempo"); get_tree().quit(1))
		PartidaGuardada.carpeta = CARPETA_PRUEBA
		for n in PIPELINES:
			if ClassDB.class_has_integer_constant("Performance", n):
				_monitores[n] = ClassDB.class_get_integer_constant("Performance", n)
		print("tiron_carga: %d ciclos, modo %s; monitores de pipeline: %s" % [ciclos, modo, _monitores.keys()])
		var lentos := {"nueva": [], "cargada": []}
		var cuenta := {"nueva": 0, "cargada": 0}
		for ciclo in ciclos:
			Partida.nueva_partida()
			await _esperar_carga()
			var b := _barco()
			await _preparar(b)
			var f1 := await _registrar(ciclo, "nueva", null)
			cuenta["nueva"] += f1.size()
			lentos["nueva"].append_array(f1.filter(func(f): return f.dt > LENTO_MS))
			Partida.guardar("1")
			var g_vieja := get_tree().get_first_node_in_group("guardado")
			Partida.cargar("1")
			# Esperar al `Guardado` de la escena NUEVA y a que suelte el barco.
			var g: Node = null
			while g == null or g == g_vieja or not is_instance_valid(g):
				await get_tree().process_frame
				g = get_tree().get_first_node_in_group("guardado")
			await g.partida_repuesta
			var f2 := await _registrar(ciclo, "cargada", null)
			cuenta["cargada"] += f2.size()
			lentos["cargada"].append_array(f2.filter(func(f): return f.dt > LENTO_MS))
			print("ciclo %d: lentos nueva %d, cargada %d" % [ciclo + 1,
				f1.filter(func(f): return f.dt > LENTO_MS).size(),
				f2.filter(func(f): return f.dt > LENTO_MS).size()])
		for tramo in ["nueva", "cargada"]:
			print("─── %s: %d fotogramas, %d por encima de %.0f ms ───" % [tramo, cuenta[tramo],
				lentos[tramo].size(), LENTO_MS])
			for f in lentos[tramo]:
				print("  ciclo %d a %5.2f s: %5.1f ms | GPU %4.1f, CPU render %4.1f, scripts %4.1f, física %4.1f | pipelines +%d %s | tierra: %s | nodos %+d"
					% [f.ciclo + 1, f.t, f.dt, f.gpu, f.cpu_r, f.scripts, f.fisica, f.pipes,
					f.pipes_que, f.tierra, f.nodos])
		_borrar()
		get_tree().quit()

	## Un registro por fotograma durante `SEGUNDOS`.
	func _registrar(ciclo: int, tramo: String, _x) -> Array:
		_vp = get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(_vp, true)
		var g := get_tree().get_first_node_in_group("tierra") as GestorTierra
		var antes := _tierra(g)
		var pipes0 := _pipes()
		var nodos0 := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		var r := []
		var u := Time.get_ticks_usec()
		var u0 := u
		while Time.get_ticks_usec() - u0 < int(SEGUNDOS * 1e6):
			await get_tree().process_frame
			var u1 := Time.get_ticks_usec()
			var ahora := _tierra(g)
			var pipes := _pipes()
			var nodos := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
			var que := []
			for k in ahora:
				if ahora[k] != antes[k]:
					que.append("%s %+d" % [k, ahora[k] - antes[k]])
			var pq := []
			var suma := 0
			for k in pipes:
				var d: int = pipes[k] - pipes0[k]
				if d != 0:
					pq.append("%s %+d" % [String(k).replace("PIPELINE_COMPILATIONS_", ""), d])
					suma += d
			r.append({"ciclo": ciclo, "tramo": tramo, "t": float(u1 - u0) / 1e6, "dt": float(u1 - u) / 1000.0,
				"gpu": RenderingServer.viewport_get_measured_render_time_gpu(_vp),
				"cpu_r": RenderingServer.viewport_get_measured_render_time_cpu(_vp),
				"scripts": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				"fisica": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				"pipes": suma, "pipes_que": ", ".join(pq),
				"tierra": "nada" if que.is_empty() else ", ".join(que), "nodos": nodos - nodos0})
			antes = ahora
			pipes0 = pipes
			nodos0 = nodos
			u = u1
		return r

	func _pipes() -> Dictionary:
		var d := {}
		for n in _monitores:
			d[n] = int(Performance.get_monitor(_monitores[n]))
		return d

	func _tierra(g: GestorTierra) -> Dictionary:
		if g == null:
			return {}
		return {"detalle": (g.get("_detalle") as Dictionary).size(),
			"plantas": (g.get("_plantas") as Dictionary).size(), "siluetas": g.siluetas(),
			"liberar": (g.get("_por_liberar") as Array).size()}

	func _preparar(b: Barco) -> void:
		var tierra := get_tree().get_first_node_in_group("tierra")
		Origen.llevar_a(Origen.destino_de(PackedStringArray(["--en", SITIO]), tierra.get("archipielago")))
		while not tierra.al_dia():
			await get_tree().process_frame
		var w: Vector3 = Viento.direccion
		var proa := Vector3(-w.z, 0.0, w.x).normalized()
		b.rotation.y = atan2(-proa.x, -proa.z)
		b.set_ancla(false)
		await get_tree().create_timer(6.0).timeout
		if modo == "nadando":
			b.alternar_modo()
			await get_tree().create_timer(1.0).timeout
			var j := b.get("_jugador") as Node3D
			b.hombre_al_agua(j)
			j.global_position = b.global_position + b.global_transform.basis.x * 9.0
		await get_tree().create_timer(3.0).timeout

	func _barco() -> Barco:
		return get_tree().get_first_node_in_group("barco_activo") as Barco

	func _esperar_carga() -> void:
		var t0 := Time.get_ticks_msec()
		while not Partida.cargando() and Time.get_ticks_msec() - t0 < 3000:
			await get_tree().process_frame
		while Partida.cargando():
			await get_tree().process_frame
		await get_tree().create_timer(0.5).timeout

	func _borrar() -> void:
		var abs := ProjectSettings.globalize_path(CARPETA_PRUEBA)
		var d := DirAccess.open(abs)
		if d == null:
			return
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(abs)
