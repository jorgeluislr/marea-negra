class_name CieloTest
extends RefCounted

## Paquete `cielo`: el sol, la luna y las estrellas salen de la fecha y la latitud; la luz y la
## exposición, del cielo que hay; y las nubes viajan a sotavento.
##
## `Astros` y `Cielo` se cargan por ruta para que, sin ellos, lo que salga en rojo sea la comprobación
## y no la batería entera caída por un error de parseo.

const ASTROS := "res://scripts/mundo/astros.gd"
const CIELO := "res://scripts/mundo/cielo.gd"
const SHADER := "res://assets/shaders/cielo_dinamico.gdshader"
## La Polar (ascensión recta y declinación, grados, J2000).
const POLAR := Vector2(37.95, 89.26)


static func correr(m: MarcoPruebas, arbol: SceneTree) -> void:
	m.paquete("cielo")
	var a = load(ASTROS) if ResourceLoader.exists(ASTROS) else null
	var c = load(CIELO) if ResourceLoader.exists(CIELO) else null
	m.comprobar(a != null, "existe Astros")
	m.comprobar(c != null, "existe Cielo")
	if a == null or c == null:
		return
	if m.escenario("sol"):
		_sol(m, a)
	if m.escenario("dia"):
		_dia(m, a)
	if m.escenario("luna"):
		_luna(m, a)
	if m.escenario("estrellas"):
		_estrellas(m, a)
	if m.escenario("luz"):
		_luz(m, c)
	if m.escenario("tormenta"):
		_tormenta(m, c)
	if m.escenario("disco"):
		_disco(m, c)
	if m.escenario("nubes_a_sotavento"):
		await _a_sotavento(m, arbol)
	if m.escenario("mundo"):
		await _mundo(m, arbol)
	if m.escenario("relampago"):
		await _relampago(m, arbol)
	if m.escenario("calidad"):
		_calidad(m)


static func _instante(anio: int, mes: int, dia: int, hora: float) -> float:
	return Calendario.dia_juliano(anio, mes, dia) + hora / 24.0


static func _altura(v: Vector3) -> float:
	return rad_to_deg(asin(clampf(v.y, -1.0, 1.0)))


## A 18° N el sol de junio pasa al norte del cenit y el de diciembre bastante al sur.
static func _sol(m: MarcoPruebas, a) -> void:
	var junio: Vector3 = a.sol(_instante(1715, 6, 21, 12.0))
	var diciembre: Vector3 = a.sol(_instante(1715, 12, 21, 12.0))
	m.casi(_altura(junio), 84.6, 1.0, "a las 12 de junio el sol está casi en el cenit")
	m.casi(_altura(diciembre), 48.6, 1.0, "a las 12 de diciembre el sol está a 48,6°")
	m.mayor_que(diciembre.z, 0.5, "en diciembre el sol va al sur (+Z)", str(diciembre))
	m.menor_que(junio.z, 0.0, "en junio el sol pasa al norte (−Z)", str(junio))
	m.mayor_que(a.sol(_instante(1715, 3, 21, 7.0)).x, 0.5, "por la mañana el sol está al este (+X)")
	m.menor_que(a.sol(_instante(1715, 3, 21, 17.0)).x, -0.5, "por la tarde el sol está al oeste (−X)")
	m.menor_que(a.sol(_instante(1715, 6, 21, 0.0)).y, -0.5, "a medianoche el sol está bajo el horizonte")


static func _duracion_dia(a, anio: int, mes: int, dia: int) -> float:
	var horas := 0.0
	for i in 1440:
		if a.sol(_instante(anio, mes, dia, i / 60.0)).y > 0.0:
			horas += 1.0 / 60.0
	return horas


static func _dia(m: MarcoPruebas, a) -> void:
	m.casi(_duracion_dia(a, 1715, 6, 21), 13.1, 0.25, "el día de junio dura unas 13 h")
	m.casi(_duracion_dia(a, 1715, 12, 21), 10.9, 0.25, "el día de diciembre dura unas 11 h")


