class_name GraficosTest
extends RefCounted

## Paquete `graficos`: los perfiles (bajo, medio, alto, ultra) y las opciones gráficas sueltas de
## `Ajustes`, y que cada sistema —motor, luz y entorno, vegetación, mar— lea lo suyo de ahí.
##
## A `Ajustes` se le llama por `call`/`get` y no por sus métodos con nombre: si falta alguno sale en
## rojo la comprobación y no la batería entera caída por un error de parseo.
##
## Todo se hace sobre `RUTA_PRUEBA`, para no pisar el `ajustes.cfg` del jugador, y al acabar se
## vuelve a los valores de fábrica (perfil alto), que son los que espera el resto de paquetes.

const RUTA_PRUEBA := "user://ajustes_prueba_graficos.cfg"
const MENU_AJUSTES := "res://scenes/ui/menu_ajustes.tscn"
const TORTOLA := Vector2(18.43, -64.62)


static func correr(m: MarcoPruebas, arbol: SceneTree) -> void:
	m.paquete("graficos")
	# El tope con el que se lanzó la batería (`--max-fps`), antes de que nada de aquí lo toque.
	var tope_de_linea := Engine.max_fps
	var ruta_antes: String = Ajustes.ruta
	Ajustes.ruta = RUTA_PRUEBA
	_borrar()
	if m.escenario("perfil"):
		_perfil(m)
	if m.escenario("motor"):
		_motor(m, tope_de_linea)
	if m.escenario("entorno"):
		await _entorno(m, arbol)
	if m.escenario("vegetacion"):
		await _vegetacion(m, arbol)
	if m.escenario("mar"):
		await _mar(m, arbol)
	if m.escenario("guardado"):
		_guardado(m)
	if m.escenario("deteccion"):
		_deteccion(m)
	if m.escenario("menu"):
		await _menu(m, arbol)
	if m.escenario("marcha"):
		_marcha(m)
	_a("de_fabrica")
	_borrar()
	Ajustes.ruta = ruta_antes


## Llama a un método de `Ajustes`, o falla en rojo si no lo tiene (un `call` a un método que no
## existe corta la función entera, y con ella el resto del paquete).
static func _a(metodo: String, args := []) -> Variant:
	if not Ajustes.has_method(metodo):
		push_error("Ajustes no tiene «%s»" % metodo)
		return null
	return Ajustes.callv(metodo, args)


static func _borrar() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RUTA_PRUEBA))


## Elegir un perfil pone todas sus opciones; tocar una suelta lo deja en «personalizado», y si vuelve a
## casar con un perfil, vuelve a ser ese perfil. El tope de fps no es del perfil.
static func _perfil(m: MarcoPruebas) -> void:
	_a("set_perfil", ["bajo"])
	m.comprobar(Ajustes.get("perfil") == "bajo", "se elige el perfil bajo", str(Ajustes.get("perfil")))
	for par in [["sombras", "baja"], ["vegetacion", "baja"], ["mar", "baja"], ["suavizado", "fxaa"],
			["reflejos", false], ["oclusion", false]]:
		m.comprobar(Ajustes.get(par[0]) == par[1], "con el perfil bajo, %s = %s" % par, str(Ajustes.get(par[0])))
	m.casi(float(Ajustes.get("escala_3d") if Ajustes.get("escala_3d") != null else 0.0), 0.67, 0.001,
		"con el perfil bajo, la escala 3D es 0,67")
	_a("set_perfil", ["ultra"])
	for par in [["sombras", "ultra"], ["vegetacion", "ultra"], ["mar", "alta"], ["suavizado", "taa"],
			["reflejos", true], ["oclusion", true]]:
		m.comprobar(Ajustes.get(par[0]) == par[1], "con el perfil ultra, %s = %s" % par, str(Ajustes.get(par[0])))
	_a("set_perfil", ["bajo"])
	_a("set_grafico", ["sombras", "alta"])
	m.comprobar(Ajustes.get("perfil") == "personalizado", "tocar una opción suelta deja el perfil personalizado",
		str(Ajustes.get("perfil")))
	m.comprobar(Ajustes.get("sombras") == "alta", "la opción suelta se queda", str(Ajustes.get("sombras")))
	_a("set_grafico", ["sombras", "baja"])
	m.comprobar(Ajustes.get("perfil") == "bajo", "si vuelve a casar con un perfil, es ese perfil",
		str(Ajustes.get("perfil")))
	_a("set_tope_fps", [90])
	m.comprobar(Ajustes.get("perfil") == "bajo" and Ajustes.get("tope_fps") == 90,
		"el tope de fps no cambia el perfil", "%s, %s" % [Ajustes.get("perfil"), Ajustes.get("tope_fps")])
	_a("set_grafico", ["sombras", "inventada"])
	m.comprobar(Ajustes.get("sombras") == "baja", "un valor desconocido no se acepta", str(Ajustes.get("sombras")))


