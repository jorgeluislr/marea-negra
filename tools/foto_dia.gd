extends Node
## Un día entero fotografiado a varias horas, con el coste de GPU de cada una.
##
##     godot --path . --max-fps 60 --windowed --resolution 1600x900 tools/foto_dia.tscn -- <carpeta> [fecha=1715-6-21] [cobertura=0.45] [luna=1715-3-27]
##
## Guarda `<carpeta>/dia_<hora>.png`. Con `cobertura=` fija el cielo; con `tormenta` añade dos fotos con
## la mar y el cielo de temporal, y una con un rayo. Mide con la cámara fija detrás del barco, mirando a
## donde cae el sol de cada hora: es la vista más cara y la que se ve el cielo.

const HORAS := [0.0, 5.0, 5.8, 6.5, 8.0, 12.0, 15.0, 17.5, 18.1, 18.6, 19.5, 22.0]

var _fecha := Vector3i(1715, 6, 21)
var _cob := -1.0
var _cielo: Cielo
var _vp: RID


func _ready() -> void:
	get_tree().create_timer(300.0).timeout.connect(func():
		push_error("foto_dia: se acabó el tiempo"); get_tree().quit(1))
	var args := OS.get_cmdline_user_args()
	var carpeta: String = args[0] if args.size() > 0 else "user://"
	for a in args:
		if a.begins_with("fecha="):
			var f := a.substr(6).split("-")
			_fecha = Vector3i(int(f[0]), int(f[1]), int(f[2]))
		elif a.begins_with("cobertura="):
			_cob = float(a.substr(10))
	Ajustes.ruta = "user://ajustes_herramienta.cfg"
	Ajustes.de_fabrica()
	add_child((load("res://scenes/world/main_world.tscn") as PackedScene).instantiate())
	await get_tree().create_timer(7.0).timeout
	_cielo = find_child("Cielo", true, false) as Cielo
	_cielo.seguir_calendario = true
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	for capa in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(capa as CanvasLayer).visible = false
	var cam := Camera3D.new()
	cam.far = 25000.0
	cam.fov = 70.0
	add_child(cam)
	cam.current = true
	var lineas: PackedStringArray = []
	for h in HORAS:
		var gpu: float = await _foto(cam, h, carpeta, "dia_%05.2f" % h)
		var e := Cielo.calcular(Calendario.instante, _cielo.cobertura)
		lineas.append("%05.2f  %-4s energía %.2f  exposición %.2f  GPU %.2f ms" % [h, e["astro"], e["energia"], e["exposicion"], gpu])
	if "tormenta" in args:
		Viento.fuerza_base = 1.9
		_cielo.cobertura = 1.0
		await _foto(cam, 12.0, carpeta, "tormenta_dia")
		await _foto(cam, 22.0, carpeta, "tormenta_noche")
		var r := _cielo.find_child("Relampago", true, false)
		if r != null:
			r.call("disparar", -cam.global_basis.z, 2500.0)
			await get_tree().create_timer(0.07).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/tormenta_rayo.png" % carpeta)
	if "coste" in args:
		await _coste(cam, carpeta)
	print("\n═══ RESUMEN ═══\n" + "\n".join(lineas))
	get_tree().quit()


## El cielo antiguo (una foto fija) contra el nuevo en cada nivel de nubes, de día, entre dos bases.
func _coste(cam: Camera3D, carpeta: String) -> void:
	var entorno := (find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
	var nuevo := entorno.sky.sky_material
	var viejo := ShaderMaterial.new()
	viejo.shader = load("res://assets/shaders/cielo.gdshader")
	viejo.set_shader_parameter("panorama", load("res://assets/textures/cielo.webp"))
	for nivel in ["baja", "media", "alta"]:
		entorno.sky.sky_material = viejo
		var b0: float = await _foto(cam, 10.0, carpeta, "coste")
		entorno.sky.sky_material = nuevo
		Ajustes.set_grafico("nubes", nivel)
		var v: float = await _foto(cam, 10.0, carpeta, "coste")
		entorno.sky.sky_material = viejo
		var b1: float = await _foto(cam, 10.0, carpeta, "coste")
		print("nubes %-5s GPU %.2f ms, cielo antiguo %.2f: %+.2f ms" % [nivel, v, (b0 + b1) * 0.5, v - (b0 + b1) * 0.5])
	entorno.sky.sky_material = nuevo


func _foto(cam: Camera3D, h: float, carpeta: String, nombre: String) -> float:
	Calendario.poner(_fecha.x, _fecha.y, _fecha.z, h)
	var s := Astros.sol(Calendario.instante)
	var hacia := Vector3(s.x, 0.0, s.z).normalized() if s.y > -0.1 else Vector3(-1, 0, -0.3).normalized()
	var b := get_tree().get_first_node_in_group("barco_activo") as Node3D
	cam.global_position = b.global_position + Vector3(0, 7, 0) - hacia * 19.0
	cam.look_at(cam.global_position + (hacia + Vector3(0, 0.33, 0)).normalized() * 100.0)
	if _cob >= 0.0:
		_cielo.cobertura = _cob
	var gpu := 0.0
	for i in 150:
		Calendario.poner(_fecha.x, _fecha.y, _fecha.z, h)
		await get_tree().process_frame
		if i >= 30:
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(_vp)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [carpeta, nombre])
	return gpu / 120.0
