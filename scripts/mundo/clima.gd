extends Node
## Enciende el clima del juego: el viento de fondo sopla como sopla el alisio en la fecha del
## calendario (ver `ClimaCaribe`).
##
## Va en `main_world.tscn`, pero solo se enciende cuando ese mundo ES la escena que se juega. Las
## pruebas (`tests/pruebas.tscn`), la tormenta y las herramientas de `tools/` instancian el mismo
## mundo dentro de otra escena y fijan el viento a mano.


func _ready() -> void:
	var escena := get_tree().current_scene
	if escena != null and (escena == owner or escena == self):
		activar()


## La fecha ya no se lee de `user://calendario.cfg`: desde el 25-10-2026 va DENTRO de la partida
## guardada (`PartidaGuardada`), y la pone `Partida` antes de abrir el mundo —el 1-3-1715 en una
## partida nueva, la guardada al cargar—. Aquí solo se hace soplar el viento de esa fecha.
func activar() -> void:
	Viento.seguir_calendario = true
	Viento.aplicar_calendario()
	Oleaje.rolar_de_golpe()
	var cielo := get_parent().get_node_or_null("Cielo")
	if cielo != null:
		cielo.set("seguir_calendario", true)
