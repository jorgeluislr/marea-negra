"""Lo común a los modelos de plantas de `Vegetacion`: corteza, tubos de madera, tarjetas de hojas,
atlas y exportación. Lo usan `plantas.py` (mangle, caoba, uva de playa) y `palmera.py`.

Convenciones, las mismas para todas (las comprueba `tests/mapa_test.gd`, escenarios `palmera` y
`plantas`):

- Tamaño REAL, el pie en el origen, Blender z arriba.
- Color de vértice `Col`: RGB blanco (el color es de la textura) y en A cuánto se mece el vértice. La
  madera va por debajo de 0,5 (0 en el pie) y las hojas de 0,6 arriba: así se distinguen sin mirar la
  geometría.
- La madera se sombrea REDONDA (normales suaves) y lleva mapa de normales; las tarjetas, planas.
- Atlas de 1024 de ancho: arriba las hojas, abajo la corteza. La corteza se REPITE a lo largo (u pasa
  de 1; el shader repite), así que su fila tiene que ser una baldosa sin costura en horizontal.
- Cortezas de Poly Haven (CC0, `fuentes/crudo/materiales/`) RECOLOREADAS: se queda su detalle (la
  luminancia relativa y el mapa de normales) y toma el color medio de la corteza de la imagen de Meshy
  de esa planta. Aprobado por el usuario el 23-10-2026 viendo `fuentes/fotos_vegetacion/cortezas_comparadas.png`.
"""

import math
import os
import sys

import bmesh
import bpy
import numpy as np

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from recortar_fondo import _escalar, quitar_fondo  # noqa: E402

MATERIALES = os.path.join(RAIZ, "fuentes", "crudo", "materiales")
CRUDO = os.path.join(RAIZ, "fuentes", "crudo", "vegetacion")
IMPOSTORES = os.path.join(RAIZ, "assets", "textures", "vegetacion")
NORMAL_PLANA = np.array([0.5, 0.5, 1.0], np.float32)


# ── Imágenes ─────────────────────────────────────────────────────────────────────────────────────

def leer(ruta):
    """RGBA en flotante, fila 0 ARRIBA, tal como están guardados (sin pasar a lineal)."""
    im = bpy.data.images.load(ruta, check_existing=True)
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    return np.flipud(px.reshape(h, w, 4)).copy()


def guardar(rgba, ruta, datos=False):
    """Guarda en PNG. `datos` = mapa de normales: sin espacio de color."""
    h, w = rgba.shape[:2]
    if rgba.shape[2] == 3:
        rgba = np.concatenate([rgba, np.ones((h, w, 1), np.float32)], axis=2)
    img = bpy.data.images.new(os.path.basename(ruta), w, h, alpha=True)
    if datos:
        img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(np.flipud(np.clip(rgba, 0, 1)).astype(np.float32).ravel())
    img.filepath_raw = ruta
    img.file_format = "PNG"
    img.save()
    return img


def color_medio(ruta, caja):
    """Color medio de la corteza en la imagen de Meshy: lo opaco de la caja, sin los huecos oscuros.
    Es la misma medida que la hoja de comparación que aprobó el usuario."""
    p = leer(ruta)
    x0, y0, x1, y1 = caja
    p = p[y0:y1, x0:x1]
    op = (p[..., 3] > 0.9) & (p[..., :3].mean(axis=2) > 0.15)
    return p[..., :3][op].mean(axis=0)


def fila_corteza(nombre, color, ancho, alto, baldosa_px, propia=False):
    """La fila de corteza del atlas, color y normales: la baldosa de Poly Haven `nombre` reducida a
    `baldosa_px` y repetida, con el detalle de su luminancia sobre `color`. Con `propia`, sus colores
    (escalados para que su media sea `color`): para cortezas de varios colores, como la del almácigo."""
    base = os.path.join(MATERIALES, nombre, nombre)
    # En las baldosas de Poly Haven el tronco va en VERTICAL; en la fila del atlas, en horizontal (u a
    # lo largo). Se trasponen, y en la normal se cambian a la vez sus componentes x e y: sin eso las
    # grietas de la caoba salían como anillos.
    dif = np.transpose(leer(base + "_diff_2k.jpg")[..., :3], (1, 0, 2))
    nor = np.transpose(leer(base + "_nor_gl_2k.jpg")[..., :3], (1, 0, 2))[..., [1, 0, 2]]
    dif = _escalar(dif, baldosa_px, baldosa_px)
    nor = _escalar(nor, baldosa_px, baldosa_px)
    rep = (int(math.ceil(alto / baldosa_px)), int(math.ceil(ancho / baldosa_px)), 1)
    dif = np.tile(dif, rep)[:alto, :ancho]
    nor = np.tile(nor, rep)[:alto, :ancho]
    if propia:
        rgb = np.clip(dif / np.maximum(dif.mean(axis=(0, 1)), 1e-3) * np.asarray(color, np.float32), 0, 1)
    else:
        lum = dif.mean(axis=2, keepdims=True)
        rgb = np.clip(lum / lum.mean() * np.asarray(color, np.float32), 0, 1)
    # Normal renormalizada tras reducirla (promediar vectores los acorta).
    n = nor * 2.0 - 1.0
    n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-4)
    return rgb, n * 0.5 + 0.5


