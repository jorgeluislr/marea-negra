"""Modelos de cerca del mangle, la caoba (selva) y la uva de playa (matorral) para `Vegetacion`.

    blender --background --python blender_src/plantas.py -- [mangle] [selva] [matorral] [ceiba] [almacigo]

Sin argumentos, todas. Hechos como la palmera (`palmera.py`): madera de geometría, hojas en
tarjetas recortadas, todo medido de la imagen de Meshy de cada una, que es también su impostor
(`assets/textures/vegetacion/impostor_<especie>.png`): mismo alto y mismo ancho, así que de cerca y de
lejos es la misma planta. Lo común está en `plantas_comun.py`.

Las hojas de las tarjetas:

- **Uva de playa**: ramilletes montados con la HOJA suelta de Meshy (`Meshy_AI_sea_grape_leaf`), siete
  hojas en abanico por tarjeta de 0,6 m: a esa escala la hoja sale a su tamaño (~20 cm).
- **Mangle y caoba**: trozos de copa recortados de su propia imagen. Una caoba de 14 m necesita
  tarjetas de ~3 m, y con la hoja suelta dibujada en ellas los foliolos saldrían de metro y medio; del
  mangle no hay hoja suelta.

De MUY cerca (hasta `Vegetacion.distancia_hojas`) cada especie tiene además un modelo de HOJAS
SUELTAS, `<especie>_hojas.glb`: la misma madera, y en la copa la hoja de Meshy de esa especie una a una
(un plano de dos triángulos por hoja), a algo más de su tamaño real. Los ramilletes en planos cruzados
se veían construidos al acercarse (el usuario, 23-10-2026).

Escribe por especie `assets/models/vegetacion/<especie>.glb` y `<especie>_hojas.glb`, su atlas de color
y de normales en `assets/textures/vegetacion/` (`<especie>.png`, `<especie>_nor.png`) y
`fuentes/blend/vegetacion/<especie>.blend`.
"""

import json
import math
import os
import random
import sys
import zlib

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import plantas_comun as pc  # noqa: E402

ATLAS = 1024
ALTO_ATLAS = 1280
FILA_HOJAS = (0, 512)       # dos tarjetas de 512 × 512, una al lado de otra
FILA_CORTEZA = (512, 512)
CELDA_HOJA = (0, 1024, 512, 256)   # x, y, ancho, alto en px: la hoja suelta (o el ramito)
# Lados del polígono de cada hoja suelta. Con 4, el cuadrilátero de menor área que la envuelve (dos
# triángulos, como el rectángulo, que es lo que sale si nada le gana: `pc.cuadrilatero`). Probado el 24-10-2026 con 8
# (`LADOS_HOJA=8`): el hueco de la tarjeta bajó del 32 al 9 % en el mangle y del 27 al 10 % en la uva
# (la caoba, de hoja compuesta, no baja: 66 %), pero con el doble de triángulos la vegetación a pie de
# playa no costó menos (+1,64 ms frente a +1,44, mediana de tres pasadas a 60 fps): de cerca hay pocas
# plantas y lo caro son los ramilletes y su sombra; en el bosque, +9,06 frente a +7,28 ms. Se queda en 4.
LADOS_HOJA = int(os.environ.get("LADOS_HOJA", "4"))
# La hoja compuesta (la caoba) partida en foliolos y raquis, cada pieza con su cuadrilátero
# (`pc.trozos_hoja`); con 0, una sola tarjeta. Probado el 24-10-2026 con 1: el hueco bajó del 69 al 27 %,
# pero con 8 piezas por hoja (16 triángulos, 32 vértices) el bosque costó +18,09 ms frente a +6,85 (60
# fps, 5 pasadas): con más de cien caobas cerca, y otra vez en la sombra, los vértices pesan mucho más
# que los píxeles ahorrados. Se queda en 0.
PIEZAS_COMPUESTA = int(os.environ.get("PIEZAS_COMPUESTA", "0"))
TARJETAS = [(0.0, 0.0, 0.5, 512 / ALTO_ATLAS), (0.5, 0.0, 1.0, 512 / ALTO_ATLAS)]   # (u0, v0, u1, v1)

