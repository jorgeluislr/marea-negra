class_name KitPoblado
extends Resource

## Las piezas con que se montan los poblados de una nación: medidas, colores y, cuando lleguen, los
## modelos de Meshy (`modelos`). Mientras no haya modelo, cada tipo tiene un MARCADOR PROVISIONAL hecho
## aquí en código con sus medidas buenas: cajas, tejados a dos aguas y vanos oscuros.
##
## Convención de las mallas de cerca: origen en el CENTRO de la planta y a ras del SUELO del edificio
## (y = 0), fachada principal hacia +z. Los modelos de la biblioteca traen el origen en el centro de la
## caja (memoria biblioteca-piezas): `malla()` los baja a su suelo al cargarlos.

## Medidas de cada tipo (m). `huella` = ancho (x, a lo largo de la fachada) × fondo (z); `pared` = alto
## de los muros; `tejado` = alto de la cumbrera sobre los muros; `terraza` = altura útil sobre la que
## se montan otras piezas (`PiezaPoblado.sobre`); `cubierta` = la del muelle sobre el agua en reposo.
const TIPOS := {
	# Casa de comerciante de dos plantas: bajo de piedra, alto revocado, tejado de teja.
	# Las dos de obra, con tejado a cuatro aguas como en las Antillas danesas (aguanta mejor el huracán).
	"casa_a": {"huella": Vector2(8.0, 7.0), "pared": 6.0, "tejado": 2.8, "muro": "revoco", "techo": "teja",
		"bajo": "bajo", "cuatro_aguas": true, "interior": true},
	# Casa grande con soportal: almacén abajo y vivienda arriba.
	"casa_b": {"huella": Vector2(12.0, 8.0), "pared": 7.0, "tejado": 3.2, "muro": "revoco_claro", "techo": "teja",
		"cuatro_aguas": true, "soportal": true, "interior": true},
	# Casa baja de tablas pintadas con tejado de tablilla: la de los artesanos y los libertos.
	"casa_c": {"huella": Vector2(6.0, 5.0), "pared": 3.2, "tejado": 2.2, "muro": "tablas", "techo": "tablilla",
		"interior": true},
	"almacen": {"huella": Vector2(20.0, 10.0), "pared": 5.5, "tejado": 3.0, "muro": "piedra", "techo": "teja"},
	# Nave a lo largo de z y torre-campanario en la fachada (+z).
	# De mampostería, como la quiso el usuario (7-11-2026). `torre` = lo alto de la cornisa del campanario;
	# el chapitel va encima.
	"iglesia": {"huella": Vector2(10.0, 22.0), "pared": 8.0, "tejado": 4.0, "torre": 18.0, "muro": "piedra", "techo": "teja"},
	# Fuerte cuadrado con baluartes en las esquinas: terraplén macizo, terraza artillada y parapeto.
	"fuerte": {"huella": Vector2(30.0, 30.0), "pared": 5.1, "terraza": 4.2, "muro": "piedra", "techo": "piedra"},
	# Torre vigía de piedra en un alto (la Skytsborg de 1679 en Charlotte Amalie).
	"torre": {"huella": Vector2(7.0, 7.0), "pared": 10.0, "terraza": 10.0, "muro": "piedra", "techo": "piedra"},
	# Cañón de costa sobre cureña de plaza, apuntando a +z.
	"canon_costa": {"huella": Vector2(1.4, 3.0), "pared": 1.2, "muro": "madera", "techo": "hierro"},
	# Muelle de tablones sobre pilotes; su largo lo da la pieza.
	"muelle": {"huella": Vector2(4.0, 0.0), "pared": 0.0, "cubierta": 1.0, "muro": "madera", "techo": "madera"},
}

## Paleta de la nación (danesa por defecto: revoco amarillo y blanco, teja roja de Flensburgo).
@export var colores := {
	"revoco": Color(0.84, 0.66, 0.33),
	"revoco_claro": Color(0.9, 0.87, 0.78),
	"madera": Color(0.45, 0.33, 0.22),
	# Mampostería de piedra local con mortero de cal: parda y cálida (con la de antes, gris neutro, la
	# cara en sombra del fuerte salía azulada por la luz del cielo).
	"piedra": Color(0.67, 0.59, 0.48),
	"teja": Color(0.62, 0.27, 0.17),
	"tablilla": Color(0.42, 0.36, 0.3),
	# Las texturas de Meshy ya traen su color: el de la paleta es su color medio, para que salgan como son.
	"bajo": Color(0.54, 0.45, 0.34),
	"tablas": Color(0.36, 0.37, 0.34),
	"tablon": Color(0.46, 0.4, 0.33),
	# Cornisa bajo el alero, de cal clara como la de la casa de referencia del usuario.
	"cornisa": Color(0.86, 0.82, 0.72),
	"hierro": Color(0.13, 0.13, 0.14),
	"vano": Color(0.3, 0.23, 0.17),
	# Huecos: marco encalado, contraventanas pintadas (verde de las Antillas danesas), puertas de madera
	# a la vista, lo oscuro de dentro y el vidrio emplomado de la iglesia.
	"marco": Color(0.93, 0.91, 0.86),
	"contraventana": Color(0.24, 0.4, 0.3),
	# La puerta, del color medio de su imagen de Meshy (verde): así se ve como la pintó Meshy.
	"puerta": Color(0.23, 0.285, 0.233),
	"interior": Color(0.04, 0.035, 0.03),
	"vidrio": Color(0.11, 0.13, 0.15),
	# Campana de bronce con algo de pátina.
	"bronce": Color(0.4, 0.31, 0.18),
}
## Modelos de Meshy por tipo (`PackedScene` de un .glb de la biblioteca). Vacío: marcador provisional.
@export var modelos := {}

## Capa de material de cada color de la paleta (UV2.x de los vértices, `poblado.gdshader`): 0 es color
## liso; las demás, una textura teñida con el color del kit. La 9 (`HOJA`) es la contraventana entera de
## Meshy pintada UNA vez en cada hoja (UV de 0 a 1, no en metros): contraventanas y puertas.
const CAPAS := {"revoco": 1, "piedra": 2, "teja": 3, "tablilla": 4, "madera": 5, "vano": 5,
	"revoco_claro": 6, "marco": 6, "bajo": 7, "tablas": 8, "contraventana": 9, "tablon": 10,
	"testa": 11, "puerta": 12, "puerta_dentro": 13, "bronce": 14, "interior": 15}
const HOJA_CAPA := 9

## Huecos de la época (m). Ventana de casa: contraventanas de dos hojas, sin cristal (el vidrio era caro
## y en el trópico se vivía con la casa abierta); tronera alta y enrejada de almacén; ventanal alto de
## iglesia con vidrio emplomado en paños pequeños. Puertas de tablas: sencilla en casas y torre, de dos
## hojas en almacén, iglesia y fuerte.
const VENTANA := Vector2(0.9, 1.4)
const TRONERA := Vector2(0.6, 0.6)
## Arco del soportal: de medio punto, la flecha es medio ancho; los pilares los dan las jambas.
const ARCO := Vector2(2.6, 3.0)
## Soportal de la casa B (m): fondo del portal hasta la fachada de la casa, alto de su techo (el piso de
## arriba) y grueso del muro de los arcos. Era un muro macizo con los arcos pintados de negro delante; el
## usuario lo quiso de entrada a un portal con la puerta de la casa dentro (8-11-2026).
const SOPORTAL_FONDO := 2.2
const SOPORTAL_ALTO := 3.5
const SOPORTAL_GRUESO := 0.45
const MARCO := 0.12
const SALIENTE_MARCO := 0.06
## Grosor de cada pared (m), el que se ve por sus ventanas: de tablas, fina; de obra, medio metro o más
## (por la ventana de la cabaña de madera se veía un muro encalado de 50 cm: el usuario, 8-11-2026).
const GRUESO_MURO := {"madera": 0.06, "revoco": 0.45, "revoco_claro": 0.45, "piedra": 0.6}
const HOJA := 0.03
## Textura de cada capa (1 a 9, en orden), en `assets/textures/poblados/<nombre>_{diff,nor_gl,arm}_1k.jpg`.
## Las `meshy_*` son de Meshy sin suscripción (CC BY 4.0) hechas repetibles con
## `blender_src/textura_meshy.py`; `weathered_planks` es de Poly Haven (CC0). Registro en
## `assets/models/PROCEDENCIA.md`.
const TEXTURAS: Array[String] = [
	"meshy_revoco_ocre", "stone_wall", "meshy_teja_arabe", "meshy_tejamanil", "weathered_planks",
	"meshy_revoco_cal", "meshy_bajo_mixto", "meshy_tablas_pintadas", "meshy_contraventana", "rough_wood",
	"meshy_testa_teja", "meshy_puerta", "meshy_puerta_dentro",
]
## Banda de bocas del alero (capa 11, `blender_src/testa_teja.py`): un periodo de canal por imagen, de
## `TESTA_BAJO` (el fondo de la canal boca arriba, en el faldón) a `TESTA_BAJO + TESTA_ALTO` (lo alto
## de la cobija). Recortada por la máscara del azul del ARM. La canal (en el hueco entre cobijas) va
## subida lo justo para que sus brazos toquen las patas de las cobijas, sin hueco transparente entre las
## dos (el usuario, 7-11-2026); la mide `testa_teja.py`, que imprime estos dos valores. La cobija mide
## 0,19 m, la altura de la teja (más alta, se veía el cielo).
const TESTA_BAJO := -0.045 * TEJA_ESCALA
const TESTA_ALTO := 0.235 * TEJA_ESCALA
## Lo que se separa la banda del canto de la teja (m): lo justo para que no parpadee.
const TESTA_SEPARACION := 0.003
## Ancho de la cobija en la imagen respecto del periodo (0,52 de 0,57 m): con él se ajusta la testa
## del caballete a su sección.
const TESTA_COBIJA := 0.52 / 0.57
## Tablones del muelle (m): ancho, grueso y junta. Gruesos de muelle, no de tarima: con la losa de
## antes y la textura de tablitas de 10 cm parecía un suelo de casa (lo dijo el usuario el 7-11-2026).
const TABLON := Vector3(0.3, 0.08, 0.025)
## Vigas del muelle bajo los tablones (m): ancho y canto.
const VIGA := Vector2(0.22, 0.25)
## Alto del bajo de mampostería de las casas de dos plantas (m): la primera planta.
const ALTO_BAJO := 3.0
## Vuelo del alero sobre el muro (m), el mismo en los cuatro lados. Era 0,30 y al usuario le pareció
## grande: en su casa de referencia el tejado apenas sale de la cornisa.
const VUELO := 0.2
## Cornisa bajo el alero, en escalones (desde, hasta: alto respecto de lo alto del muro; vuelo desde el
## muro), como en la casa de referencia del usuario (7-11-2026): queda POR DEBAJO de las tejas (lo alto
## a la altura del fondo de las canales del alero, `TESTA_BAJO`) y 3 cm más dentro que ellas.
const CORNISA: Array[Vector3] = [Vector3(-0.36, -0.26, 0.05), Vector3(-0.26, -0.17, 0.11), Vector3(-0.17, -0.08, 0.17)]
## Entre la cornisa y el entablado del alero: una franja en sombra (por los huecos de las bocas se ve
## ella, no un hueco) un poco más dentro que la cornisa.
const CORNISA_SOMBRA := Vector3(-0.08, 0.0, 0.15)
## Campanario de la iglesia (m): medio lado de la torre, alto del cuerpo de campanas (de la imposta a la
## cornisa), grueso de sus muros, medio ancho de cada arco, alto del antepecho y alto del chapitel.
const TORRE_LADO := 2.2
const CAMPANAS_ALTO := 4.4
const CAMPANAS_GRUESO := 0.5
const CAMPANAS_ARCO := 1.3
const CAMPANAS_ANTEPECHO := 0.4
const CHAPITEL := 3.5
## Alto de las asas de la campana (m): de lo alto de su cúpula al yugo.
const CAMPANA_ASAS := 0.12
## Canto del yugo de la campana (m).
const YUGO_CANTO := 0.25
## Lo que sale la fachada de la torre del muro de la nave (m): más que el vuelo del tejado, que con el
## mismo plano asomaba el remate del caballete por la fachada.
const TORRE_SALIENTE := VUELO + 0.1

var _mallas := {}
var _material: ShaderMaterial
var _material_lejos: ShaderMaterial


func huella(tipo: String, largo := 0.0) -> Vector2:
	var h: Vector2 = TIPOS[tipo]["huella"]
	return Vector2(h.x, largo) if tipo == "muelle" else h


