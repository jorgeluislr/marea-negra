extends Node3D
## Visor de las plantas nuevas con el material del juego: la palma real, la ceiba, el almácigo, el cactus, el maguey, el plátano y la caña, y una caoba al lado
## para comparar el tamaño. Cambian de modelo con la distancia igual que en el juego (hojas sueltas
## hasta 60 m, ramilletes hasta 150 m y de ahí en adelante el impostor). Van en `MultiMesh` de una
## instancia, como en el juego, para que lleven su especie, tinte y fase de meneo (`INSTANCE_CUSTOM`).
##
##     godot --path . --max-fps 60 tools/ver_plantas.tscn
##
## Ratón izquierdo: girar. Rueda: acercar y alejar. 1 a 8: mirar a cada planta.

const PLANTAS := [[Vegetacion.PALMA_REAL, -18.0, "palma real"], [Vegetacion.SELVA, 0.0, "caoba"],
	[Vegetacion.CEIBA, 22.0, "ceiba"], [Vegetacion.ALMACIGO, 46.0, "almácigo"],
	[Vegetacion.CACTUS, 60.0, "cactus"], [Vegetacion.MAGUEY, 68.0, "maguey"],
	[Vegetacion.PLATANO, 78.0, "plátano"],
	[Vegetacion.CANA, 88.0, "caña"]]

var _cam: Camera3D
var _centro := Vector3(0, 5, 0)
var _giro := 0.6
var _alzado := 0.12
var _dist := 45.0


func _ready() -> void:
	var veg := load("res://assets/islas/vegetacion.tres") as Vegetacion
	veg.preparar()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sol := DirectionalLight3D.new()
	sol.rotation_degrees = Vector3(-50, -35, 0)
	sol.shadow_enabled = true
	sol.directional_shadow_max_distance = 250.0
	add_child(sol)
	var suelo := MeshInstance3D.new()
	var plano := PlaneMesh.new()
	plano.size = Vector2(800, 800)
	suelo.mesh = plano
	var tierra := StandardMaterial3D.new()
	tierra.albedo_color = Color(0.42, 0.45, 0.25)
	tierra.roughness = 1.0
	suelo.material_override = tierra
	add_child(suelo)
	for p in PLANTAS:
		var e: int = p[0]
		var pie := Vector3(p[1], 0, 0)
		var piezas := [[veg.malla(e), veg.material_planta(e)], [veg.malla(e), veg.material_planta_lejos(e)],
			[veg.malla_hojas(e), veg.material_hojas(e)], [veg.malla_impostor(), veg.material_impostor()]]
		for par in piezas:
			if par[0] == null:
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = par[0]
			mm.instance_count = 1
			var esc := Vector3.ONE * veg.escala
			if par[0] == veg.malla_impostor():
				esc = Vector3(Vegetacion.ANCHO[e], Vegetacion.ALTO[e], Vegetacion.ANCHO[e]) * veg.escala
			mm.set_instance_transform(0, Transform3D(Basis.from_scale(esc), pie))
			mm.set_instance_custom_data(0, Color(e / float(Vegetacion.ESPECIES), 0.5, 0.3, 0.0))
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = par[1]
			add_child(mi)
		var rotulo := Label3D.new()
		rotulo.text = p[2]
		rotulo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		rotulo.position = pie + Vector3(0, -0.5, 6)
		rotulo.font_size = 96
		add_child(rotulo)
	_cam = Camera3D.new()
	_cam.fov = 50.0
	_cam.far = 2000.0
	add_child(_cam)
	_cam.current = true
	var ayuda := Label.new()
	ayuda.text = "Ratón izquierdo: girar · Rueda: distancia · 1 palma real · 2 caoba · 3 ceiba · 4 almácigo · 5 cactus · 6 maguey · 7 plátano · 8 caña"
	ayuda.position = Vector2(16, 12)
	var capa := CanvasLayer.new()
	capa.add_child(ayuda)
	add_child(capa)
	_mirar(2)
	# `-- foto <archivo.png> [planta altura distancia alzado]`: una vista guardada, y se cierra. Sin más,
	# el pie de la ceiba de cerca.
	var args := OS.get_cmdline_user_args()
	if args.size() > 1 and args[0] == "foto":
		var cual := int(args[2]) if args.size() > 2 else 2
		_centro = Vector3(PLANTAS[cual][1], float(args[3]) if args.size() > 3 else 1.5, 0)
		_dist = float(args[4]) if args.size() > 4 else 12.0
		_alzado = float(args[5]) if args.size() > 5 else 0.2
		for i in 20:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(args[1])
		get_tree().quit()


func _mirar(i: int) -> void:
	var e: int = PLANTAS[i][0]
	_centro = Vector3(PLANTAS[i][1], Vegetacion.ALTO[e] * 0.25, 0)


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT):
		_giro -= ev.relative.x * 0.006
		_alzado = clampf(_alzado + ev.relative.y * 0.004, -0.05, 1.4)
	elif ev is InputEventMouseButton and ev.pressed:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP:
			_dist = maxf(4.0, _dist / 1.12)
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_dist = minf(1500.0, _dist * 1.12)
	elif ev is InputEventKey and ev.pressed and ev.keycode >= KEY_1 and ev.keycode <= KEY_8:
		_mirar(ev.keycode - KEY_1)


func _process(_delta: float) -> void:
	var dir := Vector3(cos(_alzado) * sin(_giro), sin(_alzado), cos(_alzado) * cos(_giro))
	_cam.global_position = _centro + dir * _dist + Vector3(0, 1.5, 0)
	_cam.look_at(_centro)
	DisplayServer.window_set_title("Plantas — a %.0f m" % _dist)