ESPECIES = {
    # alto y ancho: los de su impostor (`Vegetacion.ALTO` / `ANCHO`).
    "mangle": {
        "alto": 5.0, "ancho": 7.35,
        "corteza": "trident_maple_bark", "baldosa_m": 1.8, "caja_color": (380, 450, 640, 690),
        "hojas": ("recortes", [(180, 40, 480, 340), (560, 60, 860, 360)]),
        "tarjeta": 1.0, "tarjetas": 80, "cruzadas": True, "lados_raiz": 3,
        # La hoja suelta: su largo en el modelo (algo más que la real, para que pocas cubran la copa).
        "hoja_suelta": "Meshy_AI_red_mangrove_leaf.png_nobg.png", "largo_hoja": 0.28,
        # Ramificación (ver `_arbol`): niveles de rama bajo el tronco, hijas a lo largo de cada rama
        # por nivel (mín, máx), qué parte del hueco hasta el contorno crece cada rama, cuánto tira hacia
        # arriba y cuántas horquillas son de tres. Las hojas, repartidas entre las ramitas de la punta.
        "niveles": 3, "laterales": [(1, 2), (1, 2)], "fraccion": 0.5, "sube": 0.12,
        "prob_tres": 0.15, "radio_ramita": 0.03, "filotaxia": "opuesta", "ramitas": 140, "hojas_por_ramita": 16,
        # Las hojas van en RAMITOS (ver `componer_ramito`): tres pares opuestos y una en la punta sobre un
        # tallito, una tarjeta cada uno, que hace de última ramita (de ahí un nivel menos de ramas).
        "ramito": "opuesta",
    },
    "selva": {
        "alto": 14.0, "ancho": 17.8,
        "corteza": "bark_brown_01", "baldosa_m": 1.0, "caja_color": (440, 500, 580, 800),
        "hojas": ("recortes", [(150, 60, 450, 360), (560, 50, 860, 350)]),
        "tarjeta": 3.0, "tarjetas": 80,
        "hoja_suelta": "Meshy_AI_mahogany_leaf.png_nobg.png", "largo_hoja": 0.9,
        # Hoja compuesta: siete foliolos sobre un raquis, con mucho hueco entre ellos.
        "hoja_compuesta": True,
        "niveles": 3, "laterales": [(1, 2), (1, 2)], "fraccion": 0.5, "sube": 0.25,
        "prob_tres": 0.15, "radio_ramita": 0.06, "filotaxia": "alterna", "ramitas": 120, "hojas_por_ramita": 14,
        # Ramito de cuatro hojas compuestas que salen del mismo punto, en abanico (el usuario, 24-10-2026).
        "ramito": "abanico",
        # El abanico es ancho: al 80 % de la celda su mejor cuadrilátero no cabía.
        "hoja_en_celda": 0.7,
    },
    "matorral": {
        "alto": 2.5, "ancho": 4.44,
        "corteza": "bark_platanus", "baldosa_m": 1.5, "caja_color": (360, 360, 660, 570),
        "hojas": ("hoja", "Meshy_AI_sea_grape_leaf.png_nobg.png"),
        "tarjeta": 0.8, "tarjetas": 90,
        # 0,25 m (la real, 10-27 cm): con 0,28 los ramitos de 0,9 m llenaban la copa con menos de 600 hojas.
        "hoja_suelta": "Meshy_AI_sea_grape_leaf.png_nobg.png", "largo_hoja": 0.25,
        "niveles": 3, "laterales": [(1, 2), (1, 2)], "fraccion": 0.5, "sube": 0.2,
        "prob_tres": 0.15, "radio_ramita": 0.022, "filotaxia": "alterna", "ramitas": 70, "hojas_por_ramita": 14,
        "ramito": "alterna",
    },
    # Ceiba (el usuario, 4-11-2026): fuste recto y gris de más de 2 m de grueso con aletas en el pie, y
    # arriba dos pisos de ramas maestras casi horizontales bajo una copa ancha y plana. Hoja palmeada de
    # siete foliolos, en ramitos en abanico como la caoba. Su imagen es la original de Meshy sobre blanco
    # (el quitafondos perdía el 37 % de la copa), recortada con `recortar_fondo.py ... 1024 auto`.
    "ceiba": {
        "alto": 22.0, "ancho": 32.58,
        "corteza": "bark_platanus", "baldosa_m": 1.5, "caja_color": (490, 320, 540, 460),
        "hojas": ("recortes", [(120, 60, 400, 340), (640, 60, 920, 340)]),
        "tarjeta": 4.0, "tarjetas": 110,
        "hoja_suelta": "Meshy_AI_ceiba_leaf.png_nobg.png", "largo_hoja": 1.0,
        "hoja_compuesta": True,
        # Ramas que se van hacia fuera más que hacia arriba: la copa es plana. Un nivel más que la caoba:
        # con tres, 79 ramitas dejaban la copa rala para su tamaño (16 m de radio frente a 9).
        "niveles": 4, "laterales": [(1, 2), (1, 2), (1, 2)], "fraccion": 0.5, "sube": 0.04,
        "prob_tres": 0.15, "radio_ramita": 0.07, "filotaxia": "alterna", "ramitas": 170, "hojas_por_ramita": 14,
        "ramito": "abanico", "hoja_en_celda": 0.7,
        # Por debajo no hay copa: el gris verdoso de las aletas pasaba por hoja y la copa salía desde 0,55 m.
        "copa_desde": 9.0,
        # Las ramas que no son ramitas acaban cerradas (el usuario, 14-11-2026: se veían los cortes).
        "tapas": True,
    },
    # Almácigo (*Bursera simaruba*, el usuario lo eligió el 4-11-2026): tronco corto y grueso que se abre
    # pronto en ramas largas y retorcidas, copa abierta y ancha. La corteza es la de Meshy (rojo cobre con
    # escamas que dejan ver el verde), hecha repetible con `textura_meshy.py`; con `corteza_propia` guarda
    # sus colores en vez de quedarse con la luminancia sobre un color medio, que la dejaría parda. La imagen
    # es la original sobre blanco: el quitafondos de Meshy perdió casi toda la copa.
    "almacigo": {
        "alto": 10.0, "ancho": 13.69,
        "corteza": "almacigo_bark", "corteza_propia": True, "baldosa_m": 1.0, "caja_color": (490, 600, 590, 740),
        "hojas": ("recortes", [(200, 40, 480, 320), (690, 150, 970, 430)]),
        "tarjeta": 2.5, "tarjetas": 70,
        "hoja_suelta": "Meshy_AI_gumbo_limbo_leaf.png", "largo_hoja": 0.6,
        "hoja_compuesta": True,
        "niveles": 3, "laterales": [(1, 2), (1, 2)], "fraccion": 0.55, "sube": 0.12,
        "prob_tres": 0.15, "radio_ramita": 0.05, "filotaxia": "alterna", "ramitas": 100, "hojas_por_ramita": 12,
        "ramito": "abanico", "hoja_en_celda": 0.7,
    },
}


# ── Atlas ────────────────────────────────────────────────────────────────────────────────────────

def _tarjeta_recorte(img, caja, rng):
    """Un trozo de copa de la imagen de impostor como tarjeta de 512 × 512, con el borde roto en
    redondo: recortado en cuadrado se vería el cuadrado."""
    x0, y0, x1, y1 = caja
    t = pc.encajar(img[y0:y1, x0:x1], 512, 512)
    yy, xx = np.mgrid[0:512, 0:512].astype(np.float32)
    r = np.hypot(xx - 255.5, yy - 255.5) / 256.0
    ang = np.arctan2(yy - 255.5, xx - 255.5)
    # Borde irregular: varios armónicos de fase al azar. Con uno solo salía una estrella.
    borde = 0.84 + sum(amp * np.sin(ang * k + rng.uniform(0, 6.3))
                       for k, amp in ((2, 0.05), (3, 0.05), (7, 0.035), (13, 0.025), (23, 0.015)))
    t[..., 3] *= np.clip((borde - r) / 0.06, 0.0, 1.0)
    return t


