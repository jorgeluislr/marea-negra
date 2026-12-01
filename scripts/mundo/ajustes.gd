extends Node
## Ajustes globales del juego (autoload "Ajustes"): VOLUMEN DE LA MÚSICA (0.0–1.0), DIFICULTAD del
## capitán de IA y GRÁFICOS. Los elige el menú de ajustes (`scenes/ui/menu_ajustes.tscn`) con los
## `set_*`, y todo lo que escuche las señales se actualiza en vivo.
##
## Se guardan en `ruta` (un `ConfigFile` en `user://`) cada vez que cambian por un `set_*`, y se
## leen al arrancar. Las pruebas cambian `ruta` antes de tocar nada, para no pisar los del jugador.
##
## **Gráficos.** Un PERFIL (bajo, medio, alto, ultra) pone de golpe las opciones de `PERFIL`; tocar
## una suelta con `set_grafico` lo deja en «personalizado» (o en el perfil con el que vuelva a casar).
## El tope de fps y el vsync no son del perfil: van aparte. Los costes de cada opción se midieron con
## `tools/coste_graficos.tscn` (memoria ajustes-graficos).
##
## Quién aplica qué: lo GLOBAL lo aplica aquí `aplicar_graficos()` —tope, vsync, resolución 3D y
## suavizado de la ventana, tamaño y filtro del mapa de sombras— y también la luz del sol y el entorno
## de cada escena, que no tienen script (al entrar en el árbol y en cada cambio). Lo de cada SISTEMA
## lo lee él mismo de aquí y escucha `graficos_cambiados`: la vegetación (`GestorTierra`, con
## `parametros_vegetacion()`) y el mar (`mar.gd`, con `parametros_mar()`). Nadie guarda copia propia.
##
## La física (telas y casco) NO es un ajuste gráfico: va a 60 Hz con sus iteraciones medidas y
## bajarla rompe las velas (memorias tela-anclas-y-60hz y navegacion-rapida).

signal volumen_musica_cambiado(valor: float)
signal dificultad_cambiada(nivel: String)
## Cambió cualquier opción gráfica (o el perfil). Los sistemas releen lo suyo.
signal graficos_cambiados
## El ajuste a la marcha bajó el perfil porque la tarjeta iba justa.
signal perfil_rebajado(antes: String, despues: String)

## Los niveles de dificultad, de más fácil a más difícil. Lo que cambia cada uno vive en
## `CapitanIA.NIVELES`, que es quien lo usa; aquí solo se elige.
const DIFICULTADES := ["facil", "normal", "dificil"]

const PERFILES := ["bajo", "medio", "alto", "ultra"]
## Lo que pone cada perfil. Medido en el bosque de Tortola (RTX 4060, 1080p): ver la memoria.
const PERFIL := {
	"bajo": {"escala_3d": 0.67, "suavizado": "fxaa", "sombras": "baja", "vegetacion": "baja", "mar": "baja",
		"nubes": "baja", "reflejos": false, "oclusion": false},
	"medio": {"escala_3d": 0.77, "suavizado": "fxaa", "sombras": "media", "vegetacion": "media", "mar": "media",
		"nubes": "media", "reflejos": false, "oclusion": false},
	"alto": {"escala_3d": 1.0, "suavizado": "smaa", "sombras": "alta", "vegetacion": "alta", "mar": "alta",
		"nubes": "alta", "reflejos": true, "oclusion": false},
	"ultra": {"escala_3d": 1.0, "suavizado": "taa", "sombras": "ultra", "vegetacion": "ultra", "mar": "alta",
		"nubes": "alta", "reflejos": true, "oclusion": true},
}
## Valores admitidos de cada opción suelta (las que no son bool ni número).
const NIVELES := ["baja", "media", "alta", "ultra"]
const NIVELES_MAR := ["baja", "media", "alta"]
const SUAVIZADOS := ["no", "fxaa", "smaa", "taa", "msaa2", "msaa4"]
## Escalas de la imagen 3D (las de FSR: calidad ultra, calidad, equilibrado, rendimiento).
const ESCALAS := [1.0, 0.77, 0.67, 0.59, 0.5]
## 0 = sin tope.
const TOPES := [30, 60, 90, 120, 144, 0]

