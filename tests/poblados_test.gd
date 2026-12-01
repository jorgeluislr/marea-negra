class_name PobladosTest
extends RefCounted

## Paquete `poblados`: los asentamientos del mundo abierto (puertos, pueblos y fortalezas).
##
## Cada asentamiento es un DATO (`Asentamiento`, en `assets/poblados/`) y lo construye un nodo
## (`Poblado`) que pone el `GestorTierra` por distancia. Aquí se comprueba sobre lo CONSTRUIDO —las
## instancias de los `MultiMesh`, el muelle, los zócalos, la colisión—, no sobre el plan que lo
## decide: un plan bien calculado y mal montado tiene que salir en rojo.
##
## Como `mapa`, se llama a las clases nuevas por ruta y por nombre de método: si faltan, sale en rojo
## la comprobación y no cae la batería entera por un error de parseo.
##
##     godot --path . tests/pruebas.tscn -- poblados
##     godot --path . tests/pruebas.tscn -- poblados/apoyo

const CHARLOTTE := "res://assets/poblados/charlotte_amalie.tres"
## Lo enterrado que puede quedar el suelo de un edificio bajo el terreno de su planta, y lo que puede
## quedar en el aire el pie de su zócalo sobre él (m).
const ENTERRADO_MAX := 0.10
const AIRE_MAX := 0.0
## Un zócalo más alto que esto es un edificio subido en un pedestal: el sitio está mal elegido.
const ZOCALO_MAX := 2.5
## Cubierta del muelle sobre el agua en reposo (m): ni a flor de agua ni de embarcadero de ferry.
const MUELLE_MIN := 0.7
const MUELLE_MAX := 1.4
## Fondo en la cabeza del muelle (m): la balandra cala 0,70 y el mercante más.
const FONDO_MUELLE := 2.0
## Coste del poblado visto desde el mar, ms de GPU (memoria presupuesto-mundo: 200 casas de prueba
## costaban +0,1-0,2 sin sombras, el ruido es ±0,5 en medias de 150 frames).
const COSTE_MAX := 0.5
## Ningún frame en que el poblado mete una pieza puede pasar de esto (ms de reloj de pared, con el tope
## de 60 fps de las pruebas: un frame normal son 16,7).
const TIRON_MAX := 25.0


static func correr(m: MarcoPruebas, arbol: SceneTree) -> void:
	m.paquete("poblados")
	var g := arbol.get_first_node_in_group("tierra")
	if not m.comprobar(g != null and g.get("relieve") != null, "hay relieve en el mundo"):
		return
	var rel: Relieve = g.get("relieve")
	var t := 0.0
	while t < 15.0 and not rel.listo():
		await arbol.process_frame
		t += arbol.root.get_process_delta_time()
	var arch: Archipielago = g.get("archipielago")
	var a: Resource = load(CHARLOTTE) if ResourceLoader.exists(CHARLOTTE) else null
	if not m.comprobar(a != null, "Charlotte Amalie está en disco", CHARLOTTE):
		return
	if m.escenario("datos"):
		_datos(m, a, arch, g)
	if m.escenario("apoyo"):
		await _apoyo(m, arbol, g, a, arch, rel)
	if m.escenario("muelle"):
		await _muelle(m, arbol, g, a, arch, rel)
	if m.escenario("vegetacion"):
		_vegetacion(m, g, a, arch, rel)
	if m.escenario("carga"):
		await _carga(m, arbol, g, a, arch, rel)
	if m.escenario("texturas"):
		await _texturas(m, arbol, g, a, arch, rel)
	if m.escenario("ventanas"):
		_ventanas(m, a)
	if m.escenario("desde_abajo"):
		_desde_abajo(m, a)
	if m.escenario("cuatro_aguas"):
		_cuatro_aguas(m, a)
	if m.escenario("tejas"):
		_tejas(m, a)
	if m.escenario("tamano_teja"):
		_tamano_teja(m, a)
	if m.escenario("campanario"):
		_campanario(m, a)
	if m.escenario("puertas_ventanas"):
		_puertas_ventanas(m, a)
	if m.escenario("casa_hueca"):
		_casa_hueca(m, a)
	if m.escenario("textura_teja"):
		_textura_teja(m, a)
	if m.escenario("tablilla"):
		_tablilla(m)
	if m.escenario("relieve_piedra"):
		_relieve_piedra(m, a)
	if m.escenario("escaleras"):
		await _escaleras(m, arbol, g, a, arch, rel)
	if m.escenario("coste"):
		await _coste(m, arbol, g, a, arch)


## Un tejado no desaparece al mirarlo desde abajo: Godot no dibuja la cara de atrás, así que el alero
## (y todo lo que vuela: dinteles, alféizares) necesita su propia cara hacia abajo. Se mide el área de
## las caras que miran abajo frente a la planta del tejado con alero.
static func _desde_abajo(m: MarcoPruebas, a: Resource) -> void:
	var kit = a.get("kit")
	for tipo in ["casa_a", "casa_b", "casa_c", "almacen", "iglesia"]:
		var arr: Array = (kit.call("malla", tipo) as Mesh).surface_get_arrays(0)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
		var abajo := 0.0
		for t in range(0, pos.size(), 3):
			if nor[t].y < -0.5:
				abajo += (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t]).length() * 0.5
		var hu: Vector2 = kit.call("huella", tipo)
		var v_kit: float = (kit.get_script() as Script).get_script_constant_map().get("VUELO", 0.3)
		var planta := (hu.x + 2.0 * v_kit) * (hu.y + 2.0 * v_kit)
		m.mayor_que(abajo, planta * 0.95, "%s: el tejado tiene cara por debajo (m² hacia abajo)" % tipo)
		# Cornisa bajo el alero, como en la casa de referencia del usuario: cierra por debajo el vuelo,
		# del muro al borde del alero, en escalones (con el entablado inclinado solo, el usuario veía
		# los tejados abiertos por debajo, 7-11-2026).
		var a_muro: float = kit.call("dato", tipo, "pared")
		var w := hu.x * 0.5
		var f := hu.y * 0.5
		var anillo := 0.0
		var escalones := {}
		for t in range(0, pos.size(), 3):
			var cr := (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t])
			if cr.length_squared() < 1e-12 or -cr.normalized().y > -0.9:
				continue
			var cen := (pos[t] + pos[t + 1] + pos[t + 2]) / 3.0
			if cen.y < a_muro - 0.45 or cen.y > a_muro + 0.01 or (absf(cen.x) < w and absf(cen.z) < f):
				continue
			anillo += cr.length() * 0.5
			escalones[snappedf(cen.y, 0.01)] = true
		var vuelo := (hu.x + 2.0 * v_kit) * (hu.y + 2.0 * v_kit) - hu.x * hu.y
		m.mayor_que(anillo, vuelo * 0.9, "%s: la cornisa cierra el vuelo del alero (m² hacia abajo)" % tipo)
		m.mayor_que(float(escalones.size()), 2.0, "%s: la cornisa va moldurada (escalones)" % tipo)
		# Y queda POR DEBAJO de las tejas: lo más alto de la cornisa (cal o tabla, fuera del muro), a la
		# altura del fondo de las canales del alero o más abajo (el usuario, 7-11-2026).
		var k_kit: Dictionary = (kit.get_script() as Script).get_script_constant_map()
		var fondo_teja := a_muro + float(k_kit.get("TESTA_BAJO", 0.0))
		var techo_cornisa := -INF
		var capa_cornisa := CAPA_MADERA if tipo == "casa_c" else CAPA_CAL
		# Solo entre el muro y el borde del alero: en el borde arrancan, a la altura del muro, el
		# entablado (de tabla, como la cornisa de la casa de madera) y el hastial (de cal en la iglesia).
		for t in range(0, pos.size(), 3):
			if roundi(uv2[t].x) != capa_cornisa:
				continue
			for i in 3:
				var p := pos[t + i]
				var fuera := maxf(absf(p.x) - w, absf(p.z) - f)
				if fuera > 0.01 and fuera < v_kit - 0.01 and p.y < a_muro + 0.05:
					techo_cornisa = maxf(techo_cornisa, p.y)
		m.menor_que(techo_cornisa - fondo_teja, 0.002, "%s: la cornisa queda por debajo de las tejas (m)" % tipo)
	# El caballete cerrado por debajo: visto desde la calle, en la punta de la esquina se veía hueco.
	var arr_a: Array = (kit.call("malla", "casa_a") as Mesh).surface_get_arrays(0)
	var pos_a: PackedVector3Array = arr_a[Mesh.ARRAY_VERTEX]
	var uv2_a: PackedVector2Array = arr_a[Mesh.ARRAY_TEX_UV2]
	var bajo_teja := 0.0
	for t in range(0, pos_a.size(), 3):
		if roundi(uv2_a[t].x) != CAPA_TEJA:
			continue
		var cr := (pos_a[t + 1] - pos_a[t]).cross(pos_a[t + 2] - pos_a[t])
		if cr.length_squared() > 1e-12 and -cr.normalized().y < -0.5:
			bajo_teja += cr.length() * 0.5
	m.mayor_que(bajo_teja, 5.0, "casa_a: los caballetes están cerrados por debajo (m²)")


## Las casas de piedra y revoco de las Antillas danesas llevan tejado a CUATRO AGUAS (aguanta mejor el
## huracán); la de madera, el almacén y la iglesia, a dos. Por encima del arranque del tejado: sin
## hastial (cara vertical) y con teja hacia los cuatro lados.
static func _cuatro_aguas(m: MarcoPruebas, a: Resource) -> void:
	var kit = a.get("kit")
	for tipo in ["casa_a", "casa_b", "casa_c", "almacen"]:
		var arr: Array = (kit.call("malla", tipo) as Mesh).surface_get_arrays(0)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
		var arranque: float = kit.call("dato", tipo, "pared")
		var hastial := 0.0
		var lados := {}
		for t in range(0, pos.size(), 3):
			if minf(pos[t].y, minf(pos[t + 1].y, pos[t + 2].y)) < arranque - 0.01:
				continue
			var cr := (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t])
			var area := cr.length() * 0.5
			# Hastial: muro vertical por encima del arranque (la teja en relieve tiene cantos y testas de
			# caballete verticales que no lo son; y su normal de vértice va tumbada a propósito).
			if area > 1e-6 and absf(cr.normalized().y) < 0.1 and not roundi(uv2[t].x) in [CAPA_TEJA, CAPA_TABLILLA]:
				hastial += area
			elif nor[t].y > 0.1 and roundi(uv2[t].x) in [CAPA_TEJA, CAPA_TABLILLA]:
				var h := Vector2(nor[t].x, nor[t].z)
				lados["x" if absf(h.x) > absf(h.y) else "z"] = true
		var cuatro: bool = tipo == "casa_a" or tipo == "casa_b"
		# El hastial sigue el plano del muro de abajo a la cumbrera; lo que vuela es el tejado (en el
		# borde del alero, el muro asomaba 20 cm por fuera: el usuario, 7-11-2026).
		if not cuatro:
			var hu: Vector2 = kit.call("huella", tipo)
			var fuera := 0.0
			for t in range(0, pos.size(), 3):
				if (pos[t].y + pos[t + 1].y + pos[t + 2].y) / 3.0 < arranque + 0.05:
					continue
				var cr := (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t])
				if cr.length_squared() < 1e-12 or absf(cr.normalized().y) > 0.1 or roundi(uv2[t].x) in [CAPA_TEJA, CAPA_TABLILLA, 11]:
					continue
				for i in 3:
					fuera = maxf(fuera, maxf(absf(pos[t + i].x) - hu.x * 0.5, absf(pos[t + i].z) - hu.y * 0.5))
			m.menor_que(fuera, 0.01, "%s: el hastial va en el plano del muro (m por fuera)" % tipo)
		if cuatro:
			m.menor_que(hastial, 0.5, "%s: tejado a cuatro aguas, sin hastial (m² verticales)" % tipo)
			m.comprobar(lados.size() == 2, "%s: tiene faldones hacia los cuatro lados" % tipo, str(lados.keys()))
		else:
			m.mayor_que(hastial, 2.0, "%s: tejado a dos aguas, con hastiales (m² verticales)" % tipo)


