class_name MundoTest
extends RefCounted

## Paquete `mundo`: el viento, el selector de embarcación y lo que se rompió al cambiar de
## barco y volver.


static func correr(m: MarcoPruebas, arbol: SceneTree) -> void:
	m.paquete("mundo")
	# `mundo/espuma` se puede pedir suelto; el resto del paquete solo se corre entero.
	if not (m.pedido().is_empty() or m.pedido().has("mundo")):
		if m.escenario("espuma"):
			await _espuma(m, arbol)
		if m.escenario("abrigo"):
			await _abrigo(m, arbol)
		if m.escenario("estela"):
			await _estela(m, arbol)
		if m.escenario("fondo"):
			await _fondo_marino(m, arbol)
		if m.escenario("orilla"):
			await _orilla_olas(m, arbol)
		if m.escenario("nace"):
			await _orilla_nace(m, arbol)
		if m.escenario("textura"):
			await _textura_del_mar(m, arbol)
		if m.escenario("marcas"):
			await _orilla_marcas(m, arbol)
		return

	# --- Viento: lo leen todas las telas cada frame.
	Viento.bamboleo_dir = 0.12
	Viento.variacion_fuerza = 0.45
	var d0: Vector3 = Viento.direccion
	var f_min := INF
	var f_max := -INF
	for i in 240:
		f_min = minf(f_min, Viento.fuerza)
		f_max = maxf(f_max, Viento.fuerza)
		await arbol.process_frame
	m.casi(Viento.direccion.length(), 1.0, 0.001, "la dirección del viento es unitaria")
	m.comprobar(f_max > f_min, "la fuerza varía en ráfagas", "%.2f a %.2f" % [f_min, f_max])
	m.comprobar(absf(Viento.direccion.y) < 0.001, "y sopla en horizontal")

	# --- Selector de embarcación: TAB cambia de barco y el grupo queda con UNO solo. Si queda
	# más de uno, el mar, el HUD y las flechas siguen al que no toca.
	var antes := UtilesPruebas.barco(arbol)
	var nombre_antes := str(antes.get("nombre"))
	# Identidad de los aparejos de este barco, para saber luego si el barco reinstanciado
	# recibió los SUYOS o se le colaron los del anterior.
	var ids_antes := []
	for h in antes.get_children():
		if h.has_method("izar") and h.get("aparejo") != null:
			ids_antes.append((h.get("aparejo") as Resource).get_instance_id())
	await UtilesPruebas.tecla(arbol, KEY_TAB)
	for i in 120:
		await arbol.process_frame
	var ahora := UtilesPruebas.barco(arbol)
	m.comprobar(arbol.get_nodes_in_group("barco_activo").size() == 1,
		"tras TAB hay exactamente un barco activo",
		"%d" % arbol.get_nodes_in_group("barco_activo").size())
	m.comprobar(ahora != antes and str(ahora.get("nombre")) != nombre_antes,
		"y es otro barco", "%s -> %s" % [nombre_antes, str(ahora.get("nombre"))])

	# La vela del casco de una pieza (lancha/barca/goleta) se iza por el mismo camino que la
	# física, aunque su paño lo dibuje el shader.
	var velas_shader := []
	for h in ahora.get_children():
		if h is VelaShader:
			velas_shader.append(h)
	if m.comprobar(velas_shader.size() == 1, "el casco de una pieza trae su VelaShader"):
		var v: Node = velas_shader[0]
		var apa: Variant = v.get("aparejo")
		m.comprobar(apa != null, "con su aparejo")
		m.comprobar(v.esta_izada(), "y arranca izada")

	# --- Dar la vuelta a la flota y volver. Aquí saltó el bug del aparejo compartido: el
	# ángulo de trimado del barco anterior sobrevivía y la mayor abría estirada al 36 %.
	#
	# El viento ROLA entre cambio y cambio a propósito. Con viento fijo todos los barcos trimaban
	# al mismo ángulo, el estado heredado coincidía con el que tocaba y la prueba pasaba aunque
	# el recurso estuviese compartido: no valía para nada.
	for i in 3:
		Viento.direccion_base = Vector3(1, 0, 0) if i % 2 == 0 else Vector3(-1, 0, 0)
		await UtilesPruebas.tecla(arbol, KEY_TAB)
		for j in 120:
			await arbol.process_frame
	var vuelta := UtilesPruebas.barco(arbol)
	m.comprobar(str(vuelta.get("nombre")) == nombre_antes,
		"la vuelta completa devuelve el barco de salida", str(vuelta.get("nombre")))
	# Un sub-recurso de escena se COMPARTE entre instancias salvo que sea local a ella, y el
	# aparejo guarda estado. Esta comprobación es la que de verdad ataja el bug: no depende de
	# que la física llegue a manifestarlo.
	var ids_ahora := []
	for h in vuelta.get_children():
		if h.has_method("izar") and h.get("aparejo") != null:
			ids_ahora.append((h.get("aparejo") as Resource).get_instance_id())
	var compartidos := 0
	for id in ids_ahora:
		if ids_antes.has(id):
			compartidos += 1
	m.comprobar(compartidos == 0 and not ids_ahora.is_empty(),
		"el barco reinstanciado trae SUS aparejos, no los del anterior",
		"%d de %d compartidos" % [compartidos, ids_ahora.size()])

	await UtilesPruebas.estabilizar(arbol, 3.0)
	for t in UtilesPruebas.telas(arbol):
		var e: Dictionary = await UtilesPruebas.estiramiento(arbol, t)
		if e.is_empty():
			continue
		var tope := 0.06 if t is BanderaFisica else 0.02
		m.menor_que(e["medio"], tope,
			"'%s' vuelve sin estirarse" % str(t.get("nombre_malla")))

	# --- El mar. Tres cosas que no se pueden ver de un vistazo y que, cuando fallan, fallan en
	# silencio: que el mar que se DIBUJA sea el mismo que el que se CALCULA, que la malla tenga
	# con qué dibujarlo, y que la mar responda al viento.
	await _mar(m, arbol)


## El mar: el espejo entre shader y GDScript, el mallado y el estado de la mar.
static func _mar(m: MarcoPruebas, arbol: SceneTree) -> void:
	Viento.variacion_fuerza = 0.0
	Viento.bamboleo_dir = 0.0
	Viento.direccion_base = Vector3(1, 0, 0.3)
	Viento.fuerza_base = 1.0
	await arbol.process_frame
	await arbol.process_frame
	Oleaje.asentar()

	# --- El mar que se ve contra el que se calcula. La altura de la ola está escrita dos veces
	# —en `oleaje.gdshaderinc` y en el autoload— y si divergen el barco flota sobre olas
	# distintas de las que se ven sin que nada avise: ni error, ni aviso, solo un casco que sube
	# cuando el agua baja. Es EL riesgo de tener el oleaje en los dos sitios.
	var puntos := PackedVector2Array()
	var r := RandomNumberGenerator.new()
	r.seed = 20260911
	for i in 48:
		puntos.append(Vector2(r.randf_range(-60.0, 60.0), r.randf_range(-60.0, 60.0)))
	# 10 mm de tolerancia: el empaquetado del espejo redondea a 0,25 mm y los dos frames que
	# tarda en renderizarse mueven la ola corta otro tanto. Un signo cambiado o un tren de más
	# daría del orden de la amplitud, decímetros.
	for modo in [0, 1]:
		var reloj: float = Oleaje.t
		var shader: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(
			arbol, puntos, modo)
		var peor := 0.0
		for i in puntos.size():
			var d: Vector3 = Oleaje.desplazamiento(puntos[i], reloj)
			peor = maxf(peor, absf((d.y if modo == 0 else d.x) - shader[i]))
		m.menor_que(peor, 0.010,
			"el shader y GDScript dan el mismo %s de ola" % ["alto", "arrastre"][modo],
			"peor de %d puntos" % puntos.size())

	# --- Que haya malla con que dibujarla. El shader del agua tenía sus olas desde el primer
	# día y no se vieron nunca: el plano eran cuatro vértices en las esquinas, a 250 m.
	var agua := arbol.get_first_node_in_group("mar") as MeshInstance3D
	if m.comprobar(agua != null and agua.mesh != null, "el agua tiene malla"):
		var arr: Array = agua.mesh.surface_get_arrays(0)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var g := agua.global_transform
		var centro := Vector2(agua.global_position.x, agua.global_position.z)
		var l: Array[float] = []
		for t in idx.size() / 3:
			var a := g * vs[idx[t * 3]]
			var b := g * vs[idx[t * 3 + 1]]
			var c := g * vs[idx[t * 3 + 2]]
			if Vector2((a.x + b.x + c.x) / 3.0, (a.z + b.z + c.z) / 3.0).distance_to(centro) > 25.0:
				continue
			l.append(a.distance_to(b))
			l.append(b.distance_to(c))
		l.sort()
		var celda: float = l[l.size() / 2] if not l.is_empty() else INF
		# Ocho puntos por ola en primer plano: con menos la ola sale poligonal, y por debajo de
		# dos lo que se ve no es la ola sino el patrón que hace con la rejilla.
		m.mayor_que(Oleaje.longitud_mas_corta() / maxf(celda, 0.0001), 8.0,
			"la malla resuelve la ola más corta en primer plano",
			"celda %.2f m" % celda)

	# --- La mar sigue al viento, y el arrastre horizontal sigue a la mar.
	#
	# Lo segundo es lo que caza el fallo que tuvo esto: en Gerstner el agua no solo sube y baja,
	# se corre hacia la cresta, y ese arrastre salía CONSTANTE —3,605 m, el mismo número en
	# calma que con viento fuerte— porque Q se calculó como el tope `1/(k·A·N)`, donde la
	# amplitud se cancela. Se veía desde cubierta como si el barco avanzase y retrocediera.
	var alturas := {}
	for f in [0.15, 1.8]:
		Viento.fuerza_base = f
		await arbol.process_frame
		await arbol.process_frame
		Oleaje.asentar()
		# Recorrido en el ESPACIO y no en el tiempo: la ola larga tarda 4,9 s en pasar, así que
		# un pico a pico medido en un punto durante segundo y medio depende de con qué fase
		# pillaste la ola y da un número distinto cada vez. Una rejilla de 120 m cubre tres
		# longitudes de la más larga de un solo golpe, y sale el mismo número siempre.
		var alto := -INF
		var bajo := INF
		var der := -INF
		var izq := INF
		for i in 24:
			for j in 24:
				var p := Vector2(float(i) * 5.0 - 60.0, float(j) * 5.0 - 60.0)
				var d: Vector3 = Oleaje.desplazamiento(p)
				alto = maxf(alto, d.y); bajo = minf(bajo, d.y)
				der = maxf(der, d.x); izq = minf(izq, d.x)
		alturas[f] = alto - bajo
		# El agua describe círculos: lo que se corre en horizontal no puede pasar de lo que sube.
		m.menor_que(der - izq, alto - bajo,
			"con viento %.2f el arrastre no pasa del alto de la ola" % f,
			"mar de %.2f m" % Oleaje.altura)
	m.mayor_que(float(alturas[1.8]) / maxf(float(alturas[0.15]), 0.001), 4.0,
		"la mar crece con el viento", "%.2f m a %.2f m" % [alturas[0.15], alturas[1.8]])

	# --- La altura se lee donde se pregunta. En Gerstner el punto que acaba sobre `q` no salió
	# de `q`: la ola lo arrastró. Sin resolver ese punto fijo la lectura se va media longitud de
	# onda en la cara de la ola, justo donde más cambia.
	Viento.fuerza_base = 1.0
	await arbol.process_frame
	Oleaje.asentar()
	var peor_vuelta := 0.0
	for i in 24:
		var q := puntos[i]
		var p := q
		for _j in 3:
			var d: Vector3 = Oleaje.desplazamiento(p)
			p = q - Vector2(d.x, d.z)
		var d2: Vector3 = Oleaje.desplazamiento(p)
		peor_vuelta = maxf(peor_vuelta, (p + Vector2(d2.x, d2.z)).distance_to(q))
	m.menor_que(peor_vuelta, 0.02, "la altura se lee en el punto que se pregunta",
		"el punto fijo cierra")

	# --- Las crestas avanzan, y avanzan LEJOS DEL ORIGEN igual que encima de él.
	#
	# Girar el campo de olas corre la fase de cada punto en `k·D·Δángulo`, con D su distancia al
	# origen del mundo, así que la cresta se desplaza a `D·Δángulo/s` encima de su velocidad
	# propia. Tomando la dirección instantánea del viento —que bambolea 0,12 rad a 0,08 Hz— la
	# cresta iba a sus 6 m/s en el origen, entre 0 y 12 a 100 m, y entre **−6 y +18** a 300: el
	# mar acelerándose según navegas y avanzando y retrocediendo. Se mide LEJOS a propósito:
	# encima del origen el efecto vale cero y todo parece correcto.
	Viento.bamboleo_dir = 0.12
	var centro := Vector2(300.0, 0.0)
	var rumbo := Vector2(Viento.direccion_base.x, Viento.direccion_base.z).normalized()
	var vs: Array[float] = []
	var antes := _cresta(centro, rumbo)
	var t := 0.0
	while t < 4.0:
		await arbol.process_frame
		var dt := arbol.root.get_process_delta_time()
		t += dt
		var ahora := _cresta(centro, rumbo)
		var v := (ahora - antes) / maxf(dt, 0.0001)
		antes = ahora
		# Un salto de una cresta a la siguiente no es velocidad: es el máximo cambiando de sitio.
		if absf(v) < 40.0:
			vs.append(v)
	vs.sort()
	m.mayor_que(vs[int(vs.size() * 0.05)] if not vs.is_empty() else -99.0, -0.5,
		"a 300 m del origen las crestas no retroceden",
		"mediana %.2f m/s" % (vs[vs.size() / 2] if not vs.is_empty() else 0.0))
	Viento.bamboleo_dir = 0.0

	await _textura_del_mar(m, arbol)
	await _espuma(m, arbol)
	await _abrigo(m, arbol)
	await _orilla_olas(m, arbol)
	await _estela(m, arbol)
	await _recorte_del_agua(m, arbol)
	await _horizonte(m, arbol)
	await _horizonte(m, arbol)


