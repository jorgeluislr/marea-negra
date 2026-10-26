class_name MenuControles
extends VBoxContainer
## La página Controles de Ajustes: reasignar teclas y botones, sección por sección.
##
## Se construye entera desde `Controles.secciones()`, la misma tabla que registra las acciones: una
## pestaña por sección que se puede configurar (la pausa y la depuración no salen) y, debajo, una
## fila por acción con su columna de teclado y ratón y su columna de mando. Al pulsar una casilla se
## queda esperando: la siguiente tecla o clic (o botón o eje, en la del mando) es la nueva, y Esc
## (o Start) cancela. Si la entrada ya era de otra acción de la misma sección, las dos se
## intercambian y el aviso lo dice. Todo se guarda al momento en `Controles.ruta`.
##
## Lo que es del ratón al moverlo (mirar, apuntar, girar la cámara) no es una acción y su casilla de
## teclado sale apagada, con «RATÓN».

## Lo que tiene que inclinarse un stick o apretarse un gatillo para contar como la entrada nueva.
const UMBRAL_EJE := 0.6
## Alto de la lista de acciones; lo que no quepa se desplaza. El marco del panel se lleva 269 px
## de los 700 y el resto de la página otros 215 (medido), así que caben unas seis filas a la vista.
const ALTO_FILAS := 200.0
## Ancho de cada casilla de tecla o botón.
const ANCHO_CASILLA := 170.0

var _actual := ""
## La casilla que espera su entrada: {accion, columna}. Vacío si no espera nada.
var _espera := {}
var _pestanas: HBoxContainer
var _filas: GridContainer
var _aviso: Label


func _ready() -> void:
	_pestanas = HBoxContainer.new()
	_pestanas.name = "Pestanas"
	add_child(_pestanas)
	var grupo := ButtonGroup.new()
	for s in Controles.secciones():
		if not bool(s.get("configurable", true)) or bool(s.get("oculta", false)):
			continue
		var b := Button.new()
		b.name = "Pestana_" + String(s["id"])
		b.text = String(s["titulo"])
		b.toggle_mode = true
		b.button_group = grupo
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(_mostrar.bind(String(s["id"])))
		_pestanas.add_child(b)
	# Con las mismas columnas que las filas (ancho y separación), para que cada título caiga encima
	# de su columna. Medido en la foto: quedan a 8 px, que no se nota.
	var cabecera := HBoxContainer.new()
	cabecera.add_theme_constant_override("separation", 12)
	for t in ["Acción", "Teclado y ratón", "Mando"]:
		var l := Label.new()
		l.text = t
		if t == "Acción":
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			l.custom_minimum_size.x = ANCHO_CASILLA
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 16)
		l.add_theme_color_override("font_color", EstiloHud.ROJO_CARTA)
		cabecera.add_child(l)
	add_child(cabecera)
	# Desplazable: «a pie» tiene 11 acciones y la página medía 932 px, más que una ventana de 720.
	# Sigue al foco, así que con el mando se baja solo al recorrer las filas.
	var desplazable := ScrollContainer.new()
	desplazable.custom_minimum_size.y = ALTO_FILAS
	desplazable.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	desplazable.follow_focus = true
	add_child(desplazable)
	_filas = GridContainer.new()
	_filas.name = "Filas"
	_filas.columns = 3
	_filas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filas.add_theme_constant_override("h_separation", 12)
	_filas.add_theme_constant_override("v_separation", 3)
	desplazable.add_child(_filas)
	_aviso = Label.new()
	_aviso.name = "Aviso"
	_aviso.add_theme_font_size_override("font_size", 15)
	_aviso.add_theme_color_override("font_color", EstiloHud.TINTA_SUAVE)
	add_child(_aviso)
	var pie := HBoxContainer.new()
	add_child(pie)
	for par in [["RestablecerSeccion", "Restablecer sección"], ["RestablecerTodo", "Restablecer todo"]]:
		var b := Button.new()
		b.name = par[0]
		b.text = par[1]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 16)
		pie.add_child(b)
	(pie.get_node("RestablecerSeccion") as Button).pressed.connect(func():
		Controles.restablecer_seccion(_actual)
		_aviso.text = "Sección a los controles de fábrica."
		_mostrar(_actual))
	(pie.get_node("RestablecerTodo") as Button).pressed.connect(func():
		Controles.restablecer()
		_aviso.text = "Todos los controles a los de fábrica."
		_mostrar(_actual))
	var primera := _pestanas.get_child(0) as Button
	primera.button_pressed = true
	_mostrar(primera.name.trim_prefix("Pestana_"))


