"""Retopología de un casco por cuadernas, como se traza a mano.

En vez de quitar triángulos a la alta (decimar, MMG), se corta por secciones transversales, se
simplifica cada perfil a pocos puntos obligando a pasar por las líneas guía (regala, cintón,
quilla) y se unen los puntos de una cuaderna con los de la siguiente. Ver
`claude-skills/blender-godot-rigging/protocolos/retopo-por-pieza.md`.

Todo en numpy sobre la malla evaluada en coordenadas de mundo; no toca la alta.
"""

import bpy
import numpy as np


def triangulos(ob):
    """Vértices en mundo (V,3) y triángulos (T,3) de la malla evaluada."""
    dg = bpy.context.evaluated_depsgraph_get()
    ev = ob.evaluated_get(dg)
    me = ev.to_mesh()
    me.calc_loop_triangles()
    co = np.empty(len(me.vertices) * 3, np.float64)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    M = np.array(ob.matrix_world)
    co = co @ M[:3, :3].T + M[:3, 3]
    tri = np.empty(len(me.loop_triangles) * 3, np.int64)
    me.loop_triangles.foreach_get("vertices", tri)
    ev.to_mesh_clear()
    return co, tri.reshape(-1, 3)


def seccion(co, tri, x0, eje=0):
    """Corta la malla por el plano `eje = x0`. Devuelve una lista de polilíneas (N,3).

    Cada punto del corte está sobre una arista de la malla; dos segmentos se encadenan cuando
    comparten esa arista, así que con la malla soldada las cadenas salen exactas, sin redondeos.
    """
    s = co[:, eje] - x0
    st = s[tri]
    cruza = (st.min(1) < 0) & (st.max(1) > 0)
    t = tri[cruza]
    st = st[cruza]
    segs = []        # por triángulo: dos (clave de arista, punto)
    for a, b in ((0, 1), (1, 2), (2, 0)):
        va, vb = t[:, a], t[:, b]
        sa, sb = st[:, a], st[:, b]
        m = (sa < 0) != (sb < 0)
        segs.append((m, np.minimum(va, vb), np.maximum(va, vb), va, vb, sa, sb))
    # cada triángulo que cruza tiene exactamente dos aristas cortadas
    claves = np.zeros((len(t), 2, 2), np.int64)
    puntos = np.zeros((len(t), 2, 3))
    k = np.zeros(len(t), np.int64)
    for m, lo, hi, va, vb, sa, sb in segs:
        idx = np.nonzero(m & (k < 2))[0]
        f = sa[idx] / (sa[idx] - sb[idx])
        p = co[va[idx]] + (co[vb[idx]] - co[va[idx]]) * f[:, None]
        claves[idx, k[idx]] = np.c_[lo[idx], hi[idx]]
        puntos[idx, k[idx]] = p
        k[idx] += 1
    ok = k == 2
    claves, puntos = claves[ok], puntos[ok]
    n = len(claves)
    clave_id = {}
    nodos = np.zeros((n, 2), np.int64)
    pos = []
    for i in range(n):
        for j in range(2):
            c = (int(claves[i, j, 0]), int(claves[i, j, 1]))
            if c not in clave_id:
                clave_id[c] = len(pos)
                pos.append(puntos[i, j])
            nodos[i, j] = clave_id[c]
    pos = np.array(pos)
    vecinos = [[] for _ in range(len(pos))]
    for i, (a, b) in enumerate(nodos):
        vecinos[a].append(b)
        vecinos[b].append(a)
    visto = np.zeros(len(pos), bool)
    cadenas = []
    # primero las abiertas (desde un extremo), después los lazos
    inicios = [i for i in range(len(pos)) if len(vecinos[i]) == 1] + list(range(len(pos)))
    for i0 in inicios:
        if visto[i0]:
            continue
        cad = [i0]
        visto[i0] = True
        prev, cur = -1, i0
        while True:
            sig = [v for v in vecinos[cur] if v != prev and not visto[v]]
            if not sig:
                break
            prev, cur = cur, sig[0]
            visto[cur] = True
            cad.append(cur)
        if len(cad) > 1:
            cadenas.append(pos[cad])
    cadenas.sort(key=lambda c: -largo(c))
    return cadenas


