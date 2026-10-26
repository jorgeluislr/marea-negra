extends CanvasLayer
## La partida en curso (autoload "Partida"): abre las escenas del menú y pone el menú de pausa.
##
## **Esc pausa** en cualquier escena que no sea el menú principal y abre Continuar, Ajustes, Menú
## principal y Salir; Esc otra vez, o Continuar, sigue. Los ajustes son los mismos del menú
## principal (`menu_ajustes.tscn`) y valen en vivo; Esc dentro de ellos vuelve a la pausa.
## El ratón se suelta al pausar y vuelve como estaba.
##
## **Los autoloads sobreviven al cambio de escena**, y varias escenas los tocan: la tormenta sube
## el viento a 1,9 y puede dejar el tiempo congelado, la travesía cambia `time_scale` y los Hz de la
## física, el origen flotante acumula desplazamiento y el clima pone el viento de la fecha. Sin
## deshacerlo, navegar después de la tormenta saldría con temporal. Por eso `abrir()` repone antes
## de cada escena lo que traían de fábrica `Viento`, `Oleaje`, `Horizonte` y `Origen` (lo que tenían
## al arrancar, `_fabrica`), y guarda el calendario si la partida lo llevaba.
##
## **La pantalla de carga** tapa el cambio con una imagen AL AZAR de `CARPETA_CARGA` (para añadir
## una, basta con dejarla ahí; el arranque del juego usa una fija, `application/boot_splash/image`,
## porque Godot la enseña antes de que corra ningún script). La
## escena se lee en otro hilo con su barra de progreso, y la pantalla se queda hasta que la escena
## nueva da `ASENTADA` fotogramas seguidos por debajo de 1/30 s (con tope `TOPE_ASIENTO`): los
## primeros fotogramas de un mundo compilan sombreadores y montan telas, y dan tirones que se ven.
##
## Con `cambiar_escena` a false solo AVISA (`escena_pedida`) y `precargar` entrega la escena
## (`cargada`) sin cambiarla: es lo que usan las pruebas.
##
## **Partidas de «Navegar el Caribe»** (25-10-2026): `nueva_partida()`, `cargar(ranura)` y
## `guardar(ranura)`. Al abrir ese mundo le cuelga un `Guardado`, que repone la partida cargada y
## autoguarda. En la pausa de ese mundo salen además «Guardar partida» y «Cargar partida»
## (`MenuPartidas`); F6 guarda rápido y F9 carga el guardado rápido. Salir al menú o del juego
## autoguarda. El formato y lo que se guarda, en `PartidaGuardada`.

signal escena_pedida(ruta: String)
signal cargada(escena: PackedScene)

const MENU := "res://scenes/ui/menu_principal.tscn"
const AJUSTES := "res://scenes/ui/menu_ajustes.tscn"
const CARPETA_CARGA := "res://assets/textures/ui/carga/"
const ASENTADA := 10
const TOPE_ASIENTO := 40.0
## Lo que se ve donde no llega la imagen: el azul del mar de abajo. Es también el `bg_color` del
## arranque (`application/boot_splash/bg_color`), para que las dos pantallas sean la misma.
const COLOR_CARGA := Color(0.04, 0.08, 0.11)
const RESTAURAR := [^"/root/Viento", ^"/root/Oleaje", ^"/root/Horizonte", ^"/root/Origen"]
## «Navegar el Caribe»: el único mundo que se guarda.
const NAVEGAR := "res://scenes/world/main_world.tscn"
## El guardado rápido y su carga son las acciones `general_guardar` y `general_cargar` (F6 y F9),
## de `Controles`.
const AVISO_SEGUNDOS := 2.5

var cambiar_escena := true
## Si ya se vio la intro del menú en esta sesión: al volver de una partida no se repite.
var intro_vista := false

