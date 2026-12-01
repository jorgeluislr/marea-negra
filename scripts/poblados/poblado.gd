class_name Poblado
extends Node3D

## Construye un `Asentamiento` en el mundo. Lo pone y lo quita el `GestorTierra` por distancia.
##
## Dos fases, como la tierra:
##
## - **`planificar()`, en un HILO**: apoya cada pieza en el relieve real (el suelo del edificio al ras
##   del punto MÁS ALTO de su planta y un zócalo de piedra hasta el más bajo, así que ni queda enterrado
##   ni en el aire), tiende el muelle sobre pilotes hasta el fondo, y deja hechos los buffers de los
##   `MultiMesh`, la malla lejana, los zócalos y las formas de colisión.
## - **`montar()`, en el principal**: mete lo hecho UNA parte por frame (la lejana, la obra, un tipo de
##   pieza…), para no dar tirones.
##
## Tres distancias:
##
## - **Lejos (HLOD)**: el poblado entero fundido en una malla de ~16 triángulos por casa, sin sombra, de
##   `distancia_cerca` a `distancia_lejos`, y hundido por la curvatura en su shader.
## - **Cerca**: las piezas sueltas —un `MultiMeshInstance3D` por tipo, que se repiten— con sombra, hasta
##   `distancia_cerca`. Las dos se funden con `visibility_range`.
## - **Colisión**: solo con un foco del gestor (barco o personaje) a menos de `distancia_colision` de la
##   planta.
##
## Cuelga del `GestorTierra` (anclado al mapa), así que su posición es ABSOLUTA y el origen flotante lo
## mueve con todo lo demás.

## A qué distancia del centro se pasa de la malla lejana a las piezas (m).
const DISTANCIA_CERCA := 400.0
const MARGEN_CERCA := 60.0
## Hasta dónde se dibuja la malla lejana: a nivel del mar el horizonte esconde un pueblo de 6 m pasados
## ~5 km (`Horizonte`).
const DISTANCIA_LEJOS := 6500.0
## A qué distancia del BORDE de la planta se pone la colisión, y a cuál se quita.
const DISTANCIA_COLISION := 150.0
const DISTANCIA_COLISION_QUITAR := 300.0
## Paso del muestreo del terreno bajo cada planta (m). El relieve va cada 4 m y es bilineal, así que
## con 0,5 m se ve cada quiebro.
const MUESTREO := 0.5
## Cuánto se hunde el pie del zócalo bajo el punto más bajo de su planta, y cuánto sube el suelo sobre el
## más alto (m).
const HUNDIDO_ZOCALO := 0.3
const SOBRE_TERRENO := 0.03
## Pilotes del muelle: cada cuánto a lo largo, cuánto se clavan en el fondo y su grueso (m).
const PASO_PILOTES := 3.0
const CLAVADO_PILOTES := 0.6
const GRUESO_PILOTE := 0.3
## Escaleras de piedra delante de las puertas que quedan altas sobre el terreno (m): huella de cada
## peldaño, contrahuella máxima, tope de peldaños y lo que sobra a cada lado del hueco.
const HUELLA := 0.3
const CONTRAHUELLA := 0.18
const PELDANOS_MAX := 30
const MARGEN_ESCALERA := 0.3

var asentamiento: Asentamiento
var _plan := {}
var _pasos: Array[Callable] = []
var _puestas := 0
var _cerca: Node3D
var _lejos: MeshInstance3D
var _colision: StaticBody3D
var _centro := Vector2.ZERO     # absoluto
var _radio := 0.0
var _mm := {}                   # tipo -> MultiMeshInstance3D
var _muelles: Array[MeshInstance3D] = []
## Lo que tardó cada paso de `montar` en el principal (ms), para buscar tirones.
var _tiempos := PackedFloat32Array()


func _ready() -> void:
	add_to_group("poblado")


# ── En el hilo ───────────────────────────────────────────────────────────────────────────────────

