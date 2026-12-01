extends Node3D
## Fotos de estudio de los modelos de hojas sueltas (`<especie>_hojas.glb`): cada planta sola, de lado,
## con sus hojas, un primer plano de las ramitas del borde de la copa y solo la madera, para ver cómo
## se ramifica y cómo nacen las hojas. Junta las nueve en una hoja.
##
##     godot --path . --max-fps 150 --windowed --resolution 1600x900 tools/foto_planta.tscn -- <archivo.png> [cerca]
##
## Con `cerca`, solo de cerca y con el material del JUEGO (`Vegetacion.material_hojas`, con su luz de
## esfera y su meneo) sobre un suelo de arena: la copa desde un lado y una ramita a un metro.
##
## Con `palmas`, el cocotero y la palma real con el material del juego: enteras y la copa de cerca. Con
## `ceiba`, igual con la ceiba: su modelo de ramilletes y el de hojas sueltas.
##
## Con `encarar`, los ramilletes de las cuatro plantas con ramas como se ven desde un barco, arriba con
## las tarjetas como se modelaron y abajo giradas hacia la cámara (`encarar`).

const ESPECIES := ["mangle", "selva", "matorral"]
const LADO := 600


func _ready() -> void:
	get_tree().create_timer(120.0).timeout.connect(func():
		push_error("foto_planta: se acabó el tiempo"); get_tree().quit(1))
	var args := OS.get_cmdline_user_args()
	var salida := args[0] if args.size() > 0 else "user://foto_planta.png"
	get_window().size = Vector2i(LADO, LADO)
	var cerca := "cerca" in args
	var entorno := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.74, 0.86)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.6, 0.65)
	entorno.environment = env
	add_child(entorno)
	var sol := DirectionalLight3D.new()
	sol.rotation_degrees = Vector3(-50, -35, 0)
	sol.shadow_enabled = true
	add_child(sol)
	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	cam.current = true
	if cerca:
		await _de_cerca(cam, salida)
		return
	if "encarar" in args:
		await _encarar(cam, salida)
		return
	if "palmas" in args or "ceiba" in args:
		var veg := load("res://assets/islas/vegetacion.tres") as Vegetacion
		veg.preparar()
		var piezas := [[veg.malla(Vegetacion.PALMERA), veg.material_planta(Vegetacion.PALMERA)],
			[veg.malla(Vegetacion.PALMA_REAL), veg.material_planta(Vegetacion.PALMA_REAL)]]
		if "ceiba" in args:
			# El de ramilletes, sin su `desde` (en el juego empieza donde acaban las hojas sueltas).
			var ramilletes := veg.material_planta(Vegetacion.CEIBA).duplicate() as ShaderMaterial
			ramilletes.set_shader_parameter("desde", 0.0)
			piezas = [[veg.malla(Vegetacion.CEIBA), ramilletes],
				[veg.malla_hojas(Vegetacion.CEIBA), veg.material_hojas(Vegetacion.CEIBA)]]
		await _lado_a_lado(cam, salida, piezas)
		return
	var hoja := Image.create(LADO * ESPECIES.size(), LADO * 3, false, Image.FORMAT_RGBA8)
	for i in ESPECIES.size():
		var nombre: String = ESPECIES[i]
		var malla := (load("res://assets/models/vegetacion/%s_hojas.glb" % nombre) as PackedScene).instantiate()
		var mi := malla.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = load("res://assets/textures/vegetacion/%s.png" % nombre)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.texture_repeat = true
		var caja := mi.mesh.get_aabb()
		for fila in 3:
			var inst := MeshInstance3D.new()
			inst.mesh = mi.mesh if fila < 2 else _solo_madera(mi.mesh)
			inst.material_override = mat
			add_child(inst)
			var d := maxf(caja.size.y, maxf(caja.size.x, caja.size.z)) * 1.55
			var centro := caja.get_center()
			if fila == 1:
				# Primer plano: el borde de la copa del lado de la cámara, a un sexto del tamaño.
				var borde := Vector3(caja.end.x * 0.75, caja.position.y + caja.size.y * 0.7, centro.z)
				cam.global_position = borde + Vector3(d * 0.15, d * 0.03, d * 0.06)
				cam.look_at(borde)
			else:
				cam.global_position = centro + Vector3(d * 0.94, d * 0.12, d * 0.34)
				cam.look_at(centro)
			for k in 8:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.resize(LADO, LADO)
			img.convert(Image.FORMAT_RGBA8)
			hoja.blit_rect(img, Rect2i(0, 0, LADO, LADO), Vector2i(i * LADO, fila * LADO))
			inst.queue_free()
		malla.free()
	hoja.save_png(salida)
	print("foto_planta: ", salida)
	get_tree().quit()


