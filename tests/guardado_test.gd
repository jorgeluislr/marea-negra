class_name GuardadoTest
extends RefCounted

## Paquete `guardado`: el formato de las partidas de «Navegar el Caribe» (`PartidaGuardada`) y lo
## que el barco trae al nacer de una partida (`Guardado.preparar_barco`).
##
## Lo que necesita cambiar de escena —guardar desde la pausa, cargar desde el menú, que las telas
## nazcan enteras y el casco se pose sin salto— no cabe aquí, porque cambiar de escena tiraría la
## batería: lo prueba `tools/guardado_ida_vuelta.tscn`. Esto es lo rápido que lo sostiene.
##
## Escribe en su propia carpeta y la borra: no toca las partidas del jugador.

const CARPETA := "user://partidas_prueba_bateria/"


static func correr(m: MarcoPruebas, arbol: SceneTree) -> void:
	m.paquete("guardado")
	var antes := PartidaGuardada.carpeta
	PartidaGuardada.carpeta = CARPETA
	_borrar()
	if m.escenario("formato"):
		_formato(m)
	if m.escenario("versiones"):
		_versiones(m)
	if m.escenario("ranuras"):
		await _ranuras(m, arbol)
	if m.escenario("barco"):
		await _barco(m, arbol)
	if m.escenario("vela_recogida"):
		await _vela_recogida(m, arbol)
	_borrar()
	PartidaGuardada.carpeta = antes


## Lo escrito vuelve igual, cifra a cifra: la posición absoluta son decenas de kilómetros en doble
## precisión, y con las seis cifras por defecto de JSON se perderían metros.
static func _formato(m: MarcoPruebas) -> void:
	var d := {
		"calendario": 2347589.123456789,
		"origen": [123456.0, -98765.0],
		"barco": {"pos": [0.123456789, 1.7, -1999.98765], "rumbo": -2.718281828,
			"vias": ["babor", "babor", "proa"]},
	}
	m.comprobar(PartidaGuardada.escribir("1", d), "escribe una partida")
	var l := PartidaGuardada.leer("1")
	m.comprobar(int(l.get("version", 0)) == PartidaGuardada.VERSION, "lleva su versión",
		str(l.get("version")))
	m.comprobar(float(l.get("calendario", 0.0)) == d["calendario"], "la fecha vuelve exacta",
		"%.9f" % float(l.get("calendario", 0.0)))
	m.comprobar(l.get("origen", []) == d["origen"], "el origen vuelve exacto", str(l.get("origen")))
	var lb: Dictionary = l.get("barco", {})
	m.comprobar(PartidaGuardada.v3(lb.get("pos")) == PartidaGuardada.v3(d["barco"]["pos"])
		and float(lb.get("rumbo", 0.0)) == d["barco"]["rumbo"], "posición y rumbo vuelven exactos",
		"%s %s" % [lb.get("pos"), lb.get("rumbo")])
	m.comprobar(lb.get("vias", []) == d["barco"]["vias"], "las vías vuelven", str(lb.get("vias")))
	m.comprobar(not FileAccess.file_exists(PartidaGuardada.ruta("1") + ".tmp"),
		"no queda el archivo temporal")


## Una partida de una versión más nueva, o un archivo roto, no se cargan ni rompen nada.
static func _versiones(m: MarcoPruebas) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CARPETA))
	var f := FileAccess.open(PartidaGuardada.ruta("2"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": PartidaGuardada.VERSION + 1, "calendario": 1.0}))
	f.close()
	m.comprobar(PartidaGuardada.leer("2").is_empty(), "una partida de una versión futura no se lee")
	f = FileAccess.open(PartidaGuardada.ruta("3"), FileAccess.WRITE)
	f.store_string("{esto no es json")
	f.close()
	m.comprobar(PartidaGuardada.leer("3").is_empty(), "un archivo roto no se lee")
	m.comprobar(PartidaGuardada.leer("rapida").is_empty(), "una ranura vacía da {}")
	m.comprobar(PartidaGuardada.migrar({"version": 0}).is_empty(), "sin versión válida no se migra")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PartidaGuardada.ruta("2")))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PartidaGuardada.ruta("3")))


