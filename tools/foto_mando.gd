extends Node

## Fotografía los rótulos del HUD con mando: al timón con nombres de Xbox y de PlayStation, y a pie
## con los de PlayStation, para ver que la fuente del HUD pinta ✕ ○ □ △ y no cuadros vacíos. El
## mando se simula moviendo un stick con `parse_input_event`, y la familia se fuerza con
## `Controles.familia` porque sin mando enchufado SDL no da nombre.
##
##     godot --path . tools/foto_mando.tscn -- C:\ruta\fotos

var carpeta := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		carpeta = String(a)
	if carpeta == "":
		carpeta = OS.get_user_data_dir()
	get_tree().create_timer(90.0).timeout.connect(func():
		push_error("foto_mando: se acabó el tiempo"); get_tree().quit(1))
	add_child((load("res://scenes/world/main_world.tscn") as PackedScene).instantiate())
	await get_tree().create_timer(7.0).timeout
	var b := get_tree().get_first_node_in_group("barco_activo") as Node3D
	if b == null:
		get_tree().quit(1)
		return
	_stick()
	for f in ["xbox", "ps"]:
		Controles.familia = f
		await _foto("mando_%s_timon.png" % f)
	print("rótulos ps: ancla %s, velas %s %s, batalla %s, travesía %s, timón %s" % [
		Controles.etiqueta(&"barco_ancla"), Controles.etiqueta(&"barco_vela_delantera"),
		Controles.etiqueta(&"barco_vela_trasera"), Controles.etiqueta(&"batalla_modo"),
		Controles.etiqueta(&"barco_travesia"), Controles.etiqueta(&"general_timon_cubierta")])
	await _boton(JOY_BUTTON_Y)
	await get_tree().create_timer(1.5).timeout
	await _foto("mando_ps_a_pie.png")
	get_tree().quit(0)


func _stick() -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = JOY_AXIS_LEFT_Y
	e.axis_value = 0.9
	Input.parse_input_event(e)
	var c := e.duplicate() as InputEventJoypadMotion
	c.axis_value = 0.0
	Input.parse_input_event(c)


func _boton(cual: int) -> void:
	for p in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = cual
		e.pressed = p
		Input.parse_input_event(e)
		await get_tree().process_frame


func _foto(nombre: String) -> void:
	for i in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(carpeta.path_join(nombre))
	print("FOTO %s" % nombre)
