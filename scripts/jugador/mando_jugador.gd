class_name MandoJugador
extends Node

## Traduce teclado, ratón y mando en ÓRDENES para el barco del que cuelga. Es "el jugador al timón".
##
## Existe porque `Barco` no debe leer el teclado: `Input.is_key_pressed` y `_unhandled_input`
## son globales, así que con dos barcos en el agua los dos obedecían la misma tecla. Medido con
## `tools/quien_obedece.tscn` antes del cambio: dos balandras giraban **+26,21° las dos**,
## idénticos a la centésima — no es que se parecieran, es que leían la misma entrada. Y fallaba
## por triplicado (timón, velas y cañones), porque salía de sitios distintos.
##
## Con el mando aquí no puede repetirse: sólo hay un jugador y está en un barco. Un capitán de
## IA se cuelga igual del suyo y llama a los mismos métodos, sin tocar el teclado.
##
## El vocabulario del barco es: `orden_timon`, `set_vela_delantera/trasera`, `set_ancla`,
## `apuntar`, `apuntar_fino` y `disparar_banda`.
##
## La navegación rápida (`Travesia`, con la T) también es del jugador y no del barco: cuelga de
## aquí como hijo "Travesia".

## Las teclas y botones son acciones del Input Map, por secciones (`barco_*` y `batalla_*`), y las
## reparte el autoload `Controles`: este nodo no sabe si se juega con teclado o con mando. El timón
## es ANALÓGICO: el stick lo lleva en proporción y las teclas dan la caña entera.

## Grados por píxel de ratón, a los lados y en elevación.
@export var punteria_lateral := 0.12
@export var punteria_elevacion := 0.06
## Grados por segundo con el stick derecho a fondo, a los lados y en elevación.
@export var punteria_stick_lateral := 12.0
@export var punteria_stick_elevacion := 6.0

var _barco: Barco
var _travesia: Travesia


func _ready() -> void:
	_barco = get_parent() as Barco
	if _barco == null:
		push_warning("MandoJugador: tiene que colgar de un Barco")
		set_process_unhandled_input(false)
		set_physics_process(false)
		return
	_travesia = Travesia.new()
	_travesia.name = "Travesia"
	_travesia.barco = _barco
	add_child(_travesia)
	_ready_senales()


## Con el personaje andando por cubierta el mando calla: el WASD es suyo para moverse.
func _mandando() -> bool:
	return _barco != null and bool(_barco.gobierno)


func _ready_senales() -> void:
	if _barco.has_signal("impacto_recibido"):
		_barco.impacto_recibido.connect(func(_donde): Controles.vibrar(0.6, 1.0, 0.5))


func _physics_process(delta: float) -> void:
	if not _mandando():
		_barco.orden_timon = 0.0
		return
	_barco.orden_timon = Input.get_axis(&"barco_estribor", &"barco_babor")
	# El stick derecho apunta en batalla, salvo con LT sostenido, que es para girar la cámara.
	if _barco.modo_battle and not Input.is_action_pressed(&"camara_girar"):
		var p := Input.get_vector(&"batalla_apuntar_izquierda", &"batalla_apuntar_derecha",
			&"batalla_apuntar_abajo", &"batalla_apuntar_arriba")
		if p != Vector2.ZERO:
			_barco.apuntar_fino(p.x * punteria_stick_lateral * delta,
				p.y * punteria_stick_elevacion * delta)


func _unhandled_input(event: InputEvent) -> void:
	if not _mandando():
		return
	if event is InputEventMouseMotion and _barco.modo_battle:
		# El botón DERECHO es el de girar la cámara y sigue mandando: mientras se sostiene, el
		# ratón no apunta.
		if not Input.is_action_pressed(&"camara_girar"):
			var rel := (event as InputEventMouseMotion).relative
			_barco.apuntar_fino(rel.x * punteria_lateral, -rel.y * punteria_elevacion)
		return
	if Controles.pulsado(event, &"barco_vela_delantera"):
		_barco.set_vela_delantera(not _barco.vela_delantera)
	elif Controles.pulsado(event, &"barco_vela_trasera"):
		_barco.set_vela_trasera(not _barco.vela_trasera)
	elif Controles.pulsado(event, &"barco_ancla"):
		_barco.set_ancla(not _barco.anclado)
	elif Controles.pulsado(event, &"barco_travesia"):
		_travesia.siguiente()
	elif Controles.pulsado(event, &"batalla_modo"):
		_barco.modo_battle = not _barco.modo_battle
		print("%s: modo battle %s (%d balas)"
			% [_barco.nombre, "ON" if _barco.modo_battle else "OFF", _barco.municion])
	elif not _barco.modo_battle:
		return
	elif Controles.pulsado(event, &"batalla_disparar"):
		var n := _barco.disparar_banda()
		if n > 0:
			Controles.vibrar(0.5, 0.9, 0.45)
			print("%s: fuego de %s, %d piezas, quedan %d balas"
				% [_barco.nombre, _barco.banda_apuntada, n, _barco.municion])
	elif Controles.pulsado(event, &"batalla_proa"):
		_barco.apuntar("proa")
	elif Controles.pulsado(event, &"batalla_popa"):
		_barco.apuntar("popa")
	elif Controles.pulsado(event, &"batalla_babor"):
		_barco.apuntar("babor")
	elif Controles.pulsado(event, &"batalla_estribor"):
		_barco.apuntar("estribor")
	elif Controles.pulsado(event, &"batalla_municion"):
		_barco.municion_actual = Municion.siguiente(_barco.municion_actual)
		print("%s: cargando %s (%d)" % [_barco.nombre, _barco.municion_actual,
			_barco.municion])
	else:
		return
	get_viewport().set_input_as_handled()