## Lo que tiene que llevarse el foco al abrir la página: la pestaña que se ve.
func primer_foco() -> Control:
	for b in _pestanas.get_children():
		if (b as Button).button_pressed:
			return b
	return _pestanas.get_child(0)


func esperando() -> bool:
	return not _espera.is_empty()


func _mostrar(id: String) -> void:
	_actual = id
	_espera = {}
	for n in _filas.get_children():
		_filas.remove_child(n)
		n.queue_free()
	for s in Controles.secciones():
		if s["id"] != id:
			continue
		for a in s["acciones"]:
			var accion := StringName(a["accion"])
			var l := Label.new()
			l.text = String(a["titulo"])
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.add_theme_font_size_override("font_size", 16)
			l.add_theme_color_override("font_color", EstiloHud.TINTA_SUAVE)
			_filas.add_child(l)
			for columna in ["teclado", "mando"]:
				var b := Button.new()
				b.name = ("Teclado_" if columna == "teclado" else "Mando_") + String(accion)
				b.text = Controles.texto_columna(accion, columna)
				b.custom_minimum_size.x = ANCHO_CASILLA
				b.add_theme_font_size_override("font_size", 16)
				b.disabled = columna == "teclado" and bool(a.get("solo_mando", false))
				b.pressed.connect(_esperar.bind(accion, columna, b))
				_filas.add_child(b)


func _esperar(accion: StringName, columna: String, boton: Button) -> void:
	_espera = {"accion": accion, "columna": columna}
	boton.text = "…"
	_aviso.text = ("Pulsa la tecla o el botón del ratón nuevo. Esc cancela." if columna == "teclado"
		else "Pulsa el botón nuevo del mando, o mueve un stick o un gatillo. Esc o Start cancelan.")


## Mientras espera se queda con TODA la entrada, para que la tecla nueva no mueva el foco, cierre la
## página ni llegue al juego.
func _input(e: InputEvent) -> void:
	if _espera.is_empty() or not is_visible_in_tree():
		return
	var pulsada: bool = (e is InputEventKey and e.pressed and not e.echo) \
		or (e is InputEventMouseButton and e.pressed) \
		or (e is InputEventJoypadButton and e.pressed) \
		or (e is InputEventJoypadMotion and absf(e.axis_value) >= UMBRAL_EJE)
	if not (e is InputEventMouseMotion):
		get_viewport().set_input_as_handled()
	if not pulsada:
		return
	var accion: StringName = _espera["accion"]
	var columna: String = _espera["columna"]
	if (e is InputEventKey and e.physical_keycode == KEY_ESCAPE) \
			or (e is InputEventJoypadButton and e.button_index == JOY_BUTTON_START):
		_aviso.text = "Sin cambios."
		_volver_a(accion, columna)
		return
	if Controles.columna_de(e) != columna:
		return
	var otra := Controles.asignar(accion, columna, e)
	if otra == "no":
		_aviso.text = "Esa entrada no se puede usar aquí."
	elif otra != "":
		_aviso.text = "Intercambiada con «%s»." % _titulo(StringName(otra))
	else:
		_aviso.text = ""
	_volver_a(accion, columna)


## Rehace las filas con lo nuevo y devuelve el foco a la casilla que se cambió. Diferido, para que
## la misma pulsación no llegue a la casilla recién enfocada.
func _volver_a(accion: StringName, columna: String) -> void:
	_espera = {}
	_mostrar(_actual)
	var nombre := ("Teclado_" if columna == "teclado" else "Mando_") + String(accion)
	var b := _filas.get_node_or_null(NodePath(nombre)) as Control
	if b != null:
		b.grab_focus.call_deferred()


func _titulo(accion: StringName) -> String:
	for s in Controles.secciones():
		for a in s["acciones"]:
			if StringName(a["accion"]) == accion:
				return String(a["titulo"])
	return String(accion)