def encajar(rgba, w, h):
    """Escala premultiplicada (el fondo no tiñe el borde) y rellena lo transparente con la media."""
    pre = rgba.copy()
    pre[..., :3] *= pre[..., 3:4]
    pre = _escalar(pre, w, h)
    a = pre[..., 3:4]
    pre[..., :3] = np.where(a > 1e-4, pre[..., :3] / np.maximum(a, 1e-4), 0.0)
    return pre


def rellenar(rgba):
    """Lo transparente toma el color medio de lo opaco: si no, el mipmap oscurece el contorno."""
    op = rgba[..., 3] > 0.5
    if op.any():
        rgba[~op, :3] = rgba[op][:, :3].mean(axis=0)
    return rgba


def estampar(lienzo, hoja, pivote, destino, angulo, escala, tinte=1.0):
    """Pega `hoja` (RGBA) en `lienzo` girada `angulo` (grados, en sentido horario visto en pantalla)
    alrededor de su `pivote` (px de la hoja), que cae en `destino` (px del lienzo), escalada. Encima
    de lo que haya (alfa sobre)."""
    H, W = lienzo.shape[:2]
    h, w = hoja.shape[:2]
    t = math.radians(angulo)
    c, s = math.cos(t), math.sin(t)
    # Caja de destino: las cuatro esquinas de la hoja transformadas.
    esq = np.array([[0, 0], [w, 0], [0, h], [w, h]], np.float32) - pivote
    rot = np.stack([c * esq[:, 0] - s * esq[:, 1], s * esq[:, 0] + c * esq[:, 1]], axis=1) * escala + destino
    x0, y0 = np.floor(rot.min(axis=0)).astype(int)
    x1, y1 = np.ceil(rot.max(axis=0)).astype(int)
    x0, y0, x1, y1 = max(0, x0), max(0, y0), min(W, x1), min(H, y1)
    if x1 <= x0 or y1 <= y0:
        return
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    dx, dy = (xx - destino[0]) / escala, (yy - destino[1]) / escala
    sx = c * dx + s * dy + pivote[0]
    sy = -s * dx + c * dy + pivote[1]
    dentro = (sx >= 0) & (sx < w - 1) & (sy >= 0) & (sy < h - 1)
    ix = np.clip(sx.astype(int), 0, w - 1)
    iy = np.clip(sy.astype(int), 0, h - 1)
    src = hoja[iy, ix]
    a = np.where(dentro, src[..., 3], 0.0)[..., None]
    zona = lienzo[y0:y1, x0:x1]
    zona[..., :3] = zona[..., :3] * (1 - a) + np.clip(src[..., :3] * tinte, 0, 1) * a
    zona[..., 3:4] = np.maximum(zona[..., 3:4], a)


def recortar_hoja(ruta):
    """La hoja de Meshy sin fondo, recortada a lo opaco. Devuelve (rgba, pivote): el pivote es el pie
    del peciolo, el punto opaco más bajo. Si la imagen no trae transparencia (la original sobre blanco),
    el fondo se quita aquí con `recortar_fondo.quitar_fondo`: sin eso la tarjeta salía blanca entera."""
    p = leer(ruta)
    rgb, alfa, _ = quitar_fondo(p)
    p = np.concatenate([rgb, alfa[..., None]], axis=2).astype(np.float32)
    ys, xs = np.nonzero(p[..., 3] > 0.5)
    p = p[ys.min():ys.max() + 1, xs.min():xs.max() + 1].copy()
    abajo = np.nonzero(p[-3:, :, 3].max(axis=0) > 0.5)[0]
    return p, np.array([abajo.mean(), p.shape[0] - 1], np.float32)