def _tarjeta_ramillete(hoja, pivote, rng):
    """Siete hojas sueltas por la tarjeta, cada una a su aire y con algo de tinte propio. En roseta,
    todas desde el centro, parecía una flor."""
    t = np.zeros((512, 512, 4), np.float32)
    esc = 0.36 * 512 / hoja.shape[0]
    for k in range(7):
        r = 512 * 0.22 * math.sqrt(rng.random())
        b = rng.uniform(0, 2 * math.pi)
        destino = np.array([256.0 + r * math.cos(b), 300.0 + r * math.sin(b)])
        a = rng.uniform(-80, 80) + (180 if rng.random() < 0.15 else 0)
        pc.estampar(t, hoja, pivote, destino, a, esc * rng.uniform(0.75, 1.1), tinte=rng.uniform(0.82, 1.08))
    return t


def componer_ramito(esp, color_tallo, rng):
    """La imagen de un RAMITO, como la hoja compuesta de la caoba: un tallito con siete hojas de Meshy
    colocadas como crecen (el usuario, 24-10-2026: "ramas pequeñas con 6 o 7 hojas por imagen,
    conectadas a un tallo"). Con una tarjeta por ramito en vez de una por hoja, las copas de cerca
    llevan unas seis veces menos vértices: en el bosque las hojas sueltas costaban 2,3 ms más que los
    ramilletes, y los vértices pesaban más que los píxeles transparentes.

    - "opuesta" (mangle rojo): tres pares opuestos apiñados hacia la punta y una hoja terminal.
    - "abanico" (caoba): cuatro hojas compuestas que salen del extremo de un tallito corto, abiertas
      hacia fuera (dos a cada lado), como se agrupan las hojas de la caoba al final de las ramas.
    - "alterna" (uva de playa): seis hojas alternas, un lado y otro, y una terminal, separadas a lo
      largo de un tallito largo: son grandes y redondas, y juntas se montaban unas sobre otras.

    Devuelve (RGBA recortada a lo opaco, con el pie del tallito abajo, y su largo en metros)."""
    hoja, piv = pc.recortar_hoja(os.path.join(pc.CRUDO, esp["hoja_suelta"]))
    largo_px = 300.0                                   # alto de una hoja en el lienzo
    esc = largo_px / hoja.shape[0]
    lado = 1600
    lienzo = np.zeros((lado, lado, 4), np.float32)
    pie = np.array([lado / 2, lado - 40.0])
    if esp["ramito"] == "abanico":
        # Tallito de casi media hoja: más corto, los foliolos de abajo de las hojas de fuera quedaban por
        # debajo de su pie, y el ramito ya no nacía de la rama por su punto más bajo.
        tallo = 0.45 * largo_px
        hojas = [(1.0, a + rng.uniform(-5, 5)) for a in (-60, -20, 20, 60)]
    elif esp["ramito"] == "opuesta":
        tallo = 0.9 * largo_px
        nudos = [(0.35, 62), (0.62, 52), (0.86, 40)]
        hojas = [(f, sg * a) for f, a in nudos for sg in (1, -1)] + [(1.0, rng.uniform(-8, 8))]
    else:
        tallo = 2.2 * largo_px
        hojas = [(0.14 + 0.14 * k, (1 if k % 2 else -1) * rng.uniform(58, 70)) for k in range(6)] + [(1.0, rng.uniform(-8, 8))]
    # El tallito, de 6 a 2,5 px de grueso, en el color de la corteza algo más oscuro.
    for y in range(int(pie[1] - tallo), int(pie[1]) + 1):
        f = (pie[1] - y) / tallo
        r = 3.0 - 1.75 * f
        x0, x1 = int(round(pie[0] - r)), int(round(pie[0] + r)) + 1
        lienzo[y, x0:x1, :3] = np.asarray(color_tallo, np.float32) * 0.75
        lienzo[y, x0:x1, 3] = 1.0
    # Las hojas, de abajo arriba, con el peciolo sobre el tallito.
    for f, ang in hojas:
        destino = pie - np.array([0.0, f * tallo])
        pc.estampar(lienzo, hoja, piv, destino, ang, esc * rng.uniform(0.85, 1.0), tinte=rng.uniform(0.9, 1.05))
    ys, xs = np.nonzero(lienzo[..., 3] > 0.5)
    corte = lienzo[ys.min():ys.max() + 1, xs.min():xs.max() + 1].copy()
    px_por_m = largo_px / esp["largo_hoja"]
    return corte, corte.shape[0] / px_por_m


