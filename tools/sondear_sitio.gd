extends SceneTree
## Imprime el relieve alrededor de un punto real (lat, lon): una rejilla de alturas en metros de juego,
## para elegir dónde va la planta de un asentamiento (costa, pendiente, fondo para el muelle).
##
##     godot --headless --path . -s tools/sondear_sitio.gd -- 18.342 -64.931 [radio_m] [paso_m]
##
## Solo lee datos (`Relieve`, `Archipielago`): no necesita autoloads ni render.

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var lat := float(a[0]) if a.size() > 0 else 18.342
	var lon := float(a[1]) if a.size() > 1 else -64.931
	var radio := float(a[2]) if a.size() > 2 else 400.0
	var paso := float(a[3]) if a.size() > 3 else 20.0
	var arch := load("res://assets/islas/archipielago.res") as Archipielago
	var rel := load("res://assets/islas/relieve_caribe.tres") as Relieve
	rel.cargar()
	var c := arch.de_lat_lon(lat, lon)
	print("centro (%.5f, %.5f) -> mundo x %.1f z %.1f" % [lat, lon, c.x, c.y])
	var cab := "      "
	var x := -radio
	while x <= radio:
		cab += "%6.0f" % x
		x += paso
	print(cab)
	var z := -radio
	while z <= radio:
		var fila := "%6.0f" % z
		x = -radio
		while x <= radio:
			fila += "%6.1f" % rel.altura_en(c + Vector2(x, z))
			x += paso
		print(fila)
		z += paso
	quit()
