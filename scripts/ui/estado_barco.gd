class_name EstadoBarco
extends HBoxContainer

## Fila de iconos de estado: las dos velas, el ancla, timón o cubierta y el modo batalla. Las
## teclas o botones se leen de `Controles`, no se escriben aquí: si cambian, el rótulo sigue, y
## dicen la tecla o el botón del mando según con qué se esté jugando.
##
## Con el jugador andando por cubierta el teclado es del personaje, y la línea `Ayuda` lo dice.

var barco: Node

@onready var _proa := $VelaProa as IconoEstado
@onready var _popa := $VelaPopa as IconoEstado
@onready var _ancla := $Ancla as IconoEstado
@onready var _timon := $Timon as IconoEstado
@onready var _batalla := $Batalla as IconoEstado
@onready var _travesia := $Travesia as IconoEstado
## El motivo de un corte de la navegación rápida, unos segundos.
@onready var _aviso := get_node_or_null(^"../AvisoTravesia") as Label
@onready var _ayuda := get_node_or_null(^"../Ayuda") as Label


func _process(_delta: float) -> void:
	visible = barco != null
	if barco == null:
		return
	var mando := barco.get_node_or_null(^"MandoJugador")
	var gobierno := bool(barco.get("gobierno"))
	_proa.activo = bool(barco.get("vela_delantera"))
	_popa.activo = bool(barco.get("vela_trasera"))
	_ancla.activo = bool(barco.get("anclado"))
	_batalla.activo = bool(barco.get("modo_battle"))
	_timon.activo = gobierno
	_proa.poner("foque", Controles.etiqueta(&"barco_vela_delantera") if gobierno else "")
	_popa.poner("mayor", Controles.etiqueta(&"barco_vela_trasera") if gobierno else "")
	_ancla.poner("ancla", Controles.etiqueta(&"barco_ancla") if gobierno else "")
	_batalla.poner("batalla", Controles.etiqueta(&"batalla_modo") if gobierno else "")
	_timon.poner("timón" if gobierno else "cubierta", Controles.etiqueta(&"general_timon_cubierta"))
	if _ayuda != null:
		_ayuda.visible = not gobierno
		if _ayuda.visible:
			_ayuda.text = "%s andar   %s correr   %s saltar   %s interactuar" % [
				Controles.etiqueta_de([&"pie_adelante", &"pie_izquierda", &"pie_atras",
					&"pie_derecha"]), Controles.etiqueta(&"pie_correr"),
				Controles.etiqueta(&"pie_saltar"), Controles.etiqueta(&"pie_interactuar")]
	var tr := mando.get_node_or_null(^"Travesia") if mando != null else null
	var n := int(tr.get("multiplicador")) if tr != null else 1
	_travesia.activo = n > 1
	_travesia.triangulos = n
	_travesia.poner("×%d" % n, Controles.etiqueta(&"barco_travesia") if gobierno else "")
	if _aviso != null:
		var a := String(tr.call("aviso")) if tr != null else ""
		_aviso.visible = a != ""
		_aviso.text = "Travesía: %s" % a