## Que el agua no sea un espejo: la pendiente que tiene la superficie, contra la que el viento le
## pide.
##
## **Cox y Munk (1954)** midieron el brillo del sol sobre el mar desde avión y de ahí sacaron la
## pendiente cuadrática media de la superficie: `0,003 + 0,00512·U`, con U el viento en m/s. Es
## la cifra que separa un mar de un cristal, y casi toda está en olas de menos de un metro, que
## la malla no tiene con qué dibujar — por eso va en la normal y, lo que ni en la normal cabe, en
## la rugosidad. Se mira en dos sitios a propósito:
##
## - **cerca**, la pendiente tiene que estar DIBUJADA, en la normal: si estuviera solo en la
##   rugosidad el agua se vería mate y lisa, que no es lo que se pide;
## - **lejos**, el detalle no cabe en el píxel, y lo que se apaga en la normal tiene que
##   reaparecer en la rugosidad. Si no, la pendiente se pierde con la distancia y el mar lejano
##   vuelve a ser un espejo, que es justo donde más se nota.
static func _textura_del_mar(m: MarcoPruebas, arbol: SceneTree) -> void:
	# En mar ABIERTA: Cox-Munk y el tono de la cresta son de mar abierta, y en la batería entera el
	# cuadro de ±100 m cae junto a tierra, donde el abrigo deja las crestas en 0,21 m (13-11-2026).
	Oleaje.set("abrigo_activo", false)
	Viento.fuerza_base = 1.0
	await arbol.process_frame
	await arbol.process_frame
	Oleaje.asentar()
	await arbol.process_frame
	var u: float = Viento.fuerza * Viento.velocidad_m_s
	var cox_munk := 0.003 + 0.00512 * u
	var puntos := PackedVector2Array()
	var r := RandomNumberGenerator.new()
	r.seed = 20261017
	for i in UtilesPruebas.ESPEJO_MUESTRAS:
		puntos.append(Vector2(r.randf_range(-40.0, 40.0), r.randf_range(-40.0, 40.0)))
	# Cerca: a 5 m, píxel de 5 mm. Lejos: a 600 m, píxel de metro y medio.
	for caso in [{"n": "cerca", "dist": 5.0, "huella": 0.005},
			{"n": "lejos", "dist": 600.0, "huella": 1.5}]:
		var d: float = caso["dist"]
		var h: float = caso["huella"]
		var sx: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, puntos, 4, d, h)
		var sz: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, puntos, 5, d, h)
		var sr: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, puntos, 6, d, h)
		var dibujada := 0.0
		var oculta := 0.0
		for i in puntos.size():
			dibujada += sx[i] * sx[i] + sz[i] * sz[i]
			oculta += sr[i]
		dibujada /= puntos.size()
		oculta /= puntos.size()
		var detalle := "dibujada %.4f + en rugosidad %.4f, Cox-Munk %.4f a %.1f m/s" % [
			dibujada, oculta, cox_munk, u]
		var total := (dibujada + oculta) / cox_munk
		m.mayor_que(total, 0.6, "%s, el agua tiene la pendiente que pide el viento" % caso["n"],
			detalle)
		m.menor_que(total, 1.6, "%s, y no mucha más" % caso["n"], detalle)
		if caso["n"] == "cerca":
			# La parte de olas de más de unos centímetros se tiene que VER en la normal.
			m.mayor_que(dibujada / cox_munk, 0.3, "cerca, buena parte está dibujada en la normal",
				detalle)

	# --- La cresta es agua fina y se aclara; el valle no.
	#
	# Los puntos se BUSCAN, no se sortean. Sorteados en ±40 m, lo que caía dentro dependía del
	# instante: las olas van en grupos, y según el reloj había crestas de 0,8 m o de 0,3 m. El tono
	# satura al 30 % de la altura NOMINAL, así que con un trozo de mar bajo la "cresta" más débil se
	# quedaba en el umbral: 0,207-0,208 en la batería entera (0,450 corriendo `mundo` solo), y
	# 0,198 / 0,179 en cuanto la batería llegó aquí unos segundos antes o después (origen flotante,
	# 17-10-2026). Era la muestra, no el agua. Ahora se toman las 32 crestas y los 32 valles más
	# marcados de 200 × 200 m, y las alturas con el MISMO reloj que se le pasa al shader.
	var reloj: float = Oleaje.t
	var rejilla: Array = []
	for ix in range(-100, 101, 2):
		for iz in range(-100, 101, 2):
			var q := Vector2(ix, iz)
			rejilla.append([Oleaje.desplazamiento(q, reloj).y, q])
	rejilla.sort_custom(func(a, b): return a[0] > b[0])
	var muestra := PackedVector2Array()
	var alturas := PackedFloat32Array()
	var mitad: int = UtilesPruebas.ESPEJO_MUESTRAS / 2
	for i in mitad:
		for e in [rejilla[i], rejilla[rejilla.size() - 1 - i]]:
			muestra.append(e[1])
			alturas.append(e[0])
	var tono: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, muestra, 7)
	# La cresta, por la altura a la que llega ESTE mar y no por un umbral fijo: con uno fijo puede no
	# caer ningún punto encima, y la comprobación pasa sin mirar nada.
	var alto_max := -INF
	for y in alturas:
		alto_max = maxf(alto_max, y)
	var en_cresta := INF
	var crestas := 0
	var en_valle := 0.0
	for i in muestra.size():
		var y: float = alturas[i]
		if y > 0.7 * alto_max:
			en_cresta = minf(en_cresta, tono[i])
			crestas += 1
		elif y < 0.0:
			en_valle = maxf(en_valle, tono[i])
	m.mayor_que(en_cresta if crestas > 0 else 0.0, 0.2, "la cresta se aclara",
		"la menos clara de %d crestas, a %.2f m o más" % [crestas, 0.7 * alto_max])
	m.menor_que(en_valle, 0.01, "y el valle no", "el más claro de los valles")
	Oleaje.set("abrigo_activo", true)


## Que la tierra ABRIGUE: la mar de viento no se levanta junto a una costa a sotavento.
##
## El usuario lo vio cerca de la orilla (13-11-2026): con el viento saliendo de tierra, las olas
## parecían nacer en la playa e irse mar adentro, porque el mar no sabía que había tierra. La mar de
## viento crece con el FETCH, el recorrido del viento sobre el agua: pegado a una costa a sotavento es
## casi cero.
##
## Se mide en el Sir Francis Drake Channel (el cero del mapa) con viento del NORTE: la costa sur de
## Tortola queda a sotavento y la norte a barlovento, con el Atlántico detrás. En cada sitio, la mar
## pico a pico en un cuadro de 64 m con el abrigo y sin él, en el mismo instante; y el shader contra
## GDScript junto a la costa, porque el barco tiene que flotar en el mar que se ve.
static func _abrigo(m: MarcoPruebas, arbol: SceneTree) -> void:
	var tierra := arbol.get_first_node_in_group("tierra")
	var rel: Relieve = tierra.get("relieve") if tierra != null else null
	if not m.comprobar(rel != null and rel.listo(), "hay relieve para medir el abrigo"):
		return
	if not m.comprobar(Oleaje.has_method("construir_abrigo_ya"), "el oleaje tiene mapa de abrigo"):
		return
	var dir_antes: Vector3 = Viento.direccion_base
	var bamboleo: float = Viento.bamboleo_dir
	Viento.direccion_base = Vector3(0, 0, 1)   # sopla HACIA el sur: viento del norte
	Viento.bamboleo_dir = 0.0
	Viento.fuerza_base = 1.0
	await arbol.process_frame
	await arbol.process_frame
	Oleaje.asentar()
	# Las orillas, recorriendo el meridiano del cero hacia el norte (−z) en pasos de 4 m.
	var sur := _orilla(rel, Vector2.ZERO, Vector2(0, -1), true)        # agua → tierra
	var norte := _orilla(rel, sur + Vector2(0, -4), Vector2(0, -1), false)  # tierra → agua
	if not m.comprobar(sur != Vector2.INF and norte != Vector2.INF, "se encuentran las dos costas de Tortola",
			"sur %s, norte %s" % [sur, norte]):
		_abrigo_restaurar(dir_antes, bamboleo)
		return
	# A barlovento se mira donde el fondo pasa de 35 m y ya no toca la ola larga: más cerca la ola
	# asomera y rompe (`_orilla_olas`), y eso no es cosa del fetch. Era a 200 m fijos (26 m de fondo);
	# desde que la costa tiene tipos (14-11-2026) el fondo medio que siente la ola junto a esa costa es
	# menor y a 200 m crecía un 3 % al asomerar.
	var hondo := norte + Vector2(0, -200)
	while -rel.altura_en(hondo) < 35.0 and hondo.y > norte.y - 1200.0:
		hondo += Vector2(0, -20)
	var sitios := [
		{"n": "a sotavento, a 60 m de la costa sur", "p": sur + Vector2(0, 60), "min": 0.0, "max": 0.35},
		{"n": "a barlovento, a %d m de la costa norte (35 m de fondo)" % roundi(norte.y - hondo.y), "p": hondo,
			"min": 0.85, "max": 1.01},
		{"n": "en mar abierta, 1,5 km al norte", "p": norte + Vector2(0, -1500), "min": 0.97, "max": 1.01},
	]
	var o := arbol.root.get_node_or_null("Origen")
	var ox: float = o.x if o != null else 0.0
	var oz: float = o.z if o != null else 0.0
	for s in sitios:
		var pa: Vector2 = s["p"]
		Oleaje.call("construir_abrigo_ya", pa.x, pa.y)
		var p := Vector2(pa.x - ox, pa.y - oz)
		var con := _pico_a_pico(p, Oleaje.t)
		Oleaje.set("abrigo_activo", false)
		var sin := _pico_a_pico(p, Oleaje.t)
		Oleaje.set("abrigo_activo", true)
		var r := con / maxf(sin, 1e-6)
		var detalle := "%.2f m contra %.2f m en mar abierta: %.0f %%, fetch %.0f m" % [
			con, sin, 100.0 * r, float(Oleaje.call("fetch_en", p)) if Oleaje.has_method("fetch_en") else -1.0]
		m.mayor_que(r, float(s["min"]), "%s la mar es la que toca" % s["n"], detalle)
		m.menor_que(r, float(s["max"]), "%s, y no más" % s["n"], detalle)
	# Espejo: junto a la costa de sotavento, que es donde el abrigo cambia más de un punto a otro.
	var pa: Vector2 = sur + Vector2(0, 60)
	Oleaje.call("construir_abrigo_ya", pa.x, pa.y)
	var puntos := PackedVector2Array()
	for i in UtilesPruebas.ESPEJO_MUESTRAS:
		puntos.append(Vector2(pa.x - ox + (i % 8) * 9.0 - 32.0, pa.y - oz + (i / 8) * 9.0 - 32.0))
	var reloj: float = Oleaje.t
	var sh: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, puntos, 0)
	var peor := 0.0
	for i in puntos.size():
		peor = maxf(peor, absf(sh[i] - Oleaje.desplazamiento(puntos[i], reloj).y))
	m.menor_que(peor, 0.01, "junto a la costa, el shader y GDScript dan la misma ola", "%.4f m" % peor)
	_abrigo_restaurar(dir_antes, bamboleo)


