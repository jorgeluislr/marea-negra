extends Node

## Fotografía la rosa del HUD y la carta con el personaje A PIE: en cubierta, y en el agua a 600 m
## del barco fondeado, mirando a otro lado que la proa. Guarda la pantalla entera y un recorte de
## la rosa ampliado ×2 para ver los dibujos de cerca.
##
##     godot --path . tools/foto_a_pie.tscn -- C:\ruta\fotos

var carpeta := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		carpeta = String(a)
	if carpeta == "":
		carpeta = OS.get_user_data_dir()
	get_tree().create_timer(90.0).timeout.connect(func():
		push_error("foto_a_pie: se acabó el tiempo"); get_tree().quit(1))
	add_child((load("res://scenes/world/main_world.tscn") as PackedScene).instantiate())
	await get_tree().create_timer(7.0).timeout
	var b := get_tree().get_first_node_in_group("barco_activo") as Node3D
	if b == null:
		get_tree().quit(1)
		return
	b.call("set_ancla", true)
	await get_tree().create_timer(2.0).timeout
	await _foto("a_pie_0_timon")
	await _tecla(KEY_F)
	await get_tree().create_timer(1.0).timeout
	var j := b.get("_jugador") as Node3D
	j.rotate_y(deg_to_rad(-110.0))
	await _foto("a_pie_1_cubierta")
	await _tecla(KEY_M)
	await _foto("a_pie_2_carta_cubierta", false)
	await _tecla(KEY_M)
	b.call("hombre_al_agua", j)
	j.set_physics_process(false)
	j.global_position = b.global_position + Vector3(420.0, Oleaje.nivel - b.global_position.y, -430.0)
	await _foto("a_pie_3_lejos")
	await _tecla(KEY_M)
	await _foto("a_pie_4_carta_lejos", false)
	get_tree().quit(0)


func _tecla(k: int) -> void:
	for p in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = p
		Input.parse_input_event(e)
		await get_tree().process_frame


func _foto(nombre: String, rosa := true) -> void:
	for i in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(carpeta.path_join(nombre + ".png"))
	var r := get_tree().root.find_child("Rosa", true, false) as Control
	if rosa and r != null:
		var caja := Rect2i(r.get_global_rect().grow(30.0)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		var trozo := img.get_region(caja)
		trozo.resize(caja.size.x * 2, caja.size.y * 2, Image.INTERPOLATE_LANCZOS)
		trozo.save_png(carpeta.path_join(nombre + "_rosa.png"))
	elif not rosa:
		# La carta abierta: un recorte ×3 alrededor del centro, donde están las marcas.
		var c := img.get_size() / 2
		var trozo := img.get_region(Rect2i(c - Vector2i(160, 100), Vector2i(320, 200)))
		trozo.resize(960, 600, Image.INTERPOLATE_LANCZOS)
		trozo.save_png(carpeta.path_join(nombre + "_cerca.png"))
	print("FOTO %s" % nombre)
