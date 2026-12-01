# Lancha — documento de diseño

Ficha viva de la lancha de *Marea Negra*. Como en `balandra.md`: cada decisión se anota con su
motivo, y si el modelo no coincide con el documento, **manda el documento**.

---

## 1. Tipo de barco

**Lancha de barco de hacia 1715**: bote abierto de un palo, sin cubierta, con bancadas. Es una
embarcación más de la flota (`flota.md`); su papel en la historia se decide más adelante.

**Aparejo: vela al tercio** (*standing lug*): vela cuadrilátera envergada en una verga que se iza
oblicua al palo, con botavara. Es el aparejo propio de los botes de la época, y es **el mismo que
tiene la lancha actual**, así que los huesos `vela` (trimado) y `driza` (izado de la verga) siguen
valiendo. Se trima por escota, como el cuchillo, y ciñe peor que la balandra (~55°).

---

## 2. Decisiones (28-10-2026)

- **Se rehace por piezas nuevas en Meshy**, no se retopologiza la malla actual (`Mesh_0`,
  444 835 vértices con casco y vela en una sola malla). Decisión del usuario.
- **Vela y bandera con físicas** (`SoftBody3D`), como en la balandra; dejan el shader.
- **Sin cañones** de momento. Un pedrero en la proa queda como opción, sin decidir.
- **Bote abierto: el interior se ve.** Las bancadas y el plan van como piezas aparte y se encajan
  midiendo contra el forro (rayos desde crujía, recorte en x y z, como la cubierta de la balandra).
  El forro se pide liso por dentro: las cuadernas generadas salen como ruido soldado al casco.
- **La madera, con la hoja 2D de la balandra como referencia de estilo**, para que la flota tenga
  el mismo tono.

---

## 3. Medidas (propuesta — se fijan antes de generar)

| Dimensión | Valor |
|---|---|
| Eslora | 7,3 m |
| Manga | 2,1 m |
| Puntal (borda → quilla) | 0,85 m |
| Bancadas | 4, de 25 cm de ancho; recortadas a cada manga |
| Palo (sobre la quilla) | 6,2 m, 14 → 7 cm |
| Verga | 3,8 m, 8 cm |
| Botavara | 3,9 m, 8 cm |
| Vela (grátil / envergue / pujamen / baluma) | 3,0 / 3,7 / 3,8 / 5,4 m (~15 m²) |
| Timón (pala) | 1,1 × 0,35 m |
| Caña | 1,3 m |

Calado, flotación, colisión, cámara y tope de botavara se **miden** del casco montado.

---

## 4. Generación en Meshy

Prompts en `fuentes/prompts_meshy.md`, sección «Lancha por piezas»:

| # | Piezas | Calidad |
|---|---|---|
| 1 | casco + bancadas + plan + timón | ultra |
| 2 | palo + verga + botavara | alta |
| 3 | vela al tercio | **opcional**: la vela se construye como malla de quads propia y puede llevar la lona horneada de la balandra |

Bandera y cabos no se piden a Meshy (paño de quads y curvas con bevel).

---

## 5. De Meshy a malla de juego

Por el protocolo `retopo-por-pieza.md` de la skill, pieza a pieza:

| Pieza | Tipo | Método |
|---|---|---|
| Casco | casco | media banda → decimar → MMG → espejo |
| Palo, verga, botavara | revolución | perfil medido + torno + UV cilíndrica; la horquilla de la botavara aparte |
| Bancadas, plan | plana | contorno por bisección + rejilla |
| Timón | compuesta | pala (plana) + mecha (revolución); herrajes a la textura |
| Vela, bandera | paño | malla de quads a la densidad del foque de la balandra (vértices/m²) |
| Cabos | cabo | curva + bevel con UV construida |

Cada pieza se acepta con `medir_retopo.informe()` antes de enseñarla.

---

## 6. Pendiente, por orden

1. Que el usuario genere y descargue las piezas (originales a `fuentes/crudo/`, con PowerShell).
2. Reconectar el MCP de Blender (desconectado el 28-10-2026).
3. Montaje a escala real, partes, pesos y exportación.
4. Escena heredada de `barco_base.tscn` con su `Aparejo`, telas y valores medidos.
