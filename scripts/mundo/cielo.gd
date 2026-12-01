class_name Cielo
extends Node
## El cielo del mundo: pone el sol, la luna, las estrellas y las nubes según la fecha y el estado de
## la mar, y de ahí sale toda la luz de la escena.
##
## `calcular()` es una función pura de la fecha y la cobertura: la misma fecha da el mismo cielo, y
## por eso una partida cargada a cualquier hora queda bien en el primer frame. La fecha solo se sigue
## si alguien lo pide (`seguir_calendario`, lo enciende `Clima` en la escena que se juega); si no, en
## pruebas y herramientas, es siempre la misma mañana despejada.
##
## Lo que depende del tiempo que hace es la `cobertura`: 0 limpio, 1 tormenta. Sale de la fuerza del
## viento, que es lo que levanta la mar, con la misma inercia lenta que la mar.

## Ancho y alto del disco del sol y de la luna en lo alto, en grados: el doble de los 0,53° reales,
## porque en una pantalla el real se ve diminuto (decisión del usuario, 30-10-2026).
const DISCO_ALTO := 1.06
## Cuánto crece en el horizonte. El ángulo real no cambia: es la ilusión del horizonte, que el ojo ve
## de 1,5 a 2 veces más grande, y el juego la pinta.
const DISCO_HORIZONTE := 1.75
## Cuánto lo aplasta en vertical la refracción al ponerse (real: ~0,83, y esto sí es físico).
const DISCO_ACHATADO := 0.82

## Nubes a unos 2 km: a fuerza 1 (12 m/s) corren 0,006 alturas por segundo, en unidades de `ruido`.
const VELOCIDAD_NUBES := 0.00074
## Segundos que tarda la cobertura en acercarse a la que pide el viento: la de la mar (`Oleaje.inercia`).
const INERCIA := 25.0

## Energía de la luz del sol a pleno día y de la luna llena alta, con cielo despejado.
const ENERGIA_SOL := 2.6
const ENERGIA_LUNA := 0.1
const COLOR_SOL_ALTO := Color(1.0, 0.96, 0.9)
const COLOR_SOL_BAJO := Color(1.0, 0.5, 0.22)
const COLOR_LUNA := Color(0.62, 0.72, 1.0)
## Hasta dónde abre la exposición de noche: la adaptación del ojo.
const EXPOSICION_NOCHE := 2.6
const AMBIENTE_NOCHE := 5.0
## Fecha fija cuando no se sigue el calendario.
const FECHA_FIJA := Vector3i(1715, 6, 1)

## Hora fija, si no se sigue el calendario.
@export var hora_fija := 10.0
var seguir_calendario := false
var cobertura := 0.45
var _desfase := Vector2.ZERO
var _luz: DirectionalLight3D
var _entorno: Environment
var _mat: ShaderMaterial
var _primero := true
var _rayos: Relampago


func _ready() -> void:
	add_to_group("cielo")
	_luz = get_parent().get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	var w := get_parent().get_node_or_null("WorldEnvironment") as WorldEnvironment
	if w != null:
		_entorno = w.environment
		_mat = _entorno.sky.sky_material as ShaderMaterial
	Ajustes.graficos_cambiados.connect(_aplicar_calidad)
	_aplicar_calidad()
	_rayos = Relampago.new()
	_rayos.name = "Relampago"
	add_child(_rayos)


func instante() -> float:
	if seguir_calendario:
		return Calendario.instante
	return Calendario.dia_juliano(FECHA_FIJA.x, FECHA_FIJA.y, FECHA_FIJA.z) + hora_fija / 24.0


func _process(delta: float) -> void:
	var t := instante()
	var pedida := cobertura_de(t, Viento.fuerza_base)
	cobertura = pedida if _primero else lerpf(cobertura, pedida, 1.0 - exp(-delta / INERCIA))
	_primero = false
	var v := Vector2(Viento.direccion_base.x, Viento.direccion_base.z).normalized()
	_desfase = desfase_tras(_desfase, v, delta * Viento.fuerza_base)
	RenderingServer.global_shader_parameter_set("nubes_desfase", _desfase)
	_aplicar(calcular(t, cobertura))
	_rayos.cobertura = cobertura
	_rayos.ganancia = 1.0 / _entorno.tonemap_exposure if _entorno != null else 1.0
	if _mat != null:
		var dd := _rayos.direccion
		_mat.set_shader_parameter("destello", Vector4(dd.x, dd.y, dd.z, _rayos.intensidad))


func _aplicar_calidad() -> void:
	if _mat != null:
		_mat.set_shader_parameter("octavas", int(Ajustes.parametros_nubes()["octavas"]))
		_mat.set_shader_parameter("sombra_nubes", bool(Ajustes.parametros_nubes()["sombra"]))