var _panel: Control
var _caja: Control
var _ajustes: Control
var _raton_antes := Input.MOUSE_MODE_VISIBLE
## Por autoload, sus variables exportadas tal como estaban al arrancar.
var _fabrica := {}
var _hz_fisica := 60
var _carga: Control
var _progreso: ProgressBar
var _rotulo: Label
var _imagen: TextureRect
var _lados: TextureRect
## La escena que se está leyendo, o "" si no se lee ninguna.
var _leyendo := ""
## Mientras la escena nueva se asienta: fotogramas buenos seguidos, segundos y reloj del anterior.
var _asentando := false
var _buenos := 0
var _asiento := 0.0
var _usec := 0
## La partida que el próximo «Navegar el Caribe» tiene que reponer ({} = nueva).
var _pendiente := {}
## Su barco, para el gestor de barcos del mundo que se abre (`tomar_barco_pedido`).
var _barco_pedido := {}
var _partidas: MenuPartidas
var _aviso: Label
var _tween_aviso: Tween


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().scene_changed.connect(_al_cambiar_escena)
	# La escena con la que arranca el juego no avisa con `scene_changed`.
	_al_cambiar_escena.call_deferred()
	_hz_fisica = Engine.physics_ticks_per_second
	for ruta in RESTAURAR:
		var n := get_node_or_null(ruta)
		if n == null:
			continue
		var valores := {}
		for p in n.get_property_list():
			if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and p["usage"] & PROPERTY_USAGE_STORAGE:
				valores[p["name"]] = n.get(p["name"])
		_fabrica[ruta] = valores
	_montar_panel()
	_montar_carga()
	_montar_aviso()


func _unhandled_input(evento: InputEvent) -> void:
	if en_navegar() and not _panel.visible and not cargando():
		if Controles.pulsado(evento, &"general_guardar"):
			guardar("rapida")
			get_viewport().set_input_as_handled()
			return
		if Controles.pulsado(evento, &"general_cargar"):
			cargar("rapida")
			get_viewport().set_input_as_handled()
			return
	# Esc o Start abren y cierran la pausa; con ella abierta, volver (B en el mando) también
	# reanuda. Los submenús se cierran solos con su propio volver antes de llegar aquí.
	var pausa := Controles.pulsado(evento, &"pausa")
	var volver := _panel.visible and _caja.visible and evento.is_action_pressed(&"ui_cancel")
	if not pausa and not volver:
		return
	var escena := get_tree().current_scene
	if escena != null and escena.scene_file_path == MENU:
		return
	pausar(not _panel.visible)
	get_viewport().set_input_as_handled()


## Si la escena que se juega es «Navegar el Caribe».
func en_navegar() -> bool:
	var escena := get_tree().current_scene
	return escena != null and escena.scene_file_path == NAVEGAR


## Si la pantalla de carga está puesta: leyendo la escena o esperando a que se asiente.
func cargando() -> bool:
	return _carga.visible


# ── Partidas ─────────────────────────────────────────────────────────────────

## Empieza «Navegar el Caribe» de cero: el 1-3-1715 a las 8:00, en el arranque de `Origen`
## (frente a Tortola; el usuario lo dejó así el 25-10-2026 hasta tener la historia).
func nueva_partida() -> void:
	_pendiente = {}
	_barco_pedido = {}
	Origen.saltar_arranque = false
	Calendario.nueva_partida()
	abrir(NAVEGAR)


## Abre «Navegar el Caribe» con la partida de `ranura`. Devuelve false si no hay o no se puede leer.
func cargar(ranura: String) -> bool:
	var d := PartidaGuardada.leer(ranura)
	if d.is_empty():
		avisar("No hay partida en %s" % PartidaGuardada.nombre_ranura(ranura).to_lower())
		return false
	_pendiente = d
	_barco_pedido = d.get("barco", {})
	Origen.saltar_arranque = true
	Calendario.instante = float(d.get("calendario", Calendario.instante))
	abrir(NAVEGAR)
	return true


## El barco de la partida que se está cargando, una sola vez: lo pide el gestor de barcos al
## arrancar para instanciar ese barco con su estado. {} si no se carga ninguna.
func tomar_barco_pedido() -> Dictionary:
	var d := _barco_pedido
	_barco_pedido = {}
	return d


