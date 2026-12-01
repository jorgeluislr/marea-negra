extends Node
## El mundo de siempre con mandos para mirar el cielo: se navega igual y estas teclas cambian la hora
## y el tiempo.
##
##     godot --path . --max-fps 60 --windowed --resolution 1600x900 tools/ver_cielo.tscn
##
## 1-4 hora (9:00, 13:00, 17:50, 22:00), 5 pasa el día deprisa, 6-0 de bonanza a tormenta (rayos con
## 9 y 0), F7 avanza dos semanas (cambia la luna y la altura del sol).

const HORAS := {KEY_1: 9.0, KEY_2: 13.0, KEY_3: 17.83, KEY_4: 22.0}
const TIEMPOS := {KEY_6: ["bonanza", 0.35], KEY_7: ["fresco", 1.0], KEY_8: ["duro", 1.45], KEY_9: ["temporal", 1.75], KEY_0: ["tormenta", 1.9]}

var _cielo: Cielo
var _rapido := false
var _panel: Label
var _tiempo := "fresco"


func _ready() -> void:
	Ajustes.ruta = "user://ajustes_herramienta.cfg"
	Ajustes.de_fabrica()
	add_child((load("res://scenes/world/main_world.tscn") as PackedScene).instantiate())
	_cielo = find_child("Cielo", true, false) as Cielo
	_cielo.seguir_calendario = true
	Calendario.nueva_partida()
	_panel = Label.new()
	_panel.position = Vector2(16, 120)
	_panel.add_theme_color_override("font_outline_color", Color.BLACK)
	_panel.add_theme_constant_override("outline_size", 6)
	var capa := CanvasLayer.new()
	capa.layer = 50
	capa.add_child(_panel)
	add_child(capa)


func _unhandled_key_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if not k.pressed or k.echo:
		return
	if HORAS.has(k.physical_keycode):
		var f := Calendario.fecha()
		Calendario.poner(f.x, f.y, f.z, HORAS[k.physical_keycode])
		_rapido = false
	elif TIEMPOS.has(k.physical_keycode):
		_tiempo = TIEMPOS[k.physical_keycode][0]
		Viento.fuerza_base = TIEMPOS[k.physical_keycode][1]
		var trapo: bool = Viento.fuerza_base <= 1.0
		var b := get_tree().get_first_node_in_group("barco_activo")
		if b != null:
			b.call("set_vela_delantera", trapo)
			b.call("set_vela_trasera", trapo)
	elif k.physical_keycode == KEY_5:
		_rapido = not _rapido
	elif k.physical_keycode == KEY_F7:
		Calendario.instante += 14.0


func _process(delta: float) -> void:
	if _rapido:
		Calendario.avanzar(delta * 19.0)
	var f := Calendario.fecha()
	_panel.text = "%d-%d-%d  %05.2f h   %s   cobertura %.2f   luna %d %%\n" % [f.z, f.y, f.x, Calendario.hora(), _tiempo,
		_cielo.cobertura, int(Astros.iluminada(Calendario.instante) * 100.0)] \
		+ "1-4 hora   5 día rápido   6-0 bonanza…tormenta   F7 dos semanas más"
