class_name PartidaGuardada
extends RefCounted
## Una partida de «Navegar el Caribe» en disco: qué se guarda, en qué formato y en qué ranura.
##
## **Formato: JSON con número de versión** (`VERSION`), un archivo por ranura en `carpeta`. Lo
## eligió el usuario el 25-10-2026 frente a un `.tres`: se lee y se migra campo a campo, y leerlo
## no puede ejecutar nada (un `.tres` retocado puede traer un script). Los números van con
## precisión completa (`JSON.stringify(..., full_precision)`): la posición absoluta del barco son
## decenas de kilómetros en doble precisión y con seis cifras se perderían metros.
##
## **Ranuras** (`RANURAS`): tres manuales, la del guardado rápido (F6 / F9) y la del autoguardado.
## Se escribe primero a un `.tmp` y luego se cambia el nombre, para que un cierre a medias no deje
## una partida rota en lugar de la anterior.
##
## **Qué se guarda** (`capturar`): el barco del jugador —cuál de la flota, su posición LOCAL y el
## origen flotante por separado (la absoluta es su suma), rumbo, arrancada, deriva y guiñada, velas,
## ancla, daños, agua, vías y munición—, dónde está el jugador (al timón, en cubierta, nadando o en
## la jarcia) y la fecha del calendario. **No** se guarda lo que se deduce de otra cosa o se rehace
## solo: el viento (sale de la fecha, `ClimaCaribe`), el trimado (lo manda el viento), el estado del
## mar, la orden de timón (la lee el mando del teclado cada fotograma), la navegación rápida (se
## carga a ×1: los cortes de `Travesia` deciden de nuevo) ni el modo batalla.
##
## Cómo se repone, con sus cuidados (origen, islas, telas, ola), está en `Guardado`.

const VERSION := 1
const RANURAS := ["1", "2", "3", "rapida", "auto"]
const MANUALES := ["1", "2", "3"]

## Carpeta de las partidas. Las pruebas la cambian para no tocar las del jugador.
static var carpeta := "user://partidas/"

const MESES := ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
## Más allá de esto de la isla con nombre más cercana se dice «en alta mar», en metros.
const CERCA_DE_ISLA := 25000.0


static func ruta(ranura: String) -> String:
	return carpeta.path_join(ranura + ".json")


static func existe(ranura: String) -> bool:
	return FileAccess.file_exists(ruta(ranura))


static func nombre_ranura(ranura: String) -> String:
	match ranura:
		"rapida":
			return "Guardado rápido"
		"auto":
			return "Autoguardado"
	return "Ranura %s" % ranura


## Escribe `datos` en la ranura. Devuelve false si no se pudo.
static func escribir(ranura: String, datos: Dictionary) -> bool:
	var d := datos.duplicate(true)
	d["version"] = VERSION
	d["ranura"] = ranura
	d["guardada"] = Time.get_unix_time_from_system()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(carpeta))
	var final := ruta(ranura)
	var tmp := final + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("PartidaGuardada: no se puede escribir %s (%d)" % [tmp, FileAccess.get_open_error()])
		return false
	f.store_string(JSON.stringify(d, "\t", true, true))
	f.close()
	if FileAccess.file_exists(final):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(final))
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp),
		ProjectSettings.globalize_path(final)) == OK


## Lee una ranura y la trae a la versión de hoy. Devuelve {} si no hay partida, si el archivo está
## roto o si es de una versión del juego más nueva que esta.
static func leer(ranura: String) -> Dictionary:
	if not existe(ranura):
		return {}
	var json := JSON.new()
	var d = json.data if json.parse(FileAccess.get_file_as_string(ruta(ranura))) == OK else null
	if not d is Dictionary or not (d as Dictionary).has("version"):
		push_warning("PartidaGuardada: %s no es una partida" % ruta(ranura))
		return {}
	return migrar(d)


## Sube una partida de una versión anterior a la de hoy, paso a paso. Cuando cambie el formato:
## sube `VERSION` y añade aquí el paso de la anterior a la nueva, sin tocar los anteriores.
static func migrar(d: Dictionary) -> Dictionary:
	var v := int(d.get("version", 0))
	if v > VERSION:
		push_warning("PartidaGuardada: la partida es de la versión %d y este juego lee hasta la %d"
			% [v, VERSION])
		return {}
	if v < 1:
		return {}
	# (De la 1 a la 2 irá aquí.)
	d["version"] = VERSION
	return d


## Las partidas que hay, de la más reciente a la más antigua, cada una con su `ranura`.
static func listar() -> Array[Dictionary]:
	var r: Array[Dictionary] = []
	for ranura in RANURAS:
		var d := leer(ranura)
		if not d.is_empty():
			# La ranura es la del archivo, no la que diga dentro (un archivo copiado de otra).
			d["ranura"] = ranura
			r.append(d)
	r.sort_custom(func(a, b): return float(a.get("guardada", 0.0)) > float(b.get("guardada", 0.0)))
	return r