## Guarda la partida en curso en `ranura`. Solo en «Navegar el Caribe».
func guardar(ranura: String) -> bool:
	var g := _guardado()
	if g == null or not g.puede_guardar(true):
		avisar("Ahora no se puede guardar")
		return false
	var ok := g.guardar(ranura)
	avisar(("Partida guardada: %s" % PartidaGuardada.nombre_ranura(ranura).to_lower()) if ok
		else "No se pudo guardar la partida")
	return ok


## Un rótulo breve arriba, en el centro.
func avisar(texto: String) -> void:
	_aviso.text = texto
	_aviso.modulate.a = 1.0
	_aviso.show()
	if _tween_aviso != null:
		_tween_aviso.kill()
	_tween_aviso = create_tween()
	_tween_aviso.tween_interval(AVISO_SEGUNDOS)
	_tween_aviso.tween_property(_aviso, "modulate:a", 0.0, 0.5)
	_tween_aviso.tween_callback(_aviso.hide)


func _guardado() -> Guardado:
	if not en_navegar():
		return null
	return get_tree().get_first_node_in_group(Guardado.GRUPO) as Guardado


## Al salir de «Navegar el Caribe» (al menú, a otra partida o del juego), si se puede.
func _autoguardar() -> void:
	var g := _guardado()
	if g != null and g.puede_guardar():
		g.guardar("auto")


## Cuelga el `Guardado` de «Navegar el Caribe» cuando ese mundo es la escena que se juega.
func _al_cambiar_escena() -> void:
	var esc := get_tree().current_scene
	if esc == null or esc.scene_file_path != NAVEGAR or esc.get_node_or_null(^"Guardado") != null:
		return
	var g := Guardado.new()
	g.name = "Guardado"
	g.datos = _pendiente
	_pendiente = {}
	esc.add_child(g)


func en_pausa() -> bool:
	return _panel.visible


func pausar(si: bool) -> void:
	if si == _panel.visible:
		return
	_ajustes.hide()
	_partidas.hide()
	_caja.show()
	for b in ["Guardar", "Cargar"]:
		(_caja.find_child(b, true, false) as Control).visible = en_navegar()
	if si:
		_raton_antes = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = _raton_antes
	_panel.visible = si
	get_tree().paused = si
	if si:
		(_panel.find_child("Continuar", true, false) as Button).grab_focus()


## Va a una escena desde el menú o desde la pausa, con los autoloads como al arrancar.
func abrir(ruta: String) -> void:
	_autoguardar()
	escena_pedida.emit(ruta)
	_panel.visible = false
	get_tree().paused = false
	if cambiar_escena:
		precargar(ruta)


## Las imágenes de carga que hay en `CARPETA_CARGA`.
func pantallas() -> Array:
	var hay := []
	for f in ResourceLoader.list_directory(CARPETA_CARGA):
		if f.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp"]:
			hay.append(CARPETA_CARGA + f)
	hay.sort()
	return hay


## Enseña la pantalla de carga y lee la escena en otro hilo; al tenerla, la abre (o solo la
## entrega por `cargada` si `cambiar_escena` es false).
func precargar(ruta: String) -> void:
	_progreso.value = 0.0
	_rotulo.text = "Cargando…"
	var hay := pantallas()
	if not hay.is_empty():
		var t := load(hay.pick_random()) as Texture2D
		_imagen.texture = t
		_lados.texture = t
	_carga.show()
	_asentando = false
	if ResourceLoader.load_threaded_request(ruta) != OK:
		push_error("Partida: no se puede leer %s" % ruta)
		_carga.hide()
		return
	_leyendo = ruta


func _process(_delta: float) -> void:
	if _leyendo != "":
		_seguir_lectura()
	elif _asentando:
		_seguir_asiento()


func _seguir_lectura() -> void:
	var avance := []
	var estado := ResourceLoader.load_threaded_get_status(_leyendo, avance)
	if not avance.is_empty():
		_progreso.value = float(avance[0])
	if estado == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	var ruta := _leyendo
	_leyendo = ""
	if estado != ResourceLoader.THREAD_LOAD_LOADED:
		push_error("Partida: falló la lectura de %s (%d)" % [ruta, estado])
		_carga.hide()
		return
	var escena := ResourceLoader.load_threaded_get(ruta) as PackedScene
	_progreso.value = 1.0
	cargada.emit(escena)
	if not cambiar_escena:
		_carga.hide()
		return
	_reponer()
	get_tree().change_scene_to_packed(escena)
	_asentando = true
	_buenos = 0
	_asiento = 0.0
	_usec = Time.get_ticks_usec()