def contorno(alfa, lados=8):
    """Polígono convexo de `lados` vértices que ENVUELVE lo opaco de `alfa` (alto × ancho), en
    coordenadas (s, t) de 0 a 1 sobre la imagen (t = 0 arriba). Rectas de apoyo en `lados` direcciones
    repartidas, con las verticales y horizontales entre ellas: así no se sale de la imagen y la tarjeta
    no toma píxeles de la celda vecina del atlas. Ajustar la tarjeta a la hoja quita los píxeles
    transparentes de las esquinas, que la tarjeta gráfica calcula enteros y tira."""
    h, w = alfa.shape
    ys, xs = np.nonzero(alfa > 0.5)
    pts = np.stack([(xs + 0.5) / w, (ys + 0.5) / h], axis=1)
    angs = [2 * math.pi * k / lados for k in range(lados)]
    normales = [np.array([math.cos(a), math.sin(a)]) for a in angs]
    # Cada recta se aparta medio píxel de lo opaco, para no recortar el borde suavizado.
    dist = [float((pts @ n).max()) + 0.5 / min(w, h) for n in normales]
    vs = []
    for k in range(lados):
        n1, d1 = normales[k], dist[k]
        n2, d2 = normales[(k + 1) % lados], dist[(k + 1) % lados]
        vs.append(np.linalg.solve(np.array([n1, n2]), np.array([d1, d2])))
    return [(float(np.clip(v[0], 0, 1)), float(np.clip(v[1], 0, 1))) for v in vs]


