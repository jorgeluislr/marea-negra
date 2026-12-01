extends Node

## Fotografía un sitio de cada tipo de costa (playa, roca, manglar), para ver el perfil de la orilla
## que pone `relieve_caribe.py` según `tipos_costa.py` (14-11-2026).
##
##     godot --path . --max-fps 60 tools/foto_costa.tscn -- C:\ruta\donde\dejar\las\fotos [sitio] [fotos]
##
## Con `fotos` > 1, cada encuadre se repite esas veces cada 0,4 s: para ver la espuma EN MOVIMIENTO, que
## en una sola foto engaña (14-11-2026). `todos` como sitio los hace todos.
##
## Por sitio, dos encuadres desde el mar: `alto` (60 m afuera, 25 m de altura, se ve el fondo en el
## agua clara) y `ras` (30 m afuera, a 2 m del agua). Los puntos de costa y la dirección al mar los
## midió `tipos_costa.py` (la costa más cercana a cada sitio y su normal). Viento del ESTE, el alisio.
##
## **Con ventana, no `--headless`**: sin render las capturas salen en negro.

const SITIOS := [
	{"n": "playa_negril", "c": Vector2(-120766.7, 740.9), "mar": Vector2(-0.997, -0.078)},
	{"n": "roca_negril", "c": Vector2(-120997.1, 1164.8), "mar": Vector2(-0.968, 0.252)},
	{"n": "roca_mona", "c": Vector2(-28911.3, 2480.3), "mar": Vector2(0.333, -0.943)},
	{"n": "manglar_jobos", "c": Vector2(-14264.4, 4128.1), "mar": Vector2(0.996, 0.094)},
	{"n": "playa_anegada", "c": Vector2(2106.2, -3352.5), "mar": Vector2(0.337, -0.941)},
]

var carpeta := ""
var solo := ""
var fotos := 1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		carpeta = String(args[0])
	if args.size() > 1:
		solo = String(args[1]) if String(args[1]) != "todos" else ""
	if args.size() > 2:
		fotos = maxi(int(args[2]), 1)
	if carpeta == "":
		carpeta = OS.get_user_data_dir()
	get_tree().create_timer(600.0).timeout.connect(func():
		push_error("foto_costa: se acabó el tiempo"); get_tree().quit(1))
	Ajustes.ruta = "user://ajustes_herramienta.cfg"
	Ajustes.de_fabrica()
	var esc := load("res://scenes/world/main_world.tscn") as PackedScene
	add_child(esc.instantiate())
	await get_tree().create_timer(4.0).timeout
	Viento.direccion_base = Vector3(-1, 0, 0)   # sopla hacia el oeste: viento del este
	Viento.variacion_fuerza = 0.0
	Viento.bamboleo_dir = 0.0
	Viento.fuerza_base = 1.0
	var barco := get_tree().get_first_node_in_group("barco_activo") as Node3D
	if barco != null:
		barco.set("anclado", true)
	var tierra := get_tree().get_first_node_in_group("tierra")
	for s in SITIOS:
		if solo != "" and s["n"] != solo:
			continue
		var c: Vector2 = s["c"]
		var mar: Vector2 = s["mar"]
		var lado := Vector2(-mar.y, mar.x)
		Origen.llevar_a(c + mar * 150.0)
		await get_tree().process_frame
		await get_tree().process_frame
		Oleaje.asentar()
		for i in 900:
			await get_tree().process_frame
			if tierra != null and tierra.call("al_dia") and Oleaje.abrigo != null and i > 180:
				break
		for vista in [
				{"n": "alto", "cam": c + mar * 60.0 + lado * 25.0, "alt": 25.0, "mira": c - mar * 5.0, "malt": 0.0},
				{"n": "ras", "cam": c + mar * 30.0 + lado * 12.0, "alt": 2.0, "mira": c - mar * 10.0, "malt": 1.0}]:
			var cam := Camera3D.new()
			add_child(cam)
			cam.fov = 60.0
			cam.far = 25000.0
			cam.make_current()
			var p: Vector2 = vista["cam"]
			var mi: Vector2 = vista["mira"]
			cam.global_position = Vector3(p.x - Origen.x, Oleaje.nivel + float(vista["alt"]), p.y - Origen.z)
			cam.look_at(Vector3(mi.x - Origen.x, Oleaje.nivel + float(vista["malt"]), mi.y - Origen.z), Vector3.UP)
			for i in 30:
				await get_tree().process_frame
			for k in fotos:
				if k > 0:
					for i in 24:
						await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var nombre := "costa_%s_%s%s.png" % [s["n"], vista["n"], "" if fotos == 1 else "_%d" % k]
				get_viewport().get_texture().get_image().save_png(carpeta.path_join(nombre))
				print("FOTO %s" % nombre)
			cam.queue_free()
	get_tree().quit(0)
