extends PanelContainer
## Menú de ajustes: lo abren el menú principal y el de pausa (`Partida`), los dos con esta misma
## escena (`scenes/ui/menu_ajustes.tscn`).
##
## Cada mando escribe en `Ajustes` con su `set_*`, que lo guarda en `user://ajustes.cfg` y avisa por
## su señal a quien lo use: la música sube o baja en vivo y el capitán lee la dificultad en cada
## decisión, así que cambiarla en pausa vale para la batalla en curso.
##
## **Para añadir un ajuste:** su variable, su `set_*` y su clave en `Ajustes.guardar()`/`cargar()`;
## aquí, un rótulo y el mando en la sección que le toque de la escena, y en `_ready` conectarlo a su
## `set_*`; en `refrescar()`, leerlo. Las pruebas están en `tests/menu_test.gd`.
##
## **Gráficos**: los cuatro botones de perfil (`Ajustes.set_perfil`) y, debajo, las opciones sueltas
## (`Ajustes.set_grafico`, más el tope de fps y el vsync, que no son del perfil). Una lista nueva va en
## `LISTAS` con sus valores y sus textos, y su fila en la rejilla `OpcionesGraficas` de la escena.
##
## **Por secciones** (25-10-2026, a petición del usuario): al abrir se ve una LISTA (Juego, Sonido,
## Pantalla, Gráficos, Controles) y cada botón abre su página. Volver o Esc vuelven de la página a la
## lista, y de la lista cierran el menú y emiten `cerrado`; quien lo abrió vuelve a lo suyo. Una
## sección nueva es un botón `Ir<Nombre>` en `Secciones`, una página `Pagina<Nombre>` en `Paginas` y
## su fila en `PAGINAS`. La página Controles es `MenuControles`, que se monta sola.

signal cerrado

## Botón de cada nivel de `Ajustes.DIFICULTADES`.
const BOTON_DIFICULTAD := {"facil": "Facil", "normal": "Normal", "dificil": "Dificil"}

## Botón de cada perfil de `Ajustes.PERFILES`.
const BOTON_PERFIL := {"bajo": "PerfilBajo", "medio": "PerfilMedio", "alto": "PerfilAlto", "ultra": "PerfilUltra"}
## Cada lista de la rejilla: [opción de `Ajustes`, valores, textos].
const LISTAS := {
	"TopeFps": ["tope_fps", [30, 60, 90, 120, 144, 0], ["30", "60", "90", "120", "144", "Sin tope"]],
	"Escala3D": ["escala_3d", [1.0, 0.77, 0.67, 0.59, 0.5],
		["100 %", "77 % (FSR)", "67 % (FSR)", "59 % (FSR)", "50 % (FSR)"]],
	"Suavizado": ["suavizado", ["no", "fxaa", "smaa", "taa", "msaa2", "msaa4"],
		["Sin suavizado", "FXAA", "SMAA", "TAA", "MSAA 2x", "MSAA 4x"]],
	"Sombras": ["sombras", ["baja", "media", "alta", "ultra"], ["Baja", "Media", "Alta", "Ultra"]],
	"Vegetacion": ["vegetacion", ["baja", "media", "alta", "ultra"], ["Baja", "Media", "Alta", "Ultra"]],
	"Agua": ["mar", ["baja", "media", "alta"], ["Baja", "Media", "Alta"]],
	"Nubes": ["nubes", ["baja", "media", "alta"], ["Baja", "Media", "Alta"]],
}
## Cada casilla: su opción de `Ajustes`.
const CASILLAS := {"Vsync": "vsync", "Reflejos": "reflejos", "Oclusion": "oclusion",
	"AjusteAutomatico": "ajuste_automatico"}

## Cada página: su título y el control que se lleva el foco al entrar ("" = el que diga la página).
const PAGINAS := {
	"Juego": ["Juego", ""],
	"Sonido": ["Sonido", "Volumen"],
	"Pantalla": ["Pantalla", "TopeFps"],
	"Graficos": ["Gráficos", ""],
	"Controles": ["Controles", ""],
}

@onready var _volumen: HSlider = %Volumen
## La página abierta, o "" con la lista a la vista.
var _pagina := ""


func _ready() -> void:
	theme = TemaMenu.crear()
	for l in [%Seccion1, %Seccion2, %Seccion3, %Seccion4]:
		(l as Label).add_theme_font_size_override("font_size", 18)
		(l as Label).add_theme_color_override("font_color", EstiloHud.ROJO_CARTA)
	for l in [%RotuloDificultad, %RotuloMusica]:
		(l as Label).add_theme_color_override("font_color", EstiloHud.TINTA_SUAVE)
		(l as Label).add_theme_font_size_override("font_size", 18)
	%Rotulo.add_theme_font_size_override("font_size", 30)
	var grupo := ButtonGroup.new()
	for nivel in BOTON_DIFICULTAD:
		var b := find_child(BOTON_DIFICULTAD[nivel]) as Button
		b.toggle_mode = true
		b.button_group = grupo
		b.pressed.connect(Ajustes.set_dificultad.bind(nivel))
	_volumen.value_changed.connect(Ajustes.set_volumen_musica)
	_montar_graficos()
	for p in PAGINAS:
		(find_child("Ir" + p) as Button).pressed.connect(_ir.bind(p))
	# Los rótulos de sección sobran: el título del panel ya dice dónde se está.
	for l in [%Seccion1, %Seccion2, %Seccion3, %Seccion4]:
		(l as Label).hide()
	%Volver.pressed.connect(_volver)
	visibility_changed.connect(func():
		if visible:
			refrescar())
	refrescar()