## Que en la orilla las olas VAYAN HACIA LA PLAYA y rompan, sople el viento como sople.
##
## Es lo que vio el usuario (13-11-2026): con el viento saliendo de tierra, "el oleaje sale de la playa
## y va hacia el mar". En el mar de verdad, al llegar al bajo las olas se frenan, giran hasta llegar
## casi paralelas a la costa (refracción), crecen y rompen: junto a la playa siempre van hacia ella.
##
## En las dos playas de Anegada (`_playas`) con viento del norte. En la costa de SOTAVENTO, el sentido en que
## se mueven las crestas de los primeros 50 m de agua, por correlación entre dos instantes; en la de
## BARLOVENTO lo mismo, que la cresta no pase de lo que deja el fondo (rompe a 0,78 veces la
## profundidad: la cresta, a la mitad), que haya espuma de rompiente, y el shader contra GDScript.
static func _orilla_olas(m: MarcoPruebas, arbol: SceneTree) -> void:
	var tierra := arbol.get_first_node_in_group("tierra")
	var rel: Relieve = tierra.get("relieve") if tierra != null else null
	if not m.comprobar(rel != null and rel.listo(), "hay relieve para medir la orilla"):
		return
	if not m.comprobar(Oleaje.has_method("construir_abrigo_ya"), "el oleaje tiene mapa de la costa"):
		return
	var dir_antes: Vector3 = Viento.direccion_base
	var bamboleo: float = Viento.bamboleo_dir
	var rafagas: float = Viento.variacion_fuerza
	Viento.direccion_base = Vector3(0, 0, 1)   # viento del norte
	Viento.bamboleo_dir = 0.0
	Viento.variacion_fuerza = 0.0
	Viento.fuerza_base = 1.0
	await arbol.process_frame
	await arbol.process_frame
	Oleaje.asentar()
	var playas := _playas(rel)
	var sur: Vector2 = playas[0]
	var norte: Vector2 = playas[1]
	var o := arbol.root.get_node_or_null("Origen")
	var ox: float = o.x if o != null else 0.0
	var oz: float = o.z if o != null else 0.0
	# Hacia el mar desde cada orilla: al sur desde la de sotavento, al norte desde la de barlovento.
	for c in [{"n": "a sotavento", "orilla": sur, "mar": Vector2(0, 1)},
			{"n": "a barlovento", "orilla": norte, "mar": Vector2(0, -1)}]:
		var orilla: Vector2 = c["orilla"]
		var mar: Vector2 = c["mar"]
		Oleaje.call("construir_abrigo_ya", orilla.x, orilla.y)
		var hacia_tierra := 0
		var corrimientos := PackedFloat32Array()
		for k in 8:
			var t0: float = Oleaje.t + k * 1.37
			var d := _corrimiento(orilla - Vector2(ox, oz), mar, t0, 0.3)
			corrimientos.append(d)
			if d > 0.0:
				hacia_tierra += 1
		m.mayor_que(float(hacia_tierra), 6.5, "%s, en los primeros 50 m las olas van hacia la playa" % c["n"],
			"%d de 8 instantes; corrimiento hacia tierra en 0,3 s: %s m" % [hacia_tierra, corrimientos])
	# Y en la de barlovento, que al llegar NO FRENEN: rompen a la velocidad que traen (14-11-2026, el
	# usuario). Con la velocidad de fondo somero (√(g·h)) hasta la arena, en el último palmo de agua iban
	# a la mitad que en la rompiente y se veían frenar. Velocidad de las crestas, por correlación, junto
	# a la arena (3-12 m de la orilla, 0,15-0,6 m de fondo) y en la rompiente (18-30 m, 1-2 m de fondo).
	Oleaje.call("construir_abrigo_ya", norte.x, norte.y)
	var v_orilla := 0.0
	var v_rompe := 0.0
	for k in 6:
		var t0: float = Oleaje.t + k * 0.9
		v_orilla += _velocidad_cresta(norte - Vector2(ox, oz), Vector2(0, -1), 3.0, 12.0, t0) / 6.0
		v_rompe += _velocidad_cresta(norte - Vector2(ox, oz), Vector2(0, -1), 18.0, 30.0, t0) / 6.0
	m.mayor_que(v_orilla, v_rompe * 0.8, "al llegar a la arena las olas no frenan",
		"%.2f m/s junto a la arena, %.2f m/s en la rompiente" % [v_orilla, v_rompe])
	# Rompiente, en la de barlovento: la cresta no pasa de la mitad de lo que deja el fondo.
	Oleaje.call("construir_abrigo_ya", norte.x, norte.y)
	var peor := 0.0
	var donde := ""
	for s in range(2, 40, 2):
		var pa: Vector2 = norte + Vector2(0, -s)
		var h := -rel.altura_en(pa)
		if h < 0.4 or h > 3.0:
			continue
		var p := pa - Vector2(ox, oz)
		for k in 40:
			var y: float = Oleaje.desplazamiento(p, Oleaje.t + k * 0.2).y
			if y / h > peor:
				peor = y / h
				donde = "a %d m de la orilla, %.2f m de fondo, cresta %.2f m" % [s, h, y]
	m.menor_que(peor, 0.6, "en el bajo, la ola rompe antes de pasar de lo que deja el fondo", donde)
	# Espuma de la orilla de barlovento, y espejo.
	#
	# Lo que pidió el usuario (13-11-2026), en dos tiempos. Primero: que la espuma no fuese en bandas en la
	# cresta de cada ola, sino que creciese al bajar el fondo. Después: que la CRESTA se vaya marcando
	# según se acerca a la orilla hasta que rompe, que la zona de rompiente no quede tan marcada, y que
	# las olas rompan con más fondo, para que esa zona vaya con la profundidad y sea más ancha.
	#
	# Se mide en un perfil de 2 a 134 m de la orilla (hasta el 14-11-2026, 46 m: con la playa de Dean eso es
	# solo 1,3 m de fondo), por franjas de fondo: en cada punto la espuma MEDIA
	# en el tiempo (lo marcada que queda la zona) y la MÁXIMA (lo marcada que va la cresta al pasar).
	var puntos := PackedVector2Array()
	var fondos := PackedFloat32Array()
	for i in 60:
		var pa: Vector2 = norte + Vector2((i % 5) * 9.0 - 18.0, -2.0 - (i / 5) * 12.0)
		puntos.append(pa - Vector2(ox, oz))
		fondos.append(-rel.altura_en(pa))
	# Dónde empieza a romper: el punto más hondo del perfil en que a la ola ya no le cabe el fondo.
	var rompe_a := 0.0
	for k in 20:
		var tk: float = Oleaje.t + k * 0.5
		for i in puntos.size():
			var c: Vector3 = Oleaje.costa_en(puntos[i])
			var cede := 0.0
			for tren in Oleaje.LARGOS.size():
				cede += Oleaje._amplitud(tren, puntos[i], tk, c).y
			if Oleaje.orilla(puntos[i], c, cede).w >= 1.0:
				rompe_a = maxf(rompe_a, fondos[i])
	m.mayor_que(rompe_a, 1.5, "a barlovento, las olas empiezan a romper con más de 1,5 m de fondo",
		"rompen a %.2f m de fondo" % rompe_a)
	# Plano, `[instante * puntos + punto]`: un PackedFloat32Array sacado de un Array es una COPIA y los
	# append se pierden (salía NaN).
	var series := PackedFloat32Array()
	const INSTANTES := 12
	var peor_espejo := 0.0
	for k in INSTANTES:
		var esp: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, puntos, 8)
		# El reloj, justo antes de la lectura de alturas: la de espuma ya ha gastado dos frames.
		var reloj: float = Oleaje.t
		var alto: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, puntos, 0)
		for i in puntos.size():
			series.append(clampf(esp[i], 0.0, 1.0))
			peor_espejo = maxf(peor_espejo, absf(alto[i] - Oleaje.desplazamiento(puntos[i], reloj).y))
		for f in 17:
			await arbol.process_frame
	# Media y máximo en el tiempo, promediados por franja de fondo.
	var franjas := {"rompe": [0.3, 1.0], "entrada": [1.0, 2.5], "afuera": [2.5, 9.0]}
	var media := {}
	var maximo := {}
	for nombre in franjas:
		var lim: Array = franjas[nombre]
		var s := 0.0
		var sm := 0.0
		var n := 0
		for i in puntos.size():
			if fondos[i] <= lim[0] or fondos[i] > lim[1]:
				continue
			var mu := 0.0
			var mx := 0.0
			for k in INSTANTES:
				var v: float = series[k * puntos.size() + i]
				mu += v
				mx = maxf(mx, v)
			s += mu / INSTANTES
			sm += mx
			n += 1
		media[nombre] = s / maxf(n, 1)
		maximo[nombre] = sm / maxf(n, 1)
	var detalle := "media / máximo en el tiempo: %.2f / %.2f con 0,3-1 m de fondo, %.2f / %.2f con 1-2,5 y %.2f / %.2f con 2,5-9" % [
		media["rompe"], maximo["rompe"], media["entrada"], maximo["entrada"], media["afuera"], maximo["afuera"]]
	# (Hasta el 14-11 se pedía que la cresta fuese marcada ya antes de romper; el usuario lo cambió: sin
	# espuma hasta que rompe. Lo mide `_orilla_rebote`.)
	m.mayor_que(float(maximo["rompe"]), float(maximo["entrada"]) * 1.2, "y se marca más hasta que rompe", detalle)
	m.menor_que(float(media["rompe"]), 0.45, "la zona de rompiente no queda pintada de blanco", detalle)
	m.mayor_que(float(media["rompe"]), float(media["entrada"]), "pero hay más espuma cuanto menos fondo", detalle)
	m.menor_que(float(media["afuera"]), 0.03, "y más afuera, mar limpia", detalle)
	await _orilla_rebote(m, arbol, rel, norte, ox, oz)
	await _orilla_transparente(m, arbol, rel, norte, ox, oz)
	await _orilla_rompientes(m, arbol, norte, sur, ox, oz)
	m.menor_que(peor_espejo, 0.01, "en la rompiente, el shader y GDScript dan la misma ola",
		"%.4f m" % peor_espejo)
	Viento.variacion_fuerza = rafagas
	_abrigo_restaurar(dir_antes, bamboleo)


## Que cada playa rompa como le toca por su pendiente (14-11-2026, el usuario, tras leer sobre olas). El
## tipo de rompiente lo da el número de Iribarren, `ξ = tan α / √(H/L₀)` (`Oleaje.iribarren`): por debajo
## de 0,5, DESCRESTAMIENTO (playa tendida: la espuma va cayendo por la cara); de 0,5 a 3,3, VOLUTA (la
## cresta se enrosca y cae de golpe: estalla en espuma, también un poco por detrás); por encima, la ola
## SUBE por la playa casi sin romper (playa empinada y ola pequeña: la costa de sotavento).
##
## En las dos costas de Tortola, rejilla de 48 m junto a la orilla; en cada punto, el tipo con el espejo
## en GDScript y la espuma del frente con el shader (modo 11). Cada tipo se comprueba solo si hay puntos
## suficientes de él, y el detalle dice cuántos hay de cada uno.
static func _orilla_rompientes(m: MarcoPruebas, arbol: SceneTree, norte: Vector2, sur: Vector2, ox: float,
		oz: float) -> void:
	const LADO := 64
	const PASO := 0.75
	var acc := {}
	var suma := func(clave: String, v: float) -> void:
		var a: Array = acc.get(clave, [0.0, 0])
		a[0] += v
		a[1] += 1
		acc[clave] = a
	var cuenta := {"descrestamiento": 0, "voluta": 0, "sube": 0}
	for orilla_abs in [norte, sur]:
		var mar := Vector2(0, -1) if orilla_abs == norte else Vector2(0, 1)
		Oleaje.call("construir_abrigo_ya", orilla_abs.x, orilla_abs.y)
		# Rejilla de la orilla mar adentro (48 m), en filas que se alejan de la orilla.
		var origen: Vector2 = orilla_abs - Vector2(ox, oz) + Vector2(-24.0, 0.0)
		var paso_fila := mar * PASO
		var puntos := PackedVector2Array()
		for j in LADO:
			for i in LADO:
				puntos.append(origen + Vector2(i * PASO, 0.0) + paso_fila * j)
		var w := PackedFloat32Array()
		var xi := PackedFloat32Array()
		for p in puntos:
			var c: Vector3 = Oleaje.costa_en(p)
			var cede := 0.0
			for tren in Oleaje.LARGOS.size():
				cede += Oleaje._amplitud(tren, p, Oleaje.t, c).y
			var ww: float = Oleaje.orilla(p, c, cede).w if c.y > 0.0 else -1.0
			w.append(ww)
			xi.append(Oleaje.iribarren(p, c, ww) if ww > 0.0 else -1.0)
		for vuelta in 8:
			var t0: float = Oleaje.t
			# La rejilla del espejo es de ejes del mundo: con la orilla al sur se recorre al revés.
			var g_origen: Vector2 = origen + paso_fila * (LADO - 1) if mar.y < 0.0 else origen
			var fr: PackedFloat32Array = await UtilesPruebas.rejilla_del_shader(arbol, LADO, g_origen, PASO, 11)
			for j in LADO:
				for i in LADO:
					var k := j * LADO + i
					if w[k] < 0.0:
						continue
					# Índice en la rejilla del espejo (filas de −z a +z).
					var jg := LADO - 1 - j if mar.y < 0.0 else j
					var v := clampf(fr[jg * LADO + i], 0.0, 1.0)
					var tipo := "descrestamiento" if xi[k] < 0.5 else ("voluta" if xi[k] < 3.3 else "sube")
					var s: float = fposmod(Oleaje._fase_orilla(Oleaje.costa_en(puntos[k]), t0) - PI / 2.0, TAU)
					s = s - TAU if s > PI else s
					if vuelta == 0 and w[k] >= 0.9 and w[k] < 2.0:
						cuenta[tipo] += 1
					if w[k] >= 1.4 and s >= 0.0 and s <= 0.4:
						suma.call("cresta_" + tipo, v)
					if s >= 0.0 and s <= 0.4 and w[k] >= 0.9:
						suma.call("forma_" + ("empieza" if w[k] < 1.05 else ("medio" if w[k] < 1.3 else ("rota" if w[k] >= 1.4 and w[k] < 2.0 else "otra"))), v)
					if w[k] >= 0.9 and w[k] < 1.3 and s >= -0.8 and s <= -0.15:
						suma.call("estallido_" + tipo, v)
			for f in 23:
				await arbol.process_frame
	var med := func(clave: String) -> float:
		var a: Array = acc.get(clave, [0.0, 0])
		return a[0] / maxf(a[1], 1)
	var n := func(clave: String) -> int:
		return int((acc.get(clave, [0.0, 0]) as Array)[1])
	var det := "puntos al romper: %d de descrestamiento, %d de voluta, %d que suben; espuma en la cresta %.2f / %.2f / %.2f, detrás al romper %.2f / %.2f / %.2f" % [
		cuenta["descrestamiento"], cuenta["voluta"], cuenta["sube"], med.call("cresta_descrestamiento"),
		med.call("cresta_voluta"), med.call("cresta_sube"), med.call("estallido_descrestamiento"),
		med.call("estallido_voluta"), med.call("estallido_sube")]
	# Anegada es una playa tendida (perfil de Dean desde el 14-11-2026; hasta entonces se medía en Tortola,
	# empinada, y casi todas eran de voluta): rompe casi todo en descrestamiento.
	var al_romper: float = cuenta["descrestamiento"] + cuenta["voluta"] + cuenta["sube"]
	m.mayor_que(float(cuenta["descrestamiento"]), 0.8 * al_romper, "en esta playa tendida rompen en descrestamiento", det)
	if n.call("cresta_sube") > 30:
		m.menor_que(med.call("cresta_sube"), 0.1, "la ola que sube por la playa casi no hace espuma", det)
	if n.call("cresta_voluta") > 30:
		m.mayor_que(med.call("cresta_voluta"), 0.25, "la voluta rompe en blanco", det)
	if n.call("estallido_voluta") > 30:
		m.mayor_que(med.call("estallido_voluta"), 0.08, "y al caer estalla, también detrás de la cresta", det)
	if n.call("estallido_descrestamiento") > 30:
		m.menor_que(med.call("estallido_descrestamiento"), 0.02, "el descrestamiento no estalla", det)
	# La espuma de la cresta se FORMA DE A POCO, también en la voluta (14-11-2026, el usuario: "muestran una
	# cresta de espuma muy marcada... se va formando de a poco por el agua que se rompe por su propio peso").
	# En la cresta (s de 0 a 0,4), por lo que le sobra a la ola para romper: al empezar (w de 0,9 a 1,05),
	# a medio romper (1,05-1,3) y rota (1,4-2).
	var forma := "espuma en la cresta al empezar a romper %.2f, a medio romper %.2f, rota %.2f (%d / %d / %d puntos)" % [
		med.call("forma_empieza"), med.call("forma_medio"), med.call("forma_rota"), n.call("forma_empieza"),
		n.call("forma_medio"), n.call("forma_rota")]
	# Desde el 14-11-2026 la espuma de la cresta va en MARCAS por la profundidad (`_orilla_marcas`), no por
	# lo que le sobra a la ola para romper: aquí solo que crezca según rompe.
	# Las marcas van por el FONDO, así que de medio rota a rota ya no tiene por qué crecer (0,33 y 0,31 en una
	# tirada, 0,32 y 0,35 en otra): que al empezar sea bastante menos.
	m.comprobar(med.call("forma_empieza") < 0.85 * med.call("forma_rota") and med.call("forma_empieza") < med.call("forma_medio"),
		"la espuma de la cresta crece mientras rompe", forma)


