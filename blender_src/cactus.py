"""Modelo del cactus de columna (*Pilosocereus royenii*) para `Vegetacion`.

    blender --background --python blender_src/cactus.py

Como en su imagen de Meshy (`assets/textures/vegetacion/impostor_cactus.png`, de la que es el impostor):
un tronco leñoso corto que a menos de un metro se abre en columnas verdes azuladas, rectas y de alturas
distintas, cada una con un codo leñoso donde nace y la punta redonda con lana blanca. Es rígido (meneo 0)
y no tiene hojas, así que no lleva modelo de hojas sueltas.

Atlas (`cactus.png` y `cactus_nor.png`), tres filas: la piel (`cactus_piel`, la textura de Meshy hecha
repetible por periodos con `textura_meshy.py ... periodica`, con sus colores), la madera del tronco y los
codos (`bark_brown_01` de Poly Haven al pardo de la imagen) y la lana de las puntas: recortada de
`fuentes/crudo/vegetacion/Meshy_AI_pilosocereus_column_detail.png` (el usuario, 5-11-2026), sin la flor,
que de lejos se leía como un pegote blanco; la lana con sus espinas es lo propio del Pilosocereus.

La piel trae seis costillas por baldosa: una baldosa da la vuelta a la columna, así que la columna tiene
seis costillas, y a lo largo se repite cada vuelta (la baldosa es cuadrada).
"""

import math
import os
import random
import sys

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import plantas_comun as pc  # noqa: E402

NOMBRE = "cactus"
ALTO = 4.0                  # m, el de `Vegetacion.ALTO`
ANCHO = 2.18                # m: ALTO × la proporción de su imagen (0,546)
ATLAS = 1024
FILA_PIEL = (0, 256)
FILA_MADERA = (256, 256)
FILA_LANA = (512, 256)
ALTO_ATLAS = 768
LANA = os.path.join(pc.RAIZ, "fuentes", "crudo", "vegetacion", "Meshy_AI_pilosocereus_column_detail.png")
# px de su imagen (1152 × 1536): la cúpula de lana a la izquierda del tallo de la flor, hasta donde asoma
# la piel verde por debajo.
CAJA_LANA = (378, 440, 600, 790)
TEJAS = 4                   # baldosas de la fila a lo largo (u de 0 a 1)
RADIO = 0.12                # m, el de una columna (55 px de 234 px/m en su imagen)
LADOS = 8
CAJA_TRONCO = (240, 850, 290, 930)    # px del impostor: el pardo del tronco


def hacer_atlas():
    imp = os.path.join(pc.IMPOSTORES, "impostor_cactus.png")
    piel, nor_piel = pc.fila_corteza("cactus_piel", np.array([0.383, 0.532, 0.428]), ATLAS, FILA_PIEL[1],
                                     FILA_PIEL[1], propia=True)
    color_madera = pc.color_medio(imp, CAJA_TRONCO)
    madera, nor_madera = pc.fila_corteza("bark_brown_01", color_madera, ATLAS, FILA_MADERA[1], FILA_MADERA[1])
    lana, nor_lana = _textura_lana(piel)
    atlas = np.concatenate([piel, madera, lana], axis=0)
    normales = np.concatenate([nor_piel, nor_madera, nor_lana], axis=0)
    img = pc.guardar(atlas, os.path.join(pc.IMPOSTORES, "cactus.png"))
    pc.guardar(normales, os.path.join(pc.IMPOSTORES, "cactus_nor.png"), datos=True)
    print("cactus: madera del color %s de su imagen" % np.round(color_madera, 3))
    return img