## Mapa de sombras del sol por nivel: lado del atlas, cascadas y filtro. En el bosque, el atlas de
## 4096 a 1024 ahorra 2,4 ms y una cascada en vez de cuatro 2,2; el de 8192 costaba +5,3 (descartado).
const SOMBRAS := {
	"baja": {"atlas": 1024, "cascadas": 1, "filtro": RenderingServer.SHADOW_QUALITY_HARD},
	"media": {"atlas": 2048, "cascadas": 2, "filtro": RenderingServer.SHADOW_QUALITY_SOFT_LOW},
	"alta": {"atlas": 4096, "cascadas": 4, "filtro": RenderingServer.SHADOW_QUALITY_SOFT_LOW},
	"ultra": {"atlas": 4096, "cascadas": 4, "filtro": RenderingServer.SHADOW_QUALITY_SOFT_HIGH},
}
## Hasta dónde da sombra el sol y dónde cortan sus cascadas, en fracción de esa distancia: 30, 54 y 84 m.
const SOL_DISTANCIA := 120.0
const SOL_CORTES := Vector3(0.25, 0.45, 0.7)
## Lo que cambia en `Vegetacion` cada nivel; lo que no está se queda como en su recurso (el nivel
## «alta» es el recurso tal cual). `densidad` es la fracción de plantas que se quedan.
const VEGETACION := {
	"baja": {"densidad": 0.5, "distancia_sombra": 0.0, "distancia_hojas": 0.0, "distancia_cerca": 100.0,
		"distancia_impostor": 1500.0},
	"media": {"densidad": 0.75, "distancia_sombra": 40.0, "distancia_impostor": 2000.0},
	"alta": {},
	"ultra": {"distancia_sombra": 150.0, "distancia_cerca": 250.0},
}
## Lo que cambia en el mar cada nivel; «alta» es el de la escena (512 × 512 con detalle).
const MAR := {
	"baja": {"resolucion": 256, "detalle": false, "transparente": false},
	"media": {"resolucion": 384},
	"alta": {},
}
## Lo que cambia en las nubes del cielo cada nivel: octavas del ruido y si llevan luz propia hacia el sol.
const NUBES := {
	"baja": {"octavas": 3, "sombra": false},
	"media": {"octavas": 4, "sombra": false},
	"alta": {"octavas": 5, "sombra": true},
}
## El ajuste a la marcha: tras CALENTAR segundos en una escena del mundo, mira la GPU durante VENTANA
## segundos y, si la mediana pasa de UMBRAL × el tiempo de una imagen al tope, baja un perfil.
const MARCHA_CALENTAR := 10.0
const MARCHA_VENTANA := 60.0
const MARCHA_UMBRAL := 0.8

@export_range(0.0, 1.0) var volumen_musica := 1.0   # 0 = silencio, 1 = máximo (nivel base)
## Dificultad del capitán de IA: «facil», «normal» o «dificil». Ver `CapitanIA.NIVELES`.
@export_enum("facil", "normal", "dificil") var dificultad := "normal"
## Semilla de la puntería de los capitanes de IA. 0 = una distinta en cada partida; otra cifra hace
## que se repitan los mismos errores, que es lo que necesitan las pruebas y las medidas.
var semilla := 0

## Gráficos: el perfil («bajo»…«ultra» o «personalizado») y sus opciones.
var perfil := "alto"
var escala_3d := 1.0
var suavizado := "smaa"
var sombras := "alta"
var vegetacion := "alta"
var mar := "alta"
var nubes := "alta"
var reflejos := true
var oclusion := false
## Fuera del perfil.
var tope_fps := 60
var vsync := true
var ajuste_automatico := true

var ruta := "user://ajustes.cfg"