## Todo lo que se puede decidir y construir sin tocar el árbol. Seguro en un hilo: solo lee el
## asentamiento, el archipiélago y el relieve (que lleva su propio cerrojo).
static func planificar(a: Asentamiento, arch: Archipielago, rel: Relieve) -> Dictionary:
	var kit := a.kit
	var anc := a.ancla(arch)
	var piezas: Array[Dictionary] = []
	for i in a.piezas.size():
		var p := a.piezas[i]
		var hu := kit.huella(p.tipo, p.largo)
		var g := deg_to_rad(a.giro + p.giro)
		var b := Basis(Vector3.UP, g)
		var c := a.a_mundo(arch, p.posicion)
		var d := {"tipo": p.tipo, "centro": c, "giro": g, "huella": hu, "indice": i}
		if p.tipo == "muelle":
			var dir := b * Vector3.BACK
			var cabeza := c + Vector2(dir.x, dir.z) * hu.y
			d["raiz"] = c
			d["cabeza"] = cabeza
			d["centro"] = (c + cabeza) * 0.5
			d["suelo"] = float(kit.dato("muelle", "cubierta"))
			var pilotes: Array[Dictionary] = []
			var n := int(floor(hu.y / PASO_PILOTES))
			for k in n + 1:
				for lado in [-1.0, 1.0]:
					var l := b * Vector3(lado * (hu.x * 0.5 - GRUESO_PILOTE), 0.0, minf(k * PASO_PILOTES + 0.5, hu.y - 0.3))
					var q := c + Vector2(l.x, l.z)
					pilotes.append({"pos": q, "pie": rel.altura_en(q) - CLAVADO_PILOTES})
			d["pilotes"] = pilotes
			d["pie"] = float(d["suelo"])
		elif p.sobre >= 0:
			var host: Dictionary = piezas[p.sobre]
			d["suelo"] = float(host["suelo"]) + float(kit.dato(host["tipo"], "terraza"))
			d["pie"] = d["suelo"]
			d["terraza"] = d["suelo"]
		else:
			var tmin := INF
			var tmax := -INF
			var nx := int(ceil(hu.x / MUESTREO))
			var nz := int(ceil(hu.y / MUESTREO))
			for iz in nz + 1:
				for ix in nx + 1:
					var l := b * Vector3(minf(ix * MUESTREO, hu.x) - hu.x * 0.5, 0.0, minf(iz * MUESTREO, hu.y) - hu.y * 0.5)
					var h := rel.altura_en(c + Vector2(l.x, l.z))
					tmin = minf(tmin, h)
					tmax = maxf(tmax, h)
			d["suelo"] = tmax + SOBRE_TERRENO
			d["pie"] = tmin - HUNDIDO_ZOCALO
			d["tmin"] = tmin
			d["escaleras"] = _escaleras(d, kit, rel)
		piezas.append(d)

	# Lo de cerca: un buffer por tipo (posición relativa al ancla) y la obra (zócalos y muelles).
	var buffers := {}
	var orden := {}     # tipo -> índices de pieza, en el orden de sus instancias
	for d in piezas:
		if d["tipo"] == "muelle":
			continue
		var t: String = d["tipo"]
		if not buffers.has(t):
			buffers[t] = PackedFloat32Array()
			orden[t] = []
		var xf := _xf(d, anc)
		var bf: PackedFloat32Array = buffers[t]
		bf.append_array([xf.basis.x.x, xf.basis.y.x, xf.basis.z.x, xf.origin.x,
			xf.basis.x.y, xf.basis.y.y, xf.basis.z.y, xf.origin.y,
			xf.basis.x.z, xf.basis.y.z, xf.basis.z.z, xf.origin.z])
		buffers[t] = bf
		(orden[t] as Array).append(d["indice"])

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hay_obra := false
	var piedra := kit.color("piedra")
	for d in piezas:
		if not KitPoblado.es_edificio(d["tipo"]) or float(d["suelo"]) - float(d["pie"]) <= 0.0:
			continue
		var hu: Vector2 = d["huella"]
		var xf := _xf(d, anc)
		xf.origin.y = 0.0
		KitPoblado.caja(st, xf, Vector3(-hu.x * 0.5 - 0.15, float(d["pie"]), -hu.y * 0.5 - 0.15),
			Vector3(hu.x * 0.5 + 0.15, float(d["suelo"]), hu.y * 0.5 + 0.15), piedra.darkened(0.1), KitPoblado.capa_de("piedra"))
		for e in d.get("escaleras", []):
			var ge: Transform3D = xf * (e["marco"] as Transform3D)
			for p in e["peldanos"]:
				KitPoblado.caja(st, ge, p[0], p[1], piedra.darkened(0.04), KitPoblado.capa_de("piedra"))
		hay_obra = true
	if hay_obra:
		st.generate_tangents()
	var obra: ArrayMesh = st.commit() if hay_obra else null
	var muelles: Array[ArrayMesh] = []
	var madera := kit.color("madera")
	for d in piezas:
		if d["tipo"] != "muelle":
			continue
		var sm := SurfaceTool.new()
		sm.begin(Mesh.PRIMITIVE_TRIANGLES)
		var hu: Vector2 = d["huella"]
		var raiz: Vector2 = d["raiz"]
		var xf := Transform3D(Basis(Vector3.UP, float(d["giro"])), Vector3(raiz.x - anc.x, 0.0, raiz.y - anc.y))
		var y := float(d["suelo"])
		var tablon := kit.color("tablon")
		var ct := KitPoblado.capa_de("tablon")
		KitPoblado.cubierta_muelle(sm, xf * Transform3D(Basis(), Vector3(0.0, y, 0.0)), hu.x, hu.y, tablon, ct)
		var bajo_vigas := y - KitPoblado.TABLON.y - KitPoblado.VIGA.y
		for pl in d["pilotes"]:
			var q: Vector2 = pl["pos"]
			var c := Vector3(q.x - anc.x, 0.0, q.y - anc.y)
			var g := GRUESO_PILOTE * 0.5
			KitPoblado.caja(sm, Transform3D.IDENTITY, c + Vector3(-g, float(pl["pie"]), -g), c + Vector3(g, bajo_vigas, g), tablon.darkened(0.25), ct)
		sm.generate_tangents()
		muelles.append(sm.commit())

	# Lo de lejos: todo en una malla, sin vanos ni parapetos.
	var sl := SurfaceTool.new()
	sl.begin(Mesh.PRIMITIVE_TRIANGLES)
	for d in piezas:
		var xf := _xf(d, anc)
		if d["tipo"] == "muelle":
			var hu: Vector2 = d["huella"]
			var raiz: Vector2 = d["raiz"]
			var xm := Transform3D(Basis(Vector3.UP, float(d["giro"])), Vector3(raiz.x - anc.x, 0.0, raiz.y - anc.y))
			KitPoblado.caja(sl, xm, Vector3(-hu.x * 0.5, float(d["suelo"]) - 0.3, 0.0), Vector3(hu.x * 0.5, float(d["suelo"]), hu.y), madera)
			continue
		if d["tipo"] == "canon_costa":
			continue
		kit.marcador(sl, d["tipo"], xf, false)
		if float(d["suelo"]) - float(d["pie"]) > 0.0:
			var hu: Vector2 = d["huella"]
			var xz := xf
			xz.origin.y = 0.0
			KitPoblado.caja(sl, xz, Vector3(-hu.x * 0.5, float(d["pie"]), -hu.y * 0.5),
				Vector3(hu.x * 0.5, float(d["suelo"]), hu.y * 0.5), piedra.darkened(0.1))
	var lejos := sl.commit()

	# Colisión: una caja por edificio (del pie del zócalo a lo alto de los muros) y la cubierta del muelle.
	var formas: Array[Dictionary] = []
	for d in piezas:
		var hu: Vector2 = d["huella"]
		if d["tipo"] == "muelle":
			var raiz: Vector2 = d["raiz"]
			var b := Basis(Vector3.UP, float(d["giro"]))
			var c := Vector3(raiz.x - anc.x, float(d["suelo"]) - 0.15, raiz.y - anc.y) + b * Vector3(0, 0, hu.y * 0.5)
			var caja := BoxShape3D.new()
			caja.size = Vector3(hu.x, 0.3, hu.y)
			formas.append({"forma": caja, "xf": Transform3D(b, c)})
		elif KitPoblado.es_edificio(d["tipo"]):
			# Las cajas del kit (una con la planta entera; varias en la casa con soportal, para entrar al
			# portal), y la que arranca en el suelo baja hasta el pie del zócalo.
			var pie := float(d["pie"])
			var suelo := float(d["suelo"])
			var xf := _xf(d, anc)
			for c: AABB in kit.cajas_colision(d["tipo"]):
				var y0 := pie if c.position.y < 1e-3 else suelo + c.position.y
				var y1 := suelo + c.end.y
				var caja := BoxShape3D.new()
				caja.size = Vector3(c.size.x, y1 - y0, c.size.z)
				var xc := xf
				xc.origin = xf * Vector3(c.get_center().x, 0.0, c.get_center().z)
				xc.origin.y = (y0 + y1) * 0.5
				formas.append({"forma": caja, "xf": xc})
			# Cada escalera, una rampa (cuña) por la que se anda sin tropezar en los peldaños.
			xf.origin.y = 0.0
			for e in d.get("escaleras", []):
				var rampa := ConvexPolygonShape3D.new()
				rampa.points = e["rampa"]
				formas.append({"forma": rampa, "xf": xf * (e["marco"] as Transform3D)})

	var circ := a.circulo(arch)
	return {"asentamiento": a, "ancla": anc, "piezas": piezas, "buffers": buffers, "orden": orden,
		"obra": obra, "muelles": muelles, "lejos": lejos, "formas": formas,
		"centro": Vector2(circ.x, circ.y), "radio": circ.z}