def _textura_lana(piel):
    """La fila de la lana: u da la vuelta a la columna (desde el eje x) y v baja desde la cima (0) hasta
    donde acaba la lana (1). Debajo, la PIEL de la columna en el mismo ángulo, para que sus costillas y
    filas de espinas sigan hasta la cima (el usuario, 14-11-2026: con el verde de la foto las puntas no
    llevaban la alineación de los troncos); encima, solo lo blanco de la lana de su imagen (el recorte,
    cuatro veces alrededor y en espejo una sí y otra no, así no hay costura), y arriba del todo, toda
    lana. Las normales, del relieve de la luminancia: los mechones y las espinas."""
    img = pc.leer(LANA)
    x0, y0, x1, y1 = CAJA_LANA
    rec = pc.rellenar(img[y0:y1, x0:x1].copy())
    rec[..., 3] = 1.0          # lo que fuera fondo ya tiene el color medio de la lana
    a = pc.encajar(rec, ATLAS // 4, FILA_LANA[1])[..., :3]
    foto = np.concatenate([a, a[:, ::-1], a, a[:, ::-1]], axis=1).astype(np.float32)
    alto, ancho = foto.shape[:2]
    # La piel en el ángulo de cada columna de píxeles: el tubo (`Malla.tubo`, columna vertical) empieza
    # su vuelta en +y (90°) y gira como u aquí, así que v_piel = u - 1/4. A lo largo, la piel sube hacia
    # la cima (v = 0) a su escala: un paso de la fila por cada metro × u por metro.
    u = (np.arange(ancho) + 0.5) / ancho
    fil = (((u - 0.25) % 1.0) * piel.shape[0]).astype(int)
    upm = 1.0 / (TEJAS * 2 * math.pi * RADIO)
    m_por_fila = (LANA_BAJA + RADIO * 1.1) / alto
    col = ((400 - np.arange(alto) * m_por_fila * upm * piel.shape[1]) % piel.shape[1]).astype(int)
    debajo = piel[fil[None, :], col[:, None], :3]
    lum = foto.mean(axis=2)
    sat = foto.max(axis=2) - foto.min(axis=2)
    blanco = np.clip((lum - 0.50) / 0.15, 0, 1) * np.clip((0.30 - sat) / 0.12, 0, 1)
    arriba = np.clip((0.55 - np.arange(alto) / alto) / 0.2, 0, 1)[:, None]     # la cima, toda lana
    mezcla = np.maximum(blanco, arriba)[..., None]
    lana = (debajo * (1 - mezcla) + foto * mezcla).astype(np.float32)
    lum = lana.mean(axis=2)
    gy, gx = np.gradient(lum)
    n = np.stack([-gx * 4.0, gy * 4.0, np.ones_like(lum)], axis=2)
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return lana, (n * 0.5 + 0.5).astype(np.float32)


def _rigido(z):
    return 0.0


LANA_BAJA = 0.24      # m que baja la lana por la columna desde su punta


def _punta(m, base, r, alto_cap):
    """Remate de una columna: una cúpula de LANA blanca con espinas, como en su imagen (el usuario,
    5-11-2026), que empieza LANA_BAJA por debajo de `base` (donde acaba la piel), engorda un poco sobre la
    columna, y se cierra en la cima. Cada aro, a su altura de la imagen recortada (v)."""
    # (altura sobre `base`, radio relativo, v de la fila: 0 la cima, 1 donde acaba la lana)
    aros_def = ((-LANA_BAJA, 1.0, 1.0), (-LANA_BAJA * 0.4, 1.07, 0.6), (alto_cap * 0.55, 0.85, 0.22))
    aros = []
    for z, rf, v in aros_def:
        aros.append((v, [m.bm.verts.new(base + np.array([r * rf * math.cos(2 * math.pi * k / LADOS),
                                                         r * rf * math.sin(2 * math.pi * k / LADOS), z]))
                         for k in range(LADOS)]))
    cima = m.bm.verts.new(base + np.array([0, 0, alto_cap]))

    def v_(v):
        return m.v_fila(FILA_LANA[0], FILA_LANA[1], v)
    for i in range(len(aros) - 1):
        va, a0 = aros[i]
        vb, a1 = aros[i + 1]
        for k in range(LADOS):
            k1 = (k + 1) % LADOS
            u0, u1 = k / LADOS, (k + 1) / LADOS
            m.cara([a0[k], a0[k1], a1[k1], a1[k]], [(u0, v_(va)), (u1, v_(va)), (u1, v_(vb)), (u0, v_(vb))],
                   [0.0] * 4, redonda=True)
    vt, at = aros[-1]
    for k in range(LADOS):
        k1 = (k + 1) % LADOS
        u0, u1 = k / LADOS, (k + 1) / LADOS
        m.cara([at[k], at[k1], cima], [(u0, v_(vt)), (u1, v_(vt)), ((u0 + u1) / 2, v_(0.0))], [0.0] * 3,
               redonda=True)


def hacer_malla(rng):
    m = pc.Malla(NOMBRE, ALTO_ATLAS)
    upm = 1.0 / (TEJAS * 2 * math.pi * RADIO)      # una baldosa a lo largo por cada vuelta
    # El tronco: leñoso, más ancho en el pie.
    zs = np.linspace(0.0, 0.95, 4)
    m.tubo([np.array([0, 0, z]) for z in zs], [0.13 + 0.05 * max(0.0, 1 - z / 0.3) - 0.02 * z for z in zs], 7,
           FILA_MADERA, upm, _rigido)
    # Once columnas alrededor, de alturas distintas: las de dentro más altas.
    n = 11
    for k in range(n):
        az = 2 * math.pi * (k + rng.uniform(-0.3, 0.3)) / n
        sale = np.array([math.cos(az), math.sin(az), 0.0])
        lejos = rng.uniform(0.3, 1.0)
        z0 = rng.uniform(0.6, 0.95)
        arranque = sale * 0.05 + np.array([0, 0, z0])
        pie = sale * lejos + np.array([0, 0, z0 + 0.25 + 0.55 * lejos])
        # Los codos leñosos: del tronco salen en diagonal hacia fuera y arriba y se enderezan al llegar a
        # la columna (en ángulo recto parecían palos clavados).
        ctrl = arranque + sale * lejos * 0.85 + np.array([0, 0, 0.1])
        curva = [(1 - t) ** 2 * arranque + 2 * (1 - t) * t * ctrl + t * t * pie for t in (0.0, 0.35, 0.7, 1.0)]
        m.tubo(curva, [0.08, 0.09, 0.105, RADIO * 0.95], 6, FILA_MADERA, upm, _rigido)
        alto_col = ALTO - 0.1 - (lejos - 0.25) / 0.7 * rng.uniform(1.0, 2.0) - rng.uniform(0.0, 0.4)
        if k == 0:
            alto_col = ALTO                # la más alta llega al alto del impostor
        cap = RADIO * 1.1
        tope = pie + np.array([0, 0, max(0.6, alto_col - pie[2] - cap)])
        # Recta: un solo tramo basta.
        m.tubo([pie - np.array([0, 0, 0.05]), tope - np.array([0, 0, LANA_BAJA])], [RADIO] * 2, LADOS,
               FILA_PIEL, upm, _rigido)
        _punta(m, tope, RADIO, cap)
    return m.cerrar()


def main():
    bpy.ops.wm.read_homefile(use_empty=True)
    img = hacer_atlas()
    me = hacer_malla(random.Random(5))
    pc.exportar(me, img, os.path.join(pc.RAIZ, "assets", "models", "vegetacion", "cactus.glb"),
                os.path.join(pc.RAIZ, "fuentes", "blend", "vegetacion", "cactus.blend"))


main()