def hacer_atlas(nombre, esp, rng):
    imp = pc.leer(os.path.join(pc.IMPOSTORES, "impostor_%s.png" % nombre))
    color = pc.color_medio(os.path.join(pc.IMPOSTORES, "impostor_%s.png" % nombre), esp["caja_color"])
    atlas = np.zeros((ALTO_ATLAS, ATLAS, 4), np.float32)
    normales = np.zeros((ALTO_ATLAS, ATLAS, 3), np.float32) + pc.NORMAL_PLANA
    tipo, fuente = esp["hojas"]
    for i in range(2):
        if tipo == "recortes":
            t = _tarjeta_recorte(imp, fuente[i], rng)
        else:
            hoja, piv = pc.recortar_hoja(os.path.join(pc.CRUDO, fuente))
            t = _tarjeta_ramillete(hoja, piv, rng)
        atlas[0:512, i * 512:(i + 1) * 512] = pc.rellenar(t)
    # La hoja suelta, encajada en su celda con el peciolo abajo y su proporción, al 80 % y centrada: la
    # tarjeta que mejor la envuelve (un rombo, en el mangle) asoma por arriba y por abajo de la hoja, y
    # tocando los bordes de la celda se salía (encima está la corteza, y debajo la textura repite).
    if esp.get("ramito"):
        hoja, esp["largo_tarjeta"] = componer_ramito(esp, color, rng)
        print("%s: ramito de %.2f m de largo y %.2f de ancho" % (nombre, esp["largo_tarjeta"],
              esp["largo_tarjeta"] * hoja.shape[1] / hoja.shape[0]))
    else:
        hoja, _ = pc.recortar_hoja(os.path.join(pc.CRUDO, esp["hoja_suelta"]))
    cx, cy, cw, ch = CELDA_HOJA
    esc = esp.get("hoja_en_celda", 0.8) * min(cw / hoja.shape[1], ch / hoja.shape[0])
    hw, hh = max(1, int(hoja.shape[1] * esc)), max(1, int(hoja.shape[0] * esc))
    celda = np.zeros((ch, cw, 4), np.float32)
    x0 = (cw - hw) // 2
    y0 = (ch - hh) // 2
    celda[y0:y0 + hh, x0:x0 + hw] = pc.encajar(hoja, hw, hh)
    atlas[cy:cy + ch, cx:cx + cw] = pc.rellenar(celda)
    rect_hoja = ((cx + x0) / ATLAS, (cy + y0) / ALTO_ATLAS, (cx + x0 + hw) / ATLAS, (cy + y0 + hh) / ALTO_ATLAS)
    # La tarjeta de cada hoja suelta, ajustada a su contorno (ver `pc.contorno`).
    alfa = celda[y0:y0 + hh, x0:x0 + hw, 3]
    opaco = float((alfa > 0.5).mean())
    if LADOS_HOJA > 4:
        forma = pc.contorno(alfa, LADOS_HOJA)
        area = pc.area_poligono(forma)
        formas = [forma]
    else:
        # La celda entera vale (con un píxel de margen): alrededor de la hoja todo es transparente.
        permitido = ((1 - x0) / hw, (1 - y0) / hh, (cw - 1 - x0) / hw, (ch - 1 - y0) / hh)
        if esp.get("hoja_compuesta") and PIEZAS_COMPUESTA:
            formas, area = pc.trozos_hoja(alfa, permitido)
        else:
            forma, area = pc.cuadrilatero(alfa, permitido)
            formas = [forma]
    print("%s: hueco transparente de la tarjeta de hoja %.1f %% (en rectángulo, %.1f %%), %d piezas de 4 vértices"
          % (nombre, 100 * (1 - opaco / area), 100 * (1 - opaco), len(formas)))
    y0, alto = FILA_CORTEZA
    rgb, nor = pc.fila_corteza(esp["corteza"], color, ATLAS, alto, 512, propia=esp.get("corteza_propia", False))
    atlas[y0:y0 + alto, :, :3] = rgb
    atlas[y0:y0 + alto, :, 3] = 1.0
    normales[y0:y0 + alto] = nor
    img = pc.guardar(atlas, os.path.join(pc.IMPOSTORES, "%s.png" % nombre))
    pc.guardar(normales, os.path.join(pc.IMPOSTORES, "%s_nor.png" % nombre), datos=True)
    print("%s: corteza %s con el color %s de su imagen" % (nombre, esp["corteza"], np.round(color, 3)))
    return img, (rect_hoja, formas), hw / hh


# ── Madera y copa ────────────────────────────────────────────────────────────────────────────────

def _bezier(a, c, b, n):
    return [(1 - t) ** 2 * a + 2 * (1 - t) * t * c + t * t * b for t in np.linspace(0.0, 1.0, n)]


def _copa(m, perf, esp, rng, meneo_hoja):
    """Tarjetas por la copa: a la altura y el radio del contorno medido, de cara hacia fuera, más
    hacia arriba cuanto más altas."""
    s = esp["tarjeta"]
    desde, hasta = perf["desde"], perf["hasta"]
    for i in range(esp["tarjetas"]):
        h = rng.uniform(desde + 0.4 * s, max(desde + 0.4 * s, hasta - 0.45 * s))
        f = (h - desde) / max(hasta - desde, 1e-3)
        rad = rng.uniform(0.45, 0.95) * pc.radio_en(perf, h)
        a = rng.uniform(0, 2 * math.pi)
        radial = np.array([math.cos(a), math.sin(a), 0.0])
        # Orientación con bastante azar: todas mirando justo hacia fuera parecían platos.
        e = math.radians(-20 + 90 * f + rng.uniform(-35, 35))
        az = a + rng.uniform(-0.6, 0.6)
        mira = np.array([math.cos(az), math.sin(az), 0.0])
        normal = mira * math.cos(e) + np.array([0, 0, math.sin(e)])
        arriba = np.array([0, 0, 1.0]) + rng.uniform(-0.5, 0.5) * np.cross(normal, [0, 0, 1.0])
        lado = s * rng.uniform(0.8, 1.2)
        centro = radial * rad + np.array([0, 0, h])
        # `encara`: en el juego cada tarjeta se gira hacia la cámara (de perfil se veía que eran planos).
        m.tarjeta(centro, normal, arriba, lado, lado, TARJETAS[i % 2], meneo_hoja, encara=True)
        if esp.get("cruzadas"):
            # Su gemela a 90° alrededor de su vertical: la copa tiene volumen desde cualquier lado. Girando
            # las dos hacia la cámara quedarían en el mismo plano y se pelearían por la profundidad: la
            # gemela va desplazada un tercio de tarjeta.
            sitio = centro + lado / 3.0 * pc.unitario([rng.gauss(0, 1) for _ in range(3)])
            m.tarjeta(sitio, np.cross(arriba, normal), arriba, lado, lado, TARJETAS[(i + 1) % 2], meneo_hoja,
                      encara=True)