## Pone cada mando en el valor que tiene ahora `Ajustes`, sin escribir nada.
func refrescar() -> void:
	for nivel in BOTON_DIFICULTAD:
		(find_child(BOTON_DIFICULTAD[nivel]) as Button).set_pressed_no_signal(Ajustes.dificultad == nivel)
	_volumen.set_value_no_signal(Ajustes.volumen_musica)
	for p in BOTON_PERFIL:
		(find_child(BOTON_PERFIL[p]) as Button).set_pressed_no_signal(Ajustes.perfil == p)
	%PerfilActual.text = "Perfil: " + ("Personalizado" if Ajustes.perfil == "personalizado" else Ajustes.perfil.capitalize())
	for nombre in LISTAS:
		var valores: Array = LISTAS[nombre][1]
		var v = Ajustes.get(LISTAS[nombre][0])
		# El más cercano: una escala guardada a mano puede no estar en la lista.
		var mejor := 0
		var menor := INF
		for i in valores.size():
			var d := absf(float(valores[i]) - float(v)) if v is float else (0.0 if valores[i] == v else 1.0)
			if d < menor:
				menor = d
				mejor = i
		(find_child(nombre) as OptionButton).select(mejor)
	for nombre in CASILLAS:
		(find_child(nombre) as CheckButton).set_pressed_no_signal(bool(Ajustes.get(CASILLAS[nombre])))


func _montar_graficos() -> void:
	(find_child("RotuloOclusion") as Label).tooltip_text = "SSAO y SSIL: sombras de contacto y rebote de luz."
	var grupo := ButtonGroup.new()
	for p in BOTON_PERFIL:
		var b := find_child(BOTON_PERFIL[p]) as Button
		b.toggle_mode = true
		b.button_group = grupo
		b.pressed.connect(Ajustes.set_perfil.bind(p))
	for nombre in LISTAS:
		var ob := find_child(nombre) as OptionButton
		for t in LISTAS[nombre][2]:
			ob.add_item(t)
		ob.item_selected.connect(_al_elegir.bind(nombre))
	for nombre in CASILLAS:
		var cb := find_child(nombre) as CheckButton
		# Plana: con el estilo de botón pulsado del tema, la casilla marcada salía como una barra marrón.
		cb.flat = true
		cb.toggled.connect(_al_marcar.bind(nombre))
	# Letra más pequeña en las filas de opciones: a 22 el panel no cabía en una ventana de 720 px.
	for c in %OpcionesGraficas.get_children() + %OpcionesPantalla.get_children():
		(c as Control).add_theme_font_size_override("font_size", 16)
		if c is Label:
			(c as Label).add_theme_color_override("font_color", EstiloHud.TINTA_SUAVE)
	%PerfilActual.add_theme_font_size_override("font_size", 16)
	%PerfilActual.add_theme_color_override("font_color", EstiloHud.TINTA_SUAVE)
	# Lo que cambie otro (el ajuste a la marcha, otro menú abierto) se ve aquí.
	Ajustes.graficos_cambiados.connect(func():
		if visible:
			refrescar())


func _al_elegir(i: int, nombre: String) -> void:
	var opcion: String = LISTAS[nombre][0]
	var v = LISTAS[nombre][1][i]
	if opcion == "tope_fps":
		Ajustes.set_tope_fps(v)
	else:
		Ajustes.set_grafico(opcion, v)


func _al_marcar(si: bool, nombre: String) -> void:
	if nombre == "Vsync":
		Ajustes.set_vsync(si)
	else:
		Ajustes.set_grafico(CASILLAS[nombre], si)


## Abre el menú en la lista, o directamente en una página (`"Graficos"`, `"Controles"`…).
func abrir(pagina := "") -> void:
	show()
	if pagina == "":
		_a_la_lista()
	else:
		_ir(pagina)


func _ir(pagina: String) -> void:
	_pagina = pagina
	%Secciones.hide()
	for p in PAGINAS:
		(find_child("Pagina" + p) as Control).visible = p == pagina
	%Rotulo.text = "Ajustes · %s" % PAGINAS[pagina][0]
	_foco_de(pagina).grab_focus()


func _foco_de(pagina: String) -> Control:
	match pagina:
		"Juego":
			return find_child(BOTON_DIFICULTAD[Ajustes.dificultad]) as Control
		"Graficos":
			return find_child(BOTON_PERFIL.get(Ajustes.perfil, "PerfilAlto")) as Control
		"Controles":
			return (find_child("PaginaControles") as MenuControles).primer_foco()
	return find_child(PAGINAS[pagina][1]) as Control


## Vuelve a la lista, con el foco en la sección de la que se viene.
func _a_la_lista() -> void:
	var desde := _pagina
	_pagina = ""
	for p in PAGINAS:
		(find_child("Pagina" + p) as Control).hide()
	%Secciones.show()
	%Rotulo.text = "Ajustes"
	(find_child("Ir" + (desde if desde != "" else "Juego")) as Button).grab_focus()


## Volver: de una página a la lista, y de la lista fuera.
func _volver() -> void:
	if _pagina != "":
		_a_la_lista()
	else:
		cerrar()


func cerrar() -> void:
	hide()
	cerrado.emit()


func _unhandled_input(evento: InputEvent) -> void:
	# Volver: Esc en el teclado, B (○) en el mando.
	if visible and evento.is_action_pressed(&"ui_cancel"):
		_volver()
		get_viewport().set_input_as_handled()