def largo(p):
    return float(np.linalg.norm(np.diff(p, axis=0), axis=1).sum())


def douglas_peucker(p, tol, fijos=()):
    """Índices de `p` que quedan al simplificar a `tol`, conservando siempre los `fijos`."""
    fijos = sorted(set([0, len(p) - 1]) | set(fijos))
    quedan = set(fijos)

    def tramo(i, j):
        if j <= i + 1:
            return
        a, b = p[i], p[j]
        ab = b - a
        L = np.dot(ab, ab)
        q = p[i + 1:j]
        if L < 1e-12:
            d = np.linalg.norm(q - a, axis=1)
        else:
            u = np.clip(((q - a) @ ab) / L, 0, 1)
            d = np.linalg.norm(q - (a + u[:, None] * ab), axis=1)
        k = int(np.argmax(d))
        if d[k] > tol:
            m = i + 1 + k
            quedan.add(m)
            tramo(i, m)
            tramo(m, j)

    for i, j in zip(fijos[:-1], fijos[1:]):
        tramo(i, j)
    return sorted(quedan)


def esquinas(p, angulo=35.0, ventana=0.015):
    """Índices de los quiebres del perfil: giro mayor que `angulo` medido a ±`ventana` m."""
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
    out = []
    for i in range(1, len(p) - 1):
        a = np.searchsorted(s, s[i] - ventana)
        b = np.searchsorted(s, s[i] + ventana)
        a, b = max(a, 0), min(b, len(p) - 1)
        if a == i or b == i:
            continue
        u = p[i] - p[a]
        v = p[b] - p[i]
        c = np.dot(u, v) / (np.linalg.norm(u) * np.linalg.norm(v) + 1e-12)
        g = np.degrees(np.arccos(np.clip(c, -1, 1)))
        if g > angulo:
            out.append((i, g))
    # quedarse con el máximo local de cada racimo
    picos = []
    for i, g in out:
        if picos and s[i] - s[picos[-1][0]] < ventana:
            if g > picos[-1][1]:
                picos[-1] = (i, g)
        else:
            picos.append((i, g))
    return [i for i, _ in picos]


# --- dibujo de comprobación ----------------------------------------------------------------


def dibujar(ruta, trazos, puntos=(), res=1400, margen=0.05):
    """PNG con polilíneas 2D (lista de (N,2), color) y puntos ((N,2), color). Ejes iguales."""
    todo = np.vstack([t for t, _ in trazos] + [p for p, _ in puntos if len(p)])
    lo, hi = todo.min(0), todo.max(0)
    ext = (hi - lo).max() * (1 + 2 * margen)
    c = (lo + hi) / 2
    w = res
    h = int(res * (hi - lo)[1] / (hi - lo).max() * 1.0) + int(res * 2 * margen)
    h = max(h, 200)
    img = np.ones((h, w, 4), np.float32)

    def px(p):
        q = (p - c) / ext
        return np.c_[(q[:, 0] + 0.5) * w, h / 2 + q[:, 1] * w]

    def linea(a, b, col):
        n = int(max(abs(b - a).max(), 1)) * 2
        for f in np.linspace(0, 1, n):
            x, y = (a + (b - a) * f).astype(int)
            if 0 <= x < w and 0 <= y < h:
                img[y, x, :3] = col

    for t, col in trazos:
        q = px(t)
        for a, b in zip(q[:-1], q[1:]):
            linea(a, b, col)
    for p, col in puntos:
        for x, y in px(p).astype(int):
            img[max(y - 3, 0):y + 4, max(x - 3, 0):x + 4, :3] = col
    im = bpy.data.images.new("_dibujo", w, h, alpha=True)
    im.pixels.foreach_set(img.ravel())
    im.filepath_raw = ruta
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)