## Las escaleras de un edificio apoyado en el terreno: una delante de cada puerta que quede a más de una
## contrahuella sobre el suelo de fuera (los arcos del soportal comparten una ancha). Cada una lleva su
## `marco` en la planta del edificio (x a lo largo del muro, y la altura, z hacia fuera desde el centro),
## sus `peldanos` (cajas [lo, hi] en ese marco, cada una de su huella con el pie bajo el terreno) y la
## `rampa` de colisión. Los peldaños bajan desde el borde del zócalo hasta donde el terreno alcanza el
## último (se recalcula: en cuesta abajo, alargar la escalera la hace más alta).
static func _escaleras(d: Dictionary, kit: KitPoblado, rel: Relieve) -> Array[Dictionary]:
	var r: Array[Dictionary] = []
	var hu: Vector2 = d["huella"]
	var b := Basis(Vector3.UP, float(d["giro"]))
	var c: Vector2 = d["centro"]
	var suelo := float(d["suelo"])
	var tramos := {}
	for h in kit.huecos(d["tipo"]):
		var clase: String = h["clase"]
		if clase != "puerta" and clase != "arco":
			continue
		var nl: Vector3 = h["n"]
		var cl: Vector3 = h["centro"]
		var medio := hu.x * 0.5 if absf(nl.x) > 0.5 else hu.y * 0.5
		if cl.dot(nl) < medio - 0.01:
			continue
		var ex := Vector3.UP.cross(nl)
		var x := cl.dot(ex)
		var aw := float(h["ancho"]) * 0.5 + KitPoblado.MARCO + MARGEN_ESCALERA
		var clave := str(nl.round()) + ("arco" if clase == "arco" else str(snappedf(x, 0.01)))
		if tramos.has(clave):
			var t: Dictionary = tramos[clave]
			t["x0"] = minf(t["x0"], x - aw)
			t["x1"] = maxf(t["x1"], x + aw)
		else:
			tramos[clave] = {"n": nl, "ex": ex, "x0": x - aw, "x1": x + aw, "plano": cl.dot(nl),
				"s0": maxf(cl.dot(nl), medio + 0.15)}
	for t: Dictionary in tramos.values():
		var nl: Vector3 = t["n"]
		var ex: Vector3 = t["ex"]
		var x0: float = t["x0"]
		var x1: float = t["x1"]
		var s0: float = t["s0"]
		var terreno := func(x: float, s: float) -> float:
			var l := b * (ex * x + nl * s)
			return rel.altura_en(c + Vector2(l.x, l.z))
		var xm := (x0 + x1) * 0.5
		if suelo - float(terreno.call(xm, s0 + 0.05)) <= CONTRAHUELLA:
			continue
		# Peldaños que solo crecen: el pie es lo más bajo del terreno al final de la escalera en todo su
		# ancho, y se alarga hasta que ninguna contrahuella pasa de la máxima.
		var n := 1
		var pie := 0.0
		while true:
			var fin := s0 + n * HUELLA
			pie = minf(float(terreno.call(xm, fin)), minf(float(terreno.call(x0, fin)), float(terreno.call(x1, fin))))
			var hace_falta := ceili((suelo - pie) / CONTRAHUELLA)
			if hace_falta <= n or n >= PELDANOS_MAX:
				break
			n = mini(hace_falta, PELDANOS_MAX)
		var ch := (suelo - pie) / n
		var peldanos: Array = []
		var hondo := INF
		for k in n:
			var za := s0 + k * HUELLA
			var zb := za + HUELLA
			var bajo := minf(minf(terreno.call(x0, za), terreno.call(x1, za)), minf(terreno.call(x0, zb), terreno.call(x1, zb)))
			bajo = minf(bajo, terreno.call(xm, zb)) - Poblado.HUNDIDO_ZOCALO
			hondo = minf(hondo, bajo)
			peldanos.append([Vector3(x0, bajo, za), Vector3(x1, suelo - (k + 1) * ch, zb)])
		var fin := s0 + n * HUELLA
		var plano: float = t["plano"]
		var rampa := PackedVector3Array()
		for x: float in [x0, x1]:
			rampa.append_array([Vector3(x, suelo, plano), Vector3(x, suelo, s0), Vector3(x, pie, fin),
				Vector3(x, hondo, plano), Vector3(x, hondo, fin)])
		r.append({"marco": Transform3D(Basis(ex, Vector3.UP, nl), Vector3.ZERO), "peldanos": peldanos, "rampa": rampa})
	return r


