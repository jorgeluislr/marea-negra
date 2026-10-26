extends Node
## Cuánto cuesta cada ajuste gráfico candidato, en milisegundos de tarjeta gráfica, en tres vistas:
## mar abierto, a pie de playa y DENTRO del bosque (la que calienta el portátil).
##
##     godot --path . --max-fps 120 --windowed --resolution 1920x1080 tools/coste_graficos.tscn -- [mar] [playa] [bosque] [solo=<texto>]
##
## Sin vistas, las tres. `solo=sombra` mide solo los candidatos cuyo nombre contiene «sombra».
##
## `-- perfiles [vistas]` mide en cambio cada PERFIL de `Ajustes` (bajo, medio, alto, ultra) en cada
## vista: tres medidas por perfil, y la mediana. Es la tabla de la memoria ajustes-graficos.
##
## Cada candidato se mide entre DOS bases (base, variante, base) y su coste es la variante menos la
## media de las dos: así la deriva lenta de la escena (el barco se mueve, la GPU se calienta y baja el
## reloj) no se cuela en la diferencia. Imprime cada línea en el acto con la hora, ENTRE medidas (cada
## `print` cuesta 15-45 ms en esta máquina: memoria consola-cuesta-frames).
##
## Los candidatos se tocan A MANO, sobre el motor y los nodos, partiendo del perfil alto de fábrica:
## es lo que sirvió para decidir los perfiles. Los perfiles, en cambio, se eligen por `Ajustes`.

const TORTOLA := Vector2(18.43, -64.62)
const FRAMES := 120

var _g: GestorTierra
var _vp: RID
var _luz: DirectionalLight3D
var _entorno: Environment
var _mar: MeshInstance3D
var _solo := ""
var _lineas: PackedStringArray = []


