"""Cocotero para `Vegetacion`: tronco de geometría y frondas en TARJETA.

    blender --background --python blender_src/palmera.py

Una planta de juego no lleva las hojas modeladas: lleva planos con una textura de hojas recortada por
transparencia. Así un cocotero entero son ~550 triángulos y se puede repetir miles de veces.

Las tres imágenes salen de Meshy, sin fondo (su herramienta de quitar fondos), en
`fuentes/crudo/vegetacion/`: la fronda verde y la seca, planas y vistas desde arriba, y la palmera
entera de perfil, de la que se saca la corteza (y que es también su impostor de media distancia).

Escribe tres cosas:

- `assets/textures/vegetacion/palmera.png`: el atlas, 1024 × 1280. Dos filas de fronda de 512 px (la
  verde y la seca, el pie a la izquierda y la punta a la derecha, con su proporción REAL: largo el
  doble que ancho) y abajo una de corteza de 256 (u a lo largo del tronco, v alrededor).
- `assets/models/vegetacion/palmera.glb`: la malla, a tamaño real, con el pie en el origen (una
  planta se pone por su pie, no por el centro de su caja como las piezas de la biblioteca). Color de
  vértice `Col`: RGB blanco (el color es de la textura) y A cuánto se mece cada vértice, 0 en el pie
  y 1 en las puntas de las frondas, que es lo que lee `vegetacion.gdshader`.
- `fuentes/blend/vegetacion/palmera.blend`, para retocarla.

Cada tarjeta de fronda se estrecha siguiendo el CONTORNO medido de la hoja en su imagen, con la UV
recortada a la par: la imagen no se deforma y no se dibujan píxeles transparentes de más.
"""

import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from recortar_fondo import _escalar, quitar_fondo  # noqa: E402
import plantas_comun as pc  # noqa: E402

CRUDO = os.path.join(RAIZ, "fuentes", "crudo", "vegetacion")

# Cada especie de palma: `blender --background --python blender_src/palmera.py -- [cocotero|real]`.
#
# Las MEDIDAS salen de la imagen de Meshy (`medir_imagen()`): alto del tronco, su eje en S, su grosor y
# el contorno de la copa, escalados a `alto` (el de `Vegetacion.ALTO`, el alto de su impostor). A ojo
# solo se pone `centro`: dónde nacen las frondas, en píxeles de la imagen, mirado ampliado.
#
# `capas`: hacia dónde apunta la PUNTA de cada fronda vista desde donde nacen (grados sobre la
# horizontal; el largo sale del contorno de la imagen en esa dirección) y cuánto gira la fronda de la
# base a la punta. Cada fronda varía su curvatura ±30 %: en la imagen unas se curvan más que otras
# (el usuario, 23-10-2026).
ESPECIES = {
    # Copa como la de su imagen: llena y caída, el 60 % de arriba del árbol, y debajo cuelgan las
    # frondas secas pegadas al tronco; un racimo de cocos.
    "cocotero": {
        "nombre": "palmera",
        "planta": "Meshy_AI_coconut_palm_tree.png_nobg.png",
        "verde": "Meshy_AI_coconut_palm_frond.png_nobg.png",
        "seca": "Meshy_AI_dry_palm_frond.png_nobg.png",
        "alto": 11.0, "centro": (510, 275), "anillos": 8, "grado_grosor": 1,
        "frondas": 16, "secas": 3, "cocos": True, "capitel": False,
        "capas": [(70.0, 50.0), (32.0, 95.0), (0.0, 115.0), (-38.0, 105.0)],
        # Corteza recoloreada al tono del tronco en esta caja del impostor.
        "caja_corteza": (240, 640, 330, 1000),
    },
    # Palma real (*Roystonea*, el usuario la eligió el 3-11-2026): tronco liso, gris pálido y abombado
    # hacia la mitad, coronado por el CAPITEL verde (las vainas de las hojas) del que salen las
    # frondas. No guarda hojas secas colgando ni cocos. Las imágenes son las originales sobre blanco:
    # el quitafondos de Meshy perdía el 6 % de la planta y el 12 % de la fronda.
    "real": {
        "nombre": "palma_real",
        "planta": "Meshy_AI_royal_palm_tree.png",
        "verde": "Meshy_AI_royal_palm_frond.png",
        "seca": None,
        "alto": 16.0, "centro": (508, 256), "anillos": 12, "grado_grosor": 2,
        "frondas": 16, "secas": 0, "cocos": False, "capitel": True,
        # Racimos de palmiche (sus frutos) bajo el capitel (el usuario, 4-11-2026).
        "palmiche": 3,
        # Más caída que el cocotero: en su imagen las de abajo cuelgan por debajo del capitel.
        # Las de arriba, a 55° y bien curvadas: a 75° se juntaban en un pincho sobre el eje y la palma
        # acababa en punta en vez de en hojas (el usuario, 4-11-2026).
        "capas": [(55.0, 80.0), (35.0, 100.0), (5.0, 130.0), (-30.0, 140.0), (-58.0, 120.0)],
        "caja_corteza": None,     # el color se mide en el propio tronco de la imagen
    },
}
_args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ESPECIE = ESPECIES[_args[0] if _args else "cocotero"]
NOMBRE = ESPECIE["nombre"]
TEX = os.path.join(RAIZ, "assets", "textures", "vegetacion", NOMBRE + ".png")
GLB = os.path.join(RAIZ, "assets", "models", "vegetacion", NOMBRE + ".glb")
BLEND = os.path.join(RAIZ, "fuentes", "blend", "vegetacion", NOMBRE + ".blend")
NOR = os.path.join(RAIZ, "assets", "textures", "vegetacion", NOMBRE + "_nor.png")
IMPOSTOR = os.path.join(RAIZ, "assets", "textures", "vegetacion", "impostor_" + NOMBRE + ".png")
PALMERA = os.path.join(CRUDO, ESPECIE["planta"])
FRONDA_VERDE = os.path.join(CRUDO, ESPECIE["verde"])
FRONDA_SECA = os.path.join(CRUDO, ESPECIE["seca"]) if ESPECIE["seca"] else None
ALTO_PLANTA = ESPECIE["alto"]
CENTRO_COPA_PX = ESPECIE["centro"]
LADOS = 7
ANILLOS = ESPECIE["anillos"]
FRONDAS = ESPECIE["frondas"]
SECAS = ESPECIE["secas"]
CAPAS = ESPECIE["capas"]
ANGULO_SECAS, GIRO_SECAS = -78.0, 25.0
LARGO_FRONDA = 4.0     # m de referencia: escala el ancho de la tarjeta
ANCHO_FRONDA = LARGO_FRONDA / 2.0   # el de la fila del atlas: 512 de alto por 1024 de largo
PLIEGUE = 0.35         # los foliolos cuelgan del raquis: la tarjeta se dobla en V hacia abajo
TRAMOS_FRONDA = 5
ANCHO_TEX = 1024
# Filas del atlas, de arriba abajo: la fronda verde, la seca (si la hay), el capitel (si lo hay) y la
# corteza.
FILAS = {}
_y = 0
for _fila, _alto in (("verde", 512), ("seca", 512 if FRONDA_SECA else 0),
                     ("capitel", 128 if ESPECIE["capitel"] else 0), ("corteza", 256),
                     ("palmiche", 256 if ESPECIE.get("palmiche") else 0)):
    if _alto:
        FILAS[_fila] = (_y, _alto)
        _y += _alto
