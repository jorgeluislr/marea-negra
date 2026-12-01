class_name AguaTest

## Cómo se VE el agua, con la cámara del juego (29-11-2026, el usuario: "el reflejo de la luz se ve muy
## mate... que tenga más brillo y no se vea tan parejo"; "quiero que se vea tanto el reflejo como lo que
## hay debajo del agua"; "debajo del agua que solo se pueda ver una cantidad limitada de distancia, como
## una niebla oscura").
##
## Con el tiempo CASI PARADO (`_parar`) dos imágenes seguidas del mar son la misma, así que lo
## que cambia al poner un objeto es solo el objeto. Los objetos son sin luz y de un color que no hay en
## el mar. Cada medida lleva su control: la diferencia entre dos imágenes sin cambiar nada.


static func correr(m: MarcoPruebas, arbol: SceneTree) -> void:
	m.paquete("agua")
	var antes := _preparar(arbol)
	if m.escenario("brillo"):
		await _brillo(m, arbol)
	if m.escenario("clara"):
		await _clara(m, arbol)
	if m.escenario("reflejo"):
		await _reflejo(m, arbol)
	if m.escenario("niebla"):
		await _niebla(m, arbol)
	if m.escenario("superficie"):
		await _superficie(m, arbol)
	if m.escenario("bucear"):
		await _bucear(m, arbol)
	if m.escenario("lineas"):
		await _lineas(m, arbol)
	if m.escenario("contornos"):
		await _contornos(m, arbol)
	if m.escenario("giro"):
		await _giro(m, arbol)
	if m.escenario("playa"):
		await _playa(m, arbol, antes)
	_restaurar(antes)


static func _preparar(arbol: SceneTree) -> Dictionary:
	var cielo := arbol.get_first_node_in_group("cielo")
	var d := {"dir": Viento.direccion_base, "fuerza": Viento.fuerza_base, "var": Viento.variacion_fuerza,
		"bamboleo": Viento.bamboleo_dir, "cielo": cielo, "hora": cielo.hora_fija if cielo != null else 10.0,
		"cam": arbol.root.get_viewport().get_camera_3d(), "abrigo": Oleaje.abrigo_activo}
	Viento.variacion_fuerza = 0.0
	Viento.bamboleo_dir = 0.0
	# Mar ABIERTA: sin el mapa de la costa no hay fondo pintado ni olas de orilla que se mezclen.
	Oleaje.abrigo_activo = false
	return d


static func _restaurar(d: Dictionary) -> void:
	Viento.direccion_base = d["dir"]
	Viento.fuerza_base = d["fuerza"]
	Viento.variacion_fuerza = d["var"]
	Viento.bamboleo_dir = d["bamboleo"]
	Oleaje.abrigo_activo = d["abrigo"]
	if d["cielo"] != null:
		d["cielo"].hora_fija = d["hora"]
	if is_instance_valid(d["cam"]):
		d["cam"].make_current()


static func _mar(arbol: SceneTree, fuerza: float) -> void:
	Viento.fuerza_base = fuerza
	for i in 3:
		await arbol.process_frame
	Oleaje.asentar()
	for i in 20:
		await arbol.process_frame


## Una cámara a `alto` metros de la lámina, a 60 m del barco.
static func _camara(arbol: SceneTree, alto: float, mira := Vector3(0, 0, -1)) -> Camera3D:
	var b := UtilesPruebas.barco(arbol)
	var base := b.global_position + Vector3(60, 0, 0) if b != null else Vector3.ZERO
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 25000.0
	arbol.root.add_child(cam)
	cam.global_position = Vector3(base.x, Oleaje.altura_en(Vector2(base.x, base.z)) + alto, base.z)
	cam.look_at(cam.global_position + mira, Vector3.UP if absf(mira.y) < 0.95 else Vector3.BACK)
	cam.make_current()
	return cam


static func _caja(arbol: SceneTree, pos: Vector3, tam: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var malla := BoxMesh.new()
	malla.size = tam
	mi.mesh = malla
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arbol.root.add_child(mi)
	mi.global_position = pos
	return mi


static func _foto(arbol: SceneTree) -> Image:
	for i in 4:
		await arbol.process_frame
	await RenderingServer.frame_post_draw
	var img := arbol.root.get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	# Con la variable AGUA_FOTOS=carpeta deja allí lo que mide, para mirarlo.
	if OS.get_environment("AGUA_FOTOS") != "":
		_n += 1
		img.save_png(OS.get_environment("AGUA_FOTOS").path_join("agua_%02d.png" % _n))
	return img


static var _n := 0


static func _parar(si: bool) -> void:
	# A una milésima y no a cero: con cero el paso es 0, algo del juego divide por él y el mundo se llena de
	# valores no finitos (29-11-2026: la prueba se quedaba colgada).
	Engine.time_scale = 0.001 if si else 1.0


## El píxel de la imagen en que cae el punto `p` del mundo.
static func _pixel(arbol: SceneTree, cam: Camera3D, p: Vector3, img: Image) -> Vector2:
	return cam.unproject_position(p) * Vector2(img.get_size()) / arbol.root.get_viewport().get_visible_rect().size


## Diferencia media por canal entre dos imágenes en un cuadro de ±`r` píxeles alrededor de `c`.
static func _cambio(a: Image, b: Image, c: Vector2, r: int) -> float:
	var s := 0.0
	var n := 0
	for y in range(maxi(int(c.y) - r, 0), mini(int(c.y) + r, a.get_height()), 2):
		for x in range(maxi(int(c.x) - r, 0), mini(int(c.x) + r, a.get_width()), 2):
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			s += (absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b)) / 3.0
			n += 1
	return s / maxf(n, 1)


static func _media(a: Image, c: Vector2, r: int) -> float:
	var s := 0.0
	var n := 0
	for y in range(maxi(int(c.y) - r, 0), mini(int(c.y) + r, a.get_height()), 2):
		for x in range(maxi(int(c.x) - r, 0), mini(int(c.x) + r, a.get_width()), 2):
			s += a.get_pixel(x, y).get_luminance()
			n += 1
	return s / maxf(n, 1)


