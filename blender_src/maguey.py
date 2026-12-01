"""Modelo del maguey (*Agave missionum*) para `Vegetacion`.

    blender --background --python blender_src/maguey.py

Como en su imagen de Meshy (`assets/textures/vegetacion/impostor_maguey.png`, de la que es el impostor):
una roseta de unas treinta hojas gruesas y rígidas, las de dentro casi verticales y las de fuera abiertas
casi hasta el suelo, más ancha que alta. Sin tallo ni madera: las hojas son la planta entera, así que no
hay modelo de hojas sueltas. Rígido (meneo 0).

Cada hoja es una tira de `TRAMOS` tramos con la imagen de la hoja suelta de Meshy (`Meshy_AI_agave_leaf`,
pie abajo y púa arriba), doblada en V a lo largo del nervio: el canal de arriba y el lomo de abajo le dan
el grueso que una tarjeta plana no tiene. El ancho de la tira en cada tramo sale del contorno de la hoja
en la imagen, y la UV se recorta a la par, así que la hoja no se deforma.

Las hojas se reparten en espiral (ángulo áureo), de dentro afuera cada vez más largas y más abiertas, y el
conjunto se escala a lo alto y ancho del impostor (`Vegetacion.ALTO` / `ANCHO`).
"""

import math
import os
import random
import sys

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import plantas_comun as pc  # noqa: E402
from recortar_fondo import quitar_fondo  # noqa: E402

NOMBRE = "maguey"
ALTO = 1.4                  # m, el de `Vegetacion.ALTO`
ANCHO = 2.13                # m: ALTO × la proporción de su imagen (1,523)
ATLAS = (256, 1024)         # ancho, alto: la hoja de pie
HOJAS = 36
TRAMOS = 4
CANAL = 0.30                # cuánto baja el nervio respecto a los bordes, en medios anchos


def hacer_atlas():
    p = pc.leer(os.path.join(pc.CRUDO, "Meshy_AI_agave_leaf.png"))
    rgb, alfa, _ = quitar_fondo(p)
    hoja = np.concatenate([rgb, alfa[..., None]], axis=2).astype(np.float32)
    ys, xs = np.nonzero(alfa > 0.5)
    hoja = hoja[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    hoja = pc.rellenar(pc.encajar(hoja, ATLAS[0], ATLAS[1]))
    # El ancho de la hoja en cada fila (fracción del ancho de la tarjeta), de la púa (0) al pie (1).
    op = hoja[..., 3] > 0.5
    filas = np.linspace(0, ATLAS[1] - 1, 64).astype(int)
    medio = np.array([np.abs(np.nonzero(op[f])[0] - ATLAS[0] / 2).max() / (ATLAS[0] / 2) if op[f].any() else 0.0
                      for f in filas])
    img = pc.guardar(hoja, os.path.join(pc.IMPOSTORES, "maguey.png"))
    normales = np.zeros((ATLAS[1], ATLAS[0], 3), np.float32) + pc.NORMAL_PLANA
    pc.guardar(normales, os.path.join(pc.IMPOSTORES, "maguey_nor.png"), datos=True)
    return img, medio


def _ancho(medio, t):
    """Medio ancho de la tarjeta en `t` (0 pie, 1 púa): lo que ocupa la hoja en los tramos vecinos."""
    n = medio.size
    a = int(max(0, (1 - t - 1.0 / TRAMOS) * n))
    b = int(min(n, (1 - t + 1.0 / TRAMOS) * n) + 1)
    return min(1.0, float(medio[a:b].max()) + 0.04)


def hacer_malla(medio, rng):
    m = pc.Malla(NOMBRE, ATLAS[1])
    oro = math.pi * (3 - math.sqrt(5))
    hojas = []
    for i in range(HOJAS):
        f = i / (HOJAS - 1)                       # 0 las de dentro, 1 las de fuera
        yaw = i * oro + rng.uniform(-0.1, 0.1)
        elev = math.radians(86 - 58 * f + rng.uniform(-5, 5))
        caida = math.radians(4 + 16 * f)          # las de fuera se curvan hacia la punta
        largo = 1.35 - 0.20 * f + rng.uniform(-0.08, 0.08)   # las de dentro, largas y de pie
        ancho = largo * 0.30                      # más que la hoja suelta (1:5): en la planta son más anchas
        sale = np.array([math.cos(yaw), math.sin(yaw), 0.0])
        lado = np.array([-math.sin(yaw), math.cos(yaw), 0.0])
        p = sale * (0.03 + 0.10 * f) + np.array([0, 0, 0.02 + 0.10 * (1 - f)])
        filas = []
        for k in range(TRAMOS + 1):
            t = k / TRAMOS
            if k > 0:
                e = elev - caida * (t - 0.5 / TRAMOS)
                p = p + (sale * math.cos(e) + np.array([0, 0, math.sin(e)])) * largo / TRAMOS
            e = elev - caida * t
            arriba = -sale * math.sin(e) + np.array([0, 0, math.cos(e)])     # la cara de la hoja
            w = _ancho(medio, t)
            hw = ancho * 0.5 * w
            filas.append((t, w, [p + lado * hw, p - arriba * CANAL * hw, p - lado * hw]))
        hojas.append(filas)
    # A lo alto y ancho del impostor.
    pts = np.array([q for filas in hojas for (_, _, tres) in filas for q in tres])
    alto = pts[:, 2].max()
    ancho = max(np.ptp(pts[:, 0]), np.ptp(pts[:, 1]))
    esc = np.array([ANCHO / ancho, ANCHO / ancho, ALTO / alto])
    for filas in hojas:
        vs = [(t, w, [m.bm.verts.new(q * esc) for q in tres]) for (t, w, tres) in filas]
        for k in range(TRAMOS):
            t0, w0, a = vs[k]
            t1, w1, b = vs[k + 1]
            v0, v1 = 1.0 - t0, 1.0 - t1           # v 0 arriba (la púa), 1 abajo (el pie)
            for j, (ua0, ua1, ub0, ub1) in enumerate((
                    (0.5 - 0.5 * w0, 0.5, 0.5 - 0.5 * w1, 0.5),
                    (0.5, 0.5 + 0.5 * w0, 0.5, 0.5 + 0.5 * w1))):
                m.cara([a[j], a[j + 1], b[j + 1], b[j]], [(ua0, v0), (ua1, v0), (ub1, v1), (ub0, v1)], [0.0] * 4)
    print("maguey: escalado %.2f en planta y %.2f en alto para casar con su impostor" % (esc[0], esc[2]))
    return m.cerrar()


def main():
    bpy.ops.wm.read_homefile(use_empty=True)
    img, medio = hacer_atlas()
    me = hacer_malla(medio, random.Random(9))
    pc.exportar(me, img, os.path.join(pc.RAIZ, "assets", "models", "vegetacion", "maguey.glb"),
                os.path.join(pc.RAIZ, "fuentes", "blend", "vegetacion", "maguey.blend"))


main()