ALTO_TEX = _y
# Corteza: `palm_bark` de Poly Haven (CC0), recoloreada al tono del tronco de la imagen de Meshy. La que
# se sacaba del propio tronco de la imagen salía borrosa: allí el tronco mide ~26 px de ancho. Baldosa de
# 256 px = 1,86 m: la fila de 1024 son 7,4 m a lo largo del tronco.
CORTEZA = "palm_bark"
CAJA_COLOR_CORTEZA = ESPECIE["caja_corteza"]


# ── Textura ──────────────────────────────────────────────────────────────────────────────────────

def _leer(ruta):
    """RGBA en flotante, fila 0 ARRIBA. La imagen original de Meshy (sobre blanco) se recorta aquí."""
    im = bpy.data.images.load(ruta)
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    px = np.flipud(px.reshape(h, w, 4)).copy()
    rgb, alfa, _ = quitar_fondo(px)
    return np.concatenate([rgb, alfa[..., None]], axis=2).astype(np.float32)


def _encajar(rgba, w, h):
    """Escala premultiplicada (el fondo no tiñe el borde) y rellena lo transparente con la media."""
    pre = rgba.copy()
    pre[..., :3] *= pre[..., 3:4]
    pre = _escalar(pre, w, h)
    a = pre[..., 3:4]
    pre[..., :3] = np.where(a > 1e-4, pre[..., :3] / np.maximum(a, 1e-4), 0.0)
    opaco = pre[..., 3] > 0.5
    if opaco.any():
        pre[~opaco, :3] = pre[opaco][:, :3].mean(axis=0)
    return pre


def _fronda(ruta):
    """La fronda en una fila de 1024 × 512, con el raquis en el centro y su proporción intacta.

    Devuelve la fila y el CONTORNO: para cada columna, la mitad del ancho que ocupa la hoja, en
    fracción de media fila (1 = toca el borde).
    """
    img = _leer(ruta)
    a = img[..., 3]
    ys, xs = np.nonzero(a > 0.5)
    x0, x1 = xs.min(), xs.max() + 1
    # El raquis, por el peciolo: las primeras columnas solo tienen tallo.
    pie = (xs < x0 + 0.06 * (x1 - x0))
    yr = float(np.median(ys[pie]))
    largo = x1 - x0
    medio = largo / 4.0                       # media fila: la fila es la mitad de alta que larga
    alto_hoja = max(yr - ys.min(), ys.max() - yr)
    if alto_hoja > medio:
        print("palmera: la fronda %s es más ancha que la fila (%.0f > %.0f px); se recorta"
              % (os.path.basename(ruta), alto_hoja, medio))
    lienzo = np.zeros((int(2 * medio), largo, 4), np.float32)
    y0 = int(round(yr - medio))
    for j in range(lienzo.shape[0]):
        y = y0 + j
        if 0 <= y < img.shape[0]:
            lienzo[j] = img[y, x0:x1]
    fila = _encajar(lienzo, ANCHO_TEX, 512)
    op = fila[..., 3] > 0.5
    dist = np.abs(np.arange(512)[:, None] - 255.5) / 256.0
    contorno = np.where(op, dist, 0.0).max(axis=0)
    return fila, contorno


def _tramos(fila):
    """Tramos seguidos de True en una fila booleana: [(inicio, fin), ...]."""
    d = np.diff(np.concatenate([[0], fila.astype(np.int8), [0]]))
    return list(zip(np.nonzero(d == 1)[0], np.nonzero(d == -1)[0]))


