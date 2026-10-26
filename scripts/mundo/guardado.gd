class_name Guardado
extends Node
## El guardado de la partida en curso de «Navegar el Caribe»: repone la partida cargada, guarda
## cuando se le pide y autoguarda.
##
## No va en la escena: lo cuelga `Partida` de `main_world` cuando ese mundo ES la escena que se
## juega (como el `Clima`, las pruebas y las herramientas montan el mismo mundo y no deben guardar
## nada). `datos` trae la partida que hay que reponer; vacío, es una partida nueva.
##
## **Reponer es lo delicado**, y va en este orden:
##
## 1. El barco NACE ya con lo suyo (`preparar_barco`, que llama `GestorBarcos` antes de meterlo en
##    el árbol): su posición LOCAL, rumbo, daños y munición, y el ANCLA echada. El casco hace su
##    primer paso de flotación en su sitio (`Barco._seguir_al_mar` se posa en la ola sin oscilar
##    en el primer paso), así que no salta. Las velas nacen IZADAS siempre, y las que se guardaron
##    arriadas se arrían tras la pantalla de carga (`recoger_velas`), que espera a que estén
##    recogidas (`listo`).
## 2. Se mueve el MAPA, no el barco: `Origen.llevar_a()` con la absoluta guardada deja el origen
##    flotante exactamente en el guardado (los dos van en metros enteros) y el barco en su local.
##    Lo hace antes de que el gestor de tierra pida ninguna celda: las islas se cargan ya donde toca.
## 3. Agua y vías, y el jugador donde estaba (al timón, en cubierta, nadando o en la jarcia).
## 4. Se espera tras la pantalla de carga de `Partida`, que no se quita hasta que las islas están
##    puestas y el mundo da fotogramas buenos. Las telas nacen ahí, solas (`TelaFisica` espera
##    fotogramas buenos y una sola por fotograma), con el barco QUIETO al ancla: ni un tirón ni un
##    arrastre sobre un paño recién nacido.
## 5. Al quitarse la carga se SUELTA: ancla como estaba, arrancada, deriva y guiñada, y la fecha
##    (el reloj ha corrido durante la carga). Ahí se avisa con `partida_repuesta`.
##
## **Autoguardado** (decisión del usuario, 25-10-2026): cada `AUTOGUARDADO_CADA` segundos REALES y
## al salir al menú o del juego, en la ranura "auto". No en batalla, ni a pique, ni mientras se
## repone: lo deja para el primer momento en que se pueda. La partida son unos 2 KB de JSON.

signal partida_repuesta

const AUTOGUARDADO_CADA := 300.0
const GRUPO := "guardado"
## Segundos de calma de los paños recién nacidos antes de arriar (como `MARGEN_ASENTADO` del mar).
const ASIENTO_TELAS := 2.5
## Lo más que se espera a que nazcan y se recojan las velas.
const TOPE_VELAS := 30.0

## La partida a reponer (lo que devuelve `PartidaGuardada.leer`); {} = partida nueva.
var datos := {}
var _reponiendo := true
var _velas_listas := true
var _usec_auto := 0


func _ready() -> void:
	add_to_group(GRUPO)
	_usec_auto = Time.get_ticks_usec()
	_reponer()


func _process(_delta: float) -> void:
	if Time.get_ticks_usec() - _usec_auto >= int(AUTOGUARDADO_CADA * 1e6) and puede_guardar():
		guardar("auto")


func _notification(que: int) -> void:
	if que == NOTIFICATION_WM_CLOSE_REQUEST and puede_guardar():
		guardar("auto")


## Si ahora se puede guardar: hay barco del jugador, no se está reponiendo y no se va a pique (lo
## que se cargase de ahí no tendría arreglo). El autoguardado espera además a que acabe la
## batalla; el guardado que pide el jugador (`manual`), no.
func puede_guardar(manual := false) -> bool:
	if _reponiendo:
		return false
	var b := get_tree().get_first_node_in_group("barco_activo") as Barco
	return b != null and not b.hundido and (manual or not b.modo_battle)


func guardar(ranura: String) -> bool:
	var d := PartidaGuardada.capturar(get_tree())
	if d.is_empty():
		return false
	var ok := PartidaGuardada.escribir(ranura, d)
	if ok:
		_usec_auto = Time.get_ticks_usec()
	return ok