func _ready() -> void:
	get_tree().create_timer(2400.0).timeout.connect(func():
		push_error("coste_graficos: se acabó el tiempo"); get_tree().quit(1))
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("solo="):
			_solo = a.substr(5)
	# Gráficos de fábrica (perfil alto) y un archivo propio: no se lee ni se pisa el del jugador.
	Ajustes.ruta = "user://ajustes_herramienta.cfg"
	Ajustes.de_fabrica()
	add_child((load("res://scenes/world/main_world.tscn") as PackedScene).instantiate())
	await get_tree().create_timer(7.0).timeout
	_g = get_tree().get_first_node_in_group("tierra") as GestorTierra
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	_luz = find_children("*", "DirectionalLight3D", true, false)[0]
	_entorno = (find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
	_mar = get_tree().get_first_node_in_group("mar") as MeshInstance3D
	for capa in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(capa as CanvasLayer).visible = false
	var vistas := []
	for v in ["mar", "playa", "bosque"]:
		if v in args:
			vistas.append(v)
	if vistas.is_empty():
		vistas = ["mar", "playa", "bosque"]
	for v in vistas:
		await _vista(v)
	await _telas()
	print("\n═══ RESUMEN ═══\n" + "\n".join(_lineas))
	get_tree().quit()


func _t(s: String) -> void:
	_lineas.append(s)
	print("[%6.1f s] %s" % [Time.get_ticks_msec() / 1000.0, s])


## Medias de FRAMES frames, tras 15 sin medir para que se asiente lo que se acaba de cambiar.
func _medir() -> Dictionary:
	for i in 15:
		await get_tree().process_frame
	var r := {"frame": 0.0, "cpu_r": 0.0, "gpu": 0.0, "fis": 0.0}
	var t0 := Time.get_ticks_usec()
	for i in FRAMES:
		await get_tree().process_frame
		r.cpu_r += RenderingServer.viewport_get_measured_render_time_cpu(_vp)
		r.gpu += RenderingServer.viewport_get_measured_render_time_gpu(_vp)
		r.fis += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	r.frame = (Time.get_ticks_usec() - t0) / 1000.0
	for k in r:
		r[k] /= FRAMES
	return r


# ── Vistas ───────────────────────────────────────────────────────────────────────────────────────

func _vista(v: String) -> void:
	var o := get_node("/root/Origen")
	var arch: Archipielago = _g.archipielago
	var centro: Vector2 = arch.de_lat_lon(TORTOLA.x, TORTOLA.y)
	o.llevar_a(centro + Vector2(0, 600 if v != "mar" else 3500))
	await _hasta_quieto(40.0)
	var b := get_tree().get_first_node_in_group("barco_activo") as Node3D
	var cam := Camera3D.new()
	cam.far = 25000.0
	add_child(cam)
	cam.current = true
	if v == "mar":
		# Desde cubierta mirando al sur, mar adentro: Tortola queda a la espalda.
		cam.global_position = b.global_position + Vector3(0, 3, 0)
		cam.look_at(cam.global_position + Vector3(0, -40, 2000))
	elif v == "playa":
		# Desde el centro de la isla hacia el sur hasta el agua, y 40 m mar adentro, mirando a tierra.
		var q := centro
		while _g.relieve.altura_en(q) > 0.0 and q.y < centro.y + 3000.0:
			q.y += 4.0
		q.y += 40.0
		cam.global_position = o.a_local(Vector3(q.x, Oleaje.nivel + 3.0, q.y))
		cam.look_at(cam.global_position + Vector3(0, 2.0, -100.0))
	else:
		var donde := _lo_mas_espeso(centro)
		var p: Vector2 = donde[0]
		var suelo := maxf(_g.relieve.altura_en(p), 0.0)
		cam.global_position = o.a_local(Vector3(p.x, Oleaje.nivel + suelo + 1.7, p.y))
		var hacia: Vector2 = donde[2]
		cam.look_at(cam.global_position + Vector3(hacia.x * 20.0, 3.0, hacia.y * 20.0))
		_t("  (bosque: %d plantas a menos de 40 m)" % donde[1])
	var foco := Node3D.new()
	add_child(foco)
	foco.global_position = cam.global_position
	_g.foco = foco
	await _hasta_al_dia()
	# Calentamiento: los primeros segundos de cada vista compilan shaders y suben lo nuevo a la GPU, y
	# las dos bases del primer candidato salían 5,38 y 3,60 ms.
	await get_tree().create_timer(10.0).timeout
	var base := await _medir()
	_t("─── %s ─── base: frame %.2f ms (pared), GPU %.2f, CPU render %.2f, física %.2f"
		% [v.to_upper(), base.frame, base.gpu, base.cpu_r, base.fis])
	if "perfiles" in OS.get_cmdline_user_args():
		await _perfiles(v)
	for c in ([] if "perfiles" in OS.get_cmdline_user_args() else _candidatos(v)):
		if _solo != "" and not (c[0] as String).contains(_solo):
			continue
		await _candidato(c)
	_g.foco = null
	foco.queue_free()
	cam.queue_free()
	await get_tree().process_frame


## [nombre, aplicar, deshacer]. `aplicar` y `deshacer` pueden esperar (reconstruir mar o plantas).
func _candidatos(v: String) -> Array:
	var vp := get_viewport()
	var veg := _g.vegetacion
	var c := []
	# Resolución 3D y suavizado.
	for e in [0.77, 0.67, 0.5]:
		c.append(["FSR 1 al %d %%" % int(e * 100), func():
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR; vp.scaling_3d_scale = e,
			func(): vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR; vp.scaling_3d_scale = 1.0])
	c.append(["FSR 2 al 67 %", func():
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2; vp.scaling_3d_scale = 0.67,
		func(): vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR; vp.scaling_3d_scale = 1.0])
	c.append(["MSAA 2x", func(): vp.msaa_3d = Viewport.MSAA_2X, func(): vp.msaa_3d = Viewport.MSAA_DISABLED])
	c.append(["MSAA 4x", func(): vp.msaa_3d = Viewport.MSAA_4X, func(): vp.msaa_3d = Viewport.MSAA_DISABLED])
	c.append(["TAA", func(): vp.use_taa = true, func(): vp.use_taa = false])
	c.append(["FXAA", func(): vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA,
		func(): vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED])
	c.append(["SMAA", func(): vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA,
		func(): vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED])
	# Sombras del sol.
	c.append(["sombras: ninguna", func(): _luz.shadow_enabled = false, func(): _luz.shadow_enabled = true])
	for s in [1024, 2048, 8192]:
		c.append(["sombras: atlas %d" % s, func(): RenderingServer.directional_shadow_atlas_set_size(s, true),
			func(): RenderingServer.directional_shadow_atlas_set_size(4096, true)])
	var d0 := _luz.directional_shadow_max_distance
	for d in [50.0, 200.0, 400.0]:
		c.append(["sombras: hasta %.0f m (hoy %.0f)" % [d, d0], func(): _luz.directional_shadow_max_distance = d,
			func(): _luz.directional_shadow_max_distance = d0])
	var m0 := _luz.directional_shadow_mode
	c.append(["sombras: 2 cascadas", func(): _luz.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		func(): _luz.directional_shadow_mode = m0])
	c.append(["sombras: 1 cascada", func(): _luz.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL,
		func(): _luz.directional_shadow_mode = m0])
	var q0: int = ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality", 2)
	c.append(["sombras: filtro duro", func(): RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD),
		func(): RenderingServer.directional_soft_shadow_filter_set_quality(q0)])
	c.append(["sombras: filtro alto", func(): RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH),
		func(): RenderingServer.directional_soft_shadow_filter_set_quality(q0)])
	# Vegetación.
	c.append(["plantas: ninguna", func(): _plantas_visibles(false), func(): _plantas_visibles(true)])
	if v != "mar":
		c.append(["plantas: sin sombra", func(): await _rehacer_vegetacion({"distancia_sombra": 0.0}),
			func(): await _rehacer_vegetacion({})])
		c.append(["plantas: sombra hasta 40 m", func(): await _rehacer_vegetacion({"distancia_sombra": 40.0}),
			func(): await _rehacer_vegetacion({})])
		c.append(["plantas: sin hojas sueltas", func(): await _rehacer_vegetacion({"distancia_hojas": 0.0}),
			func(): await _rehacer_vegetacion({})])
		c.append(["plantas: hojas hasta 30 m", func(): await _rehacer_vegetacion({"distancia_hojas": 30.0}),
			func(): await _rehacer_vegetacion({})])
		c.append(["plantas: mallas hasta 100 m", func(): await _rehacer_vegetacion({"distancia_cerca": 100.0}),
			func(): await _rehacer_vegetacion({})])
		c.append(["plantas: mitad de densidad", func(): await _rehacer_vegetacion({"separacion": veg.separacion * sqrt(2.0)}),
			func(): await _rehacer_vegetacion({})])
		c.append(["plantas: impostores hasta 1500 m", func(): await _rehacer_vegetacion({"distancia_impostor": 1500.0}),
			func(): await _rehacer_vegetacion({})])
		c.append(["plantas: bajo (sombra 0, hojas 0, mallas 100, mitad)", func(): await _rehacer_vegetacion(
			{"distancia_sombra": 0.0, "distancia_hojas": 0.0, "distancia_cerca": 100.0, "separacion": veg.separacion * sqrt(2.0)}),
			func(): await _rehacer_vegetacion({})])
	# Mar.
	c.append(["mar: ninguno", func(): _mar_visible(false), func(): _mar_visible(true)])
	for r in [384, 256]:
		c.append(["mar: disco de %d" % r, func(): await _mar_resolucion(r), func(): await _mar_resolucion(512)])
	c.append(["mar: sin detalle de superficie", func(): _mar_sin_detalle(true), func(): _mar_sin_detalle(false)])
	# Entorno: lo que hay (SSR) y lo que podría ponerse en «ultra».
	c.append(["entorno: sin SSR", func(): _entorno.ssr_enabled = false, func(): _entorno.ssr_enabled = true])
	c.append(["entorno: + SSAO", func(): _entorno.ssao_enabled = true, func(): _entorno.ssao_enabled = false])
	c.append(["entorno: + SSIL", func(): _entorno.ssil_enabled = true, func(): _entorno.ssil_enabled = false])
	c.append(["entorno: + glow", func(): _entorno.glow_enabled = true, func(): _entorno.glow_enabled = false])
	c.append(["entorno: + niebla", func(): _entorno.fog_enabled = true, func(): _entorno.fog_enabled = false])
	c.append(["entorno: + niebla volumétrica", func(): _entorno.volumetric_fog_enabled = true,
		func(): _entorno.volumetric_fog_enabled = false])
	c.append(["entorno: + SDFGI", func(): _entorno.sdfgi_enabled = true, func(): _entorno.sdfgi_enabled = false])
	# Celdas.
	var dc := _g.distancia_carga
	var dd := _g.distancia_descarga
	c.append(["celdas: detalle hasta 1000 m", func():
		_g.distancia_carga = 1000.0; _g.distancia_descarga = 1300.0; await _hasta_al_dia(),
		func(): _g.distancia_carga = dc; _g.distancia_descarga = dd; await _hasta_al_dia()])
	var ds := _g.distancia_silueta
	var dsq := _g.distancia_silueta_quitar
	c.append(["celdas: siluetas hasta 8 km", func():
		_g.distancia_silueta = 8000.0; _g.distancia_silueta_quitar = 9000.0; await _hasta_al_dia(),
		func(): _g.distancia_silueta = ds; _g.distancia_silueta_quitar = dsq; await _hasta_al_dia()])
	# Tope de fps: el coste por frame no cambia, cambia cuántos frames se pagan por segundo.
	c.append(["tope 60 fps", func(): Engine.max_fps = 60, func(): Engine.max_fps = 120])
	c.append(["tope 30 fps", func(): Engine.max_fps = 30, func(): Engine.max_fps = 120])
	return c