static func _luna(m: MarcoPruebas, a) -> void:
	# Luna nueva el 6-1-2000 a las 18:14 UT (Meeus); la llena, medio mes sinódico después.
	var nueva := _instante(2000, 1, 6, 18.23)
	m.menor_que(a.iluminada(nueva), 0.01, "la luna nueva no tiene cara iluminada")
	m.mayor_que(a.iluminada(nueva + 14.77), 0.98, "la luna llena la tiene entera")
	m.casi(a.iluminada(nueva + 29.53), 0.0, 0.02, "al mes sinódico vuelve a ser nueva")
	var llena := floorf(nueva + 14.77 + 0.5)
	# Llena: sale al ponerse el sol, así que a su medianoche va alta y a su mediodía bajo tierra.
	m.mayor_que(a.luna(llena).y, 0.3, "la luna llena está alta a medianoche")
	m.menor_que(a.luna(llena + 0.5).y, 0.0, "la luna llena está bajo tierra a mediodía")
	var cambio: Vector3 = a.luna(nueva + 0.25) - a.luna(nueva + 0.0)
	m.mayor_que(cambio.length(), 0.2, "la luna recorre el cielo a lo largo del día")


static func _ecuatorial(ar: float, dec: float) -> Vector3:
	var r := deg_to_rad(ar)
	var d := deg_to_rad(dec)
	return Vector3(cos(d) * cos(r), cos(d) * sin(r), sin(d))


static func _estrellas(m: MarcoPruebas, a) -> void:
	var t := _instante(1715, 3, 1, 22.0)
	var polar: Vector3 = a.cielo_a_local(t) * _ecuatorial(POLAR.x, POLAR.y)
	m.casi(_altura(polar), 18.0, 1.0, "la Polar está a unos 18° de altura")
	m.menor_que(polar.z, 0.0, "la Polar está al norte")
	var tarde: Vector3 = a.cielo_a_local(t + 0.25) * _ecuatorial(POLAR.x, POLAR.y)
	m.casi(_altura(tarde), _altura(polar), 1.6, "la Polar casi no se mueve en seis horas")
	var sirio := _ecuatorial(101.3, -16.7)
	var s0: Vector3 = a.cielo_a_local(t) * sirio
	var s1: Vector3 = a.cielo_a_local(t + 1.0 / 24.0) * sirio
	m.casi(rad_to_deg(acos(s0.dot(s1))), 15.0 * cos(deg_to_rad(16.7)), 0.5, "las estrellas giran 15° por hora")
	var o: Basis = a.cielo_a_local(t)
	m.casi(o.determinant(), 1.0, 0.001, "el giro del cielo es una rotación pura")
	_mapa_de_estrellas(m)


## El mapa no puede dar protagonismo a la Vía Láctea ni pintar las estrellas como discos. El usuario
## vio un aro de nube rodeando el cielo y estrellas enormes. Se mide en lineal, como lo lee el shader.
static func _mapa_de_estrellas(m: MarcoPruebas) -> void:
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/cielo_estrellas.png"))
	var lineal := func(x: int, y: int) -> float:
		return pow(img.get_pixel(posmod(x, img.get_width()), y).g, 2.2)
	# La mediana por bloques de 2,8°: la estrella suelta no cuenta y el aro sí. Se busca el bloque
	# más brillante de todo el cielo, porque junto al centro galáctico hay una franja de polvo oscuro y
	# medir en un punto fijo daba verde con el aro puesto.
	var peor := 0.0
	const B := 32
	for y in range(0, img.get_height() - B, B):
		for x in range(0, img.get_width() - B, B):
			var bloque: Array[float] = []
			for j in range(0, B, 4):
				for i in range(0, B, 4):
					bloque.append(lineal.call(x + i, y + j))
			bloque.sort()
			peor = maxf(peor, bloque[32])
	# Tope: lo que aporta en pantalla (mapa × 0,5 del shader) no pasa del fondo azul de la noche, 0,005.
	m.menor_que(peor, 0.012, "la Vía Láctea es tenue")
	# Sirio, la más brillante: píxeles de ancho por encima de un cuarto de su pico.
	var sx := int(101.29 / 360.0 * img.get_width())
	var sy := int((90.0 + 16.72) / 180.0 * img.get_height())
	var pico := 0.0
	for dx in range(-6, 7):
		pico = maxf(pico, lineal.call(sx + dx, sy))
	var ancho := 0
	for dx in range(-30, 31):
		if lineal.call(sx + dx, sy) > pico * 0.25:
			ancho += 1
	# 4096 píxeles son 360°: 5 píxeles son 0,44°, ya el doble de lo que se ve a simple vista.
	m.menor_que(float(ancho), 6.0, "Sirio no es un disco (píxeles de ancho)")