def seguir_lineas(esquinas, paso, tol=0.03, hueco=2, largo_min=1.0):
    """Une las esquinas de cuadernas vecinas en líneas longitudinales.

    `esquinas`: filas (x, s, y, z) con s el arco desde la quilla. Una esquina continúa la línea
    cuyo punto PREVISTO (extrapolando sus dos últimos en y, z) está a menos de `tol` m y a no más
    de `hueco` cuadernas. Por arco no vale: el arco crece con la manga y las líneas se cortan.
    Se quedan las de al menos `largo_min` m de eslora: el ruido del escaneo y los solapes sueltos
    del tingladillo no aguantan tanto seguidos.
    """
    F = esquinas[np.argsort(esquinas[:, 0], kind="stable")]
    lineas = []
    for x in np.unique(F[:, 0]):
        filas = F[F[:, 0] == x]
        vivas = [L for L in lineas if x - L[-1][0] <= paso * (hueco + 0.5)]
        pares = []
        for li, L in enumerate(vivas):
            p = L[-1][2:4]
            if len(L) > 1 and L[-1][0] > L[-2][0]:
                v = (L[-1][2:4] - L[-2][2:4]) / (L[-1][0] - L[-2][0])
                p = p + v * (x - L[-1][0])
            for fi, f in enumerate(filas):
                d = float(np.linalg.norm(f[2:4] - p))
                if d < tol:
                    pares.append((d, li, fi))
        pares.sort()
        tomadas, usadas = set(), set()
        for d, li, fi in pares:
            if li in tomadas or fi in usadas:
                continue
            vivas[li].append(filas[fi])
            tomadas.add(li)
            usadas.add(fi)
        for fi, f in enumerate(filas):
            if fi not in usadas:
                lineas.append([f])
    out = [np.array(L) for L in lineas if L[-1][0] - L[0][0] >= largo_min]
    out.sort(key=lambda L: float(np.median(L[:, 1])))
    return out


# --- líneas de quiebre por curvatura (crestas y valles) --------------------------------------
#
# Es el criterio de Ohtake et al. (2004): una línea de quiebre pasa donde la curvatura principal
# es máxima en la dirección en la que la superficie más curva. En un casco esa dirección es la de
# la cuaderna, así que basta medirla en cada sección: el giro de la tangente en una ventana
# (curvatura integrada, que ya suaviza el ruido del escaneo), quedarse con los máximos locales
# (supresión de no-máximos) y exigir continuidad entre cuadernas con dos umbrales (histéresis,
# como en Canny): un punto débil vale si continúa una línea que en algún sitio es fuerte.


def giro_perfil(p, paso=0.001, ventana=0.006):
    """Remuestrea la polilínea 3D `p` (plano x constante) cada `paso` y devuelve
    (s, puntos, giro): giro con signo, en grados, de la tangente entre s-ventana y s+ventana."""
    s0 = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
    s = np.arange(0, s0[-1], paso)
    q = np.c_[[np.interp(s, s0, p[:, k]) for k in range(3)]].T
    d = np.diff(q[:, 1:3], axis=0)
    fi = np.unwrap(np.arctan2(d[:, 1], d[:, 0]))
    fi = np.r_[fi, fi[-1:]]
    k = max(int(round(ventana / paso)), 1)
    g = np.zeros(len(s))
    g[k:-k] = np.degrees(fi[2 * k:] - fi[:-2 * k])
    return s, q, g


def maximos(g, umbral, separacion):
    """Índices de máximos locales de |g| por encima de `umbral`, separados `separacion` muestras."""
    a = np.abs(g)
    c = np.nonzero((a > umbral) & (a >= np.roll(a, 1)) & (a >= np.roll(a, -1)))[0]
    out = []
    for i in c[np.argsort(-a[c])]:
        if all(abs(i - j) >= separacion for j in out):
            out.append(i)
    return sorted(out)