func _candidato(c: Array) -> void:
	var b1 := await _medir()
	await (c[1] as Callable).call()
	var var_ := await _medir()
	await (c[2] as Callable).call()
	var b2 := await _medir()
	var gpu: float = var_.gpu - (b1.gpu + b2.gpu) / 2.0
	var cpu: float = var_.cpu_r - (b1.cpu_r + b2.cpu_r) / 2.0
	var fr: float = var_.frame - (b1.frame + b2.frame) / 2.0
	# Ocupación de la tarjeta: ms de GPU por cada ms de reloj. Es lo que calienta.
	var oc0: float = 100.0 * (b1.gpu + b2.gpu) / (b1.frame + b2.frame)
	var oc: float = 100.0 * var_.gpu / var_.frame
	_t("  %-48s GPU %+6.2f ms (%5.2f → %5.2f) | CPU render %+5.2f | frame %+6.2f | ocupación GPU %3.0f → %3.0f %% | bases %.2f/%.2f"
		% [c[0], gpu, (b1.gpu + b2.gpu) / 2.0, var_.gpu, cpu, fr, oc0, oc, b1.gpu, b2.gpu])


# ── Ayudas ───────────────────────────────────────────────────────────────────────────────────────

func _plantas_visibles(si: bool) -> void:
	for n: Node in (_g.get("_plantas") as Dictionary).values():
		n.visible = si


