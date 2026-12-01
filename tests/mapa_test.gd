class_name MapaTest
extends RefCounted

## Paquete `mapa`: las islas como datos, su carga por distancia y la carta.
##
## Al gestor y a la carta se les llama por GRUPO y por nombre de método, no por su clase: así este
## paquete compila aunque falten, y lo que sale en rojo es la comprobación y no la batería entera
## caída por un error de parseo (ver la nota de `MarcoPruebas.menor_que`).

const ARCHIPIELAGO := "res://assets/islas/archipielago.res"


static func correr(m: MarcoPruebas, arbol: SceneTree) -> void:
	m.paquete("mapa")
	var arch := load(ARCHIPIELAGO) as Archipielago if ResourceLoader.exists(ARCHIPIELAGO) else null
	if not m.comprobar(arch != null and not arch.islas.is_empty(),
			"el archipiélago está en disco y tiene islas"):
		return
	if m.escenario("datos"):
		_datos(m, arch)
	if m.escenario("relieve"):
		await _relieve(m, arbol, arch)
	if m.escenario("relieve_real"):
		await _relieve_real(m, arbol, arch)
	if m.escenario("carta"):
		await _carta(m, arbol, arch)
	if m.escenario("flechas"):
		await _flechas(m, arbol)
	if m.escenario("carta_a_pie"):
		await _carta_a_pie(m, arbol)
	if m.escenario("vegetacion"):
		await _vegetacion(m, arbol, arch)
	if m.escenario("manglar"):
		await _manglar(m, arbol, arch)
	if m.escenario("palmera"):
		_palmera(m, arbol)
	if m.escenario("plantas"):
		_plantas(m, arbol)
	if m.escenario("palma_real"):
		_palma_real(m, arbol)
	if m.escenario("ceiba"):
		_ceiba(m, arbol)
	if m.escenario("hojas"):
		_hojas(m, arbol)
	if m.escenario("almacigo"):
		_almacigo(m, arbol)
	if m.escenario("cactus"):
		_cactus(m, arbol)
	if m.escenario("maguey"):
		_maguey(m, arbol)
	if m.escenario("platano"):
		_platano(m, arbol)
	if m.escenario("cana"):
		_cana(m, arbol)
	if m.escenario("encarar"):
		_encarar(m, arbol)
	if m.escenario("arranque"):
		_arranque_pruebas(m, arbol, arch)
	if m.escenario("costuras"):
		_costuras(m, arbol)
	# El último: lleva el barco a Tierra Firme y lo devuelve.
	if m.escenario("a_pie"):
		await _a_pie(m, arbol)


## Lo que se guarda de cada isla y lo que se puede preguntar sin cargarla.
##
## Son dos mil islas: las comprobaciones de todas van AGREGADAS en una línea cada una (cada línea de
## consola cuesta 15-45 ms aquí, ver la memoria consola-cuesta-frames) y dicen cuántas fallan y cuál
## es la primera.
static func _datos(m: MarcoPruebas, arch: Archipielago) -> void:
	m.mayor_que(float(arch.islas.size()), 1000.0, "el archipiélago trae las costas del Caribe")
	var fuera := []
	var sin_costa := []
	var sin_celda := []
	for isla in arch.islas:
		if not arch.mundo.has_point(isla.posicion):
			fuera.append(isla.nombre)
		if isla.contorno.size() < 3:
			sin_costa.append(isla.nombre)
		if not arch.islas_en_celda(arch.celda_de(isla.posicion)).has(isla):
			sin_celda.append(isla.nombre)
	m.comprobar(fuera.is_empty(), "todas caen dentro del mapa", "%d fuera %s" % [fuera.size(), str(fuera.slice(0, 3))])
	m.comprobar(sin_costa.is_empty(), "todas tienen línea de costa", "%d sin ella" % sin_costa.size())
	m.comprobar(sin_celda.is_empty(), "todas están en la celda de su posición", "%d no" % sin_celda.size())

	# La escala, contra la geografía de verdad: Jamaica mide 235 km de este a oeste, que a 1/12 son
	# 19,6 km, y Norman Island está en 18,317 N 64,617 W. Si la proyección o la escala estuvieran mal,
	# esto es lo que se movería.
	var jam := _isla(arch, "Jamaica")
	if m.comprobar(jam != null, "Jamaica está en el archipiélago"):
		var r := jam.limites()
		m.casi(r.size.x / 1000.0, 235.0 * arch.escala, 1.3,
			"Jamaica mide lo que mide a la escala del mapa (km de este a oeste)")
		# 1/12 desde el 23-10-2026 (era 1/25): las islas tienen sitio para puertos a escala real.
		m.casi(arch.escala, 1.0 / 12.0, 1e-6, "el mapa está a 1/12 en planta")
		m.menor_que(r.get_center().distance_to(arch.de_lat_lon(18.12, -77.3)), 1500.0,
			"y está donde dicen sus coordenadas (m)")
	var nor := _isla(arch, "Norman Island")
	if m.comprobar(nor != null, "Norman Island está en el archipiélago"):
		m.menor_que(nor.limites().get_center().distance_to(arch.de_lat_lon(18.317, -64.617)), 150.0,
			"y está donde dicen sus coordenadas (m)")


static func _isla(arch: Archipielago, nombre: String) -> Isla:
	for isla in arch.islas:
		if isla.nombre == nombre:
			return isla
	return null


## El relieve: las alturas por celdas de 1 km. Que la costa del relieve sea la de la carta, que haya
## tierra donde hay isla y fondo donde no, y que el gestor ponga y quite cada celda sin tirones.
static func _relieve(m: MarcoPruebas, arbol: SceneTree, arch: Archipielago) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	if not m.comprobar(g != null, "hay un gestor de tierra en el mundo"):
		return
	var rel: Object = g.get("relieve")
	if not m.comprobar(rel != null, "con su relieve por celdas"):
		return
	var t := 0.0
	while t < 10.0 and not bool(rel.call("listo")):
		await arbol.process_frame
		t += arbol.root.get_process_delta_time()
	m.comprobar(bool(rel.call("listo")), "el índice del relieve se carga (en otro hilo)", "%.1f s" % t)
	var nor := _isla(arch, "Norman Island")
	var c: Vector2i = rel.call("celda_de", nor.limites().get_center())
	m.comprobar(bool(rel.call("tiene", c)), "la celda de Norman Island tiene relieve", str(c))

	# La costa del relieve es la de la carta: altura cero en los vértices del contorno. Tierra dentro
	# de la isla, fondo a 250 m de ella.
	var peor := 0.0
	for k in nor.contorno:
		peor = maxf(peor, absf(float(rel.call("altura_en", nor.posicion + k))))
	m.menor_que(peor, 0.6, "en la costa de Norman el relieve está a cota cero (m)")
	var cumbre := -INF
	for k in nor.contorno:
		cumbre = maxf(cumbre, float(rel.call("altura_en", nor.posicion + k * 0.3)))
	m.mayor_que(cumbre, 3.0, "Norman asoma sobre el agua (m)")
	m.menor_que(float(rel.call("altura_en", nor.limites().get_center() + Vector2(0, -250))), -3.0,
		"a 250 m de su costa ya es fondo (m)")

	var mat := g.get("material") as ShaderMaterial
	if m.comprobar(mat != null, "la tierra tiene un material compartido"):
		await arbol.process_frame
		m.casi(float(mat.get_shader_parameter("radio_tierra")), Horizonte.radio_tierra, 1.0,
			"y se hunde con el mismo radio que el agua y el barco")
	m.comprobar(g.call("foco_actual") == UtilesPruebas.barco(arbol),
		"sin foco puesto, sigue al barco activo")

	# Lejos: la celda no está; cerca: se construye en un hilo y entra sin tirón; lejos otra vez: se
	# suelta sin tirón. El foco va en coordenadas LOCALES (las del árbol): el gestor las pasa a
	# absolutas con `Origen`.
	var foco := Node3D.new()
	arbol.current_scene.add_child(foco)
	g.set("foco", foco)
	var centro := nor.limites().get_center()
	var o := arbol.root.get_node_or_null("Origen")
	var local := Vector3(centro.x, 0, centro.y) - (Vector3(o.x, 0, o.z) if o != null else Vector3.ZERO)
	foco.global_position = local + Vector3(30000, 0, 0)
	for i in 40:
		await arbol.process_frame
	m.comprobar(g.call("estado_celda", c) == "fuera", "lejos, la celda no está cargada",
		str(g.call("estado_celda", c)))
	await _sin_escribir(arbol)
	foco.global_position = local
	var lento := 0.0
	t = 0.0
	while t < 10.0 and g.call("estado_celda", c) != "cargada":
		await arbol.process_frame
		var dt := arbol.root.get_process_delta_time()
		lento = maxf(lento, dt)
		t += dt
	for i in 20:
		await arbol.process_frame
		lento = maxf(lento, arbol.root.get_process_delta_time())
	m.comprobar(g.call("estado_celda", c) == "cargada", "al acercarse, la celda se carga", "%.2f s" % t)
	m.menor_que(lento * 1000.0, 34.0, "y cargar las celdas cercanas no da tirones (ms del peor frame)")
	var det := g.call("nodo_celda", c) as Node3D
	var malla: Mesh = null
	if m.comprobar(det != null and det.is_inside_tree(), "su malla de detalle está en el mundo"):
		m.comprobar(not det.find_children("*", "CollisionShape3D", true, false).is_empty(),
			"y de cerca tiene colisión")
		for mi in det.find_children("*", "MeshInstance3D", true, false):
			malla = (mi as MeshInstance3D).mesh
	m.mayor_que(float(g.call("siluetas")), 0.0, "y hay siluetas lejanas puestas")
	var sc := g.call("silueta_celda", c) as Node3D
	m.comprobar(sc == null or not sc.visible, "y la de esta celda no se dibuja encima del detalle")

	await _sin_escribir(arbol)
	foco.global_position = local + Vector3(30000, 0, 0)
	lento = 0.0
	t = 0.0
	while t < 5.0 and g.call("estado_celda", c) != "fuera":
		await arbol.process_frame
		var dt := arbol.root.get_process_delta_time()
		lento = maxf(lento, dt)
		t += dt
	m.comprobar(g.call("estado_celda", c) == "fuera", "al alejarse, la celda se suelta", "%.2f s" % t)
	m.comprobar(det == null or not is_instance_valid(det), "y su malla se libera")
	m.menor_que(lento * 1000.0, 34.0, "y soltarla no da tirones (ms del peor frame)")
	if malla != null:
		# Las caras miran hacia ARRIBA. Godot dibuja la cara cuyo (B−A)×(C−A) apunta EN CONTRA de la
		# cámara (sentido horario visto desde ella, como dice su documentación): en un terreno, ese
		# producto apunta abajo. Medido el 17-10-2026 mirando desde arriba; a ras de agua engaña.
		# Va DESPUÉS de las ventanas de tiempo: leer la malla espera al servidor de render.
		var arr := malla.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var buenas := 0
		for k in range(0, ix.size(), 3):
			var n := (v[ix[k + 1]] - v[ix[k]]).cross(v[ix[k + 2]] - v[ix[k]])
			buenas += 1 if n.y < 0.0 else 0
		m.mayor_que(float(buenas) / (ix.size() / 3), 0.99,
			"las caras del terreno miran hacia arriba (fracción)")
		var sup := RenderingServer.mesh_get_surface(malla.get_rid(), 0)
		m.mayor_que(float((sup.get("lods", []) as Array).size()), 1.0,
			"el terreno lleva LOD automático", "%d niveles" % (sup.get("lods", []) as Array).size())
	g.set("foco", null)
	foco.queue_free()
	await arbol.process_frame


## El relieve sale de los mapas de altura REALES (Copernicus GLO-90 en tierra, ETOPO 2022 en el
## fondo), no de un cerro por distancia a la costa. Antes de eso Jamaica era una meseta: todo lo que
## estaba a más de ~1 km de la orilla quedaba a la cota de su pico.
##
## Y la escala vertical se elige AL CARGAR (`Relieve.escala_vertical`): los ficheros guardan metros
## reales, así que probar 1/25 o 1/8 no obliga a regenerar el Caribe.
static func _relieve_real(m: MarcoPruebas, arbol: SceneTree, arch: Archipielago) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	if not m.comprobar(g != null and g.get("relieve") != null, "hay relieve en el mundo"):
		return
	var rel: Object = g.get("relieve")
	var t := 0.0
	while t < 10.0 and not bool(rel.call("listo")):
		await arbol.process_frame
		t += arbol.root.get_process_delta_time()
	var escala0 := float(rel.get("escala_vertical")) if rel.get("escala_vertical") != null else 0.125
	# Blue Mountain Peak, 2.256 m, el techo de Jamaica: lo más alto a 200 m de juego (5 km reales).
	var cima := func(lat: float, lon: float) -> float:
		var c := arch.de_lat_lon(lat, lon)
		var h := -INF
		for dz in range(-200, 201, 8):
			for dx in range(-200, 201, 8):
				h = maxf(h, float(rel.call("altura_en", c + Vector2(dx, dz))))
		return h
	var pico: float = cima.call(18.0464, -76.5793)
	m.casi(pico, 2256.0 * escala0, 2256.0 * escala0 * 0.2,
		"Blue Mountain Peak tiene la altura real a la escala vertical (m)", "1/%.0f" % (1.0 / escala0))
	# Spanish Town, en la llanura del sur a 20 m reales y 10 km de la costa: con el cerro sintético
	# estaba a más de 200 m de juego.
	var llano := float(rel.call("altura_en", arch.de_lat_lon(17.99, -76.955)))
	m.menor_que(llano, 0.1 * pico, "la llanura de Spanish Town es llana, no una meseta (m)")
	# El fondo es el real: a 6 km REALES de la costa norte, frente a Ocho Ríos, el talud ya pasa de
	# 300 m y queda en el tope de profundidad; el sintético daba −25. La distancia va en km reales:
	# escrita en metros de juego (250 m) dejó de ser 6 km al pasar el mapa a 1/12, y caía en el
	# arrecife de −15 m que hay hasta los 3 km.
	var p := arch.de_lat_lon(18.30, -77.10)
	while float(rel.call("altura_en", p)) > 0.0 and p.y > -1e6:
		p.y -= 4.0
	m.menor_que(float(rel.call("altura_en", p + Vector2(0, -6000.0 * arch.escala))), -30.0,
		"frente a Ocho Ríos el fondo es el real y hondo (m)")
	# Y nunca más hondo que el tope en NINGUNA celda (el índice guarda el mínimo de cada una). El
	# 23-10-2026 la rampa de la orilla seguía bajando lejos de la costa: 444 celdas, hasta −72 m.
	var indice = JSON.parse_string(FileAccess.get_file_as_string(str(rel.get("carpeta")) + "/indice.json"))
	var hondas := 0
	var peor := 0.0
	for e in indice["celdas"]:
		if float(e["min"]) < float(rel.get("fondo")) - 0.5:
			hondas += 1
			peor = minf(peor, float(e["min"]))
	m.comprobar(hondas == 0, "ninguna celda pasa del tope de profundidad",
		"%d celdas, la peor a %.1f m" % [hondas, peor])
	# Cambiar la escala al cargar cambia la altura sin regenerar nada.
	if m.comprobar(rel.has_method("poner_escala_vertical"), "la escala vertical se cambia al cargar"):
		rel.call("poner_escala_vertical", 1.0 / 25.0)
		var pico25: float = cima.call(18.0464, -76.5793)
		rel.call("poner_escala_vertical", escala0)
		m.casi(pico25, 2256.0 / 25.0, 2256.0 / 25.0 * 0.2, "a 1/25 el pico mide lo suyo (m)")


## La carta: se abre con M, centrada en el barco; se arrastra con el ratón y se acerca con la
## rueda; la marca del barco está donde el barco y apunta a su proa.
##
## Dónde DEBERÍA caer cada cosa se calcula aquí, a partir de la vista que la carta declara
## (`vista_centro`, `metros_por_pixel`) y de su ventana en pantalla; no se le pregunta a la carta
## dónde ha dibujado la marca para compararlo consigo mismo.
static func _carta(m: MarcoPruebas, arbol: SceneTree, arch: Archipielago) -> void:
	var c := arbol.get_first_node_in_group("carta")
	if not m.comprobar(c != null, "hay una carta en el mundo"):
		return
	m.comprobar(not bool(c.get("abierta")), "la carta empieza cerrada")
	var raton_antes := Input.mouse_mode
	# Abrir la carta navegando no puede dar un tirón: las velas se rompen con frames largos.
	await _sin_escribir(arbol)
	await UtilesPruebas.tecla(arbol, KEY_M)
	var peor := 0.0
	for i in 30:
		await arbol.process_frame
		peor = maxf(peor, arbol.root.get_process_delta_time())
	m.comprobar(bool(c.get("abierta")), "M abre la carta")
	m.menor_que(peor * 1000.0, 34.0, "y abrirla no da tirones (ms del peor frame)")
	m.comprobar(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "con la carta abierta el ratón se ve")
	var carta := c.get("carta") as Carta
	if not m.comprobar(carta != null, "con su recurso de carta"):
		return
	_marco_de_la_imagen(m, carta)
	var costas := c.get("costas") as MeshInstance2D
	m.comprobar(costas != null and costas.mesh != null, "la carta dibuja las costas de todo el archipiélago")
	var ven: Rect2 = c.call("interior")
	var pantalla := arbol.root.get_visible_rect().size
	m.mayor_que(ven.get_area() / (pantalla.x * pantalla.y), 0.5,
		"la ventana de la carta ocupa la mayor parte de la pantalla (fracción)")

	var b := UtilesPruebas.barco(arbol)
	var marca := c.get("marca") as Control
	if b == null or not m.comprobar(marca != null and marca.visible, "la marca del barco se ve"):
		return
	var xz := Vector2(b.global_position.x, b.global_position.z)
	m.menor_que(marca.global_position.distance_to(ven.get_center()), 2.0,
		"al abrirla, la carta se centra en el barco (px)")
	var proa := -b.global_transform.basis.z
	var marca_proa := Vector2(0, -1).rotated(marca.rotation)
	m.menor_que(absf(rad_to_deg(marca_proa.angle_to(Vector2(proa.x, proa.z).normalized()))), 2.0,
		"y la marca apunta a su proa (grados)")

	# La rosa de los vientos: pequeña, dentro de la ventana y quieta en su esquina.
	var rosa := c.get("rosa") as Control
	var rosa_antes := Vector2.ZERO
	if m.comprobar(rosa != null and rosa.visible, "la carta lleva su rosa de los vientos"):
		var rr := rosa.get_global_rect()
		m.comprobar(ven.encloses(rr), "dentro de la ventana", "%s en %s" % [str(rr), str(ven)])
		m.menor_que(rr.size.y / ven.size.y, 0.2, "y pequeña (fracción del alto de la ventana)")
		m.comprobar(rr.get_center().x > ven.get_center().x + ven.size.x * 0.3
			or rr.get_center().x < ven.get_center().x - ven.size.x * 0.3,
			"y arrimada a una esquina")
		rosa_antes = rr.position

	# Arrastrar: la carta va con el ratón. Arrastrar hacia la derecha trae lo que estaba a la
	# izquierda, así que el centro de la vista se mueve al revés que el ratón.
	var mpp: float = c.get("metros_por_pixel")
	var c0: Vector2 = c.get("vista_centro")
	var tiron := Vector2(120, -80)
	await _arrastrar(arbol, ven.get_center(), tiron)
	var c1: Vector2 = c.get("vista_centro")
	m.casi(c1.distance_to(c0 - tiron * mpp), 0.0, mpp,
		"arrastrar desplaza la carta con el ratón (m)")
	xz = Vector2(b.global_position.x, b.global_position.z)
	var esperado := ven.get_center() + (xz - c1) / mpp
	m.menor_que(marca.global_position.distance_to(esperado), 2.0,
		"y la marca del barco sigue sobre el barco (px)")
	if rosa != null:
		m.casi(rosa.get_global_rect().position.distance_to(rosa_antes), 0.0, 0.5,
			"y la rosa no se mueve con la carta (px)")

	# La rueda acerca, y el punto que está bajo el ratón no se mueve.
	var p := ven.get_center() + Vector2(150, 60)
	var bajo := c1 + (p - ven.get_center()) * mpp
	await _rueda(arbol, p, MOUSE_BUTTON_WHEEL_UP)
	var mpp2: float = c.get("metros_por_pixel")
	var c2: Vector2 = c.get("vista_centro")
	m.menor_que(mpp2, mpp * 0.95, "la rueda hacia arriba acerca la carta (m por píxel)")
	m.menor_que((c2 + (p - ven.get_center()) * mpp2).distance_to(bajo), mpp2 * 2.0,
		"y lo que está bajo el ratón se queda bajo el ratón (m)")
	await _rueda(arbol, p, MOUSE_BUTTON_WHEEL_DOWN)
	m.casi(float(c.get("metros_por_pixel")), mpp, mpp * 0.01, "y hacia abajo vuelve a alejarla")

	# No se puede arrastrar la carta fuera del mundo.
	await _arrastrar(arbol, ven.get_center(), Vector2(-4000, 3000))
	m.comprobar(arch.mundo.grow(1.0).has_point(c.get("vista_centro")),
		"arrastrar no saca la vista del mundo", str(c.get("vista_centro")))

	await UtilesPruebas.tecla(arbol, KEY_M)
	await arbol.process_frame
	m.comprobar(not bool(c.get("abierta")), "M la vuelve a cerrar")
	m.comprobar(Input.mouse_mode == raton_antes, "y el ratón vuelve a como estaba")
	# Y al volver a abrirla está otra vez sobre el barco, no donde se dejó arrastrada. (Al principio
	# el barco está casi en el centro del mundo, así que la primera apertura no lo distingue: esta sí,
	# porque la vista se ha llevado al borde.)
	await UtilesPruebas.tecla(arbol, KEY_M)
	await arbol.process_frame
	xz = Vector2(b.global_position.x, b.global_position.z)
	m.casi((c.get("vista_centro") as Vector2).distance_to(xz), 0.0, mpp * 2.0,
		"al reabrirla vuelve a centrarse en el barco (m)")
	await UtilesPruebas.tecla(arbol, KEY_M)
	await arbol.process_frame

	# Navegando lejos, el origen flotante RECENTRA el mundo cada 2 km: el barco vuelve a coordenadas
	# locales cerca de cero sin moverse de su sitio absoluto. La carta tiene que seguir mostrándolo
	# donde está de verdad. El usuario lo vio el 18-10-2026: rumbo a una isla del sur, al rato la
	# carta "volvía" a la salida. Se fuerza un recentrado de 3 km y se compara con lo ABSOLUTO.
	var org := arbol.root.get_node_or_null("Origen")
	if org != null:
		var antes: Vector3 = org.a_global(b.global_position)
		org.recentrar(Vector3(3000, 0, 0))
		await arbol.physics_frame
		await UtilesPruebas.tecla(arbol, KEY_M)
		await arbol.process_frame
		await arbol.process_frame
		m.casi((c.get("vista_centro") as Vector2).distance_to(Vector2(antes.x, antes.z)), 0.0, mpp * 2.0,
			"tras un recentrado del mundo, la carta sigue sobre el barco ABSOLUTO (m)")
		m.menor_que(marca.global_position.distance_to(ven.get_center()), 2.0,
			"y la marca también (px)")
		await UtilesPruebas.tecla(arbol, KEY_M)
		await arbol.process_frame
		org.recentrar(Vector3(-3000, 0, 0))
		await arbol.physics_frame