## Transformación de una pieza respecto al ancla: girada y a la altura de su suelo.
static func _xf(d: Dictionary, anc: Vector2) -> Transform3D:
	var c: Vector2 = d["centro"]
	return Transform3D(Basis(Vector3.UP, float(d["giro"])), Vector3(c.x - anc.x, float(d["suelo"]), c.y - anc.y))


# ── En el principal ──────────────────────────────────────────────────────────────────────────────

## Mete lo planificado: con `de_golpe` todo ahora (pruebas); si no, una parte por frame.
func montar(plan: Dictionary, de_golpe := false) -> void:
	_plan = plan
	asentamiento = plan["asentamiento"]
	var anc: Vector2 = plan["ancla"]
	position = Vector3(anc.x, Oleaje.nivel, anc.y)
	_centro = plan["centro"]
	_radio = plan["radio"]
	name = "Poblado_" + asentamiento.nombre.replace(" ", "_")
	var kit := asentamiento.kit
	_cerca = Node3D.new()
	_cerca.name = "Cerca"
	add_child(_cerca)
	_pasos.clear()
	_pasos.append(func() -> void:
		_lejos = MeshInstance3D.new()
		_lejos.name = "Lejos"
		_lejos.mesh = plan["lejos"]
		_lejos.material_override = kit.material_lejos()
		_lejos.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_lejos.visibility_range_begin = DISTANCIA_CERCA
		_lejos.visibility_range_begin_margin = MARGEN_CERCA
		_lejos.visibility_range_end = DISTANCIA_LEJOS
		_lejos.visibility_range_end_margin = 300.0
		_lejos.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(_lejos))
	if plan["obra"] != null:
		_pasos.append(func() -> void:
			var mi := _de_cerca(MeshInstance3D.new())
			mi.name = "Obra"
			mi.mesh = plan["obra"]
			mi.material_override = kit.material()
			_cerca.add_child(mi))
	for k in (plan["muelles"] as Array).size():
		_pasos.append(func() -> void:
			var mi := _de_cerca(MeshInstance3D.new())
			mi.name = "Muelle_%d" % k
			mi.mesh = plan["muelles"][k]
			mi.material_override = kit.material()
			_cerca.add_child(mi)
			_muelles.append(mi))
	for t in plan["buffers"]:
		_pasos.append(func() -> void:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = kit.malla(t)
			var bf: PackedFloat32Array = plan["buffers"][t]
			mm.instance_count = bf.size() / 12
			mm.buffer = bf
			var mi := _de_cerca(MultiMeshInstance3D.new())
			mi.name = "Piezas_" + t
			mi.multimesh = mm
			_cerca.add_child(mi)
			_mm[t] = mi)
	if de_golpe:
		while not _pasos.is_empty():
			_paso()
		_poner_colision()