## Las partidas salen de la más reciente a la más antigua, y Continuar es la más reciente sea
## manual o automática.
static func _ranuras(m: MarcoPruebas, arbol: SceneTree) -> void:
	PartidaGuardada.escribir("2", {"calendario": 2347000.5})
	await arbol.create_timer(0.05).timeout
	PartidaGuardada.escribir("auto", {"calendario": 2347001.5})
	await arbol.create_timer(0.05).timeout
	PartidaGuardada.escribir("3", {"calendario": 2347002.5})
	var orden := []
	for d in PartidaGuardada.listar():
		orden.append(d["ranura"])
	m.comprobar(orden.slice(0, 3) == ["3", "auto", "2"], "se listan de la más reciente a la más antigua",
		str(orden))
	m.comprobar(PartidaGuardada.mas_reciente() == "3", "Continuar es la más reciente",
		PartidaGuardada.mas_reciente())
	m.comprobar(PartidaGuardada.describir({"calendario": Calendario.dia_juliano(1716, 8, 15) + 14.5 / 24.0,
		"lugar": "cerca de Tortola"}) == "15 ago 1716, 14:30 · cerca de Tortola",
		"la descripción dice fecha, hora y lugar")


## Lo que se captura del barco de la batería es lo que otro barco recién instanciado trae al nacer.
static func _barco(m: MarcoPruebas, arbol: SceneTree) -> void:
	var b := UtilesPruebas.barco(arbol) as Barco
	if not m.comprobar(b != null, "hay barco del jugador"):
		return
	var integ_antes := b.integridad.duplicate()
	var pert_antes := b.pertrechos.duplicate()
	b.integridad["babor"] = 0.4
	b.pertrechos["metralla"] = 2
	var d := PartidaGuardada.capturar(arbol)
	b.integridad = integ_antes
	b.pertrechos = pert_antes
	var db: Dictionary = d.get("barco", {})
	m.comprobar(String(db.get("escena", "")) == b.scene_file_path and b.scene_file_path != "",
		"guarda qué barco es", String(db.get("escena", "")))
	m.comprobar(d.get("origen", []) == [Origen.x, Origen.z], "guarda el origen flotante aparte")
	m.comprobar(String(d.get("jugador", {}).get("modo", "")) == "timon", "y al jugador al timón")
	var nuevo := (load(b.scene_file_path) as PackedScene).instantiate() as Barco
	Guardado.preparar_barco(nuevo, db)
	m.comprobar(nuevo.position.distance_to(b.global_position) < 1e-3, "nace en su sitio",
		"%v / %v" % [nuevo.position, b.global_position])
	m.comprobar(absf(angle_difference(nuevo.rotation.y, b.global_rotation.y)) < 1e-4, "con su rumbo")
	m.comprobar(nuevo.integridad["babor"] == 0.4 and nuevo.pertrechos["metralla"] == 2,
		"con sus daños y su munición")
	m.comprobar(nuevo.anclado, "y al ancla, hasta que se quite la pantalla de carga")
	nuevo.free()


## Una partida guardada con las velas ARRIADAS hace nacer las velas recogidas, y luego hay que
## poder izarlas. Lo encontró el usuario el 25-10-2026: cargó así, izó, y la mayor se estiró hasta
## meterse bajo el agua (medido: 924 aristas pasadas y puntos a 520 m). Se monta otra balandra
## lejos de la de la batería, nacida como la de una partida cargada, y se iza.
static func _vela_recogida(m: MarcoPruebas, arbol: SceneTree) -> void:
	var b := UtilesPruebas.barco(arbol) as Barco
	if not m.comprobar(b != null, "hay barco del jugador"):
		return
	var otro := (load(b.scene_file_path) as PackedScene).instantiate() as Barco
	var db := {"pos": [b.global_position.x + 80.0, b.global_position.y, b.global_position.z],
		"rumbo": b.global_rotation.y, "vela_delantera": false, "vela_trasera": false}
	Guardado.preparar_barco(otro, db)
	b.get_parent().add_child(otro)
	await Guardado.recoger_velas(otro, false, false)
	for v in otro.get_children():
		if v.has_method("izar") and v.has_method("datos_depuracion"):
			m.comprobar(bool((v.datos_depuracion() as Dictionary).get("recogiendo", false)),
				"'%s' queda recogida como se guardó" % v.name)
	otro.set_vela_delantera(true)
	otro.set_vela_trasera(true)
	await arbol.create_timer(10.0).timeout
	for v in otro.get_children():
		if not v.has_method("datos_depuracion") or not v.has_method("izar"):
			continue
		var e: Dictionary = await UtilesPruebas.estiramiento(arbol, v)
		if not m.comprobar(not e.is_empty(), "'%s' ha nacido" % v.name):
			continue
		m.comprobar(not bool(e["recogiendo"]) and e["peor_m"] < 0.030,
			"'%s', guardada arriada, se iza sin abrirse" % v.name,
			"medio %.3f, peor %.3f m, %d aristas > 25 %%" % [e["medio"], e["peor_m"], e["malas"]])
	otro.get_parent().remove_child(otro)
	otro.queue_free()
	await arbol.process_frame


static func _borrar() -> void:
	var abs := ProjectSettings.globalize_path(CARPETA)
	var d := DirAccess.open(abs)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(abs)