def _hojas_en_ramitas(m, esp, rng, ramitas, meneo_madera, rect, proporcion):
    """Las hojas sueltas, cada una nacida de su ramita POR EL PECIOLO y con la punta hacia la punta de
    la ramita, como crecen (el usuario, 24-10-2026: salían apiladas, sueltas del tallo y del revés).

    - Filotaxia: en el mangle, opuestas por pares y cada par girado 90° del anterior (decusadas); en la
      caoba y la uva de playa, alternas en espiral (137,5° de una a la siguiente), con una hoja en la
      punta. Repartidas a paso FIJO por la parte de fuera de la ramita: al azar se apilaban. Y la que
      caería con su centro a menos de un tercio de hoja del de otra ya puesta (de otra ramita que acaba
      al lado) no se pone.
    - Cada hoja abierta de 35° a 65° de su ramita, un poco caída, y con la cara mirando arriba.
    - Su meneo es el de la madera donde nace, más 0,6 para que se sepa que es hoja (el material lo resta,
      `hojas_con_madera`), interpolado a lo largo de la ramita como interpola la tarjeta gráfica entre
      sus aros: con el de antes, con viento, se despegaba de ella.
    Sin tarjetas de relleno por dentro: no se veían bien (el usuario, 24-10-2026)."""
    # Con ramitos, la tarjeta es el ramito entero, y los ramitos van más separados que las hojas.
    largo0 = esp.get("largo_tarjeta", esp["largo_hoja"])
    opuestas = esp["filotaxia"] == "opuesta"
    # Paso entre nudos de hojas a lo largo de la ramita, en largos de hoja.
    paso = largo0 * ((0.32 if opuestas else 0.18) if esp.get("ramito") else (0.22 if opuestas else 0.16))
    hueco = 1.15 * largo0 / 3.0       # un tercio de la hoja más larga
    puestas = {}
    def libre(c):
        k = tuple(np.floor(c / hueco).astype(int))
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    for o in puestas.get((k[0] + dx, k[1] + dy, k[2] + dz), ()):
                        if np.linalg.norm(o - c) < hueco:
                            return False
        puestas.setdefault(k, []).append(c)
        return True
    for r in ramitas:
        largo_r = float(np.linalg.norm(r["b"] - r["a"]))
        n_nudos = max(1, min(int(0.85 * largo_r / paso) + 1,
                             esp["hojas_por_ramita"] // (2 if opuestas else 1)))
        fase = rng.uniform(0, 2 * math.pi)
        hojas = []
        for k in range(n_nudos):
            t = 1.0 - k * paso / largo_r
            if opuestas:
                hojas += [(t, fase + k * math.pi / 2), (t, fase + k * math.pi / 2 + math.pi)]
            else:
                hojas.append((t, fase + k * math.radians(137.5)))
        for t, az in hojas:
            pie, dir_r = _en_curva(r, max(t, 0.05))
            # La de la punta de una ramita alterna sigue a la ramita; las demás se abren.
            th = math.radians(rng.uniform(8, 15) if (t >= 1.0 and not opuestas) else rng.uniform(35, 65))
            punta = math.cos(th) * dir_r + math.sin(th) * _perpendicular(dir_r, az) + np.array([0, 0, -0.15])
            punta /= np.linalg.norm(punta)
            largo = largo0 * rng.uniform(0.85, 1.15)
            if pie[2] + min(0.0, punta[2]) * largo - 0.5 * largo * proporcion < 0.02:
                # En las ramitas bajas, la hoja hacia arriba: colgando se metía en el suelo.
                punta[2] = abs(punta[2])
            arriba = np.array([0, 0, 1.0]) - punta * punta[2]
            if np.linalg.norm(arriba) < 1e-3:
                arriba = np.cross(punta, [1.0, 0, 0])
            arriba /= np.linalg.norm(arriba)
            lado = np.cross(punta, arriba)
            giro = rng.uniform(-0.4, 0.4)
            normal = math.cos(giro) * arriba + math.sin(giro) * lado
            centro = pie + punta * largo / 2
            if not libre(centro):
                continue
            # Los aros de la ramita están en t = 0, 0,5 y 1 (ver `_madera`).
            aros = [meneo_madera(_en_curva(r, x)[0][2]) for x in (0.0, 0.5, 1.0)]
            a = 0.6 + float(np.interp(max(t, 0.05), (0.0, 0.5, 1.0), aros))
            m.tarjeta(centro, normal, punta, largo * proporcion, largo, rect[0], lambda z, a=a: a, formas=rect[1])


# ── Ramificación ─────────────────────────────────────────────────────────────────────────────────
#
# Las ramas crecen como en un árbol (el usuario, 24-10-2026: de un mismo punto salían 6-8 en
# abanico): de cada rama salen hijas a alturas DISTINTAS a lo largo de ella, una por punto, y en su
# punta se bifurca en dos (alguna vez tres). Y así nivel tras nivel hasta las ramitas de la punta, de
# las que cuelgan las hojas. Cada rama se alarga una fracción de lo que le queda hasta el contorno de
# la copa medido en la imagen, más cuanto más fina: las ramitas acaban en la capa de fuera.

def _perpendicular(d, fase):
    ref = np.array([0, 0, 1.0]) if abs(d[2]) < 0.9 else np.array([1.0, 0, 0])
    u = np.cross(d, ref)
    u /= np.linalg.norm(u)
    return u * math.cos(fase) + np.cross(d, u) * math.sin(fase)


def _en_curva(rama, t):
    """Punto y tangente de la rama (bezier cuadrática `a`, `c`, `b`) en `t`."""
    a, c, b = rama["a"], rama["c"], rama["b"]
    p = (1 - t) ** 2 * a + 2 * (1 - t) * t * c + t * t * b
    d = 2 * (1 - t) * (c - a) + 2 * t * (b - c)
    return p, d / max(np.linalg.norm(d), 1e-9)


def _dentro(perf, p):
    h = p[2]
    if h > perf["hasta"] or h < 0.15:
        return False
    return math.hypot(p[0], p[1]) <= pc.radio_en(perf, min(max(h, perf["desde"]), perf["hasta"]))


def _hasta_contorno(perf, p, d, tope):
    paso = 0.01 * perf["hasta"]
    s = paso
    while s < tope and _dentro(perf, p + d * s):
        s += paso
    return s


def _arbol(perf, esp, rng, troncos):
    """La estructura de ramas, solo datos. `troncos` = [(pie, dirección, largo, radio)] de nivel 0, que
    salen todos del suelo o del tronco ya hecho. Devuelve (ramas, nudos): cada rama con su bezier,
    sus radios, su nivel y si es ramita; `nudos` = cuántas ramas salen de cada punto."""
    niveles = esp["niveles"]
    r_max = float(perf["radios"].max())
    ramas, nudos = [], []

    def crecer(pie, d, largo, radio, nivel):
        fin = pie + d * largo
        # Algo de curva hacia arriba, más en las finas.
        ctrl = pie + d * largo * 0.5 + np.array([0, 0, (0.05 + 0.04 * nivel) * largo])
        rama = {"a": pie, "c": ctrl, "b": fin, "r0": radio, "nivel": nivel, "ramita": nivel == niveles}
        ramas.append(rama)
        if nivel == niveles:
            return
        # Hijas a lo largo: cada una en su punto, separadas, en espiral (137,5° de una a la siguiente).
        lo, hi = esp["laterales"][min(nivel - 1, len(esp["laterales"]) - 1)]
        n_lat = rng.randint(lo, hi)
        ts = []
        while len(ts) < n_lat:
            t = rng.uniform(0.3, 0.85)
            if all(abs(t - x) > 0.14 for x in ts):
                ts.append(t)
        fase = rng.uniform(0, 2 * math.pi)
        hijas = []
        for t in sorted(ts):
            fase += math.radians(137.5)
            hijas.append((t, [fase], rng.uniform(40, 60)))
        # Y en la punta, horquilla de dos (de tres, a veces).
        n_punta = 3 if rng.random() < esp["prob_tres"] else 2
        f0 = rng.uniform(0, 2 * math.pi)
        hijas.append((1.0, [f0 + 2 * math.pi * k / n_punta for k in range(n_punta)], rng.uniform(22, 38)))
        for t, fases, abre in hijas:
            nudos.append(len(fases))
            p, dt = _en_curva(rama, t)
            r_aqui = radio * (1 - 0.45 * t)
            for f in fases:
                a = math.radians(abre + rng.uniform(-8, 8))
                dh = math.cos(a) * dt + math.sin(a) * _perpendicular(dt, f)
                dh += np.array([0, 0, esp["sube"]])
                dh /= np.linalg.norm(dh)
                n1 = nivel + 1
                hueco = _hasta_contorno(perf, p, dh, 2.0 * r_max)
                if n1 == niveles:
                    # Con ramitos, la última rama acaba antes del contorno lo que asoma el ramito.
                    l = min(hueco * rng.uniform(0.85, 1.0) - 0.9 * esp.get("largo_tarjeta", 0.0), 0.45 * r_max)
                else:
                    l = hueco * esp["fraccion"] * rng.uniform(0.85, 1.1)
                l = max(l, 0.06 * r_max)
                if dh[2] < 0 and p[2] + dh[2] * l < 0.15:
                    # Que no se meta en el suelo.
                    l = max(0.02, (p[2] - 0.15) / -dh[2])
                # La última rama, la que lleva las hojas, es una ramita fina; antes de ella, adelgazando.
                r_hija = esp["radio_ramita"] if n1 == niveles else                     max(esp["radio_ramita"], r_aqui * (0.62 if t < 1.0 else 0.72))
                crecer(p, dh, l, r_hija, n1)

    for pie, d, largo, radio in troncos:
        crecer(np.asarray(pie, float), np.asarray(d, float) / np.linalg.norm(d), largo, radio, 1)
    return ramas, nudos


def _madera(m, esp, ramas, meneo, hasta_nivel):
    """Los tubos de las ramas hasta `hasta_nivel`: el modelo de ramilletes (desde 40 m) solo lleva las
    maestras, que asoman entre las tarjetas; las demás no se verían y costarían triángulos."""
    upm = 1.0 / (2 * esp["baldosa_m"])        # la fila son dos baldosas a lo ancho
    for r in ramas:
        if r["nivel"] > hasta_nivel:
            continue
        r0 = r["r0"]
        lados = 6 if r0 > 0.15 else 5 if r0 > 0.07 else 4 if r0 > 1.5 * esp["radio_ramita"] else 3
        n = 3 if r["ramita"] or r["nivel"] >= 3 else 4
        pts = [_en_curva(r, t)[0] for t in np.linspace(0.0, 1.0, n)]
        fin = 0.35 if r["ramita"] else 0.55
        # Las que no son ramitas, con la punta cerrada: de ellas salen otras en horquilla y su boca
        # abierta asomaba entre las hijas (las ramitas acaban entre las hojas).
        m.tubo(pts, np.linspace(r0, r0 * fin, n), lados, FILA_CORTEZA, upm, meneo,
               tapa=esp.get("tapas", False) and not r["ramita"])


def hacer_malla(nombre, esp, rng, hojas=None):
    """La planta; con `hojas` = (rect, proporción) de la hoja suelta, la versión de hojas sueltas. La
    madera sale idéntica en las dos porque se construye con el mismo `rng` antes de la copa."""
    alto = esp["alto"]
    perf = pc.perfil(os.path.join(pc.IMPOSTORES, "impostor_%s.png" % nombre), alto)
    if esp.get("copa_desde"):
        perf["radios"] = np.where(perf["alturas"] < esp["copa_desde"], 0.0, perf["radios"])
        perf["desde"] = max(perf["desde"], esp["copa_desde"])
    print("%s: copa medida de %.2f a %.2f m, radio máximo %.2f m"
          % (nombre, perf["desde"], perf["hasta"], perf["radios"].max()))
    m = pc.Malla(nombre + ("_hojas" if hojas else ""), ALTO_ATLAS)
    upm = 1.0 / (2 * esp["baldosa_m"])
    def madera(z):
        return 0.4 * min(1.0, max(0.0, z / alto)) ** 2
    def hoja(z):
        # 0,6 dice "hoja"; el resto, el meneo de la madera a esa altura (el material resta el 0,6).
        return 0.6 + madera(z)
    horquilla = None
    if nombre == "mangle":
        # Tronco corto sobre las raíces zancudas, que salen de él en arco hasta el suelo.
        base, cima = 0.8, perf["desde"] + 0.3
        m.tubo([np.array([0, 0, z]) for z in np.linspace(base, cima, 4)], [0.16, 0.15, 0.14, 0.12], 6,
               FILA_CORTEZA, upm, madera)
        for k in range(14):
            a = 2 * math.pi * (k + rng.uniform(-0.3, 0.3)) / 14
            sale = np.array([math.cos(a), math.sin(a), 0.0])
            ini = sale * 0.12 + np.array([0, 0, rng.uniform(0.9, 1.7)])
            fin = sale * rng.uniform(1.4, 2.8)
            ctrl = ini + sale * 0.45 * np.linalg.norm(fin) + np.array([0, 0, 0.55])
            m.tubo(_bezier(ini, ctrl, fin, 6), np.linspace(0.075, 0.045, 6), esp.get("lados_raiz", 4),
                   FILA_CORTEZA, upm, madera)
        troncos = _horquilla(perf, esp, rng, np.array([0, 0, cima]), 3, 50, 0.1)
        nudos_tronco = [3]
    elif nombre == "selva":
        # Fuste recto que se abre en el pie y se estrecha un poco al llegar a la horquilla, donde se abre en
        # tres ramas maestras casi tan gruesas como él, que nacen algo por debajo de la cima para que la
        # unión quede cubierta (el usuario, 25-10-2026: con 0,24 m sobre un fuste de 0,38 sus bases quedaban
        # dentro y asomaban finas). Y una rama maestra suelta más abajo.
        cima = perf["desde"] + 0.4
        def r_fuste(z):
            return 0.38 + 0.30 * max(0.0, 1 - z / 0.8) - 0.08 * (z / cima) ** 2
        zs = np.linspace(0.0, cima, 6)
        m.tubo([np.array([0, 0, z]) for z in zs], [r_fuste(z) for z in zs], 8, FILA_CORTEZA, upm, madera)
        maestras = _horquilla(perf, esp, rng, np.array([0, 0, cima - 0.25]), 3, 38, 0.9 * r_fuste(cima))
        troncos = _horquilla(perf, esp, rng, np.array([0, 0, cima - 1.6]), 1, 60, 0.22) + maestras
        nudos_tronco = [1, 3]
        horquilla = {"tronco": r_fuste(cima), "maestras": [t[3] for t in maestras]}
    elif nombre == "almacigo":
        # Tronco corto y grueso (≈0,9 m abajo en su imagen) que a 2,4 m se abre en cuatro maestras largas y
        # abiertas, casi tan gruesas como él: de ahí salen las ramas retorcidas de la copa.
        cima = 2.4
        def r_fuste(z):
            return 0.40 + 0.18 * max(0.0, 1 - z / 0.7) - 0.06 * z / cima
        zs = np.linspace(0.0, cima, 5)
        m.tubo([np.array([0, 0, z]) for z in zs], [r_fuste(z) for z in zs], 8, FILA_CORTEZA, upm, madera)
        troncos = _horquilla(perf, esp, rng, np.array([0, 0, cima - 0.3]), 4, 52, 0.26)
        nudos_tronco = [4]
    elif nombre == "ceiba":
        # Fuste medido en su imagen: 2,2 m de grueso abajo y 1,5 bajo las ramas; dos pisos de maestras,
        # el de abajo casi horizontal (72° de la vertical) a 13 m y el de arriba más abierto en la cima.
        cima = 16.2
        def r_fuste(z):
            return 1.1 - 0.35 * z / cima
        zs = np.linspace(0.0, cima, 7)
        m.tubo([np.array([0, 0, z]) for z in zs], [r_fuste(z) for z in zs], 10, FILA_CORTEZA, upm, madera,
               tapa=True)
        _aletas(m, esp, rng, r_fuste, madera)
        bajas = _horquilla(perf, esp, rng, np.array([0, 0, 13.0]), 4, 72, 0.45)
        altas = _horquilla(perf, esp, rng, np.array([0, 0, cima - 0.3]), 3, 40, 0.42)
        troncos = bajas + altas
        nudos_tronco = [4, 3]
    else:
        # Uva de playa: tres tallos desde el suelo, sin tronco, que se abren pronto.
        troncos = _horquilla(perf, esp, rng, np.array([0, 0, 0.0]), 3, 40, 0.08)
        nudos_tronco = [3]
    ramas, nudos = _arbol(perf, esp, rng, troncos)
    _madera(m, esp, ramas, madera, esp["niveles"] if hojas else 1)
    if hojas:
        _hojas_en_ramitas(m, esp, rng, [r for r in ramas if r["ramita"]], madera, hojas[0], hojas[1])
        estructura = {"nudos": [{"hijos": n} for n in nudos_tronco + nudos], "niveles": esp["niveles"],
                      "hojas_por_tarjeta": {"abanico": 4, None: 1}.get(esp.get("ramito"), 7),
                      "ramas": len(ramas), "ramitas": sum(1 for r in ramas if r["ramita"])}
        if horquilla:
            estructura["horquilla"] = horquilla
        return m.cerrar(), estructura
    _copa(m, perf, esp, rng, hoja)
    return m.cerrar()


def _aletas(m, esp, rng, r_fuste, meneo, n=9, alto=7.0, alcance=8.0, grueso=1.6, punta=0.4):
    """Las aletas del pie de la ceiba: tablas verticales que salen del fuste, de `alto` m junto a él a
    nada a `alcance` m, con el canto en curva cóncava como en su imagen. Con CUERPO: su sección es un
    arco de cinco puntos (pie, hombro, lomo, hombro, pie) sombreado redondo, `grueso` m en el suelo junto
    al tronco y `punta` m al final, y nacen DENTRO del fuste (a 0,6 de su radio) para fundirse con él.
    Historia (el usuario, 4-11-2026): un plano se veía plano; dos caras con lomo y 0,75 m, finas; a 1,5 m
    estrechándose deprisa, todavía finas por fuera y con el canto de arriba vivo. Corteza, a la escala
    del fuste y por los metros de verdad (el usuario, 14-11-2026: con v repartida a partes iguales por
    tramo, junto al tronco, donde el canto cae deprisa, se estiraba hasta 4 veces): u a lo LARGO de la
    aleta, por la distancia al eje (la misma en toda la sección: por el camino de cada línea se cizallaba
    en la punta), y v por el arco desde cada pie hasta el lomo (en espejo en el lomo, una arista: sin
    costura), a los metros por fila de la vuelta del fuste. Las caras de la aleta son casi verticales, y
    así se aplanan sin estirarse. Con v por la altura se saturaba arriba y salía a rayas."""
    upm = 1.0 / (2 * esp["baldosa_m"])
    vpm = 1.0 / (2 * math.pi * r_fuste(0.0))       # filas por metro alrededor del fuste
    y0, alto_fila = FILA_CORTEZA
    # La sección: (fracción del medio ancho hacia el lado, fracción del alto).
    perfil = [(1.0, 0.0), (0.62, 0.78), (0.0, 1.0), (-0.62, 0.78), (-1.0, 0.0)]

    for k in range(n):
        az = 2 * math.pi * (k + rng.uniform(-0.25, 0.25)) / n
        sale = np.array([math.cos(az), math.sin(az), 0.0])
        lat = np.array([-math.sin(az), math.cos(az), 0.0])
        h0 = alto * rng.uniform(0.75, 1.1)
        largo = alcance * rng.uniform(0.7, 1.05)
        r0 = r_fuste(0.0) * 0.6
        secciones = []
        distancias = []
        for i in range(7):
            f = i / 6
            d = r0 + (largo - r0) * f
            h = max(h0 * (1 - f) ** 2.2, 0.05)
            w = (grueso - punta) * (1 - f) + punta
            pie = sale * d
            secciones.append([pie + lat * w / 2 * a + np.array([0, 0, h * b]) for a, b in perfil])
            distancias.append(d)
        # v: el arco desde el pie más cercano, en filas; si el más alto no cabe en una fila, se encoge
        # toda la aleta a la par (≈ 3 %).
        arcos = []
        for puntos in secciones:
            arco = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(puntos, axis=0), axis=1))])
            arcos.append(np.minimum(arco, arco[-1] - arco))
        k_v = min(vpm, 0.99 / max(float(a.max()) for a in arcos))
        prev = None
        for i, puntos in enumerate(secciones):
            seccion = [(m.bm.verts.new(q), q[2], distancias[i] * upm, m.v_fila(y0, alto_fila, arcos[i][j] * k_v))
                       for j, q in enumerate(puntos)]
            if prev is not None:
                for j in range(len(perfil) - 1):
                    (a0, za0, ua0, va0), (a1, za1, ua1, va1) = prev[j], prev[j + 1]
                    (b0, zb0, ub0, vb0), (b1, zb1, ub1, vb1) = seccion[j], seccion[j + 1]
                    m.cara([a1, b1, b0, a0], [(ua1, va1), (ub1, vb1), (ub0, vb0), (ua0, va0)],
                           [meneo(za1), meneo(zb1), meneo(zb0), meneo(za0)], redonda=True)
            prev = seccion