## Lo global del motor: resolución 3D con FSR, suavizado y tope de fps.
static func _motor(m: MarcoPruebas, tope_de_linea: int) -> void:
	var vp := Ajustes.get_tree().root
	_a("set_perfil", ["bajo"])
	m.comprobar(vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR, "con el perfil bajo la imagen 3D va con FSR",
		str(vp.scaling_3d_mode))
	m.casi(vp.scaling_3d_scale, 0.67, 0.001, "con el perfil bajo la imagen 3D va al 67 %")
	m.comprobar(vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA and not vp.use_taa
		and vp.msaa_3d == Viewport.MSAA_DISABLED, "con el perfil bajo el suavizado es FXAA")
	_a("set_perfil", ["ultra"])
	m.casi(vp.scaling_3d_scale, 1.0, 0.001, "con el perfil ultra la imagen 3D va entera")
	m.comprobar(vp.use_taa and vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED,
		"con el perfil ultra el suavizado es TAA")
	_a("set_grafico", ["suavizado", "msaa2"])
	m.comprobar(vp.msaa_3d == Viewport.MSAA_2X and not vp.use_taa, "MSAA 2x se aplica y quita el TAA")
	# El tope: la línea de órdenes (`--max-fps`, `--fixed-fps`) manda sobre el ajuste, que es como
	# miden las herramientas y como corre esta batería.
	# Godot NO deja `--max-fps` en `OS.get_cmdline_args()`: mirándolo ahí, el ajuste pisaba el tope y
	# `tools/coste_graficos` corrió a 60 fps lanzada con 120. Por eso se comprueba sobre el motor.
	if m.mayor_que(tope_de_linea, 0, "la batería se lanza con --max-fps (sin él esto no comprueba nada)"):
		_a("set_tope_fps", [30])
		m.comprobar(Engine.max_fps == tope_de_linea, "el --max-fps de la línea de órdenes manda sobre el ajuste",
			"%d, pedido %d" % [Engine.max_fps, tope_de_linea])
		m.comprobar(bool(_a("manda_la_linea_de_ordenes")), "Ajustes sabe que manda la línea de órdenes")
	_a("set_tope_fps", [30])
	_a("aplicar_tope", [true])
	m.comprobar(Engine.max_fps == 30, "el tope de 30 fps llega al motor", str(Engine.max_fps))
	_a("set_tope_fps", [0])
	_a("aplicar_tope", [true])
	m.comprobar(Engine.max_fps == 0, "«sin tope» quita el tope del motor", str(Engine.max_fps))
	Engine.max_fps = tope_de_linea