## El fondo marino: arena o coral y roca, y que NO SE REPITA (14-11-2026, el usuario: "la baldosa del fondo
## es solo de piedras o coral y se ve muy repetitiva, sobre todo cuando las olas dejan ver el lecho o se
## sumerge el personaje"). Era una sola textura de coral en baldosas de 2 m. Se mide en el fondo que se ve a
## través del agua (espejo, modo 14: su luminancia; modo 15: cuánto coral hay, con el fondo en `huella`),
## que sale del mismo reparto que el de la tierra (`fondo_marino.gdshaderinc`).
static func _fondo_marino(m: MarcoPruebas, arbol: SceneTree) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 20261114
	var base := PackedVector2Array()
	for i in UtilesPruebas.ESPEJO_MUESTRAS:
		base.append(Vector2(r.randf_range(-30.0, 30.0), r.randf_range(-30.0, 30.0)))
	# 1. Sin repetición, a 5 m de fondo (arena y coral): el dibujo en un punto no se parece al de 2 m más
	# allá (la baldosa) ni al de 5,4
	# (la segunda lectura).
	var lum: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, base, 14, 0.0, 5.0)
	for corrido in [Vector2(2.0, 0.0), Vector2(0.0, 2.0), Vector2(5.4054, 0.0)]:
		var otro := PackedVector2Array()
		for q in base:
			otro.append(q + corrido)
		var lum2: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, otro, 14, 0.0, 5.0)
		var c := _correlacion(lum, lum2)
		m.menor_que(c, 0.3, "el fondo no se repite cada %.1f m" % corrido.length(),
			"correlación del dibujo consigo mismo corrido %s: %.2f" % [corrido, c])
	# 2. Dos fondos, en manchas: sobre 600 × 600 m a 5 m de fondo, hay coral y hay arena.
	var lejos := PackedVector2Array()
	for i in UtilesPruebas.ESPEJO_MUESTRAS:
		lejos.append(Vector2(r.randf_range(-300.0, 300.0), r.randf_range(-300.0, 300.0)))
	var coral: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, lejos, 15, 0.0, 5.0)
	var lum_l: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, lejos, 14, 0.0, 5.0)
	var n_coral := 0
	var n_arena := 0
	var l_coral := 0.0
	var l_arena := 0.0
	for i in coral.size():
		if coral[i] > 0.6:
			n_coral += 1
			l_coral += lum_l[i]
		elif coral[i] < 0.2:
			n_arena += 1
			l_arena += lum_l[i]
	var det := "%d de %d puntos de coral, %d de arena; luminancia %.3f / %.3f" % [n_coral, coral.size(), n_arena,
		l_coral / maxf(n_coral, 1), l_arena / maxf(n_arena, 1)]
	m.mayor_que(float(n_coral) / coral.size(), 0.15, "en el fondo hay manchas de coral y roca", det)
	m.mayor_que(float(n_arena) / coral.size(), 0.25, "y de arena", det)
	m.mayor_que(absf(l_arena / maxf(n_arena, 1) - l_coral / maxf(n_coral, 1)), 0.04,
		"y se distinguen", det)
	# 3. Junto a la playa, arena.
	var orilla: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, lejos, 15, 0.0, 0.5)
	var peor := 0.0
	for v in orilla:
		peor = maxf(peor, v)
	m.menor_que(peor, 0.05, "con medio metro de fondo, junto a la playa, solo arena", "%.3f de coral" % peor)


## Que el agua de la orilla deje VER EL FONDO (14-11-2026, el usuario: "más cristalina, que se vea la arena
## de debajo"). El mar es opaco a propósito (recorte de la bodega, coste, orden de dibujo), así que el agua
## no se vuelve transparente: PINTA el fondo que tiene debajo —la textura de fondo de la tierra, en la misma
## posición del mundo— apagado por lo que absorbe la columna de agua, ida y vuelta (Beer-Lambert, mucho
## rojo y poco azul). Se lee con el espejo (modo 13: la luminancia del color del agua) en la orilla de
## barlovento, en puntos agrupados por profundidad:
## - en lo hondo, el color de siempre;
## - en lo somero, mucho más claro (se ve la arena) y con su dibujo (varía de un punto a otro);
## - y en medio, gradual.
static func _orilla_transparente(m: MarcoPruebas, arbol: SceneTree, rel: Relieve, norte: Vector2, ox: float,
		oz: float) -> void:
	var puntos := PackedVector2Array()
	var fondos := PackedFloat32Array()
	for i in UtilesPruebas.ESPEJO_MUESTRAS:
		# 8 columnas a lo largo de la orilla y 8 filas mar adentro: tres en lo somero, tres con 2-5 m de
		# fondo y dos en lo hondo. En la playa de Dean (14-11-2026): 2 m a 90 m, 3 m a 165 m, el fondo
		# real entero a 450 m. (En Tortola, empinada, eran 30-40 m y 90-150.)
		var filas := [3.0, 6.0, 10.0, 110.0, 140.0, 170.0, 650.0, 850.0]
		var pa: Vector2 = norte + Vector2((i % 8) * 2.3 - 8.0, -float(filas[i / 8]))
		puntos.append(pa - Vector2(ox, oz))
		fondos.append(-rel.altura_en(pa))
	var lum: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, puntos, 13)
	var grupos := {"somero": [0.2, 1.2], "medio": [2.0, 5.0], "hondo": [15.0, 99.0]}
	var media := {}
	var desv := {}
	for g in grupos:
		var lim: Array = grupos[g]
		var vals := PackedFloat32Array()
		for i in puntos.size():
			if fondos[i] >= lim[0] and fondos[i] < lim[1]:
				vals.append(lum[i])
		var mu := 0.0
		for v in vals:
			mu += v
		mu /= maxf(vals.size(), 1)
		var var2 := 0.0
		for v in vals:
			var2 += (v - mu) * (v - mu)
		media[g] = mu
		desv[g] = sqrt(var2 / maxf(vals.size(), 1))
	# El color del agua honda, el de siempre (`color_agua` de agua.gdshader), en luminancia.
	var hondo := Vector3(0.04, 0.16, 0.24).dot(Vector3(0.2126, 0.7152, 0.0722))
	var det := "luminancia (media ± desv.): %.3f ± %.3f con 0,2-1,2 m de fondo, %.3f ± %.3f con 2-5, %.3f ± %.3f con más de 15; agua honda %.3f" % [
		media["somero"], desv["somero"], media["medio"], desv["medio"], media["hondo"], desv["hondo"], hondo]
	m.menor_que(absf(float(media["hondo"]) - hondo), 0.01, "en lo hondo, el agua es la de siempre", det)
	# El umbral era +0,2, de la costa de Tortola; en Anegada la arena da 0,340 ± 0,002, justo encima. Que se vea
	# de verdad el fondo lo mide ahora `agua/playa`, con la cámara.
	m.mayor_que(float(media["somero"]), hondo + 0.17, "en lo somero se ve el fondo", det)
	m.mayor_que(float(desv["somero"]), 0.015, "con el dibujo de la arena", det)
	m.mayor_que(float(media["medio"]), hondo + 0.03, "y se va perdiendo con la profundidad", det)
	# 0,05 hasta el 29-11-2026: desde ese día el agua es más clara en verde y azul, y con 2-5 m se ve más.
	m.menor_que(float(media["medio"]), float(media["somero"]) - 0.03, "poco a poco", det)
	# Y la OLA se ve en lo somero por su sombreado, sin espuma (14-11-2026, el usuario: "no genera ninguna
	# sombra que nos diga que hay una ola"): la cresta es una columna de agua más gruesa y deja ver menos
	# fondo; el seno, más fina. El color tiene que oscurecerse donde la ola sube. Perfil de 64 puntos mar
	# adentro de 6 a 22 m de la orilla (menos de 1,5 m de fondo), un tren de ola entero. Se correlaciona el
	# CAMBIO de color entre instantes con el cambio de altura: el dibujo del fondo no se mueve y se cancela.
	# Con un solo instante daba de +0,33 a −0,78 según la fase en que pillaba a la ola: cuando en ese tramo
	# la ola es baja, manda la arena.
	var perfil := PackedVector2Array()
	for i in UtilesPruebas.ESPEJO_MUESTRAS:
		perfil.append(norte - Vector2(ox, oz) + Vector2(0.0, -6.0 - i * 0.25))
	var lums := []
	var altos := []
	for k in 5:
		var reloj: float = Oleaje.t
		lums.append(await UtilesPruebas.oleaje_del_shader(arbol, perfil, 13))
		var alto_p := PackedFloat32Array()
		for q in perfil:
			alto_p.append(Oleaje.desplazamiento(q, reloj).y)
		altos.append(alto_p)
		await arbol.create_timer(1.1).timeout
	var d_lum := PackedFloat32Array()
	var d_alto := PackedFloat32Array()
	for k in 4:
		for i in perfil.size():
			d_lum.append(lums[k + 1][i] - lums[k][i])
			d_alto.append(altos[k + 1][i] - altos[k][i])
	var r := _correlacion(d_lum, d_alto)
	m.menor_que(r, -0.4, "en lo somero la ola se ve: más oscura en la cresta, más clara en el seno",
		"correlación entre lo que cambian el color y la altura de la ola en 4 intervalos de 1,1 s: %.2f" % r)


