extends Node
## Foto del menú de ajustes a 1280 × 720, sobre fondo oscuro, para ver si cabe y cómo queda.
##
##     godot --path . --max-fps 60 --windowed --resolution 1280x720 tools/foto_menu_ajustes.tscn -- <archivo.png> [página]

func _ready() -> void:
	Ajustes.ruta = "user://ajustes_herramienta.cfg"
	Ajustes.de_fabrica()
	var fondo := ColorRect.new()
	fondo.color = Color(0.1, 0.12, 0.15)
	fondo.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fondo)
	var centro := CenterContainer.new()
	centro.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centro)
	var menu := (load("res://scenes/ui/menu_ajustes.tscn") as PackedScene).instantiate()
	centro.add_child(menu)
	# La página que se pida después del archivo ("Graficos", "Controles"…); sin ella, la lista.
	var args0 := OS.get_cmdline_user_args()
	menu.call("abrir", args0[1] if args0.size() > 1 else "")
	for i in 20:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var args := OS.get_cmdline_user_args()
	get_viewport().get_texture().get_image().save_png(args[0] if not args.is_empty() else "user://menu_ajustes.png")
	get_tree().quit()