func _de_cerca(g: GeometryInstance3D) -> GeometryInstance3D:
	g.visibility_range_end = DISTANCIA_CERCA + MARGEN_CERCA
	g.visibility_range_end_margin = MARGEN_CERCA
	g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return g


func _paso() -> void:
	var f: Callable = _pasos.pop_front()
	var u := Time.get_ticks_usec()
	f.call()
	_tiempos.append((Time.get_ticks_usec() - u) / 1000.0)
	_puestas += 1


func _process(_delta: float) -> void:
	if _plan.is_empty():
		return
	if not _pasos.is_empty():
		_paso()
	# Las piezas de cerca se hunden en bloque por la curvatura (a 400 m son 13 cm; de un extremo a otro
	# del pueblo cambia ±5 cm). La malla lejana lo hace por vértice en su shader.
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		_cerca.position.y = -Horizonte.caida_entre(Vector3(global_position.x + _centro.x - position.x, 0.0,
			global_position.z + _centro.y - position.z), cam.global_position)
	# La colisión solo cerca de algún foco del gestor.
	var d := _distancia_a_focos()
	if _colision == null and d < DISTANCIA_COLISION and montado():
		_poner_colision()
	elif _colision != null and d > DISTANCIA_COLISION_QUITAR:
		_colision.queue_free()
		_colision = null


