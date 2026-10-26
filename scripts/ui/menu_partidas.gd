class_name MenuPartidas
extends PanelContainer
## Las partidas de «Navegar el Caribe» (que será el modo campaña): el submenú que abre «Navegar el
## Caribe» en el menú principal y los paneles de guardar y cargar de la pausa.
##
## Tres caras (`abrir(cara)`), lo que pidió el usuario el 25-10-2026:
##
## - `"navegar"`: Continuar (la partida más reciente, manual o automática), Cargar partida, Nueva
##   partida y Volver.
## - `"cargar"`: una entrada por partida guardada, de la más reciente a la más antigua, con su fecha
##   de juego y dónde.
## - `"guardar"`: las tres ranuras manuales, con lo que tienen dentro; guardar encima no pregunta.
##
## No abre escenas ni escribe partidas: AVISA (`nueva_pedida`, `carga_pedida`, `guardado_pedido`) y
## quien lo monta decide —el menú principal respeta su `cambiar_escena`, la pausa llama a `Partida`—.
## Se monta por código y no en una escena porque es la misma lista en los dos sitios.
##
## Esc o Volver cierran (desde «cargar» abierto por «navegar», vuelve a «navegar») y emiten `cerrado`.

signal cerrado
signal nueva_pedida
signal carga_pedida(ranura: String)
signal guardado_pedido(ranura: String)

var cara := "navegar"
## La cara desde la que se llegó a «cargar», para volver a ella con Volver.
var _desde := ""
var _lista: VBoxContainer
var _estado: Label


func _ready() -> void:
	theme = TemaMenu.crear()
	custom_minimum_size = Vector2(440, 0)
	_lista = VBoxContainer.new()
	_lista.add_theme_constant_override("separation", 6)
	add_child(_lista)


func abrir(que: String) -> void:
	_desde = cara if que == "cargar" and visible and cara == "navegar" else ""
	cara = que
	show()
	refrescar()


func cerrar() -> void:
	hide()
	cerrado.emit()


## Que el guardado salió bien o mal, en la propia lista.
func avisar(texto: String) -> void:
	refrescar()
	_estado.text = texto
	_estado.show()


func refrescar() -> void:
	for h in _lista.get_children():
		_lista.remove_child(h)
		h.queue_free()
	var titulo := Label.new()
	titulo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	titulo.add_theme_font_size_override("font_size", 30)
	_lista.add_child(titulo)
	_lista.add_child(HSeparator.new())
	var primero: Button = null
	match cara:
		"navegar":
			titulo.text = "Navegar el Caribe"
			var reciente := PartidaGuardada.mas_reciente()
			var cont := _boton("ContinuarPartida", "Continuar", func(): carga_pedida.emit(reciente))
			cont.disabled = reciente == ""
			if reciente != "":
				_nota(PartidaGuardada.describir(PartidaGuardada.leer(reciente)))
			var cargar := _boton("CargarPartida", "Cargar partida", abrir.bind("cargar"))
			cargar.disabled = reciente == ""
			_boton("NuevaPartida", "Nueva partida", func(): nueva_pedida.emit())
			primero = cont if reciente != "" else _lista.find_child("NuevaPartida", false, false)
		"cargar":
			titulo.text = "Cargar partida"
			var hay := PartidaGuardada.listar()
			if hay.is_empty():
				_nota("No hay partidas guardadas")
			for d in hay:
				var r := String(d["ranura"])
				var b := _boton("Ranura_" + r, PartidaGuardada.nombre_ranura(r),
					func(): carga_pedida.emit(r))
				_nota(PartidaGuardada.describir(d))
				if primero == null:
					primero = b
		"guardar":
			titulo.text = "Guardar partida"
			for r in PartidaGuardada.MANUALES:
				var b := _boton("Ranura_" + r, PartidaGuardada.nombre_ranura(r),
					func(): guardado_pedido.emit(r))
				_nota(PartidaGuardada.describir(PartidaGuardada.leer(r)))
				if primero == null:
					primero = b
	_estado = Label.new()
	_estado.name = "Estado"
	_estado.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_estado.add_theme_color_override("font_color", EstiloHud.ROJO_CARTA)
	_estado.hide()
	_lista.add_child(_estado)
	_lista.add_child(HSeparator.new())
	var volver := _boton("VolverPartidas", "Volver", _volver)
	if primero == null:
		primero = volver
	primero.grab_focus.call_deferred()


func _boton(nombre: String, texto: String, al_pulsar: Callable) -> Button:
	var b := Button.new()
	b.name = nombre
	b.text = texto
	b.pressed.connect(al_pulsar)
	_lista.add_child(b)
	return b


## Una línea pequeña bajo el botón: qué hay en esa partida.
func _nota(texto: String) -> void:
	var l := Label.new()
	l.text = texto
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", EstiloHud.TINTA_SUAVE)
	_lista.add_child(l)


func _volver() -> void:
	if cara == "cargar" and _desde == "navegar":
		abrir("navegar")
		return
	cerrar()


func _unhandled_input(evento: InputEvent) -> void:
	# Volver: Esc en el teclado, B (○) en el mando.
	if visible and evento.is_action_pressed(&"ui_cancel"):
		_volver()
		get_viewport().set_input_as_handled()