def medir_imagen(ruta):
    """Las dimensiones de la palmera de Meshy, en metros, con la planta escalada a ALTO_PLANTA.

    - El TRONCO: en cada fila, del pie hacia arriba, el tramo OPACO que sigue al de la fila anterior
      (centro a menos de 12 px) y no se ensancha de golpe; donde lo tapa una fronda, la fila se salta.
      De ahí su eje (polinomio de grado 3 del desvío lateral frente a la altura) y su radio (recta).
      Por color no sale: los anillos oscuros parten el tronco y el radio daba la mitad.
    - La COPA: desde donde nacen las frondas, para cada dirección, hasta dónde llega lo opaco que no
      es tronco; las dos mitades de la imagen se promedian, y en cada dirección vale lo más lejano a
      ±8°, porque entre fronda y fronda el contorno tiene huecos.
    """
    img = _leer(ruta)
    a = img[..., 3]
    ys, _ = np.nonzero(a > 0.5)
    arriba, pie = ys.min(), ys.max()
    pxm = (pie - arriba) / ALTO_PLANTA
    cx, cy = CENTRO_COPA_PX
    opaco = a > 0.5
    tronco = np.zeros_like(opaco)
    filas, antes, ancho = [], None, None
    tramos_t = []
    for y in range(pie - 2, cy, -1):
        cand = [(i, f) for i, f in _tramos(opaco[y]) if f - i >= 4]
        if antes is not None:
            cand = [t for t in cand if abs((t[0] + t[1]) / 2 - antes) < 12 and t[1] - t[0] < 1.4 * ancho + 3]
        else:
            cand = [t for t in cand if t[1] - t[0] < 70]
        if not cand:
            continue
        i, f = min(cand, key=lambda t: abs((t[0] + t[1]) / 2 - (antes if antes is not None else cx)))
        antes, ancho = (i + f) / 2, f - i
        tronco[y, max(0, i - 2):f + 2] = True
        filas.append(((pie - y) / pxm, (antes - cx) / pxm, (f - i) / 2 / pxm))
        tramos_t.append((y, i, f))
    h = np.array([f[0] for f in filas])
    x = np.array([f[1] for f in filas])
    r = np.array([f[2] for f in filas])
    eje = np.polyfit(h, x - x[0], 3)
    # El grosor, sin el metro del pie: el ensanche lo pone aparte la malla, y metido en la recta
    # adelgazaba la cima a la mitad.
    alto_tronco = (pie - cy) / pxm
    # Color del tronco y, si lo hay, dónde empieza el capitel: la fila más baja desde la que el tronco
    # es VERDE (el verde domina al rojo y al azul) hasta arriba. El color, de la mitad central de cada
    # fila: en los bordes se cuelan el fondo y la sombra de las frondas (salía un verde oscuro).
    rgb = img[..., :3]
    verde_fila = []
    for y, i, f in tramos_t:
        q = (f - i) // 4
        c = np.median(rgb[y, i + q:f - q], axis=0)
        verde_fila.append(((pie - y) / pxm, c, c[1] > 1.15 * c[0] and c[1] > 1.15 * c[2]))
    s_capitel = 1.0
    color_capitel = None
    radio_capitel = None
    if ESPECIE["capitel"]:
        alturas = [v[0] for v in verde_fila if v[2]]
        # El capitel es el tramo verde de arriba: desde la fila verde más baja por encima de la mitad.
        alturas = [a for a in alturas if a > 0.5 * alto_tronco]
        if alturas:
            s_capitel = min(alturas) / alto_tronco
            color_capitel = np.median([v[1] for v in verde_fila if v[2] and v[0] >= min(alturas)], axis=0)
            # Las frondas que cuelgan delante del capitel solo pueden ENSANCHAR la medida: con la mediana
            # salía 0,41 m y en la imagen mide ~0,30 (el usuario, 5-11-2026: muy grueso para las hojas).
            radio_capitel = float(np.percentile(r[h >= min(alturas)], 20))
    color_tronco = np.mean([v[1] for v in verde_fila if not v[2] and v[0] > 1.0], axis=0)
    # El grosor del tronco sin el capitel, que va aparte (es un cilindro casi recto: metido en la curva,
    # la disparaba arriba y el capitel salía como una caja).
    # Bajo el capitel, el metro y pico de debajo lo tapan las frondas que cuelgan: fuera también (con él,
    # el tronco llegaba al capitel con 0,37 m y en la imagen se estrecha a 0,27).
    sin_pie = (h > 1.0) & (h < s_capitel * alto_tronco - 1.3 if ESPECIE["capitel"] else h > 1.0)
    grosor = np.polyfit(h[sin_pie], r[sin_pie], ESPECIE["grado_grosor"])
    if radio_capitel is not None:
        # Aun así queda algo de fronda en la medida; en la imagen el capitel es poco más ancho que el
        # tronco donde empieza (~1,15 veces).
        radio_capitel = min(radio_capitel, 1.2 * float(np.polyval(grosor, s_capitel * alto_tronco)))
    # Contorno de la copa: el punto opaco más lejano en cada dirección (a 1 px), sin el tronco.
    copa = opaco & ~tronco
    def alcance(grados, lado):
        t = math.radians(grados)
        dx, dy = lado * math.cos(t), -math.sin(t)
        lejos = 0.0
        for d in range(1, 700):
            px, py = int(round(cx + dx * d)), int(round(cy + dy * d))
            if not (0 <= px < copa.shape[1] and 0 <= py < copa.shape[0]):
                break
            if copa[py, px]:
                lejos = d
        return lejos / pxm
    crudo = {g: 0.5 * (alcance(g, 1) + alcance(g, -1)) for g in range(-90, 91, 1)}
    contorno = {g: max(crudo[x] for x in range(max(-90, g - 8), min(90, g + 8) + 1)) for g in range(-85, 86)}
    print("%s: imagen %.1f px/m, tronco %.2f m (%d filas medidas), radio %.2f -> %.2f m, capitel desde %.0f %%"
          % (NOMBRE, pxm, alto_tronco, len(filas), np.polyval(grosor, 0), np.polyval(grosor, alto_tronco),
             100 * s_capitel))
    print("%s: alcance de la copa (m): " % NOMBRE + ", ".join(
        "%+d° %.2f" % (g, contorno[g]) for g in (85, 70, 50, 32, 15, 0, -20, -38, -60, -78)))
    return {"alto_tronco": alto_tronco, "eje": eje, "grosor": grosor, "contorno": contorno,
            "s_capitel": s_capitel, "color_capitel": color_capitel, "color_tronco": color_tronco,
            "radio_capitel": radio_capitel}


def _textura_palmiche(alto, variantes=4):
    """La fila del palmiche: `variantes` racimos de `alto` × `alto` px, dibujados aquí. Cada uno, un
    tallito del que cuelgan ramitas finas color crema con bolitas marrón oscuro pegadas (los frutos),
    con algo de brillo arriba a la izquierda. Arriba en el centro, el punto de donde cuelga. Los racimos
    de la malla son varias de estas tarjetas apiladas, como las hojas de los árboles (el usuario,
    4-11-2026)."""
    rng = random.Random(23)
    ancho = ANCHO_TEX // variantes
    fila = np.zeros((alto, ANCHO_TEX, 4), np.float32)
    yy, xx = np.mgrid[0:alto, 0:ANCHO_TEX].astype(np.float32)
    tallo = np.array([0.80, 0.68, 0.42], np.float32)
    fruto = np.array([0.20, 0.11, 0.07], np.float32)

    def disco(cx, cy, r, color, brillo=0.0):
        x0, x1 = int(max(0, cx - r - 2)), int(min(ANCHO_TEX, cx + r + 3))
        y0, y1 = int(max(0, cy - r - 2)), int(min(alto, cy + r + 3))
        if x0 >= x1 or y0 >= y1:
            return
        d = np.hypot(xx[y0:y1, x0:x1] - cx, yy[y0:y1, x0:x1] - cy)
        a = np.clip(r + 0.5 - d, 0.0, 1.0)[..., None]
        c = np.broadcast_to(color, a.shape[:2] + (3,))
        if brillo:
            h = np.hypot(xx[y0:y1, x0:x1] - (cx - 0.35 * r), yy[y0:y1, x0:x1] - (cy - 0.35 * r))
            c = c * (0.75 + brillo * np.clip(1.0 - h / r, 0.0, 1.0))[..., None]
        trozo = fila[y0:y1, x0:x1]
        trozo[..., :3] = trozo[..., :3] * (1 - a) + c * a
        trozo[..., 3:] = np.maximum(trozo[..., 3:], a)

    for q in range(variantes):
        x_c = q * ancho + ancho / 2
        n_ramas = rng.randint(8, 11)
        for b in range(n_ramas):
            # Cada ramita nace del tallito (los 70 px de arriba) y cae abriéndose a un lado.
            y_n = 6 + 64 * b / max(1, n_ramas - 1)
            lado = rng.uniform(-1.0, 1.0)
            largo = rng.uniform(0.55, 0.95) * (alto - y_n - 8)
            pasos = int(largo)
            for i in range(pasos):
                t = i / max(1, pasos - 1)
                x = x_c + lado * (0.30 * ancho * math.sin(t * math.pi / 2)) + rng.uniform(-0.3, 0.3)
                y = y_n + largo * t
                disco(x, y, 1.4 * (1 - 0.4 * t), tallo)
                if t > 0.12 and i % 8 == 0:
                    for lado_f in (-1, 1):
                        r = rng.uniform(4.0, 6.0)
                        disco(x + lado_f * rng.uniform(2.5, 5.0), y + rng.uniform(-2, 2), r, fruto, brillo=0.5)
        for i in range(70):
            disco(x_c, 2 + i, 2.2, tallo)
    return pc.rellenar(fila)


def hacer_textura(medidas):
    filas, contornos = [], {}
    verde, contornos["verde"] = _fronda(FRONDA_VERDE)
    filas.append(verde)
    if FRONDA_SECA:
        seca, contornos["seca"] = _fronda(FRONDA_SECA)
        filas.append(seca)
    y0, alto = FILAS["corteza"]
    color = pc.color_medio(IMPOSTOR, CAJA_COLOR_CORTEZA) if CAJA_COLOR_CORTEZA else medidas["color_tronco"]
    rgb, nor = pc.fila_corteza(CORTEZA, color, ANCHO_TEX, alto, 256)
    if "capitel" in FILAS:
        # El capitel es liso y verde: su color medido, con el veteado de la corteza muy suave (las vainas
        # tienen estrías a lo largo, no anillos) y la normal casi plana.
        _, alto_c = FILAS["capitel"]
        lum = rgb[:alto_c].mean(axis=2, keepdims=True)
        lum = 1.0 + 0.25 * (lum / lum.mean() - 1.0)
        capitel = np.clip(lum * np.asarray(medidas["color_capitel"], np.float32), 0, 1)
        filas.append(np.concatenate([capitel, np.ones((alto_c, ANCHO_TEX, 1), np.float32)], axis=2))
    filas.append(np.concatenate([rgb, np.ones((alto, ANCHO_TEX, 1), np.float32)], axis=2))
    if "palmiche" in FILAS:
        filas.append(_textura_palmiche(FILAS["palmiche"][1]))
    atlas = np.concatenate(filas, axis=0)    # fila 0 arriba
    img = pc.guardar(atlas, TEX)
    # Normales: planas en las frondas (son tarjetas) y en el capitel, las de la corteza en su fila.
    normales = np.zeros((ALTO_TEX, ANCHO_TEX, 3), np.float32) + pc.NORMAL_PLANA
    normales[y0:y0 + alto] = nor
    pc.guardar(normales, NOR, datos=True)
    print("%s: corteza %s con el color %s de su imagen" % (NOMBRE, CORTEZA, np.round(color, 3)))
    return img, contornos


# ── Malla ────────────────────────────────────────────────────────────────────────────────────────

def _v_fila(fila, v):
    """v del atlas (0 arriba en la imagen, glTF y Godot) para la fila `fila` y v local 0..1."""
    y0, alto = FILAS[fila]
    return (y0 + v * alto) / ALTO_TEX


def _ancho_tramo(contorno, t):
    """Medio ancho de la tarjeta en `t` (fracción de media fila): lo que ocupa la hoja en los dos
    tramos vecinos, más un margen, para que ningún foliolo se salga de la tarjeta."""
    n = contorno.size
    a = int(max(0, (t - 1.0 / TRAMOS_FRONDA) * n))
    b = int(min(n, (t + 1.0 / TRAMOS_FRONDA) * n) + 1)
    return min(1.0, float(contorno[a:b].max()) + 0.04)


def _pchip(xs, ys):
    """Curva por los puntos (xs crecientes), suave (C1) y sin pasarse de ellos (Fritsch-Carlson)."""
    xs, ys = np.asarray(xs, float), np.asarray(ys, float)
    h = np.diff(xs)
    d = np.diff(ys) / h
    m = np.zeros(len(xs))
    m[0], m[-1] = d[0], d[-1]
    for k in range(1, len(xs) - 1):
        if d[k - 1] * d[k] > 0:
            w1, w2 = 2 * h[k] + h[k - 1], h[k] + 2 * h[k - 1]
            m[k] = (w1 + w2) / (w1 / d[k - 1] + w2 / d[k])

    def f(x):
        k = int(np.clip(np.searchsorted(xs, x) - 1, 0, len(xs) - 2))
        t = (x - xs[k]) / h[k]
        return float((2 * t ** 3 - 3 * t ** 2 + 1) * ys[k] + (t ** 3 - 2 * t ** 2 + t) * h[k] * m[k] +
                     (-2 * t ** 3 + 3 * t ** 2) * ys[k + 1] + (t ** 3 - t ** 2) * h[k] * m[k + 1])
    return f


def _eje_tronco(medidas, s):
    """Punto del eje a la fracción `s` del tronco: el desvío lateral medido en la imagen."""
    h = medidas["alto_tronco"] * s
    return np.array([float(np.polyval(medidas["eje"], h)), 0.0, h])     # Blender: z arriba


def _arco(tip_ang, alcance, giro):
    """Fronda en arco de curvatura constante que termina a `alcance` m en la dirección `tip_ang`
    (grados) girando `giro` grados de la base a la punta. Devuelve (elevación inicial, giro, largo)
    en radianes y metros: la cuerda de un arco forma con su tangente inicial la mitad del giro, y
    mide largo · sen(giro/2) / (giro/2)."""
    c = math.radians(giro)
    e0 = math.radians(tip_ang) + c / 2
    largo = alcance * (c / 2) / math.sin(c / 2) if c > 1e-3 else alcance
    return e0, c, largo


def _bezier_p(a, c, b, n):
    return [(1 - t) ** 2 * a + 2 * (1 - t) * t * c + t * t * b for t in np.linspace(0.0, 1.0, n)]


def hacer_malla(contornos, medidas):
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    col = bm.loops.layers.float_color.new("Col")

    def cara(vs, uvs, meneos, rgb=(1.0, 1.0, 1.0)):
        f = bm.faces.new(vs)
        for lp, u_, a in zip(f.loops, uvs, meneos):
            lp[uv].uv = (u_[0], 1.0 - u_[1])     # Blender guarda v de abajo arriba
            lp[col] = (rgb[0], rgb[1], rgb[2], a)
        return f

    # Lo que se sombrea REDONDO (tronco y cocos): normales suavizadas, la media de las caras de cada
    # vértice. Planas, cada cara del heptágono salía de un color. Las frondas siguen planas: son
    # tarjetas, y suavizar su pliegue en V las haría brillar como plástico.
    redondas = []

    # Tronco: anillos a lo largo de una curva, sin tapas (no se ven).
    aros = []
    perfil = []           # (z, radio) de cada aro del tronco y del cono: dónde se apoyan las vainas
    # Un anillo justo donde empieza el capitel, para que el cambio de color caiga en una arista.
    s_cap = medidas["s_capitel"]
    pasos = sorted(set([i / ANILLOS for i in range(ANILLOS + 1)] + ([s_cap] if s_cap < 1.0 else [])))
    pasos = [s for s in pasos if s in (0.0, 1.0, s_cap) or abs(s - s_cap) > 0.3 / ANILLOS]
    LARGO_CONO = 2.8      # el usuario, 4-11-2026: la base bien, la punta más alta (era 1,8)
    perfil_cap = None
    if medidas["radio_capitel"] is not None:
        # El capitel y su cono, UNA curva suave (radio contra altura sobre lo alto del tronco): casi recto,
        # en su último 45 % se cierra hasta el cono (el cono empieza más abajo y las frondas tienen menos
        # perímetro que cubrir, así se solapan; el usuario, 5-11-2026), y el cono acaba en punta fina. Con
        # dos aros en el capitel la unión con el cono se veía como una esquina (el usuario, 5-11-2026:
        # "redondear entre el cilindro y el cono"): una interpolación monótona y suave (PCHIP) por esos
        # puntos, y aros de sobra donde más se curva.
        rc = medidas["radio_capitel"]
        z_top = float(_eje_tronco(medidas, 1.0)[2])
        alto_cap = z_top - float(_eje_tronco(medidas, s_cap)[2])
        nudos = [((t - 1.0) * alto_cap, rc * (1.0 + 0.08 * t - 0.5 * max(0.0, (t - 0.55) / 0.45) ** 1.3))
                 for t in (0.0, 0.55, 0.775, 1.0)]
        nudos += [(z_f * LARGO_CONO, r_f * rc * 0.58) for z_f, r_f in ((0.30, 0.70), (0.60, 0.40), (0.85, 0.15))]
        nudos.append((LARGO_CONO, 0.0))
        perfil_cap = _pchip([q[0] for q in nudos], [q[1] for q in nudos])
        # Sin aros con meneo ~0,52 (0,55·s²): es la marca del palmiche, y la prueba los confundiría.
        extra = [s_cap + t * (1.0 - s_cap) for t in (0.47, 0.55, 0.62, 0.69, 0.76, 0.85, 0.93)]
        pasos = sorted(set(pasos + [x for x in extra if abs(0.55 * x * x - 0.52) > 0.006]))
    for s in pasos:
        c = _eje_tronco(medidas, s)
        r = float(np.polyval(medidas["grosor"], medidas["alto_tronco"] * s))
        if perfil_cap is not None and s >= s_cap - 1e-6:
            r = perfil_cap(float(c[2]) - z_top)
        r *= 1.0 + 0.25 * max(0.0, 1.0 - s * 8.0)     # el pie se ensancha
        perfil.append((float(c[2]), r))
        aro = []
        for k in range(LADOS):
            a = 2.0 * math.pi * k / LADOS
            aro.append(bm.verts.new((c[0] + r * math.cos(a), c[1] + r * math.sin(a), c[2])))
        aros.append((s, aro))
    for i in range(len(aros) - 1):
        s0, a0 = aros[i]
        s1, a1 = aros[i + 1]
        fila_t = "capitel" if "capitel" in FILAS and s0 >= s_cap - 1e-6 else "corteza"
        for k in range(LADOS):
            k1 = (k + 1) % LADOS
            v0, v1 = k / LADOS, (k + 1) / LADOS      # alrededor: v de la fila de corteza
            redondas.append(cara([a0[k], a0[k1], a1[k1], a1[k]],
                 [(s0, _v_fila(fila_t, v0)), (s0, _v_fila(fila_t, v1)),
                  (s1, _v_fila(fila_t, v1)), (s1, _v_fila(fila_t, v0))],
                 [0.55 * s0 * s0, 0.55 * s0 * s0, 0.55 * s1 * s1, 0.55 * s1 * s1]))
    # El remate del capitel: en vez de quedar abierto arriba, sigue entre las frondas en un CONO que
    # acaba en punta fina (la hoja nueva aún cerrada, como en la palma de verdad). Las frondas nacen
    # donde siempre, en lo alto del tronco (el usuario, 4-11-2026: probadas una cúpula roma y un capitel
    # recto con las frondas en su borde, quería esto).
    r_cima = None
    if medidas["radio_capitel"] is not None:
        r_cima = medidas["radio_capitel"] * 0.58      # el radio del último aro del capitel
        c_top = _eje_tronco(medidas, 1.0)
        _, aro_ant = aros[-1]
        # El cono sigue con la textura del capitel, sin cambiar de color de golpe en la unión: u vuelve
        # hacia atrás por el final de la fila del capitel (en espejo), v alrededor como en el capitel.
        def u_cono(z_f):
            return 1.0 - 0.6 * (1.0 - s_cap) * z_f
        z_ant = 0.0
        for z_f in (0.08, 0.18, 0.30, 0.45, 0.60, 0.75, 0.88):
            r_f = perfil_cap(z_f * LARGO_CONO)
            perfil.append((float(c_top[2] + z_f * LARGO_CONO), r_f))
            aro = [bm.verts.new(c_top + np.array([r_f * math.cos(2 * math.pi * k / LADOS),
                                                 r_f * math.sin(2 * math.pi * k / LADOS),
                                                 z_f * LARGO_CONO])) for k in range(LADOS)]
            u0_, u1_ = u_cono(z_ant), u_cono(z_f)
            for k in range(LADOS):
                k1 = (k + 1) % LADOS
                va, vb = _v_fila("capitel", k / LADOS), _v_fila("capitel", (k + 1) / LADOS)
                redondas.append(cara([aro_ant[k], aro_ant[k1], aro[k1], aro[k]],
                                     [(u0_, va), (u0_, vb), (u1_, vb), (u1_, va)], [0.55] * 4))
            aro_ant = aro
            z_ant = z_f
        apice = bm.verts.new(c_top + np.array([0, 0, LARGO_CONO]))
        for k in range(LADOS):
            k1 = (k + 1) % LADOS
            va, vb = _v_fila("capitel", k / LADOS), _v_fila("capitel", (k + 1) / LADOS)
            redondas.append(cara([aro_ant[k], aro_ant[k1], apice],
                                 [(u_cono(z_ant), va), (u_cono(z_ant), vb), (u_cono(1.0), (va + vb) / 2)],
                                 [0.55] * 3))

    # Frondas: tiras de TRAMOS_FRONDA tramos con un pliegue en el raquis (en V), que caen hacia la
    # punta. Las jóvenes salen hacia arriba y las viejas, secas, cuelgan.
    cima = _eje_tronco(medidas, 1.0)
    rng = random.Random(3)
    oro = math.pi * (3 - math.sqrt(5))
    if r_cima is not None:
        perfil.sort()
        pz = np.array([q[0] for q in perfil])
        pr = np.array([q[1] for q in perfil])

        def r_sup(z):
            return float(np.interp(z, pz, pr))
    contorno = medidas["contorno"]
    for k in range(FRONDAS + SECAS):
        seca = k >= FRONDAS
        if seca:
            # Las secas cuelgan casi rectas junto al tronco.
            yaw = 2.0 * math.pi * (k - FRONDAS + rng.uniform(-0.2, 0.2)) / SECAS + 0.5
            ang = ANGULO_SECAS + rng.uniform(-5, 5)
            giro = GIRO_SECAS
            fila = "seca"
            capa = 0
        elif r_cima is not None:
            # Palma real: en espiral, como las hojas del maguey (el usuario, 5-11-2026). De la más joven
            # (k = 0: derecha, arriba en el cono y por dentro) a la más vieja (caída, abajo y por fuera).
            vieja = k / max(1, FRONDAS - 1)
            # Dos vueltas de espiral, cada fronda un poco más allá que la anterior y más abajo: así la
            # espiral se ve (con el ángulo de oro, 137°, las vecinas caían en lados opuestos y se veían
            # dispersas; el usuario, 5-11-2026). La segunda vuelta, media separación corrida: tapa los huecos.
            n_vuelta = max(1, FRONDAS // 2)
            paso_yaw = 2.0 * math.pi / n_vuelta + math.pi / n_vuelta ** 2
            yaw = k * paso_yaw
            x = vieja * (len(CAPAS) - 1)
            i0 = min(int(x), len(CAPAS) - 2)
            fr = x - i0
            ang = CAPAS[i0][0] * (1 - fr) + CAPAS[i0 + 1][0] * fr + rng.uniform(-4, 4)
            giro = (CAPAS[i0][1] * (1 - fr) + CAPAS[i0 + 1][1] * fr) * rng.uniform(0.8, 1.2)
            fila = "verde"
            capa = 0
        else:
            capa = k % len(CAPAS)
            # Las capas alternan alrededor del tronco: cada una cubre todas las direcciones.
            yaw = 2.0 * math.pi * (k + rng.uniform(-0.3, 0.3)) / FRONDAS
            ang = CAPAS[capa][0] + rng.uniform(-6, 6)
            giro = CAPAS[capa][1] * rng.uniform(0.7, 1.3)
            fila = "verde"
        alcance = contorno[int(round(max(-85, min(85, ang))))] * rng.uniform(0.9, 1.0)
        elev0, caida, largo = _arco(ang, alcance, giro)
        # La mitad, en espejo (de un lado al otro del raquis): la misma imagen no se repite igual.
        espejo = rng.random() < 0.5
        escala = largo / LARGO_FRONDA
        dir_h = np.array([math.cos(yaw), math.sin(yaw), 0.0])
        lado = np.array([-math.sin(yaw), math.cos(yaw), 0.0])
        # Dónde nace: en la palma real, en la superficie del capitel, JUNTAS y en espiral como las hojas del
        # maguey (el usuario, 5-11-2026): la más joven, derecha, arriba y por dentro; las viejas, caídas,
        # abajo y por fuera. El tallo grueso es el de la propia imagen de la fronda: modelado en 3D y con las
        # frondas repartidas por 1,6 m de cono se veían muy dispersas.
        t_ini = 0.0
        if r_cima is not None and not seca:
            # En 5 cm de alto, sobre lo más estrecho, y metidas en la superficie. Las vueltas, juntas: cada
            # una baja ~2,7 cm y solapa a la anterior (el usuario, 5-11-2026: "muy separada cada vuelta", y
            # luego "no más de 3 cm" entre líneas).
            z_rel = 0.05 * (1.0 - vieja) + 0.08
            zb = float(c_top[2]) + z_rel
            r_base = r_sup(zb) * 0.85
            p = c_top + dir_h * r_base + np.array([0, 0, z_rel])
            # Y dentro de la línea no se pisan: el pie de la tarjeta no pasa de la cuerda hasta la vecina
            # (donde acaba una empieza la otra). Su primer tramo tomaba el ancho de los foliolos: 1,3 m.
            ancho_pie = 0.9 * r_base * math.sin(paso_yaw / 2.0)
        else:
            p = cima.copy()
        filas_v = []
        for i in range(TRAMOS_FRONDA + 1):
            t = t_ini + (1.0 - t_ini) * i / TRAMOS_FRONDA
            if i > 0:
                e = elev0 - caida * (t - 0.5 / TRAMOS_FRONDA)
                p = p + (dir_h * math.cos(e) + np.array([0, 0, math.sin(e)])) * largo * (1.0 - t_ini) / TRAMOS_FRONDA
            f = _ancho_tramo(contornos[fila], t)
            ancho = ANCHO_FRONDA * 0.5 * f * escala
            if i == 0 and r_cima is not None and not seca and ancho > ancho_pie:
                f *= ancho_pie / ancho      # la UV se recorta igual: la imagen no se deforma
                ancho = ancho_pie
            pliegue = np.array([0, 0, -PLIEGUE * ancho])
            filas_v.append((t, f, [bm.verts.new(p + lado * ancho + pliegue), bm.verts.new(p),
                                   bm.verts.new(p - lado * ancho + pliegue)]))
        # v del borde de la tarjeta: la UV se recorta a la par que la tarjeta, así la imagen no se
        # deforma al estrecharla.
        def borde(f, lado_, fila=fila, espejo=espejo):
            v = 0.5 - lado_ * 0.5 * f
            return _v_fila(fila, 1.0 - v if espejo else v)
        medio = _v_fila(fila, 0.5)
        for i in range(TRAMOS_FRONDA):
            t0, g0, f0 = filas_v[i]
            t1, g1, f1 = filas_v[i + 1]
            m0, m1 = 0.6 + 0.4 * t0, 0.6 + 0.4 * t1
            cara([f0[0], f0[1], f1[1], f1[0]],
                 [(t0, borde(g0, 1)), (t0, medio), (t1, medio), (t1, borde(g1, 1))],
                 [m0, m0, m1, m1])
            cara([f0[1], f0[2], f1[2], f1[1]],
                 [(t0, medio), (t0, borde(g0, -1)), (t1, borde(g1, -1)), (t1, medio)],
                 [m0, m0, m1, m1])

    # Palmiche: racimos que salen de bajo el capitel, abiertos hacia fuera y caídos. El raquis es un tubo
    # con un punto de la fila de corteza teñido de crema por el color de vértice (el sombreador multiplica
    # textura por color); de él cuelgan tarjetas con ramitas y frutos dibujados (`_textura_palmiche`).
    n_racimos = ESPECIE.get("palmiche", 0)
    if n_racimos:
        up = (0.5, _v_fila("corteza", 0.5))
        crema = (1.0, 0.86, 0.52)
        z_cap = medidas["alto_tronco"] * medidas["s_capitel"]
        r_cap = medidas["radio_capitel"]
        rngp = random.Random(11)
        for k in range(n_racimos):
            yaw = 2 * math.pi * (k + rngp.uniform(-0.2, 0.2)) / n_racimos + 0.3
            sale = np.array([math.cos(yaw), math.sin(yaw), 0.0])
            lat = np.array([-math.sin(yaw), math.cos(yaw), 0.0])
            base = _eje_tronco(medidas, medidas["s_capitel"]) + sale * r_cap * 0.9 + np.array([0, 0, -0.05])
            # El raquis: sale casi horizontal y cae, ~1 m.
            pts = _bezier_p(base, base + sale * 0.75 + np.array([0, 0, 0.05]),
                            base + sale * 1.30 + np.array([0, 0, -0.70]), 4)
            radios = [0.04, 0.03, 0.022, 0.015]
            aros_r = []
            for i, (q, rr) in enumerate(zip(pts, radios)):
                d = pts[min(i + 1, 3)] - pts[max(i - 1, 0)]
                d /= np.linalg.norm(d)
                a1 = np.cross(d, [0, 0, 1.0])
                a1 /= max(np.linalg.norm(a1), 1e-6)
                a2 = np.cross(d, a1)
                aros_r.append([bm.verts.new(q + rr * (a1 * math.cos(j * math.pi / 2) + a2 * math.sin(j * math.pi / 2)))
                               for j in range(4)])
            for i in range(3):
                for j in range(4):
                    j1 = (j + 1) % 4
                    redondas.append(cara([aros_r[i][j], aros_r[i][j1], aros_r[i + 1][j1], aros_r[i + 1][j]],
                                         [up] * 4, [0.5] * 4, crema))
            # Tarjetas de palmiche (`_textura_palmiche`) colgadas a lo largo del raquis, giradas unas
            # respecto a otras para que el racimo tenga volumen desde cualquier lado, como las hojas
            # de los árboles. Meneo 0,52: no es hoja (≥ 0,6) y así lo reconoce la prueba.
            y_p, alto_p = FILAS["palmiche"]
            for h in range(5):
                t = 0.2 + 0.8 * h / 4
                i = min(2, int(t * 3))
                f = t * 3 - i
                q = pts[i] * (1 - f) + pts[i + 1] * f
                giro = yaw + math.pi / 2 + h * 1.1 + rngp.uniform(-0.3, 0.3)
                der = np.array([math.cos(giro), math.sin(giro), 0.0])
                lado_c = rngp.uniform(0.9, 1.2)
                var = rngp.randrange(4)
                u0_, u1_ = var / 4 + 0.002, (var + 1) / 4 - 0.002
                v0_, v1_ = _v_fila("palmiche", 0.0), _v_fila("palmiche", 1.0)
                arriba = q + np.array([0, 0, 0.03])
                vs = [bm.verts.new(arriba - der * lado_c / 2), bm.verts.new(arriba + der * lado_c / 2),
                      bm.verts.new(arriba + der * lado_c / 2 - np.array([0, 0, lado_c])),
                      bm.verts.new(arriba - der * lado_c / 2 - np.array([0, 0, lado_c]))]
                cara(vs, [(u0_, v0_), (u1_, v0_), (u1_, v1_), (u0_, v1_)], [0.52] * 4)

    # Cocos: un racimo de ocho bajo la copa, como en la imagen (~0,25 m de grueso). Cada uno es un
    # ovoide de 6 lados con dos anillos, alargado y más estrecho hacia la punta, colgando hacia fuera.
    # La UV va sobre el raquis verde amarillo.
    u0 = (0.3, _v_fila("verde", 0.5))
    for k in range(8 if ESPECIE["cocos"] else 0):
        a = 2.0 * math.pi * k / 5 + 0.4
        rr = 0.17 if k < 5 else 0.06
        sale = np.array([math.cos(a), math.sin(a), 0.0])
        c = cima + sale * rr + np.array([0, 0, -0.30 - 0.20 * (k >= 5) - 0.05 * (k % 2)])
        eje = sale * 0.45 + np.array([0, 0, -1.0])
        eje /= np.linalg.norm(eje)
        u_ = np.cross(eje, [0.0, 0.0, 1.0])
        u_ /= np.linalg.norm(u_)
        w_ = np.cross(eje, u_)
        largo_c, radio_c = 0.30, 0.13
        tope = bm.verts.new(c - eje * largo_c * 0.5)
        punta = bm.verts.new(c + eje * largo_c * 0.5)
        anillos = []
        for t, rf in ((-0.2, 1.0), (0.2, 0.85)):
            anillos.append([bm.verts.new(c + eje * largo_c * t + radio_c * rf *
                                         (u_ * math.cos(j * math.pi / 3) + w_ * math.sin(j * math.pi / 3)))
                            for j in range(6)])
        for j in range(6):
            j1 = (j + 1) % 6
            a0, a1 = anillos
            redondas.append(cara([tope, a0[j1], a0[j]], [u0, u0, u0], [0.55] * 3))
            redondas.append(cara([a0[j], a0[j1], a1[j1], a1[j]], [u0] * 4, [0.55] * 4))
            redondas.append(cara([punta, a1[j], a1[j1]], [u0, u0, u0], [0.55] * 3))

    for f in redondas:
        f.smooth = True
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(NOMBRE)
    bm.to_mesh(me)
    bm.free()
    return me


def main():
    bpy.ops.wm.read_homefile(use_empty=True)
    for d in (TEX, GLB, BLEND):
        os.makedirs(os.path.dirname(d), exist_ok=True)
    medidas = medir_imagen(PALMERA)
    img, contornos = hacer_textura(medidas)
    me = hacer_malla(contornos, medidas)
    ob = bpy.data.objects.new(NOMBRE, me)
    bpy.context.scene.collection.objects.link(ob)
    # Material solo para verla en Blender: en el juego manda `vegetacion.gdshader`.
    mat = bpy.data.materials.new(NOMBRE)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tx = nt.nodes.new("ShaderNodeTexImage")
    tx.image = img
    nt.links.new(tx.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tx.outputs["Alpha"], bsdf.inputs["Alpha"])
    me.materials.append(mat)
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.export_scene.gltf(
        filepath=GLB, export_format="GLB", use_selection=True,
        export_normals=True, export_tangents=True, export_texcoords=True,
        export_vertex_color="NAME", export_vertex_color_name="Col",
        export_all_vertex_colors=False, export_attributes=False,
        export_image_format="NONE", export_yup=True)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND)
    tris = len(me.polygons)
    zs = [v.co.z for v in me.vertices]
    print("%s: " % NOMBRE + "%d triangulos, alto %.2f m, %s" % (tris, max(zs) - min(zs), GLB))


main()
