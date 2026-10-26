extends Node
## Qué hay en los frames lentos al llegar a una isla: el salto de la prueba `mapa/vegetacion` ("poblar
## todo el radio no da tirones"), tres veces. El foco se aleja 30 km, vuelve de golpe a Tortola y se
## anota cada frame hasta que todo está al día: tiempo de pared, GPU, CPU de render, scripts y qué pieza
## metió el gestor de tierra en ese frame (detalle, plantas, silueta o nada).
##
##     godot --path . --max-fps 60 --windowed --resolution 1920x1080 tools/tirones_poblar.tscn
##
## Saca, por tipo de frame, cuántos hay y su tiempo medio y peor, y los diez peores frames con lo que
## pasó en cada uno.

const TORTOLA := Vector2(18.43, -64.62)

var _g: GestorTierra
var _vp: RID


func _ready() -> void:
	get_tree().create_timer(300.0).timeout.connect(func():
		push_error("tirones_poblar: se acabó el tiempo"); get_tree().quit(1))
	add_child((load("res://scenes/world/main_world.tscn") as PackedScene).instantiate())
	await get_tree().create_timer(7.0).timeout
	_g = get_tree().get_first_node_in_group("tierra") as GestorTierra
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	var o := get_node("/root/Origen")
	var p: Vector2 = _g.archipielago.de_lat_lon(TORTOLA.x, TORTOLA.y)
	o.llevar_a(p + Vector2(0, 600))
	var foco := Node3D.new()
	add_child(foco)
	_g.foco = foco
	var local: Vector3 = o.a_local(Vector3(p.x, 0, p.y))
	var frames: Array = []
	for vuelta in 3:
		foco.global_position = local + Vector3(30000, 0, 0)
		for i in 120:
			await get_tree().process_frame
		while not _g.al_dia():
			await get_tree().process_frame
		for i in 30:
			await get_tree().process_frame
		foco.global_position = local
		var antes := _cuenta()
		var u := Time.get_ticks_usec()
		var t := 0.0
		while t < 20.0:
			await get_tree().process_frame
			var u1 := Time.get_ticks_usec()
			var dt := (u1 - u) / 1000.0
			u = u1
			t += dt / 1000.0
			var ahora := _cuenta()
			var que := "nada"
			if ahora.detalle > antes.detalle:
				que = "detalle"
			elif ahora.plantas > antes.plantas:
				que = "plantas"
			elif ahora.siluetas > antes.siluetas:
				que = "silueta"
			elif ahora.liberar < antes.liberar:
				que = "liberar"
			antes = ahora
			if t > 0.5:
				frames.append({"dt": dt, "que": que, "vuelta": vuelta,
					"gpu": RenderingServer.viewport_get_measured_render_time_gpu(_vp),
					"cpu_r": RenderingServer.viewport_get_measured_render_time_cpu(_vp),
					"scripts": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
					"obj": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
					"t": t})
			if _g.al_dia() and t > 1.0:
				break
	var lineas: Array[String] = ["─── Frames al llegar a Tortola (3 saltos, %d frames) ───" % frames.size()]
	var tipos := {}
	for f in frames:
		if not tipos.has(f.que):
			tipos[f.que] = []
		(tipos[f.que] as Array).append(f)
	for k in tipos:
		var a: Array = tipos[k]
		var suma := 0.0
		var peor := 0.0
		var gpu := 0.0
		var cpu := 0.0
		var scr := 0.0
		for f in a:
			suma += f.dt
			peor = maxf(peor, f.dt)
			gpu += f.gpu
			cpu += f.cpu_r
			scr += f.scripts
		var n := float(a.size())
		lineas.append("  %-8s %4d frames: medio %5.1f ms, peor %5.1f | GPU %4.1f, CPU render %4.1f, scripts %4.1f (medias)"
			% [k, a.size(), suma / n, peor, gpu / n, cpu / n, scr / n])
	frames.sort_custom(func(a, b): return a.dt > b.dt)
	lineas.append("  Los diez peores:")
	for i in mini(10, frames.size()):
		var f: Dictionary = frames[i]
		lineas.append("    %5.1f ms  %-8s salto %d, a %.2f s | GPU %4.1f, CPU render %4.1f, scripts %4.1f, %d objetos"
			% [f.dt, f.que, f.vuelta + 1, f.t, f.gpu, f.cpu_r, f.scripts, int(f.obj)])
	print("\n".join(lineas))
	get_tree().quit()


func _cuenta() -> Dictionary:
	return {"detalle": (_g.get("_detalle") as Dictionary).size(), "plantas": (_g.get("_plantas") as Dictionary).size(),
		"siluetas": _g.siluetas(), "liberar": (_g.get("_por_liberar") as Array).size()}
