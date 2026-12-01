"""Modelo del plátano para `Vegetacion`.

    blender --background --python blender_src/platano.py

Como en su imagen de Meshy (`assets/textures/vegetacion/impostor_platano.png`, de la que es el impostor):
una mata de tres troncos verdes (falsos troncos: las vainas de las hojas) de alturas distintas, de cuyas
cimas salen hojas enormes en arco, hojas secas colgando pegadas a los troncos y, del más alto, un racimo
de plátanos verdes con su bellota morada.

- **Hojas**: tiras de `TRAMOS` tramos con la hoja suelta de Meshy (`Meshy_AI_banana_leaf`, tallo a la
  izquierda y punta a la derecha), dobladas en V por el nervio, que salen hacia arriba y caen en arco. El
  ancho de la tira en cada tramo es el de la hoja en la imagen. Se mecen (alfa 0,6 en el tallo a 1 en la
  punta), como las frondas de las palmas.
- **Troncos**: conos recortados, con las vainas de las hojas solapadas dibujadas aquí (`_textura_tallo`).
- **Hojas secas**: hojas de verdad, no tarjetas (el usuario, 5-11-2026: en tarjetas no partían del tronco
  y al moverse se veían planas): nacen del tronco, sacan un poco el peciolo y cuelgan pegadas a él, dobladas
  en V y retorcidas (`plantas_comun.colgante`), con la hoja del plátano secada y rasgada
  (`plantas_comun.textura_seca`).
- **Racimo**: un prisma de seis caras que se estrecha abajo, con las manos de plátanos de su imagen
  envueltas alrededor (en dos tarjetas cruzadas se notaba al alejarse), colgado de su raquis, y la bellota
  morada debajo, en un cono de seis caras. Rígido.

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
from recortar_fondo import quitar_fondo  # noqa: E402

NOMBRE = "platano"
ALTO = 4.0                  # m, el de `Vegetacion.ALTO`
ANCHO = 2.95                # m: ALTO × la proporción de su imagen (0,737)
ATLAS = 1024
FILA_HOJA = (0, 384)
FILA_TALLO = (384, 256)
FILA_SECA = (640, 256)
FILA_RACIMO = (896, 256)    # las manos (u de 0 a 0,5) y la bellota (de 0,5 a 0,75)
ALTO_ATLAS = 1152
TRAMOS = 5
TRAMOS_SECA = 4
PLIEGUE = 0.18              # cuánto cae el borde respecto al nervio, en medios anchos
# Recortes de la imagen de la planta (px del impostor, 512 × 694): x0, y0, x1, y1.
CAJA_MANOS = (332, 245, 392, 362)
CAJA_BELLOTA = (356, 362, 402, 450)
CAJA_TALLO = (255, 420, 285, 600)
VERDES_TALLO = [(0.52, 0.66, 0.30), (0.62, 0.68, 0.34), (0.36, 0.58, 0.20), (0.45, 0.62, 0.26), (0.58, 0.70, 0.38)]


def _recorte(img, caja, w, h):
    x0, y0, x1, y1 = caja
    return pc.encajar(img[y0:y1, x0:x1].copy(), w, h)


def _textura_tallo(ancho, alto, color, rng):
    """La fila del tronco, dibujada aquí: el falso tronco del plátano son las VAINAS de las hojas,
    enrolladas unas sobre otras (el usuario, 5-11-2026: no es de un color, se ven las capas, casi del mismo
    verde o más intenso; en su imagen también). u (x) va a lo largo del tronco, del pie (0) a la cima, y v
    (y) da la vuelta, así que cada vaina es una banda horizontal que cubre parte de la vuelta y acaba a
    cierta altura. Las de fuera, más viejas, acaban antes y se secan en pardo hacia el pie.
    Devuelve (rgba, normales). El alto de cada píxel es la capa que se ve, y las normales salen de
    él, así el borde de cada vaina tiene relieve."""
    u = np.linspace(0.0, 1.0, ancho, dtype=np.float32)[None, :]
    v = np.linspace(0.0, 1.0, alto, endpoint=False, dtype=np.float32)[:, None]
    rgb = np.zeros((alto, ancho, 3), np.float32) + np.asarray(color, np.float32) * 0.85
    capa = np.zeros((alto, ancho), np.float32)
    n = 9
    for i in range(n):                      # de dentro (0, la más joven y alta) a fuera
        fuera = i / (n - 1)
        v0 = rng.random()
        span = rng.uniform(0.45, 0.75)
        dv = (v - v0) % 1.0                 # posición dentro de la vaina, con la vuelta
        dentro = dv < span
        # Acaba más abajo cuanto más de fuera, con el remate en diagonal y algo roto.
        tope = 1.05 - 0.75 * fuera + 0.12 * (dv / span - 0.5) + 0.02 * np.sin(dv * 40.0 + i)
        cubre = dentro & (u < tope)
        # Verdes de los troncos de su imagen: claro, amarillento e intenso (con el color medio de la caja del
        # tronco salía un oliva apagado y todas casi iguales: la caja incluye las vainas secas).
        tono = np.array(rng.choice(VERDES_TALLO), np.float32) * rng.uniform(0.88, 1.08)
        # Fibras a lo largo (constantes en u): rayas finas alrededor.
        fibra = 1.0 + 0.05 * np.sin(dv * 2 * np.pi * rng.uniform(55, 80) / span + i)             + 0.04 * np.sin(dv * 2 * np.pi * 13.0 / span)
        # Seco: pardo hacia el pie en las de fuera, y en el remate.
        seco = np.clip((0.35 - u) / 0.35, 0, 1) * fuera ** 1.5 + np.clip(1.0 - (tope - u) / 0.04, 0, 1) * 0.6
        pardo = np.array([0.45, 0.36, 0.22], np.float32)
        col = (tono[None, None, :] * (1 - seco[..., None]) + pardo * seco[..., None]) * fibra[..., None]
        # El borde de la vaina (su canto, a lo largo): una línea oscura con la luz justo al lado.
        canto = np.exp(-((span - dv) / 0.012) ** 2) * dentro
        col = col * (1 - 0.35 * canto[..., None]) + 0.08 * np.exp(-((span - dv - 0.02) / 0.01) ** 2)[..., None]
        sel = np.broadcast_to(cubre, rgb.shape[:2])
        rgb = np.where(sel[..., None], np.broadcast_to(col, rgb.shape), rgb)
        capa = np.where(sel, i + 1.0 - dv / span * 0.6, capa)
    rgb = np.clip(rgb, 0, 1)
    # Normales del alto de la capa (grosor de cada vaina ≈ unos píxeles), con vuelta en v.
    gy = (np.roll(capa, -1, axis=0) - np.roll(capa, 1, axis=0)) * 0.5
    gx = (np.roll(capa, -1, axis=1) - np.roll(capa, 1, axis=1)) * 0.5
    gx[:, 0] = gx[:, -1] = 0.0
    k = 0.6
    nor = np.stack([-gx * k, gy * k, np.ones_like(capa)], axis=2)
    nor /= np.linalg.norm(nor, axis=2, keepdims=True)
    return np.concatenate([rgb, np.ones((alto, ancho, 1), np.float32)], axis=2), nor * 0.5 + 0.5


def hacer_atlas():
    hoja = pc.leer(os.path.join(pc.CRUDO, "Meshy_AI_banana_leaf.png"))
    rgb, alfa, _ = quitar_fondo(hoja)
    hoja = np.concatenate([rgb, alfa[..., None]], axis=2).astype(np.float32)
    ys, xs = np.nonzero(alfa > 0.5)
    hoja = pc.encajar(hoja[ys.min():ys.max() + 1, xs.min():xs.max() + 1], ATLAS, FILA_HOJA[1])
    op = hoja[..., 3] > 0.5
    cols = np.linspace(0, ATLAS - 1, 80).astype(int)
    medio = np.array([np.abs(np.nonzero(op[:, c])[0] - FILA_HOJA[1] / 2).max() / (FILA_HOJA[1] / 2)
                      if op[:, c].any() else 0.0 for c in cols])
    imp_ruta = os.path.join(pc.IMPOSTORES, "impostor_platano.png")
    imp = pc.leer(imp_ruta)
    tallo, nor_tallo = _textura_tallo(ATLAS, FILA_TALLO[1], pc.color_medio(imp_ruta, CAJA_TALLO), random.Random(21))
    # La hoja seca: la del plátano, secada al pardo de las de su imagen y rasgada entre los nervios.
    seca, nor_seca, medio_seca = pc.textura_seca(hoja, ATLAS, FILA_SECA[1], random.Random(31),
                                                 (0.84, 0.74, 0.55), (0.50, 0.39, 0.25), desgarros=18)
    racimo = np.concatenate([_recorte(imp, CAJA_MANOS, 512, 256), _recorte(imp, CAJA_BELLOTA, 256, 256),
                             np.zeros((256, 256, 4), np.float32)], axis=1)
    atlas = np.concatenate([pc.rellenar(hoja), tallo, seca, pc.rellenar(racimo)], axis=0)
    normales = np.zeros((ALTO_ATLAS, ATLAS, 3), np.float32) + pc.NORMAL_PLANA
    normales[FILA_TALLO[0]:FILA_TALLO[0] + FILA_TALLO[1]] = nor_tallo
    normales[FILA_SECA[0]:FILA_SECA[0] + FILA_SECA[1]] = nor_seca
    img = pc.guardar(atlas, os.path.join(pc.IMPOSTORES, "platano.png"))
    pc.guardar(normales, os.path.join(pc.IMPOSTORES, "platano_nor.png"), datos=True)
    return img, medio, medio_seca


def _ancho(medio, t):
    n = medio.size
    a = int(max(0, (t - 1.0 / TRAMOS) * n))
    b = int(min(n, (t + 1.0 / TRAMOS) * n) + 1)
    return min(1.0, float(medio[a:b].max()) + 0.04)


def hacer_malla(medio, medio_seca, rng):
    m = pc.Malla(NOMBRE, ALTO_ATLAS)
    caras = []                  # (vértices 3D, uvs, meneos, redonda): se escalan todas al final

    def cara(vs, uvs, ms, redonda=False):
        caras.append((vs, uvs, ms, redonda))

    def tubo(puntos, radios, lados, fila, fijo=None):
        upm = 1.0 / (4 * 0.9)
        prev_u = None
        aros = []
        largo = 0.0
        for i, p in enumerate(puntos):
            if i > 0:
                largo += float(np.linalg.norm(p - puntos[i - 1]))
            aros.append((largo * upm, [p + radios[i] * np.array([math.cos(2 * math.pi * k / lados),
                                                                  math.sin(2 * math.pi * k / lados), 0.0])
                                       for k in range(lados)], 0.12 * p[2] / ALTO if fijo is None else fijo))
        for i in range(len(aros) - 1):
            u0, a0, m0 = aros[i]
            u1, a1, m1 = aros[i + 1]
            for k in range(lados):
                k1 = (k + 1) % lados
                v0 = m.v_fila(fila[0], fila[1], k / lados)
                v1 = m.v_fila(fila[0], fila[1], (k + 1) / lados)
                cara([a0[k], a0[k1], a1[k1], a1[k]], [(u0, v0), (u0, v1), (u1, v1), (u1, v0)], [m0, m0, m1, m1], True)

    def tira(filas, fila, meneos):
        """Caras de una hoja en tira doblada en V: filas (t, w, [borde, nervio, borde]), u a lo largo."""
        vm = m.v_fila(fila[0], fila[1], 0.5)
        for i in range(len(filas) - 1):
            t0, w0, a = filas[i]
            t1, w1, b = filas[i + 1]
            m0, m1 = meneos[i], meneos[i + 1]
            for j, (s0, s1) in enumerate(((0.5 - 0.5 * w0, 0.5 - 0.5 * w1), (0.5 + 0.5 * w0, 0.5 + 0.5 * w1))):
                va = m.v_fila(fila[0], fila[1], s0)
                vb = m.v_fila(fila[0], fila[1], s1)
                q = [a[0], a[1], b[1], b[0]] if j == 0 else [a[1], a[2], b[2], b[1]]
                uv = ([(t0, va), (t0, vm), (t1, vm), (t1, vb)] if j == 0 else
                      [(t0, vm), (t0, va), (t1, vb), (t1, vm)])
                cara(q, uv, [m0, m0, m1, m1])

    def prisma(aros, u_fila, fila, meneo=0.0):
        """Prisma de seis caras: `aros` = [(centro, radio, v)] de arriba abajo, el primero y el último en
        punta (las tapas). La imagen da media vuelta y se repite en espejo: desde cualquier lado se ve entera,
        sin costura. `u_fila` = (u0, u1) de la imagen en el atlas."""
        lados = 6
        us = [u_fila[0] + (u_fila[1] - u_fila[0]) * (1 - abs(1 - 2 * k / lados)) for k in range(lados + 1)]
        anillos = []
        for c, r, v in aros[1:-1]:
            anillos.append(([c + r * np.array([math.cos(2 * math.pi * k / lados), math.sin(2 * math.pi * k / lados),
                                                0.0]) for k in range(lados + 1)], m.v_fila(fila[0], fila[1], v)))
        for i in range(len(anillos) - 1):
            a, va = anillos[i]
            b, vb = anillos[i + 1]
            for k in range(lados):
                cara([a[k], a[k + 1], b[k + 1], b[k]], [(us[k], va), (us[k + 1], va), (us[k + 1], vb), (us[k], vb)],
                     [meneo] * 4, True)
        for (c, _, v), (anillo, va), arriba in ((aros[0], anillos[0], True), (aros[-1], anillos[-1], False)):
            vc = m.v_fila(fila[0], fila[1], v)
            for k in range(lados):
                q = [anillo[k + 1], anillo[k], c] if arriba else [anillo[k], anillo[k + 1], c]
                uv = ([(us[k + 1], va), (us[k], va), ((us[k] + us[k + 1]) / 2, vc)] if arriba else
                      [(us[k], va), (us[k + 1], va), ((us[k] + us[k + 1]) / 2, vc)])
                cara(q, uv, [meneo] * 3, True)

    # Tres troncos: alturas de la imagen (el más alto llega a ~60 % de la planta).
    troncos = [(np.array([0.0, 0.0, 0.0]), 3.0, 0.10), (np.array([0.34, 0.12, 0.0]), 2.5, 0.09),
               (np.array([-0.20, 0.32, 0.0]), 1.8, 0.08)]
    for base, alto_t, r in troncos:
        zs = np.linspace(0.0, alto_t, 4)
        # Cono recortado: grueso en el pie y fino donde nacen las hojas, que es lo más joven (el usuario,
        # 5-11-2026; en su imagen también), con la caída algo curva.
        tubo([base + np.array([0, 0, z]) for z in zs], [r * (0.55 + 1.15 * (1 - z / alto_t) ** 1.2) for z in zs], 7,
             FILA_TALLO)
        # Hojas secas: nacen del tronco y cuelgan pegadas a él, alrededor.
        def eje(z, base=base, alto_t=alto_t, r=r):
            z = min(max(z, 0.0), alto_t)
            # Entre los aros del tubo el radio va en línea recta, como la malla.
            zs_ = np.linspace(0.0, alto_t, 4)
            return base + np.array([0, 0, z]), float(np.interp(z, zs_, r * (0.55 + 1.15 * (1 - zs_ / alto_t) ** 1.2)))

        n_secas = 3 if alto_t > 2.0 else 2
        az0 = rng.uniform(0, 2 * math.pi)
        for k in range(n_secas):
            az = az0 + 2 * math.pi * (k + rng.uniform(-0.2, 0.2)) / n_secas
            sale = np.array([math.cos(az), math.sin(az), 0.0])
            z0 = alto_t * rng.uniform(0.55, 0.85)
            c, rz = eje(z0)
            largo = min(rng.uniform(0.9, 1.4), z0 - 0.45)   # la punta no llega al pie, que no se mece
            filas = pc.colgante(c + sale * rz * 0.95, sale, largo, 0.30, TRAMOS_SECA, medio_seca, eje, rng)
            # El pie se mece como el tronco a esa altura (sin costura); la punta, algo más.
            tira(filas, FILA_SECA, [0.12 * z0 / ALTO + 0.15 * t for t, _, _ in filas])
        # Hojas: salen de la cima hacia arriba y caen en arco.
        n_hojas = 5 if alto_t > 2.0 else 4
        for k in range(n_hojas):
            az = 2 * math.pi * (k + rng.uniform(-0.25, 0.25)) / n_hojas + rng.uniform(0, 1)
            sale = np.array([math.cos(az), math.sin(az), 0.0])
            lado = np.array([-math.sin(az), math.cos(az), 0.0])
            largo = rng.uniform(1.6, 1.95) * (0.8 + 0.2 * alto_t / 2.6)   # hojas enormes, como en su imagen
            ancho = largo * 0.36
            elev = math.radians(rng.uniform(60, 82))
            caida = math.radians(rng.uniform(75, 105))
            p = base + np.array([0, 0, alto_t])
            filas = []
            for i in range(TRAMOS + 1):
                t = i / TRAMOS
                if i > 0:
                    e = elev - caida * (t - 0.5 / TRAMOS)
                    p = p + (sale * math.cos(e) + np.array([0, 0, math.sin(e)])) * largo / TRAMOS
                w = _ancho(medio, t)
                hw = ancho * 0.5 * w
                filas.append((t, w, [p + lado * hw - np.array([0, 0, PLIEGUE * hw]), p.copy(),
                                     p - lado * hw - np.array([0, 0, PLIEGUE * hw])]))
            for i in range(TRAMOS):
                t0, w0, a = filas[i]
                t1, w1, b = filas[i + 1]
                m0, m1 = 0.6 + 0.4 * t0, 0.6 + 0.4 * t1
                vm = m.v_fila(FILA_HOJA[0], FILA_HOJA[1], 0.5)
                for j, (s0, s1) in enumerate(((0.5 - 0.5 * w0, 0.5 - 0.5 * w1), (0.5 + 0.5 * w0, 0.5 + 0.5 * w1))):
                    va = m.v_fila(FILA_HOJA[0], FILA_HOJA[1], s0)
                    vb = m.v_fila(FILA_HOJA[0], FILA_HOJA[1], s1)
                    q = [a[0], a[1], b[1], b[0]] if j == 0 else [a[1], a[2], b[2], b[1]]
                    uv = ([(t0, va), (t0, vm), (t1, vm), (t1, vb)] if j == 0 else
                          [(t0, vm), (t0, va), (t1, vb), (t1, vm)])
                    cara(q, uv, [m0, m0, m1, m1])
    # El racimo: del tronco más alto sale el raquis, que se arquea hacia fuera y baja; de él cuelgan las
    # manos (un prisma, ancho arriba y estrecho abajo) y, más abajo, la bellota.
    base_t, alto_t, _ = troncos[0]
    sale_r = np.array([math.cos(math.radians(-8)), math.sin(math.radians(-8)), 0.0])
    cima_t = base_t + np.array([0, 0, alto_t])
    arriba = cima_t + sale_r * 0.42 + np.array([0, 0, -0.22])      # donde empiezan las manos
    p_ini = cima_t - np.array([0, 0, 0.12])
    ctrl = cima_t + sale_r * 0.40 + np.array([0, 0, 0.18])
    p_fin = arriba + np.array([0, 0, 0.08])
    raquis = [(1 - t) ** 2 * p_ini + 2 * (1 - t) * t * ctrl + t * t * p_fin for t in np.linspace(0, 1, 5)]
    tubo(raquis, [0.035, 0.034, 0.032, 0.03, 0.028], 5, FILA_TALLO, fijo=0.0)
    z = np.array([0, 0, 1.0])
    prisma([(p_fin, 0, 0.0), (arriba, 0.17, 0.02), (arriba - z * 0.30, 0.21, 0.45), (arriba - z * 0.62, 0.14, 0.97),
            (arriba - z * 0.70, 0, 1.0)], (0.0, 0.5), FILA_RACIMO)
    pie_b = arriba - z * 0.84
    tubo([arriba - z * 0.66, pie_b], [0.02, 0.02], 5, FILA_TALLO, fijo=0.0)
    prisma([(pie_b, 0, 0.0), (pie_b - z * 0.04, 0.06, 0.12), (pie_b - z * 0.13, 0.085, 0.35),
            (pie_b - z * 0.36, 0, 1.0)], (0.5, 0.75), FILA_RACIMO)

    # A lo alto y ancho del impostor.
    pts = np.array([q for vs, _, _, _ in caras for q in vs])
    alto = pts[:, 2].max()
    ancho = max(np.ptp(pts[:, 0]), np.ptp(pts[:, 1]))
    esc = np.array([ANCHO / ancho, ANCHO / ancho, ALTO / alto])
    print("platano: escalado %.2f en planta y %.2f en alto para casar con su impostor" % (esc[0], esc[2]))
    hechos = {}
    for vs, uvs, ms, redonda in caras:
        bv = []
        for q in vs:
            clave = tuple(np.round(q, 6))
            if clave not in hechos:
                hechos[clave] = m.bm.verts.new(q * esc)
            bv.append(hechos[clave])
        m.cara(bv, uvs, ms, redonda=redonda)
    return m.cerrar()


def main():
    bpy.ops.wm.read_homefile(use_empty=True)
    img, medio, medio_seca = hacer_atlas()
    me = hacer_malla(medio, medio_seca, random.Random(4))
    pc.exportar(me, img, os.path.join(pc.RAIZ, "assets", "models", "vegetacion", "platano.glb"),
                os.path.join(pc.RAIZ, "fuentes", "blend", "vegetacion", "platano.blend"))


main()
