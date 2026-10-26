class_name ControlesTest
extends RefCounted

## Paquete `controles`: el juego entero se maneja con teclado y ratón O con mando, por las acciones
## del Input Map que reparte el autoload `Controles` en secciones (a pie, navegación, batalla,
## cámara, general; la pausa fija y la depuración oculta). Decidido con el usuario el 25-10-2026.
##
## Se maneja inyectando eventos de MANDO de verdad (`InputEventJoypadMotion` y
## `InputEventJoypadButton`) con `Input.parse_input_event`, igual que las demás pruebas teclean:
## así se prueba el cableado y no un método por dentro. No nombra la clase `Controles`: busca el
## autoload por su nodo, para que el paquete compile aunque no exista y el fallo salga como fallo.
##
## Partido en escenarios (`-- controles/timon`); cada uno deja el mando en reposo al acabar.

## El mando 0, que es el del usuario si lo tiene enchufado: así nota la vibración de verdad
## mientras corren las pruebas, que es lo único que dice si su mando obedece. La prueba solo ve lo
## que Godot cree (`get_joy_vibration_strength`), y eso daba verde con el mando vibrando 3 s.
const DISPOSITIVO := 0


static func correr(m: MarcoPruebas, arbol: SceneTree) -> void:
	m.paquete("controles")
	var b := UtilesPruebas.barco(arbol)
	if not m.comprobar(b != null, "hay un barco en el grupo 'barco_activo'"):
		return
	if m.escenario("secciones"):
		_secciones(m, arbol)
	if m.escenario("timon"):
		await _timon(m, arbol, b)
	if m.escenario("maniobra"):
		await _maniobra(m, arbol, b)
	if m.escenario("batalla"):
		await _batalla(m, arbol, b)
	if m.escenario("pie"):
		await _pie(m, arbol, b)
	if m.escenario("carta"):
		await _carta(m, arbol)
	if m.escenario("pausa"):
		await _pausa(m, arbol)
	if m.escenario("dispositivo"):
		await _dispositivo(m, arbol, b)
	if m.escenario("reasignar"):
		await _reasignar(m, arbol, b)
	if m.escenario("guardar"):
		await _guardar(m, arbol)
	if m.escenario("menu_secciones"):
		await _menu_secciones(m, arbol)
	if m.escenario("menu_controles"):
		await _menu_controles(m, arbol)
	if m.escenario("zoom"):
		await _zoom(m, arbol, b)
	# El último: cambia de barco cuatro veces, hasta volver al de partida.
	if m.escenario("cambiar_barco"):
		await _cambiar_barco(m, arbol, b)
	await _reposo(arbol)


# ── Entradas de mando ────────────────────────────────────────────────────────

