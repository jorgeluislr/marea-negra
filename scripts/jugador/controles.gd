extends Node

## Los controles del juego, por SECCIONES, para teclado y ratón y para mando. Autoload `Controles`.
##
## Hasta octubre de 2026 cada script leía sus teclas con `Input.is_key_pressed(KEY_*)`, sin
## Input Map. Un mando necesita acciones (ejes analógicos, zona muerta, gatillos), y la regla del
## proyecto es no mezclar los dos sistemas, así que se migró TODO de una vez (decidido con el
## usuario el 25-10-2026). Las acciones se registran aquí, desde código, y no en `project.godot`:
## así la tabla de abajo es la única fuente y la pantalla de reasignación (pendiente, en Ajustes)
## podrá dibujarse recorriéndola, sección por sección y con una columna para cada dispositivo.
##
## Cada acción lleva el prefijo de su sección (`pie_`, `barco_`, `batalla_`…). Dentro de una
## sección no se repite una entrada; entre secciones sí, porque nunca se leen a la vez: la A del
## mando salta a pie y echa el ancla al timón, como el Espacio del teclado.
##
## Las teclas van por `physical_keycode` (la POSICIÓN, para que WASD siga en su sitio en un
## teclado AZERTY); las herramientas y pruebas que inyectan teclas rellenan `keycode` y
## `physical_keycode` a la vez, así que las acciones las reconocen sin cambiarlas.
##
## Además sabe con qué se está jugando (`dispositivo`, lo último que se tocó) y qué mando es
## (Xbox, PlayStation o genérico), para rotular el HUD, y hace vibrar el mando.

signal dispositivo_cambiado(cual: String)

const ZONA_STICK := 0.2
## El gatillo pide más recorrido: un roce no debe disparar una andanada.
const ZONA_GATILLO := 0.5

## Lado de un eje: el stick izquierdo hacia arriba es `LEFT_Y` negativo.
const NEG := -1.0
const POS := 1.0