func dato(tipo: String, clave: String, si_no: Variant = 0.0) -> Variant:
	return (TIPOS[tipo] as Dictionary).get(clave, si_no)


## Si el tipo es un edificio (tiene planta propia sobre el terreno): todo menos el muelle y los cañones.
static func es_edificio(tipo: String) -> bool:
	return tipo != "muelle" and tipo != "canon_costa"


func color(nombre: String) -> Color:
	return colores.get(nombre, Color.MAGENTA)


static func capa_de(nombre: String) -> int:
	return int(CAPAS.get(nombre, 0))


## Material de las piezas de cerca: texturas en mosaico por capa, teñidas con el color de vértice (que
## es el de la paleta de la nación). Los modelos de Meshy traen el suyo.
func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://assets/shaders/poblado.gdshader")
		# Una pila por mapa: tres muestreadores en vez de 27 sueltos (uno por capa y mapa).
		for mapa in [["color", "diff"], ["normal", "nor_gl"], ["arm", "arm"]]:
			var imgs: Array[Image] = []
			for nombre in TEXTURAS:
				var tex: Texture2D = load("res://assets/textures/poblados/%s_%s_1k.jpg" % [nombre, mapa[1]])
				imgs.append(tex.get_image())
			var pila := Texture2DArray.new()
			var err := pila.create_from_images(imgs)
			if err != OK:
				push_error("KitPoblado: no se pudo apilar %s (%s)" % [mapa[1], error_string(err)])
			_material.set_shader_parameter("capas_" + mapa[0], pila)
		# Las medidas de la teja, del kit (`TEJA_BALDOSA`, `TEJA_HILADA`, `TEJA_FASE`): el relieve y el dibujo casan.
		_material.set_shader_parameter("baldosa_teja", TEJA_BALDOSA)
		_material.set_shader_parameter("teja_hilada", TEJA_HILADA)
		_material.set_shader_parameter("teja_fase", TEJA_FASE)
	return _material


## Material del HLOD: color de vértice y la caída de la curvatura por vértice (`Horizonte`), como la
## tierra y el agua, para que el poblado lejano se hunda con su costa.
func material_lejos() -> ShaderMaterial:
	if _material_lejos == null:
		_material_lejos = ShaderMaterial.new()
		_material_lejos.shader = load("res://assets/shaders/poblado_lejos.gdshader")
	return _material_lejos


## La malla de cerca del tipo: el modelo si lo hay (bajado a su suelo) o el marcador.
func malla(tipo: String) -> Mesh:
	if _mallas.has(tipo):
		return _mallas[tipo]
	var m: Mesh = null
	var esc: PackedScene = modelos.get(tipo)
	if esc != null:
		m = _de_modelo(esc)
	if m == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		# CUSTOM0 y CUSTOM1: la habitación que se ve por cada ventana (`vano_interior`).
		st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
		st.set_custom_format(1, SurfaceTool.CUSTOM_RGBA_FLOAT)
		st.set_custom_format(2, SurfaceTool.CUSTOM_RGBA_FLOAT)
		st.set_custom(0, Color(0, 0, 0, 0))
		st.set_custom(1, Color(0, 0, 0, 0))
		st.set_custom(2, Color(0, 0, 0, 0))
		marcador(st, tipo, Transform3D.IDENTITY, true)
		st.generate_tangents()
		m = st.commit()
		m.surface_set_material(0, material())
	_mallas[tipo] = m
	return m



## Las cajas de colisión del tipo, en su plano local (y = 0 el suelo, hasta lo alto de los muros o la
## terraza). Una caja maciza con la planta entera, salvo la casa con soportal: el bajo retirado, el piso
## de arriba y los machones de la fachada de arcos, para poder entrar andando al portal (8-11-2026).
func cajas_colision(tipo: String) -> Array[AABB]:
	var d: Dictionary = TIPOS[tipo]
	var hu: Vector2 = d["huella"]
	var w := hu.x * 0.5
	var f := hu.y * 0.5
	var alto := float(dato(tipo, "terraza", dato(tipo, "pared")))
	var r: Array[AABB] = []
	if not d.has("soportal"):
		r.append(AABB(Vector3(-w, 0.0, -f), Vector3(hu.x, alto, hu.y)))
		return r
	var p := SOPORTAL_FONDO
	var g := SOPORTAL_GRUESO
	r.append(AABB(Vector3(-w, 0.0, -f), Vector3(hu.x, alto, hu.y - p)))
	r.append(AABB(Vector3(-w, SOPORTAL_ALTO, f - p), Vector3(hu.x, alto - SOPORTAL_ALTO, p)))
	r.append(AABB(Vector3(-w, 0.0, f - p), Vector3(g, SOPORTAL_ALTO, p)))
	r.append(AABB(Vector3(w - g, 0.0, f - p), Vector3(g, SOPORTAL_ALTO, p)))
	# Los machones entre arcos (los arcos, como en `soportal()`), a lo alto hasta el arranque del arco.
	var aw := ARCO.x * 0.5
	var bordes: Array[float] = [-w]
	for k in 3:
		var x := (k - 1) * (2.0 * w - 2.0) / 3.0
		bordes.append(x - aw)
		bordes.append(x + aw)
	bordes.append(w)
	for i in range(0, bordes.size(), 2):
		if bordes[i + 1] - bordes[i] > 1e-3:
			r.append(AABB(Vector3(bordes[i], 0.0, f - g), Vector3(bordes[i + 1] - bordes[i], SOPORTAL_ALTO, g)))
	return r


## Primera malla del modelo, con el origen llevado del centro de la caja al suelo.
static func _de_modelo(esc: PackedScene) -> Mesh:
	var raiz := esc.instantiate()
	var mi: MeshInstance3D = raiz if raiz is MeshInstance3D else raiz.find_children("*", "MeshInstance3D", true, false).front() if not raiz.find_children("*", "MeshInstance3D", true, false).is_empty() else null
	var r: Mesh = null
	if mi != null and mi.mesh != null:
		var caja := mi.mesh.get_aabb()
		var st := SurfaceTool.new()
		var am := ArrayMesh.new()
		for s in mi.mesh.get_surface_count():
			st.clear()
			st.append_from(mi.mesh, s, Transform3D(Basis(), Vector3(0.0, -caja.position.y, 0.0)))
			st.commit(am)
			am.surface_set_material(s, mi.mesh.surface_get_material(s))
		r = am
	raiz.free()
	return r


## Escribe en `st` el marcador del tipo, transformado por `xf`. Con `detalle` lleva vanos (puerta y
## ventanas) y parapetos; sin él es la versión del HLOD: muros y tejado, ~16 triángulos por casa.
func marcador(st: SurfaceTool, tipo: String, xf: Transform3D, detalle: bool) -> void:
	var d: Dictionary = TIPOS[tipo]
	var hu: Vector2 = d["huella"]
	var muro := color(d["muro"])
	var techo := color(d["techo"])
	var cm := capa_de(d["muro"])
	var ct := capa_de(d["techo"])
	var w := hu.x * 0.5
	var f := hu.y * 0.5
	match tipo:
		"fuerte":
			var t: float = d["terraza"]
			# Cuerpo de 20 × 20 y baluartes que no salen de la huella: el rombo de 3,5 m de medio lado
			# girado 45° llega a 4,95 m de su centro, puesto a 10 m del centro del fuerte (≤ 15).
			var k := 5.0
			caja(st, xf, Vector3(-w + k, 0.0, -f + k), Vector3(w - k, t, f - k), muro, cm)
			for e in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var c := Vector3(e.x * (w - k), 0.0, e.y * (f - k))
				var g := xf * Transform3D(Basis(Vector3.UP, PI * 0.25), c)
				caja(st, g, Vector3(-3.5, 0.0, -3.5), Vector3(3.5, t, 3.5), muro, cm)
			if detalle:
				var alto: float = d["pared"]
				for lado in [[Vector3(-w + k, t, -f + k), Vector3(w - k, alto, -f + k + 0.6)],
						[Vector3(-w + k, t, f - k - 0.6), Vector3(w - k, alto, f - k)],
						[Vector3(-w + k, t, -f + k), Vector3(-w + k + 0.6, alto, f - k)],
						[Vector3(w - k - 0.6, t, -f + k), Vector3(w - k, alto, f - k)]]:
					caja(st, xf, lado[0], lado[1], muro.darkened(0.08), cm)
		"torre":
			caja(st, xf, Vector3(-w, 0.0, -f), Vector3(w, d["pared"], f), muro, cm)
			if detalle:
				var a: float = d["pared"]
				for lado in [[Vector3(-w, a, -f), Vector3(w, a + 1.0, -f + 0.5)], [Vector3(-w, a, f - 0.5), Vector3(w, a + 1.0, f)],
						[Vector3(-w, a, -f), Vector3(-w + 0.5, a + 1.0, f)], [Vector3(w - 0.5, a, -f), Vector3(w, a + 1.0, f)]]:
					caja(st, xf, lado[0], lado[1], muro.darkened(0.08), cm)
		"canon_costa":
			caja(st, xf, Vector3(-0.6, 0.0, -0.9), Vector3(0.6, 0.6, 0.9), muro, cm)
			caja(st, xf, Vector3(-0.2, 0.6, -1.2), Vector3(0.2, 1.0, 1.5), techo, ct)
		"iglesia":
			var a: float = d["pared"]
			caja(st, xf, Vector3(-w, 0.0, -f), Vector3(w, a, f), muro, cm)
			tejado(st, xf * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO), f + VUELO, w + VUELO, a, d["tejado"], techo, muro, ct, cm,
				false, detalle and ct == CAPAS["teja"])
			if detalle:
				cornisa(st, xf, w, f, a, d["muro"])
			campanario(st, xf, Vector3(0.0, 0.0, f + TORRE_SALIENTE - TORRE_LADO), d["torre"], muro, cm, techo, ct, detalle)
		_:
			var a: float = d["pared"]
			var y_bajo := 0.0
			if d.has("bajo"):
				# Bajo de mampostería con ladrillo y alto revocado.
				y_bajo = ALTO_BAJO
				caja(st, xf, Vector3(-w, 0.0, -f), Vector3(w, y_bajo, f), color(d["bajo"]), capa_de(d["bajo"]))
			# Lo hueco (`suelo_hueco`), solo en la malla de cerca.
			var y_h := suelo_hueco(tipo) if detalle else INF
			if detalle and d.has("soportal"):
				soportal(st, xf, w, f, a, muro, cm, y_h < INF)
			elif y_h == INF:
				caja(st, xf, Vector3(-w, y_bajo, -f), Vector3(w, a, f), muro, cm)
			elif y_h > y_bajo:
				caja(st, xf, Vector3(-w, y_bajo, -f), Vector3(w, y_h, f), muro, cm)
			if y_h < INF:
				casa_hueca(st, xf, tipo, w, f, a, float(d["tejado"]), muro, cm, y_h)
			tejado(st, xf, w + VUELO, f + VUELO, a, d["tejado"], techo, muro, ct, cm, bool(d.get("cuatro_aguas", false)),
				detalle and ct == CAPAS["teja"])
			if detalle:
				cornisa(st, xf, w, f, a, d["muro"])
	if detalle:
		var hs := huecos(tipo)
		for h in hs:
			pieza_hueco(st, xf, h, d["muro"], hs)


# ── Huecos ───────────────────────────────────────────────────────────────────────────────────────

## Desde qué altura es HUECA la casa (`"interior"`: muros con sus huecos abiertos de verdad y vacía por
## dentro): la cabaña entera; las de obra, la planta alta, sobre el bajo de mampostería o el soportal (por
## sus ventanas abiertas no se veía lo de fuera: el usuario, 14-11-2026). INF: maciza.
static func suelo_hueco(tipo: String) -> float:
	var d: Dictionary = TIPOS[tipo]
	if not d.has("interior"):
		return INF
	if d.has("soportal"):
		return SOPORTAL_ALTO
	if d.has("bajo"):
		return ALTO_BAJO
	return 0.0