## Cambia propiedades de la vegetación (vacío = las del recurso) y la rehace entera: materiales y
## celdas, como si el mundo arrancase con ellas.
var _veg_original := {}
func _rehacer_vegetacion(cambios: Dictionary) -> void:
	var veg := _g.vegetacion
	if _veg_original.is_empty():
		for k in ["distancia_sombra", "distancia_hojas", "distancia_cerca", "distancia_impostor", "separacion"]:
			_veg_original[k] = veg.get(k)
	for k in _veg_original:
		veg.set(k, cambios.get(k, _veg_original[k]))
	veg.set("_mat_impostor", null)
	veg.preparar()
	veg.aplicar_a_tierra(_g.material)
	for n: Node in (_g.get("_plantas") as Dictionary).values():
		n.queue_free()
	(_g.get("_plantas") as Dictionary).clear()
	(_g.get("_veg_pedidas") as Dictionary).clear()
	await get_tree().process_frame
	await _hasta_al_dia()


func _mar_visible(si: bool) -> void:
	for m in get_tree().get_nodes_in_group("mar"):
		m.visible = si


func _mar_resolucion(r: int) -> void:
	_mar.set("resolucion", r)
	await _mar.call("_construir_malla", r)
	_mar.call("_fijar_alcances")


func _mar_sin_detalle(si: bool) -> void:
	(_mar.material_override as ShaderMaterial).set_shader_parameter("detalle_superficie", not si)


## Cada perfil de `Ajustes`, con lo que tarda en rehacerse (plantas y disco del mar) antes de medir.
func _perfiles(v: String) -> void:
	for p in Ajustes.PERFILES:
		Ajustes.set_perfil(p)
		var res: int = Ajustes.parametros_mar().get("resolucion", 512)
		for i in 900:
			await get_tree().process_frame
			if _mar.mesh.surface_get_array_len(0) == (res + 1) * (res + 1):
				break
		await _hasta_al_dia()
		while not (_g.get("_por_liberar") as Array).is_empty():
			await get_tree().process_frame
		await get_tree().create_timer(5.0).timeout
		var gpu: Array[float] = []
		var cpu: Array[float] = []
		for i in 3:
			var r := await _medir()
			gpu.append(r.gpu)
			cpu.append(r.cpu_r)
		gpu.sort()
		cpu.sort()
		# A 60 fps cada imagen tiene 16,7 ms: la ocupación es lo que calienta.
		_t("  perfil %-6s GPU %5.2f ms (%s) | CPU render %4.2f | ocupación a 60 fps %3.0f %%"
			% [p, gpu[1], ", ".join(gpu.map(func(x): return "%.2f" % x)), cpu[1], gpu[1] * 6.0])
	Ajustes.de_fabrica()
	await _hasta_al_dia()


func _hasta_al_dia() -> void:
	var t := 0.0
	while t < 90.0 and not _g.al_dia():
		await get_tree().process_frame
		t += get_process_delta_time()
	for i in 10:
		await get_tree().process_frame


func _hasta_quieto(tope: float) -> void:
	var t := 0.0
	while t < tope:
		await get_tree().process_frame
		t += get_process_delta_time()
		if t > 2.0 and (_g.get("_pedidas") as Dictionary).is_empty() \
				and (_g.get("_sil_pedidas") as Dictionary).is_empty() \
				and (_g.get("_hechas") as Array).is_empty():
			return


## Física de las telas: lo que cuesta simularlas (no es un ajuste gráfico: ver memoria
## tela-anclas-y-60hz). Se sacan del espacio de física y se vuelven a meter.
func _telas() -> void:
	var telas := get_tree().root.find_children("*", "SoftBody3D", true, false)
	var con := await _medir()
	for s in telas:
		PhysicsServer3D.soft_body_set_space((s as SoftBody3D).get_physics_rid(), RID())
	var sin := await _medir()
	for s in telas:
		PhysicsServer3D.soft_body_set_space((s as SoftBody3D).get_physics_rid(), (s as SoftBody3D).get_world_3d().space)
	_t("─── TELAS (%d SoftBody3D) ─── física por frame %.2f ms con ellas, %.2f sin; frame %.2f → %.2f"
		% [telas.size(), con.fis, sin.fis, con.frame, sin.frame])


## El punto de tierra, cerca de `centro`, con más plantas a menos de 40 m. Copia de la de
## `presupuesto_mundo.gd` (allí es de su sesión): [punto, cuántas, hacia dónde hay más].
func _lo_mas_espeso(centro: Vector2) -> Array:
	var veg: Vegetacion = _g.vegetacion
	var rel: Relieve = _g.relieve
	var radio := 40.0
	var pts: Array[Vector2] = []
	var esp: Array[int] = []
	var c0 := rel.celda_de(centro)
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var cc := c0 + Vector2i(dx, dz)
			if not rel.tiene(cc):
				continue
			var datos := veg.poblar(rel, cc)
			var p3: PackedVector3Array = datos["puntos"]
			var e3: PackedByteArray = datos["especies"]
			for i in p3.size():
				pts.append(Vector2(cc.x, cc.y) * rel.celda + Vector2(p3[i].x, p3[i].z))
				esp.append(e3[i])
	var rejilla := {}
	for i in pts.size():
		var k := Vector2i((pts[i] / radio).floor())
		if not rejilla.has(k):
			rejilla[k] = []
		(rejilla[k] as Array).append(i)
	var mejor := [centro, -1, Vector2(0, -1)]
	for i in pts.size():
		if esp[i] != Vegetacion.SELVA:
			continue
		var p := pts[i] + Vector2(2.0, 0.0)
		var n := 0
		var suma := Vector2.ZERO
		var k0 := Vector2i((p / radio).floor())
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				for j in rejilla.get(k0 + Vector2i(dx, dz), []):
					var d: Vector2 = pts[j] - p
					if d.length() < radio:
						n += 1
						suma += d.normalized() if d.length() > 0.1 else Vector2.ZERO
		if n > int(mejor[1]):
			mejor = [p, n, suma.normalized() if suma.length() > 0.01 else Vector2(0, -1)]
	return mejor