## La espuma de la orilla, de cerca. Lo que pidió el usuario (14-11-2026), en dos tandas:
## - la espuma va solo de la CRESTA HACIA DELANTE, en degradado, y se DESHACE del todo antes de acabar la
##   cara de la ola (la primera versión decaía en exponencial, nunca llegaba a cero y se cortaba de golpe:
##   se veía la línea delantera);
## - la franja NACE con ancho cero y se ensancha hasta su tamaño según baja el fondo (antes se encendía
##   en una línea fija, la curva de nivel donde empezaba a marcarse), y LLEGA HASTA LA ORILLA;
## - al romper, un REBOTE: espuma que vuelve mar adentro en líneas cruzadas, MÁS SUAVE que la ola que
##   rompe, sin taparla, y que se va DISIPANDO al alejarse en vez de quedar como un enrejado fijo que se
##   acaba en una línea.
##
## Rejilla de 48 × 48 m pegada a la orilla de barlovento (`norte`, absoluto), un punto cada 0,75 m. Lo
## que dice la ola en cada punto (lo que le sobra para romper, `w`, y su fase respecto a la cresta) sale
## del espejo en GDScript; la espuma del FRENTE y la del REBOTE, del shader por separado (modos 11 y 12
## del espejo), para que una no tape la medida de la otra.
static func _orilla_rebote(m: MarcoPruebas, arbol: SceneTree, rel: Relieve, norte: Vector2, ox: float,
		oz: float) -> void:
	const LADO := 64
	const PASO := 0.75
	const VUELTAS := 10
	# De 48 m mar adentro (−z) hasta la orilla; x centrada en la orilla medida.
	var origen := Vector2(norte.x - ox - 24.0, norte.y - oz - 48.0)
	var w := PackedFloat32Array()
	w.resize(LADO * LADO)
	for j in LADO:
		for i in LADO:
			var p := origen + Vector2(i, j) * PASO
			var c: Vector3 = Oleaje.costa_en(p)
			var cede := 0.0
			for tren in Oleaje.LARGOS.size():
				cede += Oleaje._amplitud(tren, p, Oleaje.t, c).y
			w[j * LADO + i] = Oleaje.orilla(p, c, cede).w if c.y > 0.0 else -1.0
	# La rejilla del shader, ¿en el mismo orden que esta? (FRAGCOORD puede contar las filas desde abajo.)
	var t_alto: float = Oleaje.t
	var alto: PackedFloat32Array = await UtilesPruebas.rejilla_del_shader(arbol, LADO, origen, PASO, 0)
	var peor_orden := 0.0
	for k in range(0, LADO * LADO, 97):
		var pk := origen + Vector2(k % LADO, k / LADO) * PASO
		peor_orden = maxf(peor_orden, absf(alto[k] - Oleaje.desplazamiento(pk, t_alto).y))
	if not m.menor_que(peor_orden, 0.01, "la rejilla del shader va en el orden de la de GDScript",
			"%.4f m" % peor_orden):
		return
	# Acumuladores: [suma, cuenta] por clave.
	var acc := {}
	var suma := func(clave: String, v: float) -> void:
		var a: Array = acc.get(clave, [0.0, 0])
		a[0] += v
		a[1] += 1
		acc[clave] = a
	var max_rebote := 0.0
	var max_antes := 0.0
	var corrimientos := PackedFloat32Array()
	var potencia_total := PackedFloat32Array()
	potencia_total.resize(LADO / 2)
	for vuelta in VUELTAS:
		var t0: float = Oleaje.t
		var frente: PackedFloat32Array = await UtilesPruebas.rejilla_del_shader(arbol, LADO, origen, PASO, 11)
		var t_reb: float = Oleaje.t
		var reb_a: PackedFloat32Array = await UtilesPruebas.rejilla_del_shader(arbol, LADO, origen, PASO, 12)
		# 0,6 s: junto a la arena el agua va a 1-3 m/s, y en 0,2 s el dibujo se corría menos que un paso.
		for f in 36:
			await arbol.process_frame
		var t1: float = Oleaje.t
		var reb_b: PackedFloat32Array = await UtilesPruebas.rejilla_del_shader(arbol, LADO, origen, PASO, 12)
		for j in LADO:
			for i in LADO:
				var k := j * LADO + i
				if w[k] < 0.0:
					continue
				var p := origen + Vector2(i, j) * PASO
				var s: float = fposmod(Oleaje._fase_orilla(Oleaje.costa_en(p), t0) - PI / 2.0, TAU)
				s = s - TAU if s > PI else s   # de −π a π, 0 en la cresta, positivo hacia delante
				var fr := clampf(frente[k], 0.0, 1.0)
				var rb := clampf(reb_a[k], 0.0, 1.0)
				max_rebote = maxf(max_rebote, rb)
				# El frente, en la franja donde ya se ha formado.
				# Desde 1,5: antes, una voluta recién rota estalla también detrás de la cresta (`_orilla_rompientes`).
				if w[k] >= 1.5 and w[k] < 2.5:
					if s >= 0.0 and s <= 0.4:
						suma.call("cresta", fr)
					elif s >= 2.2:
						suma.call("final", fr)
					elif s < -0.2:
						suma.call("detras", fr)
				# Antes de romper, sin espuma; y rompiendo, MARCAS que no tapan la cresta entera (14-11-2026, el
				# usuario: "pequeñas marcas según la profundidad encima de la ola, no una línea blanco intenso").
				# Hasta ese día un ruido por cresta decidía qué crestas llevaban espuma ("algunas crestas"); ahora
				# las llevan todas (`_orilla_marcas`) y lo que varía es cuánta.
				if w[k] >= 0.3 and w[k] < 0.75:
					max_antes = maxf(max_antes, fr)
				if w[k] >= 1.1 and w[k] < 1.5 and s >= 0.0 and s <= 0.3:
					suma.call("algunas", 1.0 if fr > 0.15 else 0.0)
				# Ancho de la franja: qué parte de la cara de delante (0 a 1,6 rad) lleva espuma, al nacer y
				# ya formada.
				if s >= 0.0 and s <= 1.6:
					var con := 1.0 if fr > 0.1 else 0.0
					if w[k] >= 0.85 and w[k] < 1.05:
						suma.call("ancho_nace", con)
					elif w[k] >= 1.6 and w[k] < 3.0:
						suma.call("ancho_hecha", con)
				# Junto a la orilla: la cresta llega, y el rebote es más suave que ella.
				if w[k] >= 4.0 and s >= 0.0 and s <= 0.4:
					suma.call("cresta_orilla", fr)
				if w[k] >= 3.0:
					suma.call("rebote_orilla", rb)
				# El rebote se disipa al alejarse de la orilla.
				if w[k] >= 1.5 and w[k] < 2.5:
					suma.call("rebote_lejos", rb)
				elif w[k] >= 2.5 and w[k] < 4.0:
					suma.call("rebote_medio", rb)
				elif w[k] >= 4.0:
					suma.call("rebote_cerca", rb)
		# Hacia dónde se corre el rebote: correlación por columnas entre los dos instantes. Positivo = mar
		# adentro (filas más bajas, −z).
		var mejor := INF
		var desp := 0
		for d in range(-8, 9):
			var e := 0.0
			var n := 0
			for j in LADO:
				var jj := j + d
				if jj < 0 or jj >= LADO:
					continue
				for i in LADO:
					var k := j * LADO + i
					if w[k] < 2.0 or w[jj * LADO + i] < 2.0:
						continue
					e += (reb_b[k] - reb_a[jj * LADO + i]) * (reb_b[k] - reb_a[jj * LADO + i])
					n += 1
			if n > 50 and e / n < mejor:
				mejor = e / n
				desp = d
		corrimientos.append(desp * PASO / maxf(t1 - t_reb, 1e-3))
		# Enrejado: espectro a lo largo de la orilla de la diferencia del rebote entre los dos instantes,
		# en las filas junto a la arena. Las líneas cruzadas y en marcha dejan un periodo de 6 a 20 m.
		for j in LADO:
			var llenas := 0
			for i in LADO:
				if w[j * LADO + i] >= 2.5:
					llenas += 1
			if llenas < LADO:
				continue
			var media := 0.0
			for i in LADO:
				media += reb_b[j * LADO + i] - reb_a[j * LADO + i]
			media /= LADO
			for q in range(1, LADO / 2):
				var re := 0.0
				var im := 0.0
				for i in LADO:
					var ang := TAU * q * i / LADO
					var dv: float = reb_b[j * LADO + i] - reb_a[j * LADO + i] - media
					re += dv * cos(ang)
					im += dv * sin(ang)
				potencia_total[q] += re * re + im * im
	var med := func(clave: String) -> float:
		var a: Array = acc.get(clave, [0.0, 0])
		return a[0] / maxf(a[1], 1)
	var det := "frente: cresta %.2f, final de la cara %.2f, detrás %.2f; ancho al nacer %.2f, hecha %.2f; junto a la orilla cresta %.2f, rebote %.2f (máx %.2f); rebote lejos %.2f, medio %.2f, cerca %.2f" % [
		med.call("cresta"), med.call("final"), med.call("detras"), med.call("ancho_nace"), med.call("ancho_hecha"),
		med.call("cresta_orilla"), med.call("rebote_orilla"), max_rebote, med.call("rebote_lejos"),
		med.call("rebote_medio"), med.call("rebote_cerca")]
	m.menor_que(max_antes, 0.05, "antes de romper, la ola no lleva espuma", "%.3f como mucho" % max_antes)
	m.mayor_que(med.call("algunas"), 0.2, "al empezar a romper, la cresta lleva marcas de espuma",
		"%.0f %% de la cresta con espuma" % (100.0 * med.call("algunas")))
	m.menor_que(med.call("algunas"), 0.85, "que no la tapan entera", "%.0f %% de la cresta con espuma" % (
		100.0 * med.call("algunas")))
	m.mayor_que(med.call("cresta"), 0.2, "ya rota, la espuma va en la cresta", det)
	m.menor_que(med.call("final"), 0.02, "y se deshace del todo antes de acabar la cara de la ola", det)
	m.menor_que(med.call("detras"), 0.02, "y no detrás de la cresta", det)
	m.menor_que(med.call("ancho_nace"), med.call("ancho_hecha") * 0.5,
		"la franja nace estrecha y se ensancha según baja el fondo", det)
	m.mayor_que(med.call("cresta_orilla"), 0.25, "la ola llega con su espuma hasta la orilla", det)
	m.menor_que(max_rebote, 0.45, "el rebote es más suave que la ola que rompe", det)
	m.menor_que(med.call("rebote_orilla"), med.call("cresta_orilla") * 0.5, "y no la tapa", det)
	m.mayor_que(med.call("rebote_cerca"), 0.03, "pero se ve", det)
	m.mayor_que(med.call("rebote_cerca"), med.call("rebote_medio") * 1.3, "y se disipa al alejarse", det)
	m.mayor_que(med.call("rebote_medio"), med.call("rebote_lejos") * 1.3, "poco a poco, no de golpe", det)
	var mar_adentro := 0
	for v in corrimientos:
		if v > 0.0:
			mar_adentro += 1
	m.mayor_que(float(mar_adentro), 7.5, "el rebote va mar adentro",
		"%d de %d; velocidad del dibujo (positiva, mar adentro): %s m/s" % [mar_adentro, VUELTAS, corrimientos])
	var orden := Array(potencia_total.slice(1))
	orden.sort()
	var pico := 0.0
	for q in range(3, 9):
		pico = maxf(pico, potencia_total[q])
	var razon := pico / maxf(float(orden[orden.size() / 2]), 1e-9)
	m.mayor_que(razon, 4.0, "y deja líneas cruzadas a lo largo de la orilla",
		"pico del espectro del rebote, periodo de 6 a 20 m, entre la mediana: %.2f" % razon)


## Cuánto se han corrido HACIA TIERRA, en `dt` segundos, las olas de los primeros 50 m desde la orilla
## `orilla` (local), con `mar` la dirección mar adentro. Correlación del perfil de alturas en dos
## instantes: positivo, hacia la playa.
static func _corrimiento(orilla: Vector2, mar: Vector2, t0: float, dt: float) -> float:
	var a := PackedFloat32Array()
	var b := PackedFloat32Array()
	for k in 200:
		var p := orilla + mar * (4.0 + k * 0.25)
		a.append(Oleaje.desplazamiento(p, t0).y)
		b.append(Oleaje.desplazamiento(p, t0 + dt).y)
	# b(s) = a(s + δ): lo que estaba δ más mar adentro está ahora aquí. Se busca δ en ±3 m.
	var mejor := INF
	var delta := 0.0
	for d in range(-12, 13):
		var e := 0.0
		var n := 0
		for k in range(20, 180):
			var j := k + d
			e += (b[k] - a[j]) * (b[k] - a[j])
			n += 1
		e /= n
		if e < mejor:
			mejor = e
			delta = d * 0.25
	return delta


