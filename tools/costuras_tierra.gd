extends Node3D

## Las costuras del relieve, medidas como NÚMEROS: dónde se abre la malla del suelo entre celdas y
## dónde la colisión no está debajo de lo que se dibuja.
##
##     godot --path . --max-fps 60 tools/costuras_tierra.tscn -- [partida=<ruta.json>] [radio=3]
##     godot --path . --max-fps 60 tools/costuras_tierra.tscn -- en=<x>,<z> [radio=3]
##     ... -- fotos=res://fuentes/fotos_costuras     # y la foto de la peor costura detalle-silueta
##
## Sin argumentos, la partida más reciente de `user://partidas/` (solo se LEE). El centro de la zona
## es el JUGADOR de la partida si está fuera del barco, y si no el barco. Barre TODOS los bordes de
## las celdas de la zona (2·radio+1 de lado), no solo el de la partida:
##
## 1. **Datos**: el borde de una celda y el de su vecina tienen que ser las MISMAS alturas (el
##    generador comparte la fila). Diferencia máxima, y bordes que dan a una celda sin datos estando
##    por encima del agua (ahí se ve el vacío).
## 2. **Mallas**: el detalle con sus LOD (leídos del servidor de render) y la silueta, hechos con las
##    mismas funciones que el gestor. Cuánto se aparta cada nivel de la fila real de su borde, aristas
##    abiertas DENTRO de la celda (un agujero), y la grieta entre vecinas: detalle contra detalle en
##    cada par de LOD, silueta contra silueta y detalle contra silueta, que es lo que hay en el anillo
##    donde el detalle ya no está cargado. Las cuentas están en `CosturasRelieve`, las mismas de la
##    prueba `mapa/costuras`.
## 3. **Colisión**: un `GestorTierra` de verdad con el foco en el centro; cuando está al día, rayos
##    hacia abajo por una rejilla y a lo largo de cada costura entre celdas con detalle: cuántos no tocan
##    nada y cuánto se separa el golpe de la malla que se dibuja.
##
## Medido el 26-10-2026 en la partida del usuario (radio 2): datos y LOD a 0 mm, pero la silueta se
## separaba del detalle 12,7 m. Devuelve 0 siempre que termine: es diagnóstico, no una prueba.

const RELIEVE := "res://assets/islas/relieve_caribe.tres"

var _relieve: Relieve
var _centro := Vector2.ZERO          # absoluto
var _origen := Vector2.ZERO          # el de la partida
var _radio := 3
## Carpeta donde dejar la foto de la costura (`fotos=<carpeta>`); vacío, sin foto.
var _fotos := ""


func _ready() -> void:
	get_tree().create_timer(900.0).timeout.connect(func():
		push_error("costuras_tierra: se acabó el tiempo"); get_tree().quit(1))
	var partida := ""
	var en := ""
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("partida="):
			partida = s.substr(8)
		elif s.begins_with("en="):
			en = s.substr(3)
		elif s.begins_with("radio="):
			_radio = int(s.substr(6))
		elif s.begins_with("fotos="):
			_fotos = s.substr(6)
	if en != "":
		var p := en.split(",")
		_centro = Vector2(float(p[0]), float(p[1]))
		_origen = Vector2(roundf(_centro.x), roundf(_centro.y))
	else:
		if partida == "":
			partida = _mas_reciente("user://partidas/")
		if not _leer_partida(partida):
			get_tree().quit(1)
			return
	_relieve = (load(RELIEVE) as Relieve).duplicate()
	_relieve.cargar()
	var c := _relieve.celda_de(_centro)
	print("CENTRO absoluto (%.2f, %.2f), celda %s; a %.2f m del borde x y %.2f del z" % [_centro.x,
		_centro.y, c, minf(_centro.x - c.x * 1000.0, (c.x + 1) * 1000.0 - _centro.x),
		minf(_centro.y - c.y * 1000.0, (c.y + 1) * 1000.0 - _centro.y)])
	print("  altura del relieve ahí: %.3f m" % _relieve.altura_en(_centro))
	_datos_y_mallas(c)
	await _colision(c)
	get_tree().quit(0)


