extends Node
## Fotos del terreno de Tortola desde los mismos sitios, para comparar texturas: la playa desde el agua,
## una ladera de hierba y su suelo a la altura del personaje, la pendiente más empinada cerca, y de
## cerca la arena de la playa y el suelo del bosque.
##
##     godot --path . --max-fps 60 --windowed --resolution 1600x900 tools/foto_terreno.tscn -- <carpeta> <prefijo>
##
## Guarda `<carpeta>/<prefijo>_<sitio>.png` y una hoja con todas, `<carpeta>/<prefijo>.png`. Un tercer
## argumento `solo=linde,arena` saca solo esos sitios, `nombre=valor` cambia un parámetro del shader y
## `tex:nombre=res://...` una de sus texturas.

const TORTOLA := Vector2(18.43, -64.62)

# Se guarda la referencia: si no, la caché suelta el material y la escena lo vuelve a leer de disco sin el cambio.
var _sol := {}
var _mat_tierra := load("res://assets/islas/tierra.tres") as ShaderMaterial


func _ready() -> void:
	get_tree().create_timer(300.0).timeout.connect(func():
		push_error("foto_terreno: se acabó el tiempo"); get_tree().quit(1))
	var args := OS.get_cmdline_user_args()
	var carpeta := args[0] if args.size() > 0 else "user://"
	var prefijo := args[1] if args.size() > 1 else "terreno"
	var solo := PackedStringArray()
	# `solo=linde,arena` saca solo esos sitios; `nombre=valor` cambia un parámetro del shader del terreno.
	for a in args.slice(2):
		if a.begins_with("solo="):
			solo = a.trim_prefix("solo=").split(",")
		elif a.begins_with("sol:"):
			# `sol:directional_shadow_split_1=0.2` cambia una propiedad del sol, para comparar sombras.
			_sol[a.get_slice("=", 0).trim_prefix("sol:")] = float(a.get_slice("=", 1))
		elif a.begins_with("tex:"):
			# `tex:arena=res://...jpg` cambia una textura del terreno.
			_mat_tierra.set_shader_parameter(a.get_slice("=", 0).trim_prefix("tex:"), load(a.get_slice("=", 1)))
		elif "=" in a:
			_mat_tierra.set_shader_parameter(a.get_slice("=", 0), float(a.get_slice("=", 1)))
	add_child((load("res://scenes/world/main_world.tscn") as PackedScene).instantiate())
	await get_tree().create_timer(7.0).timeout
	for luz in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
		for k in _sol:
			luz.set(k, _sol[k])
	var g := get_tree().get_first_node_in_group("tierra") as GestorTierra
	var o := get_node("/root/Origen")
	var rel: Relieve = g.relieve
	var centro: Vector2 = g.archipielago.de_lat_lon(TORTOLA.x, TORTOLA.y)
	var ladera := _buscar(rel, centro, func(h, pend): return h > 8.0 and h < 30.0 and pend > 0.06 and pend < 0.16)
	var roca := _buscar(rel, centro, func(h, pend): return h > 3.0 and pend > 0.3)
	# La linde de la hojarasca con la hierba donde la decide la PENDIENTE (la de `Vegetacion`): en plena
	# mancha de selva, justo en la pendiente del matorral.
	var veg: Vegetacion = g.vegetacion
	var linde := _buscar(rel, centro, func(h, pend, p): return h > veg.cota_orilla + 2.0 \
		and absf(pend - veg.pendiente_matorral) < 0.01 and veg.ruido(p) > 0.75)
	# [nombre, dónde está la cámara (absoluto, x-z), su altura sobre el suelo o el agua, a dónde mira]
	var sitios := [
		["playa", Vector2(0, -160), 3.0, Vector3(0, 2.0, -200)],
		["ladera", ladera[0] - ladera[1] * 14.0, 1.7, Vector3(ladera[0].x, 2.0, ladera[0].y)],
		["suelo", ladera[0] - ladera[1] * 3.0, 1.7, Vector3(ladera[0].x, 0.0, ladera[0].y)],
		["roca", roca[0] - roca[1] * 16.0, 1.7, Vector3(roca[0].x, 3.0, roca[0].y)],
		# De cerca, donde más se nota la repetición de la baldosa: la arena de la playa mirando a lo
		# largo de ella, y el suelo del bosque más espeso (el de `presupuesto_mundo -- vegetacion bosque`).
		["arena", Vector2(0, -199), 1.7, Vector3(40, -0.5, -199)],
		["hojarasca", Vector2(-249, -201), 1.7, Vector3(-235, -0.5, -201)],
		# La playa a lo largo desde algo más alto, donde se ve si la arena se repite.
		["playa_larga", Vector2(0, -199), 4.0, Vector3(60, -1.0, -199)],
		# El bosque desde la altura de la cámara del barco, para ver los cortes de las cascadas de sombra.
		["alto", Vector2(-249, -201), 9.0, Vector3(-215, -1.0, -201)],
		["linde", linde[0] - linde[1].orthogonal() * 7.0, 1.7, Vector3(linde[0].x, 0.0, linde[0].y)],
		["roca_cerca", roca[0] - roca[1] * 6.0, 3.5, Vector3(roca[0].x, 0.0, roca[0].y)],
	]
	if not solo.is_empty():
		sitios = sitios.filter(func(s): return s[0] in solo)
	var cam := Camera3D.new()
	cam.far = 25000.0
	cam.fov = 60.0
	add_child(cam)
	var foco := Node3D.new()
	add_child(foco)
	var hoja := Image.create(800 * 2, 450 * ceili(sitios.size() / 2.0), false, Image.FORMAT_RGBA8)
	for i in sitios.size():
		var s: Array = sitios[i]
		var p: Vector2 = s[1]
		o.llevar_a(p + Vector2(120, 120))
		await get_tree().process_frame
		var suelo := maxf(rel.altura_en(p), 0.0) + Oleaje.nivel
		cam.global_position = o.a_local(Vector3(p.x, suelo + float(s[2]), p.y))
		var mira: Vector3 = s[3]
		var suelo_mira := maxf(rel.altura_en(Vector2(mira.x, mira.z)), 0.0) + Oleaje.nivel
		cam.look_at(o.a_local(Vector3(mira.x, suelo_mira + mira.y, mira.z)))
		foco.global_position = cam.global_position
		g.foco = foco
		var t := 0.0
		while t < 60.0 and not (t > 2.0 and g.al_dia()):
			await get_tree().process_frame
			t += get_process_delta_time()
		for c in get_tree().root.find_children("*", "Camera3D", true, false):
			if c != cam:
				c.process_mode = Node.PROCESS_MODE_DISABLED
		for capa in get_tree().root.find_children("*", "CanvasLayer", true, false):
			(capa as CanvasLayer).visible = false
		cam.current = true
		for k in 30:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(carpeta.path_join("%s_%s.png" % [prefijo, s[0]]))
		img.resize(800, 450)
		img.convert(Image.FORMAT_RGBA8)
		hoja.blit_rect(img, Rect2i(0, 0, 800, 450), Vector2i((i % 2) * 800, (i / 2) * 450))
	hoja.save_png(carpeta.path_join("%s.png" % prefijo))
	print("foto_terreno: ", carpeta.path_join("%s.png" % prefijo))
	get_tree().quit()