## La teja árabe en RELIEVE de cerca: canales de sección de medio hexágono (buena parte del área se
## aparta del faldón plano) y el canto de cada hilada y del alero a la vista. Lo lejano (HLOD) sigue
## plano. Los faldones planos de referencia salen de las medidas del tipo.
static func _tejas(m: MarcoPruebas, a: Resource) -> void:
	var kit = a.get("kit")
	var k_kit: Dictionary = (kit.get_script() as Script).get_script_constant_map()
	for tipo in ["casa_a", "casa_b", "almacen"]:
		var arr: Array = (kit.call("malla", tipo) as Mesh).surface_get_arrays(0)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
		var hu: Vector2 = kit.call("huella", tipo)
		var alto: float = kit.call("dato", tipo, "tejado")
		var vuelo_k: float = k_kit.get("VUELO", 0.3)
		var f := hu.y * 0.5 + vuelo_k
		var w := hu.x * 0.5 + vuelo_k
		var e := minf(f, w)
		var planos := [Vector3(0, f, alto).normalized(), Vector3(0, f, -alto).normalized(),
			Vector3(alto, e, 0).normalized(), Vector3(-alto, e, 0).normalized()]
		var total := 0.0
		var apartada := 0.0
		var canto := 0.0
		for t in range(0, pos.size(), 3):
			if roundi(uv2[t].x) != CAPA_TEJA:
				continue
			var cr := (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t])
			var area := cr.length() * 0.5
			if area < 1e-6:
				continue
			# La normal geométrica hacia fuera (la de vértice está suavizada a propósito).
			var n := -cr.normalized()
			if n.y > 0.3:
				var mejor := -1.0
				for p in planos:
					mejor = maxf(mejor, n.dot(p))
				total += area
				if mejor < cos(deg_to_rad(12.0)):
					apartada += area
			else:
				# El canto mira cuesta abajo (hacia abajo en los faldones empinados); lo de debajo del
				# alero es entablado de madera, otra capa.
				canto += area
		m.mayor_que(apartada / maxf(total, 1e-6), TEJA_RELIEVE_MIN, "%s: la teja tiene relieve (parte del área fuera del faldón plano)" % tipo)
		# Canal redonda: las normales de vértice giran como en un semicírculo, hasta tumbarse en los
		# bordes de cada canal (con la media de las dos caras se veía facetada).
		var nv: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var giro_max := 0.0
		for t in range(0, pos.size(), 3):
			if roundi(uv2[t].x) != CAPA_TEJA:
				continue
			var cr := (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t])
			if cr.length_squared() < 1e-12 or -cr.normalized().y < 0.3:
				continue
			# Lo que gira la normal de un vértice a otro del mismo triángulo: en la canal redonda, ~54° en el
			# lado bajo del medio octógono elíptico; con la media de las caras planas, unos 18°.
			for i in 3:
				var cos_g := nv[t + i].dot(nv[t + (i + 1) % 3])
				giro_max = maxf(giro_max, rad_to_deg(acos(clampf(cos_g, -1.0, 1.0))))
		m.mayor_que(giro_max, 40.0, "%s: las normales de la teja redondean la canal (giro en un triángulo, °)" % tipo)
		# Triángulos de teja por m² de faldón (planta / coseno de la pendiente de los faldones largos).
		var tris_teja := 0
		for t in range(0, pos.size(), 3):
			if roundi(uv2[t].x) == CAPA_TEJA:
				tris_teja += 1
		var faldon := (2.0 * w) * (2.0 * f) / (planos[0] as Vector3).y
		m.menor_que(tris_teja / faldon, TEJA_TRIS_M2_MAX, "%s: la teja gasta pocos triángulos (por m² de faldón)" % tipo)
		# Las bocas del alero: una banda por faldón (no un cuadro por teja) a lo largo de todo el alero.
		var bandas := 0
		var area_testa := 0.0
		for t in range(0, pos.size(), 3):
			if roundi(uv2[t].x) == CAPA_TESTA:
				bandas += 1
				area_testa += (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t]).length() * 0.5
		var alero := 2.0 * (2.0 * w + 2.0 * f) if tipo != "almacen" else 2.0 * (2.0 * w)
		# (Banda de 15 cm con la teja grande; con la real, la banda escala con ella.)
		m.mayor_que(area_testa, alero * 0.15 * float(k_kit.get("TEJA_ESCALA", 1.0)), "%s: las bocas de teja recorren el alero (m²)" % tipo)
		m.menor_que(float(bandas), 120.0, "%s: una banda de bocas por alero, no un cuadro por teja (triángulos)" % tipo)
		# Nada de la teja vuela fuera de la planta del alero: en las esquinas, el caballete de la caída
		# empezaba en la misma esquina y, más ancho que la canal, sobresalía en diagonal.
		var sale := 0.0
		# Lejos de las esquinas, nada sale del alero más que el grosor de la teja (se levanta hacia fuera
		# con el faldón). En las esquinas del cuatro aguas el caballete SÍ sale: lo pidió el usuario.
		var sale_esquina := 0.0
		var bocas_min := INF
		for t in pos.size():
			if not roundi(uv2[t].x) in [CAPA_TEJA, CAPA_TESTA]:
				continue
			var dentro := (w - absf(pos[t].x)) + (f - absf(pos[t].z))
			var fuera := maxf(absf(pos[t].x) - w, absf(pos[t].z) - f)
			if dentro > 0.8:
				sale = maxf(sale, fuera)
			else:
				sale_esquina = maxf(sale_esquina, fuera)
				if roundi(uv2[t].x) == CAPA_TESTA:
					bocas_min = minf(bocas_min, dentro)
		m.menor_que(sale, 0.15, "%s: ninguna teja sale del alero más que su grosor (m)" % tipo)
		# En la esquina tampoco vuela nada: con el caballete curvado saliendo del vértice, al usuario le
		# pareció «demasiado afuera» (7-11-2026). Se admite el cuadro de su boca (transparente).
		m.menor_que(sale_esquina, 0.2, "%s: en la esquina nada vuela fuera del alero (m)" % tipo)
		# La esquina como en los tejados de verdad (manuales de Monier, Wienerberger, FRSA-TRI; el usuario
		# lo pidió el 7-11-2026 tras probar chaflán y curva): las hileras del alero y sus bocas siguen
		# RECTAS hasta el vértice, las tejas de cada faldón se cortan a inglete en la limatesa, y el
		# caballete baja por ella hasta el alero, donde arranca con una teja de punta cerrada.
		if tipo != "almacen":
			var en_curva := 0
			var teja_min := INF
			var lomo_bajo := 0
			var a_muro: float = kit.call("dato", tipo, "pared")
			for t in pos.size():
				var c := roundi(uv2[t].x)
				if not c in [CAPA_TEJA, CAPA_TESTA]:
					continue
				var dx := w - absf(pos[t].x)
				var dz := f - absf(pos[t].z)
				if c == CAPA_TESTA and dx > 0.05 and dz > 0.05 and dx < 0.4 and dz < 0.4:
					en_curva += 1
				if c == CAPA_TEJA:
					teja_min = minf(teja_min, dx + dz)
					# Por encima de la limatesa más que la teja del faldón: solo el caballete.
					var limatesa := a_muro + minf(dx, dz) * alto / e
					if dx + dz < 0.12 and pos[t].y > limatesa + 0.06:
						lomo_bajo += 1
			# Las bocas acaban con un corte en DIAGONAL (el usuario, 7-11-2026): abajo llegan al vértice y se
			# unen con las del otro alero; arriba se retiran bajo la teja de arranque (si llegan, asoman a
			# los lados de su punta; cortadas en vertical, quedaba un hueco entre las dos hileras).
			var bajo_min := INF
			var alto_min := INF
			for t in pos.size():
				if roundi(uv2[t].x) != CAPA_TESTA:
					continue
				# Cerca de una esquina, una de las dos medidas es lo que se aparta del alero (poco) y la
				# otra, lo que dista del vértice a lo largo de él.
				var d_x := w - absf(pos[t].x)
				var d_z := f - absf(pos[t].z)
				var por_alero := maxf(d_x, d_z)
				if minf(d_x, d_z) > 0.15 or por_alero > 0.6:
					continue
				if pos[t].y < a_muro:
					bajo_min = minf(bajo_min, por_alero)
				else:
					alto_min = minf(alto_min, por_alero)
			# (Abajo la banda, perpendicular al faldón, se mete ~5 cm hacia dentro.)
			m.menor_que(bajo_min, 0.06, "%s: abajo, las bocas llegan al vértice (m por el alero)" % tipo)
			m.mayor_que(alto_min, 0.2 * float(k_kit.get("TEJA_ESCALA", 1.0)), "%s: arriba, las bocas se retiran bajo la teja de arranque (m por el alero)" % tipo)
			m.comprobar(en_curva == 0, "%s: las bocas no rodean la esquina (ni curva ni chaflán)" % tipo, "%d vértices" % en_curva)
			m.menor_que(teja_min, 0.03, "%s: la teja llega a la esquina, cortada a inglete en la limatesa (m)" % tipo)
			m.mayor_que(float(lomo_bajo), 3.0, "%s: el caballete baja por la limatesa hasta el alero (vértices junto a la esquina)" % tipo)
	# Para eso, en cada faldón cabe un número entero de canales de esquina a esquina, con el centro de una
	# cobija en cada vértice (el ancho se ajusta poco a la medida del dibujo).
	if m.comprobar(kit.has_method("canales_faldon"), "el kit reparte las canales de cada faldón"):
		var peor_ajuste := 0.0
		var descentrada := 0.0
		var k_c: Dictionary = (kit.get_script() as Script).get_script_constant_map()
		var canal_dibujo: float = k_c.get("TEJA_CANAL", 0.57)
		for largo: float in [3.1, 4.2, 8.4, 8.8, 12.4, 20.4]:
			var r: Vector2 = kit.call("canales_faldon", largo)
			var n: float = largo / r.y
			descentrada = maxf(descentrada, absf(n - roundf(n)))
			descentrada = maxf(descentrada, absf(r.x - 0.5 * r.y))
			peor_ajuste = maxf(peor_ajuste, absf(r.y / canal_dibujo - 1.0))
		m.menor_que(descentrada, 0.001, "las canales caben enteras y hay una cobija centrada en cada vértice")
		# En un faldón con hastiales (dos aguas) el extremo acaba en una cobija ENTERA, no en media (el
		# usuario, 7-11-2026): la primera y la última cobija quedan justo dentro del borde.
		var eje_t: Vector2 = k_c.get("TEJA_SEMIEJE", Vector2(0.25, 0.18))
		var peor_borde := 0.0
		for largo: float in [6.4, 10.6, 20.4]:
			var r: Vector2 = kit.call("canales_faldon", largo, true)
			var primera := r.x + r.y * 0.5
			var n_c := roundi((largo - 2.0 * primera) / r.y)
			var ultima := primera + n_c * r.y
			for borde in [primera - eje_t.x, largo - ultima - eje_t.x]:
				peor_borde = maxf(peor_borde, absf(borde - 0.03))
		m.menor_que(peor_borde, 0.02, "con hastiales, el faldón acaba en cobija entera a cada lado (m)")
		# En la imagen del alero, la canal de abajo TOCA la cobija de arriba (sin hueco transparente entre
		# las dos, el usuario 7-11-2026): en la máscara, la teja es una sola pieza que va de lo alto de la
		# cobija al fondo de la canal. Se recorre a 128 px, con vuelta a lo ancho.
		var mat_t = kit.call("material")
		var pila_t = mat_t.get_shader_parameter("capas_arm") if mat_t is ShaderMaterial else null
		if m.comprobar(pila_t is Texture2DArray, "hay máscara de las bocas"):
			var img: Image = (pila_t as Texture2DArray).get_layer_data(CAPA_TESTA - 1)
			if img.is_compressed():
				img.decompress()
			img.resize(128, 128, Image.INTERPOLATE_BILINEAR)
			var lleno := func(x: int, y: int) -> bool:
				return img.get_pixel(posmod(x, 128), y).b > 0.5
			var visto := {}
			var pila: Array[Vector2i] = []
			for x in 128:
				if lleno.call(x, 1):
					pila.append(Vector2i(x, 1))
			var llega_abajo := false
			while not pila.is_empty():
				var p: Vector2i = pila.pop_back()
				if visto.has(p) or p.y < 0 or p.y > 127 or not lleno.call(p.x, p.y):
					continue
				visto[p] = true
				if p.y >= 125:
					llega_abajo = true
					break
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					pila.append(Vector2i(posmod(p.x + d.x, 128), p.y + d.y))
			m.comprobar(llega_abajo, "en las bocas, la canal de abajo toca la cobija de arriba (sin hueco)")
		m.menor_que(peor_ajuste, 0.1, "el ancho de canal se ajusta poco al del dibujo (proporción)")
	# La sección es medio OCTÓGONO inscrito en una elipse más baja que ancha (lo pidió el usuario el
	# 7-11-2026): cumbre de la canal a b, vértice de 45° sobre la elipse, y la elipse más estrecha que la
	# canal (queda hueco llano entre canales).
	var k: Dictionary = (kit.get_script() as Script).get_script_constant_map()
	var canal: float = k.get("TEJA_CANAL", 0.0)
	var eje: Vector2 = k.get("TEJA_SEMIEJE", Vector2.ZERO)
	if m.comprobar(canal > 0.0 and eje.x > 0.0, "el kit dice la canal y la elipse de la teja"):
		var c := canal * 0.5
		m.menor_que(eje.y, eje.x, "la elipse de la teja es más baja que ancha (alto, m)")
		m.menor_que(2.0 * eje.x, canal * 0.95, "la teja es más estrecha que la canal (diámetro, m)")
		m.menor_que(absf(float(kit.call("_perfil_teja", c)) - eje.y), 0.001, "la canal llega a lo alto de la elipse")
		var v45 := float(kit.call("_perfil_teja", c + eje.x * cos(PI * 0.25)))
		m.menor_que(absf(v45 - eje.y * sin(PI * 0.25)), 0.001, "el vértice de 45° está sobre la elipse (medio octógono)")
		m.menor_que(absf(float(kit.call("_perfil_teja", 0.0))), 0.001, "entre canales el faldón queda llano")
	# Las bocas del alero, PEGADAS al canto de la teja y de su misma altura: separadas 1,2 cm y con la
	# cobija dibujada 5,5 cm más alta que la teja, por el hueco de la boca se veía el cielo (el usuario,
	# 7-11-2026).
	var sep: float = k.get("TESTA_SEPARACION", 1.0)
	var lomo: float = float(k.get("TESTA_BAJO", 0.0)) + float(k.get("TESTA_ALTO", 1.0))
	m.menor_que(sep, 0.005, "las bocas van pegadas al canto de la teja (m)")
	m.menor_que(absf(lomo - eje.y), 0.02, "la cobija dibujada tiene la altura de la teja (diferencia, m)")
	# Los caballetes (cumbrera y limatesas), con la misma forma: medio octógono elíptico, más bajo que
	# ancho, y algo mayor que la canal para taparla.
	var ce: Vector2 = k.get("CABALLETE_SEMIEJE", Vector2.ZERO)
	var sec: Array = kit.call("seccion_caballete") if kit.has_method("seccion_caballete") else []
	if m.comprobar(ce.x > 0.0 and sec.size() == 5, "el caballete es medio octógono (5 vértices)", "%d vértices" % sec.size()):
		m.menor_que(ce.y, ce.x, "el caballete es más bajo que ancho (alto, m)")
		m.mayor_que(ce.x, eje.x, "el caballete es más ancho que la canal (m)")
		var fuera := 0.0
		var cen: Vector2 = (sec[0] + sec[4]) * 0.5
		for p in sec:
			var q: Vector2 = (p as Vector2) - cen
			fuera = maxf(fuera, absf(pow(q.x / ce.x, 2) + pow(q.y / ce.y, 2) - 1.0))
		m.menor_que(fuera, 0.01, "los vértices del caballete están sobre su elipse")
	# De lejos no: el HLOD sigue con el faldón plano.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	kit.call("marcador", st, "casa_a", Transform3D.IDENTITY, false)
	var lejos := st.commit().surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	m.menor_que(float(lejos.size() / 3), 60.0, "casa_a de lejos sigue plana (triángulos)")


