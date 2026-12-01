# Flota — documento de diseño

Qué barcos tiene *Marea Negra*, en qué orden se hacen y qué cambia de uno a otro. Cada barco
tiene además su ficha propia en esta carpeta (`balandra.md`, `lancha.md`…). Como en ellas,
**manda el documento**: si el juego no coincide, se corrige el juego.

---

## 1. Lo que decidió el usuario (28-10-2026)

- **Orden de trabajo:** lancha → goleta → bergantín → mercante → fragata → buque de guerra. La
  balandra ya está hecha y es la referencia.
- **El barco no va atado al jugador.** La historia es libre: el jugador mejora su economía y, por
  distintos medios, su flota. Ningún barco es «el del jugador» ni hay una progresión cerrada;
  cada uno es una embarcación más que se puede tener. El papel de cada barco en la historia
  queda para más adelante.
- **Los modelos viejos de goleta y barca no se usan.** La goleta se genera de nuevo; la barca
  está sin decidir.
- **Método único**, el de la balandra: piezas de Meshy por separado, montaje en Blender a escala
  real, partes y pesos, glTF y escena heredada de `scenes/barcos/barco_base.tscn`. Todo lo del
  casco (calado, flotación, rejilla, silueta, jarcia, tope de botavara) sale **medido** de sus
  mallas: ningún número de un barco vale para otro.

---

## 2. Los barcos

Época: la de la balandra, 1700-1730 (ver `balandra.md` §1).

| Barco | Aparejo | Cañones | Eslora | Ceñida | Papel propuesto | Estado |
|---|---|---|---|---|---|---|
| **Lancha** | vela al tercio, un palo | ninguno (pedrero sin decidir) | 7,3 m | ~55° | embarcación menor | prompts escritos (`lancha.md`) |
| **Balandra** | cangreja + foque | 4 de a 3 | 12 m | ~45° | pirata, contrabando | **completa** |
| **Goleta** | cuchillo, 2 palos con cangreja | 6-10 | 18-24 m | ~50° | pirata, guardacostas, correo | por empezar |
| **Bergantín** | 2 palos, cuadras en el trinquete | 10-16 | 24-30 m | ~60° | corsario, pirata grande | por empezar |
| **Mercante** | galeón o urca, 3 palos, cuadras | 4-8 (urca) / 30-50 (galeón) | 30-45 m | ~70°, lento | presa, Flota de Indias | por empezar |
| **Fragata** | 3 palos, cuadras (6ª clase) | 20-24 | 30-35 m | ~67° | Armada, caza piratas | por empezar |
| **Buque de guerra** | navío de 4ª clase, 3 palos | 50-60, dos baterías | 40-45 m | ~70° | lo más pesado del mar | por empezar |

Las cifras de eslora, cañones y ceñida son la propuesta inicial; cada ficha las fija al
generar.

---

## 3. Lo que cambia mecánicamente

- **Cuchillo contra cuadras.** La balandra y la goleta se trinan con **escotas** y ciñen ~45-50°.
  Las cuadras (bergantín, fragata, mercante, navío) se trinan con **brazas** que giran las vergas
  y ciñen 60-70°. Hoy solo está resuelto el cuchillo: el bergantín es el primero que obliga a
  hacer las brazas y las vergas que giran (`Aparejo`), y cada barco necesita **su polar**.
- **Más de un palo** = más de un `Aparejo` y más telas `SoftBody3D` por barco. El coste de física
  medido de la balandra (ver la memoria `presupuesto-mundo`) multiplicado por palo es lo que hay
  que vigilar desde la goleta.
- **Baterías.** Hasta la fragata los cañones van en una cubierta; el navío lleva dos, con portas.
  La balandra los lleva a barbeta porque su regala es baja (`balandra.md`, memoria
  `canon-reconstruido`).
- **Masa y gobierno.** Balance, guiñada, avance y velocidad máxima salen de cada casco medido,
  nunca de la balandra (memorias `casco-con-masa`, `casco-gobierno-y-masa`).

---

## 4. Cómo se baja cada pieza

Toda pieza de Meshy se baja a malla de juego con el protocolo
`claude-skills/blender-godot-rigging/protocolos/retopo-por-pieza.md`: el **tipo de pieza** elige
el método (perchas y barriles se reconstruyen por perfil, tablas por contorno, carpintería
midiendo, casco con media banda + decimado + MMG + espejo, telas y cabos no se retopologizan) y
**`blender_src/medir_retopo.py`** decide si se acepta. No se enseña una pieza hasta que el
informe sale aprobado.

Motivo: hasta ahora la retopología salía irregular. El decimado con MMG fue lo mejor en el casco
de la balandra, pero no salía siempre y dejó detalles que el usuario quiere mejorar.