var _marcha_t := 0.0
var _marcha_muestras: PackedFloat32Array = []
var _marcha_hecha := false
var _escena_vigilada: Node = null
var _aviso: CanvasLayer
## Tope y vsync con que arrancó el motor, antes de tocarlos: si el proyecto no pone tope (no lo pone),
## un tope al arrancar viene de `--max-fps`/`--fixed-fps`, y un vsync apagado de `--disable-vsync`.
## Hay que mirarlo así: Godot NO deja esos argumentos en `OS.get_cmdline_args()`.
var _tope_de_arranque := Engine.max_fps
var _vsync_de_arranque := DisplayServer.VSYNC_ENABLED


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		_vsync_de_arranque = DisplayServer.window_get_vsync_mode()
	if not cargar():
		set_perfil(perfil_detectado())
	get_tree().node_added.connect(_al_entrar)
	aplicar_graficos()


func set_volumen_musica(v: float) -> void:
	volumen_musica = clampf(v, 0.0, 1.0)
	volumen_musica_cambiado.emit(volumen_musica)
	guardar()


func set_dificultad(nivel: String) -> void:
	if not nivel in DIFICULTADES:
		push_warning("Ajustes: dificultad desconocida «%s»; se queda en «%s»." % [nivel, dificultad])
		return
	dificultad = nivel
	dificultad_cambiada.emit(dificultad)
	guardar()


# ── Gráficos ─────────────────────────────────────────────────────────────────────────────────────

func set_perfil(p: String) -> void:
	if not p in PERFILES:
		push_warning("Ajustes: perfil desconocido «%s»." % p)
		return
	for k in PERFIL[p]:
		set(k, PERFIL[p][k])
	perfil = p
	_graficos_cambiados()


## Una opción gráfica suelta. Deja el perfil en el que case con todas las opciones, o «personalizado».
func set_grafico(nombre: String, valor: Variant) -> void:
	if not _admite(nombre, valor):
		push_warning("Ajustes: «%s» no admite «%s»." % [nombre, valor])
		return
	set(nombre, valor)
	perfil = _perfil_que_casa()
	_graficos_cambiados()


func set_tope_fps(n: int) -> void:
	if not n in TOPES:
		push_warning("Ajustes: tope de fps desconocido «%d»." % n)
		return
	tope_fps = n
	_graficos_cambiados()


func set_vsync(si: bool) -> void:
	vsync = si
	_graficos_cambiados()


## Perfil alto, 60 fps, vsync y sin ajuste a la marcha, SIN guardar: lo que esperan las pruebas y las
## herramientas de medida, sea cual sea el `ajustes.cfg` del jugador.
func de_fabrica() -> void:
	for k in PERFIL["alto"]:
		set(k, PERFIL["alto"][k])
	perfil = "alto"
	tope_fps = 60
	vsync = true
	ajuste_automatico = false
	aplicar_graficos()
	graficos_cambiados.emit()


func parametros_vegetacion() -> Dictionary:
	return VEGETACION.get(vegetacion, {})


func parametros_mar() -> Dictionary:
	return MAR.get(mar, {})


func parametros_nubes() -> Dictionary:
	return NUBES.get(nubes, NUBES["alta"])


func _admite(nombre: String, valor: Variant) -> bool:
	match nombre:
		"sombras", "vegetacion":
			return valor in NIVELES
		"mar", "nubes":
			return valor in NIVELES_MAR
		"suavizado":
			return valor in SUAVIZADOS
		"escala_3d":
			return (valor is float or valor is int) and float(valor) >= 0.25 and float(valor) <= 1.0
		"reflejos", "oclusion", "ajuste_automatico":
			return valor is bool
	return false


func _perfil_que_casa() -> String:
	for p in PERFILES:
		var casa := true
		for k in PERFIL[p]:
			if get(k) != PERFIL[p][k] and not (get(k) is float and is_equal_approx(get(k), PERFIL[p][k])):
				casa = false
				break
		if casa:
			return p
	return "personalizado"


func _graficos_cambiados() -> void:
	aplicar_graficos()
	graficos_cambiados.emit()
	guardar()