func _mas_reciente(carpeta: String) -> String:
	var mejor := ""
	var t := -1
	for f in DirAccess.get_files_at(carpeta):
		if f.ends_with(".json") and FileAccess.get_modified_time(carpeta + f) > t:
			t = FileAccess.get_modified_time(carpeta + f)
			mejor = carpeta + f
	return mejor


func _leer_partida(ruta: String) -> bool:
	var d = JSON.parse_string(FileAccess.get_file_as_string(ruta))
	if not d is Dictionary:
		push_error("no se lee la partida %s" % ruta)
		return false
	var o: Array = d["origen"]
	_origen = Vector2(float(o[0]), float(o[1]))
	var j: Dictionary = d.get("jugador", {})
	var b: Array = d["barco"]["pos"]
	var lb := Vector2(float(b[0]), float(b[2]))
	var local := lb
	if String(j.get("modo", "")) == "nadando":
		var p: Array = j["pos"]
		local = Vector2(float(p[0]), float(p[2]))
		print("PARTIDA %s: jugador fuera del barco en local (%.2f, %.2f), y = %.3f" % [ruta, local.x,
			local.y, float(p[1])])
	print("  barco en local (%.2f, %.2f); del jugador al barco %.0f m; origen %s; lugar «%s»" % [lb.x,
		lb.y, lb.distance_to(local), _origen, d.get("lugar", "")])
	_centro = _origen + local
	return true


# ── 1 y 2: datos y mallas ────────────────────────────────────────────────────

## Las celdas de la zona que tienen datos.
func _zona(c0: Vector2i) -> Array[Vector2i]:
	var r: Array[Vector2i] = []
	for dz in range(-_radio, _radio + 1):
		for dx in range(-_radio, _radio + 1):
			var c := c0 + Vector2i(dx, dz)
			if _relieve.tiene(c):
				r.append(c)
	return r