## La tabla. Por acción: `teclas` (physical_keycode), `raton` (botones), `botones` (del mando),
## `ejes` ([eje, lado]), `zona` (muerta) y `solo_mando` cuando la columna del teclado es el
## movimiento del RATÓN, que no es una acción. Una sección `configurable: false` no se ofrecerá
## para reasignar (la pausa, que es Esc/Start en todos los juegos) y `oculta: true` no se
## enseñará (la depuración, que es para desarrollar y no para el jugador).
const SECCIONES := [
	{"id": "pie", "titulo": "Jugador a pie", "acciones": [
		{"accion": "pie_adelante", "titulo": "Adelante", "teclas": [KEY_W], "ejes": [[JOY_AXIS_LEFT_Y, NEG]]},
		{"accion": "pie_atras", "titulo": "Atrás", "teclas": [KEY_S], "ejes": [[JOY_AXIS_LEFT_Y, POS]]},
		{"accion": "pie_izquierda", "titulo": "Izquierda", "teclas": [KEY_A], "ejes": [[JOY_AXIS_LEFT_X, NEG]]},
		{"accion": "pie_derecha", "titulo": "Derecha", "teclas": [KEY_D], "ejes": [[JOY_AXIS_LEFT_X, POS]]},
		{"accion": "pie_saltar", "titulo": "Saltar, soltar la jarcia, subir nadando", "teclas": [KEY_SPACE], "botones": [JOY_BUTTON_A]},
		{"accion": "pie_correr", "titulo": "Correr, bajar nadando", "teclas": [KEY_SHIFT], "botones": [JOY_BUTTON_LEFT_STICK]},
		{"accion": "pie_interactuar", "titulo": "Interactuar", "teclas": [KEY_E], "botones": [JOY_BUTTON_X]},
		{"accion": "pie_mirar_izquierda", "titulo": "Mirar a la izquierda", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_X, NEG]]},
		{"accion": "pie_mirar_derecha", "titulo": "Mirar a la derecha", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_X, POS]]},
		{"accion": "pie_mirar_arriba", "titulo": "Mirar arriba", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_Y, NEG]]},
		{"accion": "pie_mirar_abajo", "titulo": "Mirar abajo", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_Y, POS]]},
	]},
	{"id": "barco", "titulo": "Navegación del barco", "acciones": [
		{"accion": "barco_babor", "titulo": "Timón a babor", "teclas": [KEY_A], "ejes": [[JOY_AXIS_LEFT_X, NEG]]},
		{"accion": "barco_estribor", "titulo": "Timón a estribor", "teclas": [KEY_D], "ejes": [[JOY_AXIS_LEFT_X, POS]]},
		{"accion": "barco_vela_delantera", "titulo": "Izar o arriar la vela de proa", "teclas": [KEY_W], "botones": [JOY_BUTTON_LEFT_SHOULDER]},
		{"accion": "barco_vela_trasera", "titulo": "Izar o arriar la vela de popa", "teclas": [KEY_S], "botones": [JOY_BUTTON_RIGHT_SHOULDER]},
		{"accion": "barco_ancla", "titulo": "Echar o levantar el ancla", "teclas": [KEY_SPACE], "botones": [JOY_BUTTON_A]},
		{"accion": "barco_travesia", "titulo": "Navegación rápida", "teclas": [KEY_T], "botones": [JOY_BUTTON_RIGHT_STICK]},
	]},
	{"id": "batalla", "titulo": "Modo batalla", "acciones": [
		{"accion": "batalla_modo", "titulo": "Entrar o salir de batalla", "teclas": [KEY_B], "botones": [JOY_BUTTON_B]},
		{"accion": "batalla_municion", "titulo": "Cambiar de munición", "teclas": [KEY_Q], "botones": [JOY_BUTTON_X]},
		{"accion": "batalla_proa", "titulo": "Batería de proa", "teclas": [KEY_UP], "botones": [JOY_BUTTON_DPAD_UP]},
		{"accion": "batalla_popa", "titulo": "Batería de popa", "teclas": [KEY_DOWN], "botones": [JOY_BUTTON_DPAD_DOWN]},
		{"accion": "batalla_babor", "titulo": "Batería de babor", "teclas": [KEY_LEFT], "botones": [JOY_BUTTON_DPAD_LEFT]},
		{"accion": "batalla_estribor", "titulo": "Batería de estribor", "teclas": [KEY_RIGHT], "botones": [JOY_BUTTON_DPAD_RIGHT]},
		{"accion": "batalla_disparar", "titulo": "Disparar", "raton": [MOUSE_BUTTON_LEFT], "ejes": [[JOY_AXIS_TRIGGER_RIGHT, POS]], "zona": ZONA_GATILLO},
		{"accion": "batalla_apuntar_izquierda", "titulo": "Apuntar a la izquierda", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_X, NEG]]},
		{"accion": "batalla_apuntar_derecha", "titulo": "Apuntar a la derecha", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_X, POS]]},
		{"accion": "batalla_apuntar_arriba", "titulo": "Subir la puntería", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_Y, NEG]]},
		{"accion": "batalla_apuntar_abajo", "titulo": "Bajar la puntería", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_Y, POS]]},
	]},
	{"id": "camara", "titulo": "Cámara", "acciones": [
		## Con el ratón se gira sosteniendo el botón derecho. Con el mando, el stick derecho gira
		## solo; en batalla, que el stick apunta, hay que sostener LT.
		{"accion": "camara_girar", "titulo": "Girar la cámara (sostener)", "raton": [MOUSE_BUTTON_RIGHT], "ejes": [[JOY_AXIS_TRIGGER_LEFT, POS]], "zona": ZONA_GATILLO},
		{"accion": "camara_izquierda", "titulo": "Cámara a la izquierda", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_X, NEG]]},
		{"accion": "camara_derecha", "titulo": "Cámara a la derecha", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_X, POS]]},
		{"accion": "camara_arriba", "titulo": "Cámara arriba", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_Y, NEG]]},
		{"accion": "camara_abajo", "titulo": "Cámara abajo", "solo_mando": true, "ejes": [[JOY_AXIS_RIGHT_Y, POS]]},
		{"accion": "camara_acercar", "titulo": "Acercar", "raton": [MOUSE_BUTTON_WHEEL_UP], "botones": [JOY_BUTTON_DPAD_UP]},
		{"accion": "camara_alejar", "titulo": "Alejar", "raton": [MOUSE_BUTTON_WHEEL_DOWN], "botones": [JOY_BUTTON_DPAD_DOWN]},
	]},
	{"id": "general", "titulo": "General", "acciones": [
		{"accion": "general_timon_cubierta", "titulo": "Timón o cubierta", "teclas": [KEY_F], "botones": [JOY_BUTTON_Y]},
		{"accion": "general_carta", "titulo": "Carta náutica", "teclas": [KEY_M], "botones": [JOY_BUTTON_BACK]},
		{"accion": "general_guardar", "titulo": "Guardado rápido", "teclas": [KEY_F6]},
		{"accion": "general_cargar", "titulo": "Carga rápida", "teclas": [KEY_F9]},
		## Provisional: sirve para ver todos los cascos hasta que exista el modo flota. En el mando,
		## la cruceta a la derecha solo fuera de batalla, que en batalla elige la batería.
		{"accion": "general_cambiar_barco", "titulo": "Cambiar de barco", "teclas": [KEY_TAB], "botones": [JOY_BUTTON_DPAD_RIGHT]},
	]},
	{"id": "pausa", "titulo": "Pausa", "configurable": false, "acciones": [
		{"accion": "pausa", "titulo": "Pausa", "teclas": [KEY_ESCAPE], "botones": [JOY_BUTTON_START]},
	]},
	{"id": "depuracion", "titulo": "Depuración", "configurable": false, "oculta": true, "acciones": [
		{"accion": "depuracion_tela", "titulo": "Vista de telas", "teclas": [KEY_F3]},
		{"accion": "depuracion_tela_vista", "titulo": "Cambiar la vista de telas", "teclas": [KEY_F4]},
		{"accion": "depuracion_tela_traves", "titulo": "Ver las telas a través", "teclas": [KEY_F5]},
		{"accion": "depuracion_tormenta_1", "titulo": "Mar 1", "teclas": [KEY_1]},
		{"accion": "depuracion_tormenta_2", "titulo": "Mar 2", "teclas": [KEY_2]},
		{"accion": "depuracion_tormenta_3", "titulo": "Mar 3", "teclas": [KEY_3]},
		{"accion": "depuracion_tormenta_4", "titulo": "Mar 4", "teclas": [KEY_4]},
		{"accion": "depuracion_congelar", "titulo": "Congelar el tiempo", "teclas": [KEY_5]},
	]},
]