## La luz sale de lo que hay en el cielo, y la misma fecha da siempre lo mismo.
static func _luz(m: MarcoPruebas, c) -> void:
	var noche: Dictionary = c.calcular(_instante(1715, 6, 21, 0.0), 0.3)
	var dia: Dictionary = c.calcular(_instante(1715, 6, 21, 12.0), 0.3)
	m.comprobar(noche["astro"] != "sol", "a medianoche no hay luz solar", str(noche["astro"]))
	m.comprobar(dia["astro"] == "sol", "a mediodía alumbra el sol", str(dia["astro"]))
	m.menor_que(noche["energia"], dia["energia"] * 0.05, "la luna alumbra mucho menos que el sol")
	m.mayor_que(noche["exposicion"], dia["exposicion"] * 1.5, "de noche el ojo se adapta: sube la exposición")
	var ocaso: Dictionary = c.calcular(_instante(1715, 3, 21, 17.9), 0.3)
	m.menor_que(ocaso["color"].b, dia["color"].b - 0.2, "al ponerse el sol la luz se enrojece")
	var otra: Dictionary = c.calcular(_instante(1715, 6, 21, 12.0), 0.3)
	m.comprobar(str(dia) == str(otra), "la misma fecha y hora dan el mismo cielo")
	# Sin luna en el cielo no hay luz directa, y la noche sigue teniendo exposición.
	var sin_luna: Dictionary = c.calcular(_instante(2000, 1, 6, 23.5), 0.3)
	m.comprobar(sin_luna["astro"] == "", "con la luna bajo el horizonte no alumbra nada", str(sin_luna["astro"]))
	m.mayor_que(sin_luna["ambiente"], dia["ambiente"] * 2.0, "la noche sin luna sube la luz del cielo para seguir jugando")


## Cuanto más cerrado el cielo, menos luz directa y más oscuro: y el sol no atraviesa la tormenta.
static func _tormenta(m: MarcoPruebas, c) -> void:
	var t := _instante(1715, 6, 21, 12.0)
	var claro: Dictionary = c.calcular(t, 0.3)
	var temporal: Dictionary = c.calcular(t, 0.92)
	var tormenta: Dictionary = c.calcular(t, 1.0)
	m.menor_que(temporal["energia"], claro["energia"] * 0.3, "con temporal el sol alumbra menos de un 30 %")
	m.menor_que(tormenta["energia"], claro["energia"] * 0.1, "en tormenta, menos de un 10 %")
	m.menor_que(tormenta["ambiente"], claro["ambiente"] * 0.6, "y baja también la luz del cielo")
	m.menor_que(tormenta["disco_sol"], 0.02, "en tormenta no se ve el disco del sol")
	m.mayor_que(claro["disco_sol"], 0.9, "con cielo claro sí se ve")


static func _disco(m: MarcoPruebas, c) -> void:
	var alto: Vector2 = c.tamano_disco(1.0)
	var bajo: Vector2 = c.tamano_disco(0.0)
	m.casi(alto.x, 1.06, 0.01, "en lo alto el disco mide el doble de los 0,53° reales")
	m.mayor_que(bajo.x, alto.x * 1.6, "en el horizonte se ve mucho más grande")
	m.menor_que(bajo.y, bajo.x * 0.9, "y achatado por la refracción")
	m.casi(alto.y, alto.x, 0.001, "en lo alto es redondo")


## Se fotografía el cielo hacia el cenit en dos instantes y se busca cuánto se ha corrido la imagen:
## tiene que ser hacia donde sopla el viento, sea cual sea la dirección.
static func _a_sotavento(m: MarcoPruebas, arbol: SceneTree) -> void:
	# El nodo del mundo reescribe el desfase cada frame: mientras se mide, callado.
	var nodo = arbol.root.find_child("Cielo", true, false)
	if nodo != null:
		nodo.set_process(false)
	for viento in [Vector2(1, 0), Vector2(0, 1), Vector2(-0.8, 0.6)]:
		var mat := ShaderMaterial.new()
		mat.shader = load(SHADER)
		mat.set_shader_parameter("sol_dir", Vector3(0.3, 0.8, 0.4).normalized())
		mat.set_shader_parameter("cobertura", 0.5)
		mat.set_shader_parameter("ruido", load("res://assets/textures/ruido_nubes.tres"))
		var vp := SubViewport.new()
		vp.size = Vector2i(96, 96)
		vp.own_world_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var e := Environment.new()
		e.background_mode = Environment.BG_SKY
		e.sky = Sky.new()
		e.sky.sky_material = mat
		var w := WorldEnvironment.new()
		w.environment = e
		vp.add_child(w)
		var cam := Camera3D.new()
		cam.fov = 100.0
		vp.add_child(cam)
		cam.look_at_from_position(Vector3.ZERO, Vector3.UP, Vector3.FORWARD)
		arbol.root.add_child(vp)
		var c = load(CIELO)
		var d0 := Vector2(0.37, 0.11)
		RenderingServer.global_shader_parameter_set("nubes_desfase", d0)
		for i in 6:
			await RenderingServer.frame_post_draw
		var a := vp.get_texture().get_image()
		RenderingServer.global_shader_parameter_set("nubes_desfase", c.desfase_tras(d0, viento, 40.0))
		for i in 6:
			await RenderingServer.frame_post_draw
		var b := vp.get_texture().get_image()
		vp.queue_free()
		var corrida := _corrimiento(a, b)
		# Mirando al cenit con −Z arriba de la pantalla, la derecha de la imagen es −X y su abajo, +Z.
		corrida.x = -corrida.x
		m.mayor_que(corrida.normalized().dot(viento), 0.7, "las nubes viajan a sotavento (viento %s)" % viento, str(corrida))
	if nodo != null:
		nodo.set_process(true)