## Los huecos de un tipo, en el plano local de la pieza. Cada uno: `clase` (ventana, tronera, ventanal,
## puerta), `centro` (pie del hueco en el plano del muro), `n` (normal del muro, hacia fuera), `ancho`,
## `alto`, `abierta` (contraventanas) y el muro que lo lleva (`medio_muro`, su media anchura a lo largo,
## y `alto_muro`) para comprobar que cabe.
func huecos(tipo: String) -> Array[Dictionary]:
	var d: Dictionary = TIPOS[tipo]
	var hu: Vector2 = d["huella"]
	var w := hu.x * 0.5
	var f := hu.y * 0.5
	var r: Array[Dictionary] = []
	var y_hueco := suelo_hueco(tipo)
	var hueco := func(clase: String, c: Vector3, n: Vector3, tam: Vector2, medio: float, alto_muro: float, abierta: bool) -> void:
		r.append({"clase": clase, "centro": c, "n": n, "ancho": tam.x, "alto": tam.y, "abierta": abierta, "real": c.y >= y_hueco - 0.01,
			"medio_muro": medio, "alto_muro": alto_muro})
	match tipo:
		"fuerte":
			# Portón hacia el pueblo (−z), en la cortina entre los dos baluartes de ese lado.
			var k := 5.0
			hueco.call("puerta", Vector3(0.0, 0.0, -f + k), Vector3.FORWARD, Vector2(2.4, 2.8), w - k - 4.95, d["terraza"], false)
		"torre":
			hueco.call("puerta", Vector3(0.0, 0.0, f), Vector3.BACK, Vector2(1.2, 2.2), w, d["pared"], false)
		"canon_costa", "muelle":
			pass
		"iglesia":
			var a: float = d["pared"]
			hueco.call("puerta", Vector3(0.0, 0.0, f + TORRE_SALIENTE), Vector3.BACK, Vector2(2.0, 3.6), 2.2, d["torre"], false)
			for x in [-w, w]:
				for z in [-f * 0.6, -f * 0.2, f * 0.2]:
					hueco.call("ventanal", Vector3(x, a * 0.4, z), Vector3(signf(x), 0, 0), Vector2(1.6, a * 0.4), f, a, false)
		_:
			var a: float = d["pared"]
			var almacen := tipo == "almacen"
			var puerta := Vector2(2.4, 3.2) if almacen else Vector2(1.2, 2.3)
			var plantas := maxi(1, int(a / 3.0))
			var n := maxi(1, int((hu.x - 2.0) / 2.6))
			for lado in [1.0, -1.0]:
				var nl := Vector3(0, 0, lado)
				# La casa grande abre su bajo a la calle con un soportal de tres arcos de medio punto: por
				# él se entra a la tienda, así que esa fachada no lleva puerta.
				var soportal: bool = d.has("soportal") and lado > 0.0
				if soportal:
					# Los arcos (la fachada la hace `soportal()`) y, al fondo del portal, la puerta de la casa tras cada uno.
					for k in 3:
						var xa := (k - 1) * (hu.x - 2.0) / 3.0
						hueco.call("arco", Vector3(xa, 0.0, f), nl, ARCO, w, a, false)
						hueco.call("puerta", Vector3(xa, 0.0, f - SOPORTAL_FONDO), nl, puerta, w, SOPORTAL_ALTO, false)
				else:
					hueco.call("puerta", Vector3(0.0, 0.0, lado * f), nl, puerta, w, a, false)
				if almacen:
					# Troneras altas, por encima del portón, a lo largo de toda la fachada.
					for k in n:
						var x := -w + 1.0 + (k + 0.5) * (hu.x - 2.0) / n
						hueco.call("tronera", Vector3(x, a - 1.5, lado * f), nl, TRONERA, w, a, false)
					continue
				var xs: Array = []
				if tipo == "casa_c":
					xs = [-(w - 1.2), w - 1.2]
				else:
					for k in n:
						xs.append(-w + 1.0 + (k + 0.5) * (hu.x - 2.0) / n)
				# Una fila por planta de ~3 m. En las de dos plantas el bajo es tienda o almacén: sus ventanas
				# van cerradas (de día se abrían las puertas, no las del almacén) y no pisan la puerta.
				for p in plantas:
					if p == 0 and soportal:
						continue
					for k in xs.size():
						var x: float = xs[k]
						if p == 0 and tipo != "casa_c" and absf(x) < puerta.x * 0.5 + VENTANA.x * 0.5 + 2.0 * MARCO + 0.2:
							continue
						# Unas abiertas y otras cerradas, siempre igual en cada casa (la malla es compartida).
						var abierta := (k + p * 2 + (1 if lado > 0.0 else 0)) % 3 != 0
						if p == 0 and tipo != "casa_c":
							abierta = false
						hueco.call("ventana", Vector3(x, 0.9 + p * 3.0, lado * f), nl, VENTANA, w, a, abierta)
	return r


## Las piezas de un hueco: fondo oscuro (o vidrio), hojas cerradas o abiertas contra el muro, marco de
## jambas y dintel que sobresale, y alféizar. Se montan en el plano del hueco (x a lo largo del muro, y
## hacia arriba desde el pie, z hacia fuera) con la misma `xf` de la pieza.
func pieza_hueco(st: SurfaceTool, xf: Transform3D, h: Dictionary, muro: String, todos: Array[Dictionary] = []) -> void:
	var n: Vector3 = h["n"]
	var g := xf * Transform3D(Basis(Vector3.UP.cross(n).normalized(), Vector3.UP, n), h["centro"])
	var aw: float = float(h["ancho"]) * 0.5
	var al: float = h["alto"]
	var clase: String = h["clase"]
	# El marco, de la fábrica del muro: piedra labrada en los de piedra, tabla en los de madera y
	# encalado en los revocados.
	if muro == "tablas":
		muro = "madera"
	var marco := "piedra" if muro == "piedra" else "madera" if muro == "madera" else "marco"
	var col_marco := color(marco).lightened(0.15) if marco == "piedra" else color(marco).darkened(0.2) if marco == "madera" else color(marco)
	var c_marco := capa_de(marco)
	if clase == "arco":
		return    # la fachada de arcos del soportal la hace `soportal()`
	# Detrás del hueco, el vidrio del ventanal o un INTERIOR (el shader dibuja una habitación con fondo,
	# capa 15): era una pantalla negra (el usuario, 8-11-2026). El alféizar, a ~0,9 m del suelo de su planta.
	if clase == "ventanal":
		cara(st, g, Vector3(-aw, 0.0, 0.01), Vector3(aw, al, 0.01), Vector3.BACK, color("vidrio"), 0)
	elif clase != "puerta" and not bool(h.get("real", false)):
		var grueso: float = GRUESO_MURO.get(muro, 0.45)
		var sala := sala_hueco(h, todos, grueso)
		vano_interior(st, g, aw, al, grueso, color(muro) if muro == "madera" else color("cornisa"), sala[0], sala[1], sala[2])
	match clase:
		"ventana":
			var col := color("contraventana")
			var cc := capa_de("contraventana")
			# El gozne de cada hoja, en el borde INTERIOR del marco (el del hueco); abierta, la hoja da la vuelta
			# y queda sobre la cara del marco (giraba desde su borde de fuera: el usuario, 8-11-2026).
			if bool(h["abierta"]):
				var delante := g * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, SALIENTE_MARCO))
				for s in [-1.0, 1.0]:
					hoja(st, delante, s * aw, s * aw, al, HOJA, col, cc)
			else:
				# En muro hueco, las hojas cierran sin rendija: por la de 1 cm entre las dos se veía una raya
				# de luz de dentro (14-11-2026).
				var junta := 0.0 if bool(h.get("real", false)) else 0.01
				hoja(st, g, -aw, aw - junta, al, HOJA, col, cc)
				hoja(st, g, aw, -(aw - junta), al, HOJA, col, cc)
		"ventanal":
			# Emplomado: un parteluz y dos travesaños de piedra o cal.
			caja(st, g, Vector3(-0.04, 0.0, 0.0), Vector3(0.04, al, 0.04), col_marco, c_marco)
			for y in [al / 3.0, al * 2.0 / 3.0]:
				caja(st, g, Vector3(-aw, y - 0.03, 0.0), Vector3(aw, y + 0.03, 0.04), col_marco, c_marco)
		"tronera":
			for x in [-aw / 3.0, aw / 3.0]:
				caja(st, g, Vector3(x - 0.02, 0.0, 0.0), Vector3(x + 0.02, al, 0.03), color("hierro"), 0)
		"puerta":
			var col := color("puerta")
			var cc := capa_de("puerta")
			if aw > 0.9:
				hoja(st, g, -aw, aw - 0.01, al, 0.04, col, cc)
				hoja(st, g, aw, -(aw - 0.01), al, 0.04, col.darkened(0.05), cc)
			else:
				hoja(st, g, -aw, 2.0 * aw, al, 0.04, col, cc)
	# Jambas y dintel.
	caja(st, g, Vector3(-aw - MARCO, 0.0, 0.0), Vector3(-aw, al, SALIENTE_MARCO), col_marco, c_marco)
	caja(st, g, Vector3(aw, 0.0, 0.0), Vector3(aw + MARCO, al, SALIENTE_MARCO), col_marco, c_marco)
	caja(st, g, Vector3(-aw - MARCO, al, 0.0), Vector3(aw + MARCO, al + MARCO + 0.02, SALIENTE_MARCO + 0.01), col_marco, c_marco)
	if clase != "puerta":
		var col_alf := color("madera").darkened(0.2) if muro == "madera" else color("piedra").lightened(0.1)
		caja(st, g, Vector3(-aw - MARCO - 0.03, -0.08, 0.0), Vector3(aw + MARCO + 0.03, 0.0, 0.12), col_alf,
			capa_de("madera") if muro == "madera" else capa_de("piedra"))


## La cornisa alrededor de lo alto del muro (`a`), de media planta `w` × `f`: cada escalón de `CORNISA`
## es un anillo de cuatro cajas que no se pisan (las de los lados largos llevan las esquinas). De cal en
## los muros de obra; de tabla en la casa de madera.
func cornisa(st: SurfaceTool, xf: Transform3D, w: float, f: float, a: float, muro: String) -> void:
	var madera := muro == "tablas" or muro == "madera"
	var col := color("madera").darkened(0.1) if madera else color("cornisa")
	var capa := capa_de("madera") if madera else capa_de("revoco_claro")
	var escalones: Array = []
	for e in CORNISA:
		escalones.append([e, col, capa])
	escalones.append([CORNISA_SOMBRA, Color(0.08, 0.06, 0.05), 0])
	for esc in escalones:
		var e: Vector3 = esc[0]
		var c: Color = esc[1]
		var cp: int = esc[2]
		var y0 := a + e.x
		var y1 := a + e.y
		var o := e.z
		caja(st, xf, Vector3(-w - o, y0, f), Vector3(w + o, y1, f + o), c, cp)
		caja(st, xf, Vector3(-w - o, y0, -f - o), Vector3(w + o, y1, -f), c, cp)
		caja(st, xf, Vector3(w, y0, -f), Vector3(w + o, y1, f), c.darkened(0.03), cp)
		caja(st, xf, Vector3(-w - o, y0, -f), Vector3(-w, y1, f), c.darkened(0.03), cp)


## Una hoja de contraventana o de puerta con la textura de la hoja ENTERA (UV de 0 a 1): caja con el
## gozne en `x_gozne` y ancho `ancho` (negativo: crece hacia −x, y la textura sale en espejo, con los
## goznes también en ese canto). Se construye en un espacio de 1 × 1 escalado a la hoja, así las UV que
## `tri` saca de los puntos sin transformar salen ya normalizadas.
static func hoja(st: SurfaceTool, g: Transform3D, x_gozne: float, ancho: float, alto: float, grueso: float, col: Color, capa: int) -> void:
	var s := g * Transform3D(Basis.from_scale(Vector3(ancho, alto, grueso)), Vector3(x_gozne, 0.0, 0.0))
	# La puerta lleva por dentro (la cara de −z, contra el muro) su otra textura, la de la manilla.
	var atras := int(CAPAS["puerta_dentro"]) if capa == int(CAPAS["puerta"]) else capa
	caja(st, s, Vector3.ZERO, Vector3.ONE, col, capa, atras)


