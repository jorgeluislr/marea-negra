class_name Asentamiento
extends Resource

## Un poblado, puerto o fortaleza del mundo abierto, como DATO: qué es, de quién, qué ofrece, dónde
## está y de qué piezas se compone. Lo construye `Poblado` y lo pone el `GestorTierra` por distancia.
##
## Las piezas van a escala 1:1 (casas de verdad) sobre un mapa a 1/12, así que la planta NO es la
## histórica a escala —La Habana amurallada cabría en 100 × 70 m—: es una planta CONDENSADA con un
## número de edificios representativo, apoyada en la costa real.

enum Tamano { ALDEA, PUEBLO, CIUDAD, FORTALEZA }

@export var nombre := ""
## "espana", "inglaterra", "francia", "holanda", "dinamarca", "piratas"… Decide el estilo del kit.
@export var nacion := ""
@export var tamano: Tamano = Tamano.PUEBLO
## Lo que ofrece al jugador: "comerciar", "reparar", "reclutar".
@export var servicios := PackedStringArray()
## Si recibe al jugador a cañonazos.
@export var hostil := false
## Posición REAL del ancla del plano local (grados; oeste negativo). El ancla es el origen de las
## `piezas`.
@export var latitud := 0.0
@export var longitud := 0.0
## Giro del plano local sobre el mundo (grados). Con 0, x local = este y z local = sur.
@export var giro := 0.0
@export var kit: KitPoblado
@export var piezas: Array[PiezaPoblado] = []
## Datos históricos, fuentes y lo que no es seguro.
@export_multiline var nota := ""


## El ancla en el mundo (x, z absolutos).
func ancla(arch: Archipielago) -> Vector2:
	return arch.de_lat_lon(latitud, longitud)


## Un punto del plano local, en el mundo (x, z absolutos).
func a_mundo(arch: Archipielago, local: Vector2) -> Vector2:
	var b := Basis(Vector3.UP, deg_to_rad(giro))
	var l := b * Vector3(local.x, 0.0, local.y)
	return ancla(arch) + Vector2(l.x, l.z)


## Las cuatro esquinas de la planta de la pieza `i`, en el mundo.
func esquinas(arch: Archipielago, i: int) -> PackedVector2Array:
	var p := piezas[i]
	var hu := kit.huella(p.tipo, p.largo)
	var g := deg_to_rad(giro + p.giro)
	var b := Basis(Vector3.UP, g)
	var c := a_mundo(arch, p.posicion)
	# El muelle se describe por su RAÍZ: su planta va de ahí hacia +z local.
	var dz := hu.y * 0.5 if p.tipo == "muelle" else 0.0
	var r := PackedVector2Array()
	for e in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var l := b * Vector3(e.x * hu.x * 0.5, 0.0, e.y * hu.y * 0.5 + dz)
		r.append(c + Vector2(l.x, l.z))
	return r


## La planta del poblado en el mundo: la envolvente convexa de todas sus piezas más un `margen`. Dentro
## no crece vegetación (`Vegetacion.poner_claros`).
func planta(arch: Archipielago, margen := 6.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in piezas.size():
		pts.append_array(esquinas(arch, i))
	var casco := Geometry2D.convex_hull(pts)
	if margen <= 0.0:
		return casco
	var r := Geometry2D.offset_polygon(casco, margen)
	return r[0] if not r.is_empty() else casco


## Centro y radio del círculo que envuelve la planta (x, z, r), para lo que solo admite círculos (el
## claro de la copa lejana en `tierra.gdshader`, la distancia de carga).
func circulo(arch: Archipielago, margen := 6.0) -> Vector3:
	var pl := planta(arch, margen)
	var caja := Rect2(pl[0], Vector2.ZERO)
	for p in pl:
		caja = caja.expand(p)
	var c := caja.get_center()
	var r := 0.0
	for p in pl:
		r = maxf(r, c.distance_to(p))
	return Vector3(c.x, c.y, r)