## El desplazamiento entero que mejor casa la imagen `b` con la `a`.
static func _corrimiento(a: Image, b: Image) -> Vector2:
	var mejor := Vector2.ZERO
	var error := INF
	for dy in range(-16, 17):
		for dx in range(-16, 17):
			var s := 0.0
			for y in range(18, 78, 3):
				for x in range(18, 78, 3):
					s += absf(a.get_pixel(x, y).r - b.get_pixel(x + dx, y + dy).r)
			if s < error:
				error = s
				mejor = Vector2(dx, dy)
	return mejor


## El nodo del mundo: mueve de verdad la luz y carga bien cualquier hora.
static func _mundo(m: MarcoPruebas, arbol: SceneTree) -> void:
	var nodo = arbol.root.find_child("Cielo", true, false)
	m.comprobar(nodo != null, "el mundo tiene su nodo Cielo")
	if nodo == null:
		return
	var luz := arbol.root.find_children("*", "DirectionalLight3D", true, false)[0] as DirectionalLight3D
	var antes: float = Calendario.instante
	nodo.seguir_calendario = true
	Calendario.instante = _instante(1715, 6, 21, 12.0)
	await arbol.process_frame
	await arbol.process_frame
	m.casi(-luz.global_transform.basis.z.y, -sin(deg_to_rad(84.6)), 0.03, "a mediodía la luz baja casi vertical")
	var e: float = luz.light_energy
	Calendario.instante = _instante(1715, 6, 22, 0.0)
	await arbol.process_frame
	await arbol.process_frame
	m.menor_que(luz.light_energy, e * 0.05, "cargar una partida a medianoche deja de noche al instante")
	nodo.seguir_calendario = false
	Calendario.instante = antes
	await arbol.process_frame


## En tormenta caen rayos, cada uno se apaga solo y el trueno llega a la velocidad del sonido.
static func _relampago(m: MarcoPruebas, arbol: SceneTree) -> void:
	var nodo = arbol.root.find_child("Cielo", true, false)
	var r = arbol.root.find_child("Relampago", true, false)
	m.comprobar(r != null, "el cielo tiene su Relampago")
	if r == null:
		return
	m.comprobar(is_inf(r.espera_media(0.5)), "con cielo normal no cae ningún rayo")
	m.menor_que(r.espera_media(1.0), 15.0, "en tormenta cae uno cada pocos segundos")
	for i in 3:
		m.comprobar(ResourceLoader.exists("res://assets/audio/trueno_%d.wav" % (i + 1)), "existe el trueno %d" % (i + 1))
	r.disparar(Vector3(1, 0.3, 0).normalized(), 3400.0)
	await arbol.process_frame
	await arbol.process_frame
	m.mayor_que(r.intensidad, 0.05, "el rayo alumbra")
	m.casi(r.trueno_en, 10.0, 0.2, "el trueno de un rayo a 3,4 km tarda 10 s")
	await arbol.create_timer(1.5).timeout
	m.casi(r.intensidad, 0.0, 0.001, "y el destello se apaga solo")
	m.comprobar(not r.mallas_visibles(), "el trazo del rayo desaparece")
	r.cancelar()


static func _calidad(m: MarcoPruebas) -> void:
	var antes: String = Ajustes.perfil
	Ajustes.set_perfil("bajo")
	m.comprobar(Ajustes.nubes == "baja", "el perfil bajo baja las nubes", Ajustes.nubes)
	m.casi(Ajustes.parametros_nubes()["octavas"], 3, 0.0, "con tres octavas")
	Ajustes.set_perfil("ultra")
	m.comprobar(Ajustes.nubes == "alta", "el perfil ultra las deja en alta", Ajustes.nubes)
	Ajustes.set_perfil(antes)