## Dos fotos por especie con el material del juego: la copa entera de cerca y una ramita del borde.
func _de_cerca(cam: Camera3D, salida: String) -> void:
	const L := 900
	get_window().size = Vector2i(L, L)
	var veg := load("res://assets/islas/vegetacion.tres") as Vegetacion
	veg.preparar()
	var suelo := MeshInstance3D.new()
	var plano := PlaneMesh.new()
	plano.size = Vector2(200, 200)
	suelo.mesh = plano
	var arena := StandardMaterial3D.new()
	arena.albedo_color = Color(0.86, 0.79, 0.62)
	suelo.material_override = arena
	add_child(suelo)
	var hoja := Image.create(L * ESPECIES.size(), L * 2, false, Image.FORMAT_RGBA8)
	for i in ESPECIES.size():
		var e: int = i + 1     # Vegetacion: PALMERA, MANGLE, SELVA, MATORRAL
		var inst := MeshInstance3D.new()
		inst.mesh = veg.malla_hojas(e)
		inst.material_override = veg.material_hojas(e)
		add_child(inst)
		var caja := inst.mesh.get_aabb()
		var tam := maxf(caja.size.y, maxf(caja.size.x, caja.size.z))
		for fila in 2:
			if fila == 0:
				# Desde un lado, a poco más de su tamaño, a la altura de una persona.
				cam.fov = 60.0
				cam.global_position = Vector3(tam * 0.75, 1.7, tam * 0.35)
				cam.look_at(Vector3(0, caja.size.y * 0.55, 0))
			else:
				# Una ramita del borde de la copa, a un metro y pico, un poco desde abajo.
				cam.fov = 45.0
				var borde := Vector3(caja.end.x * 0.8, caja.position.y + caja.size.y * 0.72, 0.0)
				cam.global_position = borde + Vector3(0.12, -0.04, 0.05) * tam
				cam.look_at(borde)
			for k in 10:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.resize(L, L)
			img.convert(Image.FORMAT_RGBA8)
			hoja.blit_rect(img, Rect2i(0, 0, L, L), Vector2i(i * L, fila * L))
		inst.queue_free()
	hoja.save_png(salida)
	print("foto_planta: ", salida)
	get_tree().quit()


## Cada `[malla, material]` de `piezas` en una columna, de lado: entera (fila de arriba) y la copa de
## cerca, desde algo más abajo.
func _lado_a_lado(cam: Camera3D, salida: String, piezas: Array) -> void:
	const L := 800
	get_window().size = Vector2i(L, L)
	var hoja := Image.create(L * piezas.size(), L * 2, false, Image.FORMAT_RGBA8)
	for i in piezas.size():
		var inst := MeshInstance3D.new()
		inst.mesh = piezas[i][0]
		inst.material_override = piezas[i][1]
		add_child(inst)
		var caja := inst.mesh.get_aabb()
		var tam := maxf(caja.size.y, maxf(caja.size.x, caja.size.z))
		for fila in 2:
			cam.fov = 40.0
			if fila == 0:
				cam.global_position = Vector3(tam * 1.45, caja.size.y * 0.5, tam * 0.4)
				cam.look_at(Vector3(0, caja.size.y * 0.5, 0))
			else:
				var copa := Vector3(0, caja.end.y - caja.size.x * 0.35, 0)
				cam.global_position = copa + Vector3(caja.size.x * 1.1, -caja.size.x * 0.25, caja.size.x * 0.3)
				cam.look_at(copa)
			for k in 10:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.resize(L, L)
			img.convert(Image.FORMAT_RGBA8)
			hoja.blit_rect(img, Rect2i(0, 0, L, L), Vector2i(i * L, fila * L))
		inst.queue_free()
	hoja.save_png(salida)
	print("foto_planta: ", salida)
	get_tree().quit()


## La misma malla sin las hojas (meneo >= 0,6 en el alfa del color): solo la madera.
func _solo_madera(m: Mesh) -> ArrayMesh:
	var st := SurfaceTool.new()
	var am := ArrayMesh.new()
	for s in m.get_surface_count():
		var arr := m.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for t in range(0, ix.size(), 3):
			if col[ix[t]].a >= 0.6:
				continue
			for k in 3:
				st.set_normal(n[ix[t + k]])
				st.set_uv(uv[ix[t + k]])
				st.add_vertex(v[ix[t + k]])
		st.commit(am)
	return am


func _encarar(cam: Camera3D, salida: String) -> void:
	const L := 700
	get_window().size = Vector2i(L, L)
	var veg := load("res://assets/islas/vegetacion.tres") as Vegetacion
	veg.preparar()
	var especies := [Vegetacion.MANGLE, Vegetacion.SELVA, Vegetacion.MATORRAL, Vegetacion.CEIBA]
	var hoja := Image.create(L * especies.size(), L * 2, false, Image.FORMAT_RGBA8)
	for i in especies.size():
		var e: int = especies[i]
		var inst := MeshInstance3D.new()
		inst.mesh = veg.malla(e)
		add_child(inst)
		var caja := inst.mesh.get_aabb()
		var tam := maxf(caja.size.y, maxf(caja.size.x, caja.size.z))
		cam.fov = 40.0
		cam.global_position = Vector3(tam * 1.9, 2.0, tam * 0.9)
		cam.look_at(Vector3(0, caja.size.y * 0.5, 0))
		for fila in 2:
			var mat := veg.material_planta(e).duplicate() as ShaderMaterial
			mat.set_shader_parameter("desde", 0.0)
			mat.set_shader_parameter("encarar", float(fila))
			inst.material_override = mat
			for k in 10:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.resize(L, L)
			img.convert(Image.FORMAT_RGBA8)
			hoja.blit_rect(img, Rect2i(0, 0, L, L), Vector2i(i * L, fila * L))
		inst.queue_free()
	hoja.save_png(salida)
	print("foto_planta: ", salida)
	get_tree().quit()