## Medidas de los huecos de la época (m, ancho y alto): ventana de casa con contraventanas de madera
## sin cristal, tronera alta de almacén, ventanal de iglesia y puerta (de casa a portón de almacén).
const MEDIDAS_HUECO := {
	"ventana": [Vector2(0.75, 1.05), Vector2(1.2, 1.6)], "tronera": [Vector2(0.5, 0.8), Vector2(0.5, 0.8)],
	"ventanal": [Vector2(1.2, 1.8), Vector2(2.4, 3.6)], "puerta": [Vector2(1.0, 2.8), Vector2(2.0, 3.8)],
	"arco": [Vector2(2.0, 3.2), Vector2(2.6, 3.6)],
}
## Lo que se aparta del muro cada parte del hueco (m): el marco sobresale; la hoja, a ras de él.
const SALIENTE_MARCO := Vector2(0.03, 0.2)
const SALIENTE_HOJA := Vector2(0.005, 0.12)


## Ventanas y puertas de la época como piezas: cada hueco (`KitPoblado.huecos`) con sus medidas, dentro
## de su muro, sin pisarse con otro ni con su hoja abierta, y DIBUJADO en la malla: hoja (o vidrio) en
## el hueco y marco que sobresale alrededor. Las contraventanas, unas abiertas y otras cerradas.
static func _ventanas(m: MarcoPruebas, a: Resource) -> void:
	var kit = a.get("kit")
	if not m.comprobar(kit != null and kit.has_method("huecos"), "el kit da los huecos de cada edificio"):
		return
	var abiertas := 0
	var con_hoja := 0
	for tipo in ["casa_a", "casa_b", "casa_c", "almacen", "iglesia", "fuerte", "torre"]:
		var hs: Array = kit.call("huecos", tipo)
		var puertas := hs.filter(func(h): return h["clase"] == "puerta").size()
		m.comprobar(puertas >= 1, "%s: tiene puerta" % tipo, "%d huecos, %d puertas" % [hs.size(), puertas])
		# El bajo de las casas de dos plantas (tienda o almacén) también se abre a la calle.
		if tipo == "casa_a" or tipo == "casa_b":
			var bajo := hs.filter(func(h): return h["clase"] != "puerta" and (h["centro"] as Vector3).y < 1.5).size()
			m.mayor_que(float(bajo), 3.0, "%s: el bajo tiene huecos además de la puerta" % tipo)
		# La casa grande tiene soportal: tres arcos en la fachada principal (+z).
		if tipo == "casa_b":
			var arcos := hs.filter(func(h): return h["clase"] == "arco" and (h["n"] as Vector3).z > 0.5).size()
			m.comprobar(arcos == 3, "casa_b: soportal de tres arcos en la fachada", "%d arcos" % arcos)
		var malos := []
		for h in hs:
			var med: Array = MEDIDAS_HUECO.get(h["clase"], [Vector2.ZERO, Vector2.ZERO])
			var an: float = h["ancho"]
			var al: float = h["alto"]
			if an < med[0].x or an > med[0].y or al < med[1].x or al > med[1].y:
				malos.append("%s %.2f×%.2f" % [h["clase"], an, al])
		m.comprobar(malos.is_empty(), "%s: los huecos tienen medidas de la época" % tipo, ", ".join(malos))
		# Dentro del muro y sin pisarse: lo que ocupa cada hueco a lo largo del muro es su ancho, el marco
		# y, si está abierta, una hoja a cada lado.
		var fuera := []
		var pisados := []
		for i in hs.size():
			var h: Dictionary = hs[i]
			var e: float = _extension(h)
			var u: float = _u(h, h["centro"])
			if absf(u) + e > float(h["medio_muro"]) - 0.1 or (h["centro"] as Vector3).y < -0.01 \
					or (h["centro"] as Vector3).y + float(h["alto"]) > float(h["alto_muro"]) - 0.2:
				fuera.append("%s en u %.2f" % [h["clase"], u])
			for j in range(i + 1, hs.size()):
				var o: Dictionary = hs[j]
				if (o["n"] as Vector3).dot(h["n"]) < 0.99 or absf((o["centro"] - h["centro"]).dot(h["n"])) > 0.05:
					continue
				var y0: float = maxf((h["centro"] as Vector3).y, (o["centro"] as Vector3).y)
				var y1: float = minf((h["centro"] as Vector3).y + h["alto"], (o["centro"] as Vector3).y + o["alto"])
				if y1 > y0 and absf(_u(h, o["centro"]) - u) < e + _extension(o):
					pisados.append("%s/%s" % [h["clase"], o["clase"]])
		m.comprobar(fuera.is_empty(), "%s: los huecos (con sus hojas abiertas) caben en su muro" % tipo, ", ".join(fuera))
		m.comprobar(pisados.is_empty(), "%s: ningún hueco pisa a otro" % tipo, ", ".join(pisados))
		# Dibujado: en cada hueco una cara a ras del muro (hoja o vidrio) y un marco que sobresale.
		var arr: Array = (kit.call("malla", tipo) as Mesh).surface_get_arrays(0)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var sin_hoja := []
		var sin_marco := []
		for h in hs:
			# Los arcos del soportal son huecos DE VERDAD (se entra al portal): ni hoja ni marco a ras (8-11-2026).
			if h["clase"] == "arco":
				continue
			var hay_hoja := false
			var hay_marco := false
			for t in range(0, pos.size(), 3):
				var c := (pos[t] + pos[t + 1] + pos[t + 2]) / 3.0
				var sal: float = (c - (h["centro"] as Vector3)).dot(h["n"])
				var u: float = _u(h, c) - _u(h, h["centro"])
				var v: float = c.y - (h["centro"] as Vector3).y
				var dentro := absf(u) < float(h["ancho"]) * 0.5 and v > 0.0 and v < float(h["alto"])
				var borde := absf(u) < float(h["ancho"]) * 0.5 + 0.25 and v > -0.25 and v < float(h["alto"]) + 0.25 and not dentro
				hay_hoja = hay_hoja or (dentro and sal > SALIENTE_HOJA.x and sal < SALIENTE_HOJA.y)
				hay_marco = hay_marco or (borde and sal > SALIENTE_MARCO.x and sal < SALIENTE_MARCO.y)
			# En la casa hueca, la ventana abierta es un hueco de verdad: no lleva nada a ras.
			if bool(h.get("real", false)) and bool(h["abierta"]):
				hay_hoja = true
			if not hay_hoja:
				sin_hoja.append(h["clase"])
			if not hay_marco:
				sin_marco.append(h["clase"])
			if h["clase"] == "ventana":
				con_hoja += 1
				abiertas += 1 if bool(h["abierta"]) else 0
		m.comprobar(sin_hoja.is_empty(), "%s: cada hueco tiene su hoja o su vidrio a ras del muro" % tipo, ", ".join(sin_hoja))
		m.comprobar(sin_marco.is_empty(), "%s: cada hueco tiene marco" % tipo, ", ".join(sin_marco))
	var parte := float(abiertas) / maxf(1.0, float(con_hoja))
	m.comprobar(parte > 0.2 and parte < 0.8, "las contraventanas: unas abiertas y otras cerradas",
		"%d de %d abiertas" % [abiertas, con_hoja])


## Coordenada a lo largo del muro del hueco `h` (eje horizontal del muro).
static func _u(h: Dictionary, p: Vector3) -> float:
	return p.dot(Vector3.UP.cross(h["n"]).normalized())


## Media extensión a lo largo del muro: medio hueco, el marco y, abierta, una hoja.
static func _extension(h: Dictionary) -> float:
	var e: float = float(h["ancho"]) * 0.5 + 0.12
	return e + float(h["ancho"]) * 0.5 if bool(h.get("abierta", false)) else e


## Capas de material de los poblados (UV2.x de cada vértice; 0 = color liso, sin textura).
## Lo oscuro de dentro de los huecos, el vidrio y los hierros: color liso.
const CAPA_LISO := 0
const CAPA_REVOCO := 1
const CAPA_PIEDRA := 2
const CAPA_TEJA := 3
const CAPA_TABLILLA := 4
const CAPA_MADERA := 5
## Las de Meshy (6-11-2026): cal de la casa blanca y de los marcos, bajo de mampostería con ladrillo,
## tablas pintadas de la casa de madera y la HOJA (contraventana o puerta entera, una por hoja).
const CAPA_CAL := 6
const CAPA_BAJO := 7
const CAPA_TABLAS := 8
const CAPA_HOJA := 9
## Veta de tablón (rough_wood) para el muelle: tablas sueltas, gruesas y con su veta a lo largo.
const CAPA_TABLON := 10
## Testas de teja en el alero: UNA banda por alero con la hilera de bocas repetida (la imagen es un
## periodo de canal), recortada por la máscara que va en el azul del ARM.
const CAPA_TESTA := 11
const CAPA_PUERTA := 12
const CAPA_PUERTA_DENTRO := 13
const CAPA_BRONCE := 14
const CAPA_INTERIOR := 15
## 11 texturas + las dos caras de la puerta (8-11-2026); el bronce y el interior no llevan textura.
const N_CAPAS := 13
## Tablón del muelle (m): ancho mínimo de cada tabla y grueso mínimo de su canto.
const TABLON_ANCHO_MIN := 0.25
const TABLON_GRUESO_MIN := 0.06
## Teja en relieve: parte de su área que se aparta más de 12° del faldón plano, y triángulos por m² de
## faldón. Cada canal es UNA tira del alero a la cumbrera (vértices abajo y arriba, lo pidió el usuario
## el 7-11-2026); el solape de las hiladas lo hacen las normales del shader. Con un escalón por hilada
## eran ~70 por m².
const TEJA_RELIEVE_MIN := 0.3
## Con la teja grande (canal de 57 cm) eran ~13 por m²; con la real (canal de 27 cm, 8-11-2026) hay el
## doble de canales y el doble de triángulos: el tope escala con la canal (15 / 0,475).
const TEJA_TRIS_M2_MAX := 32.0
## Lo que puede desviarse una arista medida en UV de la misma arista medida en el espacio (m).
const UV_TOLERANCIA := 0.002