## Cubierta de muelle sobre `xf` (x a lo ancho, z a lo largo desde la raíz, y = 0 la cubierta): tablones
## sueltos atravesados, cada uno con su veta a lo largo, un poco de juego en altura, largo y vuelta, y
## tres vigas debajo. El azar es fijo (semilla) para que el muelle no cambie de una carga a otra.
static func cubierta_muelle(st: SurfaceTool, xf: Transform3D, ancho: float, largo: float, col: Color, capa: int) -> void:
	var azar := RandomNumberGenerator.new()
	azar.seed = 1715
	var paso := TABLON.x + TABLON.z
	var n := int(largo / paso)
	var giro := Basis(Vector3.UP, PI * 0.5)
	for i in n:
		var z0 := (largo - n * paso) * 0.5 + i * paso
		var dy := azar.randf_range(-0.012, 0.004)
		var x0 := -ancho * 0.5 - azar.randf_range(0.0, 0.08)
		var x1 := ancho * 0.5 + azar.randf_range(0.0, 0.08)
		# La veta va a lo largo de la v de la textura: la caja se arma con su largo en z y se gira.
		var o := azar.randf_range(0.0, 3.0)
		var g := xf * Transform3D(giro.rotated(Vector3.UP, azar.randf_range(-0.012, 0.012)), Vector3(0.0, dy, z0 + TABLON.x * 0.5))
		g = g * Transform3D(Basis(), Vector3(0.0, 0.0, -o))
		var tono := col.darkened(azar.randf_range(-0.06, 0.12))
		caja(st, g, Vector3(-TABLON.x * 0.5, -TABLON.y, x0 + o), Vector3(TABLON.x * 0.5, 0.0, x1 + o), tono, capa)
	for x in [-ancho * 0.5 + 0.35, 0.0, ancho * 0.5 - 0.35]:
		caja(st, xf, Vector3(x - VIGA.x * 0.5, -TABLON.y - VIGA.y, 0.0), Vector3(x + VIGA.x * 0.5, -TABLON.y, largo),
			col.darkened(0.2), capa)


## Casa con SOPORTAL (casa B): el bajo se retira `SOPORTAL_FONDO` detrás de una fachada de tres arcos de
## medio punto y el piso de arriba vuela sobre el portal hasta la fachada; los lados del portal, cerrados.
## Las puertas de la casa, al fondo, las ponen sus huecos. Era un muro macizo con los arcos pintados de
## negro (el usuario, 8-11-2026). Medio ancho `w`, medio fondo `f`, alto `a`.
## Con `hueca`, el piso de arriba lo pone `casa_hueca` y aquí solo va el forjado sobre el portal.
func soportal(st: SurfaceTool, xf: Transform3D, w: float, f: float, a: float, muro: Color, cm: int, hueca := false) -> void:
	var p := SOPORTAL_FONDO
	var hp := SOPORTAL_ALTO
	var g := SOPORTAL_GRUESO
	caja(st, xf, Vector3(-w, 0.0, -f), Vector3(w, hp, f - p), muro, cm)
	if hueca:
		caja(st, xf, Vector3(-w + g, hp - 0.25, f - p), Vector3(w - g, hp, f - g), muro, cm)
	else:
		caja(st, xf, Vector3(-w, hp, -f), Vector3(w, a, f), muro, cm)
	caja(st, xf, Vector3(-w, 0.0, f - p), Vector3(-w + g, hp, f - g), muro.darkened(0.04), cm)
	caja(st, xf, Vector3(w - g, 0.0, f - p), Vector3(w, hp, f - g), muro.darkened(0.04), cm)
	# Suelo de losas.
	caja(st, xf, Vector3(-w + g, -0.04, f - p), Vector3(w - g, 0.0, f - g), color("piedra").lightened(0.05), capa_de("piedra"))
	# La fachada de arcos: un tramo de muro por arco, centrado en él, que llega hasta la mitad de la
	# distancia al vecino (o a la esquina).
	var xs: Array[float] = []
	for k in 3:
		xs.append((k - 1) * (2.0 * w - 2.0) / 3.0)
	var bordes: Array[float] = [-w, (xs[0] + xs[1]) * 0.5, (xs[1] + xs[2]) * 0.5, w]
	var aw := ARCO.x * 0.5
	for k in 3:
		var gm := xf * Transform3D(Basis(Vector3.RIGHT, Vector3.UP, Vector3.BACK), Vector3(xs[k], 0.0, f))
		muro_con_arco(st, gm, xs[k] - bordes[k], 0.0, hp, g, aw, 0.0, ARCO.y - aw, muro, cm, bordes[k + 1] - xs[k])


## La habitación que se ve por un hueco, en metros del hueco (x a lo largo del muro desde su centro, y desde
## el alféizar, z hacia dentro desde la cara de dentro del muro): `sala` = (x mín., x máx., fondo hasta la
## cara de dentro de la pared de enfrente, techo) y `enfrente` = (x de las dos primeras ventanas de esa pared
## en la misma planta —999 si no hay—, bits de cuáles están abiertas, suelo bajo el alféizar) y una tercera
## Color con las x de la tercera y la cuarta (en la casa B hay tres por planta y una desaparecía, 13-11-2026). La planta es la
## de 3 m en que cae el hueco. Así por una ventana se ve la de enfrente (el usuario, 8-11-2026).
static func sala_hueco(h: Dictionary, todos: Array[Dictionary], grueso: float) -> Array[Color]:
	var n: Vector3 = h["n"]
	var ex := Vector3.UP.cross(n).normalized()
	var c: Vector3 = h["centro"]
	var u := c.dot(ex)
	var medio: float = float(h["medio_muro"]) - grueso
	var fondo := 2.0 * absf(c.dot(n)) - 2.0 * grueso
	var suelo := fposmod(c.y, 3.0)
	var techo := minf(float(h["alto_muro"]), c.y - suelo + 3.0) - c.y
	var xs: Array[float] = []
	var bits := 0
	for o in todos:
		if o["clase"] != "ventana" or (o["n"] as Vector3).dot(n) > -0.99 or absf((o["centro"] as Vector3).y - c.y) > 0.1:
			continue
		if xs.size() >= 4:
			break
		if bool(o["abierta"]):
			bits |= 1 << xs.size()
		xs.append(((o["centro"] as Vector3) - c).dot(ex))
	while xs.size() < 4:
		xs.append(999.0)
	return [Color(-medio - u, medio - u, fondo, techo), Color(xs[0], xs[1], float(bits), suelo), Color(xs[2], xs[3], 0.0, 0.0)]


## Casa HUECA (la de madera, `"interior": true`): muros del grosor de su pared (`GRUESO_MURO`) con los
## huecos de sus ventanas abiertos de verdad, suelo de tablas, y por dentro se ve el entablado del tejado
## y los hastiales. Por una ventana se ve la de enfrente y lo de fuera (con la habitación pintada en el
## shader, al fondo había un plano con un degradado: el usuario, 13-11-2026). La puerta va cerrada sobre
## el muro. Los muros largos suben por dentro hasta el entablado (el alero arranca en lo alto del muro y
## sube hacia la cumbrera: quedaba una rendija entre los dos).
## Las de obra (14-11-2026), desde `y0` (`suelo_hueco`): por dentro, encaladas; con tejado a cuatro aguas
## los cuatro muros suben por dentro hasta los faldones.
func casa_hueca(st: SurfaceTool, xf: Transform3D, tipo: String, w: float, f: float, a: float, alto_tejado: float,
		muro: Color, cm: int, y0 := 0.0) -> void:
	var clave: String = "madera" if TIPOS[tipo]["muro"] in ["tablas", "madera"] else TIPOS[tipo]["muro"]
	var g: float = GRUESO_MURO.get(clave, 0.45)
	var col_dentro := muro if clave == "madera" else color("cornisa")
	var capa_dentro := cm if clave == "madera" else int(CAPAS["marco"])
	var hs := huecos(tipo)
	# El entablado bajo el tejado, a `s` m del centro hacia el alero (el tejado va con el vuelo). Con cuatro
	# aguas, los faldones de las puntas tienen su propio largo en planta (`e`, como en `tejado`).
	var fv := f + VUELO
	var wv := w + VUELO
	var cuatro := bool(TIPOS[tipo].get("cuatro_aguas", false))
	var e := minf(fv, wv)
	var bajo_tejado := func(s: float, largo: bool) -> float:
		if largo:
			return a + alto_tejado * (fv - s) / fv
		return a + alto_tejado * (wv - s) / e if cuatro else a
	for k in 4:
		var n: Vector3 = [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT][k]
		var ex := Vector3.UP.cross(n)
		var largo := k % 2 == 0
		var medio := w if largo else f - g
		var dist := f if largo else w
		var gm := xf * Transform3D(Basis(ex, Vector3.UP, n), n * dist)
		var agujeros: Array[Rect2] = []
		for h in hs:
			if (h["n"] as Vector3).dot(n) > 0.99 and h["clase"] in ["ventana", "tronera"] and bool(h["real"]):
				var c: Vector3 = h["centro"]
				agujeros.append(Rect2(c.dot(ex) - float(h["ancho"]) * 0.5, c.y, h["ancho"], h["alto"]))
		var y_fuera := float(bajo_tejado.call(dist, largo))
		var y_dentro := float(bajo_tejado.call(dist - g, largo))
		muro_con_huecos(st, gm, medio, y0, y_fuera, y_dentro, g, agujeros, muro, cm, col_dentro, capa_dentro)
	# Suelo de tablas, un pelo sobre el del zócalo (o el del bajo).
	caja_veta(st, xf, Vector3(-w + g, y0, -f + g), Vector3(w - g, y0 + 0.02, f - g), color("madera").darkened(0.1), capa_de("madera"))


## Muro de grosor `grueso` en el marco de `g` (cara de fuera en z = 0 mirando a +z, de `-medio` a `medio`
## en x) con agujeros rectangulares (en x a lo largo del muro e y): sus dos caras, los cantos de cada
## agujero y los testeros. Por fuera llega a `y_fuera` y por dentro a `y_dentro`; lo alto, inclinado.
static func muro_con_huecos(st: SurfaceTool, g: Transform3D, medio: float, y0: float, y_fuera: float, y_dentro: float,
		grueso: float, agujeros: Array[Rect2], col: Color, capa: int, col_dentro := Color(-1, -1, -1), capa_dentro := -1) -> void:
	# La cara de dentro y los cantos de los agujeros, con su acabado (cal en los de obra) o el del muro.
	if capa_dentro < 0:
		col_dentro = col
		capa_dentro = capa
	agujeros.sort_custom(func(p: Rect2, q: Rect2) -> bool: return p.position.x < q.position.x)
	const ARRIBA := INF
	var piezas: Array = []
	var x := -medio
	for r in agujeros:
		piezas.append([x, r.position.x, y0, ARRIBA])
		piezas.append([r.position.x, r.end.x, y0, r.position.y])
		piezas.append([r.position.x, r.end.x, r.end.y, ARRIBA])
		x = r.end.x
	piezas.append([x, medio, y0, ARRIBA])
	for cara in [[0.0, Vector3.BACK, y_fuera, col, capa], [-grueso, Vector3.FORWARD, y_dentro, col_dentro, capa_dentro]]:
		var z: float = cara[0]
		var yt: float = cara[2]
		for p in piezas:
			var y1: float = yt if p[3] == ARRIBA else p[3]
			if p[1] - p[0] < 1e-4 or y1 - p[2] < 1e-4:
				continue
			quad(st, g, Vector3(p[0], p[2], z), Vector3(p[1], p[2], z), Vector3(p[1], y1, z), Vector3(p[0], y1, z), cara[1], cara[3], cara[4])
	# Cantos de cada agujero: alféizar, dintel y jambas.
	var cd := col_dentro
	var kd := capa_dentro
	for r in agujeros:
		var x0 := r.position.x
		var x1 := r.end.x
		var ya := r.position.y
		var yb := r.end.y
		quad(st, g, Vector3(x0, ya, 0.0), Vector3(x1, ya, 0.0), Vector3(x1, ya, -grueso), Vector3(x0, ya, -grueso), Vector3.UP, cd.lightened(0.04), kd)
		quad(st, g, Vector3(x0, yb, 0.0), Vector3(x1, yb, 0.0), Vector3(x1, yb, -grueso), Vector3(x0, yb, -grueso), Vector3.DOWN, cd.darkened(0.15), kd)
		quad(st, g, Vector3(x0, ya, 0.0), Vector3(x0, yb, 0.0), Vector3(x0, yb, -grueso), Vector3(x0, ya, -grueso), Vector3.RIGHT, cd.darkened(0.08), kd)
		quad(st, g, Vector3(x1, ya, 0.0), Vector3(x1, yb, 0.0), Vector3(x1, yb, -grueso), Vector3(x1, ya, -grueso), Vector3.LEFT, cd.darkened(0.08), kd)
	# Lo alto (inclinado de fuera a dentro) y los testeros.
	quad(st, g, Vector3(-medio, y_fuera, 0.0), Vector3(medio, y_fuera, 0.0), Vector3(medio, y_dentro, -grueso), Vector3(-medio, y_dentro, -grueso),
		Vector3.UP, col, capa)
	for s: float in [-1.0, 1.0]:
		var p := [Vector3(s * medio, y0, 0.0), Vector3(s * medio, y_fuera, 0.0), Vector3(s * medio, y_dentro, -grueso), Vector3(s * medio, y0, -grueso)]
		quad(st, g, p[0], p[1], p[2], p[3], Vector3(s, 0.0, 0.0), col.darkened(0.06), capa)