func _aplicar(e: Dictionary) -> void:
	if _luz != null:
		var hay: bool = e["astro"] != ""
		_luz.visible = hay
		if hay:
			var d: Vector3 = e["direccion"]
			_luz.global_basis = Basis.looking_at(-d, Vector3.UP if absf(d.y) < 0.999 else Vector3.RIGHT)
			_luz.light_color = e["color"]
			_luz.light_energy = e["energia"]
	if _entorno != null:
		_entorno.tonemap_exposure = e["exposicion"]
		_entorno.ambient_light_energy = e["ambiente"]
	if _mat != null:
		for k in ["sol_dir", "luna_dir", "luz_luna", "disco_sol", "tam_sol", "tam_luna", "cielo_local", "cobertura"]:
			_mat.set_shader_parameter(k, e[k])


## Lo que pide el tiempo que hace: el viento marca el fondo, y con viento normal las nubes van y vienen
## con la fecha, de mañana clara a tarde cubierta. No hay frentes: una tormenta la trae solo el viento.
static func cobertura_de(t: float, fuerza: float) -> float:
	var fondo := 0.30
	if fuerza > 1.45:
		fondo = remap(fuerza, 1.45, 1.9, 0.75, 1.0)
	elif fuerza > 1.0:
		fondo = remap(fuerza, 1.0, 1.45, 0.45, 0.75)
	elif fuerza > 0.35:
		fondo = remap(fuerza, 0.35, 1.0, 0.30, 0.45)
	var vaiven := 0.09 * sin(TAU * t / 3.7) + 0.05 * sin(TAU * t / 1.3 + 1.0)
	return clampf(fondo + vaiven * (1.0 - smoothstep(0.7, 1.0, fondo)), 0.0, 1.0)


## Ancho y alto del disco en grados, según la `y` de la dirección del astro.
static func tamano_disco(y: float) -> Vector2:
	var t := smoothstep(0.0, 0.35, y)
	var ancho := DISCO_ALTO * lerpf(DISCO_HORIZONTE, 1.0, t)
	return Vector2(ancho, ancho * lerpf(DISCO_ACHATADO, 1.0, t))


## Desfase de las nubes tras `segundos` de viento `v`: el dibujo se corre al revés que su lectura.
static func desfase_tras(d: Vector2, v: Vector2, segundos: float) -> Vector2:
	return d - v * VELOCIDAD_NUBES * segundos


## Todo lo que el cielo pone en la escena para esta fecha y esta cobertura.
static func calcular(t: float, cob: float) -> Dictionary:
	var s := Astros.sol(t)
	var l := Astros.luna(t)
	var il := Astros.iluminada(t)
	var oscuro := smoothstep(0.7, 1.0, cob)
	# Lo que deja pasar la capa de nubes a la luz directa.
	var paso := (1.0 - 0.75 * cob * cob) * (1.0 - 0.75 * oscuro)
	var e := {"astro": "", "direccion": Vector3.UP, "energia": 0.0, "color": Color.WHITE}
	if s.y > -0.03:
		var fuerza := pow(smoothstep(-0.03, 0.3, s.y), 0.8)
		e["astro"] = "sol"
		e["direccion"] = s
		e["energia"] = ENERGIA_SOL * fuerza * paso
		e["color"] = COLOR_SOL_BAJO.lerp(COLOR_SOL_ALTO, smoothstep(0.02, 0.4, s.y))
	elif s.y < -0.06 and l.y > 0.0:
		e["astro"] = "luna"
		e["direccion"] = l
		e["energia"] = ENERGIA_LUNA * il * smoothstep(0.0, 0.2, l.y) * smoothstep(-0.06, -0.12, s.y) * paso
		e["color"] = COLOR_LUNA
	var noche := 1.0 - smoothstep(-0.18, 0.05, s.y)
	e["exposicion"] = lerpf(1.0, EXPOSICION_NOCHE, noche)
	# De noche el reflejo del cielo es casi nada: se abre el ambiente para que el barco se distinga.
	e["ambiente"] = lerpf(1.0, 0.4, oscuro) * lerpf(1.0, AMBIENTE_NOCHE, noche)
	e["sol_dir"] = s
	e["luna_dir"] = l
	var cl := COLOR_LUNA * il * smoothstep(-0.05, 0.1, l.y) * (1.0 - smoothstep(-0.2, 0.0, s.y) * 0.8)
	e["luz_luna"] = Vector3(cl.r, cl.g, cl.b)
	e["disco_sol"] = 1.0 - smoothstep(0.55, 0.9, cob)
	e["tam_sol"] = tamano_disco(s.y)
	e["tam_luna"] = tamano_disco(l.y)
	e["cielo_local"] = Astros.cielo_a_local(t).transposed()
	e["cobertura"] = cob
	return e