## Texturas en mosaico (Poly Haven) sobre los edificios: cada cara lleva sus UV EN METROS, proyectadas
## en su propio plano (una arista mide lo mismo en UV que en el espacio, así la baldosa no se estira con
## el tamaño de la casa), una capa de material por superficie y tangentes para el mapa de normales. Se
## mira sobre lo MONTADO: las mallas de los MultiMesh, la obra y el muelle, y el material que las pinta.
static func _texturas(m: MarcoPruebas, arbol: SceneTree, g: Node, a: Resource, arch: Archipielago, rel: Relieve) -> void:
	var n := await _montar(arbol, g, a, arch, rel)
	if not m.comprobar(n != null, "el poblado se monta"):
		return
	var esperadas := {
		# Puertas con su textura por fuera y por dentro, e interior detrás de las ventanas (8-11-2026).
		"casa_a": [CAPA_LISO, CAPA_REVOCO, CAPA_BAJO, CAPA_CAL, CAPA_PIEDRA, CAPA_TEJA, CAPA_MADERA, CAPA_HOJA, CAPA_TESTA,
			CAPA_PUERTA, CAPA_PUERTA_DENTRO, CAPA_INTERIOR],
		"casa_b": [CAPA_LISO, CAPA_CAL, CAPA_PIEDRA, CAPA_TEJA, CAPA_MADERA, CAPA_HOJA, CAPA_TESTA, CAPA_PUERTA,
			CAPA_PUERTA_DENTRO, CAPA_INTERIOR],
		"casa_c": [CAPA_LISO, CAPA_TABLAS, CAPA_MADERA, CAPA_TABLILLA, CAPA_HOJA, CAPA_PUERTA, CAPA_PUERTA_DENTRO],
		# El almacén, de piedra, con su cornisa de cal bajo el alero.
		"almacen": [CAPA_LISO, CAPA_PIEDRA, CAPA_TEJA, CAPA_MADERA, CAPA_TESTA, CAPA_CAL, CAPA_PUERTA, CAPA_PUERTA_DENTRO,
			CAPA_INTERIOR],
		"iglesia": [CAPA_LISO, CAPA_CAL, CAPA_PIEDRA, CAPA_TEJA, CAPA_MADERA, CAPA_TESTA, CAPA_BRONCE, CAPA_PUERTA,
			CAPA_PUERTA_DENTRO],
		"fuerte": [CAPA_PIEDRA, CAPA_PUERTA, CAPA_PUERTA_DENTRO], "torre": [CAPA_PIEDRA, CAPA_PUERTA, CAPA_PUERTA_DENTRO],
	}
	var mallas := {}
	for hijo in n.find_children("Piezas_*", "MultiMeshInstance3D", true, false):
		mallas[str(hijo.name).trim_prefix("Piezas_")] = (hijo as MultiMeshInstance3D).multimesh.mesh
	for hijo in n.find_children("Obra", "MeshInstance3D", true, false):
		mallas["obra"] = (hijo as MeshInstance3D).mesh
	for hijo in n.find_children("Muelle_*", "MeshInstance3D", true, false):
		mallas["muelle"] = (hijo as MeshInstance3D).mesh
	esperadas["obra"] = [CAPA_PIEDRA]
	esperadas["muelle"] = [CAPA_TABLON]
	for tipo in esperadas:
		var malla: Mesh = mallas.get(tipo)
		if not m.comprobar(malla != null and malla.get_surface_count() > 0, "%s: está montado" % tipo):
			continue
		var arr := malla.surface_get_arrays(0)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv = arr[Mesh.ARRAY_TEX_UV]
		var uv2 = arr[Mesh.ARRAY_TEX_UV2]
		var tan = arr[Mesh.ARRAY_TANGENT]
		var idx = arr[Mesh.ARRAY_INDEX]
		if not m.comprobar(uv != null and uv2 != null and (uv as PackedVector2Array).size() == pos.size()
				and (uv2 as PackedVector2Array).size() == pos.size(), "%s: lleva UV y capa de material" % tipo):
			continue
		m.comprobar(tan != null and (tan as PackedFloat32Array).size() == pos.size() * 4,
			"%s: lleva tangentes (mapa de normales)" % tipo)
		var tris: PackedInt32Array = idx if idx != null else PackedInt32Array(range(pos.size()))
		var peor := 0.0
		var mezcladas := 0
		var capas := {}
		# La hoja no va en metros: cada una lleva la contraventana entera, UV de 0 a 1 en su cara. La teja
		# en relieve tampoco: lleva las UV del faldón plano para que las canales casen con el dibujo.
		var hoja_fuera := 0
		for t in range(0, tris.size(), 3):
			var i0 := tris[t]
			var i1 := tris[t + 1]
			var i2 := tris[t + 2]
			var c := roundi((uv2[i0] as Vector2).x)
			if c == CAPA_HOJA or c == CAPA_PUERTA or c == CAPA_PUERTA_DENTRO:
				for i in [i0, i1, i2]:
					var u: Vector2 = uv[i]
					if absf(u.x) > 1.001 or absf(u.y) > 1.001:
						hoja_fuera += 1
			elif c != CAPA_TEJA and c != CAPA_TESTA:
				for par in [[i0, i1], [i1, i2], [i2, i0]]:
					var d_uv := (uv[par[0]] as Vector2).distance_to(uv[par[1]])
					var d_es := pos[par[0]].distance_to(pos[par[1]])
					peor = maxf(peor, absf(d_uv - d_es))
			if roundi((uv2[i1] as Vector2).x) != c or roundi((uv2[i2] as Vector2).x) != c:
				mezcladas += 1
			capas[c] = true
		m.menor_que(peor, UV_TOLERANCIA, "%s: las UV están en metros y sin estirar (peor arista, m)" % tipo)
		m.comprobar(hoja_fuera == 0, "%s: cada hoja lleva la contraventana una sola vez (UV de 0 a 1)" % tipo,
			"%d vértices fuera" % hoja_fuera)
		m.comprobar(mezcladas == 0, "%s: cada triángulo es de una sola capa" % tipo, "%d mezclados" % mezcladas)
		var faltan := []
		for c in esperadas[tipo]:
			if not capas.has(c):
				faltan.append(c)
		var sobran := []
		for c in capas:
			if not (esperadas[tipo] as Array).has(c):
				sobran.append(c)
		m.comprobar(faltan.is_empty() and sobran.is_empty(), "%s: sus superficies llevan su material" % tipo,
			"capas %s, faltan %s, sobran %s" % [str(capas.keys()), str(faltan), str(sobran)])
	# El muelle, de tablones sueltos y gruesos: cada tabla es una caja con su cara de arriba (lo más alto
	# de la malla) y su canto, no una losa con una textura de tablitas.
	var mm: Mesh = mallas.get("muelle")
	if mm != null:
		var arr := mm.surface_get_arrays(0)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var y_max := -INF
		for p in pos:
			y_max = maxf(y_max, p.y)
		var arriba := 0.0
		var tapas := 0
		var canto_min := INF
		var canto_max := -INF
		for t in range(0, pos.size(), 3):
			var yt := minf(pos[t].y, minf(pos[t + 1].y, pos[t + 2].y))
			if nor[t].y > 0.95 and yt > y_max - 0.05:
				arriba += (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t]).length() * 0.5
				tapas += 1
			elif absf(nor[t].y) < 0.1 and yt > y_max - 0.2:
				for i in 3:
					canto_min = minf(canto_min, pos[t + i].y)
					canto_max = maxf(canto_max, pos[t + i].y)
		var largo_tabla: float = (a.get("kit").call("huella", "muelle") as Vector2).x
		var tablas := tapas / 2
		var ancho := arriba / maxf(1.0, tablas) / largo_tabla
		m.mayor_que(float(tablas), 20.0, "muelle: de tablones sueltos (tablas en la cubierta)")
		m.mayor_que(ancho, TABLON_ANCHO_MIN, "muelle: tablones anchos (m)")
		m.mayor_que(canto_max - canto_min, TABLON_GRUESO_MIN, "muelle: tablones gruesos, con canto (m)")
	# El material de cerca: el del kit, con tres pilas de texturas (color, normal y ARM) de una capa por
	# material (sueltas serían 27 muestreadores).
	var kit = (a.get("kit") as Resource)
	var mat = kit.call("material") if kit != null and kit.has_method("material") else null
	if m.comprobar(mat is ShaderMaterial, "el material de cerca de los poblados es un shader"):
		var faltan := []
		var sin_mips := []
		for mapa in ["color", "normal", "arm"]:
			var tex = mat.get_shader_parameter("capas_%s" % mapa)
			if not (tex is Texture2DArray) or (tex as Texture2DArray).get_layers() != N_CAPAS:
				faltan.append("capas_%s" % mapa)
			# Sin mipmaps la baldosa se vuelve ruido a 100 m y el color medio (último mip) no existe.
			elif not (tex as Texture2DArray).has_mipmaps():
				sin_mips.append("capas_%s" % mapa)
		m.comprobar(faltan.is_empty(), "el material tiene sus %d capas de color, normal y ARM" % N_CAPAS, ", ".join(faltan))
		# La testa lleva su máscara en el azul del ARM: hueco (0) bajo el arco y en la junta, teja (1) en él.
		var pila = mat.get_shader_parameter("capas_arm")
		if pila is Texture2DArray and (pila as Texture2DArray).get_layers() >= CAPA_TESTA:
			var img := (pila as Texture2DArray).get_layer_data(CAPA_TESTA - 1)
			if img.is_compressed():
				img.decompress()
			var lleno := 0
			var vacio := 0
			for j in 16:
				for i in 16:
					var b := img.get_pixel(int((i + 0.5) * img.get_width() / 16.0), int((j + 0.5) * img.get_height() / 16.0)).b
					if b > 0.7:
						lleno += 1
					elif b < 0.3:
						vacio += 1
			m.comprobar(lleno > 20 and vacio > 60, "la testa de teja lleva máscara (teja y hueco)", "%d llenos, %d vacíos de 256" % [lleno, vacio])
		m.comprobar(sin_mips.is_empty(), "las texturas tienen mipmaps", ", ".join(sin_mips))
	n.queue_free()
	await arbol.process_frame


## El dato: nación, tamaño, qué ofrece, dónde está y de qué piezas se compone.
static func _datos(m: MarcoPruebas, a: Resource, arch: Archipielago, g: Node) -> void:
	m.comprobar(str(a.get("nombre")) == "Charlotte Amalie", "se llama Charlotte Amalie", str(a.get("nombre")))
	m.comprobar(str(a.get("nacion")) == "dinamarca", "es danesa", str(a.get("nacion")))
	var serv: PackedStringArray = a.get("servicios") if a.get("servicios") != null else PackedStringArray()
	m.comprobar(serv.has("comerciar") and serv.has("reparar") and not bool(a.get("hostil")),
		"puerto neutral: comercia y repara", ", ".join(serv))
	# En su sitio real: el muelle de Charlotte Amalie, en la orilla norte de la bahía de St. Thomas.
	var real := arch.de_lat_lon(18.3393, -64.935)
	var ancla: Vector2 = a.call("ancla", arch) if a.has_method("ancla") else Vector2.INF
	m.menor_que(ancla.distance_to(real), 300.0 * arch.escala,
		"el ancla está a menos de 300 m reales de su posición histórica (m de juego)")
	var cuenta := {}
	for p in a.get("piezas") if a.get("piezas") != null else []:
		var tipo := str(p.get("tipo"))
		cuenta[tipo] = int(cuenta.get(tipo, 0)) + 1
	var casas := 0
	for k in cuenta:
		if str(k).begins_with("casa"):
			casas += int(cuenta[k])
	m.comprobar(cuenta.has("muelle") and cuenta.has("fuerte") and cuenta.has("iglesia") and cuenta.has("almacen"),
		"tiene muelle, fuerte, iglesia y almacén", str(cuenta))
	m.mayor_que(float(casas), 14.0, "tiene un caserío de pueblo (casas)")
	var lista: Array = g.get("asentamientos") if g.get("asentamientos") != null else []
	var esta := false
	for x in lista:
		esta = esta or (x != null and x.resource_path == CHARLOTTE)
	m.comprobar(esta, "el GestorTierra del mundo lo tiene en sus asentamientos")


## Monta el poblado SIN el gestor (el plan en el hilo principal y el nodo de golpe): lo que se mide
## es dónde caen las piezas, no cómo se cargan.
static func _montar(arbol: SceneTree, g: Node, a: Resource, arch: Archipielago, rel: Relieve) -> Node3D:
	var script := load("res://scripts/poblados/poblado.gd") if ResourceLoader.exists("res://scripts/poblados/poblado.gd") else null
	if script == null:
		return null
	var plan: Dictionary = script.call("planificar", a, arch, rel)
	var n: Node3D = script.new()
	n.name = "PobladoPrueba"
	g.add_child(n)
	n.call("montar", plan, true)
	await arbol.process_frame
	return n


## Cada edificio: ni enterrado ni en el aire. El suelo del edificio no queda por debajo del terreno de
## su planta (medido cada metro) y el pie de su zócalo no queda por encima de él. Además el zócalo no
## pasa de ZOCALO_MAX y toda la planta está en tierra.
static func _apoyo(m: MarcoPruebas, arbol: SceneTree, g: Node, a: Resource, arch: Archipielago, rel: Relieve) -> void:
	var n := await _montar(arbol, g, a, arch, rel)
	if not m.comprobar(n != null and n.has_method("edificios"), "el poblado se monta y enumera sus edificios"):
		if n != null:
			n.queue_free()
		return
	var ed: Array = n.call("edificios")
	m.mayor_que(float(ed.size()), 18.0, "edificios montados")
	var enterrados := 0
	var en_aire := 0
	var pedestal := 0
	var al_agua := 0
	var peor_e := ""
	var peor_a := ""
	var peor_z := ""
	var peor_w := ""
	var max_e := -INF
	var max_a := -INF
	var max_z := 0.0
	for e in ed:
		# {tipo, centro (absoluto, x z), giro (rad), huella (x z), suelo, pie} — suelo y pie en metros sobre
		# el agua en reposo, leídos de las MALLAS puestas (instancia + su AABB), no del plan.
		var hu: Vector2 = e["huella"]
		var tmin := INF
		var tmax := -INF
		var b := Basis(Vector3.UP, float(e["giro"]))
		for iz in range(0, int(hu.y) + 1):
			for ix in range(0, int(hu.x) + 1):
				var l := b * Vector3(minf(ix, hu.x) - hu.x * 0.5, 0.0, minf(iz, hu.y) - hu.y * 0.5)
				var h := rel.altura_en(Vector2(e["centro"]) + Vector2(l.x, l.z))
				tmin = minf(tmin, h)
				tmax = maxf(tmax, h)
		var ent := tmax - float(e["suelo"])
		var aire := float(e["pie"]) - tmin
		if ent > max_e:
			max_e = ent
			peor_e = "%s en %s: %.2f m" % [e["tipo"], e["centro"], ent]
		if aire > max_a:
			max_a = aire
			peor_a = "%s en %s: %.2f m" % [e["tipo"], e["centro"], aire]
		if float(e["suelo"]) - float(e["pie"]) > max_z:
			max_z = float(e["suelo"]) - float(e["pie"])
			peor_z = "%s en %s: %.2f m" % [e["tipo"], e["centro"], max_z]
		enterrados += 1 if ent > ENTERRADO_MAX else 0
		en_aire += 1 if aire > AIRE_MAX else 0
		pedestal += 1 if float(e["suelo"]) - float(e["pie"]) > ZOCALO_MAX else 0
		if tmin < 0.0:
			al_agua += 1
			peor_w = "%s en %s: %.2f m" % [e["tipo"], e["centro"], tmin]
	m.comprobar(enterrados == 0, "ningún edificio enterrado más de %.0f cm" % (ENTERRADO_MAX * 100.0),
		"%d; el peor %s" % [enterrados, peor_e])
	m.comprobar(en_aire == 0, "ningún zócalo deja aire bajo el edificio", "%d; el peor %s" % [en_aire, peor_a])
	m.comprobar(pedestal == 0, "ningún zócalo pasa de %.1f m" % ZOCALO_MAX, "%d; el más alto %s" % [pedestal, peor_z])
	m.comprobar(al_agua == 0, "todos los edificios están en tierra", "%d; %s" % [al_agua, peor_w])
	# Y los cañones de costa sobre la terraza del fuerte, no en el suelo ni en el aire.
	var canones: Array = n.call("canones") if n.has_method("canones") else []
	var mal := 0
	for c in canones:
		mal += 1 if absf(float(c["pie"]) - float(c["terraza"])) > 0.05 else 0
	m.comprobar(not canones.is_empty() and mal == 0, "los cañones de costa están sobre la terraza del fuerte",
		"%d cañones, %d fuera" % [canones.size(), mal])
	n.queue_free()