## Reloj de pared y no `delta`: `delta` va escalado por `time_scale` y topado por el motor.
func _seguir_asiento() -> void:
	var ahora := Time.get_ticks_usec()
	var paso := float(ahora - _usec) / 1e6
	_usec = ahora
	_asiento += paso
	_buenos = _buenos + 1 if paso < 1.0 / 30.0 else 0
	var islas := true
	for g in get_tree().get_nodes_in_group("tierra"):
		if g.has_method("al_dia") and not g.al_dia():
			islas = false
	if not islas:
		_rotulo.text = "Cargando las islas…"
	# La partida cargada: las velas que se guardaron arriadas se arrían tras la pantalla.
	for g in get_tree().get_nodes_in_group(Guardado.GRUPO):
		if not g.listo():
			islas = false
	if (_buenos >= ASENTADA and islas) or _asiento >= TOPE_ASIENTO:
		if _asiento >= TOPE_ASIENTO:
			push_warning("Partida: la escena no se asentó en %.0f s; se quita la carga igual." % TOPE_ASIENTO)
		_asentando = false
		_carga.hide()


func _reponer() -> void:
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = _hz_fisica
	for ruta in _fabrica:
		var n := get_node_or_null(ruta)
		var valores: Dictionary = _fabrica[ruta]
		for nombre in valores:
			n.set(nombre, valores[nombre])
	Viento.seguir_calendario = false
	if Calendario.persistente:
		Calendario.guardar()
		Calendario.persistente = false
	Origen.reiniciar()
	Oleaje.asentar()


func _montar_panel() -> void:
	_panel = Control.new()
	_panel.name = "Pausa"
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.theme = TemaMenu.crear()
	_panel.visible = false
	add_child(_panel)
	var velo := ColorRect.new()
	velo.color = Color(0, 0, 0, 0.45)
	velo.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.add_child(velo)
	var centro := CenterContainer.new()
	centro.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.add_child(centro)
	var caja := PanelContainer.new()
	caja.name = "Caja"
	caja.custom_minimum_size = Vector2(440, 0)
	centro.add_child(caja)
	_caja = caja
	_ajustes = (load(AJUSTES) as PackedScene).instantiate()
	_ajustes.hide()
	_ajustes.cerrado.connect(func():
		_caja.show()
		(_caja.find_child("Ajustes", true, false) as Button).grab_focus())
	centro.add_child(_ajustes)
	_partidas = MenuPartidas.new()
	_partidas.name = "MenuPartidas"
	_partidas.hide()
	_partidas.cerrado.connect(func():
		_caja.show()
		(_caja.find_child("Guardar", true, false) as Button).grab_focus())
	_partidas.guardado_pedido.connect(func(r: String):
		var ok := guardar(r)
		_partidas.avisar("Guardada en %s" % PartidaGuardada.nombre_ranura(r).to_lower() if ok
			else "No se pudo guardar"))
	_partidas.carga_pedida.connect(func(r: String): cargar(r))
	centro.add_child(_partidas)
	var lista := VBoxContainer.new()
	lista.add_theme_constant_override("separation", 6)
	caja.add_child(lista)
	var rotulo := Label.new()
	rotulo.text = "En pausa"
	rotulo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rotulo.add_theme_font_size_override("font_size", 30)
	lista.add_child(rotulo)
	lista.add_child(HSeparator.new())
	for b in [["Continuar", "Continuar", pausar.bind(false)],
			["Guardar", "Guardar partida", _abrir_partidas.bind("guardar")],
			["Cargar", "Cargar partida", _abrir_partidas.bind("cargar")],
			["Ajustes", "Ajustes", _abrir_ajustes],
			["MenuPrincipal", "Menú principal", abrir.bind(MENU)],
			["Salir", "Salir del juego", _salir]]:
		var boton := Button.new()
		boton.name = b[0]
		boton.text = b[1]
		boton.pressed.connect(b[2])
		lista.add_child(boton)