def _envolvente_convexa(pts):
    """Envolvente convexa (cadena monótona) de puntos 2D, en sentido antihorario."""
    pts = sorted(set(map(tuple, pts)))
    if len(pts) < 3:
        return np.array(pts, float)
    def giro(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    abajo, arriba = [], []
    for p in pts:
        while len(abajo) >= 2 and giro(abajo[-2], abajo[-1], p) <= 0:
            abajo.pop()
        abajo.append(p)
    for p in reversed(pts):
        while len(arriba) >= 2 and giro(arriba[-2], arriba[-1], p) <= 0:
            arriba.pop()
        arriba.append(p)
    return np.array(abajo[:-1] + arriba[:-1], float)


def cuadrilatero(alfa, permitido):
    """El cuadrilátero (4 vértices, DOS triángulos) de menor área que envuelve lo opaco de `alfa`, en
    (s, t) de 0 a 1 sobre la imagen (t = 0 arriba), sin salirse de `permitido` = (s0, t0, s1, t1): la
    celda del atlas, para no tomar píxeles de la vecina. Devuelve (vértices, área); si nada gana al
    rectángulo, el rectángulo.

    Cada lado es una recta de apoyo del contorno (el cuadrilátero mínimo los tiene así), con su normal
    a un ángulo; se giran de uno en uno, en pasos cada vez más finos, mientras el área baje, desde el
    rectángulo y desde rombos de varias inclinaciones. Las cuentas van en píxeles, con su proporción
    real: el área mínima no depende de la escala, pero el giro de las rectas sí."""
    h, w = alfa.shape
    ys, xs = np.nonzero(alfa > 0.5)
    # Las cuatro esquinas de cada píxel opaco: la tarjeta tiene que cubrir el píxel entero.
    esq = np.concatenate([np.stack([xs + dx, ys + dy], axis=1) for dx in (0, 1) for dy in (0, 1)])
    env = _envolvente_convexa(esq)
    s0, t0, s1, t1 = permitido
    caja = (s0 * w - 1e-6, t0 * h - 1e-6, s1 * w + 1e-6, t1 * h + 1e-6)

    def poligono(angs):
        ns = np.array([[math.cos(a), math.sin(a)] for a in angs])
        d = (env @ ns.T).max(axis=0)
        vs = []
        for k in range(4):
            A = ns[[k, (k + 1) % 4]]
            if abs(np.linalg.det(A)) < 1e-9:
                return None
            vs.append(np.linalg.solve(A, d[[k, (k + 1) % 4]]))
        return vs

    def area(angs):
        a = sorted(x % (2 * math.pi) for x in angs)
        if any((a[(k + 1) % 4] - a[k]) % (2 * math.pi) >= math.pi - 1e-6 for k in range(4)):
            return math.inf, None        # dos normales a 180° o más: el polígono no se cierra
        vs = poligono(a)
        if vs is None or any(not (caja[0] <= v[0] <= caja[2] and caja[1] <= v[1] <= caja[3]) for v in vs):
            return math.inf, None
        return area_poligono([tuple(v) for v in vs]), vs

    rect = [0.0, math.pi / 2, math.pi, 3 * math.pi / 2]
    inicios = [rect] + [[t, math.pi - t, math.pi + t, 2 * math.pi - t] for t in np.radians(np.arange(15, 80, 5))]
    mejor_a, mejor_v = area(rect)
    for ini in inicios:
        angs = list(ini)
        a_act, v_act = area(angs)
        if v_act is None:
            continue
        for paso in np.radians([4, 2, 1, 0.5, 0.25]):
            mejora = True
            while mejora:
                mejora = False
                for k in range(4):
                    for sg in (1, -1):
                        prueba = list(angs)
                        prueba[k] += sg * paso
                        a_p, v_p = area(prueba)
                        if a_p < a_act - 1e-9:
                            angs, a_act, v_act, mejora = prueba, a_p, v_p, True
        if a_act < mejor_a:
            mejor_a, mejor_v = a_act, v_act
    # En (s, t) y en el orden de `contorno()`: por ángulo alrededor del centro.
    c = np.mean(mejor_v, axis=0)
    mejor_v = sorted(mejor_v, key=lambda v: math.atan2(v[1] - c[1], v[0] - c[0]))
    return [(float(v[0] / w), float(v[1] / h)) for v in mejor_v], mejor_a / (w * h)


def _desplazar(m, dx, dy):
    r = np.zeros_like(m)
    h, w = m.shape
    r[max(dy, 0):h + min(dy, 0), max(dx, 0):w + min(dx, 0)] = m[max(-dy, 0):h + min(-dy, 0), max(-dx, 0):w + min(-dx, 0)]
    return r


def _morfo(m, radio, erosion):
    """Erosión (o dilatación) con un disco de `radio` píxeles, por desplazamientos."""
    r = m.copy()
    for dy in range(-radio, radio + 1):
        for dx in range(-radio, radio + 1):
            if dx * dx + dy * dy <= radio * radio:
                r = (r & _desplazar(m, dx, dy)) if erosion else (r | _desplazar(m, dx, dy))
    return r


def _etiquetar(m):
    """Componentes conexas (vecindad de 8) de la máscara: matriz de etiquetas 1..n y n."""
    h, w = m.shape
    et = np.zeros((h, w), np.int32)
    n = 0
    for y0, x0 in zip(*np.nonzero(m)):
        if et[y0, x0]:
            continue
        n += 1
        pila = [(y0, x0)]
        et[y0, x0] = n
        while pila:
            y, x = pila.pop()
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    yy, xx = y + dy, x + dx
                    if 0 <= yy < h and 0 <= xx < w and m[yy, xx] and not et[yy, xx]:
                        et[yy, xx] = n
                        pila.append((yy, xx))
    return et, n


def trozos_hoja(alfa, permitido, radio=2, pegar=6):
    """Una hoja COMPUESTA (la de la caoba: foliolos sobre un raquis) en piezas, cada una con su
    cuadrilátero de menor área (`cuadrilatero`): un foliolo por pieza y el raquis en otra. En una sola
    tarjeta casi el 70 % es hueco entre foliolos, y ninguna forma de cuatro vértices lo quita.

    Los foliolos son lo que sobrevive a abrir la máscara con un disco de `radio` px (el raquis y los
    peciolulos, de 1-2 px, desaparecen); lo opaco que queda a menos de `pegar` px de un foliolo es su
    peciolulo y va con él. De lo que queda, el raquis es el trozo que llega al peciolo (lo opaco más
    bajo); los otros trozos sueltos son puntas finas de foliolo que la apertura borró y van al foliolo
    más cercano: con ellas dentro, el cuadrilátero del raquis cubría casi la hoja entera. Devuelve
    (lista de polígonos (s, t), área total)."""
    m = alfa > 0.5
    abierta = _morfo(_morfo(m, radio, True), radio, False) & m
    et, n = _etiquetar(abierta)
    total = m.sum()
    grandes = [k for k in range(1, n + 1) if (et == k).sum() > 0.02 * total]
    # Cada píxel opaco suelto, al foliolo más cercano si está a menos de `pegar` px.
    lab = np.zeros_like(et)
    for i, k in enumerate(grandes):
        lab[et == k] = i + 1
    for _ in range(pegar):
        crece = lab.copy()
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                d = _desplazar(lab, dx, dy)
                crece = np.where((crece == 0) & (d > 0), d, crece)
        lab = np.where(m, crece, 0)
    resto = m & (lab == 0)
    et_r, n_r = _etiquetar(resto)
    ys, xs = np.nonzero(m)
    pie = et_r[ys.max(), xs[ys == ys.max()][len(xs[ys == ys.max()]) // 2]]
    raquis = (et_r == pie) & (pie > 0)
    sueltos = resto & ~raquis
    while sueltos.any():
        crece = lab.copy()
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                d = _desplazar(lab, dx, dy)
                crece = np.where((crece == 0) & (d > 0) & sueltos, d, crece)
        if (crece == lab).all():
            break
        lab = crece
        sueltos = sueltos & (lab == 0)
    piezas = [(lab == i + 1) for i in range(len(grandes))]
    if raquis.sum() > 0:
        piezas.append(raquis)
    formas, area = [], 0.0
    for pz in piezas:
        f, a = cuadrilatero(pz.astype(np.float32), permitido)
        formas.append(f)
        area += a
    return formas, area


def area_poligono(vs):
    return 0.5 * abs(sum(vs[i][0] * vs[(i + 1) % len(vs)][1] - vs[(i + 1) % len(vs)][0] * vs[i][1]
                         for i in range(len(vs))))


# ── Medidas de la imagen ─────────────────────────────────────────────────────────────────────────

def perfil(ruta, alto):
    """Copa medida en la imagen de impostor (ya recortada y con el pie abajo), a `alto` m.

    Devuelve el radio de la copa (la mitad del ancho que ocupan las hojas, en verde) en cada altura y
    las alturas donde empieza y acaba. Las hojas se reconocen por ser verdes; la madera, por no serlo."""
    p = leer(ruta)
    op = p[..., 3] > 0.5
    r, g, b = p[..., 0], p[..., 1], p[..., 2]
    verde = op & (g > r + 0.03) & (g > b)
    ys, xs = np.nonzero(op)
    top, bot = ys.min(), ys.max()
    pxm = (bot - top) / alto
    alturas = np.linspace(0.0, alto, 41)
    radios = []
    for hm in alturas:
        y = int(round(bot - hm * pxm))
        y0, y1 = max(top, y - 3), min(bot, y + 3) + 1
        xx = np.nonzero(verde[y0:y1].any(axis=0))[0]
        radios.append((xx.max() - xx.min()) / 2 / pxm if xx.size > 2 else 0.0)
    radios = np.array(radios)
    con = np.nonzero(radios > 0.15 * radios.max())[0]
    return {"alturas": alturas, "radios": radios, "desde": float(alturas[con[0]]),
            "hasta": float(alturas[con[-1]]), "pxm": pxm}


def radio_en(perf, h):
    return float(np.interp(h, perf["alturas"], perf["radios"]))


# ── Malla ────────────────────────────────────────────────────────────────────────────────────────

def unitario(v):
    v = np.asarray(v, np.float64)
    return v / max(np.linalg.norm(v), 1e-9)


class Malla:
    """Una malla en bmesh con UV y color `Col`, y lo que se sombrea redondo aparte."""

    def __init__(self, nombre, alto_atlas):
        self.nombre = nombre
        self.alto_atlas = alto_atlas
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")
        self.col = self.bm.loops.layers.float_color.new("Col")
        self.redondas = []
        self.encara = None

    def v_fila(self, y0, alto, v):
        """v del atlas (0 arriba) para la fila que empieza en `y0` px y mide `alto`."""
        return (y0 + v * alto) / self.alto_atlas

    def cara(self, vs, uvs, meneos, redonda=False, rgb=(1.0, 1.0, 1.0)):
        f = self.bm.faces.new(vs)
        for lp, u_, a in zip(f.loops, uvs, meneos):
            lp[self.uv].uv = (u_[0], 1.0 - u_[1])     # Blender guarda v de abajo arriba
            lp[self.col] = (rgb[0], rgb[1], rgb[2], a)
        if redonda:
            self.redondas.append(f)
        return f

    def tubo(self, puntos, radios, lados, fila, u_por_m, meneo, tapa=False):
        """Tubo de madera a lo largo de `puntos` (3D), con su radio en cada punto. La corteza: u a lo
        largo (repetida cada 1/u_por_m m), v alrededor dentro de `fila` = (y0, alto) del atlas.
        `meneo(z)` da el alfa de cada aro. Sin tapa al principio; con `tapa`, el final se cierra en una
        punta roma (media vez su radio más allá): donde de una rama salen otras en horquilla, su boca
        abierta asomaba entre ellas como un corte (el usuario, 14-11-2026). Devuelve los puntos, para
        poder colgar de ellos otras ramas."""
        puntos = [np.asarray(p, np.float64) for p in puntos]
        aros = []
        largo = 0.0
        prev_u = None
        for i, p in enumerate(puntos):
            if i > 0:
                largo += float(np.linalg.norm(p - puntos[i - 1]))
            t = puntos[min(i + 1, len(puntos) - 1)] - puntos[max(i - 1, 0)]
            t /= max(np.linalg.norm(t), 1e-6)
            # Marco que no gira de un aro al siguiente: se transporta el anterior.
            if prev_u is None:
                ref = np.array([0, 0, 1.0]) if abs(t[2]) < 0.9 else np.array([1.0, 0, 0])
                u = np.cross(t, ref)
            else:
                u = prev_u - t * np.dot(prev_u, t)
            u /= max(np.linalg.norm(u), 1e-6)
            prev_u = u
            w = np.cross(t, u)
            aro = [self.bm.verts.new(p + radios[i] * (u * math.cos(2 * math.pi * k / lados) +
                                                       w * math.sin(2 * math.pi * k / lados)))
                   for k in range(lados)]
            aros.append((largo * u_por_m, meneo(p[2]), aro))
        for i in range(len(aros) - 1):
            u0, m0, a0 = aros[i]
            u1, m1, a1 = aros[i + 1]
            for k in range(lados):
                k1 = (k + 1) % lados
                v0, v1 = self.v_fila(fila[0], fila[1], k / lados), self.v_fila(fila[0], fila[1], (k + 1) / lados)
                self.cara([a0[k], a0[k1], a1[k1], a1[k]], [(u0, v0), (u0, v1), (u1, v1), (u1, v0)],
                          [m0, m0, m1, m1], redonda=True)
        if tapa:
            u1, m1, a1 = aros[-1]
            t = puntos[-1] - puntos[-2]
            t /= max(np.linalg.norm(t), 1e-6)
            punta = self.bm.verts.new(puntos[-1] + t * radios[-1] * 0.5)
            up = u1 + radios[-1] * 0.5 * u_por_m
            for k in range(lados):
                k1 = (k + 1) % lados
                v0, v1 = self.v_fila(fila[0], fila[1], k / lados), self.v_fila(fila[0], fila[1], (k + 1) / lados)
                self.cara([a1[k], a1[k1], punta], [(u1, v0), (u1, v1), (up, (v0 + v1) / 2)], [m1, m1, m1],
                          redonda=True)
        return puntos

    def tarjeta(self, centro, normal, arriba, ancho, alto, rect, meneo, rgb=(1.0, 1.0, 1.0), forma=None, formas=None,
                encara=False):
        """Plano de hojas de `ancho` × `alto` m en `centro`, de cara a `normal`, con su lado de arriba
        hacia `arriba`. `rect` = (u0, v0, u1, v1) del atlas (v 0 arriba). `forma` = el polígono (s, t) de
        `contorno()` sobre ese rectángulo; sin ella, el rectángulo entero. `formas`, varios polígonos en el
        mismo plano (las piezas de una hoja compuesta, `trozos_hoja`): una cara cada uno."""
        if formas is not None:
            for f in formas:
                self.tarjeta(centro, normal, arriba, ancho, alto, rect, meneo, rgb, forma=f, encara=encara)
            return
        n = np.asarray(normal, np.float64)
        n /= np.linalg.norm(n)
        up = np.asarray(arriba, np.float64)
        up = up - n * np.dot(up, n)
        up /= max(np.linalg.norm(up), 1e-6)
        der = np.cross(up, n)
        c = np.asarray(centro, np.float64)
        u0, v0, u1, v1 = rect
        if forma is None:
            forma = [(0.0, 1.0), (1.0, 1.0), (1.0, 0.0), (0.0, 0.0)]
        else:
            # En pantalla t crece hacia abajo; en el plano, `up` hacia arriba: el giro se invierte.
            forma = forma[::-1]
        vs = [self.bm.verts.new(c + der * ancho * (s_ - 0.5) + up * alto * (0.5 - t_)) for s_, t_ in forma]
        uvs = [(u0 + s_ * (u1 - u0), v0 + t_ * (v1 - v0)) for s_, t_ in forma]
        ms = [meneo(float(v.co.z)) for v in vs]
        f = self.cara(vs, uvs, ms, rgb=rgb)
        if encara:
            self.desplazamiento(f, c)

    def desplazamiento(self, f, centro):
        """Para que `vegetacion.gdshader` gire la tarjeta hacia la cámara (`encarar`): en la capa UV
        `Encara` (UV2 en Godot), cuánto se aparta cada vértice del centro de su tarjeta, en metros, sobre
        una base que sale SOLO de la normal de la cara (lado = Z × normal, arriba = normal × lado). Así el
        sombreador rehace el centro desde cualquier vértice sin más datos. Con la normal de la cara tal como
        se exporta (puede ser la contraria a la pedida: el lado cambia de signo con ella y queda bien)."""
        if self.encara is None:
            self.encara = self.bm.loops.layers.uv.new("Encara")
        f.normal_update()
        n = np.array(f.normal, np.float64)
        lado = np.cross([0.0, 0.0, 1.0], n)
        lado = lado / np.linalg.norm(lado) if np.linalg.norm(lado) > 0.01 else np.array([1.0, 0.0, 0.0])
        arriba = np.cross(n, lado)
        for lp in f.loops:
            d = np.array(lp.vert.co, np.float64) - centro
            # El exportador guarda v como 1 − v (ver `cara`): así en Godot UV2.y es el desplazamiento.
            lp[self.encara].uv = (float(np.dot(d, lado)), 1.0 - float(np.dot(d, arriba)))

    def cerrar(self):
        for f in self.redondas:
            f.smooth = True
        bmesh.ops.triangulate(self.bm, faces=self.bm.faces[:])
        me = bpy.data.meshes.new(self.nombre)
        self.bm.to_mesh(me)
        self.bm.free()
        return me


def exportar(me, img, glb, blend):
    """La malla a `.glb` (con tangentes, para el mapa de normales) y un `.blend` para retocarla."""
    for d in (glb, blend):
        os.makedirs(os.path.dirname(d), exist_ok=True)
    for o in list(bpy.context.scene.objects):
        bpy.data.objects.remove(o)
    ob = bpy.data.objects.new(me.name, me)
    bpy.context.scene.collection.objects.link(ob)
    # Material solo para verla en Blender: en el juego manda `vegetacion.gdshader`.
    mat = bpy.data.materials.new(me.name)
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
        filepath=glb, export_format="GLB", use_selection=True,
        export_normals=True, export_tangents=True, export_texcoords=True,
        export_vertex_color="NAME", export_vertex_color_name="Col",
        export_all_vertex_colors=False, export_attributes=False,
        export_image_format="NONE", export_yup=True)
    bpy.ops.wm.save_as_mainfile(filepath=blend, copy=True)
    zs = [v.co.z for v in me.vertices]
    xs = [v.co.x for v in me.vertices]
    ys = [v.co.y for v in me.vertices]
    print("%s: %d triangulos, alto %.2f m, ancho %.2f m, %s" % (
        me.name, len(me.polygons), max(zs) - min(zs), max(max(xs) - min(xs), max(ys) - min(ys)), glb))


# ── Hojas secas que cuelgan (plátano, caña) ──────────────────────────────────────────────────────

def textura_seca(hoja, w, h, rng, claro, oscuro, desgarros=0):
    """Fila de hoja seca a partir de la hoja verde `hoja` (RGBA, pie a la izquierda y punta a la derecha),
    estirada a `w` × `h`: el contorno de la verde, recoloreado del `oscuro` al `claro` por su luminancia y
    con manchas, el borde roto y oscuro, nervios laterales finos y, si `desgarros`, cortes de través desde el
    borde (la hoja del plátano se rasga entre sus nervios). Devuelve (rgba, normales, medio): `medio` es el
    medio ancho de la hoja en 80 columnas, para el ancho de la tira."""
    a = encajar(hoja, w, h)
    alfa = (a[..., 3] > 0.5).astype(np.float32)
    lum = a[..., :3].mean(axis=2)
    lm = float(lum[alfa > 0].mean()) if (alfa > 0).any() else 0.5
    u = np.linspace(0.0, 1.0, w, dtype=np.float32)[None, :]
    v = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None]
    man = np.zeros((h, w), np.float32)
    for _ in range(5):
        man += np.sin(2 * np.pi * (rng.uniform(1, 6) * u + rng.uniform(-1.5, 1.5) * v) + rng.uniform(0, 6.3)) / 5
    k = np.clip(0.55 + 1.3 * (lum / lm - 1.0) + 0.45 * man, 0, 1)[..., None]
    rgb = np.asarray(oscuro, np.float32) * (1 - k) + np.asarray(claro, np.float32) * k
    rgb *= (1.0 + 0.06 * np.sin(2 * np.pi * (u * 110.0 + 2.0 * np.abs(v - 0.5))))[..., None]
    # Medio ancho por columna y borde roto.
    op = alfa > 0.5
    medio_col = np.array([np.abs(np.nonzero(op[:, c])[0] / (h - 1) - 0.5).max() if op[:, c].any() else 0.0
                          for c in range(w)], np.float32)[None, :]
    dv = np.abs(v - 0.5)
    roto = 0.86 + 0.07 * np.sin(u * 2 * np.pi * 37.0) + 0.05 * np.sin(u * 2 * np.pi * 91.0 + 1.0)
    alfa *= (dv < medio_col * roto).astype(np.float32)
    borde = np.clip(1.0 - (medio_col * roto - dv) / 0.025, 0, 1)
    rgb *= (1.0 - 0.35 * borde)[..., None]
    for _ in range(desgarros):
        uc = rng.uniform(0.12, 0.97)
        lado = rng.choice((-1.0, 1.0))
        hondo = rng.uniform(0.35, 0.95)
        ancho = rng.uniform(1.5, 4.0) / w
        uu = uc + 0.08 * np.abs(v - 0.5)            # los nervios laterales van algo hacia la punta
        corte = (np.abs(u - uu) < ancho) & (lado * (v - 0.5) > (1.0 - hondo) * medio_col)
        alfa[corte] = 0.0
    rgba = np.concatenate([np.clip(rgb, 0, 1), alfa[..., None]], axis=2)
    # Arrugas: alto con las manchas y pliegues de través; normales de él.
    alto = 0.6 * man + 0.25 * np.sin(2 * np.pi * (u * 23.0 + 3.0 * v)) + 0.15 * np.sin(2 * np.pi * u * 110.0)
    gy = (np.roll(alto, -1, axis=0) - np.roll(alto, 1, axis=0)) * 0.5 * h / 40.0
    gx = (np.roll(alto, -1, axis=1) - np.roll(alto, 1, axis=1)) * 0.5 * w / 160.0
    nor = np.stack([-gx, gy, np.ones_like(alto)], axis=2)
    nor /= np.linalg.norm(nor, axis=2, keepdims=True)
    cols = np.linspace(0, w - 1, 80).astype(int)
    medio = np.array([np.abs(np.nonzero(rgba[:, c, 3] > 0.5)[0] - h / 2).max() / (h / 2)
                      if (rgba[:, c, 3] > 0.5).any() else 0.0 for c in cols])
    return rellenar(rgba), nor * 0.5 + 0.5, medio


def ancho_tira(medio, t, tramos):
    """Medio ancho de la tarjeta en `t` (0 pie, 1 punta): lo que ocupa la hoja en los tramos vecinos."""
    n = medio.size
    a = int(max(0, (t - 1.0 / tramos) * n))
    b = int(min(n, (t + 1.0 / tramos) * n) + 1)
    return min(1.0, float(medio[a:b].max()) + 0.04)


def colgante(p0, sale, largo, ancho, tramos, medio, eje, rng, margen=0.03, pliegue=0.35):
    """Filas de una hoja seca que nace en `p0` (sobre el tallo), sale un poco hacia `sale` y cuelga pegada
    a él, doblada en V (el nervio hacia fuera, los bordes hacia el tallo), retorcida y con arrugas.
    `eje(z)` -> (punto del eje del tallo a esa altura, radio): ningún punto se mete en el tallo.
    Devuelve [(t, w, [borde, nervio, borde])]."""
    sale = unitario(sale)
    arriba = np.array([0.0, 0.0, 1.0])
    peciolo = min(0.12, largo * 0.15)
    resto = (largo - peciolo) / max(1, tramos - 1)
    giro = rng.uniform(-0.7, 0.7)
    e_pie = math.radians(rng.uniform(-25, -5))      # el peciolo sale algo hacia abajo: lo más alto es el pie
    filas = []
    p = np.asarray(p0, np.float64).copy()
    d = sale
    for i in range(tramos + 1):
        t = i / tramos
        if i > 0:
            if i == 1:
                e = e_pie
                paso = peciolo
            else:
                e = math.radians(-55 - 30 * (i - 1) / max(1, tramos - 1) + rng.uniform(-6, 6))
                paso = resto
            d = unitario(sale * math.cos(e) + arriba * math.sin(e))
            p = p + d * paso
            c, r = eje(p[2])
            h_ = p - c
            h_[2] = 0.0
            if np.linalg.norm(h_) < r + margen:
                p = c + unitario(h_ if np.linalg.norm(h_) > 1e-6 else sale) * (r + margen) + arriba * (p[2] - c[2])
        g = giro * t
        lado = unitario(np.cross(arriba, sale) * math.cos(g) + sale * math.sin(g))
        n = unitario(np.cross(d, lado))
        if np.dot(n, sale - arriba * 0.5) < 0:     # colgando, hacia fuera; en el peciolo, hacia abajo
            n = -n
        w = ancho_tira(medio, t, tramos)
        # En el pie la hoja es el peciolo, estrecho y pegado al tallo; se abre en el primer tramo.
        hw = ancho * 0.5 * w * (0.25 if i == 0 else 0.75 if i == 1 else 1.0)
        arruga = (0.25 if i % 2 else -0.15) * hw if 0 < i < tramos else 0.0
        nervio = p + n * (pliegue * hw + arruga)
        filas.append((t, w, [p + lado * hw, nervio, p - lado * hw]))
    return filas