## La ola de orilla NO NACE DE UNA RAYA (14-11-2026, el usuario: "sale una onda extraña que solo nace
## desde una línea específica... se va formando de a poco"). Sus crestas son las líneas de igual tiempo de
## viaje a la orilla, así que donde ese tiempo deja de crecer mar adentro —la cresta del mapa entre dos
## costas, o el tope de `VIAJE_MAX`— no hay de dónde venga la ola: si ahí lleva energía, las crestas salen
## de esa raya. Se mira en un cuadro de 1,6 km junto a cada orilla: de toda la energía del tren de orilla
## (a²), cuánta está en puntos SIN FUENTE, donde 16 m mar adentro el tiempo de viaje no sube al menos la
## mitad de lo que tardaría la ola en recorrerlos. Y que no salga de golpe: en 16 m no pasa de nada a más
## del 40 % de la ola ENTERA, la que tendría con toda la energía cedida (en un tercio de su largo); ni en
## el CANTIL de un arrecife, donde el fondo cae más de 4 m en esos 16 m y la ola salía a lo largo del borde.
static func _orilla_nace(m: MarcoPruebas, arbol: SceneTree) -> void:
	var tierra := arbol.get_first_node_in_group("tierra")
	var rel: Relieve = tierra.get("relieve") if tierra != null else null
	if not m.comprobar(rel != null and rel.listo(), "hay relieve para medir la orilla"):
		return
	var dir_antes: Vector3 = Viento.direccion_base
	var bamboleo: float = Viento.bamboleo_dir
	var rafagas: float = Viento.variacion_fuerza
	Viento.direccion_base = Vector3(0, 0, 1)
	Viento.bamboleo_dir = 0.0
	Viento.variacion_fuerza = 0.0
	Viento.fuerza_base = 1.0
	await arbol.process_frame
	await arbol.process_frame
	Oleaje.asentar()
	var playas := _playas(rel)
	var sur: Vector2 = playas[0]
	var norte: Vector2 = playas[1]
	var o := arbol.root.get_node_or_null("Origen")
	var ox: float = o.x if o != null else 0.0
	var oz: float = o.z if o != null else 0.0
	var omega: float = (Oleaje.get("_coef")[0] as Vector4).w
	var r := RandomNumberGenerator.new()
	r.seed = 1411
	for c in [{"n": "a barlovento", "orilla": norte}, {"n": "a sotavento", "orilla": sur}]:
		var orilla: Vector2 = c["orilla"]
		Oleaje.call("construir_abrigo_ya", orilla.x, orilla.y)
		var total := 0.0
		var sin_fuente := 0.0
		var de_golpe := 0
		var con_ola := 0
		var cantil := PackedFloat32Array()
		var ejemplo := ""
		for k in 6000:
			var pa := orilla + Vector2(r.randf_range(-800.0, 800.0), r.randf_range(-800.0, 800.0))
			var p := pa - Vector2(ox, oz)
			var costa: Vector3 = Oleaje.costa_en(p)
			if costa.y <= 0.3:
				continue
			var a := _ola_orilla(p, costa).x
			if a <= 0.0:
				continue
			var g: Vector2 = Oleaje.call("_gradiente", p)
			if g.length() < 1e-6:
				continue
			var q := p + g.normalized() * 16.0
			var cq: Vector3 = Oleaje.costa_en(q)
			var esperado := 16.0 * AbrigoCosta.lentitud(costa.y, omega)
			total += a * a
			if cq.z - costa.z < 0.5 * esperado:
				sin_fuente += a * a
				if ejemplo == "" and a > 0.05:
					ejemplo = "; p. ej. en %s: %.2f m de ola, %.1f m de fondo, T %.0f s y 16 m mar adentro %.0f s" % [
						pa.round(), a, costa.y, costa.z, cq.z]
			var entera := _ola_orilla(p, costa, 1.0, 0.0).x
			if entera > 0.05 and cq.y > 0.3:
				con_ola += 1
				var aq := _ola_orilla(q, cq).x
				if (a - aq) / entera > 0.4:
					de_golpe += 1
				if cq.y - costa.y > 4.0 and costa.y > 4.0:
					cantil.append((a - aq) / entera)
		m.menor_que(sin_fuente / maxf(total, 1e-9), 0.03, "%s, la ola de orilla no nace de una raya" % c["n"],
			"energía del tren de orilla en puntos sin fuente mar adentro: %.1f %%%s" % [
				100.0 * sin_fuente / maxf(total, 1e-9), ejemplo])
		m.menor_que(float(de_golpe) / maxf(con_ola, 1), 0.03, "%s, y no sale de golpe" % c["n"],
			"%d de %d puntos con ola crecen más del 40 %% de su ola entera en los últimos 16 m" % [de_golpe, con_ola])
		cantil.sort()
		var mediana := cantil[cantil.size() / 2] if cantil.size() > 0 else 0.0
		var p90 := cantil[cantil.size() * 9 / 10] if cantil.size() > 0 else 0.0
		# Con el fondo de cada píxel, 0,35-0,38; con el que sienten las olas (promediado), 0,20-0,24.
		m.menor_que(p90, 0.28, "%s, en el cantil la ola de orilla se forma de a poco" % c["n"],
			"lo que crece en 16 m, en fracción de su ola entera, donde el fondo baja más de 4 m en ellos: mediana %.2f, percentil 90 %.2f (%d puntos)" % [
				mediana, p90, cantil.size()])
	Viento.variacion_fuerza = rafagas
	_abrigo_restaurar(dir_antes, bamboleo)


## La espuma de la orilla en MARCAS sobre la cresta, según la profundidad (14-11-2026, el usuario: "se
## trataba de que la espuma se viera como pequeñas marcas según la profundidad encima de la ola, no como
## una línea blanco intenso y muy marcada"; y antes, "ahora hay menos área y las olas siguen viéndose como
## una línea que pasa de vez en cuando por una pequeña franja en la orilla").
##
## En la playa norte de Anegada (`_playas`), con su fondo de Dean desde que la costa tiene tipos: rejilla de
## 64 × 64 puntos cada 3 m, de la orilla a 192 m mar adentro (3,3 m de fondo). En cada punto, la fase de la
## ola de orilla (GDScript) y la espuma del frente (shader, modo 11), en 16 instantes. Por franjas de fondo,
## en la CRESTA (fase de 0 a 0,4 rad: la cara que mira a tierra, junto a lo alto):
## - qué parte de la cresta lleva espuma (cobertura) y lo blanca que es donde la hay;
## - y por tramos de cresta (una fila de la rejilla en un instante, con 5 puntos o más en la cresta), si
##   el tramo lleva alguna marca: tienen que llevarla TODAS las crestas, no una sí y otra no.
static func _orilla_marcas(m: MarcoPruebas, arbol: SceneTree) -> void:
	var tierra := arbol.get_first_node_in_group("tierra")
	var rel: Relieve = tierra.get("relieve") if tierra != null else null
	if not m.comprobar(rel != null and rel.listo(), "hay relieve para medir la orilla"):
		return
	var dir_antes: Vector3 = Viento.direccion_base
	var bamboleo: float = Viento.bamboleo_dir
	var rafagas: float = Viento.variacion_fuerza
	Viento.direccion_base = Vector3(0, 0, 1)   # viento del norte: la playa norte, a barlovento
	Viento.bamboleo_dir = 0.0
	Viento.variacion_fuerza = 0.0
	Viento.fuerza_base = 1.0
	await arbol.process_frame
	await arbol.process_frame
	Oleaje.asentar()
	var norte: Vector2 = _playas(rel)[1]
	var o := arbol.root.get_node_or_null("Origen")
	var ox: float = o.x if o != null else 0.0
	var oz: float = o.z if o != null else 0.0
	Oleaje.call("construir_abrigo_ya", norte.x, norte.y)
	const LADO := 64
	const PASO := 3.0
	const VUELTAS := 16
	var origen := Vector2(norte.x - ox - LADO * PASO / 2.0, norte.y - oz - LADO * PASO)
	var fondo := PackedFloat32Array()
	var ww := PackedFloat32Array()
	for j in LADO:
		for i in LADO:
			fondo.append(-rel.altura_en(origen + Vector2(i, j) * PASO + Vector2(ox, oz)))
			ww.append(_ola_orilla(origen + Vector2(i, j) * PASO, Oleaje.costa_en(origen + Vector2(i, j) * PASO)).w)
	var franja := func(h: float) -> String:
		if h >= 2.0 and h < 3.3:
			return "honda"
		if h >= 1.0 and h < 2.0:
			return "media"
		if h >= 0.3 and h < 1.0:
			return "somera"
		return ""
	var acc := {}
	var suma := func(clave: String, v: float) -> void:
		var a: Array = acc.get(clave, [0.0, 0])
		a[0] += v
		a[1] += 1
		acc[clave] = a
	var blanco_max := 0.0
	for vuelta in VUELTAS:
		var t0: float = Oleaje.t
		var fr: PackedFloat32Array = await UtilesPruebas.rejilla_del_shader(arbol, LADO, origen, PASO, 11)
		for j in LADO:
			var tramo := {}
			for i in LADO:
				var k := j * LADO + i
				var fz: String = franja.call(fondo[k])
				if fz == "":
					continue
				var p := origen + Vector2(i, j) * PASO
				var s: float = fposmod(Oleaje._fase_orilla(Oleaje.costa_en(p), t0) - PI / 2.0, TAU)
				s = s - TAU if s > PI else s
				if s < 0.0 or s > 0.4:
					continue
				var v := clampf(fr[k], 0.0, 1.0)
				suma.call("w_" + fz, ww[k])
				suma.call("cubre_" + fz, 1.0 if v > 0.1 else 0.0)
				if v > 0.1:
					suma.call("blanco_" + fz, v)
					if fz != "somera":
						blanco_max = maxf(blanco_max, v)
				var t: Array = tramo.get(fz, [0, 0])
				t[0] += 1
				t[1] += 1 if v > 0.1 else 0
				tramo[fz] = t
			for fz in tramo:
				var t: Array = tramo[fz]
				if t[0] >= 5:
					suma.call("tramos_" + fz, 1.0 if t[1] > 0 else 0.0)
		for f in 41:
			await arbol.process_frame
	var med := func(clave: String) -> float:
		var a: Array = acc.get(clave, [0.0, 0])
		return a[0] / maxf(a[1], 1)
	var n := func(clave: String) -> int:
		return int((acc.get(clave, [0.0, 0]) as Array)[1])
	var det := "en la cresta, con 2-3,3 / 1-2 / 0,3-1 m de fondo: cubre %.0f / %.0f / %.0f %%, blanco %.2f / %.2f / %.2f (máx. con más de 1 m %.2f); tramos de cresta con marcas %.0f / %.0f / %.0f %% (%d / %d / %d tramos)" % [
		100.0 * med.call("cubre_honda"), 100.0 * med.call("cubre_media"), 100.0 * med.call("cubre_somera"),
		med.call("blanco_honda"), med.call("blanco_media"), med.call("blanco_somera"), blanco_max,
		100.0 * med.call("tramos_honda"), 100.0 * med.call("tramos_media"), 100.0 * med.call("tramos_somera"),
		n.call("tramos_honda"), n.call("tramos_media"), n.call("tramos_somera")]
	det += "; w medio %.2f / %.2f / %.2f" % [med.call("w_honda"), med.call("w_media"), med.call("w_somera")]
	m.mayor_que(float(n.call("cubre_honda")), 100.0, "hay crestas medidas en cada franja de fondo", det)
	# Zona ancha, con la profundidad: ya hay marcas con 2-3,3 m de fondo, pocas.
	m.mayor_que(med.call("cubre_honda"), 0.02, "las marcas empiezan ya con 2-3 m de fondo", det)
	m.menor_que(med.call("cubre_honda"), 0.25, "y allí son pocas", det)
	m.comprobar(med.call("cubre_honda") < med.call("cubre_media") and med.call("cubre_media") < med.call("cubre_somera"),
		"y hay más cuanto menos fondo", det)
	# Marcas, no una línea: lejos de la arena no tapan la cresta entera ni son blanco intenso.
	m.menor_que(med.call("cubre_media"), 0.6, "con 1-2 m de fondo, la cresta no va entera de blanco", det)
	m.menor_que(blanco_max, 0.7, "y las marcas son translúcidas, no blanco intenso", det)
	# Todas las crestas, no una sí y otra no.
	m.mayor_que(med.call("tramos_media"), 0.9, "con 1-2 m de fondo, cada cresta lleva sus marcas", det)
	m.mayor_que(med.call("tramos_somera"), 0.95, "y con menos de 1 m, todas", det)
	Viento.variacion_fuerza = rafagas
	_abrigo_restaurar(dir_antes, bamboleo)


## El tren de orilla en el punto LOCAL `p` (amplitud, k, Q, w), con la energía que le ceden los trenes;
## `cc` fuerza el cauce y `siente` el fondo que sienten los trenes (−1: los del mapa).
static func _ola_orilla(p: Vector2, costa: Vector3, cc := -1.0, siente := -1.0) -> Vector4:
	var cede := 0.0
	var ola: Vector2 = Oleaje.ola_en(p)
	if cc >= 0.0:
		ola.x = cc
	if siente >= 0.0:
		ola.y = siente
	for i in Oleaje.LARGOS.size():
		cede += (Oleaje.call("_amplitud", i, p, Oleaje.t, costa, ola) as Vector2).y
	return Oleaje.orilla(p, costa, cede)


