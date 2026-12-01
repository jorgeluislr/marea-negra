class_name Relampago
extends Node3D
## Los rayos de la tormenta: el trazo, el destello en las nubes y en la escena, y el trueno.
##
## Cuelga de `Cielo`, que le da la cobertura. Solo caen con el cielo cerrado. La luz es un sol aparte
## sin sombras, encendido unas décimas; el trueno llega a la velocidad del sonido y su archivo depende
## de la distancia: cerca, restallido; lejos, solo el retumbo.

const SONIDO := 340.0
## Cobertura a partir de la que caen rayos, y la espera media entre rayos en tormenta cerrada.
const COBERTURA_RAYOS := 0.85
const ESPERA_MINIMA := 9.0
## Del rayo a la nube, en metros.
const ALTURA_NUBE := 900.0
const DURACION := 0.45
## Energía de la luz en el pico del destello.
const ENERGIA := 2.2
const TRUENOS := ["res://assets/audio/trueno_1.wav", "res://assets/audio/trueno_2.wav", "res://assets/audio/trueno_3.wav"]

## Intensidad del destello ahora, de 0 a ~1,5.
var intensidad := 0.0
## Segundos hasta el trueno pendiente; negativo si no hay.
var trueno_en := -1.0
var cobertura := 0.0
## Lo que escala la luz del rayo: con la exposición abierta de noche, el mismo rayo deslumbraría.
var ganancia := 1.0
var direccion := Vector3.UP

var _t := INF
var _golpes: Array[Vector2] = []
var _espera := 4.0
var _distancia := 0.0
var _luz: DirectionalLight3D
var _malla: MeshInstance3D
var _sonido: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	top_level = true
	_rng.randomize()
	_luz = DirectionalLight3D.new()
	_luz.light_color = Color(0.78, 0.84, 1.0)
	_luz.shadow_enabled = false
	_luz.visible = false
	add_child(_luz)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(4.0, 4.2, 5.0)
	_malla = MeshInstance3D.new()
	_malla.material_override = mat
	_malla.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_malla.visible = false
	add_child(_malla)
	_sonido = AudioStreamPlayer.new()
	add_child(_sonido)


## Segundos de media entre rayos con esta cobertura; infinito si no caen.
func espera_media(cob: float) -> float:
	if cob < COBERTURA_RAYOS:
		return INF
	return ESPERA_MINIMA * lerpf(2.2, 1.0, (cob - COBERTURA_RAYOS) / (1.0 - COBERTURA_RAYOS))


func mallas_visibles() -> bool:
	return _malla.visible


## Quita lo pendiente: sin trueno ni destello.
func cancelar() -> void:
	trueno_en = -1.0
	_t = INF
	intensidad = 0.0
	_luz.visible = false
	_malla.visible = false


## Un rayo en esa dirección horizontal desde la cámara, a `distancia` metros.
func disparar(hacia: Vector3, distancia: float) -> void:
	direccion = Vector3(hacia.x, 0.25, hacia.z).normalized()
	_distancia = distancia
	_t = 0.0
	# Dos o tres golpes de luz muy seguidos, como el rayo real: [cuándo, fuerza].
	_golpes = [Vector2(0.0, 1.0), Vector2(_rng.randf_range(0.07, 0.13), _rng.randf_range(0.5, 0.9))]
	if _rng.randf() < 0.6:
		_golpes.append(Vector2(_rng.randf_range(0.2, 0.3), _rng.randf_range(0.3, 0.6)))
	_luz.visible = true
	_luz.global_basis = Basis.looking_at(-Vector3(hacia.x, 0.5, hacia.z).normalized())
	trueno_en = distancia / SONIDO
	_trazo(hacia, distancia)


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cobertura >= COBERTURA_RAYOS:
		_espera -= delta
		if _espera <= 0.0 and cam != null:
			_espera = _rng.randf_range(0.4, 1.6) * espera_media(cobertura)
			var a := _rng.randf() * TAU
			disparar(Vector3(cos(a), 0.0, sin(a)), _rng.randf_range(1200.0, 6000.0))
	if trueno_en >= 0.0:
		trueno_en -= delta
		if trueno_en < 0.0:
			_tronar()
	if is_inf(_t):
		return
	_t += delta
	intensidad = 0.0
	for g in _golpes:
		if _t >= g.x:
			intensidad += g.y * exp(-(_t - g.x) / 0.05)
	_luz.light_energy = intensidad * ENERGIA * ganancia
	_malla.visible = _t < 0.22 and intensidad > 0.05
	if _t > DURACION:
		_t = INF
		intensidad = 0.0
		_luz.visible = false
		_malla.visible = false


func _tronar() -> void:
	var i := 0 if _distancia < 2000.0 else (1 if _distancia < 4000.0 else 2)
	_sonido.stream = load(TRUENOS[i])
	_sonido.volume_db = -2.0 - 12.0 * log(_distancia / 1000.0 + 1.0) / log(10.0)
	_sonido.pitch_scale = _rng.randf_range(0.85, 1.1)
	_sonido.play()


## La cinta del rayo: una línea quebrada de la nube al mar, con dos ramas, siempre de cara a la cámara.
func _trazo(hacia: Vector3, distancia: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var base := cam.global_position + Vector3(hacia.x, 0.0, hacia.z).normalized() * distancia
	base.y = Oleaje.nivel
	var ojo := cam.global_position
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ancho := clampf(distancia * 0.0022, 2.5, 12.0)
	var cuerpo := _quebrada(base + Vector3(0, ALTURA_NUBE, 0), base, 6, ALTURA_NUBE * 0.16)
	_cinta(st, cuerpo, ancho, ojo)
	for k in 2:
		var de: Vector3 = cuerpo[int(cuerpo.size() * _rng.randf_range(0.2, 0.55))]
		var a := de + Vector3(_rng.randf_range(-260, 260), -_rng.randf_range(160, 340), _rng.randf_range(-260, 260))
		_cinta(st, _quebrada(de, a, 4, 70.0), ancho * 0.45, ojo)
	_malla.mesh = st.commit()
	_malla.global_transform = Transform3D.IDENTITY


func _quebrada(a: Vector3, b: Vector3, niveles: int, salto: float) -> PackedVector3Array:
	var p := PackedVector3Array([a, b])
	for n in niveles:
		var q := PackedVector3Array()
		for i in p.size() - 1:
			q.append(p[i])
			q.append((p[i] + p[i + 1]) * 0.5 + Vector3(_rng.randfn(0, salto), _rng.randfn(0, salto * 0.2), _rng.randfn(0, salto)))
		q.append(p[-1])
		p = q
		salto *= 0.55
	return p


func _cinta(st: SurfaceTool, p: PackedVector3Array, ancho: float, ojo: Vector3) -> void:
	for i in p.size() - 1:
		var lado := (p[i + 1] - p[i]).cross(ojo - p[i]).normalized() * ancho * 0.5
		var a := p[i] - lado
		var b := p[i] + lado
		var c := p[i + 1] + lado
		var d := p[i + 1] - lado
		for v in [a, b, c, a, c, d]:
			st.add_vertex(v)
