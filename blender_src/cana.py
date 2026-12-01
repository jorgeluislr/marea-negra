"""Modelo de la caña de azúcar para `Vegetacion`.

    blender --background --python blender_src/cana.py

Como en su imagen de Meshy (`assets/textures/vegetacion/impostor_cana.png`, de la que es el impostor):
una mata de cañas rectas, un poco abiertas, con nudos y de morado a amarillo, con hojas largas y estrechas
arqueadas en lo alto y hojas secas colgando abajo. Va en masa (cañaverales), así que es ligera.

- **Cañas**: un tramo recto de cuatro lados cada una, con la corteza recortada de una caña de la propia
  imagen (traspuesta: en el atlas va a lo largo).
- **Hojas**: tiras de `TRAMOS` tramos con la hoja suelta de Meshy (`Meshy_AI_sugar_cane_leaf`, pie a la
  izquierda y punta a la derecha), que suben y caen en arco. Se mecen (alfa 0,6 en el pie a 1 en la punta).
- **Hojas secas**: hojas de verdad, no tarjetas (el usuario, 5-11-2026: no partían de la caña y al
  moverse se veían planas): nacen de una caña y cuelgan pegadas a ella, dobladas en V
  (`plantas_comun.colgante`), con la hoja de la caña secada a paja (`plantas_comun.textura_seca`).

El conjunto se escala a lo alto y ancho del impostor (`Vegetacion.ALTO` / `ANCHO`).
"""

import math
import os
import random
import sys

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import plantas_comun as pc  # noqa: E402
from recortar_fondo import _escalar, quitar_fondo  # noqa: E402

NOMBRE = "cana"
ALTO = 3.5                  # m, el de `Vegetacion.ALTO`
ANCHO = 2.57                # m: ALTO × la proporción de su imagen (0,733)
ATLAS = 1024
FILA_HOJA = (0, 128)
FILA_TALLO = (128, 256)
FILA_SECA = (384, 128)
ALTO_ATLAS = 512
TRAMOS = 3
SECAS = 10
CANAS = 16
# Recortes de la imagen de la planta (px del impostor, 512 × 698): x0, y0, x1, y1.
CAJA_TALLO = (252, 330, 272, 650)    # una caña, de arriba abajo


