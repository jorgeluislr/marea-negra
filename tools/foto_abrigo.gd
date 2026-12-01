extends Node

## Fotografía el ABRIGO de la tierra: la mar junto a una costa a sotavento, con el abrigo y sin él.
##
##     godot --path . --max-fps 60 tools/foto_abrigo.tscn -- C:\ruta\donde\dejar\las\fotos [fuerza]
##
## Lleva el barco al Sir Francis Drake Channel (el cero del mapa), al sur de Tortola, y pone el viento
## del NORTE: la costa sur de Tortola queda a sotavento —el caso que vio el usuario, las olas saliendo
## de la playa hacia el mar— y la norte a barlovento, con el Atlántico detrás. Cinco encuadres, cada uno
## con el mapa de la costa —abrigo y olas de orilla— (`con`) y sin él (`sin`):
##
## - `ras`: a ras de agua en el canal, mirando a la costa de sotavento;
## - `alto`: desde 120 m sobre el canal, para ver cómo crece la mar al alejarse de la costa;
## - `barlovento`: la costa norte, donde la mar tiene que seguir entera;
## - `rompiente`: la misma orilla de cerca, donde las olas de orilla rompen;
## - `buceo`: bajo el agua, mirando el fondo marino (arena y coral).
##
## **Con ventana, no `--headless`**: sin render las capturas salen en negro.

const COSTA_SUR := Vector2(0.0, -196.0)    # absoluta, medida por `mundo/abrigo`
const COSTA_NORTE := Vector2(0.0, -604.0)

var carpeta := ""
var fuerza := 1.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		carpeta = String(args[0])
	if args.size() > 1:
		fuerza = float(args[1])
	if carpeta == "":
		carpeta = OS.get_user_data_dir()
	get_tree().create_timer(240.0).timeout.connect(func():
		push_error("foto_abrigo: se acabó el tiempo"); get_tree().quit(1))
	Ajustes.ruta = "user://ajustes_herramienta.cfg"
	Ajustes.de_fabrica()
	var esc := load("res://scenes/world/main_world.tscn") as PackedScene
	add_child(esc.instantiate())
	await get_tree().create_timer(4.0).timeout
	Viento.direccion_base = Vector3(0, 0, 1)
	Viento.variacion_fuerza = 0.0
	Viento.bamboleo_dir = 0.0
	Viento.fuerza_base = fuerza
	var barco := get_tree().get_first_node_in_group("barco_activo") as Node3D
	if barco != null:
		barco.set("anclado", true)
	# El barco en mitad del canal, 260 m al sur de la costa de sotavento.
	Origen.llevar_a(COSTA_SUR + Vector2(0, 260))
	await get_tree().process_frame
	await get_tree().process_frame
	Oleaje.asentar()
	# Que cargue la tierra y que el hilo del oleaje haga el mapa de abrigo alrededor del barco.
	var tierra := get_tree().get_first_node_in_group("tierra")
	for i in 600:
		await get_tree().process_frame
		if tierra != null and tierra.call("al_dia") and Oleaje.abrigo != null and i > 120:
			break
	print("mapa de abrigo: %s, tierra al día: %s" % [Oleaje.abrigo != null,
		tierra.call("al_dia") if tierra != null else false])

	for vista in [
			{"n": "ras", "cam": COSTA_SUR + Vector2(-160, 150), "alt": 2.5, "mira": COSTA_SUR + Vector2(40, 0), "malt": 2.0},
			{"n": "alto", "cam": COSTA_SUR + Vector2(-260, 420), "alt": 120.0, "mira": COSTA_SUR + Vector2(0, 120), "malt": 0.0},
			{"n": "barlovento", "cam": COSTA_NORTE + Vector2(-160, -150), "alt": 2.5, "mira": COSTA_NORTE + Vector2(40, 0), "malt": 2.0},
			{"n": "rompiente", "cam": COSTA_NORTE + Vector2(-45, -70), "alt": 7.0, "mira": COSTA_NORTE + Vector2(10, 0), "malt": 0.0},
			{"n": "buceo", "cam": COSTA_NORTE + Vector2(0, -60), "alt": -1.2, "mira": COSTA_NORTE + Vector2(5, -40), "malt": -6.0}]:
		var cam := Camera3D.new()
		add_child(cam)
		cam.fov = 60.0
		cam.far = 25000.0
		cam.make_current()
		var c: Vector2 = vista["cam"]
		var mi: Vector2 = vista["mira"]
		cam.global_position = Vector3(c.x - Origen.x, Oleaje.nivel + float(vista["alt"]), c.y - Origen.z)
		cam.look_at(Vector3(mi.x - Origen.x, Oleaje.nivel + float(vista["malt"]), mi.y - Origen.z), Vector3.UP)
		for con in [true, false]:
			Oleaje.abrigo_activo = con
			for i in 20:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var nombre := "abrigo_%s_%s.png" % [vista["n"], "con" if con else "sin"]
			get_viewport().get_texture().get_image().save_png(carpeta.path_join(nombre))
			print("FOTO %s   (fetch bajo la cámara %.0f m)" % [nombre,
				Oleaje.fetch_en(Vector2(c.x - Origen.x, c.y - Origen.z))])
		cam.queue_free()
	Oleaje.abrigo_activo = true
	get_tree().quit(0)