## Aplica lo global y la luz y el entorno de lo que haya en el árbol.
func aplicar_graficos() -> void:
	if not is_inside_tree():
		return
	aplicar_tope()
	var vp := get_tree().root
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if escala_3d < 0.999 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = escala_3d
	vp.msaa_3d = {"msaa2": Viewport.MSAA_2X, "msaa4": Viewport.MSAA_4X}.get(suavizado, Viewport.MSAA_DISABLED)
	vp.use_taa = suavizado == "taa"
	vp.screen_space_aa = {"fxaa": Viewport.SCREEN_SPACE_AA_FXAA, "smaa": Viewport.SCREEN_SPACE_AA_SMAA} \
		.get(suavizado, Viewport.SCREEN_SPACE_AA_DISABLED)
	var s: Dictionary = SOMBRAS[sombras]
	RenderingServer.directional_shadow_atlas_set_size(s["atlas"], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(s["filtro"])
	for n in vp.find_children("*", "DirectionalLight3D", true, false):
		_aplicar_a_luz(n)
	for n in vp.find_children("*", "WorldEnvironment", true, false):
		_aplicar_a_entorno(n)


## Tope de fps y vsync, salvo que los fije la línea de órdenes: así miden las herramientas y corre la
## batería (`--max-fps 60`), y el ajuste del jugador no se lo puede pisar. `forzar` los pone igual.
func aplicar_tope(forzar := false) -> void:
	if forzar or not manda_la_linea_de_ordenes():
		Engine.max_fps = tope_fps
	if DisplayServer.get_name() != "headless" and (forzar or _vsync_de_arranque != DisplayServer.VSYNC_DISABLED):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)


func manda_la_linea_de_ordenes() -> bool:
	return _tope_de_arranque > 0


func _al_entrar(n: Node) -> void:
	if n is DirectionalLight3D:
		_aplicar_a_luz(n)
	elif n is WorldEnvironment:
		_aplicar_a_entorno(n)


func _aplicar_a_luz(l: DirectionalLight3D) -> void:
	l.directional_shadow_mode = {1: DirectionalLight3D.SHADOW_ORTHOGONAL, 2: DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS} \
		.get(SOMBRAS[sombras]["cascadas"], DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	# Los valores por defecto de Godot cortaban a 10, 20 y 50 m y sin fundir: desde la cámara del barco, a
	# 15-20 m de cubierta, ya se estaba en la segunda cascada y se veía la línea de cada corte.
	l.directional_shadow_max_distance = SOL_DISTANCIA
	l.directional_shadow_split_1 = SOL_CORTES.x
	l.directional_shadow_split_2 = SOL_CORTES.y
	l.directional_shadow_split_3 = SOL_CORTES.z
	l.directional_shadow_blend_splits = true


## Los reflejos solo se quitan: una escena que no tiene SSR no lo gana por subir los gráficos. Lo que
## traía la escena se apunta en el propio recurso la primera vez.
func _aplicar_a_entorno(w: WorldEnvironment) -> void:
	var e := w.environment
	if e == null:
		return
	if not e.has_meta("ssr_de_escena"):
		e.set_meta("ssr_de_escena", e.ssr_enabled)
	e.ssr_enabled = bool(e.get_meta("ssr_de_escena")) and reflejos
	e.ssao_enabled = oclusion
	e.ssil_enabled = oclusion


# ── Detección al primer arranque ─────────────────────────────────────────────────────────────────

## El perfil para la tarjeta de esta máquina. Ultra no lo elige nunca solo.
func perfil_detectado() -> String:
	if DisplayServer.get_name() == "headless":
		return "alto"
	return perfil_para(RenderingServer.get_video_adapter_type(), RenderingServer.get_video_adapter_name())


## Integrada (o por CPU) → bajo; dedicada moderna (RTX, Radeon RX 6000 o más, Arc) → alto; otra
## dedicada → medio.
func perfil_para(tipo: int, nombre: String) -> String:
	if tipo != RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
		return "bajo"
	var re := RegEx.new()
	re.compile("(?i)\\bRTX\\b|\\bRX\\s*[6-9]\\d{3}\\b|\\bArc\\b")
	return "alto" if re.search(nombre) != null else "medio"


# ── Ajuste a la marcha ───────────────────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	var escena := get_tree().current_scene
	# Solo en las escenas del mundo lanzadas como tales (no en las pruebas ni en las herramientas, que
	# montan el mundo dentro de la suya y miden con lo que eligen ellas).
	var vigilable := escena != null and escena.scene_file_path.begins_with("res://scenes/world/")
	if escena != _escena_vigilada:
		_escena_vigilada = escena
		reiniciar_vigilancia()
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), vigilable)
	if vigilable and not _marcha_hecha:
		vigilar_muestra(RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()), delta)


