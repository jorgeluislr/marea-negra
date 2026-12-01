extends Node
## Fotografía los bordes del agua (30-11-2026): con el JUGADOR nadando y desde cubierta, entera, sin
## reflejo propio y sin transparencia, para ver de qué parte sale una línea.
##
##     godot --path . --max-fps 60 tools/foto_lineas.tscn -- carpeta [modos] [muelle] [turbidez]
##
## Con `modos`, además de la entera, saca las otras dos. **Con ventana, no `--headless`.**

const ORILLA := Vector2(2106.2, -3352.5)
var carpeta := ""
var modos := [""]


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	carpeta = String(args[0]) if args.size() > 0 else OS.get_user_data_dir()
	if "modos" in args:
		modos = ["", "_sin_reflejo", "_sin_transparencia", "_sin_mar"]
	if "turbidez" in args:
		modos = ["_t00", "_t08", "_t14", "_t22"]
	get_tree().create_timer(170.0).timeout.connect(func():
		push_error("foto_lineas: se acabó el tiempo"); get_tree().quit(1))
	Ajustes.ruta = "user://ajustes_herramienta.cfg"
	Ajustes.de_fabrica()
	var mundo := (load("res://scenes/world/main_world.tscn") as PackedScene).instantiate()
	add_child(mundo)
	await get_tree().create_timer(5.0).timeout
	# Ni flechas de viento ni HUD: las flechas son parches claros de bordes rectos sobre el agua.
	mundo.get_node("FlechasViento").visible = false
	mundo.get_node("HUD").visible = false
	Viento.direccion_base = Vector3(-1, 0, 0)
	Viento.variacion_fuerza = 0.0
	Viento.bamboleo_dir = 0.0
	Viento.fuerza_base = 0.6
	var barco := get_tree().get_first_node_in_group("barco_activo") as Node3D
	barco.set("anclado", true)
	await get_tree().create_timer(2.0).timeout
	if "muelle" in args:
		await _muelle(barco)
		get_tree().quit(0)
		return
	await _serie("hondo", barco)
	Origen.llevar_a(ORILLA + Vector2(0, -60))
	await get_tree().process_frame
	Oleaje.asentar()
	var tierra := get_tree().get_first_node_in_group("tierra")
	for i in 900:
		await get_tree().process_frame
		if i > 240 and tierra.call("al_dia") and Oleaje.abrigo != null:
			break
	await _serie("playa", barco)
	get_tree().quit(0)


func _serie(sitio: String, barco: Node3D) -> void:
	var b := barco.global_position
	# Nadando a 6 m del barco (el ojo a 55 cm del agua), y pegado al costado.
	await _nado(sitio + "_nado", b + Vector3(6, 0, 3), b, 0.0)
	await _nado(sitio + "_nado_abajo", b + Vector3(6, 0, 3), b, -0.6)
	await _nado(sitio + "_pegado", b + Vector3(3.0, 0, 1), b + Vector3(0, 0, -6), -0.35)
	await _nado(sitio + "_fuera", b + Vector3(6, 0, 3), b + Vector3(60, 0, 20), -0.15)
	await _nado(sitio + "_pies", b + Vector3(6, 0, 3), b + Vector3(60, 0, 20), -1.1)
	# Desde cubierta, al agua del costado.
	var cam := Camera3D.new()
	add_child(cam)
	cam.far = 25000.0
	cam.global_position = b + Vector3(0.9, 2.4, 0)
	cam.look_at(b + Vector3(4, -0.5, -1.5))
	cam.make_current()
	await _foto(sitio + "_cubierta", cam)
	cam.global_position = b + Vector3(8, 4.0, 5)
	cam.look_at(b)
	await _foto(sitio + "_costado", cam)
	# La lámina cruzando la cámara.
	cam.look_at(cam.global_position + Vector3(-1, -0.1, -0.4))
	for alto in [0.12, 0.05, 0.01, -0.03]:
		var p := b + Vector3(8, 0, 5)
		Engine.time_scale = 0.001
		cam.global_position = Vector3(p.x, Oleaje.altura_en(Vector2(p.x, p.z)) + alto, p.z)
		await _foto(sitio + "_ras%d" % int(alto * 100), cam)
		for i in 12:
			await get_tree().process_frame
	cam.queue_free()


func _nado(nombre: String, donde: Vector3, hacia: Vector3, cabeceo: float) -> void:
	var raton := Input.mouse_mode
	var j := (load("res://scenes/character/player.tscn") as PackedScene).instantiate() as Jugador
	add_child(j)
	Input.mouse_mode = raton
	j.global_position = Vector3(donde.x, Oleaje.altura_en(Vector2(donde.x, donde.z)) - 0.15, donde.z)
	j.look_at(Vector3(hacia.x, j.global_position.y, hacia.z))
	j.camera_pivot.rotation.x = cabeceo
	j.camera.make_current()
	await get_tree().create_timer(1.0).timeout
	await _foto(nombre, j.camera)
	j.queue_free()


