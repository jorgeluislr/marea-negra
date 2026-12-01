class_name Astros
extends RefCounted
## Dónde están el sol, la luna y las estrellas según la fecha del `Calendario`: funciones puras.
##
## Direcciones en el mundo del juego: este = +X, arriba = +Y, norte = −Z (`Archipielago.de_lat_lon`).
## El `instante` es el del `Calendario` (día juliano cronológico, fracción desde la medianoche) y se
## toma como hora SOLAR local: a las 12:00 el sol culmina siempre. Las fórmulas son las de baja
## precisión del Astronomical Almanac, de sobra para un juego: el sol a ~1' y la luna a ~0,3°.

## Latitud del Caribe del juego, en grados.
const LATITUD := 18.0
const OBLICUIDAD := 23.439


## Días desde J2000 (el mediodía del 1-1-2000).
static func _dias(instante: float) -> float:
	return instante - 0.5 - 2451545.0


static func _longitud_sol(n: float) -> float:
	var l := 280.460 + 0.9856474 * n
	var g := deg_to_rad(357.528 + 0.9856003 * n)
	return l + 1.915 * sin(g) + 0.020 * sin(2.0 * g)


## Ascensión recta y declinación, en grados, de una longitud y latitud eclípticas en grados.
static func _ecuatoriales(lon: float, lat: float) -> Vector2:
	var l := deg_to_rad(lon)
	var b := deg_to_rad(lat)
	var e := deg_to_rad(OBLICUIDAD)
	var x := cos(b) * cos(l)
	var y := cos(e) * cos(b) * sin(l) - sin(e) * sin(b)
	var z := sin(e) * cos(b) * sin(l) + cos(e) * sin(b)
	return Vector2(rad_to_deg(atan2(y, x)), rad_to_deg(asin(z)))


## Longitud y latitud eclípticas de la luna, en grados.
static func _pos_luna(n: float) -> Vector2:
	var t := n / 36525.0
	var s := func(a: float, b: float) -> float: return sin(deg_to_rad(a + b * t))
	var lon: float = 218.32 + 481267.881 * t + 6.29 * s.call(135.0, 477198.87) - 1.27 * s.call(259.3, -413335.36) \
		+ 0.66 * s.call(235.7, 890534.22) + 0.21 * s.call(269.9, 954397.74) - 0.19 * s.call(357.5, 35999.05) \
		- 0.11 * s.call(186.5, 966404.03)
	var lat: float = 5.13 * s.call(93.3, 483202.02) + 0.28 * s.call(228.2, 960400.89) \
		- 0.28 * s.call(318.3, 6003.15) - 0.17 * s.call(217.6, -407332.21)
	return Vector2(lon, lat)


## Tiempo sidéreo local en grados: la ascensión recta que pasa ahora por el meridiano. Como la hora
## es solar, es la del sol más su ángulo horario.
static func tiempo_sidereo(instante: float) -> float:
	var sol_ar := _ecuatoriales(_longitud_sol(_dias(instante)), 0.0).x
	return sol_ar + (instante - floorf(instante) - 0.5) * 360.0


## Dirección en el mundo de un punto con ese ángulo horario y declinación (grados).
static func _local(horario: float, dec: float, lat: float) -> Vector3:
	var h := deg_to_rad(horario)
	var d := deg_to_rad(dec)
	var f := deg_to_rad(lat)
	return Vector3(-cos(d) * sin(h), sin(f) * sin(d) + cos(f) * cos(d) * cos(h),
		-(cos(f) * sin(d) - sin(f) * cos(d) * cos(h)))


## Dirección hacia el sol.
static func sol(instante: float, lat := LATITUD) -> Vector3:
	var dec := _ecuatoriales(_longitud_sol(_dias(instante)), 0.0).y
	return _local((instante - floorf(instante) - 0.5) * 360.0, dec, lat)


## Dirección hacia la luna.
static func luna(instante: float, lat := LATITUD) -> Vector3:
	var p := _pos_luna(_dias(instante))
	var eq := _ecuatoriales(p.x, p.y)
	return _local(tiempo_sidereo(instante) - eq.x, eq.y, lat)


## Fracción de la cara visible de la luna que está iluminada: 0 nueva, 1 llena.
static func iluminada(instante: float) -> float:
	var n := _dias(instante)
	var p := _pos_luna(n)
	var e := deg_to_rad(p.x - _longitud_sol(n))
	return (1.0 - cos(e) * cos(deg_to_rad(p.y))) * 0.5


## Rotación del cielo: lleva un vector ecuatorial (x hacia AR 0, z hacia el polo norte) al mundo.
static func cielo_a_local(instante: float, lat := LATITUD) -> Basis:
	var ts := tiempo_sidereo(instante)
	return Basis(_local(ts, 0.0, lat), _local(ts - 90.0, 0.0, lat), _local(0.0, 90.0, lat))