## El punto de Tortola (rejilla de 6 m alrededor del centro) que cumple `vale(altura, pendiente)` más
## cerca del centro, y la dirección cuesta arriba (unitaria, x-z) en él.
func _buscar(rel: Relieve, centro: Vector2, vale: Callable) -> Array:
	var mejor := [centro + Vector2(0, -300), Vector2(0, -1)]
	var dmin := INF
	for dz in range(-120, 121):
		for dx in range(-160, 161):
			var p := centro + Vector2(dx, dz) * 6.0
			var h := rel.altura_en(p)
			if h <= 0.0:
				continue
			var gx := rel.altura_en(p + Vector2(2, 0)) - rel.altura_en(p - Vector2(2, 0))
			var gz := rel.altura_en(p + Vector2(0, 2)) - rel.altura_en(p - Vector2(0, 2))
			var pend := 1.0 - Vector3(-gx, 4.0, -gz).normalized().y
			var vale_aqui: bool = vale.call(h, pend, p) if vale.get_argument_count() == 3 else vale.call(h, pend)
			if vale_aqui and p.distance_to(centro) < dmin:
				dmin = p.distance_to(centro)
				var arriba := Vector2(gx, gz)
				mejor = [p, arriba.normalized() if arriba.length() > 1e-4 else Vector2(0, -1)]
	return mejor