## Lo que el barco tiene que traer AL NACER, antes de entrar en el árbol. Lo llama `GestorBarcos`.
static func preparar_barco(b: Node3D, db: Dictionary) -> void:
	if not b is Barco:
		return
	var barco := b as Barco
	var p := PartidaGuardada.v3(db.get("pos"))
	barco.transform = Transform3D(Basis(Vector3.UP, float(db.get("rumbo", 0.0))), p)
	# Las velas NO nacen arriadas aunque se guardaran así: nacen izadas y se arrían tras la pantalla
	# de carga (`recoger_velas`). Una vela física que nace recogida no tiene la forma con que se
	# agarró el paño y al izarla revienta (25-10-2026: la mayor, con puntos a 526 m).
	# Al ancla mientras carga: se suelta al quitarse la pantalla de carga.
	barco.anclado = true
	var integ: Dictionary = db.get("integridad", {})
	for z in barco.integridad:
		barco.integridad[z] = float(integ.get(z, 1.0))
	var pert: Dictionary = db.get("pertrechos", {})
	for t in barco.pertrechos:
		if pert.has(t):
			barco.pertrechos[t] = int(pert[t])
	barco.municion_actual = String(db.get("municion_actual", "rasa"))
	barco.banda_apuntada = String(db.get("banda_apuntada", barco.banda_apuntada))


## Arría lo que se guardó arriado, por el camino de siempre: espera a que todos los paños del
## barco hayan nacido IZADOS y lleven `ASIENTO_TELAS` segundos quietos (el paño necesita sus
## primeros segundos de calma, ver la memoria de arranque de telas), da la orden como la daría el
## jugador, y vuelve cuando cada vela arriada está recogida. Tope `TOPE_VELAS`.
static func recoger_velas(b: Barco, delantera: bool, trasera: bool) -> void:
	if delantera and trasera:
		return
	var arbol := b.get_tree()
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < TOPE_VELAS * 1000.0:
		var nacidas := true
		for v in b.get_children():
			if v.has_method("datos_depuracion") and (v.call("datos_depuracion") as Dictionary).is_empty():
				nacidas = false
		if nacidas:
			break
		await arbol.process_frame
	await arbol.create_timer(ASIENTO_TELAS).timeout
	if not is_instance_valid(b):
		return
	b.set_vela_delantera(delantera)
	b.set_vela_trasera(trasera)
	while Time.get_ticks_msec() - t0 < TOPE_VELAS * 1000.0 and is_instance_valid(b):
		var recogidas := true
		for v in b.get_children():
			if v.has_method("izar") and v.has_method("datos_depuracion") and not v.call("esta_izada"):
				if not bool((v.call("datos_depuracion") as Dictionary).get("recogiendo", false)):
					recogidas = false
		if recogidas:
			return
		await arbol.process_frame


## Si ya se puede quitar la pantalla de carga (lo pregunta `Partida`): las velas que se guardaron
## arriadas ya están recogidas.
func listo() -> bool:
	return _velas_listas