func reiniciar_vigilancia() -> void:
	_marcha_t = 0.0
	_marcha_muestras.clear()
	_marcha_hecha = false


## Una imagen más para el ajuste a la marcha: `ms` de GPU y `dt` segundos de reloj.
func vigilar_muestra(ms: float, dt: float) -> void:
	if _marcha_hecha or not ajuste_automatico or perfil == "bajo" or not perfil in PERFILES:
		return
	_marcha_t += dt
	if _marcha_t < MARCHA_CALENTAR:
		return
	_marcha_muestras.append(ms)
	if _marcha_t < MARCHA_CALENTAR + MARCHA_VENTANA:
		return
	_marcha_hecha = true
	var orden := _marcha_muestras.duplicate()
	orden.sort()
	var mediana := orden[orden.size() / 2]
	var imagen := 1000.0 / float(tope_fps if tope_fps > 0 else 60)
	if mediana <= MARCHA_UMBRAL * imagen:
		return
	var antes := perfil
	set_perfil(PERFILES[PERFILES.find(perfil) - 1])
	perfil_rebajado.emit(antes, perfil)
	_avisar("La tarjeta gráfica iba justa: gráficos en «%s». Se cambia en Ajustes." % perfil.capitalize())


func _avisar(texto: String) -> void:
	if _aviso == null:
		_aviso = CanvasLayer.new()
		_aviso.layer = 120
		var l := Label.new()
		l.name = "Texto"
		l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		l.position.y += 24
		l.add_theme_font_size_override("font_size", 20)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 6)
		_aviso.add_child(l)
		add_child(_aviso)
	var l := _aviso.get_node("Texto") as Label
	l.text = texto
	l.reset_size()
	l.position.x = (get_viewport().get_visible_rect().size.x - l.size.x) / 2.0
	_aviso.visible = true
	get_tree().create_timer(6.0).timeout.connect(func(): _aviso.visible = false)


# ── Guardar y cargar ─────────────────────────────────────────────────────────────────────────────

const CLAVES_GRAFICOS := ["perfil", "escala_3d", "suavizado", "sombras", "vegetacion", "mar", "nubes", "reflejos",
	"oclusion", "tope_fps", "vsync", "ajuste_automatico"]


func guardar() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "volumen_musica", volumen_musica)
	cfg.set_value("juego", "dificultad", dificultad)
	for k in CLAVES_GRAFICOS:
		cfg.set_value("graficos", k, get(k))
	return cfg.save(ruta) == OK


## Lee los ajustes guardados. Devuelve false, sin tocar nada, si no había archivo. Un archivo sin
## gráficos (de antes de que los hubiera) se queda con los gráficos que hay.
func cargar() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(ruta) != OK:
		return false
	volumen_musica = clampf(float(cfg.get_value("audio", "volumen_musica", volumen_musica)), 0.0, 1.0)
	var d := String(cfg.get_value("juego", "dificultad", dificultad))
	if d in DIFICULTADES:
		dificultad = d
	if not cfg.has_section("graficos"):
		perfil = perfil_detectado()
		for k in PERFIL[perfil]:
			set(k, PERFIL[perfil][k])
		return true
	for k in CLAVES_GRAFICOS:
		var v = cfg.get_value("graficos", k, get(k))
		if k == "perfil":
			if v in PERFILES or v == "personalizado":
				perfil = v
		elif k == "tope_fps":
			if int(v) in TOPES:
				tope_fps = int(v)
		elif k == "vsync":
			vsync = bool(v)
		elif _admite(k, v):
			set(k, v)
	return true