## El BRILLO. Cara al sol bajo, en el camino de luz: el agua de verdad no es una mancha plateada pareja
## sino miles de destellos, y en la superficie hay calmas y rizos de la racha. Dos medidas: el contraste
## de los destellos dentro de bloques de 16 píxeles (que no lo hagan las olas ni el degradado del camino)
## y, en el shader (espejo, modo 16), cuánto cambia la textura fina de un sitio a otro sin cambiar su
## media, que es la de Cox-Munk.
static func _brillo(m: MarcoPruebas, arbol: SceneTree) -> void:
	var cielo := arbol.get_first_node_in_group("cielo")
	if cielo != null:
		cielo.hora_fija = 16.5
	await _mar(arbol, 1.0)
	for i in 30:
		await arbol.process_frame
	var luz := arbol.root.find_children("*", "DirectionalLight3D", true, false)[0] as DirectionalLight3D
	var al_sol := luz.global_basis.z
	var rumbo := Vector3(al_sol.x, 0, al_sol.z).normalized()
	var cam := _camara(arbol, 4.0, (rumbo + Vector3(0, -0.28, 0)).normalized())
	_parar(true)
	var img := await _foto(arbol)
	_parar(false)
	var w := img.get_width()
	var h := img.get_height()
	const B := 16
	var cv := PackedFloat32Array()
	var top := PackedFloat32Array()
	for by in range(int(h * 0.35), int(h * 0.8), B):
		for bx in range(int(w * 0.35), int(w * 0.65), B):
			var vals := PackedFloat32Array()
			for y in range(by, mini(by + B, h)):
				for x in range(bx, mini(bx + B, w)):
					vals.append(pow(img.get_pixel(x, y).get_luminance(), 2.2))
			var mu := 0.0
			for v in vals:
				mu += v
			mu /= vals.size()
			var s2 := 0.0
			for v in vals:
				s2 += (v - mu) * (v - mu)
			cv.append(sqrt(s2 / vals.size()) / maxf(mu, 1e-4))
			vals.sort()
			top.append(vals[int(vals.size() * 0.99)] / maxf(vals[vals.size() / 2], 1e-4))
	cv.sort()
	top.sort()
	var det := "en bloques de 16 px del camino del sol: desviación/media %.2f, percentil 99 / mediana %.2f (sol a %.0f°)" % [
		cv[cv.size() / 2], top[top.size() / 2], rad_to_deg(asin(al_sol.y))]
	m.mayor_que(cv[cv.size() / 2], 0.45, "el camino del sol brilla a destellos, no parejo", det)
	m.mayor_que(top[top.size() / 2], 2.0, "y los destellos son bastante más vivos que el agua de al lado", det)
	cam.queue_free()
	if cielo != null:
		cielo.hora_fija = 10.0
	# El reparto de la textura fina: calmas y rizos, con la misma media.
	var lado := 64
	var f: PackedFloat32Array = await UtilesPruebas.rejilla_del_shader(arbol, lado, Vector2(-160, -160), 5.0, 16)
	var mu2 := 0.0
	for v in f:
		mu2 += v
	mu2 /= f.size()
	var var2 := 0.0
	var lo := INF
	for v in f:
		var2 += (v - mu2) * (v - mu2)
		lo = minf(lo, v)
	var d2 := "factor de la textura fina en 320 × 320 m: media %.2f, desviación %.2f, mínimo %.2f" % [
		mu2, sqrt(var2 / f.size()), lo]
	m.casi(mu2, 1.0, 0.12, "la textura fina cambia de sitio a sitio sin cambiar su media", d2)
	m.mayor_que(sqrt(var2 / f.size()), 0.3, "y cambia de verdad: calmas y rizos", d2)
	m.menor_que(lo, 0.45, "con zonas casi lisas, que son las que espejean", d2)


## TRANSPARENCIA: un cuerpo del tamaño de un nadador bajo la lámina se ve, y menos cuanto más hondo.
static func _clara(m: MarcoPruebas, arbol: SceneTree) -> void:
	await _mar(arbol, 0.5)
	var cam := _camara(arbol, 3.0, Vector3(0, -0.75, -1).normalized())
	_parar(true)
	var a := await _foto(arbol)
	var a2 := await _foto(arbol)
	var ruido := _cambio(a, a2, Vector2(a.get_size()) / 2.0, 120)
	var dir := -cam.global_basis.z
	var corte := cam.global_position + dir * (3.0 / -dir.y)
	var cambios := PackedFloat32Array()
	for hondo in [0.8, 3.0, 7.0]:
		# En la línea de la vista: el agua no corre la imagen del fondo.
		var p := Vector3(corte.x, 0, corte.z) + Vector3(0, 0, -1.33 * hondo)
		p.y = Oleaje.altura_en(Vector2(p.x, p.z)) - hondo
		var c := _caja(arbol, p, Vector3(1.6, 0.5, 1.6), Color(1.0, 0.85, 0.2))
		var b := await _foto(arbol)
		cambios.append(_cambio(a, b, _pixel(arbol, cam, p, a), 40))
		c.queue_free()
		await arbol.process_frame
	_parar(false)
	cam.queue_free()
	var det := "cambio de la imagen con el cuerpo a 0,8 / 3 / 7 m: %.3f / %.3f / %.3f (sin tocar nada %.4f)" % [
		cambios[0], cambios[1], cambios[2], ruido]
	m.menor_que(ruido, 0.004, "con el tiempo parado, dos fotos del mar son la misma", det)
	m.mayor_que(cambios[0], 0.06, "se ve un cuerpo a 0,8 m bajo el agua", det)
	m.mayor_que(cambios[1], 0.02, "y a 3 m", det)
	# No tan cristalina que se vea todo el fondo (30-11-2026, el usuario): a 7 m ya es una sombra.
	m.menor_que(cambios[1], cambios[0] * 0.6, "ya a 3 m se ve bastante menos que cerca", det)
	m.menor_que(cambios[2], cambios[0] * 0.12, "y a 7 m casi nada: se pierde en el agua", det)