## Las flechas del viento: junto al barco, fuera de su casco y a ras de agua, también después de
## que el origen flotante recentre el mundo. El usuario vio las dos cosas el 18-10-2026: se
## perdían al rato de navegar, y con la balandra caían encima del barco (la distancia era la de la
## lancha). Y la carta no se descuadra por recentrar muchas veces seguidas.
static func _flechas(m: MarcoPruebas, arbol: SceneTree) -> void:
	var f := arbol.get_first_node_in_group("flechas_viento") as MultiMeshInstance3D
	var b := UtilesPruebas.barco(arbol)
	if not m.comprobar(f != null and f.multimesh != null and b != null, "hay flechas del viento"):
		return
	var sil: Dictionary = b.call("silueta_de_flotacion")
	var media_eslora := (float(sil["hi"]) - float(sil["lo"])) * 0.5
	var tam: float = f.get("tam")
	var org := arbol.root.get_node_or_null("Origen")
	for paso in ["al empezar", "tras recentrar 3 km"]:
		if paso != "al empezar" and org != null:
			org.recentrar(Vector3(3000, 0, 0))
		for i in 3:
			await arbol.process_frame
		var p := f.global_transform * f.multimesh.get_instance_transform(0).origin
		var d := Vector2(p.x - b.global_position.x, p.z - b.global_position.z).length()
		m.mayor_que(d, media_eslora + tam * 0.5, "%s, las flechas no caen sobre el casco (m)" % paso,
			"media eslora %.1f" % media_eslora)
		m.menor_que(d, media_eslora + tam * 3.0, "%s, y están junto a él (m)" % paso)
		m.casi(p.y, Oleaje.nivel + float(f.get("altura")), 0.05, "%s, y a ras de agua (m)" % paso)
	if org != null:
		org.recentrar(Vector3(-3000, 0, 0))
		await arbol.physics_frame

	# Muchos recentrados seguidos: 40 de 2 km, 80 km de navegación. La posición absoluta del barco
	# es origen (metros enteros, doble precisión) + local (pequeña): no tiene por qué derivar.
	var c := arbol.get_first_node_in_group("carta")
	if org == null or c == null:
		return
	# Un marcador QUIETO en el mundo: el barco navega entre recentrado y recentrado y su posición
	# cambia de verdad, así que la deriva se mide en algo que no se mueve.
	var quieto := Node3D.new()
	arbol.current_scene.add_child(quieto)
	quieto.global_position = Vector3(123.4, 0, 567.8)
	var antes: Vector3 = org.a_global(quieto.global_position)
	for i in 40:
		org.recentrar(Vector3(2000, 0, 0))
		await arbol.physics_frame
	var despues: Vector3 = org.a_global(quieto.global_position)
	m.casi(Vector2(despues.x, despues.z).distance_to(Vector2(antes.x, antes.z)), 0.0, 0.01,
		"tras 40 recentrados (80 km) un punto quieto sigue en su sitio absoluto (m)")
	quieto.queue_free()
	await UtilesPruebas.tecla(arbol, KEY_M)
	await arbol.process_frame
	await arbol.process_frame
	var ahora: Vector3 = org.a_global(b.global_position)
	m.casi((c.get("vista_centro") as Vector2).distance_to(Vector2(ahora.x, ahora.z)), 0.0, 0.05,
		"y la carta sigue sobre el barco absoluto (m)")
	await UtilesPruebas.tecla(arbol, KEY_M)
	await arbol.process_frame
	for i in 40:
		org.recentrar(Vector3(-2000, 0, 0))
		await arbol.physics_frame

## A pie la carta marca al PERSONAJE, con su orientación, y sigue marcando el barco para saber dónde
## quedó fondeado. Se abre centrada en el personaje, que es quien tiene que orientarse. Las dos
## marcas van en ABSOLUTO: se fuerza un recentrado de 3 km con el personaje lejos del barco y se
## comparan con lo que había antes, porque leída la posición en escena tal cual la marca se iría
## con el recentrado.
static func _carta_a_pie(m: MarcoPruebas, arbol: SceneTree) -> void:
	var c := arbol.get_first_node_in_group("carta")
	var b := UtilesPruebas.barco(arbol)
	var o := arbol.root.get_node_or_null("Origen")
	if not m.comprobar(c != null and b != null and o != null, "hay carta, barco y origen"):
		return
	await UtilesPruebas.al_timon(arbol)
	b.call("set_ancla", true)
	await UtilesPruebas.tecla(arbol, KEY_F)
	for i in 30:
		await arbol.physics_frame
	var j := b.get("_jugador") as Node3D
	if not m.comprobar(j != null, "el personaje baja a cubierta con F"):
		return
	# Fuera del barco, a 400 m y mirando a un rumbo que no es el de la proa. Quieto.
	b.call("hombre_al_agua", j)
	j.set_physics_process(false)
	j.global_position = b.global_position + Vector3(260.0, 0.0, -305.0)
	j.global_rotation = Vector3(0.0, b.global_rotation.y + deg_to_rad(130.0), 0.0)
	await arbol.physics_frame
	var pj: Vector3 = o.a_global(j.global_position)
	var pb: Vector3 = o.a_global(b.global_position)
	for paso in ["al abrirla", "tras recentrar 3 km"]:
		if paso != "al abrirla":
			o.recentrar(Vector3(3000, 0, 0))
			await arbol.physics_frame
		await UtilesPruebas.tecla(arbol, KEY_M)
		await arbol.process_frame
		await arbol.process_frame
		var mpp: float = c.get("metros_por_pixel")
		var vista: Vector2 = c.get("vista_centro")
		var centro: Vector2 = (c.call("interior") as Rect2).get_center()
		var en_pantalla := func(p: Vector3) -> Vector2:
			return centro + (Vector2(p.x, p.z) - vista) / mpp
		m.casi(vista.distance_to(Vector2(pj.x, pj.z)), 0.0, mpp * 2.0,
			"a pie, %s la carta se centra en el personaje (m)" % paso)
		var mj := c.get("marca_jugador") as Control
		if m.comprobar(mj != null and mj.is_visible_in_tree(), "%s, la carta marca al personaje" % paso):
			m.menor_que(mj.global_position.distance_to(en_pantalla.call(pj)), 2.0,
				"%s, la marca del personaje está en su posición absoluta (px)" % paso)
			var mira := -j.global_transform.basis.z
			var giro := rad_to_deg(Vector2(0, -1).angle_to(Vector2(mira.x, mira.z)))
			m.menor_que(absf(wrapf(mj.rotation_degrees - giro, -180.0, 180.0)), 1.0,
				"%s, y apunta hacia donde mira (grados)" % paso)
		var mb := c.get("marca") as Control
		m.comprobar(mb != null and mb.is_visible_in_tree(), "%s, el barco sigue marcado" % paso)
		if mb != null:
			m.menor_que(mb.global_position.distance_to(en_pantalla.call(pb)), 2.0,
				"%s, donde quedó fondeado (px)" % paso)
		await UtilesPruebas.tecla(arbol, KEY_M)
		await arbol.process_frame
	# Al timón: la carta vuelve a ser del barco y la marca del personaje se va.
	await UtilesPruebas.tecla(arbol, KEY_F)
	for i in 10:
		await arbol.process_frame
	await UtilesPruebas.tecla(arbol, KEY_M)
	await arbol.process_frame
	var mj2 := c.get("marca_jugador") as Control
	m.comprobar(mj2 == null or not mj2.is_visible_in_tree(), "al timón, la carta no marca al personaje")
	pb = o.a_global(b.global_position)
	m.casi((c.get("vista_centro") as Vector2).distance_to(Vector2(pb.x, pb.z)), 0.0,
		float(c.get("metros_por_pixel")) * 2.0, "y vuelve a centrarse en el barco (m)")
	await UtilesPruebas.tecla(arbol, KEY_M)
	await arbol.process_frame
	o.recentrar(Vector3(-3000, 0, 0))
	await arbol.physics_frame
	b.call("set_ancla", false)


static func _arrastrar(arbol: SceneTree, desde: Vector2, cuanto: Vector2) -> void:
	var pos := desde
	_boton(MOUSE_BUTTON_LEFT, true, pos)
	await arbol.process_frame
	for i in 4:
		var mv := InputEventMouseMotion.new()
		mv.relative = cuanto / 4.0
		pos += cuanto / 4.0
		mv.position = pos
		mv.global_position = pos
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(mv)
		await arbol.process_frame
	_boton(MOUSE_BUTTON_LEFT, false, pos)
	await arbol.process_frame
	await arbol.process_frame


static func _rueda(arbol: SceneTree, donde: Vector2, boton: MouseButton) -> void:
	_boton(boton, true, donde)
	_boton(boton, false, donde)
	await arbol.process_frame
	await arbol.process_frame