## El muelle: su cubierta a la altura del agua, sus pilotes llegan al fondo (no flota), arranca en
## tierra y en su cabeza hay fondo para un barco.
static func _muelle(m: MarcoPruebas, arbol: SceneTree, g: Node, a: Resource, arch: Archipielago, rel: Relieve) -> void:
	var n := await _montar(arbol, g, a, arch, rel)
	if not m.comprobar(n != null and n.has_method("muelles"), "el poblado se monta y enumera sus muelles"):
		if n != null:
			n.queue_free()
		return
	var ms: Array = n.call("muelles")
	if not m.comprobar(not ms.is_empty(), "hay al menos un muelle"):
		n.queue_free()
		return
	for mu in ms:
		# {cubierta (m sobre el agua), raiz y cabeza (absolutas), pilotes: [{pos, pie}]}
		m.casi(float(mu["cubierta"]), (MUELLE_MIN + MUELLE_MAX) * 0.5, (MUELLE_MAX - MUELLE_MIN) * 0.5,
			"la cubierta del muelle está a la altura del agua (m)")
		m.mayor_que(rel.altura_en(mu["raiz"]), 0.0, "el muelle arranca en tierra (m de terreno)")
		m.menor_que(rel.altura_en(mu["cabeza"]), -FONDO_MUELLE, "en la cabeza del muelle hay fondo (m)")
		var flotan := 0
		var peor := -INF
		var pilotes: Array = mu["pilotes"]
		for p in pilotes:
			var hueco := float(p["pie"]) - rel.altura_en(p["pos"])
			peor = maxf(peor, hueco)
			flotan += 1 if hueco > 0.0 else 0
		m.comprobar(pilotes.size() >= 6 and flotan == 0, "los pilotes llegan al fondo: el muelle no flota",
			"%d pilotes, %d en el aire, el peor %.2f m" % [pilotes.size(), flotan, peor])
	n.queue_free()


## Ninguna planta dentro de la planta del poblado, y sí plantas alrededor (si no, el cero no diría nada).
static func _vegetacion(m: MarcoPruebas, g: Node, a: Resource, arch: Archipielago, rel: Relieve) -> void:
	var veg: Object = g.get("vegetacion")
	if not m.comprobar(veg != null and a.has_method("planta"), "hay vegetación y el poblado tiene planta"):
		return
	var planta: PackedVector2Array = a.call("planta", arch)
	var caja := Rect2(planta[0], Vector2.ZERO)
	for p in planta:
		caja = caja.expand(p)
	var c0 := rel.celda_de(caja.position)
	var c1 := rel.celda_de(caja.end)
	var dentro := 0
	var cerca := 0
	var primera := ""
	for cz in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var c := Vector2i(cx, cz)
			var d: Dictionary = veg.call("poblar", rel, c)
			var esquina := Vector2(c.x, c.y) * rel.celda
			for q in d.get("puntos", PackedVector3Array()):
				var p := esquina + Vector2(q.x, q.z)
				if Geometry2D.is_point_in_polygon(p, planta):
					dentro += 1
					if primera == "":
						primera = str(p)
				elif caja.grow(300.0).has_point(p):
					cerca += 1
	m.comprobar(dentro == 0, "no hay vegetación dentro de la planta del poblado", "%d; la primera en %s" % [dentro, primera])
	m.mayor_que(float(cerca), 50.0, "sí hay plantas a menos de 300 m del poblado")
	# Y de lejos, la copa que pinta `tierra.gdshader` tampoco lo cubre.
	var mat: ShaderMaterial = g.get("material")
	var claros = mat.get_shader_parameter("claros") if mat != null else null
	# Algún círculo del material (x, z, radio) contiene TODA la planta. (No basta comparar el radio con la
	# media diagonal de la caja: el círculo que envuelve un polígono puede ser menor que ella.)
	var tapa := false
	var n_claros := int(mat.get_shader_parameter("n_claros")) if mat != null and mat.get_shader_parameter("n_claros") != null else 0
	if claros is PackedVector4Array or claros is Array:
		for k in mini(n_claros, claros.size()):
			var v = claros[k]
			var todos := true
			for p in planta:
				todos = todos and Vector2(v.x, v.y).distance_to(p) <= v.z + 0.01
			tapa = tapa or todos
	m.comprobar(tapa, "la copa lejana de la tierra deja un claro donde está el poblado",
		"%d claros en el material" % n_claros)


## En el juego: el gestor pone el poblado cuando el foco se acerca —primero el lejano (HLOD), las piezas
## de cerca y la colisión solo cerca— sin tirones al meterlo.
static func _carga(m: MarcoPruebas, arbol: SceneTree, g: Node, a: Resource, arch: Archipielago, rel: Relieve) -> void:
	var o := arbol.root.get_node_or_null("Origen")
	var foco := Node3D.new()
	arbol.root.add_child(foco)
	var ancla: Vector2 = a.call("ancla", arch)
	var poner := func(p: Vector2) -> void:
		var l: Vector3 = o.a_local(Vector3(p.x, 0.0, p.y))
		foco.global_position = Vector3(l.x, 2.0, l.z)
	# La salida está a ~3 km: el poblado ya está puesto al empezar. Primero lejos, hasta que se suelta; si
	# no, lo que se mediría sería nada.
	poner.call(ancla + Vector2(0.0, 9000.0))
	g.set("foco", foco)
	var t := 0.0
	while t < 10.0 and _poblado_de(arbol, a) != null:
		await arbol.process_frame
		t += arbol.root.get_process_delta_time()
	if not m.comprobar(_poblado_de(arbol, a) == null, "a 9 km el gestor suelta el poblado", "a los %.1f s" % t):
		g.set("foco", null)
		foco.queue_free()
		return
	# Justo fuera del alcance de carga, y quieto hasta que el gestor esté al día: así lo único que entra al
	# dar el último paso es el poblado y los tirones que se midan son suyos (con el salto de 9 a 5 km de
	# golpe el gestor recargaba media isla en los mismos frames).
	var alcance := float(g.get("distancia_poblado")) + float((a.call("circulo", arch) as Vector3).z)
	var centro := Vector2((a.call("circulo", arch) as Vector3).x, (a.call("circulo", arch) as Vector3).y)
	poner.call(centro + Vector2(0.0, alcance + 300.0))
	t = 0.0
	while t < 30.0 and not bool(g.call("al_dia")):
		await arbol.process_frame
		t += arbol.root.get_process_delta_time()
	for i in 30:
		await arbol.process_frame
	m.comprobar(_poblado_de(arbol, a) == null, "a 300 m del alcance de carga el poblado no está")
	# Y dentro del alcance, al sur de la bahía (mar abierto): ya se ve de lejos.
	poner.call(centro + Vector2(0.0, alcance - 300.0))
	var pob: Node3D = null
	t = 0.0
	var dts: Array[float] = []
	var u := Time.get_ticks_usec()
	var piezas_antes := 0
	var con_pieza: Array[float] = []
	while t < 20.0:
		await arbol.process_frame
		var u1 := Time.get_ticks_usec()
		var dt := (u1 - u) / 1000.0
		u = u1
		t += dt / 1000.0
		pob = _poblado_de(arbol, a)
		var piezas := int(pob.call("piezas_puestas")) if pob != null and pob.has_method("piezas_puestas") else 0
		if piezas != piezas_antes:
			con_pieza.append(dt)
		piezas_antes = piezas
		if pob != null and bool(pob.call("montado")):
			break
	if not m.comprobar(pob != null and bool(pob.call("montado")), "dentro del alcance (~6 km) el gestor pone el poblado",
			"a los %.1f s" % t):
		g.set("foco", null)
		foco.queue_free()
		return
	m.comprobar(bool(pob.call("lejano_visible")) and not bool(pob.call("tiene_colision")),
		"de lejos: se dibuja su HLOD y no tiene colisión")
	# Al muelle: entran las piezas de cerca y la colisión.
	poner.call(ancla)
	t = 0.0
	while t < 10.0 and not bool(pob.call("tiene_colision")):
		await arbol.process_frame
		var u1 := Time.get_ticks_usec()
		var dt := (u1 - u) / 1000.0
		u = u1
		t += dt / 1000.0
		var piezas := int(pob.call("piezas_puestas"))
		if piezas != piezas_antes:
			con_pieza.append(dt)
		piezas_antes = piezas
	m.comprobar(bool(pob.call("tiene_colision")), "de cerca tiene colisión", "a los %.1f s" % t)
	con_pieza.sort()
	m.comprobar(con_pieza.size() >= 3, "lo mete en varios frames", "%d frames con pieza nueva" % con_pieza.size())
	var pasos: PackedFloat32Array = pob.call("tiempos_de_montaje") if pob.has_method("tiempos_de_montaje") else PackedFloat32Array()
	var peor_paso := 0
	for k in pasos.size():
		peor_paso = k if pasos[k] > pasos[peor_paso] else peor_paso
	m.menor_que(con_pieza.back() if not con_pieza.is_empty() else INF, TIRON_MAX,
		"ningún frame que mete una pieza del poblado da un tirón (ms)",
		"pasos de montaje en el principal: %s ms; el peor, el %d" % [", ".join(Array(pasos).map(func(x): return "%.1f" % x)), peor_paso])
	# La colisión es la de las casas: un rayo desde arriba sobre el fuerte da en él, no en el terreno.
	var fuerte := Vector2.INF
	for e in pob.call("edificios"):
		if e["tipo"] == "fuerte":
			fuerte = e["centro"]
	var l: Vector3 = o.a_local(Vector3(fuerte.x, 0.0, fuerte.y))
	await arbol.physics_frame
	var esp := (foco.get_world_3d() as World3D).direct_space_state
	var r := esp.intersect_ray(PhysicsRayQueryParameters3D.create(l + Vector3(0, 60, 0), l + Vector3(0, -60, 0), 1))
	var techo := Oleaje.nivel + rel.altura_en(fuerte) + 2.0
	m.mayor_que(float(r["position"].y) if not r.is_empty() else -INF, techo,
		"un rayo sobre el fuerte choca con el fuerte (y)")
	# Lejos otra vez: se suelta la colisión.
	poner.call(ancla + Vector2(0.0, 2000.0))
	t = 0.0
	while t < 5.0 and bool(pob.call("tiene_colision")):
		await arbol.process_frame
		t += arbol.root.get_process_delta_time()
	m.comprobar(not bool(pob.call("tiene_colision")), "a 2 km suelta la colisión")
	g.set("foco", null)
	foco.queue_free()


static func _poblado_de(arbol: SceneTree, a: Resource) -> Node3D:
	for n in arbol.get_nodes_in_group("poblado"):
		if n.get("asentamiento") == a:
			return n
	return null


## Visto desde el mar, a 800 m y a 150 m: lo que cuesta dibujarlo (con y sin él, misma cámara).
static func _coste(m: MarcoPruebas, arbol: SceneTree, g: Node, a: Resource, arch: Archipielago) -> void:
	var o := arbol.root.get_node_or_null("Origen")
	var ancla: Vector2 = a.call("ancla", arch)
	var foco := Node3D.new()
	arbol.root.add_child(foco)
	var cam := Camera3D.new()
	cam.far = 25000.0
	arbol.root.add_child(cam)
	var vp := arbol.root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	for dist in [800.0, 150.0]:
		var p: Vector2 = ancla + Vector2(0.0, dist)
		var l: Vector3 = o.a_local(Vector3(p.x, 0.0, p.y))
		foco.global_position = Vector3(l.x, 2.0, l.z)
		g.set("foco", foco)
		cam.global_position = Vector3(l.x, Oleaje.nivel + 4.0, l.z)
		var mira: Vector3 = o.a_local(Vector3(ancla.x, 0.0, ancla.y))
		cam.look_at(Vector3(mira.x, Oleaje.nivel + 5.0, mira.z))
		cam.current = true
		var pob: Node3D = null
		var t := 0.0
		while t < 25.0:
			await arbol.process_frame
			t += arbol.root.get_process_delta_time()
			pob = _poblado_de(arbol, a)
			if pob != null and bool(pob.call("montado")) and (dist > 400.0 or bool(pob.call("tiene_colision"))):
				break
		if not m.comprobar(pob != null and bool(pob.call("montado")), "el poblado está puesto a %.0f m" % dist):
			break
		var con := await _gpu(arbol, vp)
		pob.visible = false
		var sin := await _gpu(arbol, vp)
		pob.visible = true
		var con2 := await _gpu(arbol, vp)
		m.menor_que((con + con2) * 0.5 - sin, COSTE_MAX,
			"visto desde el mar a %.0f m el poblado cuesta poco (ms de GPU)" % dist,
			"con %.2f / %.2f, sin %.2f" % [con, con2, sin])
	cam.queue_free()
	g.set("foco", null)
	foco.queue_free()


## Media de GPU de 150 frames tras 20 de asiento.
static func _gpu(arbol: SceneTree, vp: RID) -> float:
	for i in 20:
		await arbol.process_frame
	var s := 0.0
	for i in 150:
		await arbol.process_frame
		s += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	return s / 150.0