## Nombres de los botones por familia de mando. El genérico usa los de Xbox: SDL reparte los
## botones por POSICIÓN (A es el de abajo), que es como los rotula un mando XInput.
const BOTONES := {
	"xbox": {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
		JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
		JOY_BUTTON_LEFT_STICK: "LS", JOY_BUTTON_RIGHT_STICK: "RS",
		JOY_BUTTON_BACK: "VIEW", JOY_BUTTON_START: "MENÚ"},
	"ps": {JOY_BUTTON_A: "✕", JOY_BUTTON_B: "○", JOY_BUTTON_X: "□", JOY_BUTTON_Y: "△",
		JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1",
		JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
		JOY_BUTTON_BACK: "SHARE", JOY_BUTTON_START: "OPTIONS"},
}
const CRUCETA := {JOY_BUTTON_DPAD_UP: "↑", JOY_BUTTON_DPAD_DOWN: "↓",
	JOY_BUTTON_DPAD_LEFT: "←", JOY_BUTTON_DPAD_RIGHT: "→"}
const GATILLOS := {"xbox": {JOY_AXIS_TRIGGER_LEFT: "LT", JOY_AXIS_TRIGGER_RIGHT: "RT"},
	"ps": {JOY_AXIS_TRIGGER_LEFT: "L2", JOY_AXIS_TRIGGER_RIGHT: "R2"}}
const STICKS := ["LS", "RS"]
const _TECLAS := {"SPACE": "ESP", "SHIFT": "MAYÚS", "UP": "↑", "DOWN": "↓", "LEFT": "←",
	"RIGHT": "→", "ESCAPE": "ESC"}
const _RATON := {MOUSE_BUTTON_LEFT: "CLIC", MOUSE_BUTTON_RIGHT: "CLIC DCHO",
	MOUSE_BUTTON_WHEEL_UP: "RUEDA ↑", MOUSE_BUTTON_WHEEL_DOWN: "RUEDA ↓"}

## "teclado" (también el ratón) o "mando": lo último que el jugador tocó.
var dispositivo := "teclado"
## El último mando que se usó: el que vibra y el que da nombre a los botones.
var mando := 0
## Si no está vacía, manda sobre lo que diga el nombre del mando ("xbox", "ps" o "generico"):
## para fotos y pruebas sin el mando enchufado, y para un ajuste si algún mando se reconoce mal.
var familia := ""

