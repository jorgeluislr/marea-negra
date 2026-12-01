extends Node

## Cuánto cuesta el mar en la tarjeta gráfica, para comparar dos versiones de su shader (la espuma).
##
##     godot --path . --max-fps 60 --resolution 1920x1080 tools/coste_espuma.tscn [-- sin_costa]
##
## Con `sin_costa`, sin el mapa de la costa (abrigo y olas de orilla): para saber cuánto cuesta él.
##
## No compara nada por sí sola: imprime el coste del MAR (escena con mar menos escena sin él) en dos
## encuadres y dos estados de la mar. Para saber lo que cuesta un cambio se lanza con el shader nuevo,
## con el viejo y otra vez con el nuevo, y se comparan las tres tiradas.
##
## Cada cifra es la mediana de `FRAMES` frames, y cada "con mar" se mide entre dos "sin mar" (sin,
## con, sin) para que la deriva de la máquina no se cuele. Imprime al final, porque cada `print`
## cuesta 15-45 ms (memoria consola-cuesta-frames).

const FRAMES := 240

var _vp: RID
var _mar: Node3D
var _lineas: PackedStringArray = []


func _ready() -> void:
	get_tree().create_timer(600.0).timeout.connect(func():
		push_error("coste_espuma: se acabó el tiempo"); get_tree().quit(1))
	Ajustes.ruta = "user://ajustes_herramienta.cfg"
	Ajustes.de_fabrica()
	if OS.get_cmdline_user_args().has("sin_costa"):
		Oleaje.abrigo_activo = false
	var esc := load("res://scenes/world/main_world.tscn") as PackedScene
	add_child(esc.instantiate())
	await get_tree().create_timer(6.0).timeout
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	_mar = get_tree().get_first_node_in_group("mar") as Node3D
	Viento.direccion_base = Vector3(1, 0, 0.3)
	Viento.variacion_fuerza = 0.0
	Viento.bamboleo_dir = 0.0
	var barco := get_tree().get_first_node_in_group("barco_activo") as Node3D
	if barco != null:
		barco.set("anclado", true)
	for f in [1.0, 1.8]:
		Viento.fuerza_base = f
		await get_tree().process_frame
		await get_tree().process_frame
		Oleaje.asentar()
		for vista in [{"n": "ras", "alt": 2.2, "dist": 26.0, "mira": 1.0},
				{"n": "alto", "alt": 30.0, "dist": 45.0, "mira": -2.0},
				{"n": "bajo", "alt": -3.5, "dist": 12.0, "mira": -2.0}]:
			var cam := Camera3D.new()
			add_child(cam)
			cam.fov = 60.0
			cam.far = 25000.0
			cam.make_current()
			var centro := barco.global_position if barco != null else Vector3.ZERO
			cam.global_position = centro + Vector3(-float(vista["dist"]), float(vista["alt"]), 0)
			cam.look_at(centro + Vector3(0, float(vista["mira"]), 0), Vector3.UP)
			var sin1 := await _medir(false)
			var con := await _medir(true)
			var sin2 := await _medir(false)
			_lineas.append("COSTE viento %.1f %-4s  mar %.3f ms GPU  (escena %.3f, sin mar %.3f / %.3f)" % [
				f, vista["n"], con - 0.5 * (sin1 + sin2), con, sin1, sin2])
			cam.queue_free()
	for l in _lineas:
		print(l)
	get_tree().quit(0)


func _medir(con_mar: bool) -> float:
	if _mar != null:
		_mar.visible = con_mar
	for i in 30:
		await get_tree().process_frame
	var v := PackedFloat32Array()
	for i in FRAMES:
		await RenderingServer.frame_post_draw
		v.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
	v.sort()
	if _mar != null:
		_mar.visible = true
	return v[v.size() / 2]
