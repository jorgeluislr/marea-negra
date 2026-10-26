extends Node

## Prueba de IDA Y VUELTA del guardado de «Navegar el Caribe», cambiando de escena de verdad:
## partida nueva, se lleva el barco a un estado conocido, se guarda desde la pausa (Esc → Guardar
## partida → Ranura 1), se vuelve al menú, se carga desde el submenú de Navegar (Cargar partida →
## Ranura 1) y se compara campo a campo con lo que había al guardar.
##
##     godot --path . --max-fps 120 tools/guardado_ida_vuelta.tscn                 # los cuatro modos
##     godot --path . --max-fps 120 tools/guardado_ida_vuelta.tscn -- jarcia nadando
##
## Un modo por sitio donde puede estar el jugador al guardar: `timon`, `cubierta`, `nadando` y
## `jarcia`. Además de los campos, mide lo delicado de cargar:
##
## - que las telas nazcan sin aristas abiertas (los mismos topes que `tela/nacimiento`);
## - que no haya tirones en los 5 s siguientes a quitarse la pantalla de carga;
## - que el casco se pose en la ola sin salto (al soltarlo, contra el resto de la misma ventana).
##
## Las partidas van a `user://partidas_prueba/` y se borran al acabar: no toca las del jugador.
## Devuelve 1 si algo falla. Quien maneja va colgado de la raíz, que sobrevive al cambio de escena.
##
## A `PartidaGuardada`, `Partida` y el submenú se les llama por ruta y por nombre, sin `class_name`,
## para que lo que falte salga como FALLO y no como un error de parseo que deja la ventana abierta.

const MENU := "res://scenes/ui/menu_principal.tscn"
const NAVEGAR := "res://scenes/world/main_world.tscn"
const GUARDADA := "res://scripts/mundo/partida_guardada.gd"
const CARPETA_PRUEBA := "user://partidas_prueba/"
const MODOS := ["timon", "cubierta", "nadando", "jarcia"]
## Mar abierto entre Saint Thomas y Saint Croix (latitud, longitud): fondo de cientos de metros y la
## costa a más de 10 km, para navegar sin encallar mientras se prepara el estado.
const SITIO := "18.05,-64.80"

## Tolerancias de la comparación.
const TOL_POSICION := 0.05      ## m, en planta y en absoluto
const TOL_RUMBO := 0.1          ## grados
const TOL_VELOCIDAD := 0.01     ## m/s
const TOL_FECHA := 1.0 / 1440.0 ## días de juego: un minuto
const TOL_JUGADOR := 0.05       ## m


func _ready() -> void:
	var modos: Array = []
	var archivo := ""
	for a in OS.get_cmdline_user_args():
		if String(a) in MODOS:
			modos.append(String(a))
		elif String(a).begins_with("archivo="):
			archivo = String(a).substr(8)
	if modos.is_empty():
		modos = MODOS.duplicate()
	var c := Conductor.new()
	c.modos = modos
	c.archivo = archivo
	get_tree().root.add_child.call_deferred(c)