## Primer punto, desde `desde` y en pasos de 4 m hacia `dir`, en que se pasa de agua a tierra
## (`a_tierra`) o de tierra a agua. Absoluto. `Vector2.INF` si no lo hay en 8 km.
static func _orilla(rel: Relieve, desde: Vector2, dir: Vector2, a_tierra: bool) -> Vector2:
	for k in 2000:
		var p := desde + dir * (4.0 * k)
		if (rel.altura_en(p) > 0.0) == a_tierra:
			return p
	return Vector2.INF


## Las dos playas de las pruebas de orilla, [sur, norte], absolutas: Anegada por el meridiano x = 2106,
## una isla baja de arena con playa a los dos lados (`tipos_costa.py`, 14-11-2026), la norte mirando al
## NNE y a mar abierta. Hasta el 14-11-2026 se medía en Tortola, que desde que la costa tiene tipos es
## ROCA en ese meridiano: agua honda al pie, sin rompiente de playa que medir.
const ANEGADA := Vector2(2106.0, -3240.0)   # en tierra, entre las dos playas


static func _playas(rel: Relieve) -> Array:
	var norte := _orilla(rel, ANEGADA, Vector2(0, -1), false)
	var sur := _orilla(rel, ANEGADA, Vector2(0, 1), false)
	return [sur, norte]


## Mar pico a pico en un cuadro de 64 m centrado en `p` (local), en el instante `reloj`.
static func _pico_a_pico(p: Vector2, reloj: float) -> float:
	var lo := INF
	var hi := -INF
	for ix in range(-32, 33, 2):
		for iz in range(-32, 33, 2):
			var y: float = Oleaje.desplazamiento(p + Vector2(ix, iz), reloj).y
			lo = minf(lo, y)
			hi = maxf(hi, y)
	return hi - lo


static func _abrigo_restaurar(dir_antes: Vector3, bamboleo: float) -> void:
	Oleaje.set("abrigo_fijo", false)
	Viento.direccion_base = dir_antes
	Viento.bamboleo_dir = bamboleo
	Oleaje.asentar()


## Que la espuma de las crestas cubra la parte del mar que el viento rompe, y no más.
##
## **Monahan y O'Muircheartaigh (1980)** midieron la fracción de mar cubierta de borreguillos
## contra el viento: `3,84·10⁻⁶ · U^3,41`, U en m/s. A 16 m/s es un 4,9 %; en calma, nada. Es lo
## que separa una espuma que sale donde rompe la ola de una que pinta las crestas de blanco por
## estar altas. Se mira en MUCHOS puntos (512, sobre 300 m) porque un 5 % con 64 son tres.
##
## **Y no todo es borreguillo vivo** (13-11-2026). La cobertura de Monahan cuenta juntas las dos
## espumas que se ven en una foto aérea: la de la ola que ROMPE (fase A: blanca, opaca, en la
## cresta, dura un par de segundos) y la que QUEDA detrás (fase B: jirones finos y translúcidos que
## se deshacen en unos segundos). La fase A es del orden de una décima parte del total (Monahan y
## Woolf, 1989). Antes se pintaba toda la cobertura de un blanco fuerte, y el usuario la vio
## excesiva y poco real: con brisa, el 1 % del mar en manchas opacas.
##
## Por eso se miden dos cosas, con umbrales sobre lo que tapa la espuma (0 a 1):
## - el ÁREA con espuma (más de 0,1): toda la cobertura de Monahan, las dos fases;
## - la espuma VIVA (más de 0,7): solo la fase A, entre un 5 % y un 20 % de esa cobertura.
##   Antes del cambio era el 33 % con el viento de la partida, y el área 2,9 veces Monahan.
static func _espuma(m: MarcoPruebas, arbol: SceneTree) -> void:
	var fracciones := {}
	# Sin ráfagas: `asentar()` toma la fuerza del instante, y con ellas la mar de "viento 1" salía
	# de 9 a 11 m/s según la tirada.
	var rafagas: float = Viento.variacion_fuerza
	Viento.variacion_fuerza = 0.0
	# Y en mar ABIERTA: Monahan midió mar abierta, y en la batería entera el cuadro de 300 m caía junto
	# a tierra, donde el abrigo baja la mar y con ella la espuma (salía el 0,09 % en vez del 0,9 %).
	Oleaje.set("abrigo_activo", false)
	for f in [0.15, 1.0, 1.8]:
		Viento.fuerza_base = f
		await arbol.process_frame
		await arbol.process_frame
		Oleaje.asentar()
		await arbol.process_frame
		# El viento que levanta la mar que se VE (Pierson-Moskowitz, `Hs = 0,21·U²/g`), no el
		# nominal: esta mar está a propósito por debajo de su viento, y con el nominal la espuma
		# salía exagerada (5 % con brisa, 48 % con mar dura).
		var u: float = sqrt(Oleaje.altura * 9.81 / 0.21)
		var monahan := 3.84e-6 * pow(u, 3.41)
		var blanco := 0.0
		var con_espuma := 0
		var vivos := 0
		var total := 0
		# 512 × 512 puntos sobre 300 m: la espuma viva es un 0,1 % del mar, y con mil puntos eran
		# uno o dos — la cifra daba saltos de una tirada a otra.
		var esp: PackedFloat32Array = await UtilesPruebas.rejilla_del_shader(arbol, 512,
			Vector2(-150.0, -150.0), 300.0 / 512.0, 8)
		for v in esp:
			total += 1
			blanco += clampf(v, 0.0, 1.0)
			if v > 0.1:
				con_espuma += 1
			if v > 0.7:
				vivos += 1
		var fr := float(con_espuma) / maxf(total, 1)
		var viva := float(vivos) / maxf(total, 1)
		fracciones[f] = fr
		var detalle := "%.2f %% con espuma, %.2f %% viva, blanco medio %.2f %%; Monahan %.2f %% a %.1f m/s" % [
			100.0 * fr, 100.0 * viva, 100.0 * blanco / maxf(total, 1), 100.0 * monahan, u]
		if f < 0.5:
			m.menor_que(fr, 0.005, "en calma no hay espuma", detalle)
		else:
			m.mayor_que(fr / monahan, 0.5, "con viento %.2f la espuma cubre lo que rompe" % f, detalle)
			m.menor_que(fr / monahan, 2.0, "y no más", detalle)
			m.mayor_que(viva / monahan, 0.05, "con viento %.2f hay borreguillos vivos" % f, detalle)
			m.menor_que(viva / monahan, 0.2,"pero son pocos: el resto es espuma vieja y tenue", detalle)
	m.mayor_que(float(fracciones[1.8]), float(fracciones[1.0]),
		"más viento, más espuma", "%.1f %% contra %.1f %%" % [100.0 * fracciones[1.8], 100.0 * fracciones[1.0]])
	Viento.variacion_fuerza = rafagas
	Oleaje.set("abrigo_activo", true)
	Viento.fuerza_base = 1.0
	await arbol.process_frame
	Oleaje.asentar()


## La estela con la forma del barco: lo que deja un casco, no una piedra.
##
## Se monta un rastro SINTÉTICO —un casco de 10 m de flotación y 2,4 de manga que ha navegado
## 10 s en línea recta hacia +X a 4,5 m/s— y se lee lo que dibuja el shader del agua con el
## mismo `Estela.aplicar()` que usa el juego. Así se mide la forma sin navegar, y el número no
## depende de la mar ni del rumbo que haya quedado del paquete anterior.
##
## Lo que había eran anillos que se abrían a 1,6 m/s desde cada posición del barco: no sabían
## hacia dónde iba ni lo ancho que era.
static func _estela(m: MarcoPruebas, arbol: SceneTree) -> void:
	var manga := 2.4
	var eslora := 10.0
	var vel := 4.5
	var anchos := PackedFloat32Array()
	for k in 32:
		# Medio ancho que se cierra en las puntas, como un casco.
		var u := float(k) / 31.0 * 2.0 - 1.0
		anchos.append(manga * 0.5 * sqrt(maxf(1.0 - pow(absf(u), 3.0), 0.0)))
	var est := Estela.new()
	est.fijar_casco(anchos, -eslora * 0.5, eslora * 0.5)
	est.recta(Vector2.ZERO, Vector2(1, 0), vel, 10.0)
	# La proa está en x = +5 y la popa en x = −5.

	# --- 1. Tras la popa, una banda de agua revuelta del ancho del CASCO. Se mide el perfil de
	# espuma a través del rastro, promediado a lo largo de 4 m (la espuma es encaje y un corte
	# solo cae en un hueco), y su anchura a media altura.
	var ys := PackedFloat32Array()
	for i in 64:
		ys.append(-6.0 + 12.0 * float(i) / 63.0)
	var perfil := PackedFloat32Array()
	perfil.resize(ys.size())
	perfil.fill(0.0)
	var cortes := [-13.0, -13.5, -14.0, -14.5, -15.0, -15.5, -16.0, -16.5]
	for x in cortes:
		var ps := PackedVector2Array()
		for y in ys:
			ps.append(Vector2(x, y))
		var esp: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, ps, 9, 0.0, 0.01, est)
		for i in ys.size():
			perfil[i] += esp[i] / cortes.size()
	var pico := 0.0
	for v in perfil:
		pico = maxf(pico, v)
	var ancho_banda := 0.0
	if pico > 0.02:
		var dentro := 0
		for v in perfil:
			if v > pico * 0.5:
				dentro += 1
		ancho_banda = float(dentro) * 12.0 / 63.0
	m.mayor_que(ancho_banda / manga, 0.7, "tras la popa la estela es tan ancha como el casco",
		"%.2f m de banda con %.2f m de manga, espuma %.2f" % [ancho_banda, manga, pico])
	m.menor_que(ancho_banda / manga, 1.8, "y no mucho más",
		"%.2f m de banda con %.2f m de manga" % [ancho_banda, manga])

	# --- 2. Los brazos de Kelvin, a 19,47° del rumbo desde la PROA. Corte a corte por detrás de
	# la proa, a qué distancia del rastro está la ola más alta, y el ángulo con SU distancia a la
	# proa. Juntar los cortes y tomar un máximo común daba 16,9° con la estela bien hecha: la ola
	# se apaga con la distancia y el máximo caía siempre en el corte más cercano a la proa.
	var ys_k := PackedFloat32Array()
	for i in 64:
		ys_k.append(2.0 + 18.0 * float(i) / 63.0)
	var angulos: Array[float] = []
	var mejor_h := 0.0
	for dx in 12:
		var s_b := 26.0 + float(dx) * 0.8
		var ps := PackedVector2Array()
		for y in ys_k:
			ps.append(Vector2(5.0 - s_b, y))
		var h: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, ps, 10, 0.0, 0.01, est)
		var pico_h := 0.0
		var pico_y := 0.0
		for i in ys_k.size():
			if absf(h[i]) > pico_h:
				pico_h = absf(h[i])
				pico_y = ys_k[i]
		mejor_h = maxf(mejor_h, pico_h)
		# Un corte que cae en el nodo de la onda no tiene ola que medir.
		if pico_h > 0.005:
			angulos.append(rad_to_deg(atan2(pico_y, s_b)))
	angulos.sort()
	var angulo: float = angulos[angulos.size() / 2] if not angulos.is_empty() else 0.0
	m.mayor_que(mejor_h, 0.01, "la estela levanta olas de Kelvin", "%.3f m" % mejor_h)
	m.casi(angulo, 19.47, 2.0, "y abren a 19,47° desde la proa",
		"mediana de %d cortes entre 26 y 35 m tras la proa" % angulos.size())

	# --- 3. Nada por delante de la proa.
	var delante := PackedVector2Array()
	for i in 32:
		delante.append(Vector2(8.0 + float(i % 4), -3.0 + 6.0 * float(i / 4) / 7.0))
	var esp_d: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, delante, 9, 0.0, 0.01, est)
	var h_d: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, delante, 10, 0.0, 0.01, est)
	var peor_d := 0.0
	var peor_hd := 0.0
	for i in delante.size():
		peor_d = maxf(peor_d, esp_d[i])
		peor_hd = maxf(peor_hd, absf(h_d[i]))
	m.menor_que(peor_d, 0.05, "por delante de la proa no hay espuma", "%.3f" % peor_d)
	m.menor_que(peor_hd, 0.002, "ni ola", "%.4f m" % peor_hd)

	# --- 4. Espuma pegada al costado, más en la proa, y no a tres metros de él.
	var costado := PackedVector2Array()
	var lejos := PackedVector2Array()
	for i in 16:
		var x := 2.0 + 2.0 * float(i) / 15.0
		var hw: float = manga * 0.5 * sqrt(maxf(1.0 - pow(absf(x / 5.0), 3.0), 0.0))
		costado.append(Vector2(x, hw + 0.15))
		costado.append(Vector2(x, -hw - 0.15))
		lejos.append(Vector2(-1.0 + float(i) * 0.2, hw + 3.0))
		lejos.append(Vector2(-1.0 + float(i) * 0.2, -hw - 3.0))
	var esp_c: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, costado, 9, 0.0, 0.01, est)
	var esp_l: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, lejos, 9, 0.0, 0.01, est)
	var media_c := 0.0
	var peor_l := 0.0
	for i in costado.size():
		media_c += esp_c[i] / costado.size()
		peor_l = maxf(peor_l, esp_l[i])
	m.mayor_que(media_c, 0.2, "la proa aparta el agua con espuma junto al costado",
		"%.2f de media a 15 cm del forro" % media_c)
	m.menor_que(peor_l, 0.05, "y no a tres metros del costado", "%.3f" % peor_l)

	# --- 4b. La estela empieza con la POPA del casco, no detrás del timón: a 20 cm del forro, en
	# el cuarto de popa, el agua ya sale revuelta.
	var aleta := PackedVector2Array()
	for i in 16:
		var x := -2.5 - 2.4 * float(i) / 15.0
		var hw: float = manga * 0.5 * sqrt(maxf(1.0 - pow(absf(x / 5.0), 3.0), 0.0))
		aleta.append(Vector2(x, hw + 0.2))
		aleta.append(Vector2(x, -hw - 0.2))
	var esp_a: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, aleta, 9, 0.0, 0.01, est)
	var media_a := 0.0
	for v in esp_a:
		media_a += v / esp_a.size()
	m.mayor_que(media_a, 0.35, "la estela nace en el cuarto de popa, pegada al casco",
		"%.2f de media a 20 cm del forro" % media_a)

	# --- 4c. Y se ACABA donde se acaba el rastro. Medía la distancia al tramo más cercano como
	# distancia de lado, y pasado el final eso sigue siendo cero a lo largo de la prolongación
	# del último tramo: la banda seguía en línea recta más allá de donde el barco había pasado, y
	# al envejecer la curva de un giro lo que quedaba era esa recta — "se endereza", dijo el
	# usuario. 10 s a 4,5 m/s: la popa ha pasado hasta x = −50.
	var mas_alla := PackedVector2Array()
	for i in 32:
		mas_alla.append(Vector2(-58.0 - float(i % 8) * 4.0, -1.0 + float(i / 8) * 0.6))
	var esp_m: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, mas_alla, 9, 0.0, 0.01, est)
	var h_m: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, mas_alla, 10, 0.0, 0.01, est)
	var peor_m := 0.0
	var peor_hm := 0.0
	for i in mas_alla.size():
		peor_m = maxf(peor_m, esp_m[i])
		peor_hm = maxf(peor_hm, absf(h_m[i]))
	m.menor_que(peor_m, 0.02, "más allá del final del rastro no hay banda", "%.3f" % peor_m)
	m.menor_que(peor_hm, 0.002, "ni ola", "%.4f m" % peor_hm)

	# --- 5. Parado no deja estela.
	est.recta(Vector2.ZERO, Vector2(1, 0), 0.0, 10.0)
	var rejilla := PackedVector2Array()
	for i in 64:
		rejilla.append(Vector2(-20.0 + float(i % 8) * 4.0, -6.0 + float(i / 8) * 1.7))
	var esp_p: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, rejilla, 9, 0.0, 0.01, est)
	var peor_p := 0.0
	for v in esp_p:
		peor_p = maxf(peor_p, v)
	m.menor_que(peor_p, 0.02, "un barco parado no deja estela", "%.3f" % peor_p)

	# --- 6. La espuma de la estela tiene el MISMO dibujo de burbujas que la del mar (14-11-2026, el
	# usuario: "la espuma del barco sigue como antes"). Llevaba su propio encaje de venas de ruido. Se
	# compara, punto a punto dentro de la banda de popa, la espuma de la estela con la textura de burbujas
	# (`Oleaje.ESPUMA_TEX`) leída en el mismo sitio del mundo: si la usa, se parecen.
	est.recta(Vector2.ZERO, Vector2(1, 0), vel, 10.0)
	var img: Image = Oleaje.ESPUMA_TEX.get_image()
	if img.is_compressed():
		img.decompress()
	var o := arbol.root.get_node_or_null("Origen")
	var ox: float = fposmod(o.x if o != null else 0.0, 700.0)
	var oz: float = fposmod(o.z if o != null else 0.0, 700.0)
	var banda := PackedVector2Array()
	for i in 64:
		banda.append(Vector2(-13.0 - float(i % 8) * 0.37, -0.9 + float(i / 8) * 0.26))
	var esp_b: PackedFloat32Array = await UtilesPruebas.oleaje_del_shader(arbol, banda, 9, 0.0, 0.01, est)
	var tex := PackedFloat32Array()
	for q in banda:
		var u := fposmod((q.x + ox) / 7.0, 1.0)
		var v := fposmod((q.y + oz) / 7.0, 1.0)
		tex.append(img.get_pixel(int(u * img.get_width()) % img.get_width(),
			int(v * img.get_height()) % img.get_height()).r)
	m.mayor_que(_correlacion(esp_b, tex), 0.5, "la espuma de la estela tiene el dibujo de burbujas del mar",
		"correlación con la textura de espuma: %.2f" % _correlacion(esp_b, tex))