## Lo que se ve por un hueco (ventana, tronera): un plano en el hueco con la capa INTERIOR, que el shader
## dibuja como el grosor del muro (las jambas del hueco) y una habitación detrás, con paredes encaladas,
## suelo y techo de madera (interior mapping). Sus UV son la posición en el hueco (m, x desde su centro, y
## desde el alféizar); UV2.y, el grosor de la pared (cm, en las decenas) y el alto del hueco (m, en las
## unidades), y el alfa del color, su medio ancho. Pared fina (< 10 cm): de tablas, y el color, el suyo.
static func vano_interior(st: SurfaceTool, g: Transform3D, aw: float, al: float, grueso: float, col: Color,
		sala := Color(-2.0, 2.0, 3.5, 2.0), enfrente := Color(999.0, 999.0, 0.0, 0.9), enfrente2 := Color(999.0, 999.0, 0.0, 0.0)) -> void:
	if st.get_custom_format(0) == SurfaceTool.CUSTOM_RGBA_FLOAT:
		st.set_custom(0, sala)
		st.set_custom(1, enfrente)
		st.set_custom(2, enfrente2)
	col.a = aw
	var datos := roundf(grueso * 100.0) * 10.0 + minf(al, 9.99)
	var p := [Vector3(-aw, 0.0, 0.01), Vector3(aw, 0.0, 0.01), Vector3(aw, al, 0.01), Vector3(-aw, al, 0.01)]
	var uv := [Vector2(-aw, 0.0), Vector2(aw, 0.0), Vector2(aw, al), Vector2(-aw, al)]
	var n := [Vector3.BACK, Vector3.BACK, Vector3.BACK]
	var c := int(CAPAS["interior"])
	tri_uv(st, g, [p[0], p[1], p[2]], [uv[0], uv[1], uv[2]], n, Vector3.BACK, col, c, datos)
	tri_uv(st, g, [p[0], p[2], p[3]], [uv[0], uv[2], uv[3]], n, Vector3.BACK, col, c, datos)


## Torre de la iglesia con su campanario, de base cuadrada (medio lado `TORRE_LADO`) centrada en `c`:
## fuste macizo, imposta, cuerpo de campanas abierto por un arco de medio punto en cada cara (muros con
## grueso: se ven las roscas y el antepecho) con la campana colgada de su yugo, cornisa a `alto` y
## chapitel de teja con su cruz. Sin `detalle` (la malla lejana) es la torre maciza con el chapitel.
func campanario(st: SurfaceTool, xf: Transform3D, c: Vector3, alto: float, muro: Color, cm: int, techo: Color, ct: int,
		detalle: bool) -> void:
	var tw := TORRE_LADO
	var yb := alto - CAMPANAS_ALTO
	var cal := color("cornisa")
	var cc := capa_de("revoco_claro")
	if not detalle:
		caja(st, xf, c + Vector3(-tw, 0.0, -tw), c + Vector3(tw, alto, tw), muro, cm)
		piramide(st, xf, c + Vector3(0.0, alto, 0.0), tw + 0.2, CHAPITEL, techo, ct)
		return
	caja(st, xf, c + Vector3(-tw, 0.0, -tw), c + Vector3(tw, yb, tw), muro, cm)
	# Imposta bajo el cuerpo de campanas (lo alto es su suelo, 5 cm sobre el fuste para no parpadear) y
	# cornisa encima (que es también su techo).
	caja(st, xf, c + Vector3(-tw - 0.1, yb - 0.25, -tw - 0.1), c + Vector3(tw + 0.1, yb + 0.05, tw + 0.1), cal, cc)
	caja(st, xf, c + Vector3(-tw - 0.15, alto - 0.3, -tw - 0.15), c + Vector3(tw + 0.15, alto, tw + 0.15), cal, cc)
	# Los cuatro muros con su arco: los de ±z de esquina a esquina, los de ±x entre ellos (sin solaparse).
	var g := CAMPANAS_GRUESO
	for k in 4:
		var n: Vector3 = [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT][k]
		var ex := Vector3.UP.cross(n)
		var medio := tw if k % 2 == 0 else tw - g
		var gm := xf * Transform3D(Basis(ex, Vector3.UP, n), c + n * tw)
		muro_con_arco(st, gm, medio, yb, alto - 0.3, g, CAMPANAS_ARCO, yb + CAMPANAS_ANTEPECHO,
			alto - 0.3 - 0.35 - CAMPANAS_ARCO, muro, cm)
	# Techo de tablas bajo la cornisa, sobre dos vigas de lado a lado (sin él se veía la cara de abajo de
	# la cornisa, lisa y oscura, y parecía un hueco).
	var dentro := tw - g
	var techo_y := alto - 0.3
	var tabla := color("madera")
	caja(st, xf, c + Vector3(-dentro, techo_y - 0.06, -dentro), c + Vector3(dentro, techo_y, dentro), tabla, capa_de("madera"))
	for x: float in [-0.8, 0.8]:
		caja(st, xf, c + Vector3(x - 0.09, techo_y - 0.28, -dentro), c + Vector3(x + 0.09, techo_y - 0.06, dentro),
			tabla.darkened(0.2), capa_de("madera"))
	# La campana, en un yugo de madera atornillado BAJO las dos vigas del techo (que sí entran en la piedra:
	# a su altura el muro ya está cerrado sobre el arco). De muro a muro, el yugo cruzaba por dentro de los
	# arcos de ±x y sus puntas quedaban en el aire (el usuario, 8-11-2026). La veta, a lo largo del tablón.
	var yugo := techo_y - 0.28 - YUGO_CANTO
	caja_veta(st, xf, c + Vector3(-1.05, yugo, -0.12), c + Vector3(1.05, yugo + YUGO_CANTO, 0.12),
		color("madera").darkened(0.15), capa_de("madera"))
	# Cuelga de sus ASAS (la corona, de una pieza con ella) metidas en el yugo: tocando el yugo solo con la
	# punta de la cúpula parecía flotar.
	var bronce := color("bronce")
	var cb := capa_de("bronce")
	campana(st, xf, c + Vector3(0.0, yugo - CAMPANA_ASAS, 0.0), bronce, cb)
	caja(st, xf, c + Vector3(-0.12, yugo - CAMPANA_ASAS - 0.04, -0.05), c + Vector3(0.12, yugo + 0.02, 0.05), bronce, cb)
	# Chapitel de teja en relieve, como los tejados de las casas: un cuatro aguas sin cumbrera (cuatro
	# faldones, caballete en las limatesas y bocas en el alero). Era una pirámide pintada (el usuario,
	# 7-11-2026).
	tejado(st, xf * Transform3D(Basis.IDENTITY, Vector3(c.x, 0.0, c.z)), tw + 0.2, tw + 0.2, alto, CHAPITEL, techo, muro, ct, cm,
		true, ct == CAPAS["teja"])
	# Cruz de hierro en la punta.
	var cima := c + Vector3(0.0, alto + CHAPITEL - 0.1, 0.0)
	caja(st, xf, cima + Vector3(-0.04, 0.0, -0.04), cima + Vector3(0.04, 1.1, 0.04), color("hierro"), 0)
	caja(st, xf, cima + Vector3(-0.3, 0.7, -0.04), cima + Vector3(0.3, 0.78, 0.04), color("hierro"), 0)


## Muro con un arco de medio punto pasante, en el marco de `g`: cara de fuera en z = 0 mirando a +z, de
## `-medio` a `medio` en x, de `y0` a `y1` en alto y `grueso` hacia −z. El vano va de lo alto del
## antepecho `ys` al arranque del arco y su medio círculo de radio `aw`; sus cantos (alféizar, jambas y
## rosca) se ven por dentro del vano.
static func muro_con_arco(st: SurfaceTool, g: Transform3D, medio: float, y0: float, y1: float, grueso: float, aw: float,
		ys: float, arranque: float, col: Color, capa: int, medio_d := -1.0) -> void:
	# `medio_d`: el muro a la derecha del arco, si no es igual que a la izquierda (`medio`).
	var md := medio if medio_d < 0.0 else medio_d
	const TRAMOS := 8
	var arco: Array[Vector2] = []
	for i in TRAMOS + 1:
		var a := PI * float(i) / TRAMOS
		arco.append(Vector2(cos(a) * aw, arranque + sin(a) * aw))
	for z: float in [0.0, -grueso]:
		var n := Vector3.BACK if z == 0.0 else Vector3.FORWARD
		quad(st, g, Vector3(-medio, y0, z), Vector3(-aw, y0, z), Vector3(-aw, y1, z), Vector3(-medio, y1, z), n, col, capa)
		quad(st, g, Vector3(aw, y0, z), Vector3(md, y0, z), Vector3(md, y1, z), Vector3(aw, y1, z), n, col, capa)
		quad(st, g, Vector3(-aw, y0, z), Vector3(aw, y0, z), Vector3(aw, ys, z), Vector3(-aw, ys, z), n, col, capa)
		for i in TRAMOS:
			var p := arco[i]
			var q := arco[i + 1]
			quad(st, g, Vector3(p.x, p.y, z), Vector3(q.x, q.y, z), Vector3(q.x, y1, z), Vector3(p.x, y1, z), n, col, capa)
	# Cantos del vano, mirando hacia dentro de él.
	quad(st, g, Vector3(-aw, ys, 0.0), Vector3(aw, ys, 0.0), Vector3(aw, ys, -grueso), Vector3(-aw, ys, -grueso), Vector3.UP, col.lightened(0.04), capa)
	for s: float in [-1.0, 1.0]:
		quad(st, g, Vector3(s * aw, ys, 0.0), Vector3(s * aw, arranque, 0.0), Vector3(s * aw, arranque, -grueso),
			Vector3(s * aw, ys, -grueso), Vector3(-s, 0.0, 0.0), col.darkened(0.08), capa)
		# Testeros del muro (en las esquinas de la torre).
		var lado := md if s > 0.0 else medio
		quad(st, g, Vector3(s * lado, y0, 0.0), Vector3(s * lado, y1, 0.0), Vector3(s * lado, y1, -grueso),
			Vector3(s * lado, y0, -grueso), Vector3(s, 0.0, 0.0), col.darkened(0.06), capa)
	for i in TRAMOS:
		var p := arco[i]
		var q := arco[i + 1]
		var centro := Vector2(0.0, arranque)
		var hacia := -((p + q) * 0.5 - centro).normalized()
		quad(st, g, Vector3(p.x, p.y, 0.0), Vector3(q.x, q.y, 0.0), Vector3(q.x, q.y, -grueso), Vector3(p.x, p.y, -grueso),
			Vector3(hacia.x, hacia.y, 0.0), col.darkened(0.12), capa)


