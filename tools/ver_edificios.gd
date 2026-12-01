extends Node3D
## Visor de los edificios del poblado con el material del juego (`KitPoblado` danés): un ejemplar de cada
## tipo en fila sobre un suelo llano, para mirar sus texturas y su relieve de cerca. Como el de plantas
## (`ver_plantas.tscn`), y además se puede ANDAR entre ellos: los edificios llevan colisión de su malla.
##
##     godot --path . --max-fps 60 tools/ver_edificios.tscn
##
## Mirar: ratón izquierdo gira, rueda acerca, 1 a 9 mira a cada edificio.
## Andar (Tab entra y sale): WASD, ratón para mirar, Mayúsculas corre, Espacio salta.
## Q / E: baja / sube el sol. T: teja de Meshy o de Poly Haven ampliada (`poly_teja_arabe`, solo la textura). Esc: suelta el ratón.
##
##     godot --path . --max-fps 60 --resolution 1600x900 tools/ver_edificios.tscn -- foto <archivo.png> [edificio distancia alzado giro desplazamiento_x] [poly]

const KIT := "res://assets/poblados/kit_danes.tres"
const TIPOS := ["casa_a", "casa_b", "casa_c", "almacen", "iglesia", "fuerte", "torre", "canon_costa"]
const NOMBRES := {"casa_a": "casa A (dos plantas)", "casa_b": "casa B (soportal)", "casa_c": "casa C (tablas)",
	"almacen": "almacén", "iglesia": "iglesia", "fuerte": "fuerte", "torre": "torre vigía", "canon_costa": "cañón de costa"}
## Hueco entre edificios (m).
const HUECO := 12.0
const ALTO_OJOS := 1.6
const VELOCIDAD := 1.5
const CORRER := 4.5
const SALTO := 4.0

var _cam: Camera3D
var _sol: DirectionalLight3D
var _ayuda: Label
var _centros: Array[Vector3] = []
var _altos: Array[float] = []
var _centro := Vector3.ZERO
var _giro := 0.6
var _alzado := 0.25
var _dist := 30.0
var _a_pie := false
var _cuerpo: CharacterBody3D
var _cabeceo := 0.0
var _elev_sol := 40.0
var _kit: KitPoblado
var _mallas: Array[MeshInstance3D] = []
var _material_poly: ShaderMaterial
var _poly := false