## La luz del sol y el entorno de la escena: cascadas, reflejos (SSR) y oclusión (SSAO + SSIL). Y una
## luz que entra en el árbol después se ajusta sola.
static func _entorno(m: MarcoPruebas, arbol: SceneTree) -> void:
	var luces := arbol.root.find_children("*", "DirectionalLight3D", true, false)
	var entornos := arbol.root.find_children("*", "WorldEnvironment", true, false)
	if not m.comprobar(not luces.is_empty() and not entornos.is_empty(), "el mundo tiene sol y entorno"):
		return
	var luz := luces[0] as DirectionalLight3D
	var env := (entornos[0] as WorldEnvironment).environment
	_a("set_perfil", ["bajo"])
	m.comprobar(luz.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL,
		"con el perfil bajo, el sol hace sombra con una cascada", str(luz.directional_shadow_mode))
	m.comprobar(not env.ssr_enabled and not env.ssao_enabled, "con el perfil bajo, sin reflejos ni oclusión")
	_a("set_perfil", ["medio"])
	m.comprobar(luz.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		"con el perfil medio, dos cascadas", str(luz.directional_shadow_mode))
	_a("set_perfil", ["alto"])
	m.comprobar(luz.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS and env.ssr_enabled
		and not env.ssao_enabled, "con el perfil alto, cuatro cascadas, reflejos y sin oclusión")
	# Con los valores por defecto de Godot había cortes secos a 10, 20 y 50 m de la cámara: desde el barco
	# se veía la línea y la sombra peor muy cerca (el usuario, 1-11-2026).
	m.comprobar(luz.directional_shadow_blend_splits, "las cascadas de sombra se funden entre sí")
	var primer_corte := luz.directional_shadow_split_1 * luz.directional_shadow_max_distance
	m.comprobar(primer_corte >= 25.0, "la primera cascada llega más allá de la cubierta vista desde la cámara del barco",
		"%.1f m" % primer_corte)
	m.comprobar(luz.directional_shadow_max_distance >= Vegetacion.new().distancia_sombra + 20.0,
		"la sombra del sol llega más allá de la sombra de las plantas", "%.0f m" % luz.directional_shadow_max_distance)
	_a("set_perfil", ["ultra"])
	m.comprobar(env.ssr_enabled and env.ssao_enabled and env.ssil_enabled, "con el perfil ultra, reflejos y oclusión")
	_a("set_perfil", ["bajo"])
	var nueva := DirectionalLight3D.new()
	nueva.shadow_enabled = true
	arbol.root.add_child(nueva)
	await arbol.process_frame
	m.comprobar(nueva.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL,
		"una luz que llega después también se ajusta", str(nueva.directional_shadow_mode))
	nueva.queue_free()