## La imagen entera, sin recortar, y donde no llegue —una pantalla que no sea 16:9— la misma
## ampliada, desenfocada y oscurecida en vez de franjas lisas. Abajo, el rótulo y la barra sobre
## el mar.
func _montar_carga() -> void:
	_carga = Control.new()
	_carga.name = "PantallaCarga"
	_carga.set_anchors_preset(Control.PRESET_FULL_RECT)
	_carga.theme = TemaMenu.crear()
	_carga.mouse_filter = Control.MOUSE_FILTER_STOP
	_carga.visible = false
	add_child(_carga)
	var liso := ColorRect.new()
	liso.color = COLOR_CARGA
	liso.set_anchors_preset(Control.PRESET_FULL_RECT)
	_carga.add_child(liso)
	_lados = TextureRect.new()
	_lados.name = "Lados"
	_lados.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_lados.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_lados.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lados.modulate = Color(0.45, 0.45, 0.45)
	_lados.material = ShaderMaterial.new()
	(_lados.material as ShaderMaterial).shader = _desenfoque()
	_carga.add_child(_lados)
	_imagen = TextureRect.new()
	_imagen.name = "Imagen"
	_imagen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_imagen.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_imagen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_carga.add_child(_imagen)
	var pie := VBoxContainer.new()
	pie.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	pie.offset_left = -300
	pie.offset_right = 300
	pie.offset_top = -120
	pie.offset_bottom = -48
	pie.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pie.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_carga.add_child(pie)
	var rotulo := Label.new()
	rotulo.name = "Rotulo"
	_rotulo = rotulo
	rotulo.text = "Cargando…"
	rotulo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rotulo.add_theme_color_override("font_color", EstiloHud.PERGAMINO)
	rotulo.add_theme_color_override("font_outline_color", EstiloHud.TINTA)
	rotulo.add_theme_constant_override("outline_size", 6)
	pie.add_child(rotulo)
	_progreso = ProgressBar.new()
	_progreso.name = "Progreso"
	_progreso.max_value = 1.0
	_progreso.show_percentage = false
	_progreso.custom_minimum_size = Vector2(0, 14)
	_progreso.add_theme_stylebox_override("background",
		TemaMenu.caja(Color(EstiloHud.TINTA, 0.7), EstiloHud.LATON, 2, 0))
	_progreso.add_theme_stylebox_override("fill",
		TemaMenu.caja(EstiloHud.LATON, EstiloHud.LATON, 0, 0))
	pie.add_child(_progreso)


static func _desenfoque() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
void fragment() {
	vec4 suma = vec4(0.0);
	for (int i = -3; i <= 3; i++)
		for (int j = -3; j <= 3; j++)
			suma += texture(TEXTURE, UV + vec2(float(i), float(j)) * 0.006);
	COLOR = suma / 49.0 * COLOR;
}
"""
	return sh


func _abrir_ajustes() -> void:
	_caja.hide()
	_ajustes.call("abrir")


func _abrir_partidas(cara: String) -> void:
	_caja.hide()
	_partidas.abrir(cara)


func _montar_aviso() -> void:
	_aviso = Label.new()
	_aviso.name = "Aviso"
	_aviso.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_aviso.offset_left = -400
	_aviso.offset_right = 400
	_aviso.offset_top = 40
	_aviso.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_aviso.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_aviso.add_theme_font_override("font", EstiloHud.letra())
	_aviso.add_theme_font_size_override("font_size", 26)
	_aviso.add_theme_color_override("font_color", EstiloHud.PERGAMINO)
	_aviso.add_theme_color_override("font_outline_color", EstiloHud.TINTA)
	_aviso.add_theme_constant_override("outline_size", 6)
	_aviso.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aviso.hide()
	add_child(_aviso)


func _salir() -> void:
	_autoguardar()
	get_tree().quit()