## La vibración con la que se apaga una vibración en los mandos que no obedecen la orden de parar.
const CASI_NULA := 0.01
const APAGADO := 0.05

## Cuenta las vibraciones, para que al parar una no se corte la que vino después.
var _vibracion := 0
## Dónde se guardan los controles reasignados. Las pruebas lo cambian antes de tocar nada.
var ruta := "user://controles.cfg"

## Frame en que cada acción se dio por pulsada en `pulsado()`, para no contarla dos veces.
var _pulsada_en := {}


func _init() -> void:
	_registrar()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cargar_del_jugador.call_deferred()


## Lo reasignado por el jugador vale en el juego, pero NO en las pruebas ni en las herramientas de
## medida: esas manejan el juego con las teclas de fábrica (la W, la A, el Espacio…), y con la
## configuración del jugador puesta dejarían de hacer lo que dicen. Diferido porque en `_ready`
## de un autoload aún no hay escena principal.
func _cargar_del_jugador() -> void:
	var escena := get_tree().current_scene
	var ruta_escena := escena.scene_file_path if escena != null else ""
	if ruta_escena.begins_with("res://tools/") or ruta_escena.begins_with("res://tests/"):
		return
	cargar()


func secciones() -> Array:
	return SECCIONES


## Registra cada acción de la tabla en el Input Map, y añade el mando a las de la interfaz
## (`ui_*`) que mueven el foco de los menús.
func _registrar() -> void:
	for s in SECCIONES:
		for a in s["acciones"]:
			var nombre := StringName(a["accion"])
			if InputMap.has_action(nombre):
				InputMap.erase_action(nombre)
			InputMap.add_action(nombre, float(a.get("zona", ZONA_STICK)))
			for e in _eventos(a):
				InputMap.action_add_event(nombre, e)
	_ui("ui_accept", [JOY_BUTTON_A], [])
	_ui("ui_cancel", [JOY_BUTTON_B], [])
	_ui("ui_up", [JOY_BUTTON_DPAD_UP], [[JOY_AXIS_LEFT_Y, NEG]])
	_ui("ui_down", [JOY_BUTTON_DPAD_DOWN], [[JOY_AXIS_LEFT_Y, POS]])
	_ui("ui_left", [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, NEG]])
	_ui("ui_right", [JOY_BUTTON_DPAD_RIGHT], [[JOY_AXIS_LEFT_X, POS]])


func _eventos(a: Dictionary) -> Array[InputEvent]:
	var l: Array[InputEvent] = []
	for k in a.get("teclas", []):
		var e := InputEventKey.new()
		e.physical_keycode = k
		l.append(e)
	for b in a.get("raton", []):
		var e := InputEventMouseButton.new()
		e.button_index = b
		l.append(e)
	for b in a.get("botones", []):
		var e := InputEventJoypadButton.new()
		e.device = -1
		e.button_index = b
		l.append(e)
	for par in a.get("ejes", []):
		var e := InputEventJoypadMotion.new()
		e.device = -1
		e.axis = par[0]
		e.axis_value = par[1]
		l.append(e)
	return l


func _ui(accion: StringName, botones: Array, ejes: Array) -> void:
	if not InputMap.has_action(accion):
		return
	for e in _eventos({"botones": botones, "ejes": ejes}):
		if not InputMap.action_has_event(accion, e):
			InputMap.action_add_event(accion, e)


## Si `evento` PULSA la acción ahora, y solo una vez. Para las acciones de golpe (izar, disparar,
## abrir la carta) leídas en `_unhandled_input`, donde un menú que se queda el evento lo frena.
##
## Una tecla o un botón dan un evento por pulsación; un gatillo da uno por cada cambio de su
## recorrido, todos "pulsados" pasada la zona muerta, así que sin esto RT dispararía tres veces
## al apretarlo.
func pulsado(evento: InputEvent, accion: StringName) -> bool:
	if not evento.is_action_pressed(accion):
		return false
	if evento is InputEventJoypadMotion:
		if not Input.is_action_just_pressed(accion):
			return false
		var f := Engine.get_process_frames()
		if _pulsada_en.get(accion, -1) == f:
			return false
		_pulsada_en[accion] = f
	return true


