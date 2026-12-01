class_name AgujaRosa
extends Control

## Una aguja de la rosa, dibujada apuntando ARRIBA (al norte) y girada por la rosa con
## `rotation_degrees`, que es el rumbo de carta: 0 al norte y en sentido horario, igual que el
## giro de un `Control` con la y de la pantalla hacia abajo.
##
## RUMBO es la proa al timón; PERSONAJE, hacia dónde mira el personaje a pie (más fina y en tinta,
## para que no se confunda con la del barco); BARCO, la marca del aro que dice por dónde queda el
## barco cuando uno se ha bajado de él.

enum Forma { RUMBO, VIENTO, PERSONAJE, BARCO }

@export var forma := Forma.RUMBO:
	set(v):
		if v != forma:
			forma = v
			queue_redraw()
@export var color := EstiloHud.ROJO_CARTA


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5
	match forma:
		Forma.RUMBO:
			var punta := c + Vector2(0, -r * 0.72)
			var cola := c + Vector2(0, r * 0.3)
			var ancho := r * 0.09
			draw_colored_polygon(PackedVector2Array([punta, c + Vector2(ancho, 0), cola,
				c + Vector2(-ancho, 0)]), color)
			draw_circle(c, r * 0.06, EstiloHud.LATON)
		Forma.PERSONAJE:
			# Una flecha de tinta con punta de lanza y la cola en anillo: un puntero, no un barco.
			var punta := c + Vector2(0, -r * 0.7)
			var base := c + Vector2(0, -r * 0.46)
			var ancho := r * 0.1
			draw_line(c + Vector2(0, r * 0.22), base, EstiloHud.TINTA, r * 0.035, true)
			draw_colored_polygon(PackedVector2Array([punta, base + Vector2(ancho, r * 0.04),
				base + Vector2(0, -r * 0.03), base + Vector2(-ancho, r * 0.04)]), EstiloHud.TINTA)
			draw_arc(c + Vector2(0, r * 0.28), r * 0.06, 0.0, TAU, 24, EstiloHud.TINTA, r * 0.03, true)
			draw_circle(c, r * 0.05, EstiloHud.LATON)
		Forma.BARCO:
			# Un barquito en el aro: casco de media luna y vela, con la proa hacia fuera.
			var p := c + Vector2(0, -r * 0.9)
			var s := r * 0.11
			var casco := PackedVector2Array([p + Vector2(-s, 0), p + Vector2(s, 0),
				p + Vector2(s * 0.6, s * 0.45), p + Vector2(-s * 0.6, s * 0.45)])
			draw_colored_polygon(casco, color)
			draw_line(p, p + Vector2(0, -s * 1.3), EstiloHud.TINTA, maxf(1.0, r * 0.015), true)
			draw_colored_polygon(PackedVector2Array([p + Vector2(0, -s * 1.25),
				p + Vector2(s * 0.75, -s * 0.15), p + Vector2(0, -s * 0.15)]), EstiloHud.PERGAMINO)
			var borde := casco.duplicate()
			borde.append(casco[0])
			draw_polyline(borde, EstiloHud.TINTA, 1.0, true)
		Forma.VIENTO:
			# En el aro, apuntando hacia dentro: el viento entra por ahí.
			var fuera := c + Vector2(0, -r * 1.0)
			var dentro := c + Vector2(0, -r * 0.8)
			draw_line(fuera, dentro, color, r * 0.05, true)
			draw_colored_polygon(PackedVector2Array([dentro + Vector2(0, r * 0.08),
				dentro + Vector2(-r * 0.07, -r * 0.02), dentro + Vector2(r * 0.07, -r * 0.02)]),
				color)