## La ranura de la partida más reciente, manual o automática, o "" si no hay ninguna.
static func mas_reciente() -> String:
	var l := listar()
	return "" if l.is_empty() else String(l[0]["ranura"])


## Una línea para el menú: fecha y hora del juego y dónde.
static func describir(d: Dictionary) -> String:
	if d.is_empty():
		return "vacía"
	var inst := float(d.get("calendario", 0.0))
	var f := Calendario.fecha_de(floori(inst))
	# Al minuto redondo: 14,5 h sumadas a un día juliano vuelven como 14,4999… y saldría 14:29.
	var minutos := mini(roundi((inst - floorf(inst)) * 1440.0), 1439)
	var hora := "%d:%02d" % [minutos / 60, minutos % 60]
	var lugar := String(d.get("lugar", ""))
	return "%d %s %d, %s%s" % [f.z, MESES[f.y - 1], f.x, hora, "" if lugar == "" else " · " + lugar]


# ── Capturar ─────────────────────────────────────────────────────────────────

## El estado de la partida en curso, listo para `escribir`. {} si no hay barco del jugador.
static func capturar(arbol: SceneTree) -> Dictionary:
	var b := arbol.get_first_node_in_group("barco_activo") as Barco
	if b == null:
		return {}
	var av := b.get_node_or_null(^"Averias") as Averias
	var g := b.global_transform
	var proa := -g.basis.z
	var proa_h := Vector3(proa.x, 0.0, proa.z).normalized()
	var banda := Vector3(-proa_h.z, 0.0, proa_h.x)
	var barco := {
		"escena": b.scene_file_path,
		"pos": _v3(b.global_position),
		"rumbo": g.basis.get_euler().y,
		"velocidad": b.velocidad,
		"deriva": Vector3(b.velocity.x, 0.0, b.velocity.z).dot(banda),
		"guinada": b.get("_guinada"),
		"vela_delantera": b.vela_delantera,
		"vela_trasera": b.vela_trasera,
		"anclado": b.anclado,
		"integridad": b.integridad.duplicate(),
		"pertrechos": b.pertrechos.duplicate(),
		"municion_actual": b.municion_actual,
		"banda_apuntada": b.banda_apuntada,
		"agua": av.agua if av != null else 0.0,
		"vias": Array(av.vias) if av != null else [],
		"hundido": av.hundido if av != null else false,
	}
	return {
		"calendario": Calendario.instante,
		"origen": [Origen.x, Origen.z],
		"barco": barco,
		"jugador": _capturar_jugador(b),
		"lugar": _lugar(arbol, Origen.a_global(b.global_position)),
	}


static func _capturar_jugador(b: Barco) -> Dictionary:
	var j := b.get("_jugador") as Node3D
	if j == null or not is_instance_valid(j):
		return {"modo": "timon"}
	var cabeceo := float(j.get("camera_pitch"))
	# El que nada va en coordenadas del mundo LOCAL, como el barco: con el origen guardado aparte la
	# suma es exacta, y un `Vector3` absoluto a 200 km solo distingue centímetros.
	if j.get_parent() != b or j.call("nadando"):
		return {"modo": "nadando", "pos": _v3(j.global_position),
			"giro": j.global_rotation.y, "cabeceo": cabeceo}
	if j.call("trepando"):
		var e: Node = j.get("_escala")
		return {"modo": "jarcia", "escala": String(e.name), "s": j.get("_s"), "l": j.get("_l"),
			"giro": j.rotation.y, "cabeceo": cabeceo}
	return {"modo": "cubierta", "pos": _v3(j.position), "giro": j.rotation.y, "cabeceo": cabeceo}


## «cerca de <isla>» con la isla con nombre más cercana, o «en alta mar».
static func _lugar(arbol: SceneTree, p: Vector3) -> String:
	var tierra := arbol.get_first_node_in_group("tierra")
	var arch = tierra.get("archipielago") if tierra != null else null
	if arch == null:
		return ""
	var aqui := Vector2(p.x, p.z)
	var mejor := ""
	var dmin := CERCA_DE_ISLA
	for isla in arch.islas:
		if isla.nombre == "":
			continue
		var r: Rect2 = isla.limites()
		var cerca := Vector2(clampf(aqui.x, r.position.x, r.end.x), clampf(aqui.y, r.position.y, r.end.y))
		var d := cerca.distance_to(aqui)
		if d < dmin:
			dmin = d
			mejor = isla.nombre
	return "en alta mar" if mejor == "" else "cerca de " + mejor


static func _v3(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func v3(a: Variant) -> Vector3:
	if a is Array and (a as Array).size() == 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO
