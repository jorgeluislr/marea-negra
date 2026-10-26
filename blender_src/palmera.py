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
from recortar_fondo import _escalar  # noqa: E402
import plantas_comun as pc  # noqa: E402

TEX = os.path.join(RAIZ, "assets", "textures", "vegetacion", "palmera.png")
GLB = os.path.join(RAIZ, "assets", "models", "vegetacion", "palmera.glb")
BLEND = os.path.join(RAIZ, "fuentes", "blend", "vegetacion", "palmera.blend")
CRUDO = os.path.join(RAIZ, "fuentes", "crudo", "vegetacion")
FRONDA_VERDE = os.path.join(CRUDO, "Meshy_AI_coconut_palm_frond.png_nobg.png")
FRONDA_SECA = os.path.join(CRUDO, "Meshy_AI_dry_palm_frond.png_nobg.png")
PALMERA = os.path.join(CRUDO, "Meshy_AI_coconut_palm_tree.png_nobg.png")

# Las MEDIDAS salen de la imagen de Meshy (`medir_imagen()`): alto del tronco, su eje en S, su grosor y
# el contorno de la copa, escalados a ALTO_PLANTA. A ojo solo se puso dónde nacen las frondas.
ALTO_PLANTA = 11.0     # m, como `Vegetacion.ALTO` de la palmera (el alto de su impostor)
CENTRO_COPA_PX = (510, 275)   # en la imagen de 1024: donde nacen las frondas, mirado ampliado
LADOS = 7
ANILLOS = 8
# Copa como la de la imagen de Meshy (`fuentes/crudo/vegetacion/Meshy_AI_coconut_palm_tree.png`, que es
# también su impostor): llena y caída, la copa ocupa el 60 % de arriba del árbol, y debajo cuelgan
# las frondas secas pegadas al tronco.
FRONDAS = 16
SECAS = 3
# Capas de la copa: hacia dónde apunta la PUNTA de cada fronda vista desde donde nacen (grados sobre
# la horizontal; el largo sale del contorno de la imagen en esa dirección) y cuánto gira la fronda
# de la base a la punta. Cada fronda varía su curvatura ±30 %: en la imagen unas se curvan más que
# otras (el usuario, 23-10-2026).
CAPAS = [   # (ángulo de la punta, giro total)
    (70.0, 50.0),     # penacho de arriba, casi derecho
    (32.0, 95.0),
    (0.0, 115.0),
    (-38.0, 105.0),   # las de abajo, muy caídas
]
ANGULO_SECAS, GIRO_SECAS = -78.0, 25.0
LARGO_FRONDA = 4.0     # m de referencia: escala el ancho de la tarjeta
ANCHO_FRONDA = LARGO_FRONDA / 2.0   # el de la fila del atlas: 512 de alto por 1024 de largo
PLIEGUE = 0.35         # los foliolos cuelgan del raquis: la tarjeta se dobla en V hacia abajo
TRAMOS_FRONDA = 5
ANCHO_TEX = 1024
ALTO_TEX = 1280
FILAS = {"verde": (0, 512), "seca": (512, 512), "corteza": (1024, 256)}
# Corteza: `palm_bark` de Poly Haven (CC0), recoloreada al tono del tronco de la imagen de Meshy (la
# caja, en el impostor). La que se sacaba del propio tronco de la imagen salía borrosa: allí el tronco
# mide ~26 px de ancho. Baldosa de 256 px = 1,86 m: la fila de 1024 son 7,4 m a lo largo del tronco.
CORTEZA = "palm_bark"
CAJA_COLOR_CORTEZA = (240, 640, 330, 1000)
IMPOSTOR = os.path.join(RAIZ, "assets", "textures", "vegetacion", "impostor_palmera.png")
NOR = os.path.join(RAIZ, "assets", "textures", "vegetacion", "palmera_nor.png")


# ── Textura ──────────────────────────────────────────────────────────────────────────────────────

def _leer(ruta):
    """RGBA en flotante, fila 0 ARRIBA."""
    im = bpy.data.images.load(ruta)
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    return np.flipud(px.reshape(h, w, 4)).copy()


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
    h = np.array([f[0] for f in filas])
    x = np.array([f[1] for f in filas])
    r = np.array([f[2] for f in filas])
    eje = np.polyfit(h, x - x[0], 3)
    # El grosor, sin el metro del pie: el ensanche lo pone aparte la malla, y metido en la recta
    # adelgazaba la cima a la mitad.
    sin_pie = h > 1.0
    grosor = np.polyfit(h[sin_pie], r[sin_pie], 1)
    alto_tronco = (pie - cy) / pxm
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
    print("palmera: imagen %.1f px/m, tronco %.2f m (%d filas medidas), radio %.2f -> %.2f m"
          % (pxm, alto_tronco, len(filas), np.polyval(grosor, 0), np.polyval(grosor, alto_tronco)))
    print("palmera: alcance de la copa (m): " + ", ".join(
        "%+d° %.2f" % (g, contorno[g]) for g in (85, 70, 50, 32, 15, 0, -20, -38, -60, -78)))
    return {"alto_tronco": alto_tronco, "eje": eje, "grosor": grosor, "contorno": contorno}


def hacer_textura():
    verde, cont_verde = _fronda(FRONDA_VERDE)
    seca, cont_seca = _fronda(FRONDA_SECA)
    y0, alto = FILAS["corteza"]
    color = pc.color_medio(IMPOSTOR, CAJA_COLOR_CORTEZA)
    rgb, nor = pc.fila_corteza(CORTEZA, color, ANCHO_TEX, alto, 256)
    corteza = np.concatenate([rgb, np.ones((alto, ANCHO_TEX, 1), np.float32)], axis=2)
    atlas = np.concatenate([verde, seca, corteza], axis=0)    # fila 0 arriba
    img = pc.guardar(atlas, TEX)
    # Normales: planas en las frondas (son tarjetas), las de la corteza en su fila.
    normales = np.zeros((ALTO_TEX, ANCHO_TEX, 3), np.float32) + pc.NORMAL_PLANA
    normales[y0:y0 + alto] = nor
    pc.guardar(normales, NOR, datos=True)
    print("palmera: corteza %s con el color %s de su imagen" % (CORTEZA, np.round(color, 3)))
    return img, {"verde": cont_verde, "seca": cont_seca}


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


def hacer_malla(contornos, medidas):
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    col = bm.loops.layers.float_color.new("Col")

    def cara(vs, uvs, meneos):
        f = bm.faces.new(vs)
        for lp, u_, a in zip(f.loops, uvs, meneos):
            lp[uv].uv = (u_[0], 1.0 - u_[1])     # Blender guarda v de abajo arriba
            lp[col] = (1.0, 1.0, 1.0, a)
        return f

    # Lo que se sombrea REDONDO (tronco y cocos): normales suavizadas, la media de las caras de cada
    # vértice. Planas, cada cara del heptágono salía de un color. Las frondas siguen planas: son
    # tarjetas, y suavizar su pliegue en V las haría brillar como plástico.
    redondas = []

    # Tronco: anillos a lo largo de una curva, sin tapas (no se ven).
    aros = []
    for i in range(ANILLOS + 1):
        s = i / ANILLOS
        c = _eje_tronco(medidas, s)
        r = float(np.polyval(medidas["grosor"], medidas["alto_tronco"] * s))
        r *= 1.0 + 0.25 * max(0.0, 1.0 - s * 8.0)     # el pie se ensancha
        aro = []
        for k in range(LADOS):
            a = 2.0 * math.pi * k / LADOS
            aro.append(bm.verts.new((c[0] + r * math.cos(a), c[1] + r * math.sin(a), c[2])))
        aros.append((s, aro))
    for i in range(ANILLOS):
        s0, a0 = aros[i]
        s1, a1 = aros[i + 1]
        for k in range(LADOS):
            k1 = (k + 1) % LADOS
            v0, v1 = k / LADOS, (k + 1) / LADOS      # alrededor: v de la fila de corteza
            redondas.append(cara([a0[k], a0[k1], a1[k1], a1[k]],
                 [(s0, _v_fila("corteza", v0)), (s0, _v_fila("corteza", v1)),
                  (s1, _v_fila("corteza", v1)), (s1, _v_fila("corteza", v0))],
                 [0.6 * s0 * s0, 0.6 * s0 * s0, 0.6 * s1 * s1, 0.6 * s1 * s1]))

    # Frondas: tiras de TRAMOS_FRONDA tramos con un pliegue en el raquis (en V), que caen hacia la
    # punta. Las jóvenes salen hacia arriba y las viejas, secas, cuelgan.
    cima = _eje_tronco(medidas, 1.0)
    rng = random.Random(3)
    contorno = medidas["contorno"]
    for k in range(FRONDAS + SECAS):
        seca = k >= FRONDAS
        if seca:
            # Las secas cuelgan casi rectas junto al tronco.
            yaw = 2.0 * math.pi * (k - FRONDAS + rng.uniform(-0.2, 0.2)) / SECAS + 0.5
            ang = ANGULO_SECAS + rng.uniform(-5, 5)
            giro = GIRO_SECAS
            fila = "seca"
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
        p = cima.copy()
        filas_v = []
        for i in range(TRAMOS_FRONDA + 1):
            t = i / TRAMOS_FRONDA
            if i > 0:
                e = elev0 - caida * (t - 0.5 / TRAMOS_FRONDA)
                p = p + (dir_h * math.cos(e) + np.array([0, 0, math.sin(e)])) * largo / TRAMOS_FRONDA
            f = _ancho_tramo(contornos[fila], t)
            ancho = ANCHO_FRONDA * 0.5 * f * escala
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

    # Cocos: un racimo de ocho bajo la copa, como en la imagen (~0,25 m de grueso). Cada uno es un
    # ovoide de 6 lados con dos anillos, alargado y más estrecho hacia la punta, colgando hacia fuera.
    # La UV va sobre el raquis verde amarillo.
    u0 = (0.3, _v_fila("verde", 0.5))
    for k in range(8):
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
    me = bpy.data.meshes.new("palmera")
    bm.to_mesh(me)
    bm.free()
    return me


def main():
    bpy.ops.wm.read_homefile(use_empty=True)
    for d in (TEX, GLB, BLEND):
        os.makedirs(os.path.dirname(d), exist_ok=True)
    img, contornos = hacer_textura()
    me = hacer_malla(contornos, medir_imagen(PALMERA))
    ob = bpy.data.objects.new("palmera", me)
    bpy.context.scene.collection.objects.link(ob)
    # Material solo para verla en Blender: en el juego manda `vegetacion.gdshader`.
    mat = bpy.data.materials.new("palmera")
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
    print("palmera: %d triangulos, alto %.2f m, %s" % (tris, max(zs) - min(zs), GLB))


main()
