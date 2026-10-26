extends Node
## Fotos de la vegetación en sitios reales, para elegir la escala de las plantas y ver las tres
## distancias (malla, impostor, color de la tierra).
##
##     godot --path . --max-fps 150 --windowed --resolution 1600x900 tools/foto_vegetacion.tscn -- <carpeta> [escala]
##
## `escala` es la de las plantas (`Vegetacion.escala`; 1 = tamaño real); sin ella, la del recurso.
## Se pone ANTES de montar el mundo, para que todas las celdas se pueblen con ella. Guarda
## `<carpeta>/<sitio>_<escala>.png`.

## [nombre, cámara (lat, lon, altura m de juego), mira (lat, lon, altura)]
const SITIOS := [
	["tortola_cerca", Vector3(18.400, -64.625, 4.0), Vector3(18.430, -64.625, 12.0)],
	["tortola_media", Vector3(18.370, -64.625, 6.0), Vector3(18.430, -64.625, 15.0)],
	["tortola_lejos", Vector3(18.300, -64.625, 8.0), Vector3(18.430, -64.625, 15.0)],
	["cuba_sierra_maestra", Vector3(19.80, -76.84, 15.0), Vector3(19.99, -76.84, 60.0)],
]


func _ready() -> void:
	get_tree().create_timer(400.0).timeout.connect(func():
		push_error("foto_vegetacion: se acabó el tiempo"); get_tree().quit(1))
	var args := OS.get_cmdline_user_args()
	var carpeta := args[0] if args.size() > 0 else "user://"
	var veg := load("res://assets/islas/vegetacion.tres") as Vegetacion
	if args.size() > 1:
		veg.escala = float(args[1])
	add_child((load("res://scenes/world/main_world.tscn") as PackedScene).instantiate())
	await get_tree().create_timer(7.0).timeout
	var g := get_tree().get_first_node_in_group("tierra") as GestorTierra
	var o := get_node("/root/Origen")
	var arch: Archipielago = g.archipielago
	var cam := Camera3D.new()
	cam.far = 25000.0
	cam.fov = 55.0
	add_child(cam)
	var foco := Node3D.new()
	add_child(foco)
	for s in SITIOS:
		var desde: Vector3 = s[1]
		var hacia: Vector3 = s[2]
		var p := arch.de_lat_lon(desde.x, desde.y)
		var q := arch.de_lat_lon(hacia.x, hacia.y)
		# El barco, 80 m a un lado y fuera de la vista: si no, la cámara cae dentro de su vela.
		o.llevar_a(p + Vector2(80, 0))
		await get_tree().process_frame
		cam.global_position = o.a_local(Vector3(p.x, Oleaje.nivel + desde.z, p.y))
		cam.look_at(o.a_local(Vector3(q.x, Oleaje.nivel + hacia.z, q.y)))
		# El mundo se carga alrededor de la CÁMARA, no del barco.
		foco.global_position = cam.global_position
		g.foco = foco
		await _hasta_quieto(g, 60.0)
		# Las cámaras del barco se hacen `current` cada frame: quietas, y sin HUD en la foto.
		for c in get_tree().root.find_children("*", "Camera3D", true, false):
			if c != cam:
				c.process_mode = Node.PROCESS_MODE_DISABLED
		for capa in get_tree().root.find_children("*", "CanvasLayer", true, false):
			(capa as CanvasLayer).visible = false
		cam.current = true
		for i in 30:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(
			carpeta.path_join("%s_%.2f.png" % [s[0], veg.escala]))
	# Primer plano de cada especie: la primera que aparezca en las celdas de Tortola (la palmera, la
	# más cercana al mar), vista desde 1,6 veces su alto y a 2 m del suelo, mirando a media altura.
	var tor := arch.de_lat_lon(18.43, -64.625)
	var c0 := g.relieve.celda_de(tor) - Vector2i(1, 1)
	var nombres := ["palmera", "mangle", "selva", "matorral"]
	var hechas := 0
	for e in 4:
		var mejor := Vector3.ZERO
		var esquina := Vector2.ZERO
		for dz in 3:
			for dx in 3:
				if mejor != Vector3.ZERO and e != Vegetacion.PALMERA and e != Vegetacion.MATORRAL:
					break
				var c := c0 + Vector2i(dx, dz)
				if not g.relieve.tiene(c):
					continue
				var datos := veg.poblar(g.relieve, c)
				var pts: PackedVector3Array = datos["puntos"]
				var esp: PackedByteArray = datos["especies"]
				for i in pts.size():
					if esp[i] == e and (mejor == Vector3.ZERO or ((e == Vegetacion.PALMERA or e == Vegetacion.MATORRAL) and pts[i].y < mejor.y)):
						mejor = pts[i]
						esquina = Vector2(c.x, c.y) * g.relieve.celda
		if mejor == Vector3.ZERO:
			print("foto_vegetacion: no hay %s en Tortola" % nombres[e])
			continue
		var alto: float = Vegetacion.ALTO[e] * veg.escala
		var pie := Vector3(esquina.x + mejor.x, Oleaje.nivel + mejor.y, esquina.y + mejor.z)
		o.llevar_a(Vector2(pie.x, pie.z) + Vector2(80, 60))
		await get_tree().process_frame
		var pie_l: Vector3 = o.a_local(pie)
		# A 2 m sobre el SUELO de donde está la cámara: a 2 m sobre el pie de la planta, en una ladera
		# quedaba enterrada, y desde dentro el terreno no se dibuja (salían troncos flotando).
		var donde := Vector2(pie.x - 1.6 * alto - 3.0, pie.z)
		var suelo := maxf(g.relieve.altura_en(donde), 0.0) + Oleaje.nivel
		cam.global_position = o.a_local(Vector3(donde.x, suelo + 2.0, donde.y))
		cam.look_at(pie_l + Vector3(0, 0.5 * alto, 0))
		foco.global_position = cam.global_position
		g.foco = foco
		await _hasta_quieto(g, 60.0)
		cam.current = true
		for i in 30:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(
			carpeta.path_join("%s_primer_plano_%.2f.png" % [nombres[e], veg.escala]))
		hechas += 1
	print("foto_vegetacion: %d fotos en %s (escala %.2f)" % [SITIOS.size() + hechas, carpeta, veg.escala])
	get_tree().quit()


func _hasta_quieto(g: GestorTierra, tope: float) -> void:
	var t := 0.0
	while t < tope:
		await get_tree().process_frame
		t += get_process_delta_time()
		if t > 2.0 and g.al_dia():
			return