func _reponer() -> void:
	var b := await _esperar_barco()
	if b == null:
		push_warning("Guardado: no apareció el barco del jugador")
		_reponiendo = false
		return
	if datos.is_empty():
		await _esperar_carga()
		# La partida nueva empieza a su hora: el reloj ha corrido mientras cargaba.
		Calendario.nueva_partida()
		datos = {}
		_poner_fecha()
		_reponiendo = false
		_usec_auto = Time.get_ticks_usec()
		partida_repuesta.emit()
		return
	var db: Dictionary = datos.get("barco", {})
	var o: Array = datos.get("origen", [0.0, 0.0])
	var local := b.global_position
	Origen.llevar_a(Vector2(float(o[0]) + local.x, float(o[1]) + local.z))
	if Origen.x != float(o[0]) or Origen.z != float(o[1]):
		push_warning("Guardado: el origen quedó en (%.1f, %.1f) y se guardó en (%.1f, %.1f)"
			% [Origen.x, Origen.z, float(o[0]), float(o[1])])
	_poner_fecha()
	var av := b.get_node_or_null(^"Averias") as Averias
	if av != null:
		av.agua = float(db.get("agua", 0.0))
		av.vias.clear()
		for z in db.get("vias", []):
			av.vias.append(String(z))
		av.hundido = bool(db.get("hundido", false))
		# Ni las bombas achican ni las vías hacen agua mientras carga. Reponer el agua al soltar,
		# en cambio, hundía el casco de golpe: 1,38 m/s de arfada contra 0,79 navegando.
		av.set_physics_process(false)
	# Las escalas de la jarcia y los colisionadores de cubierta se montan en diferido.
	for i in 3:
		await get_tree().process_frame
	var dj: Dictionary = datos.get("jugador", {})
	_reponer_jugador(b, dj)
	_velas_listas = false
	var arriar := func():
		await recoger_velas(b, bool(db.get("vela_delantera", true)), bool(db.get("vela_trasera", true)))
		_velas_listas = true
	arriar.call()
	await _esperar_carga()
	if not is_instance_valid(b):
		_reponiendo = false
		return
	_poner_fecha()
	if av != null:
		av.set_physics_process(true)
	# Durante la espera el personaje anda solo sobre una cubierta que balancea (se iba 0,47 m):
	# vuelve a donde estaba.
	_colocar_jugador(b, dj)
	b.set_ancla(bool(db.get("anclado", false)))
	b.velocidad = float(db.get("velocidad", 0.0))
	b.set("_guinada", float(db.get("guinada", 0.0)))
	var proa := -b.global_transform.basis.z
	var proa_h := Vector3(proa.x, 0.0, proa.z).normalized()
	var banda := Vector3(-proa_h.z, 0.0, proa_h.x)
	b.velocity = proa_h * b.velocidad + banda * float(db.get("deriva", 0.0))
	_reponiendo = false
	_usec_auto = Time.get_ticks_usec()
	partida_repuesta.emit()


## La fecha guardada y el viento que le toca, sin que el mar tenga que rolar hasta él.
func _poner_fecha() -> void:
	Calendario.instante = float(datos.get("calendario", Calendario.instante))
	if Viento.seguir_calendario:
		Viento.aplicar_calendario()
		Oleaje.rolar_de_golpe()


func _reponer_jugador(b: Barco, dj: Dictionary) -> void:
	var modo := String(dj.get("modo", "timon"))
	if modo == "timon":
		return
	b.alternar_modo()
	var j := b.get("_jugador") as Jugador
	if j == null:
		return
	if modo == "nadando":
		b.hombre_al_agua(j)
	_colocar_jugador(b, dj)


## Pone al personaje, ya en su modo, donde estaba y mirando adonde miraba.
func _colocar_jugador(b: Barco, dj: Dictionary) -> void:
	var j := b.get("_jugador") as Jugador
	if j == null or not is_instance_valid(j):
		return
	j.camera_pitch = float(dj.get("cabeceo", 0.0))
	j.camera_pivot.rotation.x = j.camera_pitch
	j.velocity = Vector3.ZERO
	match String(dj.get("modo", "timon")):
		"cubierta":
			j.position = PartidaGuardada.v3(dj.get("pos"))
			j.rotation.y = float(dj.get("giro", 0.0))
		"nadando":
			j.global_position = PartidaGuardada.v3(dj.get("pos"))
			j.global_rotation = Vector3(0.0, float(dj.get("giro", 0.0)), 0.0)
		"jarcia":
			j.rotation.y = float(dj.get("giro", 0.0))
			var e := b.get_node_or_null(NodePath(String(dj.get("escala", ""))))
			if e != null:
				j.agarrar(e, float(dj.get("s", 0.0)), float(dj.get("l", 0.0)))
			else:
				push_warning("Guardado: el barco no tiene la escala '%s'" % dj.get("escala", ""))


func _esperar_barco() -> Barco:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 30000:
		var b := get_tree().get_first_node_in_group("barco_activo") as Barco
		if b != null and b.is_inside_tree():
			return b
		await get_tree().process_frame
	return null


func _esperar_carga() -> void:
	# Un fotograma al menos: la pantalla de carga se pone y se quita en el `_process` de `Partida`.
	await get_tree().process_frame
	while Partida.cargando():
		await get_tree().process_frame