func _datos_y_mallas(c0: Vector2i) -> void:
	var zona := _zona(c0)
	var lado := _relieve.lado
	var paso := _relieve.paso
	var largo := (lado - 1) * paso
	print("ZONA: %d celdas con datos de %d" % [zona.size(), (2 * _radio + 1) ** 2])
	var t0 := Time.get_ticks_msec()
	var alturas := {}
	for c in zona:
		alturas[c] = _relieve.leer(c).duplicate()

	# 1. Datos.
	var peor_dato := [0.0, ""]
	var bordes := 0
	var al_vacio := 0
	var peor_vacio := -INF
	for c in zona:
		for s in ["N", "S", "E", "O"]:
			var v := c + CosturasRelieve.hacia(s)
			var f := CosturasRelieve.fila(alturas[c], lado, s)
			if not alturas.has(v):
				var alto := -INF
				for t in lado:
					alto = maxf(alto, f[t])
					al_vacio += 1 if f[t] > 0.0 else 0
				peor_vacio = maxf(peor_vacio, alto)
				# Solo las vecinas DENTRO de la zona: fuera de ella no se sabe si faltan.
				var dentro := absi(v.x - c0.x) <= _radio and absi(v.y - c0.y) <= _radio
				if alto > 0.0:
					print("  borde %s de %s, sobre el agua hasta %.2f m, da a %s: %s" % [s, c, alto, v,
						"FALTA (sin datos)" if dentro else "fuera de la zona"])
				continue
			if s != "E" and s != "S":
				continue
			bordes += 1
			var d := CosturasRelieve.max_dif(f, CosturasRelieve.fila(alturas[v], lado, CosturasRelieve.opuesto(s)))
			if d.x > peor_dato[0]:
				peor_dato = [d.x, "%s|%s t=%d" % [c, v, int(d.y)]]
	print("DATOS: %d bordes compartidos; diferencia máxima %.2f mm %s" % [bordes, peor_dato[0] * 1000.0,
		peor_dato[1]])
	print("  junto a celdas sin datos: %d alturas del borde sobre el agua (la más alta %.2f m)" % [
		al_vacio, peor_vacio])

	# 2. Mallas.
	var mallas := {}
	var metidas := {}
	var aparta := {}
	for c in zona:
		var h: PackedFloat32Array = alturas[c]
		var det := GestorTierra._malla(h, lado, paso, true)
		var vd: PackedVector3Array = det.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var lods: Array = []
		for ix in CosturasRelieve.niveles(det):
			var clave := "LOD%d" % lods.size()
			var pf := CosturasRelieve.perfiles(det, ix, lado, paso)
			lods.append(pf)
			_anotar_malla(clave, ix, vd, pf, h, metidas, aparta)
		var sil := GestorTierra.malla_silueta(_relieve, c)
		var si: PackedInt32Array = sil.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
		var sv: PackedVector3Array = sil.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var ps := CosturasRelieve.perfiles(sil, si, lado, paso)
		_anotar_malla("silueta", si, sv, ps, h, metidas, aparta)
		mallas[c] = {"lods": lods, "sil": ps}
	print("MALLAS hechas en %.1f s (detalle con %d niveles)" % [(Time.get_ticks_msec() - t0) / 1000.0,
		mallas[zona[0]]["lods"].size()])
	for clave in aparta:
		print("  %s: se aparta del borde real hasta %.1f mm; aristas abiertas DENTRO de la celda: %d" % [
			clave, aparta[clave] * 1000.0, metidas[clave]])

	var peor := {"detalle": [0.0, ""], "silueta": [0.0, ""], "mixta": [0.0, ""]}
	var anotar := func(tipo: String, d: Vector2, que: String) -> void:
		if d.x > peor[tipo][0]:
			peor[tipo] = [d.x, "%s t=%d" % [que, int(d.y)]]
	for c in mallas:
		for s in ["E", "S"]:
			var v: Vector2i = c + CosturasRelieve.hacia(s)
			if not mallas.has(v):
				continue
			var o := CosturasRelieve.opuesto(s)
			var a: Dictionary = mallas[c]
			var b: Dictionary = mallas[v]
			anotar.call("silueta", CosturasRelieve.max_dif(a["sil"][s], b["sil"][o]), "%s|%s" % [c, v])
			for la in a["lods"].size():
				anotar.call("mixta", CosturasRelieve.max_dif(a["lods"][la][s], b["sil"][o]),
					"%s LOD%d|%s silueta" % [c, la, v])
				for lb in b["lods"].size():
					anotar.call("detalle", CosturasRelieve.max_dif(a["lods"][la][s], b["lods"][lb][o]),
						"%s LOD%d|%s LOD%d" % [c, la, v, lb])
			for lb in b["lods"].size():
				anotar.call("mixta", CosturasRelieve.max_dif(a["sil"][s], b["lods"][lb][o]),
					"%s silueta|%s LOD%d" % [c, v, lb])
	for tipo in peor:
		print("GRIETA %s: %.1f mm (la peor: %s)" % [tipo, peor[tipo][0] * 1000.0, peor[tipo][1]])


static func _anotar_malla(clave: String, ix: PackedInt32Array, v: PackedVector3Array, perfiles: Dictionary,
		h: PackedFloat32Array, metidas: Dictionary, aparta: Dictionary) -> void:
	var lado := int(sqrt(h.size()))
	var paso := 1000.0 / (lado - 1)
	metidas[clave] = int(metidas.get(clave, 0)) \
		+ int(CosturasRelieve.bordes_de(ix, v, (lado - 1) * paso, paso)["metidas"])
	for s in ["N", "S", "E", "O"]:
		aparta[clave] = maxf(float(aparta.get(clave, 0.0)),
			CosturasRelieve.max_dif(perfiles[s], CosturasRelieve.fila(h, lado, s)).x)


# ── 3: colisión ──────────────────────────────────────────────────────────────