## El REFLEJO de lo que hay encima sigue estando, en la misma agua que deja ver lo de debajo.
static func _reflejo(m: MarcoPruebas, arbol: SceneTree) -> void:
	await _mar(arbol, 0.35)
	var cam := _camara(arbol, 2.2, Vector3(0, -0.06, -1).normalized())
	_parar(true)
	var a := await _foto(arbol)
	var pie := cam.global_position + Vector3(0, 0, -30)
	pie.y = Oleaje.nivel
	var c := _caja(arbol, pie + Vector3(0, 4.0, 0), Vector3(10, 7, 0.5), Color(1.0, 0.1, 0.6))
	var b := await _foto(arbol)
	_parar(false)
	# El punto de la lámina que refleja la tabla a 2 m de alto: está a 30 · 2,2 / (2,2 + 2).
	var q := cam.global_position + Vector3(0, 0, -30.0 * 2.2 / 4.2)
	q.y = Oleaje.nivel
	var cambio := _cambio(a, b, _pixel(arbol, cam, q, a), 20)
	c.queue_free()
	# Y lo TRANSPARENTE que hay delante del mar (el humo de un cañón) se dibuja encima de él.
	_parar(true)
	var limpio := await _foto(arbol)
	var humo := _caja(arbol, cam.global_position + Vector3(0, -1.2, -9), Vector3(3, 1.0, 0.1), Color(1, 1, 1, 0.5))
	(humo.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var con_humo := await _foto(arbol)
	_parar(false)
	var v_humo := _cambio(limpio, con_humo, _pixel(arbol, cam, humo.global_position, a), 15)
	humo.queue_free()
	cam.queue_free()
	m.mayor_que(v_humo, 0.1, "el humo delante del mar se ve", "cambio al poner algo translúcido delante: %.3f" % v_humo)
	m.mayor_que(cambio, 0.03, "el agua refleja lo que hay encima",
		"cambio de la imagen en el agua delante de la tabla: %.3f" % cambio)


## BAJO EL AGUA: una niebla oscura. Se ve de cerca, no se ve de lejos, y fuera del agua no hay niebla.
static func _niebla(m: MarcoPruebas, arbol: SceneTree) -> void:
	await _mar(arbol, 0.5)
	var cam := _camara(arbol, -3.0)
	_parar(true)
	var a := await _foto(arbol)
	var centro := Vector2(a.get_size()) / 2.0
	var cerca := _caja(arbol, cam.global_position + Vector3(0, 0, -4), Vector3(1, 1, 1), Color(1, 0.9, 0.6))
	var b := await _foto(arbol)
	# Lo que está bajo el agua pierde el ROJO con la distancia: una caja blanca a 4 m se ve azulada. La
	# niebla oscura sola no lo hace (la foto enseñaba el fondo pardo).
	(cerca.material_override as StandardMaterial3D).albedo_color = Color(0.9, 0.9, 0.9)
	var blanca := await _foto(arbol)
	var px := blanca.get_pixel(int(centro.x), int(centro.y))
	cerca.queue_free()
	var lejos := _caja(arbol, cam.global_position + Vector3(0, 0, -45), Vector3(12, 5, 1), Color(1, 0.9, 0.6))
	var c := await _foto(arbol)
	lejos.queue_free()
	var v_cerca := _cambio(a, b, centro, 20)
	var v_lejos := _cambio(a, c, centro, 20)
	var fondo := _media(a, centro, 60)
	# Más hondo, más oscuro.
	cam.global_position.y -= 12.0
	var hondo := await _foto(arbol)
	var fondo_hondo := _media(hondo, centro, 60)
	# Fuera, la misma caja lejana se ve entera.
	cam.global_position.y += 18.0
	var d := await _foto(arbol)
	var fuera := _caja(arbol, cam.global_position + Vector3(0, 0, -45), Vector3(12, 5, 1), Color(1, 0.1, 0.1))
	var e := await _foto(arbol)
	fuera.queue_free()
	_parar(false)
	cam.queue_free()
	var v_fuera := _cambio(d, e, centro, 20)
	var det := "cambio al poner algo a 4 m %.3f, a 45 m %.4f; fuera del agua a 45 m %.3f; luz del agua al frente %.3f a 3 m de hondo y %.3f a 15" % [
		v_cerca, v_lejos, v_fuera, fondo, fondo_hondo]
	m.mayor_que(v_cerca, 0.12, "bajo el agua se ve de cerca", det)
	m.menor_que(px.r, 0.75 * px.b, "y con la distancia se pierde el rojo", "una caja blanca a 4 m: rojo %.2f, verde %.2f, azul %.2f" % [px.r, px.g, px.b])
	m.menor_que(v_lejos, 0.004, "pero no más allá de cierta distancia", det)
	m.menor_que(fondo, 0.3, "la niebla es oscura", det)
	m.menor_que(fondo_hondo, fondo * 0.8, "y más oscura cuanto más hondo", det)
	m.mayor_que(v_fuera, 0.1, "fuera del agua no hay niebla", det)


## La SUPERFICIE vista desde abajo: hay agua encima (no un hueco), la luz viene de arriba y por la
## ventana de Snell se ve lo que hay fuera.
static func _superficie(m: MarcoPruebas, arbol: SceneTree) -> void:
	await _mar(arbol, 0.35)
	var cam := _camara(arbol, -2.5, Vector3(0, 1, 0.02).normalized())
	_parar(true)
	var a := await _foto(arbol)
	var mar := arbol.get_first_node_in_group("mar") as Node3D
	mar.visible = false
	var sin := await _foto(arbol)
	mar.visible = true
	var centro := Vector2(a.get_size()) / 2.0
	var hay := _cambio(a, sin, centro, 150)
	var c := _caja(arbol, cam.global_position + Vector3(0, 6.5, 0), Vector3(3, 0.4, 3), Color(0.05, 0.02, 0.02))
	var b := await _foto(arbol)
	c.queue_free()
	# Sin la luz del sol la superficie por debajo es la misma: ahí no hay brillo que valga (la primera versión
	# pintaba los destellos también por debajo, y todo lo demás daba verde).
	var luz := arbol.root.find_children("*", "DirectionalLight3D", true, false)[0] as DirectionalLight3D
	var mascara := luz.light_cull_mask
	luz.light_cull_mask = 0
	var sin_sol := await _foto(arbol)
	luz.light_cull_mask = mascara
	var v_sol := _cambio(a, sin_sol, centro, 150)
	var arriba := _media(a, centro, 60)
	var v_fuera := _cambio(a, b, centro, 40)
	cam.look_at(cam.global_position + Vector3(0, 0, -1), Vector3.UP)
	var f := await _foto(arbol)
	var frente := _media(f, centro, 60)
	_parar(false)
	cam.queue_free()
	var det := "cambio al quitar el mar %.3f, al poner algo encima %.3f; luz hacia arriba %.3f, al frente %.3f" % [
		hay, v_fuera, arriba, frente]
	m.menor_que(v_sol, 0.01, "desde abajo, la lámina no lleva el brillo del sol", "cambio al quitar el sol: %.4f" % v_sol)
	m.mayor_que(hay, 0.02, "desde abajo se ve la superficie", det)
	m.mayor_que(v_fuera, 0.03, "y a través de ella, lo que hay fuera", det)
	m.mayor_que(arriba, frente * 1.5, "la luz viene de arriba", det)


## BUCEAR: con la tecla de bajar se baja de verdad (antes el empuje del agua lo paraba a 64 cm), y al
## soltarla se sube despacio, no disparado: el empuje crecía con la hondura y desde 10 m subía a 25 m/s.
static func _bucear(m: MarcoPruebas, arbol: SceneTree) -> void:
	await _mar(arbol, 0.35)
	var raton := Input.mouse_mode
	var j := (load("res://scenes/character/player.tscn") as PackedScene).instantiate() as Jugador
	arbol.root.add_child(j)
	Input.mouse_mode = raton
	var b := UtilesPruebas.barco(arbol)
	var p := b.global_position + Vector3(60, 0, 0)
	j.global_position = Vector3(p.x, Oleaje.altura_en(Vector2(p.x, p.z)) - 0.2, p.z)
	var hondo := func() -> float:
		return Oleaje.altura_en(Vector2(j.global_position.x, j.global_position.z)) - j.global_position.y
	Input.action_press(&"pie_correr")
	await arbol.create_timer(4.0).timeout
	Input.action_release(&"pie_correr")
	var abajo: float = hondo.call()
	var sube := 0.0
	for i in 180:
		await arbol.physics_frame
		sube = maxf(sube, j.velocity.y)
	var tras3: float = hondo.call()
	await arbol.create_timer(6.0).timeout
	var arriba: float = hondo.call()
	j.queue_free()
	var det := "tras 4 s bajando, a %.1f m; al soltar sube a %.2f m/s como mucho, a los 3 s está a %.1f y al final a %.2f" % [
		abajo, sube, tras3, arriba]
	m.mayor_que(abajo, 4.0, "con la tecla de bajar se bucea", det)
	m.menor_que(sube, 1.7, "y se sube despacio", det)
	m.menor_que(absf(arriba - 0.15), 0.45, "hasta volver a flotar", det)


## En la PLAYA (Anegada), el agua somera es clara y turquesa: se ve la arena. Es lo que vio mal la foto del
## primer intento (29-11-2026) con todo lo demás en verde: al mirar el fondo de verdad, gris y más oscuro
## que el pintado. Color medio del agua con 0,5-3 m de fondo, vista desde 25 m de alto.
static func _playa(m: MarcoPruebas, arbol: SceneTree, antes: Dictionary) -> void:
	var tierra := arbol.get_first_node_in_group("tierra")
	var rel: Relieve = tierra.get("relieve") if tierra != null else null
	var o := arbol.root.get_node_or_null("Origen")
	if not m.comprobar(rel != null and o != null, "hay relieve y origen para ir a la playa"):
		return
	Oleaje.abrigo_activo = true
	var dir: Vector3 = Viento.direccion_base
	Viento.direccion_base = Vector3(-1, 0, 0)
	Viento.fuerza_base = 1.0
	var orilla: Vector2 = MundoTest._playas(rel)[1]
	var barco := UtilesPruebas.barco(arbol)
	var volver := Vector2(o.x + barco.global_position.x, o.z + barco.global_position.z)
	barco.set("anclado", true)
	o.llevar_a(orilla + Vector2(0, -150))
	await arbol.process_frame
	Oleaje.asentar()
	Oleaje.call("construir_abrigo_ya", orilla.x, orilla.y)
	var cam := Camera3D.new()
	cam.far = 25000.0
	cam.fov = 60.0
	arbol.root.add_child(cam)
	cam.global_position = Vector3(orilla.x - o.x, Oleaje.nivel + 25.0, orilla.y - 75.0 - o.z)
	cam.look_at(Vector3(orilla.x - o.x, Oleaje.nivel, orilla.y - 25.0 - o.z))
	cam.make_current()
	for i in 600:
		await arbol.process_frame
		if i > 150 and tierra.call("al_dia"):
			break
	var img := await _foto(arbol)
	var c := Vector3.ZERO
	var n := 0
	var arena := Vector3.ZERO
	var na := 0
	for dz in range(8, 60, 4):
		for dx in range(-20, 21, 5):
			var p := Vector3(orilla.x + dx - o.x, Oleaje.nivel, orilla.y - dz - o.z)
			var q := _pixel(arbol, cam, p, img)
			var v := img.get_pixel(clampi(int(q.x), 0, img.get_width() - 1), clampi(int(q.y), 0, img.get_height() - 1))
			c += Vector3(v.r, v.g, v.b)
			n += 1
	for dz in range(6, 16, 3):
		for dx in range(-20, 21, 5):
			var pa := Vector2(orilla.x + dx, orilla.y + dz)
			var q := _pixel(arbol, cam, Vector3(pa.x - o.x, rel.altura_en(pa) + Oleaje.nivel, pa.y - o.z), img)
			var v := img.get_pixel(clampi(int(q.x), 0, img.get_width() - 1), clampi(int(q.y), 0, img.get_height() - 1))
			arena += Vector3(v.r, v.g, v.b)
			na += 1
	c /= n
	arena /= na
	# A ras de agua, sin manchas negras: las caras de rizo que se ven de lado reflejaban hacia DEBAJO del
	# horizonte, donde no hay cielo.
	cam.global_position = Vector3(orilla.x + 12.0 - o.x, Oleaje.nivel + 2.0, orilla.y - 30.0 - o.z)
	cam.look_at(Vector3(orilla.x - o.x, Oleaje.nivel + 1.0, orilla.y + 10.0 - o.z))
	var ras := await _foto(arbol)
	var luces := PackedFloat32Array()
	for y in range(int(ras.get_height() * 0.60), int(ras.get_height() * 0.82), 3):
		for x in range(int(ras.get_width() * 0.2), int(ras.get_width() * 0.95), 3):
			luces.append(pow(ras.get_pixel(x, y).get_luminance(), 2.2))
	luces.sort()
	var negras := luces[int(luces.size() * 0.03)] / luces[luces.size() / 2]
	cam.queue_free()
	barco.set("anclado", false)
	o.llevar_a(volver)
	Viento.direccion_base = dir
	if is_instance_valid(antes["cam"]):
		antes["cam"].make_current()
	var luz := func(v: Vector3) -> float: return v.dot(Vector3(0.2126, 0.7152, 0.0722))
	var det := "agua con 0,5-3 m de fondo: rojo %.2f, verde %.2f, azul %.2f (luz %.2f); arena seca, luz %.2f" % [
		c.x, c.y, c.z, luz.call(c), luz.call(arena)]
	m.mayor_que(negras, 0.45, "a ras de agua no hay manchas negras", "el 3 %% más oscuro tiene %.2f de la luz mediana" % negras)
	m.mayor_que(luz.call(c), 0.62 * luz.call(arena), "el agua somera es clara: se ve la arena", det)
	m.mayor_que(c.y - c.x, 0.06, "y turquesa, no gris: le falta el rojo", det)


## Sin LÍNEAS (30-11-2026, el usuario: "cuando miro cerca de algún objeto el agua se ve una línea que cambia
## la transparencia; igual cuando estoy sobre la superficie"). Con el ojo a medio metro del agua, como al
## nadar: el lecho se ve seguido hasta el borde de abajo de la pantalla, un costado que entra en el agua no
## se parte en dos y su reflejo empieza en la misma flotación.
static func _lineas(m: MarcoPruebas, arbol: SceneTree) -> void:
	await _mar(arbol, 0.1)
	var mar := arbol.get_first_node_in_group("mar")
	var mat: ShaderMaterial = mar.get("_mat")
	# 1. El lecho: un suelo a 1,5 m con un degradado de lejos a cerca. La luz media de cada fila cambia
	# poco a poco; un salto entre dos filas es una línea.
	var cam := _camara(arbol, 0.5, Vector3(0, -0.65, -1).normalized())
	_parar(true)
	var suelo := _caja(arbol, cam.global_position + Vector3(0, -2.2, 0), Vector3(60, 0.4, 60), Color.WHITE)
	var rampa := GradientTexture2D.new()
	rampa.fill_from = Vector2(0, 0)
	rampa.fill_to = Vector2(0, 1)
	rampa.gradient = Gradient.new()
	var plano := MeshInstance3D.new()
	var malla := PlaneMesh.new()
	malla.size = Vector2(40, 3.6)
	plano.mesh = malla
	var mp := StandardMaterial3D.new()
	mp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mp.albedo_texture = rampa
	plano.material_override = mp
	arbol.root.add_child(plano)
	plano.global_position = cam.global_position + Vector3(0, -1.98, -2.0)
	# Sumando seis instantes: una línea está siempre en el mismo sitio de la pantalla; un rizo, un destello o
	# una mota de espuma, no. (El menor de los seis daba falsos fallos: en todos hay algún rizo.) Por franjas
	# estrechas de columnas, que la línea es un arco y promediada en todo el ancho se borraba.
	const FRANJAS := [0.20, 0.24, 0.28, 0.32, 0.64, 0.68, 0.72, 0.76]
	# Sin el brillo del sol, que según la hora cae en esta esquina de la pantalla; el suelo no lleva luz.
	var sol := arbol.root.find_children("*", "DirectionalLight3D", true, false)[0] as DirectionalLight3D
	var alumbra := sol.light_cull_mask
	sol.light_cull_mask = 0
	var img: Image
	var sumas := []
	for vez in 6:
		if vez > 0:
			_parar(false)
			for i in 50:
				await arbol.process_frame
			_parar(true)
			cam.global_position.y = Oleaje.altura_en(Vector2(cam.global_position.x, cam.global_position.z)) + 0.5
		img = await _foto(arbol)
		for b in FRANJAS.size():
			var filas := PackedFloat32Array()
			for y in range(int(img.get_height() * 0.45), img.get_height() - 4):
				var s := 0.0
				for x in range(int(img.get_width() * FRANJAS[b]), int(img.get_width() * (FRANJAS[b] + 0.03)), 2):
					s += img.get_pixel(x, y).get_luminance()
				if vez > 0:
					s += sumas[b][filas.size()]
				filas.append(s)
			if vez == 0:
				sumas.append(filas)
			else:
				sumas[b] = filas
	var peor := 0.0
	for filas in sumas:
		var arriba := 0.0
		var salto := 0.0
		for i in range(12, filas.size()):
			salto = maxf(salto, absf(filas[i] - filas[i - 12]))
			arriba = maxf(arriba, filas[i])
		peor = maxf(peor, salto / maxf(arriba, 1e-4))
	sol.light_cull_mask = alumbra
	plano.queue_free()
	suelo.queue_free()
	var d1 := "el mayor cambio en 12 filas es el %.1f %% de la luz del agua" % (100.0 * peor)
	m.menor_que(peor, 0.045, "nadando, el fondo se ve seguido hasta el borde de la pantalla", d1)
	cam.queue_free()
	# Y sin estirarse: para que el rayo no se salga hay que encoger el desvío, y la primera manera de hacerlo
	# dejaba en la franja de abajo hilos verticales. Con un fondo a cuadros, cuánto cambia la imagen de arriba
	# abajo respecto a lo que cambia de lado.
	cam = _camara(arbol, 0.5, Vector3(0, -0.30, -1).normalized())
	var cuadros := Image.create(256, 256, false, Image.FORMAT_RGB8)
	for y in 256:
		for x in 256:
			cuadros.set_pixel(x, y, Color.WHITE if (x + y) % 2 == 0 else Color.BLACK)
	plano = MeshInstance3D.new()
	malla = PlaneMesh.new()
	malla.size = Vector2(16, 16)
	plano.mesh = malla
	mp = StandardMaterial3D.new()
	mp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mp.albedo_texture = ImageTexture.create_from_image(cuadros)
	plano.material_override = mp
	arbol.root.add_child(plano)
	plano.global_position = cam.global_position + Vector3(0, -2.0, -6.0)
	img = await _foto(arbol)
	plano.queue_free()
	var baja := 0.0
	var lado := 0.0
	for y in range(int(img.get_height() * 0.93), img.get_height() - 6, 2):
		for bx in [0.2, 0.7]:
			for x in range(int(img.get_width() * bx), int(img.get_width() * (bx + 0.12)), 2):
				var v := img.get_pixel(x, y).get_luminance()
				baja += absf(img.get_pixel(x, y + 4).get_luminance() - v)
				lado += absf(img.get_pixel(x + 4, y).get_luminance() - v)
	m.mayor_que(baja / lado, 0.45, "y sin estirarse en la franja de abajo",
		"en el último 7 %% de la pantalla, cambio de arriba abajo / de lado a lado: %.2f" % (baja / lado))
	cam.queue_free()
	# 2. El costado: una tabla que entra 0,7 m en agua honda. De arriba abajo, en cada columna, hay un solo
	# paso de «se ve la tabla» a «no se ve»: con más, hay una franja que la parte.
	cam = _camara(arbol, 0.5, Vector3(0, -0.12, -1).normalized())
	mat.set_shader_parameter("refleja", false)
	# Con fondo a 5 m: sin él la versión vieja no acertaba a nada y se quedaba mirando recto, sin partirla.
	suelo = _caja(arbol, cam.global_position + Vector3(0, -5.5, 0), Vector3(80, 0.4, 80), Color(0.1, 0.2, 0.3))
	var pie := cam.global_position + Vector3(0, 0, -5)
	pie.y = Oleaje.altura_en(Vector2(pie.x, pie.z))
	var tabla := _caja(arbol, pie + Vector3(0, 0.3, 0), Vector3(6, 2.0, 0.6), Color(1.0, 0.9, 0.1))
	# Inclinada como un costado: lo mojado se mete hacia dentro.
	tabla.rotation_degrees.x = 25.0
	# En calma y con ola en varios momentos: cuando una cresta queda a la altura del ojo, el rayo sube.
	cam.global_position.y += 1.5
	cam.look_at(pie, Vector3.UP)
	var partidas := 0
	var columnas := 0
	var vista_bajo := 0
	var por_vez := []
	for vez in 9:
		if vez > 0:
			if vez == 1:
				_parar(false)
				tabla.visible = false
				await _mar(arbol, 1.3)
				cam.look_at(cam.global_position + Vector3(0, -0.12, -1), Vector3.UP)
			_parar(false)
			for i in 500:
				await arbol.process_frame
				var sube := Oleaje.altura_en(Vector2(pie.x, pie.z)) - Oleaje.altura_en(Vector2(cam.global_position.x, cam.global_position.z))
				if i > 15 and sube > 0.25:
					break
			_parar(true)
			cam.global_position.y = Oleaje.altura_en(Vector2(cam.global_position.x, cam.global_position.z)) + 0.35
			pie.y = Oleaje.altura_en(Vector2(pie.x, pie.z))
			tabla.global_position.y = pie.y + 0.3
		tabla.visible = true
		var con := await _foto(arbol)
		var lo := int(_pixel(arbol, cam, pie + Vector3(0, 0.35, 0.3), con).y)
		# La cara, inclinada 25°, corta el agua a 0,19 m del eje.
		var hi := int(_pixel(arbol, cam, pie + Vector3(0, 0, 0.19), con).y)
		var malas := 0
		for x in range(int(con.get_width() * 0.35), int(con.get_width() * 0.65), 6):
			var pasos := 0
			var ve := true
			var seguidos := 0
			for y in range(lo, mini(hi + 170, con.get_height() - 4)):
				# Por el color, no por la diferencia con otra foto: entre dos fotos los rizos se mueven algo.
				var b := con.get_pixel(x, y)
				var v := b.r - b.b > (0.0 if ve else 0.06)
				# Cuenta el paso cuando dura: una mota de tres puntos es espuma o un destello.
				seguidos = seguidos + 1 if v != ve else 0
				if seguidos >= 4:
					pasos += 1
					ve = v
					seguidos = 0
				if v and y > hi + 4 and vez == 0:
					vista_bajo += 1
			columnas += 1
			malas += 1 if pasos > 1 else 0
		por_vez.append(malas)
		partidas += malas
	var d2 := "%d de %d columnas partidas (por momentos, de 96: %s); se ve tabla bajo el agua en %d puntos" % [
		partidas, columnas, por_vez, vista_bajo]
	m.menor_que(partidas, 120.0, "un costado que entra en el agua no se parte en dos", d2)
	m.mayor_que(vista_bajo, 96 * 8.0, "y su parte mojada se ve", d2)
	# 3. Su reflejo arranca en la flotación: una tabla oscura y, pegada a ella, agua igual de oscura.
	_parar(false)
	tabla.visible = false
	await _mar(arbol, 0.1)
	_parar(true)
	tabla.visible = true
	cam.global_position.y = Oleaje.altura_en(Vector2(cam.global_position.x, cam.global_position.z)) + 0.5
	pie.y = Oleaje.altura_en(Vector2(pie.x, pie.z))
	tabla.global_position.y = pie.y + 0.3
	var lo := int(_pixel(arbol, cam, pie + Vector3(0, 0.15, 0.3), img).y)
	mat.set_shader_parameter("refleja", true)
	mat.set_shader_parameter("transparente", false)
	(tabla.material_override as StandardMaterial3D).albedo_color = Color(0.02, 0.02, 0.02)
	var osc := await _foto(arbol)
	var claras := 0
	var mira := 0
	for x in range(int(osc.get_width() * 0.35), int(osc.get_width() * 0.65), 6):
		# La flotación de esta columna: la última fila oscura de la tabla.
		var f := lo
		while f < osc.get_height() - 60 and osc.get_pixel(x, f).get_luminance() < 0.12:
			f += 1
		var junto := 0.0
		for y in range(f + 1, f + 9):
			junto = maxf(junto, osc.get_pixel(x, y).get_luminance())
		var luego := 0.0
		for y in range(f + 14, f + 34):
			luego += osc.get_pixel(x, y).get_luminance() / 20.0
		mira += 1
		claras += 1 if junto > luego * 1.25 + 0.02 else 0
	var d3 := "%d de %d columnas con un hilo claro en la flotación" % [claras, mira]
	m.menor_que(float(claras) / mira, 0.15, "y su reflejo empieza en la misma flotación", d3)
	suelo.queue_free()
	tabla.queue_free()
	mat.set_shader_parameter("transparente", true)
	cam.queue_free()
	# 4. La sombra: en agua honda no hay suelo que la reciba y solo apaga algo la luz de dentro.
	cam = _camara(arbol, 3.0, Vector3(0, -0.75, -1).normalized())
	var luz := arbol.root.find_children("*", "DirectionalLight3D", true, false)[0] as DirectionalLight3D
	var antes := await _foto(arbol)
	var dir := -cam.global_basis.z
	var q := cam.global_position + dir * (3.0 / -dir.y)
	var toldo := _caja(arbol, q + luz.global_basis.z * 14.0, Vector3(5, 0.2, 5), Color.WHITE)
	toldo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	var sombra := await _foto(arbol)
	var c := Vector2(antes.get_size()) / 2.0
	var parte := _media(sombra, c, 50) / _media(antes, c, 50)
	toldo.queue_free()
	m.mayor_que(parte, 0.75, "en agua honda una sombra no es una mancha negra en la superficie",
		"a la sombra queda el %.0f %% de la luz" % (100.0 * parte))
	m.menor_que(parte, 0.98, "pero algo se nota", "a la sombra queda el %.0f %% de la luz" % (100.0 * parte))
	_parar(false)
	cam.queue_free()
	# 5. Con el ojo algo por debajo, el techo de agua refleja la misma niebla que hay delante: sin raya en el
	# horizonte. La primera versión lo pintaba casi negro.
	for hondo in [0.3, 1.5]:
		cam = _camara(arbol, -hondo, Vector3(0, 0, -1))
		_parar(true)
		var bajo := await _foto(arbol)
		_parar(false)
		cam.queue_free()
		var luces := PackedFloat32Array()
		for y in range(int(bajo.get_height() * 0.35), int(bajo.get_height() * 0.65)):
			var s := 0.0
			var n := 0
			for x in range(int(bajo.get_width() * 0.3), int(bajo.get_width() * 0.7), 8):
				s += bajo.get_pixel(x, y).get_luminance()
				n += 1
			luces.append(s / n)
		var raya := 0.0
		for i in range(16, luces.size()):
			raya = maxf(raya, absf(luces[i] - luces[i - 16]) / maxf(maxf(luces[i], luces[i - 16]), 0.01))
		m.menor_que(raya, 0.2, "a %.1f m de hondo no hay raya entre el techo y el agua" % hondo,
			"la luz cambia un %.0f %% en 16 filas" % (100.0 * raya))


## Los CONTORNOS (30-11-2026, el usuario, con una captura del muelle: "sigo viendo la línea en los contornos
## con objetos; las sombras no coinciden en el margen del muelle y el barco"). Un objeto que asoma ENTRE el
## ojo y el agua tapa el sitio donde cae el rayo refractado. El fondo, con un degradado, se tiene que ver
## seguido hasta el borde mismo del objeto: de frente (una tabla delante) y de lado (un muelle que se aleja).
static func _contornos(m: MarcoPruebas, arbol: SceneTree) -> void:
	await _mar(arbol, 0.1)
	var mat: ShaderMaterial = arbol.get_first_node_in_group("mar").get("_mat")
	mat.set_shader_parameter("refleja", false)
	for caso in ["de frente", "de lado"]:
		var cam := _camara(arbol, 2.6, Vector3(0, -0.6, -1).normalized())
		_parar(true)
		var ojo := cam.global_position
		var lado: bool = caso == "de lado"
		# El degradado va en la dirección en que se corre la imagen.
		var rampa := GradientTexture2D.new()
		rampa.fill_from = Vector2(0, 0)
		rampa.fill_to = Vector2(0, 1)
		rampa.gradient = Gradient.new()
		var plano := MeshInstance3D.new()
		var malla := PlaneMesh.new()
		malla.size = Vector2(60, 9)
		plano.mesh = malla
		var mp := StandardMaterial3D.new()
		mp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mp.albedo_texture = rampa
		mp.texture_repeat = false
		plano.material_override = mp
		arbol.root.add_child(plano)
		plano.global_position = ojo + Vector3(0, -2.6 - 1.8, -5.5)
		# Y el fondo sigue, oscuro, más allá del degradado: su canto de lejos también sería un borde.
		var lejos := _caja(arbol, plano.global_position + Vector3(0, -0.05, -100.5), Vector3(400, 0.1, 192.0), Color.BLACK)
		# La tabla, a un metro del agua, como el muelle. De lado, girada: su canto cruza la pantalla.
		var tabla := _caja(arbol, ojo + Vector3(0, -1.65, 2.0 - 1.4), Vector3(40, 0.1, 4.0), Color(0.5, 0.0, 0.0))
		if lado:
			tabla.rotation_degrees.y = -35.0
		var peor := INF
		for vez in 3:
			if vez > 0:
				_parar(false)
				for i in 40:
					await arbol.process_frame
				_parar(true)
				cam.global_position.y = Oleaje.altura_en(Vector2(ojo.x, ojo.z)) + 2.6
			var img := await _foto(arbol)
			var este := 0.0
			# Luz a `j` píxeles del canto, promediada a lo LARGO del canto en ventanas de 60 columnas: así los
			# rizos se van y queda la banda, que va paralela a él.
			for bx in [0.24, 0.30, 0.36, 0.42, 0.54, 0.60, 0.66, 0.72]:
				var suma := PackedFloat32Array()
				suma.resize(150)
				var cols := 0
				for x in range(int(img.get_width() * bx), int(img.get_width() * bx) + 60, 2):
					var y0 := -1
					for y in range(200, img.get_height() - 4):
						var c := img.get_pixel(x, y)
						if c.r > c.g + 0.12:
							y0 = y
							break
					if y0 < 360:
						continue
					cols += 1
					for j in 150:
						suma[j] += img.get_pixel(x, y0 - 4 - j).get_luminance()
				if cols < 20:
					continue
				var saltos := PackedFloat32Array()
				for j in range(6, 150):
					saltos.append(absf(suma[j] - suma[j - 6]) / cols)
				var mayor := 0.0
				for v in saltos:
					mayor = maxf(mayor, v)
				este = maxf(este, mayor)
			peor = minf(peor, este)
		plano.queue_free()
		lejos.queue_free()
		tabla.queue_free()
		_parar(false)
		cam.queue_free()
		await arbol.process_frame
		m.menor_que(peor, 0.05 if lado else 0.018, "el fondo se ve seguido hasta el canto de un objeto visto %s" % caso,
			"la luz cambia como mucho %.4f en 6 píxeles (lo blanco es 1)" % peor)
	mat.set_shader_parameter("refleja", true)


## Al GIRAR la vista el fondo no se mueve (30-11-2026, el usuario: "se ve otra cosa que se mueve con la visión
## del personaje, una curva en el margen de los objetos"). Marcas en el lecho y una tabla entre el ojo y el
## agua, como el muelle: se gira la cámara sin moverla y cada marca tiene que verse en su mismo rumbo, caiga
## en el centro de la pantalla, en el borde o junto al canto de la tabla. Que el agua corra la imagen del
## fondo no es el fallo; lo es que lo corra distinto según hacia dónde se mire.
static func _giro(m: MarcoPruebas, arbol: SceneTree) -> void:
	await _mar(arbol, 0.05)
	var mat: ShaderMaterial = arbol.get_first_node_in_group("mar").get("_mat")
	mat.set_shader_parameter("refleja", false)
	var cam := _camara(arbol, 2.6, Vector3(0, -0.6, -1).normalized())
	_parar(true)
	var ojo := cam.global_position
	var suelo := _caja(arbol, ojo + Vector3(0, -4.7, -40), Vector3(200, 0.2, 120), Color(0.5, 0.5, 0.5))
	var marcas := []
	for p in [Vector3(-2.2, -4.5, -4.2), Vector3(1.8, -4.5, -5.0), Vector3(-1.0, -4.5, -6.0), Vector3(2.6, -4.5, -7.5)]:
		marcas.append(_caja(arbol, ojo + p, Vector3(0.35, 0.1, 0.35), Color(1.0, 0.9, 0.0)))
	var tabla := _caja(arbol, ojo + Vector3(0, -1.65, -0.6), Vector3(40, 0.1, 2.0), Color(0.1, 0.0, 0.0))
	var peor := 0.0
	var linea := []
	for mc in marcas:
		mc.visible = false
	var rumbos := {}
	for giro in [Vector2(-0.35, 0.0), Vector2(-0.6, 0.0), Vector2(-0.85, 0.0), Vector2(-0.6, 0.3), Vector2(-0.6, -0.3)]:
		cam.global_basis = Basis.from_euler(Vector3(giro.x, giro.y, 0.0))
		for con_tabla in [true, false]:
			tabla.visible = con_tabla
			var limpia := await _foto(arbol)
			for i in marcas.size():
				marcas[i].visible = true
				var img := await _foto(arbol)
				marcas[i].visible = false
				var px := _pixel(arbol, cam, marcas[i].global_position, img)
				var c := Vector2.ZERO
				var n := 0
				# Alrededor de donde está: en toda la pantalla se colaban los destellos del sol, que cambian.
				for y in range(maxi(int(px.y) - 150, 60), mini(int(px.y) + 150, img.get_height() - 4), 2):
					for x in range(maxi(int(px.x) - 120, 0), mini(int(px.x) + 120, img.get_width()), 2):
						var a := img.get_pixel(x, y)
						var b := limpia.get_pixel(x, y)
						# Amarillea: sube el verde más que el azul. Un destello los sube por igual.
						if (a.g - b.g) - (a.b - b.b) > 0.06:
							c += Vector2(x, y)
							n += 1
				# Entera en la pantalla y sin nada delante.
				if n < 30 or px.x < 60 or px.x > img.get_width() - 60 or px.y > img.get_height() - 60:
					continue
				var p := c / n * arbol.root.get_viewport().get_visible_rect().size / Vector2(img.get_size())
				var dir := cam.project_ray_normal(p)
				if not rumbos.has(i):
					rumbos[i] = []
				rumbos[i].append(dir)
	for i in rumbos:
		for a in rumbos[i]:
			for b in rumbos[i]:
				peor = maxf(peor, rad_to_deg(a.angle_to(b)))
		linea.append(rumbos[i].size())
	_parar(false)
	for mc in marcas:
		mc.queue_free()
	tabla.queue_free()
	suelo.queue_free()
	cam.queue_free()
	mat.set_shader_parameter("refleja", true)
	m.mayor_que(linea.size(), 2.5, "hay marcas a la vista para comparar", "vistas por marca: %s" % [linea])
	m.menor_que(peor, 0.35, "al girar la vista, el fondo no se mueve",
		"la marca que más cambia de rumbo: %.2f° (vistas por marca: %s)" % [peor, linea])
	# El REFLEJO tampoco: un muro oscuro (un costado) cerca, y la luz del agua en los mismos puntos de delante
	# mirando más alto y más bajo. Al salirse el muro por arriba de la pantalla se borraba su reflejo, y ese
	# borde se movía con la vista.
	cam = _camara(arbol, 1.2, Vector3(0, -0.1, -1).normalized())
	_parar(true)
	mat.set_shader_parameter("transparente", false)
	ojo = cam.global_position
	var muro := _caja(arbol, ojo + Vector3(0, 0.0, -7.0), Vector3(30, 8.0, 0.5), Color(0.02, 0.02, 0.02))
	var luces := []
	for cabeceo in [0.0, -0.2, -0.35, -0.5, -0.65]:
		cam.global_basis = Basis.from_euler(Vector3(cabeceo, 0.0, 0.0))
		var img := await _foto(arbol)
		var fila := []
		for z in [-2.6, -3.5, -4.5, -5.5]:
			var q := ojo + Vector3(0, -1.2, z)
			var s := 0.0
			var n := 0
			for x in [-1.2, -0.8, 0.8, 1.2]:
				var px := _pixel(arbol, cam, q + Vector3(x, 0, 0), img)
				if px.x > 20 and px.x < img.get_width() - 20 and px.y > 120 and px.y < img.get_height() - 130:
					s += _media(img, px, 10)
					n += 1
			fila.append(s / n if n == 4 else -1.0)
		luces.append(fila)
	var cambia := 0.0
	for k in 4:
		var lo := INF
		var hi := -INF
		for fila in luces:
			if fila[k] >= 0.0:
				lo = minf(lo, fila[k])
				hi = maxf(hi, fila[k])
		if hi > lo:
			cambia = maxf(cambia, hi / maxf(lo, 1e-3) - 1.0)
	muro.queue_free()
	cam.queue_free()
	_parar(false)
	mat.set_shader_parameter("transparente", true)
	m.menor_que(cambia, 0.15, "al bajar la vista, el reflejo de un costado no se borra",
		"la luz del mismo punto del agua cambia hasta un %.0f %%: %s" % [100.0 * cambia, luces])
	# Y lo que se mira a través de mucha agua no se ve: manda el fondo pintado. La silueta de una loma sumergida
	# se veía nítida a cualquier distancia, una curva que se movía con la vista. Una loma a 14 m y otra a 110.
	cam = _camara(arbol, 2.6, Vector3(0, -0.1, -1).normalized())
	_parar(true)
	ojo = cam.global_position
	mat.set_shader_parameter("refleja", false)
	var sin_loma := await _foto(arbol)
	var cambios := []
	for lejos in [14.0, 110.0]:
		var loma := _caja(arbol, ojo + Vector3(0, -2.6 - 0.5 - 2.5, -lejos), Vector3(lejos * 0.6, 4.0, 0.5), Color(1.0, 0.9, 0.6))
		var foto := await _foto(arbol)
		# El pie de la loma, bien por debajo de la lámina, y el tramo de agua que cruza la mirada hasta él.
		cambios.append(_cambio(sin_loma, foto, _pixel(arbol, cam, ojo + Vector3(0, -2.6 - 2.0, -lejos), foto), 3))
		loma.queue_free()
		await arbol.process_frame
	_parar(false)
	cam.queue_free()
	mat.set_shader_parameter("refleja", true)
	var d9 := "cambio de la imagen por la loma de cerca %.3f, de lejos %.4f" % cambios
	m.mayor_que(cambios[0], 0.05, "una loma sumergida se ve de cerca", d9)
	m.menor_que(cambios[1], 0.01, "y no a través de mucha agua", d9)