class Conductor extends Node:
	var modos: Array = []
	## Con `-- archivo=<ruta de una partida .json>`: no prepara nada, carga ESA partida desde el menú
	## e iza lo que venga arriado. Para reproducir una partida concreta del jugador.
	var archivo := ""
	var fallos := 0
	var _guardada: Script

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().create_timer(900.0, true, false, true).timeout.connect(func():
			push_error("guardado_ida_vuelta: se acabó el tiempo"); get_tree().quit(1))
		if not _ver(ResourceLoader.exists(GUARDADA), "existe %s" % GUARDADA):
			_terminar()
			return
		_guardada = load(GUARDADA)
		_guardada.set("carpeta", CARPETA_PRUEBA)
		_borrar_carpeta()
		get_tree().change_scene_to_file(MENU)
		await _esperar(1.0)
		# La intro se salta con una tecla (no Intro ni Espacio: pulsarían el botón con el foco).
		await _tecla(KEY_CTRL)
		await _esperar(2.5)
		if archivo != "":
			await _cargar_archivo()
			_borrar_carpeta()
			_terminar()
			return
		for modo in modos:
			print("──── modo: %s ────" % modo)
			await _ida_y_vuelta(modo)
			await _al_menu()
		_borrar_carpeta()
		_terminar()

	func _terminar() -> void:
		print("IDA Y VUELTA: %s" % ("todo bien" if fallos == 0 else "%d fallos" % fallos))
		get_tree().quit(1 if fallos > 0 else 0)

	# ── Un ciclo ─────────────────────────────────────────────────────────────

	func _cargar_archivo() -> void:
		var texto := FileAccess.get_file_as_string(archivo)
		if not _ver(texto != "", "se lee %s" % archivo):
			return
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CARPETA_PRUEBA))
		var f := FileAccess.open(CARPETA_PRUEBA + "1.json", FileAccess.WRITE)
		f.store_string(texto)
		f.close()
		if not await _clic_en_escena("Navegar"):
			return
		if not await _clic_en_escena("CargarPartida"):
			return
		if not await _clic_en_escena("Ranura_1"):
			return
		if not await _esperar_carga("partida del archivo"):
			return
		var b := _barco()
		var telas := await _telas_tras(b, 4.0)
		for nombre in telas:
			var e: Dictionary = telas[nombre]
			print("      %s: %s%s" % [nombre, _resumen_tela(e), "  (recogida)" if e.get("recogiendo", false) else ""])
		await _izar_lo_arriado(b, telas)

	func _ida_y_vuelta(modo: String) -> void:
		# Partida nueva desde el submenú de Navegar.
		if not await _clic_en_escena("Navegar"):
			return
		if not await _clic_en_escena("NuevaPartida"):
			return
		if not await _esperar_carga("partida nueva"):
			return
		var b := _barco()
		if not _ver(b != null, "hay barco tras la partida nueva"):
			return
		var base_telas := await _telas_tras(b, 0.0)
		await _preparar(b, modo)
		# Las telas en el MISMO estado que se guarda: una vela arriada va recogida, y recoger el paño
		# lo comprime (la cuenta de aristas pasadas no vale para ella; se compara con esta).
		var antes_telas := await _telas_tras(b, 0.0)
		# Esc pausa: el estado se congela y es el que tiene que volver.
		await _tecla(KEY_ESCAPE)
		_ver(get_tree().paused, "Esc pausa")
		var antes := _foto(b)
		if not await _clic_en(Partida, "Guardar"):
			return
		if not await _clic_en(Partida, "Ranura_1"):
			return
		var archivo := CARPETA_PRUEBA + "1.json"
		_ver(FileAccess.file_exists(archivo), "la ranura 1 está escrita", archivo)
		# Al menú (autoguarda en la carpeta de prueba) y a cargar.
		if not await _clic_en(Partida, "VolverPartidas"):
			return
		if not await _clic_en(Partida, "MenuPrincipal"):
			return
		await _esperar(3.0)
		_ver(get_tree().current_scene.scene_file_path == MENU, "vuelve al menú")
		if not await _clic_en_escena("Navegar"):
			return
		if not await _clic_en_escena("CargarPartida"):
			return
		# Lo que se repone hay que medirlo en el MISMO paso en que se repone, antes de que el barco
		# ande: el aviso lo da el nodo `Guardado` de la escena nueva.
		var repuesta := {"hecho": false, "foto": {}, "ys": PackedFloat32Array()}
		var t_carga := Time.get_ticks_msec()
		var vigilar := func():
			while Time.get_ticks_msec() - t_carga < 60000:
				var g := get_tree().get_first_node_in_group("guardado")
				if g != null and g.has_signal("partida_repuesta"):
					await g.partida_repuesta
					repuesta["foto"] = _foto(_barco())
					repuesta["hecho"] = true
					# La altura del casco paso a paso DESDE el instante en que se suelta.
					repuesta["ys"] = await _alturas(_barco(), 3.0)
					return
				await get_tree().process_frame
		if not await _clic_en_escena("Ranura_1"):
			return
		vigilar.call()
		if not await _esperar_carga("partida cargada"):
			return
		var t0 := Time.get_ticks_msec()
		while not repuesta["hecho"] and Time.get_ticks_msec() - t0 < 10000:
			await get_tree().process_frame
		if not _ver(repuesta["hecho"], "la partida se repone (aviso partida_repuesta)"):
			return
		_comparar(antes, repuesta["foto"], modo)
		b = _barco()
		# Tirones y arfada en los primeros segundos con el barco ya suelto.
		var tirones := {"peor": -1.0, "en": 0.0}
		var medir_tirones := func():
			var r: Vector2 = await _tirones(5.0)
			tirones["en"] = r.y
			tirones["peor"] = r.x
		medir_tirones.call()
		# **Un salto es una discontinuidad al soltar, no una arfada grande.** Comparar la arfada máxima
		# de antes de guardar con la de después mide dos momentos distintos del oleaje (en cubierta,
		# el «antes» pasó de 0,80 a 0,20 m/s de una tirada a otra sin tocar nada). Aquí se compara el
		# primer cuarto de segundo tras soltar con el resto de la MISMA ventana de 3 s.
		var t_ys := Time.get_ticks_msec()
		while (repuesta["ys"] as PackedFloat32Array).size() == 0 and Time.get_ticks_msec() - t_ys < 6000:
			await get_tree().process_frame
		var salto := _salto(repuesta["ys"])
		_ver(salto.x <= salto.y * 1.5 + 0.1, "el casco se posa en la ola sin salto",
			"%.2f m/s al soltar, %.2f después" % [salto.x, salto.y])
		while tirones["peor"] < 0.0:
			await get_tree().process_frame
		var peor: float = tirones["peor"]
		_ver(peor < 1.0 / 20.0, "sin tirones al quitarse la carga",
			"peor fotograma %.1f ms, a %.2f s de soltar el barco | %s" % [peor * 1000.0, tirones["en"],
			tiron_detalle])
		var telas := await _telas_tras(b, 4.0)
		for nombre in telas:
			var e: Dictionary = telas[nombre]
			var a: Dictionary = antes_telas.get(nombre, {})
			if bool(e.get("recogiendo", false)):
				# Arriada: recogida igual que al guardar, ni más estirada ni más abierta.
				_ver(not a.is_empty() and bool(a.get("recogiendo", false))
					and e["medio"] <= a["medio"] + 0.02 and e["peor_m"] <= a["peor_m"] + 0.03,
					"'%s' nace recogida como estaba" % nombre,
					"medio %.3f, peor %.3f m; al guardar %s" % [e["medio"], e["peor_m"], _resumen_tela(a)])
				continue
			# Los topes de `tela/nacimiento`: el foque tolera una arista y la mayor ninguna. La bandera
			# no tiene tope de estiramiento medio allí, y no se puede comparar con UNA muestra de la
			# partida nueva: medido en 16 nacimientos de partida nueva va de 0,003 a 0,024 (y tras
			# cargar, de 0,004 a 0,018). Su tope es 0,03, por encima de ese rango; lo que guarda de un
			# desgarro es el de metros, el mismo para todas.
			var tope_malas := 1 if "Foque" in nombre else (0 if "Mayor" in nombre else 3)
			var tope_medio := 0.02 if ("Foque" in nombre or "Mayor" in nombre) else 0.03
			_ver(e["medio"] < tope_medio and e["peor_m"] < 0.030 and e["malas"] <= tope_malas,
				"'%s' nace entera tras cargar" % nombre,
				"medio %.3f, peor %.3f m, %d aristas > 25 %% (tope %d); en la partida nueva %s"
				% [e["medio"], e["peor_m"], e["malas"], tope_malas, _resumen_tela(base_telas.get(nombre, {}))])
		await _izar_lo_arriado(b, telas)

	## La vela que nace RECOGIDA (se guardó arriada) tiene que poder izarse después y abrir entera.
	## Lo destapó el usuario el 25-10-2026: guardó nadando, cargó, volvió a bordo, izó, y el paño
	## se estiró hasta meterse bajo el agua; arriando volvía a su sitio, izando otra vez igual.
	func _izar_lo_arriado(b: Node3D, telas: Dictionary) -> void:
		var hay := false
		for nombre in telas:
			hay = hay or bool(telas[nombre].get("recogiendo", false))
		if not hay:
			return
		b.call("set_vela_delantera", true)
		b.call("set_vela_trasera", true)
		await _esperar(10.0)
		for nombre in telas:
			if not bool(telas[nombre].get("recogiendo", false)):
				continue
			var v := b.get_node_or_null(NodePath(nombre))
			var e: Dictionary = await UtilesPruebas.estiramiento(get_tree(), v)
			var tope_malas := 1 if "Foque" in nombre else 0
			_ver(not bool(e.get("recogiendo", true)) and e["medio"] < 0.02 and e["peor_m"] < 0.030
				and e["malas"] <= tope_malas, "'%s', guardada arriada, se iza entera" % nombre,
				"medio %.3f, peor %.3f m, %d aristas > 25 %% (tope %d)%s" % [e["medio"], e["peor_m"],
				e["malas"], tope_malas, ", sigue recogida" if e.get("recogiendo", false) else ""])

	## El estado conocido: otro sitio del mapa, otra fecha, daños, munición, velas, rumbo de través
	## navegando, y el jugador donde pida el modo.
	func _preparar(b: Node3D, modo: String) -> void:
		var tierra := get_tree().get_first_node_in_group("tierra")
		var arch = tierra.get("archipielago")
		var destino = Origen.destino_de(PackedStringArray(["--en", SITIO]), arch)
		Origen.llevar_a(destino)
		# Que ya haya recentrado alguna vez: un origen distinto de cero y con el barco lejos de él.
		await _esperar_islas()
		Calendario.poner(1716, 8, 15, 14.5)
		Viento.aplicar_calendario()
		Oleaje.rolar_de_golpe()
		# De través: la proa a 90° del viento.
		var w: Vector3 = Viento.direccion
		var proa := Vector3(-w.z, 0.0, w.x).normalized()
		b.rotation.y = atan2(-proa.x, -proa.z)
		b.call("set_ancla", false)
		b.call("set_vela_delantera", false)
		b.call("set_vela_trasera", true)
		var integ: Dictionary = b.get("integridad")
		integ["proa"] = 0.7
		integ["babor"] = 0.55
		integ["aparejo"] = 0.8
		var av := b.get_node("Averias")
		av.set("agua", 0.15)
		var vias: Array[String] = ["babor"]
		av.set("vias", vias)
		b.set("pertrechos", {"rasa": 42, "palanqueta": 9, "metralla": 3})
		b.set("municion_actual", "palanqueta")
		await _esperar(10.0)
		match modo:
			"cubierta":
				b.call("alternar_modo")
				await _esperar(1.5)
				var j := b.get("_jugador") as Node3D
				j.rotation.y += 0.6
				j.set("camera_pitch", -0.3)
			"nadando":
				b.call("alternar_modo")
				await _esperar(1.0)
				var j := b.get("_jugador") as Node3D
				b.call("hombre_al_agua", j)
				j.global_position = b.global_position + b.global_transform.basis.x * 9.0
				await _esperar(2.0)
			"jarcia":
				b.call("alternar_modo")
				await _esperar(1.0)
				var j := b.get("_jugador") as Node3D
				var escala: Node = null
				for h in b.get_children():
					if String(h.name).begins_with("Escala_"):
						escala = h
						break
				if _ver(escala != null and j.has_method("agarrar"), "hay escala y el jugador se agarra"):
					j.call("agarrar", escala, float(escala.get("alto")) * 0.6, 0.1)
				await _esperar(1.0)

	# ── Medidas ──────────────────────────────────────────────────────────────

	## Todo lo que tiene que volver igual.
	func _foto(b: Node3D) -> Dictionary:
		var f := {}
		if b == null:
			return f
		var av := b.get_node("Averias")
		f["pos"] = Origen.a_global(b.global_position)
		f["rumbo"] = b.global_transform.basis.get_euler().y
		f["velocidad"] = float(b.get("velocidad"))
		f["vela_delantera"] = b.get("vela_delantera")
		f["vela_trasera"] = b.get("vela_trasera")
		f["anclado"] = b.get("anclado")
		f["integridad"] = (b.get("integridad") as Dictionary).duplicate()
		f["agua"] = float(av.get("agua"))
		f["vias"] = Array(av.get("vias"))
		f["pertrechos"] = (b.get("pertrechos") as Dictionary).duplicate()
		f["municion"] = b.get("municion_actual")
		f["tipo"] = b.scene_file_path
		f["instante"] = Calendario.instante
		f["travesia"] = Engine.time_scale
		var j := b.get("_jugador") as Node3D
		var modo := "timon"
		if j != null and is_instance_valid(j):
			if j.call("nadando") or j.get_parent() != b:
				modo = "nadando"
				f["jug_pos"] = Origen.a_global(j.global_position)
			elif j.call("trepando"):
				# En la jarcia el sitio en el mundo va con la escora y el cabeceo del casco, que en la
				# ola de la carga no son los de antes (daba 3-6 cm): se compara el peldaño.
				modo = "jarcia"
				f["escala"] = String((j.get("_escala") as Node).name)
				f["s"] = float(j.get("_s"))
				f["l"] = float(j.get("_l"))
			else:
				modo = "cubierta"
				f["jug_pos"] = j.position
				f["jug_giro"] = j.rotation.y
				f["jug_cabeceo"] = float(j.get("camera_pitch"))
		f["modo"] = modo
		return f

	func _comparar(a: Dictionary, d: Dictionary, modo: String) -> void:
		if not _ver(not d.is_empty(), "hay foto tras cargar"):
			return
		_ver(d["tipo"] == a["tipo"], "el mismo barco", "%s / %s" % [d["tipo"], a["tipo"]])
		var dp: float = Vector2(d["pos"].x - a["pos"].x, d["pos"].z - a["pos"].z).length()
		_ver(dp < TOL_POSICION, "posición absoluta", "a %.3f m (tope %.2f); %v → %v"
			% [dp, TOL_POSICION, a["pos"], d["pos"]])
		var dr: float = absf(rad_to_deg(angle_difference(a["rumbo"], d["rumbo"])))
		_ver(dr < TOL_RUMBO, "rumbo", "%.3f° de diferencia" % dr)
		_ver(absf(d["velocidad"] - a["velocidad"]) < TOL_VELOCIDAD, "velocidad",
			"%.3f → %.3f m/s" % [a["velocidad"], d["velocidad"]])
		_ver(d["vela_delantera"] == a["vela_delantera"] and d["vela_trasera"] == a["vela_trasera"],
			"velas", "del. %s → %s, tras. %s → %s" % [a["vela_delantera"], d["vela_delantera"],
			a["vela_trasera"], d["vela_trasera"]])
		_ver(d["anclado"] == a["anclado"], "ancla")
		_ver(d["integridad"] == a["integridad"], "daños por zona", "%s → %s" % [a["integridad"], d["integridad"]])
		_ver(absf(d["agua"] - a["agua"]) < 1e-6, "agua embarcada", "%.4f → %.4f" % [a["agua"], d["agua"]])
		_ver(d["vias"] == a["vias"], "vías de agua", "%s → %s" % [a["vias"], d["vias"]])
		_ver(d["pertrechos"] == a["pertrechos"] and d["municion"] == a["municion"], "munición",
			"%s %s → %s %s" % [a["pertrechos"], a["municion"], d["pertrechos"], d["municion"]])
		_ver(absf(d["instante"] - a["instante"]) < TOL_FECHA, "fecha y hora",
			"%.1f min de diferencia" % ((d["instante"] - a["instante"]) * 1440.0))
		_ver(d["travesia"] == 1.0, "carga a velocidad normal (×1)")
		_ver(d["modo"] == modo and a["modo"] == modo, "el jugador vuelve a estar: %s" % modo,
			"%s → %s" % [a["modo"], d["modo"]])
		if a.has("jug_pos") and d.has("jug_pos"):
			var dj: float = (d["jug_pos"] - a["jug_pos"]).length() if modo == "cubierta" \
				else Vector2(d["jug_pos"].x - a["jug_pos"].x, d["jug_pos"].z - a["jug_pos"].z).length()
			_ver(dj < TOL_JUGADOR, "posición del jugador", "a %.3f m" % dj)
		if modo == "jarcia" and a.has("escala") and d.has("escala"):
			_ver(d["escala"] == a["escala"] and absf(d["s"] - a["s"]) < 0.001
				and absf(d["l"] - a["l"]) < 0.001, "en la misma escala y el mismo peldaño",
				"%s %.3f %.3f → %s %.3f %.3f" % [a["escala"], a["s"], a["l"], d["escala"], d["s"], d["l"]])
		if modo == "cubierta":
			_ver(absf(angle_difference(a["jug_giro"], d["jug_giro"])) < 0.01
				and absf(a["jug_cabeceo"] - d["jug_cabeceo"]) < 0.01, "hacia dónde mira el jugador")

	## Peor fotograma (reloj de pared) durante `s` segundos, y cuándo cayó (s desde el principio).
	## Lo que había en ese peor fotograma (GPU, CPU de render, scripts, física, compilaciones de
	## pipeline, nodos nuevos y piezas del gestor de tierra), para saber de dónde sale un tirón.
	var tiron_detalle := ""

	func _tirones(s: float) -> Vector2:
		var peor := 0.0
		var en := 0.0
		var t0 := Time.get_ticks_usec()
		var antes := t0
		var vp := get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(vp, true)
		var pipes := ["PIPELINE_COMPILATIONS_CANVAS", "PIPELINE_COMPILATIONS_MESH",
			"PIPELINE_COMPILATIONS_SURFACE", "PIPELINE_COMPILATIONS_DRAW",
			"PIPELINE_COMPILATIONS_SPECIALIZATION"].filter(func(n):
				return ClassDB.class_has_integer_constant("Performance", n))
		var cuenta_pipes := func() -> int:
			var c := 0
			for n in pipes:
				c += int(Performance.get_monitor(ClassDB.class_get_integer_constant("Performance", n)))
			return c
		var g := get_tree().get_first_node_in_group("tierra")
		var cuenta_tierra := func() -> String:
			if g == null or not is_instance_valid(g):
				return ""
			return "detalle %d, plantas %d, siluetas %d, por liberar %d" % [
				(g.get("_detalle") as Dictionary).size(), (g.get("_plantas") as Dictionary).size(),
				g.siluetas(), (g.get("_por_liberar") as Array).size()]
		var p0: int = cuenta_pipes.call()
		var n0 := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		var tierra0: String = cuenta_tierra.call()
		tiron_detalle = ""
		while Time.get_ticks_usec() - t0 < int(s * 1e6):
			await get_tree().process_frame
			var ahora := Time.get_ticks_usec()
			var dt := float(ahora - antes) / 1e6
			var p1: int = cuenta_pipes.call()
			var n1 := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
			var tierra1: String = cuenta_tierra.call()
			if dt > peor:
				peor = dt
				en = float(ahora - t0) / 1e6
				tiron_detalle = "GPU %.1f, CPU render %.1f, scripts %.1f, física %.1f ms; pipelines +%d; nodos %+d; tierra %s" % [
					RenderingServer.viewport_get_measured_render_time_gpu(vp),
					RenderingServer.viewport_get_measured_render_time_cpu(vp),
					Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
					Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
					p1 - p0, n1 - n0, "igual" if tierra1 == tierra0 else "%s → %s" % [tierra0, tierra1]]
			p0 = p1
			n0 = n1
			tierra0 = tierra1
			antes = ahora
		return Vector2(peor, en)

	## Altura del casco en cada paso de física durante `s` segundos, empezando por la de ahora.
	func _alturas(b: Node3D, s: float) -> PackedFloat32Array:
		var ys := PackedFloat32Array([b.global_position.y])
		for i in int(s * Engine.physics_ticks_per_second):
			await get_tree().physics_frame
			if not is_instance_valid(b):
				break
			ys.append(b.global_position.y)
		return ys

	## (velocidad vertical máxima en el primer cuarto de segundo, la máxima de 0,5 s en adelante).
	func _salto(ys: PackedFloat32Array) -> Vector2:
		var hz := float(Engine.physics_ticks_per_second)
		var al_soltar := 0.0
		var despues := 0.0
		for i in range(1, ys.size()):
			var v := absf(ys[i] - ys[i - 1]) * hz
			if i <= int(0.25 * hz):
				al_soltar = maxf(al_soltar, v)
			elif i >= int(0.5 * hz):
				despues = maxf(despues, v)
		return Vector2(al_soltar, despues)

	func _telas_tras(b: Node3D, s: float) -> Dictionary:
		await _esperar(s)
		var r := {}
		for v in b.get_children():
			if v.has_method("datos_depuracion") and not (v.datos_depuracion() as Dictionary).is_empty():
				r[String(v.name)] = await UtilesPruebas.estiramiento(get_tree(), v)
		return r

	func _resumen_tela(e: Dictionary) -> String:
		if e.is_empty():
			return "—"
		return "%.3f / %.3f m / %d" % [e["medio"], e["peor_m"], e["malas"]]

	# ── Manejo ───────────────────────────────────────────────────────────────

	func _barco() -> Node3D:
		return get_tree().get_first_node_in_group("barco_activo") as Node3D

	func _esperar_carga(que: String) -> bool:
		var carga := Partida.find_child("PantallaCarga", true, false) as Control
		var t0 := Time.get_ticks_msec()
		while not carga.visible and Time.get_ticks_msec() - t0 < 3000:
			await get_tree().process_frame
		while carga.visible and Time.get_ticks_msec() - t0 < 60000:
			await get_tree().process_frame
		var ok := _ver(not carga.visible and get_tree().current_scene.scene_file_path == NAVEGAR,
			"%s: carga y abre Navegar el Caribe (%.1f s)" % [que, (Time.get_ticks_msec() - t0) / 1000.0])
		return ok

	func _esperar_islas() -> void:
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 30000:
			var g := get_tree().get_first_node_in_group("tierra")
			if g != null and g.al_dia():
				return
			await get_tree().process_frame

	func _al_menu() -> void:
		if get_tree().current_scene.scene_file_path == MENU:
			return
		if not get_tree().paused:
			await _tecla(KEY_ESCAPE)
		await _clic_en(Partida, "MenuPrincipal")
		await _esperar(3.0)

	func _clic_en_escena(nombre: String) -> bool:
		return await _clic_en(get_tree().current_scene, nombre)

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
		await _clic(c)
		return true

	func _clic(c: Control) -> void:
		# Los contenedores colocan sus botones un fotograma después de mostrarse.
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

	func _tecla(k: int) -> void:
		for pulsada in [true, false]:
			var e := InputEventKey.new()
			e.keycode = k
			e.physical_keycode = k
			e.pressed = pulsada
			Input.parse_input_event(e)
			await get_tree().process_frame
		await _esperar(0.3)

	func _esperar(s: float) -> void:
		await get_tree().create_timer(s, true, false, true).timeout

	func _ver(si: bool, que: String, detalle := "") -> bool:
		print("%s %s%s" % ["OK   " if si else "FALLO", que, "" if detalle == "" else "  (%s)" % detalle])
		if not si:
			fallos += 1
		return si

	func _borrar_carpeta() -> void:
		var abs := ProjectSettings.globalize_path(CARPETA_PRUEBA)
		var d := DirAccess.open(abs)
		if d == null:
			return
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(abs)