func _colision(c0: Vector2i) -> void:
	Origen.reiniciar()
	Origen.x = _origen.x
	Origen.z = _origen.y
	var foco := Node3D.new()
	add_child(foco)
	foco.global_position = Vector3(_centro.x - _origen.x, 0.0, _centro.y - _origen.y)
	var g := GestorTierra.new()
	g.relieve = _relieve
	g.foco = foco
	add_child(g)
	var t := 0.0
	while t < 120.0 and not g.al_dia():
		await get_tree().process_frame
		t += get_process_delta_time()
	for i in 10:
		await get_tree().physics_frame
	var cargadas: Array[Vector2i] = []
	for c in _zona(c0):
		if g.estado_celda(c) == "cargada":
			cargadas.append(c)
	print("COLISIÓN: gestor al día en %.1f s; %d celdas de la zona con detalle: %s" % [t,
		cargadas.size(), cargadas])
	var esp := get_world_3d().direct_space_state
	var cuenta := {"rejilla": [0, 0, 0.0], "costura": [0, 0, 0.0]}   # rayos, sin golpe, peor (m)
	var donde := ""
	for c in cargadas:
		# Rejilla interior cada 10 m, desfasada para caer en mitad de los cuadros, y las cuatro costuras
		# cada metro a 1 cm de cada lado, solo donde la vecina también tiene detalle.
		var puntos: Array = []
		for j in 100:
			for i in 100:
				puntos.append([Vector2(i * 10.0 + 3.3, j * 10.0 + 6.7), "rejilla"])
		for s in ["N", "S", "E", "O"]:
			if g.estado_celda(c + CosturasRelieve.hacia(s)) != "cargada":
				continue
			for k in 1000:
				for e in [0.01, -0.01]:
					match s:
						"N": puntos.append([Vector2(k + 0.5, e), "costura"])
						"S": puntos.append([Vector2(k + 0.5, 1000.0 + e), "costura"])
						"O": puntos.append([Vector2(e, k + 0.5), "costura"])
						_: puntos.append([Vector2(1000.0 + e, k + 0.5), "costura"])
		for pq in puntos:
			var abs_p := Vector2(c.x * 1000.0, c.y * 1000.0) + (pq[0] as Vector2)
			var cel := _relieve.celda_de(abs_p)
			var visible := _altura_malla(cel, abs_p)
			if is_nan(visible):
				continue
			var cu: Array = cuenta[pq[1]]
			cu[0] += 1
			var local := Vector3(abs_p.x - _origen.x, 0.0, abs_p.y - _origen.y)
			var r := esp.intersect_ray(PhysicsRayQueryParameters3D.create(local + Vector3.UP * 500.0,
				local + Vector3.DOWN * 200.0))
			if r.is_empty():
				cu[1] += 1
				continue
			var d := absf(float(r["position"].y) - Oleaje.nivel - visible)
			if d > cu[2]:
				cu[2] = d
				donde = "%s (%.1f, %.1f)" % [cel, abs_p.x - cel.x * 1000.0, abs_p.y - cel.y * 1000.0]
	for k in cuenta:
		print("  %s: %d rayos, %d sin golpe; peor separación golpe-malla %.1f mm" % [k, cuenta[k][0],
			cuenta[k][1], cuenta[k][2] * 1000.0])
	print("  (la peor, en %s)" % donde)
	if _fotos != "":
		await _foto_costura(g)
	g.queue_free()
	await get_tree().process_frame


