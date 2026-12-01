extends Node
## Fotografía el casco del juego y una baja candidata con la misma cámara, luz y hora. La
## candidata se monta encima en ejecución: `balandra.glb` no se toca.
@export var carpeta := ""
@export_file("*.glb") var candidata := "res://assets/models/prueba/casco_bk_3850.glb"

const VISTAS := {
	"costado": [Vector3(0, 2, 13), Vector3(0, 1, 0)],
	"proa": [Vector3(-11, 2.5, 6), Vector3(-3.5, 1.2, 0)],
	"popa": [Vector3(8.5, 2.6, 7.5), Vector3(3.5, 1.2, 0)],
}

var _cam: Camera3D


func _ready() -> void: _correr()


func _casco(barco: Node) -> MeshInstance3D:
	for m in barco.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		for i in (mi.mesh.get_surface_count() if mi.mesh else 0):
			var mat := mi.mesh.surface_get_material(i)
			if mat and mat.resource_name == "mat_horneado_C":
				return mi
	return null


func _fotos(casco: Node3D, sufijo: String) -> void:
	for nombre in VISTAS:
		var t := casco.global_transform
		_cam.look_at_from_position(t * VISTAS[nombre][0], t * VISTAS[nombre][1], t.basis.y)
		await get_tree().create_timer(0.5).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(carpeta.path_join("g_%s_%s.png" % [nombre, sufijo]))


func _correr() -> void:
	await get_tree().create_timer(3.0).timeout
	var barco: Node = get_tree().get_nodes_in_group("barco_activo")[0]
	barco.set("anclado", true)
	await get_tree().create_timer(3.0).timeout
	var viejo := _casco(barco)
	_cam = Camera3D.new()
	_cam.fov = 45.0
	add_child(_cam)
	_cam.current = true
	await _fotos(viejo, "actual")

	var nuevo: Node3D = load(candidata).instantiate()
	viejo.get_parent().add_child(nuevo)
	nuevo.global_transform = viejo.global_transform
	var orig := viejo.mesh.surface_get_material(0) as BaseMaterial3D
	for m in nuevo.find_children("*", "MeshInstance3D", true, false):
		var mat := (m as MeshInstance3D).mesh.surface_get_material(0) as BaseMaterial3D
		mat.resource_name = "mat_horneado_C"
		mat.metallic = orig.metallic
		mat.metallic_specular = orig.metallic_specular
		mat.roughness = orig.roughness
		mat.cull_mode = orig.cull_mode
		print("CANDIDATA tris ", (m as MeshInstance3D).mesh.get_faces().size() / 3)
	for a in barco.get("acabado_madera"):
		print("ACABADO ", a.aplicar(nuevo))
	viejo.visible = false
	await _fotos(viejo, "bk3850")
	get_tree().quit()
