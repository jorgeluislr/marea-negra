extends Node
## Imprime el plan de un asentamiento pieza a pieza: terreno mínimo y máximo bajo su planta, zócalo y
## suelo, para mover las piezas en el .tres hasta que asienten (sin abrir el juego).
##
##     godot --headless --path . tools/plan_poblado.tscn -- res://assets/poblados/charlotte_amalie.tres

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var ruta := a[0] if a.size() > 0 else "res://assets/poblados/charlotte_amalie.tres"
	var asent := load(ruta) as Asentamiento
	var arch := load("res://assets/islas/archipielago.res") as Archipielago
	var rel := load("res://assets/islas/relieve_caribe.tres") as Relieve
	rel.cargar()
	if a.size() > 2 and a[1] == "buscar":
		buscar(asent, arch, rel, a[2], float(a[3]), float(a[4]), float(a[5]), float(a[6]), float(a[7]) if a.size() > 7 else 0.0)
		get_tree().quit()
		return
	var plan := Poblado.planificar(asent, arch, rel)
	var anc: Vector2 = plan["ancla"]
	print("%s: ancla %s, centro %s, radio %.0f m" % [asent.nombre, anc, plan["centro"], plan["radio"]])
	print(" i  tipo          local            tmin   suelo  zócalo")
	for d in plan["piezas"]:
		var p := asent.piezas[int(d["indice"])]
		var tmin := float(d.get("tmin", NAN))
		var z := float(d["suelo"]) - float(d["pie"])
		var marca := "  <<<" if (z > 2.5 and KitPoblado.es_edificio(d["tipo"])) or tmin < 0.0 else ""
		print("%2d  %-12s  %-15s  %5.2f  %5.2f  %5.2f%s" % [d["indice"], d["tipo"], p.posicion, tmin, d["suelo"], z, marca])
		if d["tipo"] == "muelle":
			print("    muelle: raíz %.2f m, cabeza %.2f m" % [rel.altura_en(d["raiz"]), rel.altura_en(d["cabeza"])])
	for s in solapes(asent, arch):
		print("  SE PISAN: " + s)
	get_tree().quit()


## `-- <ruta> buscar <tipo> <x0> <x1> <z0> <z1> [giro]`: los 12 mejores centros (plano local, cada 2 m)
## para una pieza de ese tipo: en tierra (terreno ≥ 0,3 m en toda su planta, muestreada cada 2 m) y con
## el menor desnivel, que es el zócalo que llevará.
static func buscar(asent: Asentamiento, arch: Archipielago, rel: Relieve, tipo: String, x0: float, x1: float,
		z0: float, z1: float, giro: float) -> void:
	var hu := asent.kit.huella(tipo)
	var b := Basis(Vector3.UP, deg_to_rad(asent.giro + giro))
	var r: Array = []
	var x := x0
	while x <= x1:
		var z := z0
		while z <= z1:
			var c := asent.a_mundo(arch, Vector2(x, z))
			var tmin := INF
			var tmax := -INF
			for iz in int(hu.y / 2.0) + 1:
				for ix in int(hu.x / 2.0) + 1:
					var l := b * Vector3(minf(ix * 2.0, hu.x) - hu.x * 0.5, 0.0, minf(iz * 2.0, hu.y) - hu.y * 0.5)
					var h := rel.altura_en(c + Vector2(l.x, l.z))
					tmin = minf(tmin, h)
					tmax = maxf(tmax, h)
			if tmin >= 0.3:
				r.append([tmax - tmin, x, z, tmin])
			z += 2.0
		x += 2.0
	r.sort_custom(func(p, q): return p[0] < q[0])
	for k in mini(12, r.size()):
		print("  (%5.0f, %5.0f)  desnivel %.2f m, tmin %.2f" % [r[k][1], r[k][2], r[k][0], r[k][3]])


## Pares de piezas cuyas plantas se pisan (los cañones van sobre el fuerte y no cuentan).
static func solapes(asent: Asentamiento, arch: Archipielago) -> PackedStringArray:
	var r := PackedStringArray()
	for i in asent.piezas.size():
		if asent.piezas[i].sobre >= 0:
			continue
		for j in range(i + 1, asent.piezas.size()):
			if asent.piezas[j].sobre >= 0:
				continue
			if not Geometry2D.intersect_polygons(asent.esquinas(arch, i), asent.esquinas(arch, j)).is_empty():
				r.append("%d %s %s × %d %s %s" % [i, asent.piezas[i].tipo, asent.piezas[i].posicion,
					j, asent.piezas[j].tipo, asent.piezas[j].posicion])
	return r
