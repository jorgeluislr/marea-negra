extends Control

## Cómo se para la vibración en un mando concreto. El genérico del usuario no respeta la duración
## ni `stop_joy_vibration`: un disparo de 0,1 s le vibra unos 3 s (25-10-2026). Cada botón prueba
## una manera distinta de dar un golpe corto, y el usuario dice cuál se nota corta.
##
##     godot --path . tools/probar_vibracion.tscn
##
## Esc o Start dos veces seguidas para salir.

const GOLPE := 0.1

var _texto: Label
var _registro: Array[String] = []
var _ultima_salida := -1000


func _ready() -> void:
	Engine.max_fps = 60
	var fondo := ColorRect.new()
	fondo.color = Color(0.08, 0.1, 0.14)
	fondo.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fondo)
	_texto = Label.new()
	_texto.set_anchors_preset(Control.PRESET_FULL_RECT)
	_texto.offset_left = 24
	_texto.offset_top = 24
	_texto.add_theme_font_size_override("font_size", 22)
	add_child(_texto)
	_pintar()


func _input(e: InputEvent) -> void:
	if not (e is InputEventJoypadButton and e.pressed):
		if e is InputEventKey and e.pressed and e.physical_keycode == KEY_ESCAPE:
			get_tree().quit()
		return
	var d := e.device
	match e.button_index:
		JOY_BUTTON_A:
			_anotar("A: solo la duración (0,1 s), sin parar a mano")
			Input.start_joy_vibration(d, 0.5, 0.9, GOLPE)
		JOY_BUTTON_B:
			_anotar("B: 0,1 s y luego stop_joy_vibration (lo que hace hoy el juego)")
			Input.start_joy_vibration(d, 0.5, 0.9, GOLPE)
			_luego(func(): Input.stop_joy_vibration(d))
		JOY_BUTTON_X:
			_anotar("X: 0,1 s y luego una vibración a cero con duración")
			Input.start_joy_vibration(d, 0.5, 0.9, GOLPE)
			_luego(func(): Input.start_joy_vibration(d, 0.0, 0.0, GOLPE))
		JOY_BUTTON_Y:
			_anotar("Y: 0,1 s y luego una vibración casi nula de 0,05 s")
			Input.start_joy_vibration(d, 0.5, 0.9, GOLPE)
			_luego(func(): Input.start_joy_vibration(d, 0.01, 0.01, 0.05))
		JOY_BUTTON_LEFT_SHOULDER:
			_anotar("LB: solo el motor débil, 0,1 s y stop")
			Input.start_joy_vibration(d, 0.8, 0.0, GOLPE)
			_luego(func(): Input.stop_joy_vibration(d))
		JOY_BUTTON_RIGHT_SHOULDER:
			_anotar("RB: solo el motor fuerte, 0,1 s y stop")
			Input.start_joy_vibration(d, 0.0, 0.9, GOLPE)
			_luego(func(): Input.stop_joy_vibration(d))
		JOY_BUTTON_START:
			var ahora := Time.get_ticks_msec()
			if ahora - _ultima_salida < 800:
				get_tree().quit()
			_ultima_salida = ahora
	_pintar()


func _luego(que: Callable) -> void:
	get_tree().create_timer(GOLPE, true, false, true).timeout.connect(que)


func _anotar(s: String) -> void:
	_registro.push_front(s)
	_registro.resize(mini(_registro.size(), 8))


func _pintar() -> void:
	var t := ""
	for d in Input.get_connected_joypads():
		t += "Mando [%d]: %s   guid %s\n" % [d, Input.get_joy_name(d), Input.get_joy_guid(d)]
	t += "\nCada botón da un golpe de 0,1 s de una manera distinta. Fíjate en cuáles se notan cortos:\n"
	t += "  A   solo la duración\n  B   duración y parar (lo que hace hoy el juego)\n"
	t += "  X   duración y otra vibración a cero\n  Y   duración y otra casi nula de 0,05 s\n"
	t += "  LB  solo el motor débil\n  RB  solo el motor fuerte\n"
	t += "\nEsc, o Start dos veces, para salir.\n\n"
	_texto.text = t + "\n".join(_registro)