def hacer_atlas():
    hoja = pc.leer(os.path.join(pc.CRUDO, "Meshy_AI_sugar_cane_leaf.png"))
    rgb, alfa, _ = quitar_fondo(hoja)
    hoja = np.concatenate([rgb, alfa[..., None]], axis=2).astype(np.float32)
    ys, xs = np.nonzero(alfa > 0.5)
    hoja = pc.encajar(hoja[ys.min():ys.max() + 1, xs.min():xs.max() + 1], ATLAS, FILA_HOJA[1])
    op = hoja[..., 3] > 0.5
    cols = np.linspace(0, ATLAS - 1, 60).astype(int)
    medio = np.array([np.abs(np.nonzero(op[:, c])[0] - FILA_HOJA[1] / 2).max() / (FILA_HOJA[1] / 2)
                      if op[:, c].any() else 0.0 for c in cols])
    imp = pc.leer(os.path.join(pc.IMPOSTORES, "impostor_cana.png"))
    x0, y0, x1, y1 = CAJA_TALLO
    tira = np.transpose(imp[y0:y1, x0:x1, :3], (1, 0, 2))          # a lo largo en horizontal
    tira = _escalar(tira, ATLAS // 2, FILA_TALLO[1])
    tallo = np.concatenate([np.tile(tira, (1, 2, 1)), np.ones((FILA_TALLO[1], ATLAS, 1), np.float32)], axis=2)
    seca, nor_seca, medio_seca = pc.textura_seca(hoja, ATLAS, FILA_SECA[1], random.Random(17),
                                                 (0.80, 0.72, 0.52), (0.48, 0.38, 0.24))
    atlas = np.concatenate([pc.rellenar(hoja), tallo, seca], axis=0)
    img = pc.guardar(atlas, os.path.join(pc.IMPOSTORES, "cana.png"))
    normales = np.zeros((ALTO_ATLAS, ATLAS, 3), np.float32) + pc.NORMAL_PLANA
    normales[FILA_SECA[0]:FILA_SECA[0] + FILA_SECA[1]] = nor_seca
    pc.guardar(normales, os.path.join(pc.IMPOSTORES, "cana_nor.png"), datos=True)
    return img, medio, medio_seca


def _ancho(medio, t):
    n = medio.size
    a = int(max(0, (t - 1.0 / TRAMOS) * n))
    b = int(min(n, (t + 1.0 / TRAMOS) * n) + 1)
    return min(1.0, float(medio[a:b].max()) + 0.05)


def hacer_malla(medio, medio_seca, rng):
    m = pc.Malla(NOMBRE, ALTO_ATLAS)
    caras = []

    def cara(vs, uvs, ms, redonda=False):
        caras.append((vs, uvs, ms, redonda))

    largo_tile = 3.2        # m de caña que ocupa la fila entera (u de 0 a 1)
    canas = []
    for k in range(CANAS):
        a = rng.uniform(0, 2 * math.pi)
        r0 = 0.30 * math.sqrt(rng.random())
        pie = np.array([r0 * math.cos(a), r0 * math.sin(a), 0.0])
        inclina = math.radians(rng.uniform(2, 9))
        dir_ = np.array([math.sin(inclina) * math.cos(a), math.sin(inclina) * math.sin(a), math.cos(inclina)])
        alto = rng.uniform(2.4, 3.2)
        cima = pie + dir_ * alto
        canas.append((pie, dir_, alto))
        u_ = np.cross(dir_, [0, 0, 1.0]) if abs(dir_[2]) < 0.999 else np.array([1.0, 0, 0])
        u_ /= max(np.linalg.norm(u_), 1e-6)
        w_ = np.cross(dir_, u_)
        r = 0.028
        aros = [[c + r * (u_ * math.cos(j * math.pi / 2) + w_ * math.sin(j * math.pi / 2)) for j in range(4)]
                for c in (pie, cima)]
        u0, u1 = 0.0, alto / largo_tile + rng.uniform(0, 0.5)
        for j in range(4):
            j1 = (j + 1) % 4
            v0 = m.v_fila(FILA_TALLO[0], FILA_TALLO[1], j / 4)
            v1 = m.v_fila(FILA_TALLO[0], FILA_TALLO[1], (j + 1) / 4)
            cara([aros[0][j], aros[0][j1], aros[1][j1], aros[1][j]], [(u0, v0), (u0, v1), (u1, v1), (u1, v0)],
                 [0.0, 0.0, 0.12, 0.12], True)
        # Tres hojas de lo alto: suben y caen en arco hacia fuera.
        for h in range(3):
            az = a + rng.uniform(-1.2, 1.2) + h * 2.1
            sale = np.array([math.cos(az), math.sin(az), 0.0])
            lado = np.array([-math.sin(az), math.cos(az), 0.0])
            p = pie + dir_ * alto * rng.uniform(0.70, 0.98)
            largo = rng.uniform(0.85, 1.2)
            ancho = 0.09
            elev = math.radians(rng.uniform(62, 85))
            caida = math.radians(rng.uniform(80, 130))
            filas = []
            for i in range(TRAMOS + 1):
                t = i / TRAMOS
                if i > 0:
                    e = elev - caida * (t - 0.5 / TRAMOS)
                    p = p + (sale * math.cos(e) + np.array([0, 0, math.sin(e)])) * largo / TRAMOS
                w = _ancho(medio, t)
                filas.append((t, w, p + lado * ancho * 0.5 * w, p - lado * ancho * 0.5 * w))
            for i in range(TRAMOS):
                t0, w0, a0, b0 = filas[i]
                t1, w1, a1, b1 = filas[i + 1]
                m0, m1 = 0.6 + 0.4 * t0, 0.6 + 0.4 * t1
                cara([a0, b0, b1, a1],
                     [(t0, m.v_fila(FILA_HOJA[0], FILA_HOJA[1], 0.5 - 0.5 * w0)),
                      (t0, m.v_fila(FILA_HOJA[0], FILA_HOJA[1], 0.5 + 0.5 * w0)),
                      (t1, m.v_fila(FILA_HOJA[0], FILA_HOJA[1], 0.5 + 0.5 * w1)),
                      (t1, m.v_fila(FILA_HOJA[0], FILA_HOJA[1], 0.5 - 0.5 * w1))], [m0, m0, m1, m1])
    # Hojas secas: las de abajo de cada caña, que nacen de ella y cuelgan pegadas, hacia fuera de la mata.
    vm = m.v_fila(FILA_SECA[0], FILA_SECA[1], 0.5)
    for k in range(SECAS):
        pie, dir_, alto = canas[(k * 7) % CANAS]

        def eje(z, pie=pie, dir_=dir_, alto=alto):
            s_ = min(max((z - pie[2]) / dir_[2], 0.0), alto)
            return pie + dir_ * s_, 0.028

        z0 = rng.uniform(0.9, 1.6)
        c, r = eje(z0)
        az = math.atan2(c[1], c[0]) + rng.uniform(-0.8, 0.8)
        sale = np.array([math.cos(az), math.sin(az), 0.0])
        largo = min(rng.uniform(0.6, 1.0), z0 - 0.45)   # la punta no llega al pie, que no se mece
        filas = pc.colgante(c + sale * r * 0.95, sale, largo, 0.11, TRAMOS, medio_seca, eje, rng)
        ms = [0.12 * z0 / alto + 0.15 * t for t, _, _ in filas]
        for i in range(TRAMOS):
            t0, w0, a = filas[i]
            t1, w1, b = filas[i + 1]
            for j, (s0, s1) in enumerate(((0.5 - 0.5 * w0, 0.5 - 0.5 * w1), (0.5 + 0.5 * w0, 0.5 + 0.5 * w1))):
                va = m.v_fila(FILA_SECA[0], FILA_SECA[1], s0)
                vb = m.v_fila(FILA_SECA[0], FILA_SECA[1], s1)
                q = [a[0], a[1], b[1], b[0]] if j == 0 else [a[1], a[2], b[2], b[1]]
                uv = ([(t0, va), (t0, vm), (t1, vm), (t1, vb)] if j == 0 else
                      [(t0, vm), (t0, va), (t1, vb), (t1, vm)])
                cara(q, uv, [ms[i], ms[i], ms[i + 1], ms[i + 1]])

    pts = np.array([q for vs, _, _, _ in caras for q in vs])
    alto = pts[:, 2].max()
    ancho = max(np.ptp(pts[:, 0]), np.ptp(pts[:, 1]))
    esc = np.array([ANCHO / ancho, ANCHO / ancho, ALTO / alto])
    print("cana: escalado %.2f en planta y %.2f en alto para casar con su impostor" % (esc[0], esc[2]))
    for vs, uvs, ms, redonda in caras:
        m.cara([m.bm.verts.new(q * esc) for q in vs], uvs, ms, redonda=redonda)
    return m.cerrar()


def main():
    bpy.ops.wm.read_homefile(use_empty=True)
    img, medio, medio_seca = hacer_atlas()
    me = hacer_malla(medio, medio_seca, random.Random(12))
    pc.exportar(me, img, os.path.join(pc.RAIZ, "assets", "models", "vegetacion", "cana.glb"),
                os.path.join(pc.RAIZ, "fuentes", "blend", "vegetacion", "cana.blend"))


main()