# ── Reasignación ─────────────────────────────────────────────────────────────
#
# Cada acción tiene dos COLUMNAS: "teclado" (teclas y botones del ratón) y "mando" (botones y ejes).
# Reasignar cambia la entrada de una columna sin tocar la otra. Dentro de una sección una entrada no
# puede ser de dos acciones, así que si se coge la de otra, las dos se INTERCAMBIAN: es lo que hacen
# casi todos los juegos y evita dejar una acción sin nada. Entre secciones sí puede repetirse, como
# en la tabla de fábrica.

## Vuelve a la tabla de fábrica, sin guardar.
func de_fabrica() -> void:
	_registrar()


## Vuelve a la tabla de fábrica y borra lo guardado: el botón «Restablecer todo» de Ajustes.
func restablecer() -> void:
	de_fabrica()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ruta))


## Vuelve a los de fábrica solo las acciones de una sección, y guarda.
func restablecer_seccion(id: String) -> void:
	var s := _seccion(id)
	for a in s.get("acciones", []):
		var nombre := StringName(a["accion"])
		InputMap.action_erase_events(nombre)
		for e in _eventos(a):
			InputMap.action_add_event(nombre, e)
	guardar()


## Pone `evento` en la `columna` de `accion` y guarda. Devuelve "" si la entrada estaba libre, el
## nombre de la acción con la que se ha intercambiado, o "no" si no se puede (sección fija, entrada
## que no es de esa columna, o Esc y Start, que son la pausa).
func asignar(accion: StringName, columna: String, evento: InputEvent) -> String:
	var s := _seccion_de(accion)
	var a := _accion(accion)
	if s.is_empty() or not bool(s.get("configurable", true)):
		return "no"
	if columna == "teclado" and bool(a.get("solo_mando", false)):
		return "no"
	var nuevo := limpio(evento)
	if nuevo == null or columna_de(nuevo) != columna or _es_pausa(nuevo):
		return "no"
	var viejos := _de_columna(accion, columna)
	var otra := ""
	for b in s["acciones"]:
		var nombre := StringName(b["accion"])
		if nombre == accion:
			continue
		for e in _de_columna(nombre, columna):
			if clave(e) == clave(nuevo):
				otra = String(nombre)
	for e in viejos:
		InputMap.action_erase_event(accion, e)
	InputMap.action_add_event(accion, nuevo)
	if otra != "":
		for e in _de_columna(StringName(otra), columna):
			if clave(e) == clave(nuevo):
				InputMap.action_erase_event(StringName(otra), e)
		for e in viejos:
			InputMap.action_add_event(StringName(otra), e)
	guardar()
	return otra


## Una copia de `evento` como se guarda en el Input Map: la tecla por su posición, sin modificadores
## ni pulsación, el mando para cualquier dispositivo y el eje solo con su lado. `null` si no es una
## entrada que se pueda asignar.
func limpio(evento: InputEvent) -> InputEvent:
	if evento is InputEventKey:
		var e := InputEventKey.new()
		e.physical_keycode = evento.physical_keycode if evento.physical_keycode != KEY_NONE \
			else evento.keycode
		return e
	if evento is InputEventMouseButton:
		var e := InputEventMouseButton.new()
		e.button_index = evento.button_index
		return e
	if evento is InputEventJoypadButton:
		var e := InputEventJoypadButton.new()
		e.device = -1
		e.button_index = evento.button_index
		return e
	if evento is InputEventJoypadMotion and absf(evento.axis_value) > 0.0:
		var e := InputEventJoypadMotion.new()
		e.device = -1
		e.axis = evento.axis
		e.axis_value = POS if evento.axis_value > 0.0 else NEG
		return e
	return null


func columna_de(e: InputEvent) -> String:
	if e is InputEventKey or e is InputEventMouseButton:
		return "teclado"
	if e is InputEventJoypadButton or e is InputEventJoypadMotion:
		return "mando"
	return ""


## Una entrada en texto, para comparar y para guardar: "tecla:87", "raton:1", "boton:0", "eje:5:+".
func clave(e: InputEvent) -> String:
	if e is InputEventKey:
		return "tecla:%d" % (e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode)
	if e is InputEventMouseButton:
		return "raton:%d" % e.button_index
	if e is InputEventJoypadButton:
		return "boton:%d" % e.button_index
	if e is InputEventJoypadMotion:
		return "eje:%d:%s" % [e.axis, "+" if e.axis_value > 0.0 else "-"]
	return ""


