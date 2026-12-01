class_name BajoAgua
extends MeshInstance3D

## La vista de debajo del agua: una niebla oscura que no deja ver más allá de `vista` metros
## (29-11-2026, el usuario). La monta `mar.gd`; el porqué de cómo se dibuja está en
## `bajo_agua.gdshader`.
##
## La altura de la lámina es la de `Oleaje`, la misma con la que flota el barco: no hay zona de agua
## dibujada a mano que se pueda desajustar.

## Hasta dónde se ve bajo el agua, en metros. En el Caribe se ve a 20-30; aquí, algo menos a propósito.
@export_range(4.0, 60.0) var vista := 18.0
## Por encima de esto sobre la lámina ni se dibuja: el plano cercano de la cámara no puede mojarse.
const MARGEN := 0.6
## La luz con la que el color de la niebla es el suyo: el sol del mediodía (`Cielo.ENERGIA_SOL`).
const LUZ_PLENA := 2.6

var _mat: ShaderMaterial
var _tinte: ShaderMaterial
var _luz: DirectionalLight3D


func _ready() -> void:
	var cuadro := QuadMesh.new()
	cuadro.size = Vector2(2, 2)
	mesh = cuadro
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://assets/shaders/bajo_agua.gdshader")
	# Después del mar y de todo lo transparente.
	_mat.render_priority = 100
	material_override = _mat
	# La pasada que apaga por canal va en un cuadro aparte, justo antes que la niebla.
	_tinte = ShaderMaterial.new()
	_tinte.shader = load("res://assets/shaders/bajo_agua_tinte.gdshader")
	_tinte.render_priority = 99
	var otro := MeshInstance3D.new()
	otro.name = "Tinte"
	otro.mesh = cuadro
	otro.material_override = _tinte
	otro.cast_shadow = SHADOW_CASTING_SETTING_OFF
	otro.extra_cull_margin = 16384.0
	add_child(otro)
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0
	top_level = true
	visible = false


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		visible = false
		return
	var p := cam.global_position
	var xz := Vector2(p.x, p.z)
	var y: float = Oleaje.altura_en(xz)
	visible = p.y < y + MARGEN
	if not visible:
		return
	# Delante de la cámara para que el motor no la descarte; el vértice la lleva a la pantalla.
	global_position = p - cam.global_basis.z
	_mat.set_shader_parameter("vista", vista)
	for mat in [_mat, _tinte]:
		mat.set_shader_parameter("ola_y", y)
		mat.set_shader_parameter("ola_n", Oleaje.normal(xz))
	var luz := _luz_del_dia()
	_mat.set_shader_parameter("luz", luz)
	# El techo de agua refleja esta misma niebla (ver `agua.gdshader`).
	var mar := (get_parent() as MeshInstance3D).material_override as ShaderMaterial
	if mar != null:
		mar.set_shader_parameter("luz_dentro", luz * exp(-0.07 * maxf(y - p.y, 0.0)))


## Cuánta luz entra en el agua: la del astro por lo alto que está, más algo del cielo. De noche, casi nada.
func _luz_del_dia() -> Vector3:
	if not is_instance_valid(_luz):
		var hay := get_tree().root.find_children("*", "DirectionalLight3D", true, false)
		_luz = hay[0] as DirectionalLight3D if not hay.is_empty() else null
	if _luz == null:
		return Vector3.ONE * 0.5
	if not _luz.visible:
		return Vector3.ONE * 0.01
	var alto := sqrt(maxf(_luz.global_basis.z.y, 0.0))
	var c := _luz.light_color
	return Vector3(c.r, c.g, c.b) * (_luz.light_energy / LUZ_PLENA) * (0.15 + 0.85 * alto)