static func _boton(boton: MouseButton, pulsado: bool, donde: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = boton
	e.pressed = pulsado
	e.position = donde
	e.global_position = donde
	Input.parse_input_event(e)


## Que el interior del marco (`Carta.rect_interior`) caiga SOBRE la línea interior que está dibujada
## en la imagen. El marco se dibuja en nueve partes cortadas por ese rectángulo: si no cae en la
## línea, las esquinas se cortan por en medio del adorno y los lados se repiten descuadrados. Se
## mira en los píxeles: a lo largo de cada borde, en su tramo central, casi todo tiene que ser
## tinta; un píxel más adentro ya es mar.
static func _marco_de_la_imagen(m: MarcoPruebas, carta: Carta) -> void:
	if not m.comprobar(carta.marco != null, "la carta lleva su marco"):
		return
	var img := carta.marco.get_image()
	img.decompress()
	var r := Rect2i(carta.rect_interior)
	m.comprobar(Rect2i(Vector2i.ZERO, img.get_size()).encloses(r), "y su rectángulo cabe en ella",
		"%s en %s" % [str(r), str(img.get_size())])
	var bordes := {
		"izquierdo": [Vector2i(r.position.x, 0), Vector2i(0, 1)],
		"derecho": [Vector2i(r.end.x, 0), Vector2i(0, 1)],
		"superior": [Vector2i(0, r.position.y), Vector2i(1, 0)],
		"inferior": [Vector2i(0, r.end.y), Vector2i(1, 0)],
	}
	for nombre in bordes:
		var fijo: Vector2i = bordes[nombre][0]
		var dir: Vector2i = bordes[nombre][1]
		var lado := r.size.y if dir.y == 1 else r.size.x
		var inicio := r.position.y if dir.y == 1 else r.position.x
		var tinta := 0
		var n := 0
		for k in range(int(lado * 0.3), int(lado * 0.7)):
			var p := fijo + dir * (inicio + k)
			# El borde puede caer en cualquiera de los dos píxeles de grosor de la línea.
			var oscuro := false
			for d: int in [-1, 0, 1]:
				var q: Vector2i = p + Vector2i(dir.y, dir.x) * d
				if img.get_pixelv(q).get_luminance() < 0.62:
					oscuro = true
			tinta += 1 if oscuro else 0
			n += 1
		m.mayor_que(float(tinta) / n, 0.75,
			"el borde %s de la carta cae sobre la línea del marco (fracción de tinta)" % nombre)


## Deja pasar los frames que absorben lo que la prueba acaba de escribir en consola.
static func _sin_escribir(arbol: SceneTree) -> void:
	for i in 10:
		await arbol.process_frame


## La vegetación de las islas: sale del relieve de cada celda (altura, pendiente, orilla), va en
## `MultiMesh` por parcelas, y el gestor de tierra la pone y la quita por distancia sin tirones.
##
## Se mira en Tortola. A la vegetación se la llama por nombre de método, como al gestor: si falta,
## sale en rojo la comprobación y no cae el paquete.
static func _vegetacion(m: MarcoPruebas, arbol: SceneTree, arch: Archipielago) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	if not m.comprobar(g != null and g.get("relieve") != null, "hay relieve en el mundo"):
		return
	var rel: Object = g.get("relieve")
	var t := 0.0
	while t < 10.0 and not bool(rel.call("listo")):
		await arbol.process_frame
		t += arbol.root.get_process_delta_time()
	var veg: Object = g.get("vegetacion")
	if not m.comprobar(veg != null and veg.has_method("poblar"), "el gestor de tierra tiene vegetación"):
		return
	var tor := _isla(arch, "Tortola")
	if not m.comprobar(tor != null, "Tortola está en el archipiélago"):
		return
	# La celda de Tortola con más tierra: la de su centro puede caer en una ensenada.
	var c := Vector2i.ZERO
	var mas := -1
	var lim := tor.limites()
	var c0: Vector2i = rel.call("celda_de", lim.position)
	var c1: Vector2i = rel.call("celda_de", lim.end)
	for cz in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var cc := Vector2i(cx, cz)
			if not bool(rel.call("tiene", cc)):
				continue
			var hh: PackedFloat32Array = rel.call("leer", cc)
			var n := 0
			for k in range(0, hh.size(), 7):
				n += 1 if hh[k] > 1.0 else 0
			if n > mas:
				mas = n
				c = cc

	# Determinista: la misma celda da siempre las mismas plantas (se regenera al volver).
	var a: Dictionary = veg.call("poblar", rel, c)
	var b: Dictionary = veg.call("poblar", rel, c)
	var pts: PackedVector3Array = a.get("puntos", PackedVector3Array())
	var esp: PackedByteArray = a.get("especies", PackedByteArray())
	m.comprobar(pts.size() > 0 and pts == b.get("puntos") and esp == b.get("especies"),
		"la vegetación de una celda es determinista", "%d plantas en %s" % [pts.size(), c])
	if pts.is_empty():
		return

	# Las reglas, planta por planta, contra el relieve leído aparte. Los puntos van relativos a la
	# esquina de la celda, en altura sobre el agua en reposo.
	var esquina := Vector2(c.x, c.y) * float(rel.get("celda"))
	var cota_orilla := float(veg.get("cota_orilla"))
	var pend_max := float(veg.get("pendiente_max"))
	var al_aire := 0
	var hundidas := 0
	var donde_aire := ""
	var mojadas := 0
	var en_roca := 0
	var orilla_alta := 0
	var donde_orilla := ""
	var selva_baja := 0
	var fuera := 0
	var cuenta := PackedInt32Array([0, 0, 0, 0])
	for i in pts.size():
		var p := pts[i]
		var q := esquina + Vector2(p.x, p.z)
		var h := float(rel.call("altura_en", q))
		# El pie ENTERRADO (el usuario, 14-11-2026: en las pendientes se veían raíces y tronco huecos): en
		# todo el pie de la planta (su radio medido en su modelo, por debajo de 0,3 m, al tamaño más grande)
		# el suelo queda por encima de su base. Y no más hundida de lo que pide su pie.
		var rp: float = _pie_modelo(veg.call("malla", esp[i])) * float(veg.get("escala")) * 1.25
		var suelo_bajo := h
		for k in 24:
			var ang := TAU * (k + 0.5) / 24.0
			suelo_bajo = minf(suelo_bajo, float(rel.call("altura_en", q + Vector2(cos(ang), sin(ang)) * rp)))
		if suelo_bajo < p.y - 0.02:
			al_aire += 1
			donde_aire = "%s a %.2f m sobre el suelo (pie %.1f m)" % [esp[i], p.y - suelo_bajo, rp]
		hundidas += 1 if p.y < suelo_bajo - 0.4 else 0
		mojadas += 1 if h < 0.3 else 0
		var hx := float(rel.call("altura_en", q + Vector2(4, 0))) - float(rel.call("altura_en", q - Vector2(4, 0)))
		var hz := float(rel.call("altura_en", q + Vector2(0, 4))) - float(rel.call("altura_en", q - Vector2(0, 4)))
		var pend := 1.0 - Vector3(-hx, 16.0, -hz).normalized().y
		en_roca += 1 if pend > pend_max + 0.05 else 0
		var e := esp[i]
		cuenta[mini(e, 3)] += 1
		# Zonas (el usuario, 14-11-2026): palmeras y uva de playa en la PLAYA, donde el suelo es arena, no
		# en la hierba; el manglar en lo bajo y llano DETRÁS de la playa, no en la orilla; la selva, fuera
		# de la playa. La arena, la que pinta la tierra (`arena_en`, el `m_arena` de `tierra.gdshader`).
		var arena := float(veg.call("arena_en", q, h))
		var al_mar := _al_mar(rel, q) if e == Vegetacion.PALMERA or e == Vegetacion.MATORRAL or e == Vegetacion.MANGLE else 0.0
		var mal := ((e == Vegetacion.PALMERA or e == Vegetacion.MATORRAL) and (arena < 0.4 or al_mar > float(veg.get("ancho_playa")) + 8.0)) \
			or (e == Vegetacion.MANGLE and ((arena > 0.6 and al_mar < float(veg.get("ancho_playa")) - 8.0) \
				or h > float(veg.get("cota_mangle")) + 0.3))
		if mal:
			orilla_alta += 1
			donde_orilla = "especie %d en %s: %.2f m, arena %.2f, mar a %.0f m" % [e, q, h, arena, al_mar]
		selva_baja += 1 if e == Vegetacion.SELVA and arena > 0.6 else 0
		fuera += 1 if p.x < 0.0 or p.z < 0.0 or p.x > 1000.0 or p.z > 1000.0 else 0
	m.comprobar(al_aire == 0, "cada planta tiene el pie enterrado, también en pendiente", "%d al aire; %s" % [al_aire, donde_aire])
	m.comprobar(hundidas == 0, "y ninguna se hunde más de lo que pide su pie", str(hundidas))
	m.comprobar(mojadas == 0, "ninguna planta en el agua", str(mojadas))
	m.menor_que(float(en_roca) / pts.size(), 0.01, "nada en la roca empinada (fracción)")
	m.comprobar(orilla_alta == 0, "palmeras y uva en la arena, y el manglar detrás de la playa", "%d; %s" % [orilla_alta, donde_orilla])
	m.comprobar(selva_baja == 0, "la selva no baja a la playa", str(selva_baja))
	m.comprobar(fuera == 0, "todas dentro de su celda", str(fuera))
	# La uva de playa crece en la ORILLA, entre las palmeras. Antes solo salía en lo empinado y a 1/12
	# las laderas son suaves: en Tortola, ninguna (el usuario no encontró ni una en el juego).
	var uva_orilla := 0
	var uva_fuera := 0
	for i in pts.size():
		var qq := esquina + Vector2(pts[i].x, pts[i].z)
		var en_arena := float(veg.call("arena_en", qq, float(rel.call("altura_en", qq)))) > 0.4
		uva_orilla += 1 if esp[i] == 3 and en_arena else 0
		uva_fuera += 1 if esp[i] == 3 and not en_arena else 0
	m.comprobar(cuenta[0] > 0 and cuenta[2] > 0 and cuenta[3] > 0, "Tortola tiene palmeras, selva y uva de playa",
		"palmera %d, mangle %d, selva %d, matorral %d" % [cuenta[0], cuenta[1], cuenta[2], cuenta[3]])
	m.mayor_que(float(uva_orilla), 20.0, "y la uva de playa sale en la orilla")
	m.casi(float(uva_fuera), 0.0, 0.5, "y nunca lejos de la playa (el usuario: ni en la hierba ni en las laderas)")
	# Densidad sobre la tierra emergida: ni calva ni más de lo que paga el presupuesto.
	var h_celda: PackedFloat32Array = rel.call("leer", c)
	var util := 0
	for k in h_celda.size():
		util += 1 if h_celda[k] > 0.3 else 0
	var km2 := util * pow(float(rel.get("paso")), 2) / 1e6
	m.casi(pts.size() / maxf(km2, 1e-3), 12000.0, 9000.0, "densidad de plantas sobre tierra (por km²)",
		"%.2f km² de tierra" % km2)
	m.menor_que(pts.size() * 64.0 / 1048576.0, 1.5, "los datos de una celda caben en poca memoria (MB)")

	# El gestor la pone al acercarse y la quita al alejarse, sin tirones.
	var foco := Node3D.new()
	arbol.current_scene.add_child(foco)
	g.set("foco", foco)
	var o := arbol.root.get_node_or_null("Origen")
	var centro := esquina + Vector2(500, 500)
	var local := Vector3(centro.x, 0, centro.y) - (Vector3(o.x, 0, o.z) if o != null else Vector3.ZERO)
	foco.global_position = local + Vector3(30000, 0, 0)
	for i in 40:
		await arbol.process_frame
	m.comprobar(g.call("estado_vegetacion", c) == "fuera", "lejos, la celda no tiene vegetación",
		str(g.call("estado_vegetacion", c)))
	await _sin_escribir(arbol)
	foco.global_position = local
	var peor := 0.0
	var u := Time.get_ticks_usec()
	t = 0.0
	# Reloj de PARED: el delta del motor sale suavizado al refresco y esconde los tirones (memoria
	# presupuesto-mundo). Se espera a que entre la vegetación de TODO el radio, no solo la de aquí.
	while t < 20.0 and not (g.call("estado_vegetacion", c) == "cargada" and bool(g.call("al_dia"))):
		await arbol.process_frame
		var u1 := Time.get_ticks_usec()
		var dt := (u1 - u) / 1e6
		u = u1
		if t > 0.5:
			peor = maxf(peor, dt)
		t += dt
	m.comprobar(g.call("estado_vegetacion", c) == "cargada", "al acercarse, la celda se puebla", "%.2f s" % t)
	m.menor_que(peor * 1000.0, 20.0, "y poblar todo el radio no da tirones (ms del peor frame, pared)")
	var nodo := g.call("vegetacion_celda", c) as Node3D
	if m.comprobar(nodo != null and nodo.is_inside_tree(), "sus plantas están en el mundo"):
		var cerca := 0
		var impostores := 0
		var cerca_mal := 0
		var imp_mal := 0
		var grandes := 0
		var inst := 0
		var sombra_lejos := 0
		var imp_empieza := 0
		var nodos_hojas := 0
		var hojas_con_sombra := 0
		var hojas_mal := 0
		var de_tarjetas := []
		var de_hojas := []
		for e in Vegetacion.ESPECIES:
			de_tarjetas.append(veg.call("malla", e))
			if veg.has_method("malla_hojas") and veg.call("malla_hojas", e) != null:
				de_hojas.append(veg.call("malla_hojas", e))
		var tope_hojas := float(veg.get("distancia_hojas")) + 89.0 if veg.get("distancia_hojas") != null else 0.0
		for mmi in nodo.find_children("*", "MultiMeshInstance3D", true, false):
			var mi := mmi as MultiMeshInstance3D
			var caja := mi.multimesh.get_aabb()
			grandes += 1 if maxf(caja.size.x, caja.size.z) > 600.0 else 0
			# Impostor o malla se distingue por la malla, no por dónde empieza: las de cerca van en dos
			# tramos (con sombra hasta ~150 m y sin ella hasta 400) que comparten el mismo MultiMesh.
			if mi.multimesh.mesh != veg.call("malla_impostor"):
				cerca += 1
				# Las plantas, una vez: el nodo con sombra y el de sin ella comparten su MultiMesh, y el de
				# hojas sueltas lleva las mismas plantas con otra malla.
				if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and mi.multimesh.mesh in de_tarjetas:
					inst += mi.multimesh.instance_count
				if mi.multimesh.mesh in de_hojas:
					nodos_hojas += 1
					hojas_mal += 0 if mi.visibility_range_end <= tope_hojas + 0.5 else 1
					# La sombra de cerca la da el modelo de ramilletes, más barato (ver más abajo).
					hojas_con_sombra += 0 if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else 1
				cerca_mal += 0 if mi.visibility_range_end > 0.0 and mi.visibility_range_end <= 450.0 else 1
				# La sombra solo de cerca: hasta 400 m costaba +1,25 ms de GPU a pie de playa.
				sombra_lejos += 1 if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
					and mi.visibility_range_end > 340.0 else 0
			else:
				impostores += 1
				# La distancia de un nodo es la de su PARCELA (500 m): con el impostor empezando a 200 m,
				# dentro de una parcela cuyo centro quedaba lejos salían las imágenes junto a las mallas.
				imp_empieza += 1 if mi.visibility_range_begin > 0.0 else 0
				imp_mal += 0 if mi.visibility_range_end >= 2000.0 and mi.visibility_range_end <= 2600.0 \
					and mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else 1
		m.comprobar(cerca > 0 and cerca_mal == 0, "de cerca, mallas que se apagan antes de 450 m",
			"%d nodos, %d mal" % [cerca, cerca_mal])
		m.comprobar(impostores > 0 and imp_mal == 0, "a media distancia, impostores sin sombra hasta ~2,5 km",
			"%d nodos, %d mal" % [impostores, imp_mal])
		m.comprobar(grandes == 0, "troceada en parcelas (para que se recorte por distancia)", str(grandes))
		m.comprobar(sombra_lejos == 0, "las plantas solo dan sombra de cerca (hasta ~150 m)",
			"%d nodos con sombra más allá de 340 m (el tope del nodo lleva la media diagonal de su parcela)" % sombra_lejos)
		# Sombra con un modelo más simple que el que se ve (lo hacen así las herramientas de vegetación,
		# p. ej. Simplygon): de 0 a `distancia_hojas` la proyecta el modelo de ramilletes, invisible ahí,
		# y no el de hojas sueltas. La sombra era lo más caro del bosque (~1,6 de 5,2 ms, 24-10-2026).
		var sombra_cerca := true
		for e in range(1, 4):
			var v = (veg.call("material_planta", e) as ShaderMaterial).get_shader_parameter("sombra_cerca")
			sombra_cerca = sombra_cerca and v != null and bool(v)
		m.comprobar(nodos_hojas > 0 and hojas_con_sombra == 0 and sombra_cerca,
			"de cerca, la sombra la da el modelo de ramilletes y no el de hojas sueltas",
			"%d nodos de hojas con sombra" % hojas_con_sombra)
		m.comprobar(nodos_hojas > 0 and hojas_mal == 0, "de muy cerca, las hojas sueltas, solo hasta su distancia",
			"%d nodos, %d mal" % [nodos_hojas, hojas_mal])
		m.comprobar(imp_empieza == 0, "el impostor no depende de lo lejos que esté su parcela",
			"%d nodos de impostor que empiezan lejos" % imp_empieza)
		m.comprobar(inst == pts.size(), "el gestor pone las mismas plantas que salen de la celda",
			"%d de %d" % [inst, pts.size()])

	# Shaders: se hunden con la curvatura y se mecen con el viento, y la tierra lejana pinta la selva
	# que ya no se dibuja con las mismas reglas.
	var mats: Array = veg.call("materiales")
	var radio_ok := not mats.is_empty()
	var viento_ok := not mats.is_empty()
	var vw := Vector2(Viento.direccion.x, Viento.direccion.z) * Viento.fuerza
	for mat in mats:
		radio_ok = radio_ok and absf(float(mat.get_shader_parameter("radio_tierra")) - Horizonte.radio_tierra) < 1.0
		var v: Vector2 = mat.get_shader_parameter("viento")
		viento_ok = viento_ok and v.distance_to(vw) < 0.2
	m.comprobar(radio_ok, "las plantas se hunden con el mismo radio que el agua y el barco")
	# Los relevos van PLANTA A PLANTA, en el shader, y encajan: la malla con sombra acaba donde empieza
	# la de sin sombra, y esta donde empieza el impostor.
	var cerca_m := float(veg.get("distancia_cerca"))
	var sombra_m := float(veg.get("distancia_sombra"))
	var casi := func(mat: ShaderMaterial, p: String, v: float) -> bool:
		var x = mat.get_shader_parameter(p) if mat != null else null
		return x != null and absf(float(x) - v) < 0.01
	var relevo: bool = veg.has_method("material_planta_lejos") \
		and casi.call(veg.call("material_impostor"), "desde", cerca_m)
	if veg.has_method("material_planta_lejos"):
		for e in Vegetacion.ESPECIES:
			relevo = relevo and casi.call(veg.call("material_planta", e), "hasta", sombra_m) \
				and casi.call(veg.call("material_planta_lejos", e), "desde", sombra_m) \
				and casi.call(veg.call("material_planta_lejos", e), "hasta", cerca_m)
	m.comprobar(relevo, "malla e impostor se relevan planta a planta (sombra hasta %.0f m, malla hasta %.0f)"
		% [sombra_m, cerca_m])
	m.comprobar(viento_ok, "y se mecen con el viento de `Viento`")
	var mt := g.get("material") as ShaderMaterial
	m.comprobar(mt != null and mt.get_shader_parameter("cota_orilla") != null
		and absf(float(mt.get_shader_parameter("cota_orilla")) - cota_orilla) < 1e-4
		and absf(float(mt.get_shader_parameter("pendiente_max_plantas")) - pend_max) < 1e-4,
		"la tierra lejana pinta la selva con las mismas reglas")

	await _sin_escribir(arbol)
	foco.global_position = local + Vector3(30000, 0, 0)
	t = 0.0
	peor = 0.0
	u = Time.get_ticks_usec()
	while t < 10.0 and g.call("estado_vegetacion", c) != "fuera":
		await arbol.process_frame
		var u1 := Time.get_ticks_usec()
		var dt := (u1 - u) / 1e6
		u = u1
		peor = maxf(peor, dt)
		t += dt
	m.comprobar(g.call("estado_vegetacion", c) == "fuera", "al alejarse, la vegetación se suelta", "%.2f s" % t)
	# Sus nodos se liberan poco a poco en los frames siguientes (de golpe daba un frame de 20 ms), y
	# esos frames también cuentan para los tirones.
	var t_lib := 0.0
	while t_lib < 5.0 and nodo != null and is_instance_valid(nodo):
		await arbol.process_frame
		var u1 := Time.get_ticks_usec()
		var dt := (u1 - u) / 1e6
		u = u1
		peor = maxf(peor, dt)
		t_lib += dt
	m.comprobar(nodo == null or not is_instance_valid(nodo), "y sus nodos se liberan", "%.2f s" % t_lib)
	m.menor_que(peor * 1000.0, 20.0, "y soltarla no da tirones (ms del peor frame, pared)")
	g.set("foco", null)
	foco.queue_free()
	await arbol.process_frame


## La palmera de verdad (no el marcador): tronco de geometría y frondas en TARJETA, planos con una
## textura recortada por transparencia, que es como se hacen las plantas en un juego. Una copa
## sólida de pocos polígonos es una bola con bultos; una de 20.000 no cabe con miles de plantas cerca.
static func _palmera(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var veg: Object = g.get("vegetacion") if g != null else null
	if not m.comprobar(veg != null and veg.has_method("malla"), "hay vegetación en el mundo"):
		return
	var malla := veg.call("malla", 0) as Mesh
	m.comprobar(malla != null and malla.resource_path.contains("palmera"),
		"la palmera es su modelo, no el marcador", malla.resource_path if malla != null else "")
	if malla == null:
		return
	var tris := 0
	var min_y := INF
	var max_y := -INF
	var meneo_pie := 0.0
	var meneo_max := 0.0
	var con_uv := true
	for s in malla.get_surface_count():
		var arr := malla.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix = arr[Mesh.ARRAY_INDEX]
		tris += (ix.size() if ix != null else v.size()) / 3
		var col = arr[Mesh.ARRAY_COLOR]
		con_uv = con_uv and arr[Mesh.ARRAY_TEX_UV] != null
		for k in v.size():
			min_y = minf(min_y, v[k].y)
			max_y = maxf(max_y, v[k].y)
			if col != null:
				if v[k].y < 1.0:
					meneo_pie = maxf(meneo_pie, (col as PackedColorArray)[k].a)
				meneo_max = maxf(meneo_max, (col as PackedColorArray)[k].a)
	# 700 y no 600: el 23-10-2026 el usuario eligió gastar ~130 triángulos más en que los cocos sean
	# redondos (eran octaedros). El tope es un presupuesto, no una medida.
	m.menor_que(float(tris), 700.0, "la palmera es ligera (triángulos)")
	m.casi(max_y - min_y, 10.0, 1.5, "mide lo que una palmera real (m, a escala 1)")
	m.casi(min_y, 0.0, 0.05, "con el pie en el origen (m)")
	m.menor_que(meneo_pie, 0.05, "el pie no se mece (alfa del color de vértice)")
	m.mayor_que(meneo_max, 0.8, "y la punta de las frondas sí")
	m.comprobar(con_uv, "lleva UV para su textura")
	# El tronco, redondo a la luz: en un mismo punto todas las esquinas llevan la misma normal. Con
	# normales planas cada cara del heptágono se ve de un color (~51° entre vecinas). El tronco se
	# reconoce por su meneo (alfa < 0,5; las frondas van de 0,6 arriba y los cocos a 0,55), no por la
	# altura: con la copa medida de la imagen de Meshy las secas cuelgan hasta ~4,7 m, y el raquis de
	# una fronda plana, con dos normales en el mismo punto, daba 8°.
	var por_punto := {}
	var peor_ang := 0.0
	for s in malla.get_surface_count():
		var arr := malla.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var col_t = arr[Mesh.ARRAY_COLOR]
		for k in v.size():
			if col_t == null or (col_t as PackedColorArray)[k].a >= 0.5 or v[k].y < 0.3:
				continue
			var clave := Vector3i((v[k] * 1000.0).round())
			if por_punto.has(clave):
				peor_ang = maxf(peor_ang, rad_to_deg((por_punto[clave] as Vector3).angle_to(nor[k])))
			else:
				por_punto[clave] = nor[k]
	m.menor_que(peor_ang, 5.0, "el tronco se ve redondo, sin caras (° entre normales en un mismo punto)")
	# Los cocos, ovoides y no octaedros: se reconocen por su meneo (alfa 0,55). Un octaedro son 6
	# puntos; un ovoide de 6 lados y dos anillos, 14.
	var cocos := {}
	for s in malla.get_surface_count():
		var arr := malla.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var col = arr[Mesh.ARRAY_COLOR]
		if col == null:
			continue
		for k in v.size():
			if absf((col as PackedColorArray)[k].a - 0.55) < 0.002:
				cocos[Vector3i((v[k] * 1000.0).round())] = true
	m.mayor_que(float(cocos.size()), 100.0, "los cocos son redondos (puntos de sus mallas)")
	# Las frondas recortadas: su material lleva textura con mucha transparencia.
	var mat: ShaderMaterial = veg.call("material_planta", 0) if veg.has_method("material_planta") else null
	var tex: Texture2D = mat.get_shader_parameter("textura") if mat != null else null
	var hueco := 0.0
	if tex != null:
		var img := tex.get_image()
		if img.is_compressed():
			img.decompress()
		var n := 0
		for y in range(0, img.get_height(), 4):
			for x in range(0, img.get_width(), 4):
				n += 1
				hueco += 1.0 if img.get_pixel(x, y).a < 0.5 else 0.0
		hueco /= maxf(n, 1)
	m.mayor_que(hueco, 0.2, "las frondas son tarjetas recortadas (fracción transparente de la textura)")

	# Los impostores son imágenes de Meshy sin el fondo blanco, una columna del atlas por especie. Que
	# no quede ribete blanco (lo opaco casi blanco es fondo mal recortado), que la planta llene su
	# columna, y que NO SE DEFORME: el plano del impostor mide ANCHO × ALTO y la columna es siempre de
	# 1:2, así que la imagen tiene que tener la proporción del plano (la columna la aprieta y el plano
	# la vuelve a abrir). Con la del mangle metida tal cual en una columna de palmera salía tres veces
	# más ancha. Las especies que aún no tienen imagen no se miran.
	var mi_imp: ShaderMaterial = veg.call("material_impostor") if veg.has_method("material_impostor") else null
	var atlas: Texture2D = mi_imp.get_shader_parameter("atlas") if mi_imp != null else null
	var imps: Array = veg.get("impostores") if veg.get("impostores") != null else []
	var consts: Dictionary = veg.get_script().get_script_constant_map()
	var nombres := ["palmera", "mangle", "selva", "matorral"]
	var img_atlas: Image = null
	if atlas != null:
		img_atlas = atlas.get_image()
		if img_atlas.is_compressed():
			img_atlas.decompress()
	for e in nombres.size():
		var nombre: String = nombres[e]
		if not m.comprobar(e < imps.size() and imps[e] != null, "%s: tiene su imagen de impostor" % nombre):
			continue
		var t := imps[e] as Texture2D
		var prop := float(t.get_width()) / t.get_height()
		var plano: float = float(consts["ANCHO"][e]) / float(consts["ALTO"][e])
		m.casi(prop, plano, plano * 0.05, "%s: la imagen tiene la proporción de su plano (ancho / alto)" % nombre)
		var lleno := 0.0
		var blanco := 0.0
		if img_atlas != null:
			var w := img_atlas.get_width() / 4
			var n := 0
			var opacos := 0
			for y in range(0, img_atlas.get_height(), 2):
				for x in range(e * w, (e + 1) * w, 2):
					n += 1
					var c := img_atlas.get_pixel(x, y)
					if c.a >= 0.5:
						opacos += 1
						blanco += 1.0 if minf(c.r, minf(c.g, c.b)) > 0.85 else 0.0
			lleno = float(opacos) / maxf(n, 1)
			blanco /= maxf(opacos, 1)
		m.casi(lleno, 0.4, 0.3, "%s: la planta llena su columna del atlas (fracción opaca)" % nombre)
		m.menor_que(blanco, 0.02, "%s: sin ribete del fondo blanco (fracción de lo opaco casi blanco)" % nombre)


## La palma real (el usuario, 3-11-2026): quinta especie, hecha por `blender_src/palmera.py -- real` desde
## las imágenes de Meshy como el cocotero. Sale en lo ABIERTO de las laderas (donde la selva es rala)
## con el número al azar que la selva no usa: ninguna planta de las que ya había cambia de sitio.
static func _palma_real(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var veg: Vegetacion = g.get("vegetacion") if g != null else null
	if not m.comprobar(veg != null, "hay vegetación en el mundo"):
		return
	var consts: Dictionary = veg.get_script().get_script_constant_map()
	if not m.comprobar(consts.has("PALMA_REAL") and consts.has("ESPECIES") and int(consts["ESPECIES"]) > int(consts["PALMA_REAL"]),
			"la palma real es una especie más"):
		return
	var e: int = consts["PALMA_REAL"]
	var malla := veg.malla(e)
	if not m.comprobar(malla != null and malla.resource_path.contains("palma_real"),
			"palma real: es su modelo, no el marcador", malla.resource_path if malla != null else ""):
		return
	var tris := 0
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	var meneo_pie := 0.0
	var meneo_max := 0.0
	var por_punto := {}
	var peor_ang := 0.0
	for s in malla.get_surface_count():
		var arr := malla.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var ix = arr[Mesh.ARRAY_INDEX]
		var col = arr[Mesh.ARRAY_COLOR]
		tris += (ix.size() if ix != null else v.size()) / 3
		for k in v.size():
			lo = lo.min(v[k])
			hi = hi.max(v[k])
			var a: float = (col as PackedColorArray)[k].a if col != null else 0.0
			if v[k].y < 0.3:
				meneo_pie = maxf(meneo_pie, a)
			meneo_max = maxf(meneo_max, a)
			if a < 0.5:
				var clave := Vector3i((v[k] * 1000.0).round())
				if por_punto.has(clave):
					peor_ang = maxf(peor_ang, rad_to_deg((por_punto[clave] as Vector3).angle_to(nor[k])))
				else:
					por_punto[clave] = nor[k]
	var alto: float = consts["ALTO"][e]
	var ancho: float = consts["ANCHO"][e]
	# 800 desde que lleva el palmiche (el usuario, 4-11-2026): unos 200 triángulos de racimos.
	m.menor_que(float(tris), 800.0, "palma real: es ligera (triángulos)")
	m.casi(hi.y - lo.y, alto, alto * 0.15, "palma real: mide de alto lo que su impostor (m)")
	m.casi(maxf(hi.x - lo.x, hi.z - lo.z), ancho, ancho * 0.25, "palma real: y de ancho (m)")
	m.casi(lo.y, 0.0, 0.1, "palma real: con el pie en el origen (m)")
	m.menor_que(meneo_pie, 0.05, "palma real: el pie no se mece")
	m.mayor_que(meneo_max, 0.8, "palma real: y la punta de las frondas sí")
	m.menor_que(peor_ang, 5.0, "palma real: el tronco se ve redondo (° entre normales en un punto)")
	# La copa acaba en las frondas arqueadas, no en una punta (el usuario, 4-11-2026: las de arriba salían
	# casi verticales y se juntaban en un pincho sobre el eje): el punto más alto de la palma es el lomo
	# de una fronda que se abre, lejos del eje.
	var cumbre := Vector3.ZERO
	for s2 in malla.get_surface_count():
		for p in (malla.surface_get_arrays(s2)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			if p.y > cumbre.y:
				cumbre = p
	var abierto := Vector2(cumbre.x, cumbre.z).length()
	m.mayor_que(abierto, 1.5, "palma real: la copa no acaba en punta (m del eje a lo más alto)")
	# Bajo el capitel cuelgan los racimos de palmiche: tarjetas de ramitas con frutos, con meneo 0,52 en
	# el alfa del color. `eje` es donde nacen las frondas (meneo 0,6), en lo alto del tronco.
	var bases := PackedVector3Array()
	var frutos := PackedVector3Array()
	for s2 in malla.get_surface_count():
		var arr2 := malla.surface_get_arrays(s2)
		var col2: PackedColorArray = arr2[Mesh.ARRAY_COLOR]
		var v2: PackedVector3Array = arr2[Mesh.ARRAY_VERTEX]
		for k in v2.size():
			if absf(col2[k].a - 0.6) < 0.005:
				bases.append(v2[k])
			elif absf(col2[k].a - 0.52) < 0.003:
				frutos.append(v2[k])
	var eje := Vector3.ZERO
	for p in bases:
		eje += p / bases.size()
	m.mayor_que(float(frutos.size()), 30.0, "palma real: lleva racimos de palmiche (vértices)")
	var bajo := frutos.size() > 0
	for p in frutos:
		bajo = bajo and p.y < eje.y - 0.5 and p.y > alto * 0.5
	m.comprobar(bajo, "palma real: el palmiche cuelga bajo el capitel")
	# Y el capitel sigue hacia arriba entre las frondas en un CONO que acaba en punta fina, como el de la
	# palma de verdad (el usuario, 4-11-2026; se había quitado por un malentendido): lo más alto del
	# capitel (meneo 0,55) queda a más de 1 m sobre donde nacen las frondas y casi en el eje.
	var punta_cap := Vector3(0, -INF, 0)
	for s2 in malla.get_surface_count():
		var arr3 := malla.surface_get_arrays(s2)
		var col3: PackedColorArray = arr3[Mesh.ARRAY_COLOR]
		var v3: PackedVector3Array = arr3[Mesh.ARRAY_VERTEX]
		for k in v3.size():
			if absf(col3[k].a - 0.55) < 0.003 and v3[k].y > punta_cap.y:
				punta_cap = v3[k]
	m.mayor_que(punta_cap.y - eje.y, 1.0, "palma real: el capitel acaba en cono sobre las frondas (m)")
	m.menor_que(Vector2(punta_cap.x - eje.x, punta_cap.z - eje.z).length(), 0.15,
			"palma real: y su punta está en el eje (m)")
	# Las frondas nacen de la superficie del capitel o de su cono, no de dentro, y en CAPAS (el usuario,
	# 5-11-2026: las nuevas salen del centro, arriba, y las viejas van quedando abajo y por fuera hasta que
	# se secan y caen). Atlas de 1152 de alto: frondas de 0 a 512, capitel de 512 a 640. El pie de cada
	# fronda (el centro de los vértices de su u mínima) queda a menos de 8 cm de una cara del
	# capitel; y las que suben (punta sobre el pie) nacen más arriba que las que caen.
	var frondas := _tiras(malla, 0.0, 512.0 / 1152.0)
	var capitel := _tris_tallo(malla, 512.0 / 1152.0, 640.5 / 1152.0)
	var lejos_cap := 0.0
	var donde_cap := ""
	var suben := 0.0
	var n_suben := 0
	var caen := 0.0
	var n_caen := 0
	for f in frondas:
		var pie := Vector3.ZERO
		var vistos: Array = []
		for q in f["pies"]:
			if not vistos.has(q):
				vistos.append(q)
				pie += q
		pie /= maxi(vistos.size(), 1)
		var d := INF
		for tri in capitel:
			d = minf(d, _dist_tri(pie, tri[0], tri[1], tri[2]))
		if d > lejos_cap:
			donde_cap = "pie %s, punta %s" % [pie, f["punta"]]
		lejos_cap = maxf(lejos_cap, d)
		if (f["punta"] as Vector3).y > pie.y:
			suben += pie.y
			n_suben += 1
		else:
			caen += pie.y
			n_caen += 1
	m.mayor_que(float(frondas.size()), 15.5, "palma real: frondas sueltas, cada una con su pie")
	# Las frondas salen JUNTAS, en espiral alrededor del tronco como las hojas del maguey, con su tallo
	# grueso de la imagen (el usuario, 5-11-2026: con tallos modelados y repartidas por 1,6 m de cono se
	# veían muy dispersas; el tallo basta con la imagen). Sus pies, en menos de 0,9 m de alto. Y el capitel
	# y su cono son UNA pieza que acaba en punta (con vainas alrededor se veían dos troncos).
	var pie_alto := -INF
	var pie_bajo := INF
	var c_pies := Vector3.ZERO
	for f in frondas:
		pie_alto = maxf(pie_alto, (f["pie"] as Vector3).y)
		pie_bajo = minf(pie_bajo, (f["pie"] as Vector3).y)
		c_pies += (f["pie"] as Vector3) / frondas.size()
	var r_pies := 0.0
	for f in frondas:
		r_pies = maxf(r_pies, Vector2((f["pie"] as Vector3).x - c_pies.x, (f["pie"] as Vector3).z - c_pies.z).length())
	m.menor_que(pie_alto - pie_bajo, 0.6, "palma real: las frondas salen juntas (m de alto entre sus pies)")
	# Y apretadas alrededor del eje, donde el capitel ya se cierra en el cono (el usuario, 5-11-2026: "baja
	# un poco el cono, así hay menos perímetro que cubrir con las hojas"), para que se solapen en espiral.
	m.menor_que(r_pies, 0.2, "palma real: y apretadas alrededor del eje (m del eje al pie más lejano)")
	var piezas_cap := _tiras(malla, 512.0 / 1152.0, 640.5 / 1152.0)
	# El capitel no es más grueso que en su imagen (el usuario, 5-11-2026: "muy grueso en proporción a las
	# hojas; en la foto el tronco es más fino ahí"): medido en la imagen, ~0,30 m de radio donde empieza
	# el verde. El aro más bajo del capitel: sus vértices, alrededor de su centro.
	var aro_bajo: Array = []
	for pz in piezas_cap:
		for q in pz["pts"]:
			if aro_bajo.is_empty() or (q as Vector3).y < (aro_bajo[0] as Vector3).y - 0.01:
				aro_bajo = [q]
			elif absf((q as Vector3).y - (aro_bajo[0] as Vector3).y) <= 0.01 and not aro_bajo.has(q):
				aro_bajo.append(q)     # sin repetidos: si no, el centro se va hacia los que más se repiten
	var c_aro := Vector3.ZERO
	for q in aro_bajo:
		c_aro += q / aro_bajo.size()
	var r_aro := 0.0
	for q in aro_bajo:
		r_aro = maxf(r_aro, Vector2(q.x - c_aro.x, q.z - c_aro.z).length())
	m.menor_que(r_aro, 0.33, "palma real: el capitel tan fino como en su imagen (m de radio donde empieza)",
			"a %.2f m, %d vértices" % [c_aro.y, aro_bajo.size()])
	m.casi(float(piezas_cap.size()), 1.0, 0.5, "palma real: el capitel y su cono son una sola pieza")
	m.menor_que(lejos_cap, 0.08, "palma real: las frondas nacen en la superficie del capitel (m, la más lejana)", donde_cap)
	var capas := suben / n_suben - caen / n_caen if n_suben > 0 and n_caen > 0 else -1.0
	# Por encima, pero poco: las vueltas de la espiral van juntas (el usuario, 5-11-2026: 3 cm por vuelta; antes pedía 0,25 m).
	m.mayor_que(capas, 0.01,
			"palma real: en capas, las que suben nacen más arriba que las que caen (m)",
			"%d suben, %d caen" % [n_suben, n_caen])
	# La espiral se tiene que VER, como en el maguey (el usuario, 5-11-2026): de una fronda a la siguiente
	# más baja, el pie avanza poco alrededor del eje, en el mismo sentido. Con el ángulo de oro (137°) las
	# vecinas en altura quedaban en lados opuestos y no se leía ninguna espiral.
	var por_alto := frondas.duplicate()
	por_alto.sort_custom(func(a, b): return (a["pie"] as Vector3).y > (b["pie"] as Vector3).y)
	var paso_medio := 0.0
	var mismo_sentido := 0
	for i in por_alto.size() - 1:
		var p0: Vector3 = por_alto[i]["pie"]
		var p1: Vector3 = por_alto[i + 1]["pie"]
		var a0 := atan2(p0.z - c_pies.z, p0.x - c_pies.x)
		var a1 := atan2(p1.z - c_pies.z, p1.x - c_pies.x)
		var da := wrapf(a1 - a0, -PI, PI)
		paso_medio += absf(rad_to_deg(da)) / (por_alto.size() - 1)
		mismo_sentido += 1 if da > 0.0 else 0
	m.menor_que(paso_medio, 60.0, "palma real: las frondas en espiral (° de una a la siguiente más baja)")
	# Las vueltas, juntas (el usuario, 5-11-2026: "muy separada cada vuelta"): una vuelta (8 frondas) más
	# abajo, el pie baja poco, y así cada línea de la espiral solapa a la anterior. Y dentro de la línea las
	# frondas no se solapan: donde acaba una empieza la otra (el ancho de sus pies cabe entre ellas).
	var bajada := 0.0
	var n_vuelta := por_alto.size() / 2
	for i in por_alto.size() - n_vuelta:
		bajada += ((por_alto[i]["pie"] as Vector3).y - (por_alto[i + n_vuelta]["pie"] as Vector3).y) / (por_alto.size() - n_vuelta)
	# Como mucho 3 cm de una línea a la siguiente (el usuario, 5-11-2026).
	m.menor_que(bajada, 0.03, "palma real: las vueltas de la espiral juntas (m que baja el pie en una vuelta)")
	var solape := 0.0
	for i in por_alto.size() - 1:
		var anchos: Array = []
		for f in [por_alto[i], por_alto[i + 1]]:
			var w := 0.0
			for a in f["pies"]:
				for b in f["pies"]:
					w = maxf(w, (a as Vector3).distance_to(b))
			anchos.append(w)
		var sep := (por_alto[i]["pie"] as Vector3).distance_to(por_alto[i + 1]["pie"])
		solape = maxf(solape, (anchos[0] + anchos[1]) / 2.0 - sep)
	m.menor_que(solape, 0.01, "palma real: en la línea de la espiral las frondas no se solapan (m que se pisan)")
	var sentido := maxi(mismo_sentido, por_alto.size() - 1 - mismo_sentido)
	m.mayor_que(float(sentido), por_alto.size() - 2.5, "palma real: y la espiral gira siempre hacia el mismo lado")
	# El capitel pasa al cono REDONDEADO (el usuario, 5-11-2026: "redondear las normales entre el cilindro y
	# el cono"): en su perfil (radio contra altura, aro a aro) no hay quiebros de más de 6°: con
	# pocos aros el sombreado suavizado no basta para esconder la esquina.
	var aros_cap := {}
	for pz in piezas_cap:
		for q in pz["pts"]:
			var clave := int(round((q as Vector3).y * 100.0))
			if not aros_cap.has(clave):
				aros_cap[clave] = []
			if not (aros_cap[clave] as Array).has(q):
				(aros_cap[clave] as Array).append(q)
	var perfil: Array = []
	for clave in aros_cap.keys():
		var vs: Array = aros_cap[clave]
		if vs.size() < 3:
			continue     # la punta del cono
		var cc := Vector3.ZERO
		for q in vs:
			cc += q / vs.size()
		var rr := 0.0
		for q in vs:
			rr += Vector2(q.x - cc.x, q.z - cc.z).length() / vs.size()
		perfil.append(Vector2(rr, cc.y))
	perfil.sort_custom(func(a, b): return a.y < b.y)
	var quiebro := 0.0
	var donde_q := ""
	for i in range(1, perfil.size() - 1):
		var d0: Vector2 = perfil[i] - perfil[i - 1]
		var d1: Vector2 = perfil[i + 1] - perfil[i]
		var giro_p := rad_to_deg(absf(d0.angle_to(d1)))
		if giro_p > quiebro:
			quiebro = giro_p
			donde_q = "a %.2f m, radio %.3f" % [perfil[i].y, perfil[i].x]
	m.menor_que(quiebro, 6.0, "palma real: el capitel pasa al cono sin quiebro (°)", donde_q + " " + str(perfil))
	var imp: Texture2D = veg.impostores[e] if veg.impostores.size() > e else null
	m.comprobar(imp != null and imp.resource_path.contains("palma_real"), "palma real: tiene su imagen de lejos")
	var mi := veg.material_impostor()
	m.comprobar(mi != null and int(mi.get_shader_parameter("especies")) == int(consts["ESPECIES"]),
		"el atlas de impostores tiene una columna por especie")
	# Dónde sale: en la ladera abierta sí, en la selva espesa casi nunca, y las demás no se mueven.
	var abierta := 0
	var espesa := 0
	var movidas := 0
	for i in 1000:
		var t := (i + 0.5) / 1000.0
		var en_abierto := veg.especie_en(10.0, 0.05, 0.1, t)
		var en_espeso := veg.especie_en(10.0, 0.05, 0.9, t)
		abierta += 1 if en_abierto == e else 0
		espesa += 1 if en_espeso == e else 0
		var p := lerpf(veg.prob_selva_min, veg.prob_selva_max, smoothstep(0.3, 0.7, 0.1))
		movidas += 1 if t < p and en_abierto != Vegetacion.SELVA else 0
	m.mayor_que(float(abierta), 20.0, "palma real: sale en la ladera abierta (de 1000 candidatos)")
	m.menor_que(float(espesa), 5.0, "palma real: y casi nunca dentro de la selva espesa")
	m.casi(float(movidas), 0.0, 0.5, "palma real: sin quitarle sitio a la selva que ya había")


## La ceiba (el usuario, 4-11-2026): sexta especie, el árbol grande y suelto de la selva, hecho por
## `blender_src/plantas.py -- ceiba` como la caoba (ramas, ramitos de hojas de Meshy y su modelo de hojas
## sueltas), con fuste recto y aletas en el pie. Sale dentro de la selva ESPESA, pocas, con la parte de la
## tirada que nadie usa.
## Los ramilletes (el modelo de 60 m a `distancia_cerca`) giran cada tarjeta de hojas hacia la cámara:
## de perfil se veía que eran planos (el usuario, 4-11-2026). El sombreador rehace el centro de la
## tarjeta desde cada vértice (`VERTEX`, `NORMAL` y su desplazamiento en el plano en `UV2`, sobre una base
## que sale solo de la normal) y la vuelve a montar de cara a la cámara: aquí se comprueba que los
## vértices de una misma cara den el MISMO centro (si no, la tarjeta se deshace), que solo las plantas
## con ramas lo lleven (las frondas de las palmas nacen del tronco) y que las hojas sueltas no.
static func _encarar(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var veg: Vegetacion = g.get("vegetacion") if g != null else null
	if not m.comprobar(veg != null, "hay vegetación en el mundo"):
		return
	var nombres := ["palmera", "mangle", "selva", "matorral", "palma real", "ceiba", "almácigo", "cactus", "maguey", "plátano", "caña"]
	for e in Vegetacion.ESPECIES:
		var nombre: String = nombres[e]
		# Sin tarjetas de hojas (las palmas y el plátano, con hojas nacidas del tronco, y el cactus y el
		# maguey, sin tarjetas), nada que girar.
		var platano := int(veg.get_script().get_script_constant_map().get("PLATANO", -1))
		var cana := int(veg.get_script().get_script_constant_map().get("CANA", -1))
		var palma: bool = Vegetacion.es_palma(e) or not _tiene_hojas(veg.malla(e)) or e == platano or e == cana
		var esperado := 0.0 if palma else 1.0
		m.casi(_param(veg.material_planta(e), "encarar"), esperado, 0.001,
				"%s: los ramilletes %sencaran la cámara (con sombra)" % [nombre, "no " if palma else ""])
		m.casi(_param(veg.material_planta_lejos(e), "encarar"), esperado, 0.001,
				"%s: y sin sombra" % nombre)
		m.casi(_param(veg.material_hojas(e), "encarar"), 0.0, 0.001,
				"%s: las hojas sueltas no (nacen de su ramita)" % nombre)
		if palma:
			continue
		var malla := veg.malla(e)
		var arr := malla.surface_get_arrays(0)
		var uv2 = arr[Mesh.ARRAY_TEX_UV2]
		if not m.comprobar(uv2 != null and (uv2 as PackedVector2Array).size() > 0,
				"%s: los ramilletes llevan el desplazamiento en UV2" % nombre):
			continue
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var peor := 0.0
		var tarjetas := 0
		var mayor := 0.0
		for t in range(0, ix.size(), 3):
			if col[ix[t]].a < 0.6:
				continue
			tarjetas += 1
			var c0 := Vector3.ZERO
			for k in 3:
				var i := ix[t + k]
				var c := _centro_tarjeta(v[i], n[i], (uv2 as PackedVector2Array)[i])
				mayor = maxf(mayor, (uv2 as PackedVector2Array)[i].length())
				if k == 0:
					c0 = c
				else:
					peor = maxf(peor, c.distance_to(c0))
		m.comprobar(tarjetas > 0, "%s: hay tarjetas de hojas" % nombre)
		m.menor_que(peor, 0.01, "%s: los vértices de cada cara dan el mismo centro (m)" % nombre)
		m.comprobar(mayor > 0.2, "%s: el desplazamiento no es cero" % nombre, "%.2f m" % mayor)


## Radio mediano de los aros de 7 lados a los que pertenecen `pts`: la distancia de cada vértice a su
## vecino más cercano es la cuerda, 2·sen(π/7) = 0,868 veces el radio.
static func _radio_aros(pts: PackedVector3Array) -> float:
	var d: Array[float] = []
	for p in pts:
		var mejor := INF
		for q in pts:
			if q != p:
				mejor = minf(mejor, p.distance_to(q))
		if mejor < INF:
			d.append(mejor / 0.868)
	d.sort()
	return d[d.size() / 2] if not d.is_empty() else 0.0


## Los manglares como AGRUPACIONES no accesibles (el usuario, 14-11-2026): árboles de verdad solo en el
## borde que se ve desde fuera; dentro, ningún modelo, sino imágenes de mangle que lo simulan; y no se puede
## entrar. Se mira en la celda de Anegada con más interior.
##
## Lo que se comprueba casa con la hondura que usa `poblar` (`datos["hondo"]`), y aparte se mira que esa
## zona sea de verdad tierra baja y llana que no es playa.
static func _manglar(m: MarcoPruebas, arbol: SceneTree, arch: Archipielago) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var rel: Relieve = g.get("relieve") if g != null else null
	var veg: Vegetacion = g.get("vegetacion") if g != null else null
	if not m.comprobar(rel != null and veg != null, "hay relieve y vegetación en el mundo"):
		return
	var t0 := 0.0
	while t0 < 10.0 and not rel.listo():
		await arbol.process_frame
		t0 += arbol.root.get_process_delta_time()
	# Anegada: la isla llana de las Vírgenes, con lagunas y tierra baja detrás de la playa. En Tortola el
	# manglar son franjas estrechas, casi todo borde.
	var tor := _isla(arch, "Anegada")
	if not m.comprobar(tor != null, "Anegada está en el archipiélago"):
		return
	var lim := tor.limites()
	var c0 := rel.celda_de(lim.position)
	var c1 := rel.celda_de(lim.end)
	var c := Vector2i.ZERO
	var datos := {}
	var mejor := -1
	for cz in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var cc := Vector2i(cx, cz)
			if not rel.tiene(cc):
				continue
			var d := veg.poblar(rel, cc)
			var n := (d.get("interior", PackedVector3Array()) as PackedVector3Array).size()
			if n > mejor:
				mejor = n
				c = cc
				datos = d
	var esquina := Vector2(c.x, c.y) * rel.celda
	if not m.comprobar((datos.get("interior", PackedVector3Array()) as PackedVector3Array).size() > 0,
			"el manglar de Anegada tiene interior", "celda %s" % c):
		return
	# Sin techo ni falda (el usuario, 14-11-2026: la falda era una rampa por fuera de los mangles, con la
	# imagen de las hojas y no la del tronco): el interior lo hacen solo las imágenes de mangle.
	m.comprobar(not datos.has("techo"), "sin techo ni falda: el interior son imágenes de mangle")
	var borde: float = veg.get("borde_agrupacion") if veg.get("borde_agrupacion") != null else 12.0
	# La hondura que usa `poblar` (por nodo de 4 m: 0 fuera, 1 en la linde, ... `tope` en lo hondo). Primero,
	# que esa zona es de verdad la del manglar: tierra baja y llana que no es playa (muestra de nodos).
	var hondo: PackedByteArray = datos.get("hondo", PackedByteArray())
	if not m.comprobar(hondo.size() == 251 * 251, "poblar dice la hondura de cada nodo en el manglar"):
		return
	var k_borde := int(ceil(borde / 4.0))
	var tope := 0
	for v in hondo:
		tope = maxi(tope, v)
	var mal_zona := 0
	var donde_z := ""
	var vistos := 0
	for k in range(0, hondo.size(), 97):
		if hondo[k] == 0:
			continue
		vistos += 1
		var q := esquina + Vector2(k % 251, k / 251) * 4.0
		var h := rel.altura_en(q)
		var hx := rel.altura_en(q + Vector2(4, 0)) - rel.altura_en(q - Vector2(4, 0))
		var hz := rel.altura_en(q + Vector2(0, 4)) - rel.altura_en(q - Vector2(0, 4))
		var pend := 1.0 - Vector3(-hx, 16.0, -hz).normalized().y
		var playa := veg.arena_en(q, h) > 0.6 and _al_mar(rel, q) < veg.ancho_playa - 8.0
		if h > veg.cota_mangle + 0.1 or pend > veg.pendiente_mangle + 0.01 or playa:
			mal_zona += 1
			donde_z = "%s: %.2f m, pendiente %.3f, playa %s" % [q, h, pend, playa]
	m.mayor_que(float(vistos), 20.0, "hay manglar en la celda (nodos mirados)")
	m.casi(float(mal_zona), 0.0, 0.5, "y es tierra baja y llana, no playa", donde_z)
	# 1. Árboles de verdad solo en el borde: ningún mangle en un nodo más hondo que la franja del borde.
	var pts: PackedVector3Array = datos["puntos"]
	var esp: PackedByteArray = datos["especies"]
	var mangles := 0
	var dentro := 0
	for i in pts.size():
		if esp[i] != Vegetacion.MANGLE:
			continue
		mangles += 1
		var ni := clampi(roundi(pts[i].x / 4.0), 0, 250)
		var nj := clampi(roundi(pts[i].z / 4.0), 0, 250)
		dentro += 1 if hondo[nj * 251 + ni] > k_borde else 0
	m.mayor_que(float(mangles), 20.0, "el borde del manglar son mangles de verdad")
	m.casi(float(dentro), 0.0, 0.5, "y dentro, a más del borde de la linde, ninguno")
	# 2. Lo hondo lo cubren las imágenes: cada nodo hondo tiene una a menos de 6 m.
	var interiores: Array[Vector2i] = []
	for k in range(0, hondo.size(), 13):
		if hondo[k] == tope:
			interiores.append(Vector2i(k % 251, k / 251))
	var imagenes: PackedVector3Array = datos.get("interior", PackedVector3Array())
	var sin_imagen := 0
	for nd: Vector2i in interiores.slice(0, 80):
		var cerca := false
		for q in imagenes:
			if Vector2(q.x, q.z).distance_to(Vector2(nd) * 4.0) < 6.0:
				cerca = true
				break
		sin_imagen += 0 if cerca else 1
	m.mayor_que(float(interiores.size()), 3.0, "hay interior de manglar que cubrir (nodos)")
	m.casi(float(sin_imagen), 0.0, 0.5, "y todo él lleno de imágenes de mangle (nodos hondos sin una a 6 m)")
	# El interior se rellena de IMÁGENES de mangle a la altura de las copas (el usuario, 14-11-2026: el
	# techo plano se veía desde arriba como una alfombra): puntos solo de lo hondo, y en los buffers de
	# los impostores con la marca de «siempre impostor» (el cuarto dato propio a 1), que el sombreador
	# dibuja también de cerca.
	var interior: PackedVector3Array = datos.get("interior", PackedVector3Array())
	var fuera_de_lo_hondo := 0
	for q in interior:
		var ni := clampi(roundi(q.x / 4.0), 0, 250)
		var nj := clampi(roundi(q.z / 4.0), 0, 250)
		fuera_de_lo_hondo += 1 if hondo[nj * 251 + ni] <= k_borde else 0
	m.mayor_que(float(interior.size()), 50.0, "el interior se rellena de imágenes de mangle")
	m.casi(float(fuera_de_lo_hondo), 0.0, 0.5, "solo en lo hondo, detrás de los de verdad")
	var marcados := 0
	for e in datos["lejos"]:
		var buf: PackedFloat32Array = e["buffer"]
		for i in int(e["n"]):
			marcados += 1 if buf[i * 16 + 15] > 0.5 else 0
	m.casi(float(marcados), float(interior.size()), 0.5, "y van a los impostores marcados para verse también de cerca")
	var sh := load("res://assets/shaders/vegetacion_impostor.gdshader") as Shader
	m.comprobar(sh != null and sh.code.contains("INSTANCE_CUSTOM.a"), "el sombreador de impostores lee esa marca")
	# 3. No se puede entrar: de cada nodo hondo hasta el nodo de fuera más cercano (hondura 0), a 1 m del
	#    suelo, se cruza un muro.
	var muros: PackedVector3Array = datos.get("muros", PackedVector3Array())
	var sin_muro := 0
	for nd: Vector2i in interiores.slice(0, 30):
		var fuera := Vector2i(-1, -1)
		for r2 in range(1, 60):
			for dj in range(-r2, r2 + 1):
				for di in range(-r2, r2 + 1):
					if maxi(absi(di), absi(dj)) != r2:
						continue
					var f2 := nd + Vector2i(di, dj)
					if f2.x >= 0 and f2.y >= 0 and f2.x < 251 and f2.y < 251 and hondo[f2.y * 251 + f2.x] == 0:
						fuera = f2
						break
				if fuera.x >= 0:
					break
			if fuera.x >= 0:
				break
		if fuera.x < 0:
			continue
		var qd := esquina + Vector2(nd) * 4.0
		var qf := esquina + Vector2(fuera) * 4.0
		var desde := Vector3(nd.x * 4.0, rel.altura_en(qd) + 1.0, nd.y * 4.0)
		var hasta := Vector3(fuera.x * 4.0, rel.altura_en(qf) + 1.0, fuera.y * 4.0)
		var cruza := false
		for t in range(0, muros.size(), 3):
			if Geometry3D.segment_intersects_triangle(desde, hasta, muros[t], muros[t + 1], muros[t + 2]) != null:
				cruza = true
				break
		sin_muro += 0 if cruza else 1
	m.casi(float(sin_muro), 0.0, 0.5, "no se puede entrar: hacia fuera siempre hay un muro")
	# 4. El manglar está RODEADO de mangles de verdad (el usuario, 14-11-2026): a lo largo de toda la linde
	#    (cada tramo de muro), hay un mangle a menos de 3 m.
	var mangles_xz: Array[Vector2] = []
	for i in pts.size():
		if esp[i] == Vegetacion.MANGLE:
			mangles_xz.append(Vector2(pts[i].x, pts[i].z))
	var sin_arbol := 0
	var tramos := 0
	var donde_t := ""
	for t in range(0, muros.size(), 6):
		tramos += 1
		var medio := (Vector2(muros[t].x, muros[t].z) + Vector2(muros[t + 1].x, muros[t + 1].z)) * 0.5
		var cerca := false
		for q in mangles_xz:
			if q.distance_to(medio) < 3.0:
				cerca = true
				break
		if not cerca:
			sin_arbol += 1
			donde_t = str(esquina + medio)
	m.mayor_que(float(tramos), 10.0, "la linde tiene tramos")
	m.casi(float(sin_arbol), 0.0, 0.5, "y en toda ella hay mangles de verdad (tramos sin uno a menos de 3 m)", donde_t)
	# 4. Y el gestor pone los muros en el mundo, y ningún techo.
	var foco := Node3D.new()
	arbol.current_scene.add_child(foco)
	g.set("foco", foco)
	var o2 := arbol.root.get_node_or_null("Origen")
	var centro := esquina + Vector2(500, 500)
	foco.global_position = Vector3(centro.x, 0, centro.y) - (Vector3(o2.x, 0, o2.z) if o2 != null else Vector3.ZERO)
	var nodo: Node3D = null
	var t1 := 0.0
	while t1 < 30.0 and nodo == null:
		await arbol.process_frame
		t1 += arbol.root.get_process_delta_time()
		nodo = g.call("vegetacion_celda", c)
	# Los muros llegan un frame después que las plantas, de celda en celda.
	for i in 30:
		await arbol.process_frame
	var techo_mi := 0
	var cuerpos := 0
	if nodo != null:
		for h in nodo.get_children():
			techo_mi += 1 if h is MeshInstance3D and h.name.begins_with("Techo") else 0
			cuerpos += 1 if h is StaticBody3D else 0
	m.comprobar(techo_mi == 0 and cuerpos > 0, "el gestor pone los muros y ningún techo", "%d techos, %d cuerpos" % [techo_mi, cuerpos])
	g.set("foco", null)
	foco.queue_free()


## Metros hasta el agua (0,3 m bajo el nivel, como `Vegetacion`) desde `q`, en pasos de 2 m y con 32
## direcciones (hasta 60 m; más, 1e9). Con 16 cada 4 m se saltaba canales estrechos.
static func _al_mar(rel: Object, q: Vector2) -> float:
	for r in range(0, 61, 2):
		for k in (1 if r == 0 else 32):
			var a := TAU * k / 32.0
			if float(rel.call("altura_en", q + Vector2(cos(a), sin(a)) * r)) <= -0.3:
				return float(r)
	return 1e9


## Lo más lejos del eje que llega la malla por debajo de 0,3 m: su pie (raíces, aletas).
static func _pie_modelo(malla: Mesh) -> float:
	var r := 0.0
	if malla == null:
		return r
	for s2 in malla.get_surface_count():
		for v in (malla.surface_get_arrays(s2)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			if v.y < 0.3:
				r = maxf(r, Vector2(v.x, v.z).length())
	return r


## Triángulos (posiciones y UV) de la malla con toda su v en [v0, v1).
static func _tris_uv(malla: Mesh, v0: float, v1: float) -> Array:
	var tris: Array = []
	for s2 in malla.get_surface_count():
		var arr := malla.surface_get_arrays(s2)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for t in range(0, ix.size(), 3):
			var dentro := true
			for j in 3:
				if uv[ix[t + j]].y < v0 or uv[ix[t + j]].y >= v1:
					dentro = false
			if dentro:
				tris.append([v[ix[t]], v[ix[t + 1]], v[ix[t + 2]], uv[ix[t]], uv[ix[t + 1]], uv[ix[t + 2]]])
	return tris


## Bocas de tubo abiertas en el aire: lazos de aristas con una sola cara (por posición, al mm) que no
## tocan el suelo (todo su lazo sobre 0,1 m) y no son el ARRANQUE de un tubo. Cada tubo empieza con u = 0
## en su primer aro, metido en la rama de la que sale; un lazo con u > 0 es el final de una rama sin
## cerrar. Las ramitas (bocas de menos de 6,5 cm, la punta de una ramita de la ceiba mide 5) acaban
## entre las hojas y se dejan abiertas. (Probé a mirar si el lazo queda dentro de otra pieza con rayos, pero con las bases de las
## ramas abiertas los rayos las cruzan y el recuento sale al azar.)
static func _bordes_abiertos(malla: Mesh, v0: float, v1: float) -> int:
	var tris := _tris_uv(malla, v0, v1)
	var clave := {}
	var pos: Array[Vector3] = []
	var aristas := {}     # Vector2i -> [caras, u máxima]
	for tri in tris:
		var t3: Array[int] = []
		for j in 3:
			var p: Vector3 = tri[j]
			var k := Vector3i((p * 1000.0).round())
			if not clave.has(k):
				clave[k] = pos.size()
				pos.append(p)
			t3.append(clave[k])
		for j in 3:
			var a: int = t3[j]
			var b: int = t3[(j + 1) % 3]
			var e := Vector2i(mini(a, b), maxi(a, b))
			var u := maxf((tri[3 + j] as Vector2).x, (tri[3 + (j + 1) % 3] as Vector2).x)
			var dato: Array = aristas.get(e, [0, 0.0])
			aristas[e] = [dato[0] + 1, maxf(dato[1], u)]
	var lp := {}
	var buscar := func(i: int) -> int:
		while lp[i] != i:
			lp[i] = lp[lp[i]]
			i = lp[i]
		return i
	for e: Vector2i in aristas:
		if aristas[e][0] != 1:
			continue
		for x in [e.x, e.y]:
			if not lp.has(x):
				lp[x] = x
		var a: int = buscar.call(e.x)
		var b: int = buscar.call(e.y)
		if a != b:
			lp[a] = b
	var lazos := {}
	for e: Vector2i in aristas:
		if aristas[e][0] != 1:
			continue
		var r: int = buscar.call(e.x)
		var l: Array = lazos.get(r, [INF, 0.0, AABB(pos[e.x], Vector3.ZERO)])
		lazos[r] = [minf(l[0], minf(pos[e.x].y, pos[e.y].y)), maxf(l[1], aristas[e][1]),
				(l[2] as AABB).expand(pos[e.x]).expand(pos[e.y])]
	var bocas := 0
	for r in lazos:
		if lazos[r][0] > 0.1 and lazos[r][1] > 0.001 and (lazos[r][2] as AABB).get_longest_axis_size() > 0.065:
			bocas += 1
	return bocas


## Cuánto se estira la corteza de las aletas de la ceiba frente a la del fuste: en cada cara, la
## aplicación de la UV (escalada por los metros por unidad de u y de v del fuste, la mediana de sus
## caras) a los metros de la cara; estiramiento = max(σ1, 1/σ2) de sus valores singulares. Devuelve el
## percentil 95 en las caras de las aletas (a más de 1,3 m del eje y bajo 7 m).
static func _estiramiento_corteza(malla: Mesh, v0: float, v1: float) -> float:
	var tris := _tris_uv(malla, v0, v1)
	var mu: Array[float] = []
	var mv: Array[float] = []
	for tri in tris:
		var c: Vector3 = (tri[0] + tri[1] + tri[2]) / 3.0
		if Vector2(c.x, c.z).length() < 1.15 and c.y > 1.0 and c.y < 9.0:
			var j := _jacobiano(tri, 1.0, 1.0)
			if j.size() == 2:
				mu.append(j[0].length())
				mv.append(j[1].length())
	if mu.is_empty():
		return INF
	mu.sort()
	mv.sort()
	var ru := mu[mu.size() / 2]
	var rv := mv[mv.size() / 2]
	var est: Array[float] = []
	for tri in tris:
		var c: Vector3 = (tri[0] + tri[1] + tri[2]) / 3.0
		if Vector2(c.x, c.z).length() < 1.3 or c.y > 7.0:
			continue
		var j := _jacobiano(tri, ru, rv)
		if j.size() != 2:
			continue
		var ju: Vector3 = j[0]
		var jv: Vector3 = j[1]
		var a := ju.dot(ju)
		var b := ju.dot(jv)
		var d := jv.dot(jv)
		var tr := a + d
		var det := maxf(a * d - b * b, 0.0)
		var disc := sqrt(maxf(tr * tr / 4.0 - det, 0.0))
		var s1 := sqrt(tr / 2.0 + disc)
		var s2 := sqrt(maxf(tr / 2.0 - disc, 1e-12))
		est.append(maxf(s1, 1.0 / s2))
	if est.is_empty():
		return INF
	est.sort()
	return est[int(est.size() * 0.95)]


## Columnas de la jacobiana (metros por unidad de u·ru y de v·rv) de una cara, o [] si la UV es degenerada.
static func _jacobiano(tri: Array, ru: float, rv: float) -> Array:
	var e1: Vector3 = tri[1] - tri[0]
	var e2: Vector3 = tri[2] - tri[0]
	var d1: Vector2 = (tri[4] - tri[3]) * Vector2(ru, rv)
	var d2: Vector2 = (tri[5] - tri[3]) * Vector2(ru, rv)
	var det := d1.x * d2.y - d1.y * d2.x
	if absf(det) < 1e-9:
		return []
	# [e1 e2] = J [d1 d2]  →  J = [e1 e2] [d1 d2]⁻¹
	var ju := (e1 * d2.y - e2 * d1.y) / det
	var jv := (e2 * d1.x - e1 * d2.x) / det
	return [ju, jv]


## Correlación, alrededor de la junta de la columna más alta del cactus, entre el perfil de la piel
## (atlas de 768: filas 0-256, la media de cada fila a lo largo) y el de lo bajo de la lana (filas
## 666-768, la media de cada columna), cada uno leído por la UV de las caras de su lado en la junta.
static func _alineacion_punta(malla: Mesh, atlas: Image) -> float:
	var W := atlas.get_width()
	var H := atlas.get_height()
	var tris_piel: Array = []
	var tris_lana: Array = []
	var y_top := -INF
	for s2 in malla.get_surface_count():
		var arr := malla.surface_get_arrays(s2)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for t in range(0, ix.size(), 3):
			var tri := [v[ix[t]], v[ix[t + 1]], v[ix[t + 2]], uv[ix[t]], uv[ix[t + 1]], uv[ix[t + 2]]]
			var vmin := minf(uv[ix[t]].y, minf(uv[ix[t + 1]].y, uv[ix[t + 2]].y))
			var vmax := maxf(uv[ix[t]].y, maxf(uv[ix[t + 1]].y, uv[ix[t + 2]].y))
			if vmax < 256.5 / 768.0:
				tris_piel.append(tri)
				for j in 3:
					y_top = maxf(y_top, (tri[j] as Vector3).y)
			elif vmin > 511.5 / 768.0:
				tris_lana.append(tri)
	# El centro de la junta: los vértices de piel a esa altura.
	var cc := Vector3.ZERO
	var n := 0
	for tri in tris_piel:
		for j in 3:
			if absf((tri[j] as Vector3).y - y_top) < 0.002:
				cc += tri[j]
				n += 1
	cc /= maxi(n, 1)
	var prof_piel := PackedFloat32Array()
	prof_piel.resize(H)
	for y in int(H / 3.0):
		var s := 0.0
		for x in range(0, W, 4):
			s += atlas.get_pixel(x, y).get_luminance()
		prof_piel[y] = s / (W / 4.0)
	var prof_lana := PackedFloat32Array()
	prof_lana.resize(W)
	for x in W:
		var s := 0.0
		for y in range(666, H):
			s += atlas.get_pixel(x, y).get_luminance()
		prof_lana[x] = s / (H - 666)
	# Muestras alrededor: en cada cara de la junta, a lo largo de su arista sobre la junta.
	var a: Array = []
	var b: Array = []
	var N := 72
	for i in N:
		var ang := TAU * (i + 0.5) / N
		var lados := [[tris_piel, prof_piel, true], [tris_lana, prof_lana, false]]
		var vals: Array = []
		for ld in lados:
			var val = null
			for tri in ld[0]:
				var en: Array[int] = []
				for j in 3:
					var q: Vector3 = tri[j]
					if absf(q.y - y_top) < 0.002 and Vector2(q.x - cc.x, q.z - cc.z).length() < 0.2:
						en.append(j)
				if en.size() != 2:
					continue
				var q0: Vector3 = tri[en[0]]
				var q1: Vector3 = tri[en[1]]
				var a0 := atan2(q0.z - cc.z, q0.x - cc.x)
				var a1 := atan2(q1.z - cc.z, q1.x - cc.x)
				var d := wrapf(a1 - a0, -PI, PI)
				var f := wrapf(ang - a0, -PI, PI) / d if absf(d) > 1e-6 else -1.0
				if f < 0.0 or f > 1.0:
					continue
				var uvf: Vector2 = (tri[3 + en[0]] as Vector2).lerp(tri[3 + en[1]], f)
				if ld[2]:
					val = ld[1][clampi(int(uvf.y * H), 0, H - 1)]
				else:
					val = ld[1][clampi(int(uvf.x * W), 0, W - 1)]
				break
			vals.append(val)
		if vals[0] != null and vals[1] != null:
			a.append(vals[0])
			b.append(vals[1])
	if a.size() < N / 2:
		return -1.0
	var ma := 0.0
	var mb := 0.0
	for i in a.size():
		ma += a[i] / a.size()
		mb += b[i] / b.size()
	var sab := 0.0
	var saa := 0.0
	var sbb := 0.0
	for i in a.size():
		sab += (a[i] - ma) * (b[i] - mb)
		saa += (a[i] - ma) * (a[i] - ma)
		sbb += (b[i] - mb) * (b[i] - mb)
	return sab / sqrt(maxf(saa * sbb, 1e-12))


## Tiras de una fila del atlas (la v de la UV en [v0, v1)): los triángulos se juntan por vértices en la
## misma posición (al milímetro). Cada tira: {"pts": [Vector3], "normales": [Vector3], "pie": Vector3,
## "punta": Vector3} (en Array, que es referencia: un Packed dentro de un Dictionary se copia y lo añadido
## se pierde). El pie y la punta son los vértices de u menor y mayor (las hojas van a lo largo de u); de
## los del pie, el más alto: el nervio, con los bordes caídos a los lados.
static func _tiras(malla: Mesh, v0: float, v1: float) -> Array:
	var clave := {}
	var padre: Array[int] = []
	var tris: Array = []
	for s2 in malla.get_surface_count():
		var arr := malla.surface_get_arrays(s2)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for t in range(0, ix.size(), 3):
			var dentro := true
			for j in 3:
				var y := uv[ix[t + j]].y
				if y < v0 or y >= v1:
					dentro = false
			if not dentro:
				continue
			var ids: Array[int] = []
			for j in 3:
				var p := v[ix[t + j]]
				var k := Vector3i(roundi(p.x * 1000.0), roundi(p.y * 1000.0), roundi(p.z * 1000.0))
				if not clave.has(k):
					clave[k] = padre.size()
					padre.append(padre.size())
				ids.append(clave[k])
			tris.append([v[ix[t]], v[ix[t + 1]], v[ix[t + 2]], ids[0],
					[uv[ix[t]].x, uv[ix[t + 1]].x, uv[ix[t + 2]].x]])
			padre[_raiz(padre, ids[1])] = _raiz(padre, ids[0])
			padre[_raiz(padre, ids[2])] = _raiz(padre, ids[0])
	var grupos := {}
	for tri in tris:
		var r := _raiz(padre, tri[3])
		if not grupos.has(r):
			grupos[r] = {"pts": [], "normales": [], "u0": INF, "u1": -INF, "pie": Vector3.ZERO, "punta": Vector3.ZERO,
					"pies": []}
		var g: Dictionary = grupos[r]
		g["pts"].append_array([tri[0], tri[1], tri[2]])
		for j in 3:
			var u: float = tri[4][j]
			if u < g["u0"] - 1e-5:
				g["pies"] = []
			if u <= g["u0"] + 1e-5:
				g["pies"].append(tri[j])
			if u < g["u0"] - 1e-5 or (absf(u - g["u0"]) <= 1e-5 and (tri[j] as Vector3).y > (g["pie"] as Vector3).y):
				g["u0"] = minf(u, g["u0"])
				g["pie"] = tri[j]
			if u > g["u1"]:
				g["u1"] = u
				g["punta"] = tri[j]
		var n: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])
		if n.length() > 1e-8:
			g["normales"].append(n.normalized())
	return grupos.values()


static func _raiz(padre: Array[int], i: int) -> int:
	while padre[i] != i:
		padre[i] = padre[padre[i]]
		i = padre[i]
	return i


## Triángulos del tallo: con la UV en su fila (el tope, medio píxel más: la última cara del tubo acaba
## justo en el borde de la fila) y que se mecen algo (alfa > 0: el raquis del racimo y el pie
## llevan 0).
static func _tris_tallo(malla: Mesh, v0: float, v1: float) -> Array:
	var r: Array = []
	for s2 in malla.get_surface_count():
		var arr := malla.surface_get_arrays(s2)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for t in range(0, ix.size(), 3):
			var ok := true
			var a := 0.0
			for j in 3:
				ok = ok and uv[ix[t + j]].y >= v0 and uv[ix[t + j]].y < v1
				a = maxf(a, col[ix[t + j]].a)
			if ok and a > 0.001:
				r.append([v[ix[t]], v[ix[t + 1]], v[ix[t + 2]]])
	return r


## Distancia de un punto a un triángulo (Ericson, punto más cercano).
static func _dist_tri(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var ab := b - a
	var ac := c - a
	var ap := p - a
	var d1 := ab.dot(ap)
	var d2 := ac.dot(ap)
	if d1 <= 0.0 and d2 <= 0.0:
		return p.distance_to(a)
	var bp := p - b
	var d3 := ab.dot(bp)
	var d4 := ac.dot(bp)
	if d3 >= 0.0 and d4 <= d3:
		return p.distance_to(b)
	var vc := d1 * d4 - d3 * d2
	if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
		return p.distance_to(a + ab * (d1 / (d1 - d3)))
	var cp := p - c
	var d5 := ab.dot(cp)
	var d6 := ac.dot(cp)
	if d6 >= 0.0 and d5 <= d6:
		return p.distance_to(c)
	var vb := d5 * d2 - d1 * d6
	if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
		return p.distance_to(a + ac * (d2 / (d2 - d6)))
	var va := d3 * d6 - d5 * d4
	if va <= 0.0 and d4 - d3 >= 0.0 and d5 - d6 >= 0.0:
		return p.distance_to(b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6))))
	var den := 1.0 / (va + vb + vc)
	return p.distance_to(a + ab * (vb * den) + ac * (vc * den))


## Hojas secas del plátano y la caña (el usuario, 5-11-2026: en tarjetas no partían del tronco y al
## moverse se veían planas). Cada tira de su fila del atlas nace sobre el tallo (su punto más alto, a menos
## de 6 cm de un triángulo del tallo), cuelga, y no es plana (dos de sus caras forman ángulo).
static func _hojas_secas(m: MarcoPruebas, nombre: String, malla: Mesh, seca: Vector2, tallo: Vector2,
		minimo: int) -> void:
	var tiras := _tiras(malla, seca.x, seca.y)
	if not m.mayor_que(float(tiras.size()), minimo - 0.5, "%s: tiene hojas secas sueltas" % nombre):
		return
	var tt := _tris_tallo(malla, tallo.x, tallo.y)
	var peor_nace := 0.0
	var donde := ""
	var peor_cuelga := INF
	var peor_plana := -1.0
	for t in tiras:
		var top := Vector3(0, -INF, 0)
		var bajo := INF
		for p in t["pts"]:
			if p.y > top.y:
				top = p
			bajo = minf(bajo, p.y)
		var d := INF
		for tri in tt:
			d = minf(d, _dist_tri(top, tri[0], tri[1], tri[2]))
		if d > peor_nace:
			donde = "%.2f, %.2f, %.2f" % [top.x, top.y, top.z]
		peor_nace = maxf(peor_nace, d)
		peor_cuelga = minf(peor_cuelga, top.y - bajo)
		var cmin := 1.0
		var ns: Array = t["normales"]
		for i in ns.size():
			for j in range(i + 1, ns.size()):
				cmin = minf(cmin, absf((ns[i] as Vector3).dot(ns[j])))
		peor_plana = maxf(peor_plana, cmin)
	m.menor_que(peor_nace, 0.06, "%s: las hojas secas nacen del tallo (m, la más lejana)" % nombre, donde)
	m.mayor_que(peor_cuelga, 0.3, "%s: y cuelgan (m de caída, la que menos)" % nombre)
	m.menor_que(peor_plana, 0.8, "%s: y no son planas (coseno entre sus caras, la más plana)" % nombre)


## Si la malla tiene hojas (alfa del color ≥ 0,6).
static func _tiene_hojas(malla: Mesh) -> bool:
	for s2 in malla.get_surface_count():
		for c in (malla.surface_get_arrays(s2)[Mesh.ARRAY_COLOR] as PackedColorArray):
			if c.a >= 0.6:
				return true
	return false


## Un parámetro del material, o −1 si no lo tiene.
static func _param(mat: ShaderMaterial, nombre: String) -> float:
	var x = mat.get_shader_parameter(nombre)
	return float(x) if x != null else -1.0


## El centro de la tarjeta desde uno de sus vértices: lo mismo que hace `vegetacion.gdshader`.
static func _centro_tarjeta(p: Vector3, normal: Vector3, d: Vector2) -> Vector3:
	var l := Vector3.UP.cross(normal)
	l = l.normalized() if l.length() > 0.01 else Vector3.RIGHT
	var u := normal.cross(l)
	return p - l * d.x - u * d.y


static func _ceiba(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var veg: Vegetacion = g.get("vegetacion") if g != null else null
	if not m.comprobar(veg != null, "hay vegetación en el mundo"):
		return
	var consts: Dictionary = veg.get_script().get_script_constant_map()
	if not m.comprobar(consts.has("CEIBA") and int(consts["ESPECIES"]) > int(consts["CEIBA"]),
			"la ceiba es una especie más"):
		return
	var e: int = consts["CEIBA"]
	for hojas in [false, true]:
		var nombre := "ceiba" + (" (hojas sueltas)" if hojas else "")
		var malla := veg.malla_hojas(e) if hojas else veg.malla(e)
		if not m.comprobar(malla != null and malla.resource_path.contains("ceiba_hojas" if hojas else "ceiba.glb"),
				"%s: es su modelo, no el marcador" % nombre, malla.resource_path if malla != null else ""):
			continue
		var tris := 0
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var meneo_pie := 0.0
		var meneo_max := 0.0
		for s in malla.get_surface_count():
			var arr := malla.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix = arr[Mesh.ARRAY_INDEX]
			var col = arr[Mesh.ARRAY_COLOR]
			tris += (ix.size() if ix != null else v.size()) / 3
			for k in v.size():
				lo = lo.min(v[k])
				hi = hi.max(v[k])
				var a: float = (col as PackedColorArray)[k].a if col != null else 0.0
				if v[k].y < 0.3:
					meneo_pie = maxf(meneo_pie, a)
				meneo_max = maxf(meneo_max, a)
		var alto: float = consts["ALTO"][e]
		var ancho: float = consts["ANCHO"][e]
		# 13 000 en el de hojas sueltas, tres veces la caoba: con su número de ramas la copa salía rala para
		# sus 16 m de radio. Es un árbol suelto (unas 4 de cada 1000 plantas de selva espesa): con ella el
		# bosque a pie siguió en 5,1 ms de GPU (presupuesto_mundo -- tierra, 4-11-2026).
		# 13 500 desde el 14-11-2026: las puntas cerradas de las ramas (sin cortes) suman ~650.
		m.menor_que(float(tris), 13500.0 if hojas else 1200.0, "%s: es ligera (triángulos)" % nombre)
		m.casi(hi.y - lo.y, alto, alto * 0.15, "%s: mide de alto lo que su impostor (m)" % nombre)
		m.casi(maxf(hi.x - lo.x, hi.z - lo.z), ancho, ancho * 0.25, "%s: y de ancho (m)" % nombre)
		m.casi(lo.y, 0.0, 0.1, "%s: con el pie en el origen (m)" % nombre)
		m.menor_que(meneo_pie, 0.05, "%s: el pie no se mece" % nombre)
		# Las aletas del pie tienen CUERPO a lo largo de todo su recorrido, no solo junto al tronco (el
		# usuario, 4-11-2026: primero eran un plano y luego, de dos caras, seguían viéndose finas). Cada
		# vértice del pie de una aleta tiene, a su mismo radio, el pie de la otra cara: su separación es el
		# grosor de la aleta en el suelo. Mediana entre 1,6 y 4 m del eje.
		var pies := PackedVector3Array()
		for s2 in malla.get_surface_count():
			for p in (malla.surface_get_arrays(s2)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var r := Vector2(p.x, p.z).length()
				if p.y < 0.05 and r > 1.6 and r < 4.0 and not pies.has(p):
					pies.append(p)
		var gruesos: Array[float] = []
		for p in pies:
			var rp := Vector2(p.x, p.z).length()
			var d := INF
			for q in pies:
				if q != p and absf(Vector2(q.x, q.z).length() - rp) < 0.15:
					d = minf(d, p.distance_to(q))
			if d < 3.0:
				gruesos.append(d)
		gruesos.sort()
		m.comprobar(gruesos.size() >= 18, "%s: hay pies de aleta" % nombre, str(gruesos.size()))
		if not gruesos.is_empty():
			m.mayor_que(gruesos[gruesos.size() / 2], 0.9, "%s: las aletas son gruesas (m en el suelo)" % nombre)
		m.mayor_que(meneo_max, 0.6, "%s: y las hojas sí" % nombre)
		# Sin cortes (el usuario, 14-11-2026: "ramas que no salen por completo de otra y se ven los cortes"):
		# ninguna rama acaba en una boca de tubo abierta; solo quedan abiertos los arranques, metidos en su
		# rama madre, y lo que toca el suelo.
		m.menor_que(float(_bordes_abiertos(malla, 511.5 / 1280.0, 1024.5 / 1280.0)), 0.5,
				"%s: ninguna rama acaba en boca abierta (bocas)" % nombre)
		# Y la corteza de las aletas, a la misma escala que la del fuste (el usuario: "la textura se estira en
		# las raíces"): en cada cara de la madera, los metros por unidad de UV, en las dos direcciones,
		# no pasan de 1,6 veces los del fuste.
		var est := _estiramiento_corteza(malla, 511.5 / 1280.0, 1024.5 / 1280.0)
		m.menor_que(est, 1.6, "%s: la corteza de las aletas no se estira (veces la del fuste)" % nombre)
	var imp: Texture2D = veg.impostores[e] if veg.impostores.size() > e else null
	m.comprobar(imp != null and imp.resource_path.contains("impostor_ceiba"), "ceiba: tiene su imagen de lejos")
	# Dónde sale (el usuario, 14-11-2026): en la SABANA, lo llano y abierto, pocas; ni en la selva espesa
	# ni en ladera; y lo que ya había (selva, palma real, almácigo) no se mueve.
	var espesa := 0
	var abierta := 0
	var ladera := 0
	var movidas := 0
	for i in 10000:
		var t := (i + 0.5) / 10000.0
		var en_abierto := veg.especie_en(10.0, 0.01, 0.1, t)
		abierta += 1 if en_abierto == e else 0
		espesa += 1 if veg.especie_en(10.0, 0.01, 0.9, t) == e else 0
		ladera += 1 if veg.especie_en(10.0, 0.12, 0.1, t) == e else 0
		var p := veg.prob_selva_min
		var q := p + veg.prob_palma_real
		var c := q + veg.prob_almacigo
		movidas += 1 if (t < p and en_abierto != Vegetacion.SELVA) or (t >= p and t < q and en_abierto != Vegetacion.PALMA_REAL) \
			or (t >= q and t < c and en_abierto != Vegetacion.ALMACIGO) else 0
	m.mayor_que(float(abierta), 30.0, "ceiba: sale en la sabana, llano y abierto (de 10000 candidatos)")
	m.menor_que(float(abierta), 300.0, "ceiba: y pocas, árboles sueltos")
	m.casi(float(espesa), 0.0, 0.5, "ceiba: nunca en la selva espesa")
	m.casi(float(ladera), 0.0, 0.5, "ceiba: ni en ladera")
	m.casi(float(movidas), 0.0, 0.5, "ceiba: sin quitarle sitio a la selva, la palma real ni el almácigo")


## Caña de azúcar (el usuario la eligió el 5-11-2026): una mata de cañas rectas con nudos, morado y
## amarillo, con hojas largas y estrechas arriba y secas abajo. Cultivo en masa: los cañaverales, en un
## anillo por FUERA de los platanales de cada poblado, en llano y fuera de la playa; más tupido que ellos.
static func _cana(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var veg: Vegetacion = g.get("vegetacion") if g != null else null
	if not m.comprobar(veg != null, "hay vegetación en el mundo"):
		return
	var consts: Dictionary = veg.get_script().get_script_constant_map()
	if not m.comprobar(consts.has("CANA") and int(consts["ESPECIES"]) > int(consts["CANA"]),
			"la caña es una especie más"):
		return
	var e: int = consts["CANA"]
	var malla := veg.malla(e)
	if m.comprobar(malla != null and malla.resource_path.contains("cana.glb"), "caña: es su modelo, no el marcador",
			malla.resource_path if malla != null else ""):
		var tris := 0
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var meneo_pie := 0.0
		var meneo_max := 0.0
		for s2 in malla.get_surface_count():
			var arr := malla.surface_get_arrays(s2)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix = arr[Mesh.ARRAY_INDEX]
			var col = arr[Mesh.ARRAY_COLOR]
			tris += (ix.size() if ix != null else v.size()) / 3
			for k in v.size():
				lo = lo.min(v[k])
				hi = hi.max(v[k])
				var a: float = (col as PackedColorArray)[k].a if col != null else 0.0
				if v[k].y < 0.3:
					meneo_pie = maxf(meneo_pie, a)
				meneo_max = maxf(meneo_max, a)
		var alto: float = consts["ALTO"][e]
		var ancho: float = consts["ANCHO"][e]
		# Va en masa (cañaverales): ligera.
		m.menor_que(float(tris), 700.0, "caña: es ligera (triángulos)")
		m.casi(hi.y - lo.y, alto, alto * 0.15, "caña: mide de alto lo que su impostor (m)")
		m.casi(maxf(hi.x - lo.x, hi.z - lo.z), ancho, ancho * 0.25, "caña: y de ancho (m)")
		m.casi(lo.y, 0.0, 0.1, "caña: con el pie en el origen (m)")
		m.menor_que(meneo_pie, 0.05, "caña: el pie no se mece")
		m.mayor_que(meneo_max, 0.8, "caña: y las puntas de las hojas sí")
		# Atlas de la caña (512 de alto): tallo de 128 a 384, hojas secas de 384 a 512.
		_hojas_secas(m, "caña", malla, Vector2(384.0 / 512.0, 1.01), Vector2(128.0 / 512.0, 384.5 / 512.0), 6)
	var imp: Texture2D = veg.impostores[e] if veg.impostores.size() > e else null
	m.comprobar(imp != null and imp.resource_path.contains("impostor_cana"), "caña: tiene su imagen de lejos")
	var v2 := Vegetacion.new()
	var cuadro := PackedVector2Array([Vector2(-70, -70), Vector2(70, -70), Vector2(70, 70), Vector2(-70, 70)])
	v2.poner_claros([cuadro] as Array[PackedVector2Array], PackedVector4Array([Vector4(0, 0, 100, 0)]))
	var fuera := Vector2(100.0 + v2.anillo_platanos + 40.0, 0)
	var canaveral := 0
	var en_platanal := 0
	var lejos := 0
	var playa := 0
	for i in 2000:
		var t := (i + 0.5) / 2000.0
		canaveral += 1 if v2.especie_cultivo(fuera, 10.0, 0.02, t) == e else 0
		en_platanal += 1 if v2.especie_cultivo(Vector2(125, 0), 10.0, 0.02, t) == e else 0
		lejos += 1 if v2.especie_cultivo(Vector2(800, 0), 10.0, 0.02, t) == e else 0
		playa += 1 if v2.especie_cultivo(fuera, v2.cota_orilla * 0.5, 0.02, t) == e else 0
	m.mayor_que(float(canaveral), 1000.0, "caña: tupida en su anillo, por fuera de los platanales (de 2000)")
	m.casi(float(en_platanal), 0.0, 0.5, "caña: no entre los plátanos")
	m.casi(float(lejos), 0.0, 0.5, "caña: no lejos de los poblados")
	m.casi(float(playa), 0.0, 0.5, "caña: ni en la playa")


## Plátano (el usuario lo eligió el 5-11-2026): una mata de tres troncos verdes con hojas enormes en
## arco, hojas secas colgando y un racimo con su bellota morada. Es un cultivo: sale en un ANILLO alrededor
## de cada poblado (sus platanales), en lo llano, no en la playa ni lejos de los pueblos. Las hojas nacen
## del tronco, como las frondas de las palmas: no se giran hacia la cámara.
static func _platano(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var veg: Vegetacion = g.get("vegetacion") if g != null else null
	if not m.comprobar(veg != null, "hay vegetación en el mundo"):
		return
	var consts: Dictionary = veg.get_script().get_script_constant_map()
	if not m.comprobar(consts.has("PLATANO") and int(consts["ESPECIES"]) > int(consts["PLATANO"]),
			"el plátano es una especie más"):
		return
	var e: int = consts["PLATANO"]
	var malla := veg.malla(e)
	if m.comprobar(malla != null and malla.resource_path.contains("platano.glb"), "plátano: es su modelo, no el marcador",
			malla.resource_path if malla != null else ""):
		var tris := 0
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var meneo_pie := 0.0
		var meneo_max := 0.0
		for s2 in malla.get_surface_count():
			var arr := malla.surface_get_arrays(s2)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix = arr[Mesh.ARRAY_INDEX]
			var col = arr[Mesh.ARRAY_COLOR]
			tris += (ix.size() if ix != null else v.size()) / 3
			for k in v.size():
				lo = lo.min(v[k])
				hi = hi.max(v[k])
				var a: float = (col as PackedColorArray)[k].a if col != null else 0.0
				if v[k].y < 0.3:
					meneo_pie = maxf(meneo_pie, a)
				meneo_max = maxf(meneo_max, a)
		var alto: float = consts["ALTO"][e]
		var ancho: float = consts["ANCHO"][e]
		m.menor_que(float(tris), 800.0, "plátano: es ligero (triángulos)")
		m.casi(hi.y - lo.y, alto, alto * 0.15, "plátano: mide de alto lo que su impostor (m)")
		m.casi(maxf(hi.x - lo.x, hi.z - lo.z), ancho, ancho * 0.25, "plátano: y de ancho (m)")
		m.casi(lo.y, 0.0, 0.1, "plátano: con el pie en el origen (m)")
		m.menor_que(meneo_pie, 0.05, "plátano: el pie no se mece")
		m.mayor_que(meneo_max, 0.8, "plátano: y las puntas de las hojas sí")
		# Cada tronco es un cono recortado: grueso abajo y fino donde nacen las hojas, que es lo más joven
		# (el usuario, 5-11-2026; en su imagen también). El radio de un aro sale de la distancia de cada
		# vértice a su vecino más cercano del mismo aro (la cuerda de 7 lados, 0,868 × radio): así no hace
		# falta separar los troncos, que están juntos. Aros del pie (y ≈ 0) frente a los de la cima (vértices
		# del tubo, alfa entre 0 y 0,13, sin otro del tubo por encima a menos de 25 cm).
		var pies := PackedVector3Array()
		var tubo := PackedVector3Array()
		for s2 in malla.get_surface_count():
			var arr2 := malla.surface_get_arrays(s2)
			var v2: PackedVector3Array = arr2[Mesh.ARRAY_VERTEX]
			var c2: PackedColorArray = arr2[Mesh.ARRAY_COLOR]
			var uv2: PackedVector2Array = arr2[Mesh.ARRAY_TEX_UV]
			for k in v2.size():
				var del_tallo := uv2[k].y >= 384.0 / 1152.0 and uv2[k].y < 640.5 / 1152.0
				if not del_tallo:
					continue
				if v2[k].y < 0.02 and not pies.has(v2[k]):
					pies.append(v2[k])
				elif c2[k].a > 0.001 and c2[k].a < 0.13 and not tubo.has(v2[k]):
					tubo.append(v2[k])
		var cimas := PackedVector3Array()
		for q in tubo:
			var es_cima := true
			for o in tubo:
				if o.y > q.y + 0.05 and Vector2(o.x - q.x, o.z - q.z).length() < 0.25:
					es_cima = false
					break
			if es_cima:
				cimas.append(q)
		var r_pie := _radio_aros(pies)
		var r_cima := _radio_aros(cimas)
		m.mayor_que(r_pie / maxf(r_cima, 1e-4), 2.0, "plátano: troncos en cono recortado (radio del pie / de la cima)",
				"pie %.3f m, cima %.3f m" % [r_pie, r_cima])
		# Atlas (1152 de alto): tallo de 384 a 640, hojas secas de 640 a 896 y racimo de 896 a 1152.
		_hojas_secas(m, "plátano", malla, Vector2(640.0 / 1152.0, 896.0 / 1152.0), Vector2(384.0 / 1152.0, 640.5 / 1152.0), 6)
		# El racimo tiene volumen (el usuario, 5-11-2026: en dos tarjetas cruzadas se notaba al alejarse): sus
		# caras miran a muchos rumbos. Se cuentan los rumbos (de 30°) de las caras no horizontales; dos
		# tarjetas dan 2.
		var rumbos := {}
		for t in _tiras(malla, 896.0 / 1152.0, 1.01):
			for n in t["normales"]:
				if absf(n.y) < 0.7:
					rumbos[int(floor((atan2(n.z, n.x) + PI) / (PI / 6.0))) % 12] = true
		m.mayor_que(float(rumbos.size()), 4.5, "plátano: el racimo tiene volumen (rumbos de sus caras, de 12)")
	var imp: Texture2D = veg.impostores[e] if veg.impostores.size() > e else null
	m.comprobar(imp != null and imp.resource_path.contains("impostor_platano"), "plátano: tiene su imagen de lejos")
	# El tronco son vainas de hoja solapadas, de verdes distintos (el usuario, 5-11-2026: "no es un color
	# entero"): en la fila del tronco del atlas (y de 384 a 640 de 1152) el TONO cambia, no solo la luz.
	# La corteza recoloreada de antes tenía un solo tono (luminancia × un color): verde/(r+g+b) constante.
	var tex: Texture2D = veg.texturas[e] if veg.texturas.size() > e else null
	if m.comprobar(tex != null, "plátano: tiene su atlas"):
		var img := tex.get_image()
		if img.is_compressed():
			img.decompress()
		var vals: Array[float] = []
		for y in range(int(img.get_height() * 400.0 / 1152.0), int(img.get_height() * 630.0 / 1152.0), 4):
			for x in range(int(img.get_width() * 0.4), img.get_width(), 8):
				var c := img.get_pixel(x, y)
				vals.append(c.g / maxf(c.r + c.g + c.b, 1e-3))
		var media := 0.0
		for x in vals:
			media += x / vals.size()
		var dev := 0.0
		for x in vals:
			dev += (x - media) * (x - media) / vals.size()
		m.mayor_que(sqrt(dev), 0.015, "plátano: el tronco tiene capas de verdes distintos (desviación del tono)")
	# Dónde: un poblado de prueba de 100 m de radio en el origen, en un Vegetacion aparte (el del mundo no
	# se toca). En su anillo y en llano, platanal; lejos, en la playa o en ladera empinada, no.
	var v2 := Vegetacion.new()
	var cuadro := PackedVector2Array([Vector2(-70, -70), Vector2(70, -70), Vector2(70, 70), Vector2(-70, 70)])
	v2.poner_claros([cuadro] as Array[PackedVector2Array], PackedVector4Array([Vector4(0, 0, 100, 0)]))
	var anillo := 0
	var lejos := 0
	var playa := 0
	var ladera := 0
	for i in 2000:
		var t := (i + 0.5) / 2000.0
		anillo += 1 if v2.especie_cultivo(Vector2(125, 0), 10.0, 0.02, t) == e else 0
		lejos += 1 if v2.especie_cultivo(Vector2(400, 0), 10.0, 0.02, t) == e else 0
		playa += 1 if v2.especie_cultivo(Vector2(125, 0), v2.cota_orilla * 0.5, 0.02, t) == e else 0
		ladera += 1 if v2.especie_cultivo(Vector2(125, 0), 10.0, v2.pendiente_matorral + 0.05, t) == e else 0
	m.mayor_que(float(anillo), 200.0, "plátano: sale alrededor de los poblados (de 2000)")
	m.casi(float(lejos), 0.0, 0.5, "plátano: no lejos de ellos")
	m.casi(float(playa), 0.0, 0.5, "plátano: ni en la playa")
	m.casi(float(ladera), 0.0, 0.5, "plátano: ni en ladera empinada")


## Maguey (*Agave missionum*, el usuario lo eligió el 5-11-2026): una roseta de unas treinta hojas
## gruesas, rígidas y gris verdosas, más ancha que alta. Rígido y sin modelo de hojas sueltas: sus hojas son
## la planta entera. Sale en las laderas empinadas, con la parte de la tirada que no usan ni el matorral
## ni el cactus.
static func _maguey(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var veg: Vegetacion = g.get("vegetacion") if g != null else null
	if not m.comprobar(veg != null, "hay vegetación en el mundo"):
		return
	var consts: Dictionary = veg.get_script().get_script_constant_map()
	if not m.comprobar(consts.has("MAGUEY") and int(consts["ESPECIES"]) > int(consts["MAGUEY"]),
			"el maguey es una especie más"):
		return
	var e: int = consts["MAGUEY"]
	var malla := veg.malla(e)
	if m.comprobar(malla != null and malla.resource_path.contains("maguey.glb"), "maguey: es su modelo, no el marcador",
			malla.resource_path if malla != null else ""):
		var tris := 0
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var meneo_max := 0.0
		for s2 in malla.get_surface_count():
			var arr := malla.surface_get_arrays(s2)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix = arr[Mesh.ARRAY_INDEX]
			var col = arr[Mesh.ARRAY_COLOR]
			tris += (ix.size() if ix != null else v.size()) / 3
			for k in v.size():
				lo = lo.min(v[k])
				hi = hi.max(v[k])
				meneo_max = maxf(meneo_max, (col as PackedColorArray)[k].a if col != null else 0.0)
		var alto: float = consts["ALTO"][e]
		var ancho: float = consts["ANCHO"][e]
		m.menor_que(float(tris), 800.0, "maguey: es ligero (triángulos)")
		m.casi(hi.y - lo.y, alto, alto * 0.15, "maguey: mide de alto lo que su impostor (m)")
		m.casi(maxf(hi.x - lo.x, hi.z - lo.z), ancho, ancho * 0.2, "maguey: y de ancho (m)")
		m.casi(lo.y, 0.0, 0.1, "maguey: con el pie en el origen (m)")
		m.menor_que(meneo_max, 0.1, "maguey: es rígido, no se mece")
	m.comprobar(veg.malla_hojas(e) == null, "maguey: sin modelo de hojas sueltas")
	var imp: Texture2D = veg.impostores[e] if veg.impostores.size() > e else null
	m.comprobar(imp != null and imp.resource_path.contains("impostor_maguey"), "maguey: tiene su imagen de lejos")
	var empinada := veg.pendiente_matorral + 0.05
	var en_ladera := 0
	var en_selva := 0
	var movidas := 0
	for i in 10000:
		var t := (i + 0.5) / 10000.0
		var x := veg.especie_en(10.0, empinada, 0.5, t)
		en_ladera += 1 if x == e else 0
		en_selva += 1 if veg.especie_en(10.0, 0.05, 0.5, t) == e else 0
		# La parte de la tirada del matorral queda vacía: la uva de playa ya no sube a las laderas.
		var antes := -1 if t < veg.prob_matorral else (Vegetacion.CACTUS if t < veg.prob_matorral + veg.prob_cactus else -2)
		movidas += 1 if antes >= -1 and x != antes else 0
	m.mayor_que(float(en_ladera), 300.0, "maguey: sale en las laderas empinadas (de 10000 candidatos)")
	m.menor_que(float(en_selva), 0.5, "maguey: no en la selva")
	m.casi(float(movidas), 0.0, 0.5, "maguey: sin quitarle sitio al cactus, y sin uva de playa en la ladera")


## Cactus de columna (*Pilosocereus royenii*, el usuario lo eligió el 5-11-2026): un tronco leñoso corto
## del que salen columnas verdes azuladas, rectas y de alturas distintas, con lana blanca en la punta. Es
## RÍGIDO (no se mece) y no tiene hojas: no lleva modelo de hojas sueltas. Sale en las laderas secas y
## empinadas, donde ya solo había matorral, con la parte de la tirada que no usa: el matorral no se mueve.
static func _cactus(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var veg: Vegetacion = g.get("vegetacion") if g != null else null
	if not m.comprobar(veg != null, "hay vegetación en el mundo"):
		return
	var consts: Dictionary = veg.get_script().get_script_constant_map()
	if not m.comprobar(consts.has("CACTUS") and int(consts["ESPECIES"]) > int(consts["CACTUS"]),
			"el cactus es una especie más"):
		return
	var e: int = consts["CACTUS"]
	var malla := veg.malla(e)
	if m.comprobar(malla != null and malla.resource_path.contains("cactus.glb"), "cactus: es su modelo, no el marcador",
			malla.resource_path if malla != null else ""):
		var tris := 0
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var meneo_max := 0.0
		for s2 in malla.get_surface_count():
			var arr := malla.surface_get_arrays(s2)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix = arr[Mesh.ARRAY_INDEX]
			var col = arr[Mesh.ARRAY_COLOR]
			tris += (ix.size() if ix != null else v.size()) / 3
			for k in v.size():
				lo = lo.min(v[k])
				hi = hi.max(v[k])
				meneo_max = maxf(meneo_max, (col as PackedColorArray)[k].a if col != null else 0.0)
		var alto: float = consts["ALTO"][e]
		var ancho: float = consts["ANCHO"][e]
		m.menor_que(float(tris), 1200.0, "cactus: es ligero (triángulos)")
		m.casi(hi.y - lo.y, alto, alto * 0.1, "cactus: mide de alto lo que su impostor (m)")
		m.casi(maxf(hi.x - lo.x, hi.z - lo.z), ancho, ancho * 0.25, "cactus: y de ancho (m)")
		m.casi(lo.y, 0.0, 0.1, "cactus: con el pie en el origen (m)")
		m.menor_que(meneo_max, 0.1, "cactus: es rígido, no se mece")
		# La punta de cada columna, una cúpula de LANA blanca con espinas, recortada de su imagen de Meshy
		# (el usuario, 5-11-2026: Meshy_AI_pilosocereus_column_detail, sin la flor): baja por la columna
		# más de 15 cm, no es solo un mechón en la cima. Atlas de 768: la lana, de 512 a 768.
		var lanas := _tiras(malla, 512.0 / 768.0, 1.01)
		var corta := INF
		for t in lanas:
			var y0 := INF
			var y1 := -INF
			for q in t["pts"]:
				y0 = minf(y0, (q as Vector3).y)
				y1 = maxf(y1, (q as Vector3).y)
			corta = minf(corta, y1 - y0)
		m.casi(float(lanas.size()), 11.0, 0.5, "cactus: cada columna acaba en su cúpula de lana")
		m.mayor_que(corta, 0.15, "cactus: y la lana baja por la columna (m, la más corta)")
		# Y la punta sigue las costillas de su columna (el usuario, 14-11-2026: "las puntas no tienen la
		# misma alineación que los troncos"): alrededor de la junta, el perfil de la piel (sus costillas y
		# filas de espinas, la media de la fila del atlas a lo largo) y el de lo bajo de la lana, cada uno
		# leído por la UV de su lado, van a la par.
		var tex := load("res://assets/textures/vegetacion/cactus.png") as Texture2D
		var atlas := tex.get_image() if tex != null else null
		if atlas != null and atlas.is_compressed():
			atlas.decompress()
		if m.comprobar(atlas != null, "cactus: su atlas se puede leer"):
			m.mayor_que(_alineacion_punta(malla, atlas), 0.6,
					"cactus: la punta sigue las costillas de la columna (correlación alrededor de la junta)")
	m.comprobar(veg.malla_hojas(e) == null, "cactus: sin modelo de hojas sueltas")
	var imp: Texture2D = veg.impostores[e] if veg.impostores.size() > e else null
	m.comprobar(imp != null and imp.resource_path.contains("impostor_cactus"), "cactus: tiene su imagen de lejos")
	var empinada := veg.pendiente_matorral + 0.05
	var en_ladera := 0
	var en_selva := 0
	var movidas := 0
	for i in 10000:
		var t := (i + 0.5) / 10000.0
		var x := veg.especie_en(10.0, empinada, 0.5, t)
		en_ladera += 1 if x == e else 0
		en_selva += 1 if veg.especie_en(10.0, 0.05, 0.5, t) == e else 0
		movidas += 1 if t < veg.prob_matorral and x != -1 else 0
	m.mayor_que(float(en_ladera), 300.0, "cactus: sale en las laderas empinadas (de 10000 candidatos)")
	m.menor_que(float(en_selva), 0.5, "cactus: no en la selva")
	m.casi(float(movidas), 0.0, 0.5, "cactus: en la ladera, donde estaba, y sin uva de playa en ella")


## Almácigo (*Bursera simaruba*, el usuario lo eligió el 4-11-2026): tronco corto y grueso que se abre en
## ramas retorcidas, corteza rojo cobre con escamas que dejan ver el verde, copa abierta. Sale en las
## laderas secas, donde la selva es rala, mezclado con la caoba, con la parte de la tirada que no usa
## nadie: ninguna planta de las que había cambia de sitio.
static func _almacigo(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var veg: Vegetacion = g.get("vegetacion") if g != null else null
	if not m.comprobar(veg != null, "hay vegetación en el mundo"):
		return
	var consts: Dictionary = veg.get_script().get_script_constant_map()
	if not m.comprobar(consts.has("ALMACIGO") and int(consts["ESPECIES"]) > int(consts["ALMACIGO"]),
			"el almácigo es una especie más"):
		return
	var e: int = consts["ALMACIGO"]
	for hojas in [false, true]:
		var nombre := "almácigo" + (" (hojas sueltas)" if hojas else "")
		var malla := veg.malla_hojas(e) if hojas else veg.malla(e)
		if not m.comprobar(malla != null and malla.resource_path.contains("almacigo_hojas" if hojas else "almacigo.glb"),
				"%s: es su modelo, no el marcador" % nombre, malla.resource_path if malla != null else ""):
			continue
		var tris := 0
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var meneo_pie := 0.0
		var meneo_max := 0.0
		for s2 in malla.get_surface_count():
			var arr := malla.surface_get_arrays(s2)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix = arr[Mesh.ARRAY_INDEX]
			var col = arr[Mesh.ARRAY_COLOR]
			tris += (ix.size() if ix != null else v.size()) / 3
			for k in v.size():
				lo = lo.min(v[k])
				hi = hi.max(v[k])
				var a: float = (col as PackedColorArray)[k].a if col != null else 0.0
				if v[k].y < 0.3:
					meneo_pie = maxf(meneo_pie, a)
				meneo_max = maxf(meneo_max, a)
		var alto: float = consts["ALTO"][e]
		var ancho: float = consts["ANCHO"][e]
		m.menor_que(float(tris), 6000.0 if hojas else 1200.0, "%s: es ligera (triángulos)" % nombre)
		m.casi(hi.y - lo.y, alto, alto * 0.15, "%s: mide de alto lo que su impostor (m)" % nombre)
		m.casi(maxf(hi.x - lo.x, hi.z - lo.z), ancho, ancho * 0.25, "%s: y de ancho (m)" % nombre)
		m.casi(lo.y, 0.0, 0.1, "%s: con el pie en el origen (m)" % nombre)
		m.menor_que(meneo_pie, 0.05, "%s: el pie no se mece" % nombre)
		m.mayor_que(meneo_max, 0.6, "%s: y las hojas sí" % nombre)
	var imp: Texture2D = veg.impostores[e] if veg.impostores.size() > e else null
	m.comprobar(imp != null and imp.resource_path.contains("impostor_almacigo"), "almácigo: tiene su imagen de lejos")
	# Su corteza es ROJA (rojo cobre con verde): en el atlas, la fila de corteza tira a rojo, no a gris.
	var tex: Texture2D = veg.texturas[e] if veg.texturas.size() > e else null
	if m.comprobar(tex != null and tex.resource_path.contains("almacigo"), "almácigo: tiene su atlas"):
		var img := tex.get_image()
		if img.is_compressed():
			img.decompress()
		var suma := Color(0, 0, 0)
		var n := 0
		for y in range(int(img.get_height() * 0.45), int(img.get_height() * 0.75), 8):
			for x in range(0, img.get_width(), 8):
				suma += img.get_pixel(x, y)
				n += 1
		var medio := suma / maxf(n, 1)
		m.mayor_que(medio.r - medio.b, 0.2, "almácigo: la corteza es rojiza (rojo − azul)")
	var rala := 0
	var espesa := 0
	var movidas := 0
	for i in 10000:
		var t := (i + 0.5) / 10000.0
		var en_rala := veg.especie_en(10.0, 0.05, 0.1, t)
		rala += 1 if en_rala == e else 0
		espesa += 1 if veg.especie_en(10.0, 0.05, 0.9, t) == e else 0
		var p := lerpf(veg.prob_selva_min, veg.prob_selva_max, 0.0)
		var q := p + veg.prob_palma_real
		movidas += 1 if (t < p and en_rala != Vegetacion.SELVA) or (t >= p and t < q and en_rala != Vegetacion.PALMA_REAL) else 0
	m.mayor_que(float(rala), 200.0, "almácigo: sale en la selva rala (de 10000 candidatos)")
	m.menor_que(float(espesa), 0.5, "almácigo: no en la espesa")
	m.casi(float(movidas), 0.0, 0.5, "almácigo: sin quitarle sitio a la caoba ni a la palma real")


## Los modelos de cerca de las otras tres especies, hechos como la palmera: madera de geometría con
## normales suaves y corteza de Poly Haven, hojas en tarjetas recortadas. Miden lo mismo que su
## impostor (ALTO × ANCHO), que es la imagen de Meshy de la que salen. Y las cuatro llevan mapa de
## normales en la madera.
static func _plantas(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var veg: Object = g.get("vegetacion") if g != null else null
	if not m.comprobar(veg != null and veg.has_method("malla"), "hay vegetación en el mundo"):
		return
	var consts: Dictionary = veg.get_script().get_script_constant_map()
	var nombres := ["palmera", "mangle", "selva", "matorral", "palma real", "ceiba", "almácigo", "cactus", "maguey", "plátano", "caña"]
	# Triángulos que se le dan a cada una: el mangle y la caoba tienen mucha madera.
	var tope := [700, 950, 1000, 700]
	for e in range(1, 4):
		var nombre: String = nombres[e]
		var malla := veg.call("malla", e) as Mesh
		if not m.comprobar(malla != null and malla.resource_path.contains(nombre),
				"%s: es su modelo, no el marcador" % nombre, malla.resource_path if malla != null else ""):
			continue
		var tris := 0
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var meneo_pie := 0.0
		var meneo_max := 0.0
		var con_uv := true
		var por_punto := {}
		var peor_ang := 0.0
		for s in malla.get_surface_count():
			var arr := malla.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var ix = arr[Mesh.ARRAY_INDEX]
			var col = arr[Mesh.ARRAY_COLOR]
			tris += (ix.size() if ix != null else v.size()) / 3
			con_uv = con_uv and arr[Mesh.ARRAY_TEX_UV] != null
			for k in v.size():
				lo = lo.min(v[k])
				hi = hi.max(v[k])
				var a: float = (col as PackedColorArray)[k].a if col != null else 0.0
				if v[k].y < 0.3:
					meneo_pie = maxf(meneo_pie, a)
				meneo_max = maxf(meneo_max, a)
				# La madera (meneo < 0,5) se sombrea redonda: misma normal en un mismo punto.
				if a < 0.5:
					var clave := Vector3i((v[k] * 1000.0).round())
					if por_punto.has(clave):
						peor_ang = maxf(peor_ang, rad_to_deg((por_punto[clave] as Vector3).angle_to(nor[k])))
					else:
						por_punto[clave] = nor[k]
		var alto: float = consts["ALTO"][e]
		var ancho: float = consts["ANCHO"][e]
		m.menor_que(float(tris), float(tope[e]), "%s: es ligero (triángulos)" % nombre)
		m.casi(hi.y - lo.y, alto, alto * 0.15, "%s: mide de alto lo que su impostor (m)" % nombre)
		m.casi(maxf(hi.x - lo.x, hi.z - lo.z), ancho, ancho * 0.2, "%s: y de ancho (m)" % nombre)
		m.casi(lo.y, 0.0, 0.1, "%s: con el pie en el origen (m)" % nombre)
		m.menor_que(meneo_pie, 0.05, "%s: el pie no se mece" % nombre)
		m.mayor_que(meneo_max, 0.6, "%s: y las hojas sí" % nombre)
		m.comprobar(con_uv, "%s: lleva UV" % nombre)
		m.menor_que(peor_ang, 5.0, "%s: la madera se ve redonda (° entre normales en un punto)" % nombre)
		var mat: ShaderMaterial = veg.call("material_planta", e)
		var tex: Texture2D = mat.get_shader_parameter("textura") if mat != null else null
		var hueco := 0.0
		if tex != null:
			var img := tex.get_image()
			if img.is_compressed():
				img.decompress()
			var n := 0
			for y in range(0, img.get_height(), 4):
				for x in range(0, img.get_width(), 4):
					n += 1
					hueco += 1.0 if img.get_pixel(x, y).a < 0.5 else 0.0
			hueco /= maxf(n, 1)
		m.mayor_que(hueco, 0.1, "%s: las hojas son tarjetas recortadas (fracción transparente)" % nombre)
	for e in Vegetacion.ESPECIES:
		var mat: ShaderMaterial = veg.call("material_planta", e)
		m.comprobar(mat != null and mat.get_shader_parameter("normales") != null,
			"%s: la madera lleva mapa de normales" % nombres[e])


## De muy cerca, la copa de hojas SUELTAS (la imagen de cada hoja de Meshy), no de ramilletes: con
## ramilletes en planos cruzados se ve cómo está hecha (el usuario, 23-10-2026). Y la luz de las hojas
## se calcula como si la copa fuera una esfera, para que se vea un volumen y no planos sueltos.
static func _hojas(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var veg: Object = g.get("vegetacion") if g != null else null
	if not m.comprobar(veg != null and veg.has_method("malla_hojas"), "la vegetación tiene modelos de hojas sueltas"):
		return
	var consts: Dictionary = veg.get_script().get_script_constant_map()
	var nombres := ["palmera", "mangle", "selva", "matorral"]
	var minimo := [0, 1500, 1000, 600]
	var d_hojas := float(veg.get("distancia_hojas"))
	for e in range(1, 4):
		var nombre: String = nombres[e]
		var malla := veg.call("malla_hojas", e) as Mesh
		if not m.comprobar(malla != null and malla.resource_path.contains(nombre + "_hojas"),
				"%s: tiene su modelo de hojas sueltas" % nombre, malla.resource_path if malla != null else ""):
			continue
		var tris := 0
		var hojas := 0
		var rellenos := 0
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for s in malla.get_surface_count():
			var arr := malla.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix = arr[Mesh.ARRAY_INDEX]
			var col = arr[Mesh.ARRAY_COLOR]
			var n_ix: int = ix.size() if ix != null else v.size()
			tris += n_ix / 3
			for k in v.size():
				lo = lo.min(v[k])
				hi = hi.max(v[k])
			if col != null and ix != null:
				for t in range(0, n_ix, 3):
					var c: Color = (col as PackedColorArray)[ix[t]]
					hojas += 1 if c.a >= 0.6 else 0
					# Las tarjetas de relleno iban en gris (follaje oscuro por dentro).
					rellenos += 1 if c.a >= 0.6 and c.r < 0.9 else 0
		# Cada hoja es una tarjeta: se cuentan las tarjetas, no los triángulos (ya no son siempre dos).
		var tex := (veg.call("material_hojas", e) as ShaderMaterial).get_shader_parameter("textura") as Texture2D
		var tarjetas := _tarjetas_hoja(malla, tex)
		# Con ramitos (mangle, uva) cada tarjeta lleva varias hojas pintadas; cuántas lo dice el generador.
		var est = JSON.parse_string(FileAccess.get_file_as_string("res://fuentes/blend/vegetacion/%s_ramas.json" % nombre))
		var por_tarjeta: int = int(est.get("hojas_por_tarjeta", 1)) if est is Dictionary else 1
		hojas = tarjetas.size() * por_tarjeta
		# Sin rellenos de follaje oscuro dentro de la copa: no se ven bien (el usuario, 24-10-2026).
		m.comprobar(rellenos == 0, "%s: sin tarjetas de relleno en la copa" % nombre, "%d triángulos" % rellenos)
		var alto: float = consts["ALTO"][e]
		var ancho: float = consts["ANCHO"][e]
		m.mayor_que(float(hojas), float(minimo[e]), "%s: lleva hojas sueltas (cuántas)" % nombre)
		m.menor_que(float(tris), 6000.0, "%s: y sigue siendo ligero (triángulos)" % nombre)
		m.casi(hi.y - lo.y, alto, alto * 0.15, "%s: mide de alto lo que su impostor (m)" % nombre)
		m.casi(maxf(hi.x - lo.x, hi.z - lo.z), ancho, ancho * 0.2, "%s: y de ancho (m)" % nombre)
		m.casi(lo.y, 0.0, 0.1, "%s: con el pie en el origen (m)" % nombre)
		m.mayor_que(_hojas_en_ramas(malla, [0.0, 0.2, 0.55, 0.2][e]), 0.9,
			"%s: las hojas nacen de una rama, no flotan (fracción)" % nombre)
		# Cada hoja nace del tallo POR SU PECIOLO, con la punta hacia fuera, y sin apilarse unas encima
		# de otras (el usuario, 24-10-2026: solapadas, sueltas del tallo y algunas del revés).
		# Cada hoja en DOS triángulos con la forma de cuatro vértices que menos hueco transparente deja:
		# los píxeles transparentes la tarjeta gráfica los calcula enteros y los tira (el usuario,
		# 24-10-2026). No más hueco que el rectángulo ni que el mejor rombo; más vértices no salió a cuenta
		# (el octógono costó un 24 % más en el bosque).
		var hueco := _hueco_de_tarjeta(tarjetas, tex)
		# La caoba, de hoja compuesta, va en piezas: un cuadrilátero por foliolo y otro para el raquis.
		var tope_tris := 16 if e == Vegetacion.SELVA else 2
		m.comprobar(int(tarjetas[0]["tris"]) <= tope_tris if not tarjetas.is_empty() else false,
			"%s: cada hoja son como mucho %d triángulos" % [nombre, tope_tris],
			"%d" % (int(tarjetas[0]["tris"]) if not tarjetas.is_empty() else -1))
		m.menor_que(hueco.x, minf(hueco.y, hueco.z) + 0.005,
			"%s: y su forma deja menos hueco que el rectángulo (%.0f %%) y que el rombo (%.0f %%) (fracción)"
			% [nombre, 100.0 * hueco.y, 100.0 * hueco.z])
		var hh := _hojas_y_peciolos(malla, [0.0, 0.055, 0.1, 0.045][e], tex)
		m.mayor_que(hh["peciolo_en_tallo"], 0.97, "%s: cada hoja tiene el peciolo sobre su ramita (fracción)" % nombre)
		m.mayor_que(hh["punta_fuera"], 0.97, "%s: y la punta más lejos del tallo que el peciolo (fracción)" % nombre)
		m.menor_que(hh["apiladas"], 0.05, "%s: sin hojas apiladas (fracción con otra casi encima)" % nombre)
		# Con viento, la hoja se mece lo que su ramita: si no, se despega de ella. El alfa de la hoja
		# lleva 0,6 + el meneo de la madera donde nace, y el material resta ese 0,6.
		m.menor_que(hh["meneo_distinto"], 0.03, "%s: la hoja se mece lo que su ramita (peor diferencia de alfa)" % nombre)
		var sigue := true
		for mat in [veg.call("material_planta", e), veg.call("material_planta_lejos", e), veg.call("material_hojas", e)]:
			var v = (mat as ShaderMaterial).get_shader_parameter("hojas_con_madera")
			sigue = sigue and v != null and bool(v)
		m.comprobar(sigue, "%s: y su material lo sabe (hojas_con_madera)" % nombre)
		# Las ramas crecen como en un árbol: de cada punto salen como mucho tres (lo normal, una o
		# dos), y se ramifican varios niveles hasta las puntas. Antes salían 6-8 ramitas del mismo
		# nudo, en abanico (el usuario, 24-10-2026). La estructura la guarda el generador junto al
		# modelo (`blender_src/plantas.py`).
		var ruta_r := "res://fuentes/blend/vegetacion/%s_ramas.json" % nombre
		var ramas = JSON.parse_string(FileAccess.get_file_as_string(ruta_r)) if FileAccess.file_exists(ruta_r) else null
		if m.comprobar(ramas != null, "%s: el generador dejó la estructura de sus ramas" % nombre, ruta_r):
			var max_hijos := 0
			var con_varios := 0
			for nudo in ramas["nudos"]:
				max_hijos = maxi(max_hijos, int(nudo["hijos"]))
				con_varios += 1 if int(nudo["hijos"]) >= 2 else 0
			m.menor_que(float(max_hijos), 3.5, "%s: de un mismo punto salen como mucho tres ramas" % nombre)
			m.mayor_que(float(ramas["niveles"]), 2.5, "%s: y se ramifica en varios niveles" % nombre)
			if e == Vegetacion.SELVA:
				# Donde el fuste se abre en tres, las ramas maestras ARRANCAN casi tan gruesas como él y
				# entre las tres tienen más sección que el tronco: con 0,24 m sobre un fuste de 0,38 sus
				# bases quedaban dentro y asomaban finas (el usuario, 25-10-2026).
				var hq = ramas.get("horquilla")
				var ok_h: bool = hq is Dictionary and not (hq["maestras"] as Array).is_empty()
				var r_t := float(hq["tronco"]) if ok_h else 1.0
				var r_min := 9.0
				var seccion := 0.0
				if ok_h:
					for r in hq["maestras"]:
						r_min = minf(r_min, float(r))
						seccion += float(r) * float(r)
				m.mayor_que(r_min / r_t, 0.8, "caoba: cada rama maestra arranca casi tan gruesa como el fuste (radio)")
				m.mayor_que(seccion / (r_t * r_t), 1.0, "caoba: y las tres juntas, más sección que el fuste")
			m.mayor_que(float(con_varios), 5.0, "%s: con bifurcaciones de verdad (nudos con dos o tres)" % nombre)
		var mh: ShaderMaterial = veg.call("material_hojas", e)
		var mp: ShaderMaterial = veg.call("material_planta", e)
		m.comprobar(mh != null and absf(float(mh.get_shader_parameter("hasta")) - d_hojas) < 0.01
			and absf(float(mp.get_shader_parameter("desde")) - d_hojas) < 0.01,
			"%s: hojas sueltas hasta %.0f m y ramilletes desde ahí" % [nombre, d_hojas])
	# Luz de volumen en todas las copas, de hojas sueltas y de ramilletes.
	var esfera_ok := true
	for e in Vegetacion.ESPECIES:
		for mat in [veg.call("material_planta", e), veg.call("material_planta_lejos", e)] + \
				([veg.call("material_hojas", e)] if not Vegetacion.es_palma(e) else []):
			var f = (mat as ShaderMaterial).get_shader_parameter("esfera")
			var c = (mat as ShaderMaterial).get_shader_parameter("centro_copa")
			esfera_ok = esfera_ok and f != null and float(f) > 0.3 and c != null \
				and (c as Vector3).y > 0.3 * float(consts["ALTO"][e]) and (c as Vector3).y < float(consts["ALTO"][e])
	m.comprobar(esfera_ok, "las copas se iluminan como un volumen (normales de esfera)")



## Para probar la vegetación, «Navegar el Caribe» arranca junto a una playa con mangle, caoba y uva
## de playa (el usuario, 24-10-2026: "tengo que navegar y llegar a una isla"). Lo pide el ajuste de
## proyecto `marea_negra/pruebas/arranque` (vacío = donde está el barco en la escena), solo en esa
## escena (no en las pruebas ni en las otras del menú) y solo si no se ha pedido `--en`.
static func _arranque_pruebas(m: MarcoPruebas, arbol: SceneTree, arch: Archipielago) -> void:
	var o := arbol.root.get_node_or_null("Origen")
	var valor := str(ProjectSettings.get_setting("marea_negra/pruebas/arranque", ""))
	if not m.comprobar(valor != "" and o != null and o.has_method("arranque_pedido"),
			"hay un arranque de pruebas junto a la vegetación", valor):
		return
	var navegar := "res://scenes/world/main_world.tscn"
	m.comprobar(o.call("arranque_pedido", PackedStringArray(), navegar) == valor
		and o.call("arranque_pedido", PackedStringArray(), "res://scenes/world/tormenta.tscn") == ""
		and o.call("arranque_pedido", PackedStringArray(), "res://tests/pruebas.tscn") == ""
		and o.call("arranque_pedido", PackedStringArray(["--en", "Norman Island"]), navegar) == "Norman Island",
		"solo en «Navegar el Caribe», y `--en` manda sobre él")
	var g := arbol.get_first_node_in_group("tierra")
	var rel: Relieve = g.get("relieve") if g != null else null
	var veg: Vegetacion = g.get("vegetacion") if g != null else null
	var p = o.destino_de(PackedStringArray(["--en", valor]), arch)
	if not m.comprobar(p != null and rel != null and veg != null, "el arranque es un punto del mapa", valor):
		return
	m.menor_que(rel.altura_en(p), -3.0, "con agua de sobra para el barco (fondo, m)")
	# Las tres plantas de ramas a menos de 150 m, y tierra a menos de 60 m delante (al norte, −Z, que es
	# hacia donde mira el barco al arrancar).
	var cuenta := []
	cuenta.resize(Vegetacion.ESPECIES)
	cuenta.fill(0)
	var cel: Vector2i = rel.celda_de(p)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var c := cel + Vector2i(dx, dz)
			if not rel.tiene(c):
				continue
			var datos: Dictionary = veg.poblar(rel, c)
			var pts: PackedVector3Array = datos["puntos"]
			var esp: PackedByteArray = datos["especies"]
			for i in pts.size():
				if (Vector2(c.x, c.y) * rel.celda + Vector2(pts[i].x, pts[i].z)).distance_to(p) < 150.0:
					cuenta[esp[i]] += 1
	m.comprobar(cuenta[Vegetacion.MANGLE] > 0 and cuenta[Vegetacion.SELVA] > 0 and cuenta[Vegetacion.MATORRAL] > 0,
		"con mangle, caoba y uva de playa a menos de 150 m",
		"palmera %d, mangle %d, selva %d, uva %d, palma real %d, ceiba %d, almácigo %d, cactus %d, maguey %d, plátano %d, caña %d" % cuenta)
	var tierra := false
	for k in range(1, 13):
		tierra = tierra or rel.altura_en(p + Vector2(0, -5.0 * k)) > 0.0
	m.comprobar(tierra, "y la playa delante de la proa, a menos de 60 m")


## Las tarjetas de hoja suelta (alfa ≥ 0,6) del modelo, cada una con sus triángulos juntos: comparten
## vértices en la MISMA POSICIÓN (por índice no: el exportador parte algunos vértices por las tangentes,
## y una tarjeta salía como dos). Y las piezas de una hoja COMPUESTA (la caoba: un cuadrilátero por
## foliolo, sin vértices comunes) se juntan por estar en el MISMO PLANO y a menos de un metro. La hoja de Meshy está en el atlas con el peciolo ABAJO y al centro:
## el peciolo es el punto de la tarjeta con la v mayor y la u del medio, y la punta, el de la v menor.
## Se llevan al espacio del modelo con la transformación afín del triángulo de más área en UV (la
## tarjeta es plana). Sirve sea la tarjeta un rectángulo o el polígono del contorno de la hoja.
static func _tarjetas_hoja(malla: Mesh, tex: Texture2D = null) -> Array:
	var r: Array = []
	var img: Image = null
	if tex != null:
		img = tex.get_image()
		if img.is_compressed():
			img.decompress()
	var uv_pec := Vector2.INF
	var uv_punta := Vector2.INF
	for s in malla.get_surface_count():
		var arr := malla.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var ix = arr[Mesh.ARRAY_INDEX]
		var col = arr[Mesh.ARRAY_COLOR]
		if col == null or ix == null:
			continue
		# Cada índice a uno canónico por su posición (al décimo de milímetro).
		var canon := {}
		var de_pos := {}
		for i in v.size():
			var key := Vector3i((v[i] * 10000.0).round())
			if not de_pos.has(key):
				de_pos[key] = i
			canon[i] = de_pos[key]
		var padre := {}
		var raiz := func(i: int) -> int:
			while padre[i] != i:
				i = padre[i]
			return i
		var tris: Array = []
		for t in range(0, ix.size(), 3):
			if (col as PackedColorArray)[ix[t]].a < 0.6:
				continue
			tris.append(t)
			for j in 3:
				if not padre.has(canon[ix[t + j]]):
					padre[canon[ix[t + j]]] = canon[ix[t + j]]
			var a: int = raiz.call(canon[ix[t]])
			for j in range(1, 3):
				var b: int = raiz.call(canon[ix[t + j]])
				if a != b:
					padre[b] = a
		var grupos := {}
		for t in tris:
			var g: int = raiz.call(canon[ix[t]])
			if not grupos.has(g):
				grupos[g] = []
			(grupos[g] as Array).append(t)
		# Piezas coplanarias y cercanas, a una sola hoja.
		var plano := {}
		var celdas := {}
		for g in grupos:
			var t0: int = grupos[g][0]
			var nn := (v[ix[t0 + 1]] - v[ix[t0]]).cross(v[ix[t0 + 2]] - v[ix[t0]]).normalized()
			plano[g] = [nn, nn.dot(v[ix[t0]]), v[ix[t0]]]
			var cc := Vector3i((v[ix[t0]]).floor())
			if not celdas.has(cc):
				celdas[cc] = []
			(celdas[cc] as Array).append(g)
		var une := {}
		for g in grupos:
			une[g] = g
		var raiz_g := func(i: int) -> int:
			while une[i] != i:
				i = une[i]
			return i
		for g in grupos:
			var pg: Array = plano[g]
			var cc := Vector3i((pg[2] as Vector3).floor())
			for dz in range(-1, 2):
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						for o in celdas.get(cc + Vector3i(dx, dy, dz), []):
							var po: Array = plano[o]
							if o != g and (pg[0] as Vector3).dot(po[0]) > 0.9995 and absf(float(pg[1]) - float(po[1])) < 0.002 									and (pg[2] as Vector3).distance_to(po[2]) < 1.0:
								var a1: int = raiz_g.call(g)
								var a2: int = raiz_g.call(o)
								if a1 != a2:
									une[a2] = a1
		var hojas_g := {}
		for g in grupos:
			var r_g: int = raiz_g.call(g)
			if not hojas_g.has(r_g):
				hojas_g[r_g] = []
			(hojas_g[r_g] as Array).append_array(grupos[g])
		grupos = hojas_g
		for g in grupos:
			var lo := Vector2(INF, INF)
			var hi := -lo
			var mejor := -1
			var area_mejor := -1.0
			var area_uv := 0.0
			for t in grupos[g]:
				for j in 3:
					lo = lo.min(uv[ix[t + j]])
					hi = hi.max(uv[ix[t + j]])
				var d1: Vector2 = uv[ix[t + 1]] - uv[ix[t]]
				var d2: Vector2 = uv[ix[t + 2]] - uv[ix[t]]
				var ar := absf(d1.cross(d2)) * 0.5
				area_uv += ar
				if ar > area_mejor:
					area_mejor = ar
					mejor = t
			var a0: Vector3 = v[ix[mejor]]
			var e1: Vector3 = v[ix[mejor + 1]] - a0
			var e2: Vector3 = v[ix[mejor + 2]] - a0
			var u0: Vector2 = uv[ix[mejor]]
			var f1: Vector2 = uv[ix[mejor + 1]] - u0
			var f2: Vector2 = uv[ix[mejor + 2]] - u0
			var det := f1.cross(f2)
			var al_modelo := func(q: Vector2) -> Vector3:
				var w := q - u0
				return a0 + e1 * (w.cross(f2) / det) + e2 * (f1.cross(w) / det)
			var umed := (lo.x + hi.x) * 0.5
			var pec := Vector2(umed, hi.y)
			var pun := Vector2(umed, lo.y)
			if img != null:
				# Con la tarjeta ajustada a la hoja (un rombo) su caja ya no es la de la hoja: el peciolo
				# se busca en la imagen, una vez (todas usan la misma celda).
				if uv_pec == Vector2.INF:
					var picos := _pie_y_punta(img, lo, hi)
					uv_pec = picos[0]
					uv_punta = picos[1]
				pec = uv_pec
				pun = uv_punta
			var verts := PackedVector3Array()
			for t in grupos[g]:
				for j in 3:
					verts.append(v[ix[t + j]])
			r.append({"vertices": verts, "tris": (grupos[g] as Array).size(), "peciolo": al_modelo.call(pec), "punta": al_modelo.call(pun),
				"normal": e1.cross(e2).normalized(), "alfa": (col as PackedColorArray)[ix[mejor]].a,
				"uv_lo": lo, "uv_hi": hi, "area_uv": area_uv})
	return r


## El peciolo y la punta de la hoja en UV: el centro de la fila opaca más baja y el de la más alta dentro
## de la caja `lo`-`hi` del atlas.
static func _pie_y_punta(img: Image, lo: Vector2, hi: Vector2) -> Array:
	var w := img.get_width()
	var h := img.get_height()
	var abajo := -1
	var arriba := -1
	var xs_abajo := []
	var xs_arriba := []
	for y in range(int(lo.y * h), int(ceilf(hi.y * h))):
		var xs := []
		for x in range(int(lo.x * w), int(ceilf(hi.x * w))):
			if img.get_pixel(x, y).a > 0.5:
				xs.append(x)
		if xs.is_empty():
			continue
		if arriba < 0:
			arriba = y
			xs_arriba = xs
		abajo = y
		xs_abajo = xs
	var media := func(a: Array) -> float:
		var t := 0.0
		for x in a:
			t += x
		return t / a.size() + 0.5
	return [Vector2(media.call(xs_abajo) / w, (abajo + 1.0) / h), Vector2(media.call(xs_arriba) / w, float(arriba) / h)]


## Hueco transparente de la tarjeta de hoja (x), del rectángulo que envuelve la hoja (y) y del rombo
## más pequeño que la envuelve (z, con la inclinación que mejor le vaya), medidos en el atlas sobre la
## primera tarjeta (todas usan la misma celda). Hueco = 1 − píxeles opacos / área en píxeles.
static func _hueco_de_tarjeta(tarjetas: Array, tex: Texture2D) -> Vector3:
	if tarjetas.is_empty() or tex == null:
		return Vector3.ONE
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	var w := img.get_width()
	var h := img.get_height()
	var tj: Dictionary = tarjetas[0]
	var lo: Vector2 = tj["uv_lo"]
	var hi: Vector2 = tj["uv_hi"]
	# Lo opaco dentro de la caja de la tarjeta, sin margen: encima de la celda de la hoja está la fila de
	# corteza, opaca, y con 4 px de más se colaba en la cuenta. La tarjeta envuelve la hoja entera.
	var x0 := int(lo.x * w)
	var y0 := int(lo.y * h)
	var x1 := int(ceilf(hi.x * w))
	var y1 := int(ceilf(hi.y * h))
	var opacos := PackedVector2Array()
	var cmin := Vector2(INF, INF)
	var cmax := -cmin
	for y in range(maxi(y0, 0), mini(y1, h)):
		for x in range(maxi(x0, 0), mini(x1, w)):
			if img.get_pixel(x, y).a > 0.5:
				# Las cuatro esquinas: la tarjeta tiene que cubrir el píxel entero, y el rombo también.
				for q in [Vector2(x, y), Vector2(x + 1, y), Vector2(x, y + 1), Vector2(x + 1, y + 1)]:
					opacos.append(q)
				cmin = cmin.min(Vector2(x, y))
				cmax = cmax.max(Vector2(x + 1, y + 1))
	var n := float(opacos.size()) / 4.0
	var envuelta := Geometry2D.convex_hull(opacos)
	var rombo := INF
	for g in range(5, 86):
		var c := cos(deg_to_rad(g))
		var s := sin(deg_to_rad(g))
		# Las cuatro rectas de apoyo (±c, ±s): un rombo de diagonales vertical y horizontal.
		var d := [-INF, -INF, -INF, -INF]
		var nrm := [Vector2(c, s), Vector2(-c, s), Vector2(-c, -s), Vector2(c, -s)]
		for p in envuelta:
			for k in 4:
				d[k] = maxf(d[k], p.dot(nrm[k]))
		var vs: Array[Vector2] = []
		for k in 4:
			var a: Vector2 = nrm[k]
			var b: Vector2 = nrm[(k + 1) % 4]
			var det := a.x * b.y - a.y * b.x
			vs.append(Vector2((d[k] * b.y - a.y * d[(k + 1) % 4]) / det, (a.x * d[(k + 1) % 4] - d[k] * b.x) / det))
		var area := 0.0
		for k in 4:
			area += vs[k].cross(vs[(k + 1) % 4])
		rombo = minf(rombo, absf(area) * 0.5)
	return Vector3(1.0 - n / (float(tj["area_uv"]) * w * h), 1.0 - n / ((cmax.x - cmin.x) * (cmax.y - cmin.y)),
		1.0 - n / rombo)


## Cómo nace cada hoja suelta (ver `_tarjetas_hoja`). Devuelve las fracciones de hojas con el peciolo a
## menos de `tope` m de la madera, con la punta más lejos de la madera que el peciolo, y con el
## centro de otra hoja a menos de un tercio de su largo y casi en el mismo plano (apiladas); y la peor
## diferencia entre el meneo de la hoja (alfa − 0,6) y el de la madera más cercana a su peciolo.
static func _hojas_y_peciolos(malla: Mesh, tope: float, tex: Texture2D = null) -> Dictionary:
	var madera: Array = []      # [a, b, alfa en a, alfa en b]
	var hojas: Array = []       # [peciolo, punta, normal, alfa]
	for s in malla.get_surface_count():
		var arr := malla.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var ix = arr[Mesh.ARRAY_INDEX]
		var col = arr[Mesh.ARRAY_COLOR]
		if col == null or ix == null:
			continue
		for t in range(0, ix.size(), 3):
			var k := [ix[t], ix[t + 1], ix[t + 2]]
			var a: float = (col as PackedColorArray)[k[0]].a
			if a < 0.5:
				for j in 3:
					madera.append([v[k[j]], v[k[(j + 1) % 3]], (col as PackedColorArray)[k[j]].a,
						(col as PackedColorArray)[k[(j + 1) % 3]].a])
				continue
	for tj in _tarjetas_hoja(malla, tex):
		hojas.append([tj["peciolo"], tj["punta"], tj["normal"], tj["alfa"]])
	if hojas.is_empty() or madera.is_empty():
		return {"peciolo_en_tallo": 0.0, "punta_fuera": 0.0, "apiladas": 1.0, "meneo_distinto": 1.0}
	var rejilla := {}
	for ab in madera:
		var c := Vector3i((((ab[0] as Vector3) + (ab[1] as Vector3)) * 0.5).floor())
		if not rejilla.has(c):
			rejilla[c] = []
		(rejilla[c] as Array).append(ab)
	var en_tallo := 0
	var fuera := 0
	var peor_meneo := 0.0
	var centros := {}
	for h in hojas:
		var dp := INF
		var dt := INF
		var a_madera := 0.0
		for p_i in 2:
			var p: Vector3 = h[p_i]
			var c0 := Vector3i(p.floor())
			for dz in range(-1, 2):
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						for ab in rejilla.get(c0 + Vector3i(dx, dy, dz), []):
							var q := Geometry3D.get_closest_point_to_segment(p, ab[0], ab[1])
							var d := p.distance_to(q)
							if p_i == 0 and d < dp:
								dp = d
								# Interpolado como lo interpola la tarjeta gráfica a lo largo de la arista.
								var lab := (ab[0] as Vector3).distance_to(ab[1])
								a_madera = lerpf(ab[2], ab[3], (ab[0] as Vector3).distance_to(q) / lab if lab > 1e-6 else 0.0)
							elif p_i == 1:
								dt = minf(dt, d)
		en_tallo += 1 if dp < tope else 0
		fuera += 1 if dt > dp else 0
		peor_meneo = maxf(peor_meneo, absf(float(h[3]) - 0.6 - a_madera))
		var centro: Vector3 = ((h[0] as Vector3) + (h[1] as Vector3)) * 0.5
		var cc := Vector3i((centro * 4.0).floor())
		if not centros.has(cc):
			centros[cc] = []
		(centros[cc] as Array).append([centro, h[2], (h[0] as Vector3).distance_to(h[1])])
	var apiladas := 0
	for lista in centros.values():
		for x in lista:
			var cc := Vector3i(((x[0] as Vector3) * 4.0).floor())
			var cerca := false
			for dz in range(-1, 2):
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						for y in centros.get(cc + Vector3i(dx, dy, dz), []):
							if y != x and (x[0] as Vector3).distance_to(y[0]) < float(x[2]) / 3.0 \
									and absf((x[1] as Vector3).dot(y[1])) > 0.8:
								cerca = true
			apiladas += 1 if cerca else 0
	var n_h := float(hojas.size())
	return {"peciolo_en_tallo": en_tallo / n_h, "punta_fuera": fuera / n_h, "apiladas": apiladas / n_h,
		"meneo_distinto": peor_meneo}


## Qué fracción de las tarjetas de hoja tiene algún vértice a menos de `tope` m de la madera (meneo < 0,5): una
## hoja que nace de una ramita tiene su peciolo encima. Sueltas por la copa flotaban (el usuario,
## 23-10-2026). Se mide a las ARISTAS de la madera, no a sus vértices: los tubos solo tienen vértices
## en sus aros, a casi un metro, y una hoja a media rama salía "lejos". Las aristas van en una rejilla
## de 1 m por su punto medio.
static func _hojas_en_ramas(malla: Mesh, tope: float) -> float:
	var rejilla := {}
	var hojas: Array[PackedVector3Array] = []
	# Por TARJETA y no por triángulo: un ramito es una tarjeta grande, y su triángulo de arriba queda
	# lejos de la rama aunque el ramito nazca de ella.
	# Y sobre los BORDES de la tarjeta, no solo sus esquinas: en el ramito de la uva las hojas de abajo
	# salen muy abiertas y las esquinas quedan lejos aunque la base del tallito esté sobre la rama.
	for tj in _tarjetas_hoja(malla):
		var vs: PackedVector3Array = tj["vertices"]
		var pts := PackedVector3Array()
		for k in range(0, vs.size(), 3):
			for j in 3:
				var a: Vector3 = vs[k + j]
				var b: Vector3 = vs[k + (j + 1) % 3]
				for f in [0.0, 0.25, 0.5, 0.75]:
					pts.append(a.lerp(b, f))
		hojas.append(pts)
	for s in malla.get_surface_count():
		var arr := malla.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix = arr[Mesh.ARRAY_INDEX]
		var col = arr[Mesh.ARRAY_COLOR]
		if col == null or ix == null:
			continue
		for t in range(0, ix.size(), 3):
			var tri := PackedVector3Array([v[ix[t]], v[ix[t + 1]], v[ix[t + 2]]])
			if (col as PackedColorArray)[ix[t]].a < 0.5:
				for k in 3:
					var a := tri[k]
					var b := tri[(k + 1) % 3]
					var c := Vector3i(((a + b) * 0.5).floor())
					if not rejilla.has(c):
						rejilla[c] = []
					(rejilla[c] as Array).append([a, b])
	if hojas.is_empty():
		return 0.0
	var sujetas := 0
	for tri in hojas:
		var cerca := false
		for p in tri:
			var c0 := Vector3i(p.floor())
			for dz in range(-1, 2):
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						for ab in rejilla.get(c0 + Vector3i(dx, dy, dz), []):
							if p.distance_to(Geometry3D.get_closest_point_to_segment(p, ab[0], ab[1])) < tope:
								cerca = true
								break
						if cerca:
							break
					if cerca:
						break
				if cerca:
					break
			if cerca:
				break
		sujetas += 1 if cerca else 0
	return float(sujetas) / hojas.size()


## Donde el usuario vio una grieta en la arena baja y guardó la partida a pie (26-10-2026, «cerca de
## Tierra Firme»): en absoluto, a 3,6 m del borde entre las celdas (−99, −24) y (−98, −24).
const PUNTO_COSTURA := Vector2(-98003.63, -23198.13)
## Y el barco de esa partida, fondeado a 2,8 km.
const BARCO_COSTURA := Vector2(-100112.49, -25087.24)


## Las celdas vecinas casan en su borde en TODAS las combinaciones que se dibujan: detalle contra
## detalle en cualquier par de niveles de LOD, silueta contra silueta y detalle contra silueta (el anillo
## donde el detalle ya no está cargado). Antes del 26-10-2026 la silueta, de 40 m entre alturas, se
## separaba del detalle hasta 12,7 m en esta zona y 172 m en el Caribe: era la grieta que veía el usuario.
## Las mallas salen de las mismas funciones que usa el gestor.
static func _costuras(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var rel: Relieve = g.get("relieve") if g != null else null
	if not m.comprobar(rel != null and rel.listo(), "hay relieve cargado para medir costuras"):
		return
	var c0 := rel.celda_de(PUNTO_COSTURA)
	var lado := rel.lado
	var mallas := {}
	var agujeros := 0
	var caras := 0
	var arriba := 0
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var c := c0 + Vector2i(dx, dz)
			if not rel.tiene(c):
				continue
			var det := GestorTierra._malla(rel.leer(c), lado, rel.paso, true)
			var sil: Mesh
			if g.has_method("malla_silueta"):
				sil = g.call("malla_silueta", rel, c)
			else:
				sil = GestorTierra._malla(rel.leer_basto(c), rel.lado_basto, rel.paso * rel.basto, false)
			var lods: Array = []
			for ix in CosturasRelieve.niveles(det):
				lods.append(CosturasRelieve.perfiles(det, ix, lado, rel.paso))
			var si: PackedInt32Array = sil.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
			var sv: PackedVector3Array = sil.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			mallas[c] = {"lods": lods, "sil": CosturasRelieve.perfiles(sil, si, lado, rel.paso)}
			# La silueta, cerrada por dentro y vista desde arriba (las caras con (B−A)×(C−A) hacia abajo).
			agujeros += CosturasRelieve.bordes_de(si, sv, (lado - 1) * rel.paso, rel.paso)["metidas"]
			for k in range(0, si.size(), 3):
				caras += 1
				arriba += 1 if (sv[si[k + 1]] - sv[si[k]]).cross(sv[si[k + 2]] - sv[si[k]]).y < 0.0 else 0
	var peor := {"detalle": [0.0, ""], "silueta": [0.0, ""], "mixta": [0.0, ""]}
	var anotar := func(tipo: String, d: Vector2, que: String) -> void:
		if d.x > peor[tipo][0]:
			peor[tipo] = [d.x, "%s t=%d" % [que, int(d.y)]]
	var bordes := 0
	for c in mallas:
		for s in ["E", "S"]:
			var v: Vector2i = c + CosturasRelieve.hacia(s)
			if not mallas.has(v):
				continue
			bordes += 1
			var o := CosturasRelieve.opuesto(s)
			var a: Dictionary = mallas[c]
			var b: Dictionary = mallas[v]
			anotar.call("silueta", CosturasRelieve.max_dif(a["sil"][s], b["sil"][o]), "%s|%s" % [c, v])
			for la in a["lods"].size():
				anotar.call("mixta", CosturasRelieve.max_dif(a["lods"][la][s], b["sil"][o]),
					"%s LOD%d|%s silueta" % [c, la, v])
				for lb in b["lods"].size():
					anotar.call("detalle", CosturasRelieve.max_dif(a["lods"][la][s], b["lods"][lb][o]),
						"%s LOD%d|%s LOD%d" % [c, la, v, lb])
			for lb in b["lods"].size():
				anotar.call("mixta", CosturasRelieve.max_dif(a["sil"][s], b["lods"][lb][o]),
					"%s silueta|%s LOD%d" % [c, v, lb])
	m.mayor_que(float(bordes), 8.0, "hay bordes que medir alrededor de la grieta de la partida")
	m.comprobar(agujeros == 0, "las siluetas no tienen aristas abiertas dentro de su celda", "%d" % agujeros)
	m.comprobar(caras > 0 and arriba == caras, "y todas sus caras miran hacia arriba", "%d de %d" % [arriba, caras])
	m.menor_que(peor["detalle"][0] * 1000.0, 1.0, "detalle y detalle casan en su borde, en cualquier LOD (mm)",
		peor["detalle"][1])
	m.menor_que(peor["silueta"][0] * 1000.0, 1.0, "silueta y silueta casan en su borde (mm)", peor["silueta"][1])
	m.menor_que(peor["mixta"][0] * 1000.0, 1.0, "detalle y silueta casan en su borde (mm)", peor["mixta"][1])


## A pie lejos del barco, el suelo sigue teniendo colisión. El gestor cargaba el detalle (que es lo que
## lleva la colisión) solo alrededor del BARCO: con la lancha fondeada a 2,8 km, el usuario andaba sobre
## siluetas sin colisión y cayó al agua de debajo (26-10-2026). Se repite su partida: barco fondeado, el
## personaje en tierra donde guardó, y a correr con sus teclas.
static func _a_pie(m: MarcoPruebas, arbol: SceneTree) -> void:
	var g := arbol.get_first_node_in_group("tierra")
	var rel: Relieve = g.get("relieve") if g != null else null
	var b := UtilesPruebas.barco(arbol)
	var o := arbol.root.get_node_or_null("Origen")
	if not m.comprobar(rel != null and rel.listo() and b != null and o != null, "hay barco, origen y relieve"):
		return
	var vuelta := Vector2(o.a_global(b.global_position).x, o.a_global(b.global_position).z)
	o.llevar_a(BARCO_COSTURA)
	b.call("set_ancla", true)
	await UtilesPruebas.tecla(arbol, KEY_F)
	for i in 30:
		await arbol.physics_frame
	var j := b.get("_jugador") as CharacterBody3D
	if not m.comprobar(j != null, "el personaje baja a cubierta con F"):
		return
	b.call("hombre_al_agua", j)
	var poner := func(p: Vector2) -> void:
		var l: Vector3 = o.a_local(Vector3(p.x, 0.0, p.y))
		j.global_position = Vector3(l.x, Oleaje.nivel + rel.altura_en(p) + 1.0, l.z)
		j.velocity = Vector3.ZERO
	# Quieto en el aire hasta que el gestor haya tenido tiempo de poner lo que vaya a poner.
	j.set_physics_process(false)
	poner.call(PUNTO_COSTURA)
	var c := rel.celda_de(PUNTO_COSTURA)
	var t := 0.0
	while t < 10.0 and g.estado_celda(c) != "cargada":
		await arbol.process_frame
		t += arbol.root.get_process_delta_time()
	m.comprobar(g.estado_celda(c) == "cargada", "a pie a 2,8 km del barco, la celda donde está tiene detalle",
		"%s a los %.1f s" % [g.estado_celda(c), t])
	poner.call(PUNTO_COSTURA)
	j.set_physics_process(true)
	# Ocho tramos de 8 s corriendo, girando 45° entre uno y otro: cruza el borde con (−98, −24), que
	# está a 3,6 m. Una caída es el centro de la cápsula 0,3 m por debajo del suelo (de pie va 0,9 por
	# encima) donde el suelo está sobre el agua.
	var caidas := 0
	var primera := ""
	var hundido := false
	for tramo in 8:
		j.rotate_y(deg_to_rad(45.0))
		for k in [KEY_SHIFT, KEY_W]:
			var e := InputEventKey.new()
			e.keycode = k
			e.physical_keycode = k
			e.pressed = true
			Input.parse_input_event(e)
		for paso in 480:
			await arbol.physics_frame
			var q: Vector3 = o.a_global(j.global_position)
			var s := Oleaje.nivel + rel.altura_en(Vector2(q.x, q.z))
			var bajo := s > Oleaje.nivel + 0.3 and j.global_position.y < s - 0.3
			if bajo and not hundido:
				caidas += 1
				if primera == "":
					primera = "tramo %d, (%.1f, %.1f), celda %s %s" % [tramo, q.x, q.z,
						rel.celda_de(Vector2(q.x, q.z)), g.estado_celda(rel.celda_de(Vector2(q.x, q.z)))]
			hundido = bajo
		for k in [KEY_W, KEY_SHIFT]:
			var e := InputEventKey.new()
			e.keycode = k
			e.physical_keycode = k
			e.pressed = false
			Input.parse_input_event(e)
		if hundido:
			var q: Vector3 = o.a_global(j.global_position)
			poner.call(Vector2(q.x, q.z))
			hundido = false
	m.comprobar(caidas == 0, "andando por la arena lejos del barco no se cuela por el suelo",
		"%d caídas%s" % [caidas, "" if primera == "" else "; la primera en " + primera])
	# Al timón y el barco a donde estaba.
	await UtilesPruebas.tecla(arbol, KEY_F)
	b.call("set_ancla", false)
	o.llevar_a(vuelta)
	for i in 30:
		await arbol.physics_frame