func _ready() -> void:
	var kit := load(KIT) as KitPoblado
	_kit = kit
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	_sol = DirectionalLight3D.new()
	_sol.shadow_enabled = true
	_sol.directional_shadow_max_distance = 200.0
	add_child(_sol)
	_poner_sol()
	# Suelo llano con colisión.
	var suelo := StaticBody3D.new()
	var forma := CollisionShape3D.new()
	forma.shape = WorldBoundaryShape3D.new()
	suelo.add_child(forma)
	var plano := MeshInstance3D.new()
	plano.mesh = PlaneMesh.new()
	(plano.mesh as PlaneMesh).size = Vector2(1000, 1000)
	var tierra := StandardMaterial3D.new()
	tierra.albedo_color = Color(0.62, 0.55, 0.42)
	tierra.roughness = 1.0
	plano.material_override = tierra
	suelo.add_child(plano)
	add_child(suelo)
	# Los edificios en fila a lo largo de x, la fachada (+z) hacia la cámara.
	var x := 0.0
	for tipo in TIPOS:
		var hu := kit.huella(tipo)
		x += hu.x * 0.5
		var malla := kit.malla(tipo)
		var mi := MeshInstance3D.new()
		mi.mesh = malla
		mi.material_override = kit.material()
		mi.position = Vector3(x, 0, 0)
		add_child(mi)
		_mallas.append(mi)
		var cuerpo := StaticBody3D.new()
		var cf := CollisionShape3D.new()
		cf.shape = malla.create_trimesh_shape()
		cuerpo.add_child(cf)
		cuerpo.position = mi.position
		add_child(cuerpo)
		var alto := malla.get_aabb().end.y
		_centros.append(Vector3(x, alto * 0.4, 0))
		_altos.append(alto)
		var rotulo := Label3D.new()
		rotulo.text = NOMBRES[tipo]
		rotulo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		rotulo.position = Vector3(x, 0.4, hu.y * 0.5 + 4.0)
		rotulo.font_size = 160
		rotulo.outline_size = 24
		add_child(rotulo)
		x += hu.x * 0.5 + HUECO
	_cam = Camera3D.new()
	_cam.fov = 60.0
	_cam.far = 3000.0
	add_child(_cam)
	_cam.current = true
	_cuerpo = CharacterBody3D.new()
	var capsula := CollisionShape3D.new()
	capsula.shape = CapsuleShape3D.new()
	(capsula.shape as CapsuleShape3D).radius = 0.3
	(capsula.shape as CapsuleShape3D).height = 1.75
	capsula.position.y = 0.875
	_cuerpo.add_child(capsula)
	_cuerpo.floor_snap_length = 0.3
	add_child(_cuerpo)
	_ayuda = Label.new()
	_ayuda.position = Vector2(16, 12)
	var capa := CanvasLayer.new()
	capa.add_child(_ayuda)
	add_child(capa)
	_mirar(0)
	_rotular()
	# `-- foto <archivo.png> [edificio distancia alzado giro] [poly]`: una vista guardada, y se cierra.
	var args := OS.get_cmdline_user_args()
	if args.size() > 1 and args[0] == "foto":
		_mirar(int(args[2]) if args.size() > 2 else 4)
		if args.size() > 3:
			_dist = float(args[3])
		if args.size() > 4:
			_alzado = float(args[4])
		if args.size() > 5:
			_giro = float(args[5])
		if args.size() > 6 and args[6].is_valid_float():
			_centro.x += float(args[6])
		if "poly" in args:
			_cambiar_teja()
		for i in TIPOS.size():
			print("triangulos %s: %d" % [TIPOS[i], (_mallas[i].mesh as ArrayMesh).surface_get_array_len(0) / 3])
		for i in 30:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(args[1])
		get_tree().quit()


func _poner_sol() -> void:
	_sol.rotation_degrees = Vector3(-_elev_sol, -35.0, 0.0)


func _mirar(i: int) -> void:
	if i >= _centros.size():
		return
	_centro = _centros[i]
	_dist = maxf(15.0, _altos[i] * 2.2)


func _rotular() -> void:
	if _a_pie:
		_ayuda.text = "A PIE · WASD andar · Mayús correr · Espacio saltar · Tab volver · Q/E sol (%.0f°)" % _elev_sol
	else:
		var lista := ""
		for i in TIPOS.size():
			lista += " · %d %s" % [i + 1, NOMBRES[TIPOS[i]]]
		_ayuda.text = "Ratón izq. girar · Rueda distancia · Tab andar · Q/E sol (%.0f°) · T teja: %s%s" % [_elev_sol, "Poly Haven" if _poly else "Meshy", lista]


