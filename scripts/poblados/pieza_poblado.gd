class_name PiezaPoblado
extends Resource

## Una pieza colocada en la planta de un asentamiento: qué es y dónde va, en el plano LOCAL del
## asentamiento (metros; x a lo largo de la orilla, z hacia el agua; ver `Asentamiento.giro`).
##
## La altura no se guarda: la decide el relieve al construir (`Poblado.planificar`).

## Qué pieza del kit (`KitPoblado.TIPOS`): "casa_a", "almacen", "fuerte", "muelle"…
@export var tipo := "casa_a"
## Centro de su planta, en el plano local del asentamiento (m).
@export var posicion := Vector2.ZERO
## Giro sobre la vertical respecto al plano del asentamiento (grados). Con 0 la fachada mira a +z, al
## agua.
@export var giro := 0.0
## Solo para el muelle: su largo (m), de la raíz en tierra a la cabeza. La `posicion` es la RAÍZ.
@export var largo := 0.0
## Índice de la pieza sobre la que va (−1: sobre el terreno). Los cañones de costa van sobre la terraza
## del fuerte.
@export var sobre := -1
