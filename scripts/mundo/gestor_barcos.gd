extends Node3D
## Selector de embarcación en runtime. Instancia el barco elegido en este punto y
## permite cambiar con la acción `general_cambiar_barco` (TAB). El barco nuevo hereda la
## posición/rumbo del anterior. El agua, las flechas y el HUD lo reconocen por el
## grupo "barco_activo", así que no hay que cablear nada más.

@export var barcos: Array[PackedScene] = []   # lista de escenas de barco (lancha, balandra…)
@export var indice_inicial := 0
@export var altura_flotacion := 1.7           # Y a la que flota el barco (nivel de cubierta)

var _indice := 0
var _actual: Node3D
## El barco de una partida cargada (la parte "barco" de `PartidaGuardada`), que se instancia y nace
## con su estado (`Guardado.preparar_barco`). Lo guarda el autoload `Partida` antes de cambiar de
## escena y se lo entrega al primer gestor que arranca (`tomar_barco_pedido`).
##
## Vive en `Partida` y no en una variable estática de aquí A PROPÓSITO: para nombrar esta clase
## desde el autoload haría falta un `class_name`, y un autoload que nombra una clase que la caché
## de clases (`.godot/global_script_class_cache.cfg`) aún no tiene NO COMPILA — el 25-10-2026 eso
## dejó el juego sin menú principal.
var _pedido := {}


func _ready() -> void:
	if barcos.is_empty():
		push_warning("GestorBarcos: la lista 'barcos' está vacía.")
		return
	_indice = clampi(indice_inicial, 0, barcos.size() - 1)
	var pose := _pose_inicial()
	var partida := get_node_or_null(^"/root/Partida")
	if partida != null and partida.has_method("tomar_barco_pedido"):
		_pedido = partida.call("tomar_barco_pedido")
	if not _pedido.is_empty():
		for i in barcos.size():
			if barcos[i] != null and barcos[i].resource_path == String(_pedido.get("escena", "")):
				_indice = i
	# Diferido: en _ready el padre (MainWorld) aún está montando sus hijos y add_child()
	# sobre él falla ("Parent node is busy setting up children"). Se instancia al terminar.
	_instanciar.call_deferred(pose)


func _unhandled_input(event: InputEvent) -> void:
	# La cruceta del mando es de las baterías en batalla: ahí no cambia de barco.
	if event is InputEventJoypadButton and _en_batalla():
		return
	if Controles.pulsado(event, &"general_cambiar_barco"):
		if barcos.size() > 1:
			_siguiente()


func _en_batalla() -> bool:
	var b := get_tree().get_first_node_in_group("barco_activo")
	return b != null and bool(b.get("modo_battle"))


func _siguiente() -> void:
	var pose := _pose_actual()
	_indice = (_indice + 1) % barcos.size()
	_instanciar(pose)


# Instancia el barco actual con la pose dada (se añade al mundo, no como hijo del gestor,
# para que sus transforms sean en espacio mundo).
func _instanciar(pose: Transform3D) -> void:
	if _actual and is_instance_valid(_actual):
		_actual.remove_from_group("barco_activo")  # que el grupo no lo tenga ni un frame
		# Sacarlo del árbol YA (no solo queue_free, que es diferido): si sigue presente este
		# frame, su colisión solapa con el barco nuevo (misma posición) y move_and_slide
		# empuja al nuevo a otro sitio. remove_child lo quita del mundo físico al instante.
		var padre_ant := _actual.get_parent()
		if padre_ant:
			padre_ant.remove_child(_actual)
		_actual.queue_free()
		_actual = null

	var esc := barcos[_indice]
	if esc == null:
		return
	var b := esc.instantiate()
	if b is Node3D:
		(b as Node3D).transform = pose   # colocarlo ANTES de entrar al árbol (para base_y)
	if not _pedido.is_empty():
		Guardado.preparar_barco(b, _pedido)
		_pedido = {}
	get_parent().add_child(b)
	_actual = b as Node3D
	# El barco que instancia el gestor ES el del jugador, así que aquí es donde se le pone el
	# mando: el barco no debe decidirlo por su cuenta. El criterio "está en el grupo
	# barco_activo" no sirve, porque dos balandras instanciadas a mano entran las dos.
	if _actual is Barco:
		(_actual as Barco).tomar_mando_jugador()


func _pose_inicial() -> Transform3D:
	return Transform3D(Basis(), Vector3(global_position.x, altura_flotacion, global_position.z))


func _pose_actual() -> Transform3D:
	if _actual and is_instance_valid(_actual):
		var t := _actual.global_transform
		t.origin.y = altura_flotacion   # reponer altura (evita deriva por el balanceo)
		return t
	return _pose_inicial()