## Correlación de Pearson entre dos series del mismo largo.
static func _correlacion(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var n := mini(a.size(), b.size())
	var ma := 0.0
	var mb := 0.0
	for i in n:
		ma += a[i]
		mb += b[i]
	ma /= maxf(n, 1)
	mb /= maxf(n, 1)
	var sab := 0.0
	var saa := 0.0
	var sbb := 0.0
	for i in n:
		sab += (a[i] - ma) * (b[i] - mb)
		saa += (a[i] - ma) * (a[i] - ma)
		sbb += (b[i] - mb) * (b[i] - mb)
	return sab / maxf(sqrt(saa * sbb), 1e-9)


## Que el recorte del agua tape el mar por donde se ve —las escotillas— y no pueda asomar por
## fuera del casco.
##
## **Se comprueba la GEOMETRÍA, no la foto, y es una decisión.** El recorte lo hace el shader
## descartando fragmentos, y desde GDScript no se puede preguntar si un fragmento se descartó: hay
## que fotografiar. Se intentó, y fotografiar dentro de la batería salió mal dos veces —contando
## píxeles azules la cifra bailaba entre 2 y 30 % según la ola y la luz, y comparar la misma vista
## con el recorte y sin él obliga a congelar el tiempo, lo que colgó la batería entera. Lo que se
## mira aquí es lo que de verdad se rompe. Mirarlo de verdad es cosa de `tools/por_la_rejilla.tscn`
## (medido en temporal: 16-18 % de mar a la vista sin recorte contra 0,9-2,7 % con él, y ese resto
## es el herraje de la propia rejilla).
static func _recorte_del_agua(m: MarcoPruebas, arbol: SceneTree) -> void:
	var b := UtilesPruebas.barco(arbol)
	if b == null:
		return
	var caja: Array = b.call("caja_recorte")
	if not m.comprobar(caja.size() == 2, "el barco saca del modelo la caja con que recorta el agua"):
		return
	var lo: Vector3 = caja[0]
	var hi: Vector3 = caja[1]

	# Que se quede DENTRO del casco es lo que impide que asome por el costado, y no hay margen que
	# vigilar: la caja y el casco están los dos en ejes del barco, así que giran juntos y lo que
	# está dentro lo está en cualquier pose. Antes el recorte tomaba su planta del casco y
	# cualquier escora lo sacaba por el forro.
	var manga_casco := 0.0
	for w in (b.call("perfil_de_flotacion") as PackedFloat32Array):
		manga_casco = maxf(manga_casco, w)
	# Se compara contra el casco EN LA FLOTACIÓN, que es donde más estrecho es de todo lo que la
	# caja abarca: la caja va de 0,65 a 1,64 y ahí arriba el casco se abre hasta 1,9 de semimanga.
	# Y no se pide margen de sobra —salen 0,25 m por banda— porque no hay nada que se desplace: lo
	# que está dentro del casco en ejes del barco lo está en cualquier pose.
	m.menor_que(maxf(absf(lo.x), absf(hi.x)), manga_casco,
		"la caja del recorte se queda dentro del casco",
		"%.2f m de semimanga contra %.2f del casco en la flotación"
			% [maxf(absf(lo.x), absf(hi.x)), manga_casco])

	# Que la caja ABARQUE la lámina es lo que hace que el agua que entra se borre. Antes aquí se
	# pedía que el suelo de la bodega quedara por ENCIMA del agua, y eso dejó de ser cierto al
	# subir el calado a 0,70 — ni tenía que serlo: una bodega por debajo de la flotación es lo
	# normal en un barco, y el recorte es justo lo que hace las veces de forro estanco.
	#
	# Y el techo importa igual: por encima de él no se recorta, que es lo que evita dejar un
	# agujero de agua bajo un casco levantado sobre una ola.
	var lamina: float = Oleaje.nivel - float(b.get("altura_flotacion"))
	m.comprobar(lamina > lo.y and lamina < hi.y,
		"y la caja abarca la lámina, que es el agua que hay que borrar",
		"lámina en %.2f, caja de %.2f a %.2f" % [lamina, lo.y, hi.y])

	# Y que cubra todas las escotillas, que es por donde se ve el agua.
	var al_barco := b.global_transform.affine_inverse()
	var dentro := 0
	var escotillas := b.find_children("escotilla_*", "MeshInstance3D", true, false)
	for n in escotillas:
		var mi := n as MeshInstance3D
		var p: Vector3 = al_barco * (mi.global_transform * mi.mesh.get_aabb().get_center())
		if p.x > lo.x and p.x < hi.x and p.z > lo.z and p.z < hi.z:
			dentro += 1
	m.comprobar(not escotillas.is_empty() and dentro == escotillas.size(),
		"y aun así llega a todas las escotillas",
		"%d de %d" % [dentro, escotillas.size()])


## La curvatura: lo lejano se hunde, y se hunde IGUAL que el agua sobre la que flota.
##
## El agua se curva en `agua.gdshader` y el barco en `Barco._altura_de_flotacion()`. Son dos
## sitios otra vez, como el oleaje, y con la misma consecuencia si divergen: un barco lejano
## flotando por encima o por debajo de su propio mar, sin que nada avise.
static func _horizonte(m: MarcoPruebas, arbol: SceneTree) -> void:
	# Un barco APARTE, no el del jugador: al del jugador lo persigue la cámara y su distancia
	# nunca crece, que es justo lo que hay que medir aquí.
	var b := (load("res://scenes/barcos/balandra.tscn") as PackedScene).instantiate() as Node3D
	arbol.current_scene.add_child(b)
	b.set("anclado", true)
	for c in b.find_children("*", "Camera3D", true, false):
		c.queue_free()
	for i in 180:
		await arbol.process_frame

	var ojo := arbol.root.get_camera_3d()
	if ojo == null:
		b.queue_free()
		return
	var alto: float = b.get("_alto")
	m.mayor_que(alto, 5.0, "el barco sabe lo que mide de alto", "%.2f m" % alto)

	for d in [2000.0, 20000.0]:
		b.global_position = Vector3(ojo.global_position.x + d, 0, ojo.global_position.z)
		# El reloj del bamboleo a cero: sus 15 cm tapan la curvatura a las distancias cortas.
		b.set("time", 0.0)
		await arbol.physics_frame
		await arbol.physics_frame
		# Contra la altura que la OLA le pide, no contra `altura_flotacion`: desde la fase 2 el
		# casco sube y baja con el mar, así que restar el valor de reposo mide la ola además de
		# la curvatura. `_y_mar` es justo lo que flotaría sin curvatura.
		var caida: float = float(b.get("_y_mar")) - b.global_position.y
		m.casi(caida, Horizonte.caida(d), 0.02,
			"a %.0f m el barco se hunde lo que dice la curvatura" % d)
	# A 20 km la caída es de 31 m sobre un barco de 10: no queda nada que dibujar.
	m.comprobar(not b.visible, "y desaparece cuando ni el tope asoma")
	b.queue_free()
	await arbol.process_frame


## Dónde está la cresta más alta a lo largo de `dir`, en metros desde `centro`.
static func _cresta(centro: Vector2, dir: Vector2) -> float:
	var mejor := 0.0
	var mejor_h := -INF
	for i in range(-280, 281):
		var s := float(i) * 0.05
		var h: float = Oleaje.desplazamiento(centro + dir * s).y
		if h > mejor_h:
			mejor_h = h
			mejor = s
	return mejor


## Velocidad hacia tierra de las crestas entre `desde` y `hasta` metros de la orilla (`orilla` local,
## `mar` mar adentro), por correlación del perfil de alturas entre `t0` y `t0 + 0,4 s`. En m/s.
static func _velocidad_cresta(orilla: Vector2, mar: Vector2, desde: float, hasta: float, t0: float) -> float:
	const PASO := 0.1
	const DT := 0.4
	var n := int((hasta - desde) / PASO)
	var margen := 40   # 4 m de búsqueda a cada lado
	var a := PackedFloat32Array()
	var b := PackedFloat32Array()
	for k in range(-margen, n + margen):
		var p := orilla + mar * (desde + k * PASO)
		a.append(Oleaje.desplazamiento(p, t0).y)
		b.append(Oleaje.desplazamiento(p, t0 + DT).y)
	# b(s) = a(s + δ): lo que estaba δ más mar adentro está ahora aquí.
	var mejor := INF
	var delta := 0.0
	for d in range(-margen, margen + 1):
		var e := 0.0
		for k in range(margen, margen + n):
			var x: float = b[k] - a[k + d]
			e += x * x
		if e < mejor:
			mejor = e
			delta = d * PASO
	return delta / DT