def lineas_por_curvatura(perfiles, paso_x, alto=25.0, bajo=8.0, tol=0.012, hueco=2,
                         largo_min=1.0, ventana=0.006):
    """`perfiles`: {x: polilínea (N,3)} de media banda. Devuelve líneas [(N,5): x, s, y, z, giro]
    con signo del giro medio (cresta > 0, valle < 0)."""
    filas = []
    for x, p in sorted(perfiles.items()):
        s, q, g = giro_perfil(p, ventana=ventana)
        for i in maximos(g, bajo, int(2 * ventana / 0.001)):
            filas.append((x, s[i], q[i, 1], q[i, 2], g[i]))
    F = np.array(filas)
    lineas = []
    for x in np.unique(F[:, 0]):
        fx = F[F[:, 0] == x]
        vivas = [L for L in lineas if x - L[-1][0] <= paso_x * (hueco + 0.5)]
        pares = []
        for li, L in enumerate(vivas):
            p = L[-1][2:4]
            if len(L) > 1 and L[-1][0] > L[-2][0]:
                v = (L[-1][2:4] - L[-2][2:4]) / (L[-1][0] - L[-2][0])
                p = p + v * (x - L[-1][0])
            for fi, f in enumerate(fx):
                if np.sign(f[4]) != np.sign(L[-1][4]):
                    continue
                d = float(np.linalg.norm(f[2:4] - p))
                if d < tol:
                    pares.append((d, li, fi))
        pares.sort()
        tomadas, usadas = set(), set()
        for d, li, fi in pares:
            if li in tomadas or fi in usadas:
                continue
            vivas[li].append(fx[fi])
            tomadas.add(li)
            usadas.add(fi)
        for fi, f in enumerate(fx):
            if fi not in usadas:
                lineas.append([f])
    out = []
    for L in lineas:
        L = np.array(L)
        if L[-1, 0] - L[0, 0] >= largo_min and np.abs(L[:, 4]).max() >= alto:
            out.append(L)
    out.sort(key=lambda L: float(np.median(L[:, 1])))
    return F, out


def _gauss1d(a, sigma, eje):
    if sigma <= 0:
        return a
    r = int(3 * sigma)
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    k /= k.sum()
    a = np.moveaxis(a, eje, -1)
    pad = np.pad(a, [(0, 0)] * (a.ndim - 1) + [(r, r)], mode="edge")
    out = np.zeros_like(a)
    for i, w in enumerate(k):
        out += w * pad[..., i:i + a.shape[-1]]
    return np.moveaxis(out, -1, eje)


def mapa_de_giro(perfiles, paso=0.001, ventana=0.006):
    """Imagen G[cuaderna, s] del giro de la tangente (grados) y los puntos 3D de cada celda.

    Filas = cuadernas ordenadas por x; columnas = arco desde la quilla cada `paso`. Las celdas
    más allá del final de un perfil quedan a NaN.
    """
    xs = sorted(perfiles)
    res = [giro_perfil(perfiles[x], paso, ventana) for x in xs]
    n = max(len(s) for s, _, _ in res)
    G = np.full((len(xs), n), np.nan)
    P = np.full((len(xs), n, 3), np.nan)
    for i, (s, q, g) in enumerate(res):
        G[i, :len(s)] = g
        P[i, :len(s)] = q
        P[i, :len(s), 0] = xs[i]
    # Una cuaderna que no arranca en la quilla (la alta tiene un agujero justo ahí) tiene el
    # arco desplazado y deja un pico en todas las líneas: se sustituye por la vecina buena.
    ini = np.array([perfiles[x][0] for x in xs])
    zref = np.array([np.median(ini[max(0, i - 6):i + 7, 2]) for i in range(len(xs))])
    mala = (ini[:, 1] > 0.02) | (np.abs(ini[:, 2] - zref) > 0.03)
    buenas = np.nonzero(~mala)[0]
    for i in np.nonzero(mala)[0]:
        j = buenas[np.argmin(np.abs(buenas - i))]
        G[i] = G[j]
        P[i] = P[j]
    return np.array(xs), G, P, mala