## Foto de la peor costura entre detalle y silueta del anillo de carga, con la silueta de ahora y con la
## de antes del 26-10-2026 (rejilla basta de 40 m también en el borde). Sin mar y con el fondo ROJO:
## mirando hacia abajo no hay cielo en el encuadre, así que cada píxel rojo es un hueco en el suelo.
func _foto_costura(g: GestorTierra) -> void:
	var lado := _relieve.lado
	var mejor := [0.0, Vector2i.ZERO, "", 0]
	for c in g._detalle.keys():
		for s in ["N", "S", "E", "O"]:
			var v: Vector2i = c + CosturasRelieve.hacia(s)
			var sil := g.silueta_celda(v)
			if sil == null or not sil.visible:
				continue
			var vieja := GestorTierra._malla(_relieve.leer_basto(v), _relieve.lado_basto,
				_relieve.paso * _relieve.basto, false)
			var pv := CosturasRelieve.perfiles(vieja, vieja.surface_get_arrays(0)[Mesh.ARRAY_INDEX], lado,
				_relieve.paso)
			var d := CosturasRelieve.max_dif(CosturasRelieve.fila(_relieve.leer(c), lado, s),
				pv[CosturasRelieve.opuesto(s)])
			if d.x > mejor[0]:
				mejor = [d.x, c, s, int(d.y)]
	if mejor[2] == "":
		print("FOTO: no hay ninguna costura entre detalle y silueta")
		return
	var c: Vector2i = mejor[1]
	var s: String = mejor[2]
	var t: int = mejor[3]
	var esq := Vector2(c.x, c.y) * 1000.0
	var en_borde: Vector2 = esq + {"N": Vector2(t * 4.0, 0.0), "S": Vector2(t * 4.0, 1000.0),
		"O": Vector2(0.0, t * 4.0), "E": Vector2(1000.0, t * 4.0)}[s]
	var hacia_fuera := Vector2(CosturasRelieve.hacia(s))
	var h := _relieve.altura_en(en_borde)
	var ojo := en_borde - hacia_fuera * 60.0
	var cam := Camera3D.new()
	add_child(cam)
	cam.global_position = Vector3(ojo.x - _origen.x, Oleaje.nivel + h + 45.0, ojo.y - _origen.y)
	cam.look_at(Vector3(en_borde.x - _origen.x, Oleaje.nivel + h, en_borde.y - _origen.y))
	cam.make_current()
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.background_color = Color(1, 0, 0)
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment.ambient_light_color = Color(0.6, 0.6, 0.6)
	add_child(we)
	var sol := DirectionalLight3D.new()
	sol.rotation_degrees = Vector3(-50, 30, 0)
	add_child(sol)
	g.material = load("res://assets/islas/tierra.tres")
	for n in g.get_children():
		for mi in n.find_children("*", "MeshInstance3D", true, false) + ([n] if n is MeshInstance3D else []):
			(mi as MeshInstance3D).material_override = g.material
	print("FOTO: costura %s de %s, a %d m de su esquina: la silueta vieja se separaba %.2f m" % [s, c,
		t * 4, mejor[0]])
	await _foto_y_rojo("costura_despues")
	for v in g._siluetas.keys():
		(g._siluetas[v] as MeshInstance3D).mesh = GestorTierra._malla(_relieve.leer_basto(v),
			_relieve.lado_basto, _relieve.paso * _relieve.basto, false)
	await _foto_y_rojo("costura_antes")


func _foto_y_rojo(nombre: String) -> void:
	for i in 10:
		await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_fotos))
	img.save_png(ProjectSettings.globalize_path(_fotos) + "/%s.png" % nombre)
	# La franja de arriba es el cielo (no hay mar ni horizonte de celdas sin datos): se cuenta por debajo.
	var rojos := 0
	var desde := int(img.get_height() * 0.15)
	for y in range(desde, img.get_height()):
		for x in img.get_width():
			var p := img.get_pixel(x, y)
			rojos += 1 if p.r > 0.9 and p.g < 0.1 and p.b < 0.1 else 0
	print("  %s: %d píxeles de hueco (rojo) bajo el 15 %% de arriba" % [nombre, rojos])


## La altura de la malla de LOD0 en `p` (absoluto): los mismos dos triángulos por cuadro que
## `GestorTierra._malla` (diagonal de (i+1, j) a (i, j+1)), sin el hundido de la curvatura.
func _altura_malla(c: Vector2i, p: Vector2) -> float:
	if not _relieve.tiene(c):
		return NAN
	var h := _relieve.leer(c)
	var lado := _relieve.lado
	var u := (p.x - c.x * 1000.0) / _relieve.paso
	var v := (p.y - c.y * 1000.0) / _relieve.paso
	var i := clampi(floori(u), 0, lado - 2)
	var j := clampi(floori(v), 0, lado - 2)
	var fx := u - i
	var fz := v - j
	var h00 := h[j * lado + i]
	var h10 := h[j * lado + i + 1]
	var h01 := h[(j + 1) * lado + i]
	var h11 := h[(j + 1) * lado + i + 1]
	if fx + fz <= 1.0:
		return h00 + (h10 - h00) * fx + (h01 - h00) * fz
	return h11 + (h01 - h11) * (1.0 - fx) + (h10 - h11) * (1.0 - fz)
