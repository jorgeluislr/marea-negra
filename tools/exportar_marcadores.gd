extends SceneTree
## Exporta a .glb el marcador de cada edificio del kit (con vanos, parapetos y la teja en relieve), para
## mirarlo o retocarlo en Blender: con sus normales y el color de vértice como material.
##
##     godot --headless --path . -s tools/exportar_marcadores.gd -- [res://assets/poblados/kit_danes.tres]
##
## Sale a `fuentes/meshy_marcadores/<tipo>.glb`, en metros, con el origen en el suelo y la fachada
## principal mirando a +z.

const SALIDA := "res://fuentes/meshy_marcadores"
## Nombre de cada parte por su capa de material (`KitPoblado.CAPAS`).
const NOMBRES_CAPA := {0: "liso", 1: "revoco", 2: "piedra", 3: "teja", 4: "tablilla", 5: "madera", 6: "cal",
	7: "bajo", 8: "tablas", 9: "hojas", 10: "tablon", 11: "bocas_teja"}


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var ruta := a[0] if a.size() > 0 else "res://assets/poblados/kit_danes.tres"
	var kit := load(ruta) as KitPoblado
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SALIDA))
	for tipo: String in KitPoblado.TIPOS:
		if not KitPoblado.es_edificio(tipo):
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		kit.marcador(st, tipo, Transform3D.IDENTITY, true)
		# Las normales del kit tal cual (las de la teja van redondeadas a propósito) y el color de
		# vértice como material: el shader del juego no viaja en el glTF.
		var malla := st.commit()
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		var raiz := Node3D.new()
		raiz.name = tipo
		# Por partes: un objeto por capa de material (muros, teja, bocas, hojas…), para tocar cada una
		# por separado en Blender.
		var arr := malla.surface_get_arrays(0)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var colr: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
		var partes := {}
		for t in range(0, pos.size(), 3):
			var c := roundi(uv2[t].x)
			if not partes.has(c):
				var sp := SurfaceTool.new()
				sp.begin(Mesh.PRIMITIVE_TRIANGLES)
				partes[c] = sp
			var sp: SurfaceTool = partes[c]
			for i in 3:
				sp.set_color(colr[t + i])
				sp.set_normal(nor[t + i])
				sp.set_uv(uv[t + i])
				sp.set_uv2(uv2[t + i])
				sp.add_vertex(pos[t + i])
		for c in partes:
			var parte: ArrayMesh = (partes[c] as SurfaceTool).commit()
			parte.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.name = "%s_%s" % [tipo, NOMBRES_CAPA.get(c, str(c))]
			mi.mesh = parte
			raiz.add_child(mi)
			mi.owner = raiz
		var doc := GLTFDocument.new()
		var estado := GLTFState.new()
		var err := doc.append_from_scene(raiz, estado)
		var destino := ProjectSettings.globalize_path("%s/%s.glb" % [SALIDA, tipo])
		if err == OK:
			err = doc.write_to_filesystem(estado, destino)
		var caja := malla.get_aabb()
		print("%-8s %s  caja %.1f × %.1f × %.1f m  %d triángulos" % [tipo, "OK" if err == OK else "ERROR %d" % err,
			caja.size.x, caja.size.y, caja.size.z, malla.surface_get_array_len(0) / 3])
		raiz.free()
	quit()
