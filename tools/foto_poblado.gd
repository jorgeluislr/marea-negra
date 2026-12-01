extends Node
## Fotografía el primer asentamiento del `GestorTierra` desde varios puntos: desde el mar a 1,5 km y a
## 400 m (la malla lejana y el paso a las piezas), desde la cabeza del muelle, a vista de pájaro y a pie
## en la calle mayor. Con el sol de media mañana del calendario (no toca la hora).
##
##     godot --path . --max-fps 60 --resolution 1600x900 tools/foto_poblado.tscn -- C:\ruta\fotos

var carpeta := ""
var filtro := ""
var _g: GestorTierra
var _cam: Camera3D
var _foco: Node3D


func _ready() -> void:
	# Argumentos: la carpeta y, si se quiere, un trozo del nombre de las vistas que se hacen (`campanario`).
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		carpeta = String(args[0])
	if args.size() > 1:
		filtro = String(args[1])
	if carpeta == "":
		carpeta = OS.get_user_data_dir()
	DirAccess.make_dir_recursive_absolute(carpeta)
	get_tree().create_timer(240.0).timeout.connect(func():
		push_error("foto_poblado: se acabó el tiempo"); get_tree().quit(1))
	add_child((load("res://scenes/world/main_world.tscn") as PackedScene).instantiate())
	await get_tree().create_timer(7.0).timeout
	_g = get_tree().get_first_node_in_group("tierra") as GestorTierra
	var a: Asentamiento = _g.asentamientos[0]
	var arch := _g.archipielago
	var anc := a.ancla(arch)
	_foco = Node3D.new()
	add_child(_foco)
	_g.foco = _foco
	_cam = Camera3D.new()
	_cam.far = 25000.0
	add_child(_cam)
	_cam.current = true
	# [nombre, desde (local del poblado: x, alto sobre el agua, z), hacia (local)]
	for v in [["1_mar_1500m", Vector3(0, 6, 1500), Vector3(0, 8, 0)],
			["2_mar_400m", Vector3(-40, 5, 400), Vector3(0, 6, -10)],
			["3_muelle", Vector3(40, 3, 26), Vector3(10, 5, -20)],
			["4_pajaro", Vector3(-60, 120, 170), Vector3(10, 0, -10)],
			["5_calle_mayor", Vector3(-70, 4, -12), Vector3(40, 3, -12)],
			["6_fuerte", Vector3(100, 12, 40), Vector3(138, 4, 0)],
			# Desde abajo, a pie junto a la fachada: el alero no puede desaparecer.
			["7_bajo_almacen", Vector3(-80, 1.7, 12), Vector3(-74, 8, 6)],
			["8_bajo_casa_c", Vector3(-46, 1.7, -27), Vector3(-50, 4.5, -30)],
			# El alero de una casa grande de cerca: bocas de teja (cobijas y canales) y caballete.
			["9_alero", Vector3(-17, 6, 7), Vector3(-21, 7.5, 2)],
			# La iglesia de piedra y su campanario (la torre da a +x, con la pieza girada 90°).
			["10_iglesia", Vector3(42, 4, 2), Vector3(10, 10, -14)],
			["11_campanario", Vector3(24, 14, -6), Vector3(13, 15.5, -14)],
			# Escaleras de las casas de la calle de arriba, que quedan altas sobre la cuesta.
			["12_escaleras", Vector3(-28, 2.5, -9), Vector3(-37, 1.5, -18)],
			# El campanario desde abajo, por los arcos: su techo.
			["13_campanario_abajo", Vector3(22, 1.7, -11), Vector3(13, 17.2, -14)],
			# A pie junto al muro largo de la nave: el relieve de la mampostería de cerca.
			["14_muro_piedra", Vector3(8, 1.7, -3), Vector3(4, 2.5, -9)],
			# La fachada de la iglesia, al sol de la mañana, de cerca y en escorzo.
			["15_fachada_piedra", Vector3(26, 1.7, -6), Vector3(19, 3.5, -12)],
			# La campana de cerca, por un arco del campanario: sus asas, el yugo y el bronce.
			["16_campana", Vector3(17.5, 16.2, -12.0), Vector3(13, 16.0, -14)]]:
		if filtro != "" and not String(v[0]).contains(filtro):
			continue
		await _foto(a, arch, v[0], v[1], v[2])
	get_tree().quit(0)


func _foto(a: Asentamiento, arch: Archipielago, nombre: String, desde: Vector3, hacia: Vector3) -> void:
	var o := get_node("/root/Origen")
	var d := a.a_mundo(arch, Vector2(desde.x, desde.z))
	var h := a.a_mundo(arch, Vector2(hacia.x, hacia.z))
	var dl: Vector3 = o.a_local(Vector3(d.x, 0.0, d.y))
	var hl: Vector3 = o.a_local(Vector3(h.x, 0.0, h.y))
	_foco.global_position = Vector3(dl.x, 2.0, dl.z)
	# Que el gestor ponga lo que toque alrededor del nuevo foco.
	var t := 0.0
	while t < 30.0 and not _g.al_dia():
		await get_tree().process_frame
		t += get_process_delta_time()
	var y0 := maxf(Oleaje.nivel, Oleaje.nivel + _g.relieve.altura_en(d))
	_cam.global_position = Vector3(dl.x, y0 + desde.y, dl.z)
	_cam.look_at(Vector3(hl.x, Oleaje.nivel + _g.relieve.altura_en(h) + hacia.y, hl.z))
	for i in 40:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(carpeta.path_join("poblado_" + nombre + ".png"))