## UV en metros de un triángulo proyectado en su propio plano (como las de `tri`).
static func _uv_plano(p: Array) -> Array:
	var a: Vector3 = p[0]
	var nf := ((p[1] as Vector3) - a).cross((p[2] as Vector3) - a)
	if nf.length_squared() < 1e-12:
		return [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	nf = nf.normalized()
	var tu := Vector3.UP.cross(nf)
	tu = Vector3.RIGHT if tu.length_squared() < 1e-6 else tu.normalized()
	var tv := nf.cross(tu)
	var r := []
	for q: Vector3 in p:
		r.append(Vector2(q.dot(tu), -q.dot(tv)))
	return r


## Campana de bronce colgada por la corona en `c`: torno de su perfil (fuera y dentro, con el borde del
## labio) y normales suavizadas por vértice.
static func campana(st: SurfaceTool, xf: Transform3D, c: Vector3, col: Color, capa := 0) -> void:
	const LADOS := 14
	# Perfil (radio, alto sobre el labio) de abajo arriba, de 1,0 m de alto y 0,6 de boca.
	var fuera: Array[Vector2] = [Vector2(0.6, 0.0), Vector2(0.585, 0.06), Vector2(0.5, 0.16), Vector2(0.42, 0.36),
		Vector2(0.38, 0.58), Vector2(0.36, 0.78), Vector2(0.3, 0.9), Vector2(0.17, 0.97), Vector2(0.0, 1.0)]
	var dentro: Array[Vector2] = []
	for p in fuera:
		dentro.append(Vector2(p.x * 0.88, 0.03 + p.y * 0.86))
	var base := c - Vector3(0.0, 1.0, 0.0)
	for capa_perfil in [[fuera, 1.0, col], [dentro, -1.0, col.darkened(0.45)]]:
		var perf: Array[Vector2] = capa_perfil[0]
		var signo: float = capa_perfil[1]
		var tono: Color = capa_perfil[2]
		# Normal 2D (radial, arriba) de cada punto: media de sus dos tramos, hacia fuera (o dentro).
		var nr: Array[Vector2] = []
		for i in perf.size():
			var t := perf[mini(i + 1, perf.size() - 1)] - perf[maxi(i - 1, 0)]
			nr.append(Vector2(t.y, -t.x).normalized() * signo)
		for i in perf.size() - 1:
			for k in LADOS:
				var a0 := TAU * k / LADOS
				var a1 := TAU * (k + 1) / LADOS
				var d0 := Vector3(cos(a0), 0.0, sin(a0))
				var d1 := Vector3(cos(a1), 0.0, sin(a1))
				var p := [base + d0 * perf[i].x + Vector3.UP * perf[i].y, base + d1 * perf[i].x + Vector3.UP * perf[i].y,
					base + d1 * perf[i + 1].x + Vector3.UP * perf[i + 1].y, base + d0 * perf[i + 1].x + Vector3.UP * perf[i + 1].y]
				var n := [d0 * nr[i].x + Vector3.UP * nr[i].y, d1 * nr[i].x + Vector3.UP * nr[i].y,
					d1 * nr[i + 1].x + Vector3.UP * nr[i + 1].y, d0 * nr[i + 1].x + Vector3.UP * nr[i + 1].y]
				var cara: Vector3 = ((n[0] as Vector3) + n[1] + n[2] + n[3]).normalized()
				tri_uv(st, xf, [p[0], p[1], p[2]], _uv_plano([p[0], p[1], p[2]]), [n[0], n[1], n[2]], cara, tono, capa)
				tri_uv(st, xf, [p[0], p[2], p[3]], _uv_plano([p[0], p[2], p[3]]), [n[0], n[2], n[3]], cara, tono, capa)
	# El labio: anillo entre la boca de fuera y la de dentro, mirando abajo.
	for k in LADOS:
		var a0 := TAU * k / LADOS
		var a1 := TAU * (k + 1) / LADOS
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		quad(st, xf, base + d0 * fuera[0].x, base + d1 * fuera[0].x, base + d1 * dentro[0].x + Vector3.UP * dentro[0].y,
			base + d0 * dentro[0].x + Vector3.UP * dentro[0].y, Vector3.DOWN, col.darkened(0.1), capa)


# ── Geometría ────────────────────────────────────────────────────────────────────────────────────
# Godot dibuja la cara cuyo (B−A)×(C−A) apunta EN CONTRA de la cámara (memoria caras-de-malla-en-godot):
# cada cara se da con su normal hacia fuera y aquí se ordena para que se vea desde ese lado.

## Cada triángulo lleva sus UV EN METROS, proyectadas en el plano de la propia cara (u horizontal a lo
## largo de la cara, v cuesta arriba): una arista mide lo mismo en UV que en el espacio, así la baldosa
## no se estira con el tamaño de la pieza ni en la pendiente del tejado. La escala de cada textura la pone
## el shader (`poblado.gdshader`). La CAPA de material (`CAPAS`) va en UV2.x; 0 es color liso.
static func tri(st: SurfaceTool, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, n: Vector3, col: Color, capa := 0) -> void:
	# El plano de la cara, de los puntos sin transformar (la transformación es rígida: no cambia medidas).
	# Sin área no se dibuja (un tejado sin cumbrera, como el chapitel, da cuadros con dos vértices iguales).
	var cr := (b - a).cross(c - a)
	if cr.length_squared() < 1e-12:
		return
	var nf := cr.normalized()
	if nf.dot(n) < 0.0:
		nf = -nf
	var tu := Vector3.UP.cross(nf)
	tu = Vector3.RIGHT if tu.length_squared() < 1e-6 else tu.normalized()
	var tv := nf.cross(tu)
	var pts := [[xf * a, Vector2(a.dot(tu), -a.dot(tv))], [xf * b, Vector2(b.dot(tu), -b.dot(tv))],
		[xf * c, Vector2(c.dot(tu), -c.dot(tv))]]
	var nn := (xf.basis * n).normalized()
	if ((pts[1][0] as Vector3) - pts[0][0]).cross((pts[2][0] as Vector3) - pts[0][0]).dot(nn) > 0.0:
		var t = pts[1]
		pts[1] = pts[2]
		pts[2] = t
	for p in pts:
		st.set_color(col)
		st.set_normal(nn)
		st.set_uv(p[1])
		st.set_uv2(Vector2(capa, 0.0))
		st.add_vertex(p[0])


static func quad(st: SurfaceTool, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color, capa := 0) -> void:
	tri(st, xf, a, b, c, n, col, capa)
	tri(st, xf, a, c, d, n, col, capa)


## Caja de `lo` a `hi`, con todas sus caras: la de abajo se ve en lo que vuela (dinteles, alféizares,
## parapetos) mirado desde abajo.
static func caja(st: SurfaceTool, xf: Transform3D, lo: Vector3, hi: Vector3, col: Color, capa := 0, capa_atras := -1) -> void:
	var x0 := lo.x
	var x1 := hi.x
	var y0 := lo.y
	var y1 := hi.y
	var z0 := lo.z
	var z1 := hi.z
	quad(st, xf, Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.UP, col.lightened(0.04), capa)
	quad(st, xf, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.BACK, col, capa)
	quad(st, xf, Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3.FORWARD, col,
		capa if capa_atras < 0 else capa_atras)
	quad(st, xf, Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3.RIGHT, col.darkened(0.06), capa)
	quad(st, xf, Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3.LEFT, col.darkened(0.06), capa)
	quad(st, xf, Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN, col.darkened(0.15), capa)


## Caja de madera con la VETA a lo largo de su lado mayor. Las texturas de madera llevan la veta en v
## (vertical en un muro): `tri` pone v cuesta arriba en cada cara, así que un tablón tumbado la llevaba
## atravesada. Se construye girado para que su lado mayor sea el «arriba» de las caras y se coloca con
## el giro inverso.
static func caja_veta(st: SurfaceTool, xf: Transform3D, lo: Vector3, hi: Vector3, col: Color, capa := 0) -> void:
	var d := hi - lo
	var giro := Basis.IDENTITY
	if d.x >= d.y and d.x >= d.z:
		giro = Basis(Vector3.BACK, -PI * 0.5)     # el y del tablón va a lo largo de x
	elif d.z >= d.y:
		giro = Basis(Vector3.RIGHT, PI * 0.5)     # el y del tablón va a lo largo de z
	var inv := giro.inverse()
	var a := inv * lo
	var b := inv * hi
	caja(st, xf * Transform3D(giro, Vector3.ZERO), a.min(b), a.max(b), col, capa)


## Un vano (puerta, ventana): un rectángulo plano de `lo` a `hi` con normal `n`.
static func cara(st: SurfaceTool, xf: Transform3D, lo: Vector3, hi: Vector3, n: Vector3, col: Color, capa := 0) -> void:
	if absf(n.z) > 0.5:
		quad(st, xf, Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z), n, col, capa)
	else:
		quad(st, xf, Vector3(lo.x, lo.y, lo.z), Vector3(lo.x, lo.y, hi.z), Vector3(lo.x, hi.y, hi.z), Vector3(lo.x, hi.y, lo.z), n, col, capa)


## Tejado a dos aguas con la cumbrera a lo largo de x, alero incluido: media anchura `w`, medio fondo
## `f`, arranque a `y0` y cumbrera `alto` más arriba. Los hastiales llevan el color y la capa del muro.
## Con `cuatro_aguas` la cumbrera se acorta `f` por cada punta y los hastiales pasan a ser faldones de
## teja con la misma pendiente (limatesas a 45° en planta).
static func tejado(st: SurfaceTool, xf: Transform3D, w: float, f: float, y0: float, alto: float, col: Color, muro: Color,
		capa := 0, capa_muro := 0, cuatro_aguas := false, relieve := false) -> void:
	var a := Vector3(-w, y0, -f)
	var b := Vector3(w, y0, -f)
	var c := Vector3(w, y0, f)
	var d := Vector3(-w, y0, f)
	var e := minf(f, w) if cuatro_aguas else 0.0
	var r0 := Vector3(-w + e, y0 + alto, 0.0)
	var r1 := Vector3(w - e, y0 + alto, 0.0)
	var n_d := Vector3(0.0, f, alto).normalized()
	var n_a := Vector3(0.0, f, -alto).normalized()
	var n_c := Vector3(alto, e, 0.0).normalized()
	var n_b := Vector3(-alto, e, 0.0).normalized()
	if relieve:
		var rampa := Vector2(f, alto).length()
		faldon_teja(st, xf, d, Vector3.RIGHT, Vector3(0.0, alto, -f) / rampa, n_d, 2.0 * w, rampa, e, e, col, capa)
		faldon_teja(st, xf, b, Vector3.LEFT, Vector3(0.0, alto, f) / rampa, n_a, 2.0 * w, rampa, e, e, col.darkened(0.05), capa)
		if cuatro_aguas:
			var rh := Vector2(e, alto).length()
			faldon_teja(st, xf, c, Vector3.FORWARD, Vector3(-e, alto, 0.0) / rh, n_c, 2.0 * f, rh, f, f, col.darkened(0.03), capa)
			faldon_teja(st, xf, a, Vector3.BACK, Vector3(e, alto, 0.0) / rh, n_b, 2.0 * f, rh, f, f, col.darkened(0.03), capa)
			# El caballete de cada caída baja por la limatesa hasta la misma esquina del alero y arranca
			# con una teja de punta cerrada, alineada con las bocas de los dos aleros: así se hace en los
			# tejados de verdad (teja de arranque o «hip starter»).
			for lima in [[c, r1, n_d + n_c], [b, r1, n_a + n_c], [a, r0, n_a + n_b], [d, r0, n_d + n_b]]:
				caballete(st, xf, lima[0], lima[1], lima[2], col.darkened(0.08), capa, true, true, ARRANQUE)
		if r0.distance_to(r1) > 0.01:
			caballete(st, xf, r0, r1, Vector3.UP, col.darkened(0.08), capa)
	else:
		quad(st, xf, d, c, r1, r0, n_d, col, capa)
		quad(st, xf, a, b, r1, r0, n_a, col.darkened(0.05), capa)
	# Por debajo: el entablado que se ve bajo el alero. Sin él, Godot no dibuja la cara de atrás y el
	# tejado desaparece mirado desde la calle o desde la cubierta de un barco.
	var bajo := Color(0.33, 0.25, 0.18)
	var cm := int(CAPAS["madera"])
	quad(st, xf, d, c, r1, r0, -n_d, bajo, cm)
	quad(st, xf, a, b, r1, r0, -n_a, bajo, cm)
	if cuatro_aguas:
		if not relieve:
			tri(st, xf, b, c, r1, n_c, col.darkened(0.03), capa)
			tri(st, xf, a, d, r0, n_b, col.darkened(0.03), capa)
		tri(st, xf, b, c, r1, -n_c, bajo, cm)
		tri(st, xf, a, d, r0, -n_b, bajo, cm)
	else:
		# El hastial, en el PLANO DEL MURO (`w`, `f` llevan el vuelo del alero): sube recto hasta la
		# cumbrera y el tejado vuela por encima. En el borde del alero, el muro asomaba 20 cm (el usuario,
		# 7-11-2026). Pentágono: lo alto del muro, el faldón donde corta el plano del muro y la cumbrera.
		var wm := w - VUELO
		var fm := f - VUELO
		var h_borde := y0 + alto * VUELO / f
		for lado: float in [1.0, -1.0]:
			var x := lado * wm
			var pts := [Vector3(x, y0, -fm), Vector3(x, y0, fm), Vector3(x, h_borde, fm), Vector3(x, y0 + alto, 0.0),
				Vector3(x, h_borde, -fm)]
			for i in range(1, pts.size() - 1):
				tri(st, xf, pts[0], pts[i], pts[i + 1], Vector3(lado, 0.0, 0.0), muro, capa_muro)
				# Y por dentro (se ve en la casa hueca; en las macizas no estorba).
				tri(st, xf, pts[0], pts[i], pts[i + 1], Vector3(-lado, 0.0, 0.0), muro.darkened(0.1), capa_muro)


