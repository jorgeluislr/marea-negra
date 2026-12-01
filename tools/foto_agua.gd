extends Node

## Fotografía la ÓPTICA del agua (29-11-2026): el camino del sol, el casco y un cuerpo a través de la
## lámina, la playa a ras y bajo el agua.
##
##     godot --path . --max-fps 60 tools/foto_agua.tscn -- C:\ruta\donde\dejar\las\fotos
##
## En la playa norte de Anegada, con el alisio. **Con ventana, no `--headless`.**

const ORILLA := Vector2(2106.2, -3352.5)

var carpeta := ""


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	carpeta = String(args[0]) if args.size() > 0 else OS.get_user_data_dir()
	get_tree().create_timer(170.0).timeout.connect(func():
		push_error("foto_agua: se acabó el tiempo"); get_tree().quit(1))
	Ajustes.ruta = "user://ajustes_herramienta.cfg"
	Ajustes.de_fabrica()
	add_child((load("res://scenes/world/main_world.tscn") as PackedScene).instantiate())
	await get_tree().create_timer(5.0).timeout
	Viento.direccion_base = Vector3(-1, 0, 0)
	Viento.variacion_fuerza = 0.0
	Viento.bamboleo_dir = 0.0
	Viento.fuerza_base = 0.8
	var barco := get_tree().get_first_node_in_group("barco_activo") as Node3D
	barco.set("anclado", true)
	Origen.llevar_a(ORILLA + Vector2(0, -60))
	await get_tree().process_frame
	Oleaje.asentar()
	var tierra := get_tree().get_first_node_in_group("tierra")
	for i in 900:
		await get_tree().process_frame
		if i > 240 and tierra.call("al_dia") and Oleaje.abrigo != null:
			break
	var cuerpo := MeshInstance3D.new()
	var capsula := CapsuleMesh.new()
	capsula.radius = 0.3
	capsula.height = 1.8
	cuerpo.mesh = capsula
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75, 0.5, 0.35)
	cuerpo.material_override = mat
	add_child(cuerpo)
	var b := barco.global_position
	cuerpo.global_position = Vector3(b.x + 9.0, Oleaje.nivel - 0.45, b.z + 2.0)
	cuerpo.rotation_degrees = Vector3(90, 30, 0)
	await _foto("casco", b + Vector3(15, 3.0, 6), b + Vector3(3, -0.8, 0))
	await _foto("nadador", cuerpo.global_position + Vector3(2.6, 2.4, 2.6), cuerpo.global_position)
	await _foto("buceo_casco", _a_media_agua(b + Vector3(6, 0, 3)), b + Vector3(0, -1.2, 0))
	await _foto("buceo_fondo", _a_media_agua(b + Vector3(10, 0, -12)), _a_media_agua(b + Vector3(4, 0, 0)) + Vector3(0, -0.2, 0))
	await _foto("linea", b + Vector3(10, 0.0, 6), b + Vector3(0, 0.3, 0), true)
	await _foto("playa", Vector3(ORILLA.x + 12.0 - Origen.x, Oleaje.nivel + 2.0, ORILLA.y - 30.0 - Origen.z),
		Vector3(ORILLA.x - Origen.x, Oleaje.nivel + 1.0, ORILLA.y + 10.0 - Origen.z))
	var cielo := get_tree().get_first_node_in_group("cielo")
	cielo.hora_fija = 16.8
	for i in 40:
		await get_tree().process_frame
	var luz := find_children("*", "DirectionalLight3D", true, false)[0] as DirectionalLight3D
	var al_sol := Vector3(luz.global_basis.z.x, 0, luz.global_basis.z.z).normalized()
	await _foto("sol", b - al_sol * 45.0 + Vector3(0, 5, 0), b + al_sol * 30.0 + Vector3(0, -6, 0))
	get_tree().quit(0)


## `en_la_lamina`: la cámara a la altura de la ola, para ver la línea del agua cruzando la pantalla.
func _foto(nombre: String, desde: Vector3, hasta: Vector3, en_la_lamina := false) -> void:
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 60.0
	cam.far = 25000.0
	cam.global_position = desde
	cam.look_at(hasta, Vector3.UP)
	cam.make_current()
	for i in 25:
		await get_tree().process_frame
		if en_la_lamina:
			cam.global_position.y = Oleaje.altura_en(Vector2(desde.x, desde.z)) + 0.01
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(carpeta.path_join("agua_%s.png" % nombre))
	print("FOTO agua_%s.png" % nombre)
	cam.queue_free()


## A media altura entre el lecho y la lámina: con una cota fija la cámara acababa bajo el lecho (a 60 m de
## esta playa hay 1,5 m) y la foto salía vacía.
func _a_media_agua(p: Vector3) -> Vector3:
	var rel: Relieve = get_tree().get_first_node_in_group("tierra").get("relieve")
	var fondo := rel.altura_en(Vector2(p.x + Origen.x, p.z + Origen.z))
	return Vector3(p.x, Oleaje.nivel + 0.45 * minf(fondo, -0.4), p.z)
