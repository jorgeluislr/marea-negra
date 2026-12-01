class_name CosturasRelieve
extends RefCounted

## Cómo se mide si dos celdas del relieve casan en su borde: lo usan la prueba `mapa/costuras` y la
## herramienta `tools/costuras_tierra.tscn`.
##
## Un borde se describe por los vértices que una malla USA en él, como [t, altura] con t en pasos de la
## rejilla fina (4 m), y se compara con el de la vecina muestreando los dos en las 251 posiciones finas:
## los dos son quebradas con los codos en esas posiciones, así que la diferencia máxima cae en una de
## ellas. Una grieta es esa diferencia: por ella se ve el mar o el cielo.


static func hacia(s: String) -> Vector2i:
	return {"N": Vector2i(0, -1), "S": Vector2i(0, 1), "E": Vector2i(1, 0), "O": Vector2i(-1, 0)}[s]


static func opuesto(s: String) -> String:
	return {"N": "S", "S": "N", "E": "O", "O": "E"}[s]


## La fila del borde `s` de una rejilla `lado` × `lado`: N es j = 0, S j = lado−1, O i = 0, E i = lado−1.
static func fila(h: PackedFloat32Array, lado: int, s: String) -> PackedFloat32Array:
	var r := PackedFloat32Array()
	r.resize(lado)
	for t in lado:
		match s:
			"N": r[t] = h[t]
			"S": r[t] = h[(lado - 1) * lado + t]
			"O": r[t] = h[t * lado]
			"E": r[t] = h[t * lado + lado - 1]
	return r


## Los juegos de índices de la superficie 0 de una malla: el principal y los de cada LOD, leídos del
## servidor de render (es lo que se dibuja).
static func niveles(malla: Mesh) -> Array[PackedInt32Array]:
	var sup := RenderingServer.mesh_get_surface(malla.get_rid(), 0)
	var n: int = (malla.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var r: Array[PackedInt32Array] = [_indices(sup["index_data"], n)]
	for l in sup.get("lods", []):
		r.append(_indices(l["index_data"], n))
	return r


static func _indices(datos: PackedByteArray, n_verts: int) -> PackedInt32Array:
	if n_verts > 65535:
		return datos.to_int32_array()
	var r := PackedInt32Array()
	r.resize(datos.size() / 2)
	for k in r.size():
		r[k] = datos.decode_u16(k * 2)
	return r


## Los vértices que usan estos índices en cada borde de una celda de `lado_m` metros, como [t, altura]
## ordenados por t (en pasos de `paso_fino`), y cuántas aristas abiertas NO caen en el borde de la celda
## (un agujero dentro).
static func bordes_de(ix: PackedInt32Array, v: PackedVector3Array, lado_m: float, paso_fino: float) -> Dictionary:
	var usados := {}
	var aristas := {}
	for k in range(0, ix.size(), 3):
		for e in 3:
			var a := ix[k + e]
			var b := ix[k + (e + 1) % 3]
			usados[a] = true
			var clave := Vector2i(mini(a, b), maxi(a, b))
			aristas[clave] = int(aristas.get(clave, 0)) + 1
	var bordes := {"N": [], "S": [], "E": [], "O": []}
	for i in usados:
		var p := v[i]
		if absf(p.z) < 1e-3:
			bordes["N"].append(Vector2(p.x / paso_fino, p.y))
		if absf(p.z - lado_m) < 1e-3:
			bordes["S"].append(Vector2(p.x / paso_fino, p.y))
		if absf(p.x) < 1e-3:
			bordes["O"].append(Vector2(p.z / paso_fino, p.y))
		if absf(p.x - lado_m) < 1e-3:
			bordes["E"].append(Vector2(p.z / paso_fino, p.y))
	for s in bordes:
		bordes[s].sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var metidas := 0
	for clave in aristas:
		if aristas[clave] != 1:
			continue
		var pa := v[clave.x]
		var pb := v[clave.y]
		var en_borde := (absf(pa.z) < 1e-3 and absf(pb.z) < 1e-3) \
			or (absf(pa.z - lado_m) < 1e-3 and absf(pb.z - lado_m) < 1e-3) \
			or (absf(pa.x) < 1e-3 and absf(pb.x) < 1e-3) \
			or (absf(pa.x - lado_m) < 1e-3 and absf(pb.x - lado_m) < 1e-3)
		if not en_borde:
			metidas += 1
	return {"bordes": bordes, "metidas": metidas}


## Los bordes de una malla con su juego de índices `ix`, ya muestreados en las `lado` posiciones finas.
static func perfiles(malla: Mesh, ix: PackedInt32Array, lado: int, paso_fino: float) -> Dictionary:
	var v: PackedVector3Array = malla.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var b: Dictionary = bordes_de(ix, v, (lado - 1) * paso_fino, paso_fino)["bordes"]
	var r := {}
	for s in b:
		r[s] = perfil(b[s], lado)
	return r


## El perfil de un borde muestreado en las `lado` posiciones finas: interpolación lineal entre sus
## vértices. Sin vértices, NAN (no hay borde: es un agujero).
static func perfil(puntos: Array, lado: int) -> PackedFloat32Array:
	var r := PackedFloat32Array()
	r.resize(lado)
	if puntos.size() < 2:
		r.fill(NAN)
		return r
	var k := 0
	for t in lado:
		while k < puntos.size() - 2 and (puntos[k + 1] as Vector2).x < t:
			k += 1
		var a: Vector2 = puntos[k]
		var b: Vector2 = puntos[k + 1]
		r[t] = a.y if b.x <= a.x else lerpf(a.y, b.y, clampf((t - a.x) / (b.x - a.x), 0.0, 1.0))
	return r


## (diferencia máxima, t donde está). Un borde sin vértices es una grieta infinita.
static func max_dif(a: PackedFloat32Array, b: PackedFloat32Array) -> Vector2:
	var r := Vector2(0.0, -1.0)
	for t in a.size():
		var d := absf(a[t] - b[t])
		if is_nan(d):
			return Vector2(INF, t)
		if d > r.x:
			r = Vector2(d, t)
	return r