func _cambiar_modo() -> void:
	_a_pie = not _a_pie
	if _a_pie:
		# Se baja delante de lo que se miraba, de cara a ello.
		var desde := _cam.global_position
		var pie := Vector3(desde.x, 0.0, desde.z)
		var hacia := Vector3(_centro.x, 0.0, _centro.z) - pie
		if hacia.length() > 12.0:
			pie += hacia - hacia.normalized() * 12.0
		_cuerpo.global_position = pie + Vector3(0, 0.05, 0)
		_cuerpo.velocity = Vector3.ZERO
		_cuerpo.rotation.y = atan2(-hacia.x, -hacia.z)
		_cabeceo = 0.0
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		_centro = _cuerpo.global_position + Vector3(0, ALTO_OJOS, 0)
		_dist = 8.0
		_giro = _cuerpo.rotation.y
		_alzado = 0.2
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_rotular()


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo:
		match ev.keycode:
			KEY_TAB:
				_cambiar_modo()
				return
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				return
			KEY_T:
				_cambiar_teja()
				return
			KEY_Q, KEY_E:
				_elev_sol = clampf(_elev_sol + (-5.0 if ev.keycode == KEY_Q else 5.0), 2.0, 88.0)
				_poner_sol()
				_rotular()
				return
		if not _a_pie and ev.keycode >= KEY_1 and ev.keycode <= KEY_9:
			_mirar(ev.keycode - KEY_1)
	if _a_pie:
		if ev is InputEventMouseButton and ev.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif ev is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_cuerpo.rotation.y -= ev.relative.x * 0.0025
			_cabeceo = clampf(_cabeceo - ev.relative.y * 0.0025, -1.45, 1.45)
		return
	if ev is InputEventMouseMotion and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT):
		_giro -= ev.relative.x * 0.006
		_alzado = clampf(_alzado + ev.relative.y * 0.004, -0.05, 1.4)
	elif ev is InputEventMouseButton and ev.pressed:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP:
			_dist = maxf(2.0, _dist / 1.12)
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_dist = minf(1500.0, _dist * 1.12)


func _physics_process(delta: float) -> void:
	if not _a_pie:
		return
	var v := _cuerpo.velocity
	if not _cuerpo.is_on_floor():
		v.y -= 9.8 * delta
	elif Input.is_key_pressed(KEY_SPACE):
		v.y = SALTO
	var mando := Vector2(float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
		float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)))
	var rapido := CORRER if Input.is_key_pressed(KEY_SHIFT) else VELOCIDAD
	var dir := (_cuerpo.global_basis * Vector3(mando.x, 0.0, mando.y)).normalized() * rapido
	v.x = dir.x
	v.z = dir.z
	_cuerpo.velocity = v
	_cuerpo.move_and_slide()


func _process(_delta: float) -> void:
	if _a_pie:
		_cam.global_position = _cuerpo.global_position + Vector3(0, ALTO_OJOS, 0)
		_cam.global_rotation = Vector3(_cabeceo, _cuerpo.rotation.y, 0.0)
		DisplayServer.window_set_title("Edificios — a pie")
		return
	var dir := Vector3(cos(_alzado) * sin(_giro), sin(_alzado), cos(_alzado) * cos(_giro))
	_cam.global_position = _centro + dir * _dist
	_cam.look_at(_centro)
	DisplayServer.window_set_title("Edificios — a %.0f m" % _dist)


## Cambia la textura de la teja (capa 3) entre la de Meshy y la de Poly Haven ampliada a la medida del
## relieve (`blender_src/teja_poly.py`: una columna de tejas por canal). El relieve no cambia. Sus
## hiladas no van alineadas de una columna a otra: el solape del shader se apaga y lo dan sus normales.
func _cambiar_teja() -> void:
	_poly = not _poly
	if _poly and _material_poly == null:
		_material_poly = _kit.material().duplicate() as ShaderMaterial
		for mapa in [["color", "diff"], ["normal", "nor_gl"], ["arm", "arm"]]:
			var imgs: Array[Image] = []
			for nombre in KitPoblado.TEXTURAS:
				if nombre == "meshy_teja_arabe":
					nombre = "poly_teja_arabe"
				imgs.append((load("res://assets/textures/poblados/%s_%s_1k.jpg" % [nombre, mapa[1]]) as Texture2D).get_image())
			var pila := Texture2DArray.new()
			pila.create_from_images(imgs)
			_material_poly.set_shader_parameter("capas_" + mapa[0], pila)
		_material_poly.set_shader_parameter("solape_inclina", 0.0)
		_material_poly.set_shader_parameter("solape_sombra", 0.0)
	for mi in _mallas:
		mi.material_override = _material_poly if _poly else _kit.material()
	_rotular()
