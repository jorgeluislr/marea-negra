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
	if m.escenario("vegetacion"):
		await _vegetacion(m, arbol, arch)
	if m.escenario("palmera"):
		_palmera(m, arbol)
	if m.escenario("plantas"):
		_plantas(m, arbol)
	if m.escenario("hojas"):
		_hojas(m, arbol)
	if m.escenario("arranque"):
		_arranque_pruebas(m, arbol, arch)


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
	var mal_altura := 0
	var mojadas := 0
	var en_roca := 0
	var orilla_alta := 0
	var selva_baja := 0
	var fuera := 0
	var cuenta := PackedInt32Array([0, 0, 0, 0])
	for i in pts.size():
		var p := pts[i]
		var q := esquina + Vector2(p.x, p.z)
		var h := float(rel.call("altura_en", q))
		mal_altura += 1 if absf(h - p.y) > 0.3 else 0
		mojadas += 1 if h < 0.3 else 0
		var hx := float(rel.call("altura_en", q + Vector2(4, 0))) - float(rel.call("altura_en", q - Vector2(4, 0)))
		var hz := float(rel.call("altura_en", q + Vector2(0, 4))) - float(rel.call("altura_en", q - Vector2(0, 4)))
		var pend := 1.0 - Vector3(-hx, 16.0, -hz).normalized().y
		en_roca += 1 if pend > pend_max + 0.05 else 0
		var e := esp[i]
		cuenta[mini(e, 3)] += 1
		orilla_alta += 1 if e <= 1 and h > cota_orilla + 0.5 else 0
		selva_baja += 1 if e == 2 and h < cota_orilla - 0.5 else 0
		fuera += 1 if p.x < 0.0 or p.z < 0.0 or p.x > 1000.0 or p.z > 1000.0 else 0
	m.comprobar(mal_altura == 0, "cada planta está apoyada en el suelo", "%d despegadas o enterradas" % mal_altura)
	m.comprobar(mojadas == 0, "ninguna planta en el agua", str(mojadas))
	m.menor_que(float(en_roca) / pts.size(), 0.01, "nada en la roca empinada (fracción)")
	m.comprobar(orilla_alta == 0, "palmeras y manglar solo en la orilla", str(orilla_alta))
	m.comprobar(selva_baja == 0, "la selva no baja a la orilla", str(selva_baja))
	m.comprobar(fuera == 0, "todas dentro de su celda", str(fuera))
	# La uva de playa crece en la ORILLA, entre las palmeras. Antes solo salía en lo empinado y a 1/12
	# las laderas son suaves: en Tortola, ninguna (el usuario no encontró ni una en el juego).
	var uva_orilla := 0
	for i in pts.size():
		uva_orilla += 1 if esp[i] == 3 and pts[i].y <= cota_orilla else 0
	m.comprobar(cuenta[0] > 0 and cuenta[2] > 0 and cuenta[3] > 0, "Tortola tiene palmeras, selva y uva de playa",
		"palmera %d, mangle %d, selva %d, matorral %d" % [cuenta[0], cuenta[1], cuenta[2], cuenta[3]])
	m.mayor_que(float(uva_orilla), 20.0, "y la uva de playa sale en la orilla")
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
		for e in 4:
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
		for e in 4:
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
	var nombres := ["palmera", "mangle", "selva", "matorral"]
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
	for e in 4:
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
	for e in 4:
		for mat in [veg.call("material_planta", e), veg.call("material_planta_lejos", e)] + \
				([veg.call("material_hojas", e)] if e > 0 else []):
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
	var cuenta := [0, 0, 0, 0]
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
		"palmera %d, mangle %d, selva %d, uva %d" % cuenta)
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