## Distancia en planta del foco más cercano del gestor al borde del círculo del poblado.
func _distancia_a_focos() -> float:
	var g := get_parent()
	var fs: Array = g.call("focos") if g != null and g.has_method("focos") else []
	var c := Vector2(global_position.x + _centro.x - position.x, global_position.z + _centro.y - position.z)
	var mejor := INF
	for f in fs:
		var p: Vector3 = (f as Node3D).global_position
		mejor = minf(mejor, Vector2(p.x, p.z).distance_to(c) - _radio)
	return mejor


func _poner_colision() -> void:
	if _colision != null:
		return
	_colision = StaticBody3D.new()
	_colision.name = "Colision"
	_colision.collision_layer = 1
	_colision.collision_mask = 0
	for f in _plan["formas"]:
		var cs := CollisionShape3D.new()
		cs.shape = f["forma"]
		cs.transform = f["xf"]
		_colision.add_child(cs)
	add_child(_colision)


# ── Lo que preguntan el gestor y las pruebas ─────────────────────────────────────────────────────

func montado() -> bool:
	return not _plan.is_empty() and _pasos.is_empty()


func piezas_puestas() -> int:
	return _puestas


func tiempos_de_montaje() -> PackedFloat32Array:
	return _tiempos


func lejano_visible() -> bool:
	return _lejos != null and _lejos.is_visible_in_tree()


func tiene_colision() -> bool:
	return _colision != null


## Los edificios tal como están PUESTOS: posición y suelo leídos de cada instancia de su `MultiMesh` y
## del AABB de su malla; el pie del zócalo, del plan con que se hizo la obra. Alturas en metros sobre el
## agua en reposo; `centro` absoluto (x, z).
func edificios() -> Array[Dictionary]:
	var r: Array[Dictionary] = []
	for t in _mm:
		if not KitPoblado.es_edificio(t):
			continue
		r.append_array(_instancias(t))
	return r


func canones() -> Array[Dictionary]:
	var r: Array[Dictionary] = []
	if _mm.has("canon_costa"):
		r = _instancias("canon_costa")
	for e in r:
		var p := asentamiento.piezas[int(e["indice"])]
		e["terraza"] = float((_plan["piezas"][p.sobre] as Dictionary)["suelo"]) + float(asentamiento.kit.dato(
			(_plan["piezas"][p.sobre] as Dictionary)["tipo"], "terraza"))
	return r


func _instancias(t: String) -> Array[Dictionary]:
	var r: Array[Dictionary] = []
	var mi: MultiMeshInstance3D = _mm[t]
	var mm := mi.multimesh
	var suelo_malla := mm.mesh.get_aabb().position.y
	var anc: Vector2 = _plan["ancla"]
	var orden: Array = _plan["orden"][t]
	for i in mm.instance_count:
		var xf := mm.get_instance_transform(i)
		var k: int = orden[i]
		var d: Dictionary = _plan["piezas"][k]
		r.append({"tipo": t, "indice": k, "centro": anc + Vector2(xf.origin.x, xf.origin.z),
			"giro": xf.basis.get_euler().y, "huella": asentamiento.kit.huella(t),
			"suelo": xf.origin.y + suelo_malla, "pie": float(d["pie"]) if t != "canon_costa" else xf.origin.y + suelo_malla})
	return r


## Los muelles PUESTOS: cubierta leída del AABB de su malla; raíz, cabeza y pilotes del plan.
func muelles() -> Array[Dictionary]:
	var r: Array[Dictionary] = []
	var k := 0
	for d in _plan["piezas"]:
		if d["tipo"] != "muelle":
			continue
		var cub := INF
		if k < _muelles.size():
			var caja := _muelles[k].mesh.get_aabb()
			cub = caja.end.y
		r.append({"cubierta": cub, "raiz": d["raiz"], "cabeza": d["cabeza"], "pilotes": d["pilotes"]})
		k += 1
	return r