## La iglesia, de piedra y con campanario: la nave es de mampostería (lo pidió el usuario el 7-11-2026)
## y lo alto de la torre es un cuerpo de campanas ABIERTO por sus cuatro caras, con una campana de
## bronce dentro que se ve por los arcos.
static func _campanario(m: MarcoPruebas, a: Resource) -> void:
	var kit = a.get("kit")
	var arr: Array = (kit.call("malla", "iglesia") as Mesh).surface_get_arrays(0)
	var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var hu: Vector2 = kit.call("huella", "iglesia")
	var pared: float = kit.call("dato", "iglesia", "pared")
	var cumbre: float = pared + float(kit.call("dato", "iglesia", "tejado"))
	var torre: float = kit.call("dato", "iglesia", "torre")
	# Muros de la nave (caras verticales en el plano de los muros largos, bajo la cornisa).
	var piedra := 0.0
	var total := 0.0
	for t in range(0, pos.size(), 3):
		var c := (pos[t] + pos[t + 1] + pos[t + 2]) / 3.0
		var cr := (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t])
		if cr.length() < 1e-6 or absf(cr.normalized().x) < 0.99 or absf(absf(c.x) - hu.x * 0.5) > 0.01 or c.y > pared - 0.5:
			continue
		total += cr.length() * 0.5
		piedra += cr.length() * 0.5 if roundi(uv2[t].x) == CAPA_PIEDRA else 0.0
	m.mayor_que(piedra / maxf(total, 1e-6), 0.8, "los muros de la nave de la iglesia son de piedra (parte del área)")
	# La torre: lo que asoma por encima de la cumbrera de la nave.
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for p in pos:
		if p.y > cumbre + 0.5:
			lo = lo.min(p)
			hi = hi.max(p)
	var cx := (lo.x + hi.x) * 0.5
	var cz := (lo.z + hi.z) * 0.5
	# Cuerpo de campanas: alturas a las que los cuatro rayos horizontales (a 0,9 m del eje, fuera de la
	# campana) cruzan la torre de lado a lado sin tocar nada.
	var abierto := 0.0
	var y := cumbre
	while y < torre:
		var libres := 0
		for r in [[Vector3(lo.x - 1.0, y, cz + 0.9), Vector3.RIGHT], [Vector3(lo.x - 1.0, y, cz - 0.9), Vector3.RIGHT],
				[Vector3(cx + 0.9, y, lo.z - 1.0), Vector3.BACK], [Vector3(cx - 0.9, y, lo.z - 1.0), Vector3.BACK]]:
			var choca := false
			for t in range(0, pos.size(), 3):
				if Geometry3D.ray_intersects_triangle(r[0], r[1], pos[t], pos[t + 1], pos[t + 2]) != null:
					choca = true
					break
			libres += 0 if choca else 1
		abierto += 0.1 if libres == 4 else 0.0
		y += 0.1
	m.mayor_que(abierto, 2.0, "el campanario tiene vanos abiertos por sus cuatro caras (m de alto)")
	var bronce: Color = kit.call("color", "bronce")
	var campana := 0
	for t in range(0, pos.size(), 3):
		var c := (pos[t] + pos[t + 1] + pos[t + 2]) / 3.0
		if c.y > cumbre and c.y < torre and Vector2(c.x - cx, c.z - cz).length() < 1.0 and \
				Vector3(col[t].r, col[t].g, col[t].b).distance_to(Vector3(bronce.r, bronce.g, bronce.b)) < 0.08:
			campana += 1
	m.mayor_que(float(campana), 40.0, "hay una campana de bronce dentro del campanario (triángulos)")
	# La campana CUELGA del yugo: sus asas suben hasta él y lo tocan con todo su ancho (solo con la punta
	# de la cúpula parecía flotar: el usuario, 8-11-2026). Y es de bronce (su capa, no color liso).
	var cerca_eje := func(p: Vector3, r: float) -> bool:
		return Vector2(p.x - cx, p.z - cz).length() < r
	var bronce_top := -INF
	var n_bronce := 0
	for t in range(0, pos.size(), 3):
		if roundi(uv2[t].x) == CAPA_BRONCE:
			n_bronce += 1
			for i in 3:
				bronce_top = maxf(bronce_top, pos[t + i].y)
	m.mayor_que(float(n_bronce), 40.0, "la campana es de bronce (triángulos con su capa)")
	var yugo_bajo := INF
	for t in range(0, pos.size(), 3):
		var c := (pos[t] + pos[t + 1] + pos[t + 2]) / 3.0
		if roundi(uv2[t].x) == CAPA_MADERA and absf(c.z - cz) < 0.3 and absf(c.x - cx) < 2.0 and c.y > bronce_top - 0.5 and c.y < bronce_top + 0.6:
			for i in 3:
				yugo_bajo = minf(yugo_bajo, pos[t + i].y)
	m.menor_que(absf(yugo_bajo - bronce_top), 0.06, "las asas de la campana llegan al yugo (m de hueco o de más)")
	var ancho := 0.0
	var xs := []
	for t in range(0, pos.size(), 3):
		if roundi(uv2[t].x) != CAPA_BRONCE:
			continue
		for i in 3:
			if pos[t + i].y > yugo_bajo - 0.015 and pos[t + i].y <= yugo_bajo + 0.1:
				xs.append(pos[t + i].x)
	if not xs.is_empty():
		ancho = float(xs.max()) - float(xs.min())
	m.mayor_que(ancho, 0.15, "la campana apoya en el yugo con sus asas, no con una punta (ancho, m)")
	# El yugo no flota: cruzaba entre los muros de ±x por dentro de sus arcos, sin piedra en las puntas (el
	# usuario, 8-11-2026). Cuelga de las vigas del techo: justo encima de él hay madera que lo sostiene.
	var yugo_alto := -INF
	for t in range(0, pos.size(), 3):
		var c := (pos[t] + pos[t + 1] + pos[t + 2]) / 3.0
		if roundi(uv2[t].x) == CAPA_MADERA and absf(c.z - cz) < 0.3 and absf(c.x - cx) < 2.0 and c.y > yugo_bajo - 0.01 \
				and c.y < yugo_bajo + 0.3:
			for i in 3:
				yugo_alto = maxf(yugo_alto, pos[t + i].y)
	var apoyos := 0
	var x := -1.2
	while x <= 1.2:
		var desde := Vector3(cx + x, yugo_alto - 0.0005, cz)
		for t in range(0, pos.size(), 3):
			var ct := (pos[t] + pos[t + 1] + pos[t + 2]) / 3.0
			if absf(ct.z - cz) < 0.3 and absf(ct.x - cx) < 2.0 and ct.y < yugo_alto + 0.01:
				continue    # el propio yugo
			var hit = Geometry3D.ray_intersects_triangle(desde, Vector3.UP, pos[t], pos[t + 1], pos[t + 2])
			if hit != null and (hit as Vector3).y - desde.y < 0.002:
				apoyos += 1
				break
		x += 0.05
	m.mayor_que(float(apoyos), 2.0, "el yugo cuelga de algo: hay apoyo justo encima de él (puntos)")
	# El yugo, un tablón a lo largo de x: su veta (la v de la textura, que corre a lo largo de las tablas)
	# va a lo largo del tablón, no atravesada.
	var peor_veta := 1.0
	var caras_yugo := 0
	for t in range(0, pos.size(), 3):
		var c := (pos[t] + pos[t + 1] + pos[t + 2]) / 3.0
		if roundi(uv2[t].x) != CAPA_MADERA or absf(c.z - cz) > 0.3 or absf(c.x - cx) > 2.0 or c.y < cumbre or c.y > torre - 0.4:
			continue
		var e1 := pos[t + 1] - pos[t]
		var e2 := pos[t + 2] - pos[t]
		var nrm := e1.cross(e2)
		if nrm.length() < 1e-6 or absf(nrm.normalized().x) > 0.5:
			continue    # las testas del tablón (veta de canto)
		var dv1: float = uv[t + 1].y - uv[t].y
		var dv2: float = uv[t + 2].y - uv[t].y
		var a11 := e1.dot(e1)
		var a12 := e1.dot(e2)
		var a22 := e2.dot(e2)
		var g := (e1 * (dv1 * a22 - dv2 * a12) + e2 * (dv2 * a11 - dv1 * a12)) / (a11 * a22 - a12 * a12)
		if g.length() > 1e-6:
			peor_veta = minf(peor_veta, absf(g.normalized().x))
			caras_yugo += 1
	m.mayor_que(float(caras_yugo), 4.0, "se encuentra el yugo de la campana (caras)")
	m.mayor_que(peor_veta, 0.9, "la veta del yugo va a lo largo del tablón (coseno con su eje, el peor)")
	# Techo del campanario: mirando arriba desde dentro (junto a una esquina, fuera de la campana) lo
	# primero es un techo de tablas, no la cara de abajo de la cornisa (lisa y oscura, se leía como un
	# hueco: el usuario, 7-11-2026).
	var desde := Vector3(cx + 1.3, cumbre + 2.5, cz + 1.3)
	var cerca := INF
	var capa_techo := -1
	for t in range(0, pos.size(), 3):
		var hit = Geometry3D.ray_intersects_triangle(desde, Vector3.UP, pos[t], pos[t + 1], pos[t + 2])
		if hit != null and (hit as Vector3).y - desde.y < cerca:
			cerca = (hit as Vector3).y - desde.y
			capa_techo = roundi(uv2[t].x)
	m.comprobar(capa_techo == CAPA_MADERA, "el campanario tiene techo de tablas sobre la campana",
		"lo primero encima es la capa %d a %.2f m" % [capa_techo, cerca])
	# El chapitel es de teja en relieve como los tejados de las casas (canales, caballetes en las
	# limatesas y bocas en el alero), no cuatro triángulos pintados (el usuario, 7-11-2026).
	var tris_teja := 0
	var area_testa := 0.0
	for t in range(0, pos.size(), 3):
		var c := (pos[t] + pos[t + 1] + pos[t + 2]) / 3.0
		if c.y < torre - 0.5:
			continue
		if roundi(uv2[t].x) == CAPA_TEJA:
			tris_teja += 1
		elif roundi(uv2[t].x) == CAPA_TESTA:
			area_testa += (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t]).length() * 0.5
	m.mayor_que(float(tris_teja), 100.0, "el chapitel es de teja en relieve (triángulos de teja)")
	m.mayor_que(area_testa, 4.0 * 4.0 * 0.15 * float((kit.get_script() as Script).get_script_constant_map().get("TEJA_ESCALA", 1.0)), "el chapitel lleva las bocas de teja en el alero (m²)")


## La textura de la teja árabe se repite sin costura y con el dibujo de Meshy entero: 7 canales y 7
## hiladas iguales por baldosa, con el hueco de musgo entre canal y canal en las siete juntas. Hecha
## repetible mezclándola con su copia desplazada, los bordes quedaban emborronados (columnas dobles sin
## musgo y una hilada más corta en la junta: el usuario, 7-11-2026). Las hiladas y canales del relieve y
## del shader caen en las del dibujo: 7 por baldosa, también al repetir.
static func _textura_teja(m: MarcoPruebas, a: Resource) -> void:
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/poblados/meshy_teja_arabe_diff_1k.jpg"))
	if not m.comprobar(img != null and not img.is_empty(), "se lee la textura de la teja"):
		return
	var w := img.get_width()
	var h := img.get_height()
	var por_x := PackedFloat32Array()
	por_x.resize(w)
	var por_y := PackedFloat32Array()
	por_y.resize(h)
	for y in h:
		for x in w:
			var l := img.get_pixel(x, y).get_luminance()
			por_x[x] += l / h
			por_y[y] += l / w
	var kit = a.get("kit")
	var k_kit: Dictionary = (kit.get_script() as Script).get_script_constant_map()
	var baldosa: float = k_kit.get("TEJA_BALDOSA", 4.0)
	var fase: float = float(k_kit["TEJA_FASE"]) / baldosa
	for eje in [["canales", por_x], ["hiladas", por_y]]:
		var p: PackedFloat32Array = eje[1]
		var n := p.size()
		var periodo := n / 7.0
		var largo := int(periodo)
		var segs: Array = []
		var media := PackedFloat32Array()
		media.resize(largo)
		for k in 7:
			var s := PackedFloat32Array()
			for i in largo:
				s.append(p[int(round(k * periodo + i)) % n])
				media[i] += s[i] / 7.0
			segs.append(s)
		var peor := 1.0
		for s in segs:
			peor = minf(peor, _correlacion(s, media))
		m.mayor_que(peor, 0.75, "teja: las 7 %s de la baldosa son iguales (correlación de la peor con la media)" % eje[0])
		# La junta (lo más oscuro: el musgo entre canales, la sombra al pie de cada hilada) cae donde la
		# esperan el relieve y el shader.
		var junta := 0
		for i in largo:
			if media[i] < media[junta]:
				junta = i
		var espera := fposmod(fase * n, periodo)
		var desvio := absf(junta - espera)
		desvio = minf(desvio, periodo - desvio)
		m.menor_que(desvio, 6.0, "teja: las juntas de las %s caen en su sitio (px de la fase)" % eje[0])
	# Siete hiladas y siete canales por baldosa en el relieve y en el shader.
	var b := baldosa
	m.menor_que(absf(float(k_kit["TEJA_HILADA"]) * 7.0 - b), 0.005, "teja: 7 hiladas del relieve por baldosa (m de error)")
	m.menor_que(absf(float(k_kit["TEJA_CANAL"]) * 7.0 - b), 0.005, "teja: 7 canales del relieve por baldosa (m de error)")
	var sh := load("res://assets/shaders/poblado.gdshader") as Shader
	var hilada_sh: float = RenderingServer.shader_get_parameter_default(sh.get_rid(), "teja_hilada")
	var baldosa_sh: float = RenderingServer.shader_get_parameter_default(sh.get_rid(), "baldosa_teja")
	m.menor_que(absf(hilada_sh * 7.0 - baldosa_sh), 0.005, "teja: 7 hiladas del shader por baldosa (m de error)")


## La teja y el caballete de su tamaño real (el usuario, 8-11-2026: "las tejas están muy grandes y los
## caballetes más todavía"). La teja árabe de la época mide unos 40-50 cm de largo y 20 de ancho en la
## boca, con 8-9 cm de flecha; el caballete es la misma pieza, algo mayor para tapar las cobijas. Y la
## textura del caballete es la de UNA cobija ajustada a su ancho: tomada en metros, el caballete (más
## ancho que la columna) llevaba el musgo de los lados.
static func _tamano_teja(m: MarcoPruebas, a: Resource) -> void:
	var kit = a.get("kit")
	var k: Dictionary = (kit.get_script() as Script).get_script_constant_map()
	var eje: Vector2 = k.get("TEJA_SEMIEJE", Vector2.ZERO)
	var cab: Vector2 = k.get("CABALLETE_SEMIEJE", Vector2.ZERO)
	var canal: float = k.get("TEJA_CANAL", 0.0)
	m.casi(2.0 * eje.x, 0.22, 0.04, "la cobija mide de ancho como la real (m)")
	m.casi(eje.y, 0.08, 0.02, "la cobija tiene la flecha de la real (m)")
	m.menor_que(canal, 0.30, "de canal a canal, como en un tejado real (m)")
	m.menor_que(2.0 * cab.x, 0.36, "el caballete mide de ancho como el real (m)")
	m.menor_que(cab.x, eje.x * 1.5, "el caballete es poco más ancho que la cobija (proporción de semiejes)")
	# La textura del caballete del almacén (dos aguas: la cumbrera es la única teja por encima de la
	# arista): su ancho en la imagen, el de una cobija, sin el musgo de los lados.
	var arr: Array = (kit.call("malla", "almacen") as Mesh).surface_get_arrays(0)
	var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	var cumbre: float = float(kit.call("dato", "almacen", "pared")) + float(kit.call("dato", "almacen", "tejado"))
	var u_min := INF
	var u_max := -INF
	for t in range(0, pos.size(), 3):
		if roundi(uv2[t].x) != CAPA_TEJA:
			continue
		if (pos[t].y + pos[t + 1].y + pos[t + 2].y) / 3.0 < cumbre + 0.01:
			continue
		for i in 3:
			u_min = minf(u_min, uv[t + i].x)
			u_max = maxf(u_max, uv[t + i].x)
	m.menor_que(u_max - u_min, 2.0 * eje.x + 0.01, "la textura del caballete es la de una cobija (ancho en la imagen, m)")