func _de_clave(c: String) -> InputEvent:
	var p := c.split(":")
	match p[0]:
		"tecla":
			var e := InputEventKey.new()
			e.physical_keycode = int(p[1])
			return e
		"raton":
			var e := InputEventMouseButton.new()
			e.button_index = int(p[1])
			return e
		"boton":
			var e := InputEventJoypadButton.new()
			e.device = -1
			e.button_index = int(p[1])
			return e
		"eje":
			var e := InputEventJoypadMotion.new()
			e.device = -1
			e.axis = int(p[1])
			e.axis_value = POS if p.size() > 2 and p[2] == "+" else NEG
			return e
	return null


func _es_pausa(e: InputEvent) -> bool:
	return (e is InputEventKey and e.physical_keycode == KEY_ESCAPE) \
		or (e is InputEventJoypadButton and e.button_index == JOY_BUTTON_START)


func _de_columna(accion: StringName, columna: String) -> Array[InputEvent]:
	var l: Array[InputEvent] = []
	for e in InputMap.action_get_events(accion):
		if columna_de(e) == columna:
			l.append(e)
	return l


func _seccion(id: String) -> Dictionary:
	for s in SECCIONES:
		if s["id"] == id:
			return s
	return {}


func _seccion_de(accion: StringName) -> Dictionary:
	for s in SECCIONES:
		for a in s["acciones"]:
			if StringName(a["accion"]) == accion:
				return s
	return {}


func _accion(accion: StringName) -> Dictionary:
	for s in SECCIONES:
		for a in s["acciones"]:
			if StringName(a["accion"]) == accion:
				return a
	return {}


## Guarda las dos columnas de cada acción configurable.
func guardar() -> void:
	var cfg := ConfigFile.new()
	for s in SECCIONES:
		if not bool(s.get("configurable", true)):
			continue
		for a in s["acciones"]:
			var nombre := StringName(a["accion"])
			for columna in ["teclado", "mando"]:
				var claves := PackedStringArray()
				for e in _de_columna(nombre, columna):
					claves.append(clave(e))
				cfg.set_value(columna, String(nombre), claves)
	cfg.save(ruta)


## Lee lo guardado encima de la tabla de fábrica. Falso si no hay archivo.
func cargar() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(ruta) != OK:
		return false
	for s in SECCIONES:
		if not bool(s.get("configurable", true)):
			continue
		for a in s["acciones"]:
			var nombre := StringName(a["accion"])
			for columna in ["teclado", "mando"]:
				if not cfg.has_section_key(columna, String(nombre)):
					continue
				for e in _de_columna(nombre, columna):
					InputMap.action_erase_event(nombre, e)
				for c in cfg.get_value(columna, String(nombre), PackedStringArray()):
					var e := _de_clave(String(c))
					if e != null:
						InputMap.action_add_event(nombre, e)
	return true


## Lo que se enseña en la página de controles para una columna: "ESP", "CLIC", "A", "LS ←"… y "—"
## si no tiene nada. Lo que es del ratón al moverlo (mirar, apuntar) dice "RATÓN".
func texto_columna(accion: StringName, columna: String) -> String:
	var l := _de_columna(accion, columna)
	if l.is_empty():
		return "RATÓN" if columna == "teclado" and bool(_accion(accion).get("solo_mando", false)) \
			else "—"
	return " / ".join(l.map(func(e): return nombre_de(e, true)))


## El nombre de una entrada. Con `con_lado`, los sticks dicen hacia dónde: "LS ←".
func nombre_de(e: InputEvent, con_lado := false) -> String:
	var fam := tipo_mando()
	fam = "xbox" if fam == "generico" else fam
	if e is InputEventKey:
		var k := DisplayServer.keyboard_get_keycode_from_physical(e.physical_keycode)
		var s := OS.get_keycode_string(k if k != KEY_NONE else e.physical_keycode).to_upper()
		return _TECLAS.get(s, s)
	if e is InputEventMouseButton:
		return _RATON.get(e.button_index, "RATÓN %d" % e.button_index)
	if e is InputEventJoypadButton:
		if CRUCETA.has(e.button_index):
			return CRUCETA[e.button_index]
		return BOTONES[fam].get(e.button_index, "BOTÓN %d" % e.button_index)
	if e is InputEventJoypadMotion:
		if GATILLOS[fam].has(e.axis):
			return GATILLOS[fam][e.axis]
		var st: String = STICKS[0] if e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y] else STICKS[1]
		if not con_lado:
			return st
		var horizontal: bool = e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_RIGHT_X]
		var lado := ("→" if e.axis_value > 0.0 else "←") if horizontal \
			else ("↓" if e.axis_value > 0.0 else "↑")
		return "%s %s" % [st, lado]
	return "?"