static func eje(e: int, valor: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = DISPOSITIVO
	ev.axis = e
	ev.axis_value = valor
	Input.parse_input_event(ev)


static func boton(arbol: SceneTree, cual: int) -> void:
	for pulsado in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = DISPOSITIVO
		ev.button_index = cual
		ev.pressed = pulsado
		ev.pressure = 1.0 if pulsado else 0.0
		Input.parse_input_event(ev)
		await arbol.process_frame


static func _sostener_tecla(k: int, si: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = si
	Input.parse_input_event(ev)


## Espera a que la entrada llegue al motor y la física la lea. Los eventos inyectados se vuelcan
## una vez por fotograma de RENDER, y tras un fotograma lento la física recupera varios pasos
## seguidos sin volcado de por medio: contando solo pasos de física se leía el eje anterior.
static func _pasos(arbol: SceneTree, n := 3) -> void:
	await arbol.process_frame
	await arbol.process_frame
	for i in n:
		await arbol.physics_frame


static func _segundos(arbol: SceneTree, s: float) -> void:
	var t0 := Time.get_ticks_usec()
	while Time.get_ticks_usec() - t0 < int(s * 1e6):
		await arbol.physics_frame


## Todos los ejes a cero: un stick que se queda inclinado contamina el escenario siguiente.
static func _reposo(arbol: SceneTree) -> void:
	for e in JOY_AXIS_MAX:
		eje(e, 0.0)
	await arbol.process_frame


static func _controles(arbol: SceneTree) -> Node:
	return arbol.root.get_node_or_null(^"Controles")


static func _preparar(arbol: SceneTree, b: Node3D) -> void:
	await _reposo(arbol)
	await UtilesPruebas.al_timon(arbol)
	b.set("modo_battle", false)


static func _acciones() -> String:
	return "babor %.2f, estribor %.2f, eje %.2f" % [Input.get_action_strength(&"barco_babor"),
		Input.get_action_strength(&"barco_estribor"), Input.get_joy_axis(DISPOSITIVO, JOY_AXIS_LEFT_X)]


# ── Escenarios ───────────────────────────────────────────────────────────────

## El reparto: cada sección tiene sus acciones registradas en el Input Map, cada acción jugable
## tiene tecla o ratón, y DENTRO de una sección no hay dos acciones con la misma entrada (entre
## secciones sí puede repetirse: a pie y al timón nunca se leen a la vez).
static func _secciones(m: MarcoPruebas, arbol: SceneTree) -> void:
	var c := _controles(arbol)
	if not m.comprobar(c != null, "existe el autoload Controles"):
		return
	var secciones: Array = c.call("secciones")
	var ids := secciones.map(func(s): return String(s["id"]))
	for id in ["pie", "barco", "batalla", "camara", "general", "pausa", "depuracion"]:
		m.comprobar(id in ids, "hay sección '%s'" % id, str(ids))
	for s in secciones:
		var vistas := {}
		var faltan: Array[String] = []
		var sin_teclado: Array[String] = []
		var repetidas: Array[String] = []
		for a in s["acciones"]:
			var nombre := String(a["accion"])
			if not InputMap.has_action(nombre):
				faltan.append(nombre)
				continue
			var eventos := InputMap.action_get_events(nombre)
			var de_teclado := eventos.filter(func(e): return e is InputEventKey or e is InputEventMouseButton)
			if de_teclado.is_empty() and not bool(a.get("solo_mando", false)):
				sin_teclado.append(nombre)
			for e in eventos:
				var clave := _clave(e)
				if vistas.has(clave):
					repetidas.append("%s en '%s' y '%s'" % [clave, vistas[clave], nombre])
				vistas[clave] = nombre
		m.comprobar(faltan.is_empty(), "'%s': todas sus acciones en el Input Map" % s["id"],
			str(faltan))
		m.comprobar(sin_teclado.is_empty(), "'%s': todas con tecla o ratón" % s["id"],
			str(sin_teclado))
		m.comprobar(repetidas.is_empty(), "'%s': ninguna entrada repetida" % s["id"],
			str(repetidas))
	var pausa := InputMap.action_get_events("pausa") if InputMap.has_action("pausa") else []
	var es_esc := func(e): return e is InputEventKey and e.physical_keycode == KEY_ESCAPE
	m.comprobar(pausa.any(es_esc), "la pausa es Esc")
	var es_start := func(e): return e is InputEventJoypadButton and e.button_index == JOY_BUTTON_START
	m.comprobar(pausa.any(es_start), "y Start en el mando")
	for s in secciones:
		if s["id"] in ["pausa", "depuracion"]:
			m.comprobar(not bool(s.get("configurable", true)),
				"la sección '%s' no se puede reasignar" % s["id"])


static func _clave(e: InputEvent) -> String:
	if e is InputEventKey:
		return "tecla %d" % (e.physical_keycode if e.physical_keycode != 0 else e.keycode)
	if e is InputEventMouseButton:
		return "ratón %d" % e.button_index
	if e is InputEventJoypadButton:
		return "botón %d" % e.button_index
	if e is InputEventJoypadMotion:
		return "eje %d %s" % [e.axis, "+" if e.axis_value > 0.0 else "-"]
	return e.as_text()


## El stick izquierdo lleva el timón en PROPORCIÓN, la zona muerta no lo mueve, y la A del
## teclado sigue dando la caña entera.
static func _timon(m: MarcoPruebas, arbol: SceneTree, b: Node3D) -> void:
	await _preparar(arbol, b)
	var orden := func() -> float: return float(b.get("orden_timon"))
	eje(JOY_AXIS_LEFT_X, -1.0)
	await _pasos(arbol)
	var entero: float = orden.call()
	m.casi(entero, 1.0, 0.02, "el stick a fondo a babor pone la caña entera a babor")
	eje(JOY_AXIS_LEFT_X, -0.6)
	await _pasos(arbol)
	var medio: float = orden.call()
	m.comprobar(medio > 0.2 and medio < 0.8, "con el stick a medias, la caña a medias",
		"orden %.3f" % medio)
	eje(JOY_AXIS_LEFT_X, 0.6)
	await _pasos(arbol)
	m.casi(orden.call(), -medio, 0.02, "y a estribor igual que a babor, con el signo cambiado",
		_acciones())
	eje(JOY_AXIS_LEFT_X, -0.12)
	await _pasos(arbol)
	m.casi(orden.call(), 0.0, 0.0001, "dentro de la zona muerta no gira", _acciones())
	eje(JOY_AXIS_LEFT_X, 0.0)
	_sostener_tecla(KEY_A, true)
	await _pasos(arbol)
	m.casi(orden.call(), 1.0, 0.0001, "la A del teclado sigue dando la caña entera a babor",
		_acciones())
	_sostener_tecla(KEY_A, false)
	await _pasos(arbol)
	m.casi(orden.call(), 0.0, 0.0001, "y al soltarla, a la vía")


## LB y RB izan y arrían las velas; la A del mando echa y levanta el ancla.
static func _maniobra(m: MarcoPruebas, arbol: SceneTree, b: Node3D) -> void:
	await _preparar(arbol, b)
	for caso in [["vela_delantera", JOY_BUTTON_LEFT_SHOULDER, "LB"],
			["vela_trasera", JOY_BUTTON_RIGHT_SHOULDER, "RB"], ["anclado", JOY_BUTTON_A, "A"]]:
		var antes := bool(b.get(caso[0]))
		await boton(arbol, caso[1])
		m.comprobar(bool(b.get(caso[0])) != antes, "%s cambia '%s'" % [caso[2], caso[0]])
		await boton(arbol, caso[1])
		m.comprobar(bool(b.get(caso[0])) == antes, "y otra vez %s lo deja como estaba" % caso[2])


## B entra en batalla, la cruceta elige batería, X cambia la munición, el stick derecho apunta
## y RT dispara (y vibra).
static func _batalla(m: MarcoPruebas, arbol: SceneTree, b: Node3D) -> void:
	await _preparar(arbol, b)
	await boton(arbol, JOY_BUTTON_B)
	if not m.comprobar(bool(b.get("modo_battle")), "B entra en modo batalla"):
		return
	await boton(arbol, JOY_BUTTON_DPAD_LEFT)
	m.comprobar(String(b.get("banda_apuntada")) == "babor", "la cruceta a la izquierda: babor")
	await boton(arbol, JOY_BUTTON_DPAD_RIGHT)
	m.comprobar(String(b.get("banda_apuntada")) == "estribor", "a la derecha: estribor")
	var mun := String(b.get("municion_actual"))
	await boton(arbol, JOY_BUTTON_X)
	m.comprobar(String(b.get("municion_actual")) != mun, "X cambia la munición",
		"%s → %s" % [mun, b.get("municion_actual")])
	var canones: Array = b.call("canones_de", "estribor")
	if m.comprobar(not canones.is_empty(), "hay cañones a estribor"):
		var giro0 := float(canones[0].get("giro_lateral"))
		eje(JOY_AXIS_RIGHT_X, 1.0)
		await _segundos(arbol, 0.5)
		eje(JOY_AXIS_RIGHT_X, 0.0)
		m.comprobar(absf(float(canones[0].get("giro_lateral")) - giro0) > 0.5,
			"el stick derecho mueve el espeque",
			"giro %.2f → %.2f" % [giro0, canones[0].get("giro_lateral")])
	Input.stop_joy_vibration(DISPOSITIVO)
	var balas := int(b.get("municion"))
	eje(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	# La vibración dura un instante: se mira en el fotograma mismo en que sale el disparo.
	var vibro := false
	var t_disparo := Time.get_ticks_msec()
	for i in 30:
		await arbol.process_frame
		if int(b.get("municion")) < balas:
			vibro = Input.get_joy_vibration_strength(DISPOSITIVO) != Vector2.ZERO
			t_disparo = Time.get_ticks_msec()
			break
	eje(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _pasos(arbol)
	m.comprobar(int(b.get("municion")) < balas, "RT dispara la batería",
		"balas %d → %d" % [balas, b.get("municion")])
	m.comprobar(vibro, "y el mando vibra al disparar")
	# Un golpe de medio segundo y nada más. El mando genérico del usuario no respeta la duración ni
	# la orden de parar (`stop_joy_vibration`): un golpe de 0,1 s le duraba unos 3 s. Lo que SÍ
	# obedece es otra vibración casi nula, que sustituye a la fuerte y se apaga sola (medido con
	# `tools/probar_vibracion.tscn`, botón Y, 25-10-2026). Así que el golpe tiene que acabar en ella.
	var fuerte_hasta := 0.0
	var casi_nula := false
	var cero_en := -1.0
	while Time.get_ticks_msec() - t_disparo < 1200:
		await arbol.process_frame
		var t := (Time.get_ticks_msec() - t_disparo) / 1000.0
		var v := Input.get_joy_vibration_strength(DISPOSITIVO)
		if maxf(v.x, v.y) > 0.3:
			fuerte_hasta = t
		elif maxf(v.x, v.y) > 0.0:
			casi_nula = true
		elif cero_en < 0.0:
			cero_en = t
	m.comprobar(fuerte_hasta > 0.3 and fuerte_hasta < 0.6, "el golpe dura medio segundo",
		"%.2f s" % fuerte_hasta)
	m.comprobar(casi_nula, "y acaba con una vibración casi nula, que el mando genérico sí obedece")
	m.comprobar(cero_en > 0.0 and cero_en < 0.8, "y luego se apaga del todo",
		"%.2f s" % cero_en)
	Input.stop_joy_vibration(DISPOSITIVO)
	await boton(arbol, JOY_BUTTON_B)
	m.comprobar(not bool(b.get("modo_battle")), "B sale de batalla")


## Y pasa a cubierta, el stick izquierdo anda, la A salta, e Y vuelve al timón.
static func _pie(m: MarcoPruebas, arbol: SceneTree, b: Node3D) -> void:
	await _preparar(arbol, b)
	b.set("anclado", true)
	await boton(arbol, JOY_BUTTON_Y)
	for i in 60:
		await arbol.process_frame
	if not m.comprobar(not bool(b.get("gobierno")), "Y deja el timón y baja a cubierta"):
		return
	var j := b.get("_jugador") as Node3D
	if not m.comprobar(j != null, "hay personaje en cubierta"):
		return
	var p0 := j.position
	eje(JOY_AXIS_LEFT_Y, -1.0)
	await _segundos(arbol, 0.6)
	eje(JOY_AXIS_LEFT_Y, 0.0)
	var d := Vector2(j.position.x - p0.x, j.position.z - p0.z).length()
	m.mayor_que(d, 0.5, "el stick izquierdo lo hace andar (m)")
	await _segundos(arbol, 0.3)
	var y0 := j.position.y
	var alto := y0
	var ev := InputEventJoypadButton.new()
	ev.device = DISPOSITIVO
	ev.button_index = JOY_BUTTON_A
	ev.pressed = true
	Input.parse_input_event(ev)
	for i in 20:
		await arbol.physics_frame
		alto = maxf(alto, j.position.y)
	ev = ev.duplicate()
	ev.pressed = false
	Input.parse_input_event(ev)
	m.mayor_que(alto - y0, 0.1, "la A del mando lo hace saltar (m)")
	m.comprobar(bool(b.get("anclado")), "y a pie la A no levanta el ancla")
	await _segundos(arbol, 0.8)
	await boton(arbol, JOY_BUTTON_Y)
	for i in 60:
		await arbol.process_frame
	m.comprobar(bool(b.get("gobierno")), "Y vuelve al timón")


## View (Share en PlayStation) abre y cierra la carta.
static func _carta(m: MarcoPruebas, arbol: SceneTree) -> void:
	var cartas := arbol.root.find_children("*", "CartaNautica", true, false)
	if not m.comprobar(not cartas.is_empty(), "hay carta náutica"):
		return
	var c: Node = cartas[0]
	var antes := bool(c.get("abierta"))
	await boton(arbol, JOY_BUTTON_BACK)
	m.comprobar(bool(c.get("abierta")) != antes, "View abre la carta")
	await boton(arbol, JOY_BUTTON_BACK)
	m.comprobar(bool(c.get("abierta")) == antes, "y la vuelve a cerrar")


## Start pausa con el foco en un botón, la cruceta mueve el foco, y B o Start reanudan.
static func _pausa(m: MarcoPruebas, arbol: SceneTree) -> void:
	await boton(arbol, JOY_BUTTON_START)
	if not m.comprobar(bool(Partida.call("en_pausa")), "Start pausa la partida"):
		return
	var vp := arbol.root.get_viewport()
	var foco := vp.gui_get_focus_owner()
	m.comprobar(foco is Button, "con el foco en un botón, para manejarlo con el mando",
		str(foco))
	await boton(arbol, JOY_BUTTON_DPAD_DOWN)
	m.comprobar(vp.gui_get_focus_owner() != foco and vp.gui_get_focus_owner() is Button,
		"la cruceta mueve el foco", str(vp.gui_get_focus_owner()))
	await boton(arbol, JOY_BUTTON_B)
	m.comprobar(not bool(Partida.call("en_pausa")), "B reanuda")
	await boton(arbol, JOY_BUTTON_START)
	await boton(arbol, JOY_BUTTON_START)
	m.comprobar(not bool(Partida.call("en_pausa")), "y Start también")


## El juego sabe qué se usó por última vez, y el HUD rotula la tecla o el botón según eso.
static func _dispositivo(m: MarcoPruebas, arbol: SceneTree, b: Node3D) -> void:
	await _preparar(arbol, b)
	var c := _controles(arbol)
	if not m.comprobar(c != null, "existe el autoload Controles"):
		return
	var hud := arbol.root.find_children("*", "EstadoBarco", true, false)
	var ancla: Node = hud[0].get_node(^"Ancla") if not hud.is_empty() else null
	_sostener_tecla(KEY_SHIFT, true)
	_sostener_tecla(KEY_SHIFT, false)
	await _pasos(arbol)
	m.comprobar(String(c.get("dispositivo")) == "teclado", "una tecla: se juega con teclado")
	var con_teclado := String(c.call("etiqueta", "barco_ancla"))
	m.comprobar(con_teclado == "[ESP]", "y el ancla se rotula [ESP]", con_teclado)
	eje(JOY_AXIS_LEFT_Y, 0.8)
	eje(JOY_AXIS_LEFT_Y, 0.0)
	await _pasos(arbol)
	m.comprobar(String(c.get("dispositivo")) == "mando", "un stick: se juega con mando")
	var con_mando := String(c.call("etiqueta", "barco_ancla"))
	m.comprobar(con_mando != con_teclado and con_mando != "",
		"y el ancla se rotula con el botón del mando", con_mando)
	await arbol.process_frame
	if ancla != null:
		m.comprobar(String(ancla.get("tecla")) == con_mando, "el HUD lo rotula igual",
			String(ancla.get("tecla")))
	_sostener_tecla(KEY_SHIFT, true)
	_sostener_tecla(KEY_SHIFT, false)
	await _pasos(arbol)


static func _camara(b: Node3D) -> Node:
	for c in b.find_children("*", "Camera3D", true, false):
		if "_distancia" in c:
			return c
	return null


## Fuera de batalla, la cruceta arriba acerca y abajo aleja. En batalla la cruceta es de las
## baterías y no toca la cámara.
static func _zoom(m: MarcoPruebas, arbol: SceneTree, b: Node3D) -> void:
	await _preparar(arbol, b)
	var cam := _camara(b)
	if not m.comprobar(cam != null, "el barco lleva cámara orbital"):
		return
	var d0 := float(cam.get("_distancia"))
	await boton(arbol, JOY_BUTTON_DPAD_DOWN)
	var d1 := float(cam.get("_distancia"))
	m.mayor_que(d1 - d0, 0.5, "la cruceta abajo aleja la cámara (m)")
	await boton(arbol, JOY_BUTTON_DPAD_UP)
	m.casi(float(cam.get("_distancia")), d0, 0.01, "y arriba la vuelve a acercar")
	b.set("modo_battle", true)
	await boton(arbol, JOY_BUTTON_DPAD_DOWN)
	m.casi(float(cam.get("_distancia")), d0, 0.01, "en batalla la cruceta no toca la cámara")
	b.set("modo_battle", false)


## La cruceta a la derecha pasa al barco siguiente (fuera de batalla), y cuatro veces vuelve al
## de partida. Provisional, como el TAB: es para ver los cascos hasta que haya modo flota.
static func _cambiar_barco(m: MarcoPruebas, arbol: SceneTree, b: Node3D) -> void:
	await _preparar(arbol, b)
	var escena0 := b.scene_file_path
	await boton(arbol, JOY_BUTTON_DPAD_RIGHT)
	for i in 120:
		await arbol.process_frame
	var otro := UtilesPruebas.barco(arbol)
	m.comprobar(otro != null and otro.scene_file_path != escena0,
		"la cruceta a la derecha cambia de barco",
		otro.scene_file_path if otro != null else "sin barco")
	for vez in 3:
		await boton(arbol, JOY_BUTTON_DPAD_RIGHT)
		for i in 120:
			await arbol.process_frame
	var actual := UtilesPruebas.barco(arbol)
	actual.set("modo_battle", true)
	await boton(arbol, JOY_BUTTON_DPAD_RIGHT)
	for i in 120:
		await arbol.process_frame
	m.comprobar(UtilesPruebas.barco(arbol) == actual, "en batalla la cruceta no cambia de barco")
	actual.set("modo_battle", false)
	var vuelta := UtilesPruebas.barco(arbol)
	m.comprobar(vuelta != null and vuelta.scene_file_path == escena0,
		"y tras recorrer la flota vuelve al de partida",
		vuelta.scene_file_path if vuelta != null else "sin barco")


# ── Reasignación ─────────────────────────────────────────────────────────────

const RUTA_PRUEBA := "user://controles_prueba.cfg"
const MENU_AJUSTES := "res://scenes/ui/menu_ajustes.tscn"


static func _tecla_ev(k: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.pressed = true
	return e


static func _boton_ev(cual: int) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = DISPOSITIVO
	e.button_index = cual
	e.pressed = true
	return e


## Cada prueba de reasignación trabaja sobre un archivo suyo y deja los controles de fábrica.
static func _limpiar(c: Node) -> void:
	c.set("ruta", RUTA_PRUEBA)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RUTA_PRUEBA))
	c.call("de_fabrica")


## Una tecla nueva para el ancla: la nueva la echa y la vieja ya no. Dentro de una sección una
## entrada no puede ser de dos acciones: si se coge la de otra, se INTERCAMBIAN. Y de fábrica
## vuelve todo.
static func _reasignar(m: MarcoPruebas, arbol: SceneTree, b: Node3D) -> void:
	var c := _controles(arbol)
	if not m.comprobar(c != null and c.has_method("asignar"), "Controles sabe reasignar"):
		return
	await _preparar(arbol, b)
	_limpiar(c)
	c.call("asignar", &"barco_ancla", "teclado", _tecla_ev(KEY_K))
	var antes := bool(b.get("anclado"))
	await UtilesPruebas.tecla(arbol, KEY_K)
	m.comprobar(bool(b.get("anclado")) != antes, "la K reasignada echa el ancla")
	await UtilesPruebas.tecla(arbol, KEY_SPACE)
	m.comprobar(bool(b.get("anclado")) != antes, "y el Espacio ya no hace nada")
	await UtilesPruebas.tecla(arbol, KEY_K)
	m.comprobar(String(c.call("etiqueta", &"barco_ancla")) == "[K]",
		"el HUD rotula la tecla nueva", String(c.call("etiqueta", &"barco_ancla")))
	c.call("asignar", &"barco_ancla", "mando", _boton_ev(JOY_BUTTON_Y))
	m.comprobar(InputMap.action_has_event(&"barco_ancla", _boton_ev(JOY_BUTTON_Y)),
		"en el mando también se reasigna")
	m.comprobar(InputMap.action_has_event(&"barco_ancla", _tecla_ev(KEY_K)),
		"y la columna del teclado no se toca")
	var otra = c.call("asignar", &"barco_vela_delantera", "teclado", _tecla_ev(KEY_S))
	m.comprobar(String(otra) == "barco_vela_trasera", "coger la tecla de otra acción la intercambia",
		str(otra))
	m.comprobar(InputMap.action_has_event(&"barco_vela_trasera", _tecla_ev(KEY_W)),
		"y la otra se queda con la que tenía esta")
	m.comprobar(not InputMap.action_has_event(&"barco_vela_trasera", _tecla_ev(KEY_S)),
		"sin repetir la tecla dentro de la sección")
	m.comprobar(InputMap.action_has_event(&"pie_atras", _tecla_ev(KEY_S)),
		"en otra sección la S sigue siendo de quien era")
	c.call("de_fabrica")
	m.comprobar(InputMap.action_has_event(&"barco_ancla", _tecla_ev(KEY_SPACE))
		and not InputMap.action_has_event(&"barco_ancla", _tecla_ev(KEY_K)),
		"de fábrica devuelve el Espacio al ancla")
	m.comprobar(String(c.call("asignar", &"pausa", "teclado", _tecla_ev(KEY_P))) == "no",
		"la pausa no se puede reasignar")
	m.comprobar(InputMap.action_has_event(&"pausa", _tecla_ev(KEY_ESCAPE)), "y sigue siendo Esc")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RUTA_PRUEBA))


## Lo reasignado se guarda en su archivo y vuelve al cargarlo, y de fábrica no se guarda.
static func _guardar(m: MarcoPruebas, arbol: SceneTree) -> void:
	var c := _controles(arbol)
	if not m.comprobar(c != null and c.has_method("cargar"), "Controles sabe guardar y cargar"):
		return
	_limpiar(c)
	c.call("asignar", &"general_carta", "teclado", _tecla_ev(KEY_N))
	c.call("asignar", &"batalla_disparar", "mando", _boton_ev(JOY_BUTTON_RIGHT_SHOULDER))
	m.comprobar(FileAccess.file_exists(RUTA_PRUEBA), "reasignar guarda el archivo")
	c.call("de_fabrica")
	m.comprobar(InputMap.action_has_event(&"general_carta", _tecla_ev(KEY_M)), "de fábrica: M")
	m.comprobar(bool(c.call("cargar")), "cargar lee el archivo")
	m.comprobar(InputMap.action_has_event(&"general_carta", _tecla_ev(KEY_N))
		and not InputMap.action_has_event(&"general_carta", _tecla_ev(KEY_M)),
		"tras cargar, la carta vuelve a ser la N")
	m.comprobar(InputMap.action_has_event(&"batalla_disparar", _boton_ev(JOY_BUTTON_RIGHT_SHOULDER)),
		"y disparar, RB")
	var raton := InputEventMouseButton.new()
	raton.button_index = MOUSE_BUTTON_LEFT
	m.comprobar(InputMap.action_has_event(&"batalla_disparar", raton),
		"sin tocar el clic, que es de la otra columna")
	_limpiar(c)


static func _menu(arbol: SceneTree, pagina := "") -> Control:
	var capa := CanvasLayer.new()
	capa.layer = 100
	arbol.root.add_child(capa)
	var menu := (load(MENU_AJUSTES) as PackedScene).instantiate() as Control
	capa.add_child(menu)
	menu.call("abrir", pagina)
	for i in 5:
		await arbol.process_frame
	return menu


## Lo que mide de alto cada hijo visible de la lista y de la página abierta, para saber qué sobra.
static func _altos(menu: Control) -> String:
	var l: Array[String] = []
	var lista := menu.get_child(0) as Control
	for c in lista.get_children():
		if c is Control and c.visible:
			l.append("%s %d" % [c.name, c.get_combined_minimum_size().y])
			if c.name == "Paginas":
				for pg in c.get_children():
					if pg.visible:
						for h in pg.get_children():
							if h is Control and h.visible:
								l.append("  %s %d" % [h.name, h.get_combined_minimum_size().y])
	return ", ".join(l)


## Ajustes abre una lista de secciones; cada una abre su página, y Esc vuelve de la página a la
## lista y de la lista cierra.
static func _menu_secciones(m: MarcoPruebas, arbol: SceneTree) -> void:
	var menu := await _menu(arbol)
	var paginas := {"Juego": "Dificil", "Sonido": "Volumen", "Pantalla": "TopeFps",
		"Graficos": "PerfilBajo", "Controles": "Pestana_barco"}
	for p in paginas:
		var ir := menu.find_child("Ir" + p, true, false) as Button
		if not m.comprobar(ir != null and ir.is_visible_in_tree(), "la lista tiene %s" % p):
			continue
		var dentro := menu.find_child(paginas[p], true, false) as Control
		m.comprobar(dentro != null and not dentro.is_visible_in_tree(),
			"en la lista no se ve %s" % paginas[p])
		await MenuTest._clic(arbol, ir)
		m.comprobar(dentro != null and dentro.is_visible_in_tree(), "%s abre su página" % p)
		m.comprobar(not ir.is_visible_in_tree(), "y esconde la lista")
		var foco := menu.get_viewport().gui_get_focus_owner()
		m.comprobar(foco != null and menu.is_ancestor_of(foco) and foco.is_visible_in_tree(),
			"con el foco dentro de la página, para el mando", str(foco))
		m.menor_que(menu.get_combined_minimum_size().y, 700.0,
			"la página %s cabe en 720 px de alto (px)" % p, _altos(menu))
		await MenuTest._tecla(arbol, KEY_ESCAPE)
		m.comprobar(ir.is_visible_in_tree() and menu.visible, "Esc vuelve a la lista sin cerrar")
		m.comprobar(menu.get_viewport().gui_get_focus_owner() == ir,
			"con el foco en la sección de la que viene")
	await MenuTest._tecla(arbol, KEY_ESCAPE)
	m.comprobar(not menu.visible, "y Esc en la lista cierra los ajustes")
	menu.get_parent().queue_free()


## La página de controles: una pestaña por sección configurable, una fila por acción con su
## tecla y su botón; al pulsar uno, la siguiente entrada lo reasigna, y Esc lo cancela.
static func _menu_controles(m: MarcoPruebas, arbol: SceneTree) -> void:
	var c := _controles(arbol)
	if not m.comprobar(c != null and c.has_method("de_fabrica"), "Controles sabe volver a fábrica"):
		return
	_limpiar(c)
	var menu := await _menu(arbol, "Controles")
	for id in ["pie", "barco", "batalla", "camara", "general"]:
		m.comprobar(menu.find_child("Pestana_" + id, true, false) != null, "hay pestaña '%s'" % id)
	for id in ["pausa", "depuracion"]:
		m.comprobar(menu.find_child("Pestana_" + id, true, false) == null,
			"la sección '%s' no se ofrece" % id)
	var pest := menu.find_child("Pestana_barco", true, false) as Button
	if pest == null:
		menu.get_parent().queue_free()
		return
	await MenuTest._clic(arbol, pest)
	var tecla := menu.find_child("Teclado_barco_ancla", true, false) as Button
	var del_mando := menu.find_child("Mando_barco_ancla", true, false) as Button
	if not m.comprobar(tecla != null and del_mando != null and tecla.is_visible_in_tree(),
			"la fila del ancla tiene tecla y botón"):
		menu.get_parent().queue_free()
		return
	m.comprobar(tecla.text == "ESP", "la tecla del ancla se lee ESP", tecla.text)
	m.comprobar(del_mando.text != "" and del_mando.text != "—", "y el botón del mando también",
		del_mando.text)
	await MenuTest._clic(arbol, tecla)
	await MenuTest._tecla(arbol, KEY_K)
	m.comprobar(InputMap.action_has_event(&"barco_ancla", _tecla_ev(KEY_K)),
		"pulsar la tecla y luego K le da la K al ancla")
	# La página rehace sus filas al reasignar: los botones se vuelven a buscar.
	tecla = menu.find_child("Teclado_barco_ancla", true, false) as Button
	m.comprobar(tecla != null and tecla.text == "K", "y la fila lo enseña",
		tecla.text if tecla != null else "sin fila")
	m.comprobar(tecla != null and tecla.has_focus(), "con el foco en la casilla cambiada")
	await MenuTest._clic(arbol, tecla)
	await MenuTest._tecla(arbol, KEY_ESCAPE)
	tecla = menu.find_child("Teclado_barco_ancla", true, false) as Button
	m.comprobar(InputMap.action_has_event(&"barco_ancla", _tecla_ev(KEY_K)) and menu.visible
		and tecla != null and tecla.is_visible_in_tree(),
		"Esc cancela la espera sin cambiar nada ni salir de la página")
	del_mando = menu.find_child("Mando_barco_ancla", true, false) as Button
	await MenuTest._clic(arbol, del_mando)
	await boton(arbol, JOY_BUTTON_Y)
	m.comprobar(InputMap.action_has_event(&"barco_ancla", _boton_ev(JOY_BUTTON_Y)),
		"en la columna del mando, el botón que se pulse")
	var pc := menu.find_child("Pestana_camara", true, false) as Button
	if pc != null:
		await MenuTest._clic(arbol, pc)
		var mira := menu.find_child("Teclado_camara_izquierda", true, false)
		m.comprobar(mira is Button and (mira as Button).disabled,
			"lo que es del ratón (mirar) no se reasigna en la columna del teclado")
	var reset := menu.find_child("RestablecerTodo", true, false) as Button
	if m.comprobar(reset != null, "hay botón para volver a los de fábrica"):
		await MenuTest._clic(arbol, reset)
		m.comprobar(InputMap.action_has_event(&"barco_ancla", _tecla_ev(KEY_SPACE)),
			"y devuelve el Espacio al ancla")
	menu.get_parent().queue_free()
	_limpiar(c)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RUTA_PRUEBA))