## Puertas y ventanas de las casas (el usuario, 8-11-2026): la puerta lleva su textura de Meshy por fuera
## (aldaba) y la de dentro por dentro (manilla), no la de las contraventanas; las contraventanas abiertas
## giran desde el borde INTERIOR del marco; detrás de los huecos ya no hay una pantalla negra sino un
## interior; y el soportal de la casa B es un portal de verdad, con la puerta de la casa al fondo.
static func _puertas_ventanas(m: MarcoPruebas, a: Resource) -> void:
	var kit = a.get("kit")
	var k: Dictionary = (kit.get_script() as Script).get_script_constant_map()
	var negro: Color = kit.call("color", "interior")
	for tipo in ["casa_a", "casa_b", "casa_c"]:
		var arr: Array = (kit.call("malla", tipo) as Mesh).surface_get_arrays(0)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
		var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		var puerta_fuera := 0
		var puerta_dentro := 0
		var pantallas := 0
		var interior := 0
		for t in range(0, pos.size(), 3):
			var c := roundi(uv2[t].x)
			if c == CAPA_PUERTA:
				puerta_fuera += 1
			elif c == CAPA_PUERTA_DENTRO:
				puerta_dentro += 1
			elif c == CAPA_INTERIOR:
				interior += 1
			elif c == CAPA_LISO and Vector3(col[t].r, col[t].g, col[t].b).distance_to(Vector3(negro.r, negro.g, negro.b)) < 0.02:
				pantallas += 1
		m.mayor_que(float(puerta_fuera), 1.0, "%s: la puerta lleva su textura por fuera (triángulos)" % tipo)
		m.mayor_que(float(puerta_dentro), 1.0, "%s: y la de dentro por dentro (triángulos)" % tipo)
		m.comprobar(pantallas == 0, "%s: no queda ninguna pantalla negra en los huecos" % tipo, "%d triángulos" % pantallas)
		if not (kit.get_script() as Script).get_script_constant_map()["TIPOS"][tipo].has("interior"):
			m.mayor_que(float(interior), 1.0, "%s: detrás de las ventanas hay un interior (triángulos)" % tipo)
		# Contraventanas abiertas: su canto del gozne, en el borde interior del marco (el del hueco).
		var peor := 0.0
		var abiertas := 0
		for h: Dictionary in kit.call("huecos", tipo):
			if h["clase"] != "ventana" or not bool(h["abierta"]):
				continue
			abiertas += 1
			var n: Vector3 = h["n"]
			var ex := Vector3.UP.cross(n).normalized()
			var c0: Vector3 = h["centro"]
			var aw: float = float(h["ancho"]) * 0.5
			var cerca := INF
			for t in range(0, pos.size(), 3):
				if roundi(uv2[t].x) != CAPA_HOJA:
					continue
				for i in 3:
					var l := pos[t + i] - c0
					var lx := absf(l.dot(ex))
					if l.y < -0.01 or l.y > float(h["alto"]) + 0.01 or l.dot(n) < -0.01 or l.dot(n) > 0.3 or lx > 2.5 * aw:
						continue
					cerca = minf(cerca, lx)
			peor = maxf(peor, absf(cerca - aw))
		if abiertas > 0:
			m.menor_que(peor, 0.02, "%s: las contraventanas abiertas giran desde el borde interior del marco (m)" % tipo)
	# Por la ventana se ve el grosor de SU pared: tablas finas en la casa de madera (se veía un muro encalado
	# de medio metro: el usuario, 8-11-2026), muro grueso en las de obra. UV2.y del interior lleva el grosor
	# (cm, en las decenas) y el alto del hueco (m, en las unidades): `KitPoblado.vano_interior`.
	# (La casa de madera es hueca: su grosor lo dice `GRUESO_MURO` y lo mide `_casa_hueca`.)
	for par in [["casa_a", 0.35, 0.7], ["almacen", 0.45, 0.8]]:
		var arr2: Array = (kit.call("malla", par[0]) as Mesh).surface_get_arrays(0)
		var uv2b: PackedVector2Array = arr2[Mesh.ARRAY_TEX_UV2]
		var grueso := -1.0
		for i in uv2b.size():
			if roundi(uv2b[i].x) == CAPA_INTERIOR:
				grueso = floorf(uv2b[i].y / 10.0) / 100.0
				break
		m.comprobar(grueso >= float(par[1]) and grueso <= float(par[2]),
			"%s: por la ventana se ve el grosor de su pared (m)" % par[0], "%.2f" % grueso)
	# La habitación que se ve por la ventana es la de la casa: de fondo, hasta la cara de dentro de la pared
	# de enfrente, y en esa pared, en su sitio, sus ventanas (en la cabaña, desde una ventana no se veía la
	# del otro lado: el usuario, 8-11-2026). CUSTOM0 = (x mín., x máx., fondo, techo) y CUSTOM1 = (x de dos
	# ventanas de enfrente, abiertas en bits, suelo), en metros del hueco.
	# (En la casa A: la de madera es hueca de verdad desde el 13-11-2026.)
	var hu_c: Vector2 = kit.call("huella", "casa_a")
	var arr_c: Array = (kit.call("malla", "casa_a") as Mesh).surface_get_arrays(0)
	var uv2_c: PackedVector2Array = arr_c[Mesh.ARRAY_TEX_UV2]
	var c0 = arr_c[Mesh.ARRAY_CUSTOM0]
	var c1 = arr_c[Mesh.ARRAY_CUSTOM1]
	if m.comprobar(c0 is PackedFloat32Array and c1 is PackedFloat32Array and (c0 as PackedFloat32Array).size() == uv2_c.size() * 4,
			"casa_a: las ventanas llevan los datos de su habitación (CUSTOM0 y CUSTOM1)"):
		var peor_fondo := 0.0
		var enfrente := INF
		for i in uv2_c.size():
			if roundi(uv2_c[i].x) != CAPA_INTERIOR:
				continue
			var grueso := floorf(uv2_c[i].y / 10.0) / 100.0
			peor_fondo = maxf(peor_fondo, absf(float(c0[i * 4 + 2]) - (hu_c.y - 2.0 * grueso)))
			enfrente = minf(enfrente, minf(absf(float(c1[i * 4])), absf(float(c1[i * 4 + 1]))))
		m.menor_que(peor_fondo, 0.02, "casa_a: la habitación llega a la pared de enfrente (m de error en el fondo)")
		m.menor_que(enfrente, 0.02, "casa_a: la ventana de enfrente está en su sitio (m de error a lo largo del muro)")
	# En la pared de enfrente se pintan TODAS sus ventanas de esa planta: en la casa B (tres por planta) solo
	# iban dos y una desaparecía (el usuario, 13-11-2026). CUSTOM1.xy y CUSTOM2.xy: hasta cuatro; 999 = nada.
	for tipo in ["casa_a", "casa_b"]:
		var arr_t: Array = (kit.call("malla", tipo) as Mesh).surface_get_arrays(0)
		var uv2_t: PackedVector2Array = arr_t[Mesh.ARRAY_TEX_UV2]
		var c1_t = arr_t[Mesh.ARRAY_CUSTOM1]
		var c2_t = arr_t[Mesh.ARRAY_CUSTOM2]
		var esperadas := 0
		var pintadas := 0
		var hs_t: Array = kit.call("huecos", tipo)
		var vistos := {}
		for i in uv2_t.size():
			if roundi(uv2_t[i].x) != CAPA_INTERIOR:
				continue
			var ns := 0
			for v in [c1_t[i * 4], c1_t[i * 4 + 1]]:
				ns += 1 if absf(float(v)) < 900.0 else 0
			if c2_t is PackedFloat32Array and (c2_t as PackedFloat32Array).size() == uv2_t.size() * 4:
				for v in [c2_t[i * 4], c2_t[i * 4 + 1]]:
					ns += 1 if absf(float(v)) < 900.0 else 0
			pintadas += ns
		for h: Dictionary in hs_t:
			if h["clase"] != "ventana" or bool(h.get("real", false)):
				continue    # las de lo hueco no llevan habitación pintada
			var n_e := 0
			for o: Dictionary in hs_t:
				if o["clase"] == "ventana" and (o["n"] as Vector3).dot(h["n"]) < -0.99 \
						and absf((o["centro"] as Vector3).y - (h["centro"] as Vector3).y) < 0.1:
					n_e += 1
			esperadas += n_e * 6    # seis vértices por ventana (dos triángulos)
		m.comprobar(pintadas == esperadas, "%s: en la pared de enfrente salen todas sus ventanas" % tipo,
			"%d de %d (por vértice)" % [pintadas, esperadas])
	# El soportal: por el arco del medio se entra a un portal de ~2 m y al fondo está la puerta de la casa.
	var arr_b: Array = (kit.call("malla", "casa_b") as Mesh).surface_get_arrays(0)
	var pos_b: PackedVector3Array = arr_b[Mesh.ARRAY_VERTEX]
	var uv2_b: PackedVector2Array = arr_b[Mesh.ARRAY_TEX_UV2]
	var f: float = (kit.call("huella", "casa_b") as Vector2).y * 0.5
	var desde := Vector3(0.0, 1.5, f + 1.0)
	var lejos := INF
	var capa_fondo := -1
	for t in range(0, pos_b.size(), 3):
		var hit = Geometry3D.ray_intersects_triangle(desde, Vector3.FORWARD, pos_b[t], pos_b[t + 1], pos_b[t + 2])
		if hit != null and desde.distance_to(hit) < lejos:
			lejos = desde.distance_to(hit)
			capa_fondo = roundi(uv2_b[t].x)
	m.mayor_que(lejos - 1.0, 1.5, "casa_b: por el arco se entra a un portal con fondo (m desde la fachada)")
	m.comprobar(capa_fondo == CAPA_PUERTA, "casa_b: al fondo del portal está la puerta de la casa", "capa %d" % capa_fondo)
	# Y se puede ENTRAR andando: por el arco del medio, a la altura del pecho, la colisión deja pasar hasta
	# el fondo del portal (era una caja maciza con la planta entera).
	var cajas: Array = kit.call("cajas_colision", "casa_b")
	var libre := INF
	for caja: AABB in cajas:
		var hit = caja.intersects_ray(Vector3(0.0, 1.5, f + 1.0), Vector3.FORWARD)
		if hit != null:
			libre = minf(libre, (f + 1.0) - (hit as Vector3).z)
	m.mayor_que(libre - 1.0, 1.5, "casa_b: la colisión deja entrar al portal por el arco (m desde la fachada)")
	var macizo := false
	for caja: AABB in cajas:
		macizo = macizo or caja.has_point(Vector3(-(kit.call("huella", "casa_b") as Vector2).x * 0.5 + 0.2, 1.5, f - 0.2))
	m.comprobar(macizo, "casa_b: la esquina de la fachada de arcos sí choca")


## La cabaña de madera es HUECA de verdad: por una ventana abierta se ve la de enfrente y, por ella, lo
## de fuera (con la habitación pintada por el shader, al fondo había un plano con un degradado: el
## usuario, 13-11-2026). Muros con sus huecos, suelo, y los hastiales también por dentro. Desde el
## 14-11-2026 también la planta alta de las casas de obra (A y B): en ellas tampoco se veía lo de fuera.
static func _casa_hueca(m: MarcoPruebas, a: Resource) -> void:
	var kit = a.get("kit")
	for tipo in ["casa_c", "casa_a", "casa_b"]:
		_casa_hueca_tipo(m, kit, tipo)