def _horquilla(perf, esp, rng, punto, n, abre, radio):
    """`n` ramas maestras que salen del mismo `punto` del tronco, repartidas alrededor y abiertas `abre`
    grados de la vertical, cada una hasta una fracción del hueco que le queda hasta el contorno."""
    r_max = float(perf["radios"].max())
    fase = rng.uniform(0, 2 * math.pi)
    troncos = []
    for k in range(n):
        az = fase + 2 * math.pi * k / n + rng.uniform(-0.3, 0.3)
        a = math.radians(abre + rng.uniform(-8, 8))
        d = np.array([math.sin(a) * math.cos(az), math.sin(a) * math.sin(az), math.cos(a)])
        hueco = _hasta_contorno(perf, punto, d, 2.0 * r_max)
        troncos.append((punto, d, max(hueco * esp["fraccion"] * rng.uniform(0.9, 1.1), 0.1 * r_max), radio))
    return troncos


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    pedidas = [a for a in args if a in ESPECIES] or list(ESPECIES)
    for nombre in pedidas:
        bpy.ops.wm.read_homefile(use_empty=True)
        esp = ESPECIES[nombre]
        # crc32 y no hash(): el hash de una cadena cambia de una ejecución de Python a otra.
        rng = random.Random(zlib.crc32(nombre.encode()) & 0xFFFF)
        img, rect, prop = hacer_atlas(nombre, esp, rng)
        me = hacer_malla(nombre, esp, random.Random(7))
        pc.exportar(me, img, os.path.join(pc.RAIZ, "assets", "models", "vegetacion", "%s.glb" % nombre),
                    os.path.join(pc.RAIZ, "fuentes", "blend", "vegetacion", "%s.blend" % nombre))
        me, estructura = hacer_malla(nombre, esp, random.Random(7), hojas=(rect, prop))
        with open(os.path.join(pc.RAIZ, "fuentes", "blend", "vegetacion", "%s_ramas.json" % nombre), "w") as f:
            json.dump(estructura, f)
        print("%s: %d ramas, %d ramitas, como mucho %d ramas de un mismo punto"
              % (nombre, estructura["ramas"], estructura["ramitas"], max(n["hijos"] for n in estructura["nudos"])))
        pc.exportar(me, img, os.path.join(pc.RAIZ, "assets", "models", "vegetacion", "%s_hojas.glb" % nombre),
                    os.path.join(pc.RAIZ, "fuentes", "blend", "vegetacion", "%s_hojas.blend" % nombre))


main()