## La vegetación usa la densidad y las distancias de su nivel: la mitad de plantas en el bajo (y las
## que quedan son las MISMAS, no otras), sin sombra ni hojas sueltas, y al volver todo se rehace.
static func _vegetacion(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra") as GestorTierra
	if not m.comprobar(g != null and g.vegetacion != null, "hay gestor de tierra con vegetación"):
		return
	var veg := g.vegetacion
	var c := g.relieve.celda_de(g.archipielago.de_lat_lon(TORTOLA.x, TORTOLA.y))
	_a("set_perfil", ["alto"])
	var sombra_alta := veg.distancia_sombra
	var todas: PackedVector3Array = veg.poblar(g.relieve, c)["puntos"]
	_a("set_perfil", ["bajo"])
	m.casi(float(veg.get("densidad") if veg.get("densidad") != null else -1.0), 0.5, 0.001,
		"con el perfil bajo, la vegetación usa la mitad de densidad")
	m.casi(veg.distancia_sombra, 0.0, 0.001, "con el perfil bajo, las plantas no dan sombra")
	m.casi(veg.distancia_impostor, 1500.0, 0.001, "con el perfil bajo, las imágenes lejanas llegan a 1,5 km")
	m.casi(float(veg.material_planta(Vegetacion.SELVA).get_shader_parameter("hasta")), 0.0, 0.001,
		"el material de las plantas recibe la distancia de sombra nueva")
	m.casi(float(g.material.get_shader_parameter("plantas_hasta")), 1500.0, 0.001,
		"la tierra pinta la copa desde la distancia nueva")
	var pocas: PackedVector3Array = veg.poblar(g.relieve, c)["puntos"]
	if m.mayor_que(todas.size(), 100, "la celda de Tortola tiene plantas", str(todas.size())):
		m.casi(float(pocas.size()) / todas.size(), 0.5, 0.08, "con el perfil bajo salen la mitad de plantas",
			"%d de %d" % [pocas.size(), todas.size()])
		var juego := {}
		for p in todas:
			juego[p] = true
		var fuera := 0
		for p in pocas:
			if not juego.has(p):
				fuera += 1
		m.comprobar(fuera == 0, "las plantas del perfil bajo son las mismas, menos", "%d nuevas" % fuera)
	await _al_dia(g, arbol)
	var con_sombra := 0
	var celdas := 0
	for n: Node in (g.get("_plantas") as Dictionary).values():
		celdas += 1
		for mi in n.get_children():
			if (mi as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				con_sombra += 1
	m.mayor_que(celdas, 0, "tras cambiar de perfil las celdas de plantas se rehacen", str(celdas))
	m.comprobar(con_sombra == 0, "con el perfil bajo ningún nodo de plantas proyecta sombra", str(con_sombra))
	_a("set_perfil", ["alto"])
	m.casi(float(veg.get("densidad")), 1.0, 0.001, "al volver al perfil alto, densidad entera")
	m.casi(veg.distancia_sombra, sombra_alta, 0.001, "al volver al perfil alto, la sombra del recurso")
	await _al_dia(g, arbol)
	con_sombra = 0
	for n: Node in (g.get("_plantas") as Dictionary).values():
		for mi in n.get_children():
			if (mi as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				con_sombra += 1
	m.mayor_que(con_sombra, 0, "con el perfil alto vuelven las sombras de las plantas", str(con_sombra))


static func _al_dia(g: GestorTierra, arbol: SceneTree) -> void:
	for i in 3:
		await arbol.process_frame
	var t := 0.0
	while t < 60.0 and not g.al_dia():
		await arbol.process_frame
		t += 1.0 / 60.0
	for i in 3:
		await arbol.process_frame


## El mar: resolución del disco y detalle de superficie del nivel, aplicados en caliente.
static func _mar(m: MarcoPruebas, arbol: SceneTree) -> void:
	var mar := arbol.get_first_node_in_group("mar") as MeshInstance3D
	if not m.comprobar(mar != null, "hay mar"):
		return
	var mat := mar.material_override as ShaderMaterial
	_a("set_perfil", ["bajo"])
	await _hasta_vertices(mar, 257 * 257, arbol)
	m.comprobar(mar.get("resolucion") == 256, "con el perfil bajo el disco del mar es de 256", str(mar.get("resolucion")))
	m.comprobar(mar.mesh.surface_get_array_len(0) == 257 * 257, "y la malla se ha rehecho a 256 × 256",
		str(mar.mesh.surface_get_array_len(0)))
	m.comprobar(mat.get_shader_parameter("detalle_superficie") == false, "con el perfil bajo, sin detalle de superficie",
		str(mat.get_shader_parameter("detalle_superficie")))
	_a("set_perfil", ["alto"])
	await _hasta_vertices(mar, 513 * 513, arbol)
	m.comprobar(mar.mesh.surface_get_array_len(0) == 513 * 513, "con el perfil alto el disco vuelve a 512 × 512",
		str(mar.mesh.surface_get_array_len(0)))
	m.comprobar(mat.get_shader_parameter("detalle_superficie") == true, "con el perfil alto, con detalle de superficie")


static func _hasta_vertices(mar: MeshInstance3D, n: int, arbol: SceneTree) -> void:
	for i in 600:
		await arbol.process_frame
		if mar.mesh != null and mar.mesh.surface_get_array_len(0) == n:
			return


## Se guarda todo y lo lee un arranque nuevo; sin archivo, el arranque elige un perfil él solo.
static func _guardado(m: MarcoPruebas) -> void:
	_a("set_perfil", ["medio"])
	_a("set_tope_fps", [90])
	_a("set_vsync", [false])
	_a("set_grafico", ["reflejos", true])
	var nuevo := Node.new()
	nuevo.set_script(load("res://scripts/mundo/ajustes.gd"))
	nuevo.set("ruta", RUTA_PRUEBA)
	m.comprobar(nuevo.call("cargar"), "hay ajustes guardados")
	for par in [["perfil", "personalizado"], ["sombras", "media"], ["vegetacion", "media"], ["reflejos", true],
			["tope_fps", 90], ["vsync", false]]:
		m.comprobar(nuevo.get(par[0]) == par[1], "%s sobrevive a un arranque" % par[0], str(nuevo.get(par[0])))
	m.casi(float(nuevo.get("escala_3d") if nuevo.get("escala_3d") != null else 0.0), 0.77, 0.001,
		"la escala 3D sobrevive a un arranque")
	nuevo.free()
	_borrar()
	var primero := Node.new()
	primero.set_script(load("res://scripts/mundo/ajustes.gd"))
	primero.set("ruta", RUTA_PRUEBA)
	m.comprobar(not primero.call("cargar"), "sin archivo no hay nada que leer")
	var p = primero.call("perfil_detectado") if primero.has_method("perfil_detectado") else null
	m.comprobar(p in ["bajo", "medio", "alto"], "el primer arranque detecta un perfil", str(p))
	primero.free()


## La detección: integrada → bajo; dedicada antigua → medio; dedicada moderna → alto; ultra nunca.
static func _deteccion(m: MarcoPruebas) -> void:
	var casos := [
		[RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU, "Intel(R) UHD Graphics 620", "bajo"],
		[RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU, "AMD Radeon(TM) Graphics", "bajo"],
		[RenderingDevice.DEVICE_TYPE_CPU, "llvmpipe", "bajo"],
		[RenderingDevice.DEVICE_TYPE_DISCRETE_GPU, "NVIDIA GeForce GTX 1050 Ti", "medio"],
		[RenderingDevice.DEVICE_TYPE_DISCRETE_GPU, "AMD Radeon RX 580", "medio"],
		[RenderingDevice.DEVICE_TYPE_DISCRETE_GPU, "NVIDIA GeForce RTX 4060 Laptop GPU", "alto"],
		[RenderingDevice.DEVICE_TYPE_DISCRETE_GPU, "NVIDIA GeForce RTX 2060", "alto"],
		[RenderingDevice.DEVICE_TYPE_DISCRETE_GPU, "AMD Radeon RX 6700 XT", "alto"],
		[RenderingDevice.DEVICE_TYPE_DISCRETE_GPU, "Intel(R) Arc(TM) A770", "alto"],
	]
	for c in casos:
		var p = _a("perfil_para", [c[0], c[1]])
		m.comprobar(p == c[2], "«%s» → perfil %s" % [c[1], c[2]], str(p))


## Desde el menú: los botones de perfil y las opciones sueltas llegan a `Ajustes`, y el menú enseña lo
## que hay.
static func _menu(m: MarcoPruebas, arbol: SceneTree) -> void:
	var capa := CanvasLayer.new()
	capa.layer = 100
	arbol.root.add_child(capa)
	var menu := (load(MENU_AJUSTES) as PackedScene).instantiate() as Control
	capa.add_child(menu)
	menu.call("abrir", "Graficos")
	for i in 5:
		await arbol.process_frame
	var bajo := menu.find_child("PerfilBajo", true, false) as Button
	if m.comprobar(bajo != null, "hay botón de perfil bajo"):
		await MenuTest._clic(arbol, bajo)
		m.comprobar(Ajustes.get("perfil") == "bajo", "el botón Bajo pone el perfil bajo", str(Ajustes.get("perfil")))
	var sombras := menu.find_child("Sombras", true, false) as OptionButton
	if m.comprobar(sombras != null, "hay opción de sombras"):
		m.comprobar(sombras.get_item_text(sombras.selected) == "Baja", "el menú enseña las sombras del perfil",
			sombras.get_item_text(sombras.selected))
		var i := _indice(sombras, "Alta")
		sombras.select(i)
		sombras.item_selected.emit(i)
		m.comprobar(Ajustes.get("sombras") == "alta", "elegir sombras altas llega a Ajustes", str(Ajustes.get("sombras")))
		var rotulo := menu.find_child("PerfilActual", true, false) as Label
		m.comprobar(rotulo != null and rotulo.text.contains("Personalizado"), "el menú dice que es personalizado",
			rotulo.text if rotulo != null else "")
	var ultra := menu.find_child("PerfilUltra", true, false) as Button
	if ultra != null and sombras != null:
		await MenuTest._clic(arbol, ultra)
		m.comprobar(sombras.get_item_text(sombras.selected) == "Ultra", "al elegir ultra, el menú enseña sus sombras",
			sombras.get_item_text(sombras.selected))
	var tope := menu.find_child("TopeFps", true, false) as OptionButton
	if m.comprobar(tope != null, "hay opción de tope de fps"):
		var i := _indice(tope, "90")
		tope.select(i)
		tope.item_selected.emit(i)
		m.comprobar(Ajustes.get("tope_fps") == 90, "elegir 90 fps llega a Ajustes", str(Ajustes.get("tope_fps")))
	# Con la sección de gráficos el panel creció: tiene que caber en una ventana de 720 px.
	m.menor_que(menu.get_combined_minimum_size().y, 700.0, "el menú de ajustes cabe en 720 px de alto (px)")
	for nombre in ["Vsync", "Escala3D", "Suavizado", "Vegetacion", "Agua", "Reflejos", "Oclusion", "AjusteAutomatico"]:
		m.comprobar(menu.find_child(nombre, true, false) != null, "hay mando de %s" % nombre)
	capa.queue_free()


static func _indice(ob: OptionButton, texto: String) -> int:
	for i in ob.item_count:
		if ob.get_item_text(i).begins_with(texto):
			return i
	return -1


## El ajuste a la marcha: si la tarjeta va justa un minuto entero, baja un perfil (una vez) y avisa;
## si va holgada, o el perfil es personalizado, o el ajuste está apagado, no toca nada.
static func _marcha(m: MarcoPruebas) -> void:
	var avisos := []
	var oir := func(antes, despues): avisos.append([antes, despues])
	if not m.comprobar(Ajustes.has_signal("perfil_rebajado"), "Ajustes avisa al rebajar el perfil"):
		return
	Ajustes.connect("perfil_rebajado", oir)
	_a("set_tope_fps", [60])
	_a("set_grafico", ["ajuste_automatico", true])
	_a("set_perfil", ["alto"])
	_a("reiniciar_vigilancia")
	_alimentar(8.0, 90.0)
	m.comprobar(Ajustes.get("perfil") == "alto", "holgada (8 ms a 60 fps) no se toca", str(Ajustes.get("perfil")))
	_a("reiniciar_vigilancia")
	_alimentar(15.0, 90.0)
	m.comprobar(Ajustes.get("perfil") == "medio", "justa (15 ms a 60 fps) baja de alto a medio", str(Ajustes.get("perfil")))
	m.comprobar(avisos.size() == 1 and avisos[0] == ["alto", "medio"], "y avisa una vez", str(avisos))
	_alimentar(15.0, 90.0)
	m.comprobar(Ajustes.get("perfil") == "medio", "solo baja una vez por escena", str(Ajustes.get("perfil")))
	_a("set_grafico", ["sombras", "alta"])
	_a("reiniciar_vigilancia")
	_alimentar(15.0, 90.0)
	m.comprobar(Ajustes.get("perfil") == "personalizado", "un perfil personalizado no se toca", str(Ajustes.get("perfil")))
	_a("set_perfil", ["alto"])
	_a("set_grafico", ["ajuste_automatico", false])
	_a("reiniciar_vigilancia")
	_alimentar(15.0, 90.0)
	m.comprobar(Ajustes.get("perfil") == "alto", "con el ajuste automático apagado no se toca", str(Ajustes.get("perfil")))
	Ajustes.disconnect("perfil_rebajado", oir)


static func _alimentar(ms: float, segundos: float) -> void:
	var n := int(segundos * 60.0)
	for i in n:
		_a("vigilar_muestra", [ms, 1.0 / 60.0])