static func _casa_hueca_tipo(m: MarcoPruebas, kit, tipo: String) -> void:
	var arr: Array = (kit.call("malla", tipo) as Mesh).surface_get_arrays(0)
	var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	var hu: Vector2 = kit.call("huella", tipo)
	var f := hu.y * 0.5
	var hs: Array = kit.call("huecos", tipo)
	# Por cada ventana abierta de delante, de frente: el rayo cruza la casa hasta la cara de dentro de la
	# pared de enfrente, o sale por la de enfrente si también está abierta.
	var abiertas := 0
	var peor := INF
	var pares := 0
	var peor_par := INF
	var y_min := INF
	for h: Dictionary in hs:
		if h["clase"] != "ventana" or not bool(h["abierta"]) or (h["n"] as Vector3).z < 0.5:
			continue
		var c: Vector3 = h["centro"]
		y_min = minf(y_min, c.y)
		# Fuera del centro: la junta entre las dos hojas de la de enfrente no cuenta.
		var desde := Vector3(c.x + float(h["ancho"]) * 0.25, c.y + float(h["alto"]) * 0.5, f + 1.0)
		var cerca := INF
		for t in range(0, pos.size(), 3):
			var hit = Geometry3D.ray_intersects_triangle(desde, Vector3.FORWARD, pos[t], pos[t + 1], pos[t + 2])
			if hit != null:
				cerca = minf(cerca, desde.distance_to(hit))
		var z_hit := f + 1.0 - cerca
		var enfrente_abierta := false
		for o: Dictionary in hs:
			var co: Vector3 = o["centro"]
			if o["clase"] == "ventana" and bool(o["abierta"]) and (o["n"] as Vector3).z < -0.5 and absf(co.x - c.x) < 0.01 \
					and absf(co.y - c.y) < 0.01:
				enfrente_abierta = true
		if enfrente_abierta:
			pares += 1
			peor_par = minf(peor_par, -z_hit)
		else:
			abiertas += 1
			peor = minf(peor, -z_hit)
	m.mayor_que(float(abiertas + pares), 0.0, "%s: hay ventanas abiertas en la fachada" % tipo)
	if abiertas > 0:
		m.comprobar(peor > f - 0.7 and peor < f + 0.5, "%s: por una ventana abierta se ve la casa por dentro hasta la pared de enfrente" % tipo,
			"lo primero, a z = %.2f (la pared, a %.2f)" % [-peor, -f])
	if pares > 0:
		m.comprobar(peor_par == -INF or peor_par > f + 0.5, "%s: por una ventana abierta se ve la de enfrente y lo de fuera" % tipo,
			"lo primero, a z = %.2f" % -peor_par)
	# Sin habitación pintada en las ventanas de lo hueco (las del bajo, cerradas en muro macizo, la llevan).
	var macizas := 0
	for h: Dictionary in hs:
		if h["clase"] in ["ventana", "tronera"] and not bool(h.get("real", false)):
			macizas += 1
	var pintado := 0
	for t in range(0, uv2.size(), 3):
		pintado += 1 if roundi(uv2[t].x) == CAPA_INTERIOR else 0
	m.comprobar(pintado == 2 * macizas, "%s: sin habitación pintada en las ventanas de lo hueco" % tipo,
		"%d triángulos (%d de las macizas)" % [pintado, 2 * macizas])
	# Desde dentro (el centro de la planta de las ventanas abiertas, a media altura) hacia cualquier lado se
	# ve una cara por dentro: muros, suelo, techo (si no, se vería el cielo a través).
	var dentro := Vector3(0.0, floorf(y_min / 3.0) * 3.0 + 1.5, 0.0)
	if tipo == "casa_b":
		dentro.y = 5.0
	var sin_cara := []
	for d in [Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN, Vector3(0.5, 0.7, 0).normalized(), Vector3(-0.5, 0.7, 0).normalized(),
			Vector3(0, 0.2, 1).normalized(), Vector3(0, 0.2, -1).normalized(), Vector3(0.6, 0.2, 0.6).normalized()]:
		# Lo primero que toca, y si alguna de las caras a esa distancia (tejado y entablado van en el mismo
		# plano) se dibuja vista desde dentro.
		var golpes: Array = []
		var cerca := INF
		for t in range(0, pos.size(), 3):
			var hit = Geometry3D.ray_intersects_triangle(dentro, d, pos[t], pos[t + 1], pos[t + 2])
			if hit != null:
				var dist := dentro.distance_to(hit)
				cerca = minf(cerca, dist)
				golpes.append([dist, (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t]).dot(d)])
		var vista := false
		for gp in golpes:
			vista = vista or (float(gp[0]) < cerca + 1e-3 and float(gp[1]) > 0.0)
		if not vista:
			sin_cara.append(str(d))
	m.comprobar(sin_cara.is_empty(), "%s: desde dentro, todo tiene cara hacia dentro" % tipo, ", ".join(sin_cara))


## La piedra es la del comienzo, `stone_wall` de Poly Haven, con las piedras mayores que las de su
## ficha (2 m de baldosa): a la de Meshy el usuario no la quería (29-11-2026). Y sin mezclarla con ella
## misma a otra escala, que montaba unas piedras sobre otras.
static func _relieve_piedra(m: MarcoPruebas, a: Resource) -> void:
	var kit = a.get("kit")
	var texs: Array = kit.get_script().get_script_constant_map()["TEXTURAS"]
	m.comprobar(texs[CAPA_PIEDRA - 1] == "stone_wall", "la piedra es la de Poly Haven del comienzo", str(texs[CAPA_PIEDRA - 1]))
	var sh := FileAccess.get_file_as_string("res://assets/shaders/poblado.gdshader")
	var r := RegEx.create_from_string("uniform float baldosa_piedra = ([0-9.]+);").search(sh)
	if m.comprobar(r != null, "el shader dice el lado de la baldosa de piedra"):
		var lado := float(r.get_string(1))
		m.comprobar(absf(lado - 5.0) < 0.01, "la baldosa de piedra mide 5 m, como la pidió el usuario", "%.2f m" % lado)
	m.comprobar("if (c != 2 &&" in sh, "la piedra no se mezcla con ella misma a otra escala")


## La teja plana de tablas (tejamanil, capa 4): 7 hileras iguales por baldosa y sin costura al repetir
## (hecha repetible mezclándola con su copia desplazada, unas hileras salían dobles y montadas), del
## tamaño real (hilera vista de unos 15 cm; con la baldosa de 2,5 m era de 33) y sin la segunda lectura a
## otra escala del shader, que montaba hileras de dos alturas (el usuario, 8-11-2026).
static func _tablilla(m: MarcoPruebas) -> void:
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/poblados/meshy_tejamanil_diff_1k.jpg"))
	if not m.comprobar(img != null and not img.is_empty(), "se lee la textura de la teja plana"):
		return
	var w := img.get_width()
	var h := img.get_height()
	var por_y := PackedFloat32Array()
	por_y.resize(h)
	for y in h:
		for x in w:
			por_y[y] += img.get_pixel(x, y).get_luminance() / w
	var periodo := h / 7.0
	var media := PackedFloat32Array()
	media.resize(int(periodo))
	var segs: Array = []
	for k in 7:
		var s := PackedFloat32Array()
		for i in int(periodo):
			s.append(por_y[int(round(k * periodo + i)) % h])
			media[i] += s[i] / 7.0
		segs.append(s)
	var peor := 1.0
	for s in segs:
		peor = minf(peor, _correlacion(s, media))
	m.mayor_que(peor, 0.75, "teja plana: las 7 hileras de la baldosa son iguales (correlación de la peor con la media)")
	# Costura: el salto entre la última fila (o columna) y la primera, frente a los saltos entre vecinas de
	# dentro (el percentil 90: el borde cae a propósito en una junta, que salta más que una tabla).
	var salto := func(vertical: bool) -> float:
		var n := h if vertical else w
		var largo := w if vertical else h
		var saltos := PackedFloat32Array()
		for i in n:
			var s := 0.0
			var j := (i + 1) % n
			for k in range(0, largo, 4):
				var a := img.get_pixel(k, i) if vertical else img.get_pixel(i, k)
				var b := img.get_pixel(k, j) if vertical else img.get_pixel(j, k)
				s += Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()
			saltos.append(s)
		var borde := saltos[n - 1]
		if vertical:
			# Arriba y abajo la costura cae en una junta entre hileras: se compara con las de dentro.
			var junta := 0.0
			for k in range(1, 7):
				var y := int(round(k * h / 7.0))
				for dy in range(-3, 3):
					junta = maxf(junta, saltos[posmod(y + dy, n)])
			return borde / maxf(junta, 1e-6)
		# A los lados: la parte de las columnas de dentro que saltan más que el borde (que no destaque).
		var mas := 0
		for s in saltos:
			mas += 1 if s > borde else 0
		return float(mas) / n
	m.menor_que(salto.call(true), 1.2, "teja plana: sin costura arriba y abajo (salto en el borde / el de las juntas de dentro)")
	m.mayor_que(salto.call(false), 0.03, "teja plana: sin costura a los lados (parte de las columnas que saltan más que el borde)")
	var sh := load("res://assets/shaders/poblado.gdshader") as Shader
	var baldosa: float = RenderingServer.shader_get_parameter_default(sh.get_rid(), "baldosa_tablilla")
	m.casi(baldosa / 7.0, 0.15, 0.03, "teja plana: la hilera vista mide como la real (m)")
	m.comprobar(sh.code.contains("if (c != 3 && c != 4 &&"), "teja plana: el shader no la mezcla con otra lectura a otra escala")


static func _correlacion(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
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
	return sab / maxf(sqrt(saa * sbb), 1e-9)


## Escaleras: de cada puerta (o arco de soportal) se baja al terreno sin ningún escalón de más de
## `PELDANO_MAX`, tanto en lo que se VE (la obra) como en la colisión por la que se anda. Se recorre la
## perpendicular a la puerta desde su umbral (el suelo del edificio) hasta 8 m fuera.
const PELDANO_MAX := 0.22

static func _escaleras(m: MarcoPruebas, arbol: SceneTree, g: Node, a: Resource, arch: Archipielago, rel: Relieve) -> void:
	var n := await _montar(arbol, g, a, arch, rel)
	if not m.comprobar(n != null and n.has_method("edificios"), "el poblado se monta y enumera sus edificios"):
		if n != null:
			n.queue_free()
		return
	# Sin foco cerca el poblado quita su colisión en el siguiente frame: se para y se le pone a mano.
	n.set_process(false)
	n.call("_poner_colision")
	await arbol.physics_frame
	await arbol.physics_frame
	var kit = a.get("kit")
	var anc: Vector2 = a.call("ancla", arch)
	var obra := n.get_node_or_null("Cerca/Obra") as MeshInstance3D
	var tris := PackedVector3Array()
	if obra != null:
		tris = obra.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var espacio := n.get_world_3d().direct_space_state
	var puertas := 0
	var altas := 0
	var mal_vista := 0
	var mal_paso := 0
	var peor := {"vista": "", "paso": ""}
	var peor_salto := {"vista": 0.0, "paso": 0.0}
	for e in n.call("edificios"):
		var b := Basis(Vector3.UP, float(e["giro"]))
		var hu: Vector2 = e["huella"]
		for h in kit.call("huecos", e["tipo"]):
			if not String(h["clase"]) in ["puerta", "arco"]:
				continue
			var nl: Vector3 = h["n"]
			var cl: Vector3 = h["centro"]
			var medio := hu.x * 0.5 if absf(nl.x) > 0.5 else hu.y * 0.5
			if cl.dot(nl) < medio - 0.01:
				continue
			puertas += 1
			var c: Vector2 = e["centro"]
			var p := b * cl
			var dv := b * nl
			var suelo: float = e["suelo"]
			var q1 := c + Vector2(p.x, p.z) + Vector2(dv.x, dv.z) * 1.0
			if suelo - rel.altura_en(q1) > PELDANO_MAX:
				altas += 1
			for modo: String in ["vista", "paso"]:
				var antes := suelo
				var salto := 0.0
				var s := 0.05
				var en_tierra := 0
				var perfil := ""
				# Hasta pisar la calle (medio metro seguido sobre el terreno): lo que haya más allá ya no
				# es de esta puerta.
				while s < 8.0 and en_tierra < 10:
					var q := c + Vector2(p.x, p.z) + Vector2(dv.x, dv.z) * s
					var alto := rel.altura_en(q)
					var terreno := alto
					if modo == "vista":
						alto = maxf(alto, _alto_malla(tris, Vector2(q.x - anc.x, q.y - anc.y)))
					else:
						var arriba := n.to_global(Vector3(q.x - anc.x, suelo + 1.0, q.y - anc.y))
						var abajo := n.to_global(Vector3(q.x - anc.x, rel.altura_en(q) - 1.0, q.y - anc.y))
						var hit := espacio.intersect_ray(PhysicsRayQueryParameters3D.create(arriba, abajo))
						if not hit.is_empty() and (hit["collider"] as Node).get_parent() == n:
							alto = maxf(alto, n.to_local(hit["position"]).y)
					salto = maxf(salto, absf(alto - antes))
					en_tierra = en_tierra + 1 if alto - terreno < 0.02 else 0
					if absf(alto - antes) > PELDANO_MAX:
						perfil += " a %.2f m: %.2f→%.2f (terreno %.2f)" % [s, antes, alto, terreno]
					antes = alto
					s += 0.05
				if salto > PELDANO_MAX:
					print("  escalera mal: %s en %s puerta %s (%s) suelo %.2f%s" % [e["tipo"], e["centro"], cl, modo, suelo, perfil])
					if modo == "vista":
						mal_vista += 1
					else:
						mal_paso += 1
					if salto > float(peor_salto[modo]):
						peor_salto[modo] = salto
						peor[modo] = "%s en %s (%s): escalón de %.2f m" % [e["tipo"], e["centro"], modo, salto]
	m.mayor_que(float(altas), 0.0, "hay puertas elevadas sobre el terreno (las que piden escalera)", "%d de %d" % [altas, puertas])
	m.comprobar(mal_vista == 0, "de cada puerta se baja al terreno por peldaños de %.0f cm o menos (lo que se ve)" % (PELDANO_MAX * 100.0),
		"%d puertas; la peor %s" % [mal_vista, peor["vista"]])
	m.comprobar(mal_paso == 0, "y la colisión deja bajar andando por ellos", "%d puertas; la peor %s" % [mal_paso, peor["paso"]])
	n.queue_free()


## Lo alto de la malla (triángulos sueltos) en el punto (x, z): -INF si no hay nada encima.
static func _alto_malla(tris: PackedVector3Array, q: Vector2) -> float:
	var mejor := -INF
	for t in range(0, tris.size(), 3):
		var a := tris[t]
		var b := tris[t + 1]
		var c := tris[t + 2]
		if q.x < minf(a.x, minf(b.x, c.x)) or q.x > maxf(a.x, maxf(b.x, c.x)) or q.y < minf(a.z, minf(b.z, c.z)) or q.y > maxf(a.z, maxf(b.z, c.z)):
			continue
		var hit = Geometry3D.ray_intersects_triangle(Vector3(q.x, 1000.0, q.y), Vector3.DOWN, a, b, c)
		if hit == null:
			hit = Geometry3D.ray_intersects_triangle(Vector3(q.x, 1000.0, q.y), Vector3.DOWN, a, c, b)
		if hit != null:
			mejor = maxf(mejor, (hit as Vector3).y)
	return mejor