def canny_casco(G, sigma_x=2.0, sigma_s=1.5, alto=20.0, bajo=7.0, salto=10):
    """Crestas (+1) y valles (-1) del mapa de giro: suavizado anisótropo (mucho a lo largo del
    casco, poco a lo largo de la cuaderna), máximo local en s y histéresis.

    `salto`: cuántas columnas (mm de arco) puede desplazarse una línea de una cuaderna a la
    siguiente. En la proa las tracas suben rápido y a ±2 se partían en trozos de un metro; dos
    líneas del mismo signo nunca están tan cerca (cresta y valle de una traca tienen signo
    distinto)."""
    g = np.nan_to_num(G)
    g = _gauss1d(_gauss1d(g, sigma_x, 0), sigma_s, 1)
    a = np.abs(g)
    nms = (a >= np.roll(a, 1, 1)) & (a >= np.roll(a, -1, 1)) & (a > bajo)
    nms[:, 0] = nms[:, -1] = False
    signo = np.sign(g).astype(np.int8)
    # histéresis: componentes 8-conexas de los máximos (del mismo signo) que tocan un fuerte
    idx = -np.ones(a.shape, np.int64)
    pts = np.argwhere(nms)
    idx[pts[:, 0], pts[:, 1]] = np.arange(len(pts))
    lab = np.arange(len(pts))
    pares = []
    for di in (0, 1):
        for dj in range(-salto, salto + 1):
            if di == 0 and dj <= 0:
                continue
            i2, j2 = pts[:, 0] + di, pts[:, 1] + dj
            ok = (i2 < a.shape[0]) & (j2 >= 0) & (j2 < a.shape[1])
            o = idx[i2[ok], j2[ok]]
            src = np.nonzero(ok)[0]
            m = (o >= 0)
            src, o = src[m], o[m]
            m = signo[pts[src, 0], pts[src, 1]] == signo[pts[o, 0], pts[o, 1]]
            pares.append(np.c_[src[m], o[m]])
    pr = np.vstack(pares)
    for _ in range(5000):
        mn = np.minimum(lab[pr[:, 0]], lab[pr[:, 1]])
        nl = lab.copy()
        np.minimum.at(nl, pr[:, 0], mn)
        np.minimum.at(nl, pr[:, 1], mn)
        nl = nl[nl]
        if np.array_equal(nl, lab):
            break
        lab = nl
    fuerte = a[pts[:, 0], pts[:, 1]] > alto
    buenas = np.unique(lab[fuerte])
    quedan = np.isin(lab, buenas)
    return pts[quedan], lab[quedan], g


def trazar_lineas(pts, lab, xs, P, g, largo_min=1.0, salto_max=0.03):
    """Una polilínea 3D por componente: para cada cuaderna, el punto de más giro."""
    out = []
    for k in np.unique(lab):
        q = pts[lab == k]
        filas = []
        previo = None
        for i in np.unique(q[:, 0]):
            js = q[q[:, 0] == i, 1]
            # el más cercano al de la cuaderna anterior: si no, en un tope de tablón (junta
            # vertical) la línea salta al punto más fuerte del tope y deja un pico
            if previo is None:
                j = js[np.argmax(np.abs(g[i, js]))]
            else:
                j = js[np.argmin(np.abs(js - previo))]
            previo = j
            filas.append((*P[i, j], j, g[i, j]))
        L = np.array(filas)
        # fuera los puntos que saltan más de `salto_max` respecto al anterior que se quedó
        keep = [0]
        for i in range(1, len(L)):
            if np.linalg.norm(L[i, 1:3] - L[keep[-1], 1:3]) < salto_max:
                keep.append(i)
        L = L[keep]
        if L[-1, 0] - L[0, 0] >= largo_min:
            out.append(L)
    out.sort(key=lambda L: float(np.median(L[:, 3])))
    return out
