extends SceneTree
## Como `sondear_sitio.gd`, pero en caracteres: ~ agua honda (< −3), - agua (< 0), . 0-2 m, : 2-5,
## + 5-10, # > 10. Para ver de un vistazo la costa y la pendiente donde va un asentamiento.
##
##     godot --headless --path . -s tools/sondear_sitio_mapa.gd -- lat lon [radio_x] [radio_z] [paso]

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var lat := float(a[0])
	var lon := float(a[1])
	var rx := float(a[2]) if a.size() > 2 else 300.0
	var rz := float(a[3]) if a.size() > 3 else 200.0
	var paso := float(a[4]) if a.size() > 4 else 8.0
	var arch := load("res://assets/islas/archipielago.res") as Archipielago
	var rel := load("res://assets/islas/relieve_caribe.tres") as Relieve
	rel.cargar()
	var c := arch.de_lat_lon(lat, lon)
	print("centro x %.1f z %.1f; columnas cada %.0f m desde x %.0f; filas desde z %.0f" % [c.x, c.y, paso, -rx, -rz])
	var z := -rz
	while z <= rz:
		var fila := "%5.0f " % z
		var x := -rx
		while x <= rx:
			var h := rel.altura_en(c + Vector2(x, z))
			fila += "~" if h < -3.0 else "-" if h < 0.0 else "." if h < 2.0 else ":" if h < 5.0 else "+" if h < 10.0 else "#"
			x += paso
		print(fila)
		z += paso
	quit()