## Teja árabe en relieve (m), medida sobre `meshy_teja_arabe`: 7 canales y 7 hiladas por imagen, con el
## hueco de musgo entre canales y el pie de cada hilada a 0,128 de la imagen. Todas las medidas de la teja
## se dieron a una baldosa de 4 m (canal de 57 cm, el doble que la real: se pidió grande para verla de
## lejos el 6-11-2026) y van por `TEJA_ESCALA`: el 8-11-2026 el usuario la quiso del tamaño REAL (teja de
## la época: 40-50 cm de largo, unos 20 de ancho en la boca, 8-9 de flecha) y el caballete con ella.
## Con 1,9 m la cobija mide 24 cm de ancho y 8,6 de flecha, y la hilada 27 cm.
const TEJA_BALDOSA := 1.9
const TEJA_ESCALA := TEJA_BALDOSA / 4.0
const TEJA_CANAL := TEJA_BALDOSA / 7.0
const TEJA_HILADA := TEJA_BALDOSA / 7.0
const TEJA_FASE := 0.128 * TEJA_BALDOSA
## Sección de la canal: medio OCTÓGONO con los vértices (180°, 135°, 90°, 45°, 0°) sobre una elipse de
## semiejes (ancho, alto), más baja que ancha y más estrecha que la canal: entre canal y canal queda un
## hueco llano de musgo. Lo eligió el usuario el 7-11-2026 tras probar el medio hexágono regular
## (25 cm de alto, demasiado).
const TEJA_SEMIEJE := Vector2(0.25, 0.18) * TEJA_ESCALA
const TEJA_ANGULOS: Array[float] = [180.0, 135.0, 90.0, 45.0, 0.0]
## Caballete (cumbrera y limatesas) con la misma forma que la canal: medio octógono elíptico de
## semiejes (ancho, alto), centrado `CABALLETE_CENTRO` m por debajo de la arista. Algo mayor que la canal
## para tapar las bocas de arriba (en el almacén, la más empinada, la canal asoma a 0,19 m).
const CABALLETE_SEMIEJE := Vector2(0.34, 0.27) * TEJA_ESCALA
const CABALLETE_CENTRO := -0.05 * TEJA_ESCALA
## Teja de arranque del caballete de la caída, en el alero (m a lo largo de la limatesa): el caballete
## se cierra en una punta redondeada (un cuarto de elipse) que llega a la esquina, alineada con las
## bocas de los aleros. Las tejas de cada faldón llegan a la limatesa cortadas a inglete.
const ARRANQUE := 0.18 * TEJA_ESCALA
## Lo que queda entre la última cobija y el borde del faldón en un hastial (m).
const HASTIAL_MARGEN := 0.03 * TEJA_ESCALA
## Dónde acaban las bocas del alero junto a la esquina (m por el alero desde el vértice): bajo la teja
## de arranque, donde ya tiene todo su ancho.
const BOCAS_ESQUINA := 0.25 * TEJA_ESCALA


## La sección del caballete (lado, alto respecto de la arista): los 5 vértices del medio octógono.
static func seccion_caballete() -> Array[Vector2]:
	var r: Array[Vector2] = []
	for ang in TEJA_ANGULOS:
		var t := deg_to_rad(ang)
		r.append(Vector2(CABALLETE_SEMIEJE.x * cos(t), CABALLETE_CENTRO + CABALLETE_SEMIEJE.y * sin(t)))
	return r


## Reparto de canales de un faldón de `largo` m de alero: (posición del primer hueco, ancho de canal).
## Cabe un número entero de canales de esquina a esquina, con el centro de una cobija en cada vértice:
## así la banda de bocas de cada alero acaba en media cobija y las dos mitades, perpendiculares, hacen
## la teja de la esquina (lo pidió el usuario el 7-11-2026). El ancho se aparta poco del del dibujo.
## Con `hastiales` (dos aguas), los extremos acaban en una cobija ENTERA justo dentro del borde
## (`HASTIAL_MARGEN`); con media cobija en cada punta se veía la teja partida (el usuario, 7-11-2026).
static func canales_faldon(largo: float, hastiales := false) -> Vector2:
	if hastiales:
		var c0 := TEJA_SEMIEJE.x + HASTIAL_MARGEN
		var tramo := largo - 2.0 * c0
		var nh := maxi(1, roundi(tramo / TEJA_CANAL))
		var ah := tramo / nh
		return Vector2(c0 - ah * 0.5, ah)
	var n := maxi(1, roundi(largo / TEJA_CANAL))
	var ancho := largo / n
	return Vector2(ancho * 0.5, ancho)


## Alto de la canal a `x` del primer hueco (el hueco cae en x = 0 y en cada `TEJA_CANAL`): llano en el
## hueco y medio octógono elíptico centrado en la canal.
static func _perfil_teja(x: float, canal := TEJA_CANAL) -> float:
	var d := fposmod(x, canal) - canal * 0.5
	if absf(d) >= TEJA_SEMIEJE.x:
		return 0.0
	for i in TEJA_ANGULOS.size() - 1:
		var x0 := TEJA_SEMIEJE.x * cos(deg_to_rad(TEJA_ANGULOS[i]))
		var x1 := TEJA_SEMIEJE.x * cos(deg_to_rad(TEJA_ANGULOS[i + 1]))
		if d <= x1:
			var h0 := TEJA_SEMIEJE.y * sin(deg_to_rad(TEJA_ANGULOS[i]))
			var h1 := TEJA_SEMIEJE.y * sin(deg_to_rad(TEJA_ANGULOS[i + 1]))
			return lerpf(h0, h1, (d - x0) / (x1 - x0))
	return 0.0


## Un faldón de teja árabe en relieve. `o` es la esquina izquierda del alero, `e` la dirección del alero
## (`largo` m), `s` cuesta arriba (`rampa` m hasta la cumbrera) y `n` la normal del faldón. `ins_i` y
## `ins_d` (m de alero) recortan la parte alta por las limatesas: en `x` la teja llega a
## `rampa · x / ins_i`; 0 es hastial (llega arriba entera). Las canales caen en las columnas del dibujo
## (UV del faldón plano, no de cada faceta). Cada tira de la canal va de una pieza del alero a la
## cumbrera, con vértices solo abajo y arriba: el solape de las hiladas lo hacen las normales del shader
## (con un escalón por hilada eran ~70 triángulos por m²; lo pidió el usuario el 7-11-2026).
static func faldon_teja(st: SurfaceTool, xf: Transform3D, o: Vector3, e: Vector3, s: Vector3, n: Vector3, largo: float,
		rampa: float, ins_i: float, ins_d: float, col: Color, capa: int) -> void:
	var reparto := canales_faldon(largo, ins_i <= 0.0 and ins_d <= 0.0)
	var x0 := reparto.x
	var ancho := reparto.y
	var xs: Array[float] = [0.0, largo]
	# Los quiebros de la limatesa (donde la teja deja de subir entera) y los vértices del medio octógono
	# de cada canal (también los de la canal partida antes de x0).
	var cortes: Array[float] = [ins_i, largo - ins_d]
	if ins_i > 0.0:
		cortes.append(BOCAS_ESQUINA)
	if ins_d > 0.0:
		cortes.append(largo - BOCAS_ESQUINA)
	for x in cortes:
		if x > 1e-3 and x < largo - 1e-3:
			xs.append(x)
	var k := -1
	while x0 + k * ancho < largo:
		for ang in TEJA_ANGULOS:
			var x: float = x0 + (k + 0.5) * ancho + TEJA_SEMIEJE.x * cos(deg_to_rad(ang))
			if x > 1e-3 and x < largo - 1e-3:
				xs.append(x)
		k += 1
	xs.sort()
	var hasta := func(x: float) -> float:
		var v := rampa
		if ins_i > 0.0:
			v = minf(v, rampa * x / ins_i)
		if ins_d > 0.0:
			v = minf(v, rampa * (largo - x) / ins_d)
		return maxf(v, 0.0)
	# La teja arranca en el alero en todo el faldón: junto a la limatesa llega a la esquina cortada a
	# inglete (hasta), como en los tejados de verdad.
	var desde := func(_x: float) -> float:
		return 0.0
	var punto := func(x: float, v: float, h: float) -> Vector3:
		return o + e * x + s * v + n * h
	# A lo ancho, la textura se estira con la canal del faldón para que su dibujo siga casando con el
	# relieve (el ancho del faldón se aparta poco del del dibujo).
	var estira := TEJA_CANAL / ancho
	var uv := func(x: float, v: float) -> Vector2:
		return Vector2((x - x0) * estira + TEJA_FASE, TEJA_FASE - v)
	# Normales de elipse: cada vértice del medio octógono mira como la elipse que lo circunscribe, así la
	# canal se ve redonda y no facetada; tumbada en su arranque. El hueco llano entre canales, la del
	# faldón: en el arranque de cada canal hay dos normales, y la tira dice de cuál es.
	var normal := func(x: float, canal: float, llano: bool) -> Vector3:
		if llano:
			return n
		var d := clampf((x - x0 - (canal + 0.5) * ancho) / TEJA_SEMIEJE.x, -1.0, 1.0)
		var th := acos(d)
		return (e * (cos(th) / TEJA_SEMIEJE.x) + n * (sin(th) / TEJA_SEMIEJE.y)).normalized()
	var sombra := col.darkened(0.7)
	for i in xs.size() - 1:
		var xa: float = xs[i]
		var xb: float = xs[i + 1]
		# Junto a una limatesa, lo que tapa la teja de arranque (la cobija del vértice, `BOCAS_ESQUINA` a
		# cada lado) va llano: su cresta asomaba por la punta redondeada del arranque.
		var bajo_arranque := (ins_i > 0.0 and xb <= BOCAS_ESQUINA + 1e-4) or (ins_d > 0.0 and xa >= largo - BOCAS_ESQUINA - 1e-4)
		var ha := 0.0 if bajo_arranque else _perfil_teja(xa - x0, ancho)
		var hb := 0.0 if bajo_arranque else _perfil_teja(xb - x0, ancho)
		var medio := (xa + xb) * 0.5 - x0
		var canal := floorf(medio / ancho)
		var llano := bajo_arranque or absf(medio - (canal + 0.5) * ancho) >= TEJA_SEMIEJE.x
		var na: Vector3 = normal.call(xa, canal, llano)
		var nb: Vector3 = normal.call(xb, canal, llano)
		var va: float = hasta.call(xa)
		var vb: float = hasta.call(xb)
		var a0 := minf(float(desde.call(xa)), va)
		var b0 := minf(float(desde.call(xb)), vb)
		if va - a0 < 1e-4 and vb - b0 < 1e-4:
			continue
		var pa0: Vector3 = punto.call(xa, a0, ha)
		var pb0: Vector3 = punto.call(xb, b0, hb)
		var pb1: Vector3 = punto.call(xb, vb, hb)
		var pa1: Vector3 = punto.call(xa, va, ha)
		tri_uv(st, xf, [pa0, pb0, pb1], [uv.call(xa, a0), uv.call(xb, b0), uv.call(xb, vb)], [na, nb, nb], n, col, capa)
		tri_uv(st, xf, [pa0, pb1, pa1], [uv.call(xa, a0), uv.call(xb, vb), uv.call(xa, va)], [na, nb, na], n, col, capa)
		# El canto del alero (o del corte de la esquina), del faldón a la teja: se ve por la boca de la
		# cobija (la banda de testas va delante) y hace de su sombra.
		if ha + hb > 1e-4:
			var q0: Vector3 = punto.call(xa, a0, 0.0)
			var q1: Vector3 = punto.call(xb, b0, 0.0)
			var u0: Vector2 = uv.call(xa, a0)
			var u1: Vector2 = uv.call(xb, b0)
			tri_uv(st, xf, [q0, q1, pb0], [u0, u1, u1], [-s, -s, -s], -s, sombra, capa)
			tri_uv(st, xf, [q0, pb0, pa0], [u0, u1, u0], [-s, -s, -s], -s, sombra, capa)
	# Las bocas del alero: UNA banda a todo lo largo, un pelo por delante del canto, con la imagen de un
	# periodo de canal repetida (cobija sobre cada canal del relieve, canal boca arriba en cada hueco).
	var ct := int(CAPAS["testa"])
	var vb := -TESTA_SEPARACION
	var y0 := TESTA_BAJO
	var y1 := TESTA_BAJO + TESTA_ALTO
	# La banda sigue recta y, junto a una limatesa, acaba con un corte en DIAGONAL: abajo llega al vértice
	# y se une con la del otro alero; arriba se retira `BOCAS_ESQUINA`, bajo la teja de arranque (si
	# llega, la media cobija asoma a los lados de su punta; cortada en vertical, quedaba un hueco entre
	# las dos hileras). Las UV salen de la posición, así que el trapecio no deforma la imagen.
	var xi_t := BOCAS_ESQUINA if ins_i > 0.0 else 0.0
	var xd_t := largo - BOCAS_ESQUINA if ins_d > 0.0 else largo
	var b00: Vector3 = punto.call(0.0, vb, y0)
	var b10: Vector3 = punto.call(largo, vb, y0)
	var b11: Vector3 = punto.call(xd_t, vb, y1)
	var b01: Vector3 = punto.call(xi_t, vb, y1)
	var w00 := Vector2((0.0 - x0) / ancho, 1.0)
	var w10 := Vector2((largo - x0) / ancho, 1.0)
	var w11 := Vector2((xd_t - x0) / ancho, 0.0)
	var w01 := Vector2((xi_t - x0) / ancho, 0.0)
	tri_uv(st, xf, [b00, b10, b11], [w00, w10, w11], [-s, -s, -s], -s, col, ct)
	tri_uv(st, xf, [b00, b11, b01], [w00, w11, w01], [-s, -s, -s], -s, col, ct)
	# Hastiales: el canto del faldón a lo largo de la cuesta, de una pieza.
	for lado in [[0.0, ins_i, -e], [largo, ins_d, e]]:
		if float(lado[1]) > 0.0:
			continue
		var x: float = lado[0]
		var h := _perfil_teja(x - x0, ancho)
		if h < 1e-4:
			continue
		var hacia: Vector3 = lado[2]
		var p0: Vector3 = punto.call(x, 0.0, 0.0)
		var p1: Vector3 = punto.call(x, rampa, 0.0)
		var p2: Vector3 = punto.call(x, rampa, h)
		var p3: Vector3 = punto.call(x, 0.0, h)
		var w0 := Vector2(TEJA_FASE, TEJA_FASE)
		var w1 := Vector2(TEJA_FASE, TEJA_FASE - rampa)
		var c2 := col.darkened(0.2)
		tri_uv(st, xf, [p0, p1, p2], [w0, w1, w1 + Vector2(0.1, 0)], [hacia, hacia, hacia], hacia, c2, capa)
		tri_uv(st, xf, [p0, p2, p3], [w0, w1 + Vector2(0.1, 0), w0 + Vector2(0.1, 0)], [hacia, hacia, hacia], hacia, c2, capa)