func _foto(nombre: String, cam: Camera3D) -> void:
	for i in 4:
		await get_tree().process_frame
	Engine.time_scale = 0.001
	var mat: ShaderMaterial = get_tree().get_first_node_in_group("mar").get("_mat")
	for modo in modos:
		mat.set_shader_parameter("refleja", modo != "_sin_reflejo")
		if String(modo).begins_with("_t") and String(modo).length() == 4:
			mat.set_shader_parameter("turbidez", int(String(modo).right(2)) * 0.01)
		mat.set_shader_parameter("transparente", modo != "_sin_transparencia")
		get_tree().get_first_node_in_group("mar").visible = modo != "_sin_mar"
		for i in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(carpeta.path_join("l_%s%s.jpg" % [nombre, modo]), 0.92)
	mat.set_shader_parameter("refleja", true)
	mat.set_shader_parameter("transparente", true)
	get_tree().get_first_node_in_group("mar").visible = true
	Engine.time_scale = 1.0
	# Lo que tarda la tarjeta con esta vista (mediana de 60 frames).
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var ms := PackedFloat32Array()
	for i in 60:
		await RenderingServer.frame_post_draw
		ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	ms.sort()
	var p := cam.global_position
	print("FOTO %s, ojo a %.2f m del agua, %.2f ms de GPU" % [nombre, p.y - Oleaje.altura_en(Vector2(p.x, p.z)), ms[30]])


## El muelle de Charlotte Amalie (30-11-2026): a pie sobre los tablones, mirando el agua de al lado, y el
## barco fondeado junto a él. El objeto que tapa está ENTRE el ojo y el agua.
func _muelle(barco: Node3D) -> void:
	var g := get_tree().get_first_node_in_group("tierra") as GestorTierra
	var a: Asentamiento = g.asentamientos[0]
	var arch := g.archipielago
	var pieza: PiezaPoblado
	for p in a.piezas:
		if p.tipo == "muelle":
			pieza = p
	var raiz := pieza.posicion
	var cabo := a.a_mundo(arch, raiz + Vector2(9, pieza.largo - 2.0))
	Origen.llevar_a(cabo)
	await get_tree().process_frame
	Oleaje.asentar()
	for i in 1200:
		await get_tree().process_frame
		if i > 240 and g.call("al_dia") and Oleaje.abrigo != null:
			break
	var donde := func(x: float, z: float, alto: float) -> Vector3:
		var m := a.a_mundo(arch, raiz + Vector2(x, z))
		var l := Origen.a_local(Vector3(m.x, 0, m.y))
		return Vector3(l.x, Oleaje.nivel + alto, l.z)
	var cam := Camera3D.new()
	add_child(cam)
	cam.far = 25000.0
	cam.make_current()
	for v in [["muelle_a_lo_largo", Vector3(0.6, 12, 2.6), Vector3(4, 30, -1.0)],
			["muelle_al_lado", Vector3(0.0, 24, 2.6), Vector3(5, 26, -1.5)],
			["muelle_borde", Vector3(1.6, 24, 2.6), Vector3(4, 27, -1.5)],
			["muelle_desde_agua", Vector3(-9, 26, 1.2), Vector3(-1, 14, 0.0)],
			["muelle_otro_lado", Vector3(-0.6, 12, 2.6), Vector3(-5, 27, -1.0)]]:
		cam.global_position = donde.call(v[1].x, v[1].y, v[1].z)
		cam.look_at(donde.call(v[2].x, v[2].y, v[2].z))
		await _foto(v[0], cam)
	# El mismo sitio girando la vista: lo que se mueva por el agua al girar es un defecto.
	cam.global_position = donde.call(1.6, 24, 2.6)
	cam.look_at(donde.call(4, 27, -1.5))
	var recta := cam.global_basis
	for gv in [["arriba", 0.3, 0.0], ["abajo", -0.2, 0.0], ["izq", 0.1, 0.35], ["der", 0.1, -0.35]]:
		cam.global_basis = Basis(Vector3.UP, gv[2]) * recta * Basis(Vector3.RIGHT, gv[1])
		await _foto("muelle_gira_" + gv[0], cam)
	var b := barco.global_position
	cam.global_position = b + Vector3(0.9, 2.6, 1.0)
	cam.look_at(b + Vector3(3.2, -0.5, -2.5))
	await _foto("muelle_cubierta", cam)
	cam.global_position = b + Vector3(-6, 5.0, 6)
	cam.look_at(b + Vector3(2, 0, -2))
	await _foto("muelle_tras_casco", cam)