# ── Con qué se juega ─────────────────────────────────────────────────────────

func _input(evento: InputEvent) -> void:
	var cual := ""
	if evento is InputEventJoypadButton and evento.pressed:
		cual = "mando"
	elif evento is InputEventJoypadMotion and absf(evento.axis_value) > 0.5:
		cual = "mando"
	elif evento is InputEventKey and evento.pressed:
		cual = "teclado"
	elif evento is InputEventMouseButton and evento.pressed:
		cual = "teclado"
	elif evento is InputEventMouseMotion and evento.relative.length() > 4.0:
		cual = "teclado"
	if cual == "mando":
		mando = evento.device
	if cual != "" and cual != dispositivo:
		dispositivo = cual
		dispositivo_cambiado.emit(cual)


## "xbox", "ps" o "generico", por el nombre que da SDL ("Xbox Series Controller", "PS5
## Controller", "DualSense Wireless Controller"…).
func tipo_mando() -> String:
	if familia != "":
		return familia
	var n := Input.get_joy_name(mando).to_lower()
	for clave in ["xbox", "xinput", "microsoft"]:
		if clave in n:
			return "xbox"
	for clave in ["ps3", "ps4", "ps5", "playstation", "dualshock", "dualsense", "sony"]:
		if clave in n:
			return "ps"
	return "generico"


## El rótulo de una acción para el HUD, con el dispositivo que se esté usando: "[ESP]" con el
## teclado, "[A]" o "[✕]" con el mando.
func etiqueta(accion: StringName) -> String:
	var t := _texto(accion, dispositivo)
	return "[%s]" % t if t != "" else ""


## El rótulo de varias acciones que van juntas, como andar: "[WASD]" o "[LS]".
func etiqueta_de(acciones: Array) -> String:
	if dispositivo == "mando":
		var sticks := {}
		for a in acciones:
			sticks[_texto(a, "mando").split(" ")[0]] = true
		return "[%s]" % "/".join(sticks.keys())
	return "[%s]" % "".join(acciones.map(func(a): return _texto(a, "teclado")))


func _texto(accion: StringName, con: String) -> String:
	if not InputMap.has_action(accion):
		return ""
	var l := _de_columna(accion, con)
	if not l.is_empty():
		return nombre_de(l[0])
	return "RATÓN" if con == "teclado" else ""


# ── Vibración ────────────────────────────────────────────────────────────────

## Hace vibrar el mando si es con lo que se juega; con teclado no hace nada.
##
## Al acabar no basta con pedir que pare. El mando genérico del usuario no respeta la duración NI
## `stop_joy_vibration`: un golpe de 0,1 s le vibraba unos 3 s. Lo que sí obedece es una vibración
## nueva, así que al acabar se le manda una casi nula de 0,05 s, que sustituye a la fuerte y no
## se nota, y después se para del todo para los mandos que sí hacen caso. Medido con
## `tools/probar_vibracion.tscn` (25-10-2026). El reloj no va con `time_scale`, para que a ×4 de
## navegación rápida no dure la cuarta parte.
func vibrar(debil: float, fuerte: float, segundos: float) -> void:
	if dispositivo != "mando":
		return
	_vibracion += 1
	var esta := _vibracion
	var cual := mando
	Input.start_joy_vibration(cual, debil, fuerte, segundos)
	await get_tree().create_timer(segundos, true, false, true).timeout
	# Si entretanto empezó otra, esa se apaga sola.
	if esta != _vibracion:
		return
	Input.start_joy_vibration(cual, CASI_NULA, CASI_NULA, APAGADO)
	await get_tree().create_timer(APAGADO, true, false, true).timeout
	if esta == _vibracion:
		Input.stop_joy_vibration(cual)