## Caballete de tejas (cumbrera o limatesa) de `p0` a `p1`, con `arriba` como lomo, y sus dos testas.
## `testa_ini`/`testa_fin`: si cierra cada punta con su testa y su boca (no en las uniones de un
## caballete hecho a tramos, como la curva de la esquina).
static func caballete(st: SurfaceTool, xf: Transform3D, p0: Vector3, p1: Vector3, arriba: Vector3, col: Color, capa: int,
		testa_ini := true, testa_fin := true, arranque := 0.0) -> void:
	# Con `arranque`, el primer tramo es la teja de arranque: su punta, cerrada y redondeada (un cuarto
	# de elipse que encoge la sección), acaba en `p0`.
	var punta := p0
	if arranque > 0.0:
		p0 = p0 + (p1 - p0).normalized() * arranque
		testa_ini = false
	var largo := p0.distance_to(p1)
	var a := (p1 - p0) / largo
	var u := (arriba - a * arriba.dot(a)).normalized()
	var lado := u.cross(a)
	var q := func(p: Vector3, c: Vector2) -> Vector3:
		return p + lado * c.x + u * c.y
	var centro := TEJA_FASE + TEJA_CANAL * 0.5
	# La textura del caballete es la de UNA cobija ajustada a su ancho: en metros, el caballete (más ancho
	# que la columna del dibujo) llevaba el musgo de los lados (el usuario, 8-11-2026).
	var ku := TEJA_SEMIEJE.x / CABALLETE_SEMIEJE.x
	var sec := seccion_caballete()
	# Normales de elipse en cada vértice, como en las canales: redondo, no facetado.
	var nor: Array[Vector3] = []
	for ang in TEJA_ANGULOS:
		var t := deg_to_rad(ang)
		var n2 := Vector2(cos(t) / CABALLETE_SEMIEJE.x, sin(t) / CABALLETE_SEMIEJE.y).normalized()
		nor.append(lado * n2.x + u * n2.y)
	for i in sec.size() - 1:
		var c0 := sec[i]
		var c1 := sec[i + 1]
		var cara := (nor[i] + nor[i + 1]).normalized()
		var uvs := [Vector2(centro + c0.x * ku, TEJA_FASE), Vector2(centro + c0.x * ku, TEJA_FASE - largo),
			Vector2(centro + c1.x * ku, TEJA_FASE - largo), Vector2(centro + c1.x * ku, TEJA_FASE)]
		var pts := [q.call(p0, c0), q.call(p1, c0), q.call(p1, c1), q.call(p0, c1)]
		tri_uv(st, xf, [pts[0], pts[1], pts[2]], [uvs[0], uvs[1], uvs[2]], [nor[i], nor[i], nor[i + 1]], cara, col, capa)
		tri_uv(st, xf, [pts[0], pts[2], pts[3]], [uvs[0], uvs[2], uvs[3]], [nor[i], nor[i + 1], nor[i + 1]], cara, col, capa)
	# Por debajo, de arranque a arranque: en la punta de la esquina el caballete vuela sobre el corte y,
	# abierto, se veía hueco desde la calle.
	var b0: Vector3 = q.call(p0, sec[0])
	var b1: Vector3 = q.call(p1, sec[0])
	var b2: Vector3 = q.call(p1, sec[sec.size() - 1])
	var b3: Vector3 = q.call(p0, sec[sec.size() - 1])
	var bajo_uv := [Vector2(centro + sec[0].x * ku, TEJA_FASE), Vector2(centro + sec[0].x * ku, TEJA_FASE - largo),
		Vector2(centro - sec[0].x * ku, TEJA_FASE - largo), Vector2(centro - sec[0].x * ku, TEJA_FASE)]
	tri_uv(st, xf, [b0, b1, b2], [bajo_uv[0], bajo_uv[1], bajo_uv[2]], [-u, -u, -u], -u, col.darkened(0.5), capa)
	tri_uv(st, xf, [b0, b2, b3], [bajo_uv[0], bajo_uv[2], bajo_uv[3]], [-u, -u, -u], -u, col.darkened(0.5), capa)
	if arranque > 0.0:
		# La punta de la teja de arranque: anillos de la sección que encogen hacia su centro mientras
		# avanzan hasta `punta`, con normales que van girando hacia delante. Cerrada también por debajo.
		const ANILLOS := 4
		var anillos: Array = []
		for j in ANILLOS + 1:
			var th := PI * 0.5 * j / ANILLOS
			var cen := p0 - a * (arranque * sin(th))
			var esc := cos(th)
			var ani: Array = []
			for i in sec.size():
				var c := Vector2(sec[i].x * esc, CABALLETE_CENTRO + (sec[i].y - CABALLETE_CENTRO) * esc)
				ani.append([q.call(cen, c), (nor[i] * cos(th) - a * sin(th)).normalized(),
					Vector2(centro + sec[i].x * esc * ku, TEJA_FASE + arranque * sin(th))])
			anillos.append(ani)
		for j in ANILLOS:
			var r0: Array = anillos[j]
			var r1: Array = anillos[j + 1]
			for i in sec.size() - 1:
				var p00: Array = r0[i]
				var p01: Array = r0[i + 1]
				var p10: Array = r1[i]
				var p11: Array = r1[i + 1]
				var cara := ((p00[1] as Vector3) + (p11[1] as Vector3)).normalized()
				tri_uv(st, xf, [p00[0], p10[0], p11[0]], [p00[2], p10[2], p11[2]], [p00[1], p10[1], p11[1]], cara, col, capa)
				tri_uv(st, xf, [p00[0], p11[0], p01[0]], [p00[2], p11[2], p01[2]], [p00[1], p11[1], p01[1]], cara, col, capa)
			var ultimo := sec.size() - 1
			tri_uv(st, xf, [r0[0][0], r1[0][0], r1[ultimo][0]], [r0[0][2], r1[0][2], r1[ultimo][2]], [-u, -u, -u], -u,
				col.darkened(0.5), capa)
			tri_uv(st, xf, [r0[0][0], r1[ultimo][0], r0[ultimo][0]], [r0[0][2], r1[ultimo][2], r0[ultimo][2]], [-u, -u, -u], -u,
				col.darkened(0.5), capa)
	# Testas: abanico desde el centro de la elipse.
	var testas: Array = []
	if testa_ini:
		testas.append([p0, -a])
	if testa_fin:
		testas.append([p1, a])
	for testa in testas:
		var p: Vector3 = testa[0]
		var t: Vector3 = testa[1]
		var oscuro := col.darkened(0.3)
		var c_t: Vector3 = q.call(p, Vector2(0.0, CABALLETE_CENTRO))
		var u_c := Vector2(centro, TEJA_FASE - CABALLETE_CENTRO)
		for i in sec.size() - 1:
			tri_uv(st, xf, [c_t, q.call(p, sec[i]), q.call(p, sec[i + 1])],
				[u_c, Vector2(centro + sec[i].x * ku, TEJA_FASE - sec[i].y), Vector2(centro + sec[i + 1].x * ku, TEJA_FASE - sec[i + 1].y)],
				[t, t, t], t, oscuro, capa)
		# La boca de la cobija delante (la testa oscura queda como su sombra de dentro): solo el trozo
		# de la banda de testas que lleva la cobija, ajustado a la sección del caballete.
		var ct := int(CAPAS["testa"])
		var fuera := p + t * TESTA_SEPARACION
		var ua := 0.5 - TESTA_COBIJA * 0.5
		var ub := 0.5 + TESTA_COBIJA * 0.5
		# La base de la cobija en la imagen (v = 0 es su lomo).
		var vb := (TESTA_BAJO + TESTA_ALTO) / TESTA_ALTO
		var e0: Vector3 = q.call(fuera, Vector2(-CABALLETE_SEMIEJE.x, CABALLETE_CENTRO))
		var e1: Vector3 = q.call(fuera, Vector2(CABALLETE_SEMIEJE.x, CABALLETE_CENTRO))
		var e2: Vector3 = q.call(fuera, Vector2(CABALLETE_SEMIEJE.x, CABALLETE_CENTRO + CABALLETE_SEMIEJE.y))
		var e3: Vector3 = q.call(fuera, Vector2(-CABALLETE_SEMIEJE.x, CABALLETE_CENTRO + CABALLETE_SEMIEJE.y))
		tri_uv(st, xf, [e0, e1, e2], [Vector2(ua, vb), Vector2(ub, vb), Vector2(ub, 0.0)], [t, t, t], t, col, ct)
		tri_uv(st, xf, [e0, e2, e3], [Vector2(ua, vb), Vector2(ub, 0.0), Vector2(ua, 0.0)], [t, t, t], t, col, ct)


## Triángulo con UV y normales de vértice dados (`tri` las saca del plano). `cara` dice hacia dónde mira:
## el orden de los vértices se ajusta para que Godot lo dibuje desde ese lado.
static func tri_uv(st: SurfaceTool, xf: Transform3D, p: Array, uv: Array, nr: Array, cara: Vector3, col: Color, capa: int,
		extra := 0.0) -> void:
	var a: Vector3 = xf * (p[0] as Vector3)
	var b: Vector3 = xf * (p[1] as Vector3)
	var c: Vector3 = xf * (p[2] as Vector3)
	var cr := (b - a).cross(c - a)
	if cr.length_squared() < 1e-12:
		return
	var orden := [0, 1, 2]
	if cr.dot(xf.basis * cara) > 0.0:
		orden = [0, 2, 1]
	var pos := [a, b, c]
	for i in orden:
		st.set_color(col)
		st.set_normal((xf.basis * (nr[i] as Vector3)).normalized())
		st.set_uv(uv[i])
		st.set_uv2(Vector2(capa, extra))
		st.add_vertex(pos[i])


## Chapitel de cuatro caras sobre un cuadrado de medio lado `w` centrado en `c`.
static func piramide(st: SurfaceTool, xf: Transform3D, c: Vector3, w: float, alto: float, col: Color, capa := 0) -> void:
	var cima := c + Vector3(0.0, alto, 0.0)
	var e := [c + Vector3(-w, 0, -w), c + Vector3(w, 0, -w), c + Vector3(w, 0, w), c + Vector3(-w, 0, w)]
	for i in 4:
		var p: Vector3 = e[i]
		var q: Vector3 = e[(i + 1) % 4]
		var medio := (p + q) * 0.5 - c
		tri(st, xf, p, q, cima, (medio.normalized() * alto + Vector3(0, w, 0)).normalized(), col, capa)
