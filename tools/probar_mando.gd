extends Control

## Qué manda de verdad un mando: su nombre según SDL, la familia que le da `Controles` y, por cada
## botón o eje que se toca, su número y las acciones del juego que dispara. Sirve para un mando
## genérico que no se comporta como se espera (un botón que SDL reparte a otro sitio).
##
##     godot --path . tools/probar_mando.tscn
##
## Esc o Start dos veces seguidas para salir.

var _texto: Label
var _lineas: Array[String] = []
var _ultima_salida := -1000


func _ready() -> void:
	Engine.max_fps = 60
	_texto = Label.new()
	_texto.set_anchors_preset(Control.PRESET_FULL_RECT)
	_texto.offset_left = 24
	_texto.offset_top = 24
	_texto.add_theme_font_size_override("font_size", 20)
	add_child(_texto)
	var fondo := ColorRect.new()
	fondo.color = Color(0.08, 0.1, 0.14)
	fondo.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fondo)
	move_child(fondo, 0)
	Input.joy_connection_changed.connect(func(_d, _c): _pintar())
	_pintar()


func _input(e: InputEvent) -> void:
	var que := ""
	if e is InputEventJoypadButton and e.pressed:
		que = "botón %d (%s)" % [e.button_index, _nombre_boton(e.button_index)]
	elif e is InputEventJoypadMotion and absf(e.axis_value) > 0.5:
		que = "eje %d a %+.2f (%s)" % [e.axis, e.axis_value, _nombre_eje(e.axis)]
	elif e is InputEventKey and e.pressed and not e.echo:
		que = "tecla %s" % OS.get_keycode_string(e.physical_keycode)
	if que == "":
		return
	var acciones: Array[String] = []
	for s in Controles.secciones():
		for a in s["acciones"]:
			if e.is_action(a["accion"]):
				acciones.append(String(a["accion"]))
	_lineas.push_front("%s  →  %s" % [que, ", ".join(acciones) if not acciones.is_empty() else "ninguna acción"])
	_lineas.resize(mini(_lineas.size(), 20))
	if e.is_action_pressed(&"pausa"):
		var ahora := Time.get_ticks_msec()
		if ahora - _ultima_salida < 800:
			get_tree().quit()
		_ultima_salida = ahora
	_pintar()


func _pintar() -> void:
	var mandos := Input.get_connected_joypads()
	var cab := "Mandos conectados: %d\n" % mandos.size()
	for d in mandos:
		cab += "  [%d] %s   guid %s\n" % [d, Input.get_joy_name(d), Input.get_joy_guid(d)]
	cab += "Familia para los rótulos: %s   ·   jugando con: %s\n" % [Controles.tipo_mando(),
		Controles.dispositivo]
	cab += "Pulsa botones y mueve sticks y gatillos. Esc o Start dos veces para salir.\n\n"
	_texto.text = cab + "\n".join(_lineas)


static func _nombre_boton(b: int) -> String:
	return {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
		JOY_BUTTON_BACK: "View/Back", JOY_BUTTON_GUIDE: "Guía", JOY_BUTTON_START: "Start",
		JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
		JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
		JOY_BUTTON_DPAD_UP: "cruceta ↑", JOY_BUTTON_DPAD_DOWN: "cruceta ↓",
		JOY_BUTTON_DPAD_LEFT: "cruceta ←", JOY_BUTTON_DPAD_RIGHT: "cruceta →"}.get(b, "otro")


static func _nombre_eje(a: int) -> String:
	return {JOY_AXIS_LEFT_X: "stick izq. ↔", JOY_AXIS_LEFT_Y: "stick izq. ↕",
		JOY_AXIS_RIGHT_X: "stick dcho. ↔", JOY_AXIS_RIGHT_Y: "stick dcho. ↕",
		JOY_AXIS_TRIGGER_LEFT: "LT", JOY_AXIS_TRIGGER_RIGHT: "RT"}.get(a, "otro")
