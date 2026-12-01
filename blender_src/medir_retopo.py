"""Mide una baja contra su alta y dice si se acepta: la prueba de cada retopología.

POR QUÉ  Hasta ahora cada pieza se daba por buena a ojo, o con UNA cifra (la desviación media),
y así pasaron tres defectos que se veían: el contorno en escalera del un-subdivide tenía la
MISMA media que un remallado limpio, un canto vivo caído en mitad de un triángulo no cambia la
distancia de superficie, y una baja que se come media pieza da cero midiendo solo desde la
baja. Cada medida de aquí ve uno de ellos:

- `desviacion`  distancia en las DOS direcciones, con p95/p99/máximo y no solo la media.
- `cantos`      distancia de las líneas de quiebre de la alta a la arista más cercana de la baja.
- `silueta`     píxeles distintos en tres vistas ortográficas; la escalera solo se ve aquí.
- `topologia`   triángulos, bordes abiertos, aristas no-manifold, piezas sueltas, degenerados.
- `uv`          uniformidad p99/p01 de la densidad de téxel y téxeles/mm a la resolución dada.

`informe()` las junta con los umbrales del tipo de pieza (ver UMBRALES) y devuelve
`aprobada` más la lista de lo que falla. Los umbrales de distancia salen de la regla del
píxel: a 1080p con 50 mm, un metro a d metros ocupa ~2 667/d px, así que 1 px a la distancia
más corta a la que se verá la pieza es d/2,667 mm.

Uso desde el MCP o en segundo plano:

    import medir_retopo as mr
    mr.informe(bpy.data.objects["casco_alta"], bpy.data.objects["casco"], tipo="casco",
               presupuesto=6000, vista_min=3.0)

Pruebas: blender_src/pruebas/test_medir_retopo.py.
"""

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

PX_POR_METRO_A_1M = 2667.0

# Por tipo de pieza. Distancias en PÍXELES a `vista_min`; el resto, adimensional.
#   p95_ida      de la baja a la alta (la baja no se sale)
#   p95_vuelta   de la alta a la baja (la baja no se come nada)
#   cantos_p95   del quiebre de la alta a la arista más cercana de la baja
#   silueta      fracción de píxeles distintos en la peor de las tres vistas
#   uv           uniformidad p99/p01; por debajo de 2 no se ve
#   degenerados  fracción de triángulos con q < 0,3
UMBRALES = {
    "casco":       dict(p95_ida=2, p95_vuelta=2, cantos_p95=3, silueta=0.010, uv=2.0, degenerados=0.30),
    "revolucion":  dict(p95_ida=1, p95_vuelta=1, cantos_p95=2, silueta=0.010, uv=2.0, degenerados=0.30),
    "plana":       dict(p95_ida=1, p95_vuelta=1, cantos_p95=2, silueta=0.005, uv=1.5, degenerados=0.30),
    "carpinteria": dict(p95_ida=2, p95_vuelta=2, cantos_p95=2, silueta=0.010, uv=2.0, degenerados=0.30),
    "forma_libre": dict(p95_ida=2, p95_vuelta=3, cantos_p95=4, silueta=0.015, uv=2.5, degenerados=0.30),
}


# --- lectura de la malla ----------------------------------------------------------------


def _malla(ob):
    """Vértices en mundo y triángulos de la malla EVALUADA (con modificadores)."""
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    ev = ob.evaluated_get(dg)
    me = ev.to_mesh()
    me.calc_loop_triangles()
    co = np.empty(len(me.vertices) * 3, np.float64)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    m = np.array(ob.matrix_world)
    co = co @ m[:3, :3].T + m[:3, 3]
    tri = np.empty(len(me.loop_triangles) * 3, np.int32)
    me.loop_triangles.foreach_get("vertices", tri)
    ev.to_mesh_clear()
    return co, tri.reshape(-1, 3)


def _bvh(co, tri):
    return BVHTree.FromPolygons(co.tolist(), tri.tolist())


def _muestras(co, tri, n, semilla=0):
    """n puntos repartidos por ÁREA sobre la superficie (no por vértice: un escaneo
    concentra vértices donde hay ruido, y muestrear por vértice pesaría el ruido)."""
    a, b, c = co[tri[:, 0]], co[tri[:, 1]], co[tri[:, 2]]
    area = 0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1)
    rng = np.random.default_rng(semilla)
    k = rng.choice(len(tri), size=n, p=area / area.sum())
    r1 = np.sqrt(rng.random(n))[:, None]
    r2 = rng.random(n)[:, None]
    return (1 - r1) * a[k] + r1 * (1 - r2) * b[k] + r1 * r2 * c[k]


def _estadistica_mm(d):
    d = np.asarray(d) * 1000.0
    return dict(media=float(d.mean()), p95=float(np.percentile(d, 95)),
                p99=float(np.percentile(d, 99)), max=float(d.max()))


# --- medidas ----------------------------------------------------------------------------


def _direcciones(k):
    """k direcciones repartidas por igual sobre la esfera (espiral de Fibonacci)."""
    i = np.arange(k) + 0.5
    z = 1.0 - 2.0 * i / k
    r = np.sqrt(1.0 - z * z)
    phi = np.pi * (1.0 + 5 ** 0.5) * i
    return [Vector((float(r[j] * np.cos(phi[j])), float(r[j] * np.sin(phi[j])), float(z[j])))
            for j in range(k)]


def _visibles(puntos, arboles, k=32, separacion=0.002):
    """True donde el punto se ve desde fuera: alguno de k rayos en TODAS las direcciones
    escapa sin chocar con nada. Por toda la esfera y no por el hemisferio de la normal a
    propósito: las mallas de Meshy traen caras volteadas, y así la orientación no importa.
    Un rayo que sale hacia dentro de la superficie choca con el otro lado y no escapa.
    Límite: eso exige grosor. Una lámina sin grosor se ve siempre por las dos caras, porque
    el rayo que la cruza arranca ya al otro lado (medido: un cuenco sin grosor y tapado daba
    un 2 % oculto; con 5 cm de grosor, lo esperado)."""
    dirs = _direcciones(k)
    vis = np.zeros(len(puntos), bool)
    for i, p in enumerate(puntos):
        p = Vector(p)
        for d in dirs:
            o = p + d * separacion
            if all(t.ray_cast(o, d)[0] is None for t in arboles):
                vis[i] = True
                break
    return vis


def desviacion(alta, baja, n=20000, solo_visible=False, oclusores=()):
    """`ida`: de la superficie de la baja a la alta. `vuelta`: de la alta a la baja.
    En milímetros. La vuelta es la que delata lo que la baja se ha comido.

    Con `solo_visible`, la vuelta solo cuenta la alta que se ve desde fuera, con la propia
    alta y los `oclusores` tapando: el casco de Meshy trae el interior entero bajo la cubierta
    y la baja, con razón, no lo lleva. `oculta` = fracción de la alta que no se ve."""
    ca, ta = _malla(alta)
    cb, tb = _malla(baja)
    bva, bvb = _bvh(ca, ta), _bvh(cb, tb)
    ida = [bva.find_nearest(Vector(p))[3] for p in _muestras(cb, tb, n, 1)]
    pa = _muestras(ca, ta, n, 2)
    r = dict(oculta=0.0)
    if solo_visible:
        arboles = [bva] + [_bvh(*_malla(o)) for o in oclusores]
        vis = _visibles(pa, arboles)
        r["oculta"] = float(1.0 - vis.mean())
        pa = pa[vis]
    vuelta = [bvb.find_nearest(Vector(p))[3] for p in pa]
    r.update(ida=_estadistica_mm(ida), vuelta=_estadistica_mm(vuelta))
    return r


def _cadenas_de_quiebre(ob, angulo, largo_min):
    """Aristas de la alta con diedro > angulo, partidas en cadenas entre cruces (vértices con
    un número de aristas de quiebre distinto de 2) y sin las de menos de largo_min metros."""
    bm = bmesh.new()
    bm.from_object(ob, bpy.context.evaluated_depsgraph_get())
    bm.transform(ob.matrix_world)
    bm.edges.ensure_lookup_table()
    lim = np.radians(angulo)
    quiebre = {e.index for e in bm.edges
               if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > lim}
    grado = {}
    for i in quiebre:
        for v in bm.edges[i].verts:
            grado[v.index] = grado.get(v.index, 0) + 1
    vistas, cadenas = set(), []
    for i0 in quiebre:
        if i0 in vistas:
            continue
        vistas.add(i0)
        cadena = [i0]
        for extremo in bm.edges[i0].verts:
            v, e = extremo, bm.edges[i0]
            while grado.get(v.index) == 2:
                sig = [x for x in v.link_edges if x.index in quiebre and x != e]
                if not sig or sig[0].index in vistas:
                    break
                e = sig[0]
                vistas.add(e.index)
                cadena.append(e.index)
                v = e.other_vert(v)
        segs = [(bm.edges[i].verts[0].co.copy(), bm.edges[i].verts[1].co.copy()) for i in cadena]
        if sum((q - p).length for p, q in segs) >= largo_min:
            cadenas.append(segs)
    bm.free()
    return cadenas


def _dist_a_aristas(punto, kd, co, aristas_de, k=16):
    """Distancia del punto a la arista de la baja más cercana, buscando entre las aristas de
    los k vértices más próximos."""
    mejor = float("inf")
    for (_, iv, _) in kd.find_n(punto, k):
        for (i, j) in aristas_de[iv]:
            a, b = co[i], co[j]
            ab = b - a
            t = 0.0 if ab.length_squared == 0 else max(0.0, min(1.0, (punto - a).dot(ab) / ab.length_squared))
            mejor = min(mejor, (punto - (a + ab * t)).length)
    return mejor


def cantos(alta, baja, angulo=30.0, largo_min=0.04, paso=0.005):
    """Del quiebre de la alta a la arista más cercana de la baja, en mm. 0 = hay una arista
    justo encima del canto; medio triángulo = el canto cae en mitad de una cara y se redondea.
    Umbral de 30° y cadenas de 40 mm: lo medido en la SKILL (a 40° las cadenas se trocean)."""
    cadenas = _cadenas_de_quiebre(alta, angulo, largo_min)
    me = baja.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    mw = baja.matrix_world
    co = [mw @ v.co for v in me.vertices]
    aristas_de = [[] for _ in co]
    for e in me.edges:
        i, j = e.vertices
        aristas_de[i].append((i, j))
        aristas_de[j].append((i, j))
    baja.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh_clear()
    kd = KDTree(len(co))
    for i, p in enumerate(co):
        kd.insert(p, i)
    kd.balance()
    d = []
    for segs in cadenas:
        for p, q in segs:
            n = max(1, int((q - p).length / paso))
            for s in range(n + 1):
                d.append(_dist_a_aristas(p.lerp(q, s / n), kd, co, aristas_de))
    if not d:
        return dict(cadenas=0, media=0.0, p95=0.0, p99=0.0, max=0.0)
    return dict(cadenas=len(cadenas), **_estadistica_mm(d))


def silueta(alta, baja, res=512):
    """Silueta de las dos en tres vistas ortográficas (por rayos), en una rejilla común de
    `res` píxeles en el lado largo. `fraccion` = píxeles distintos / píxeles de la alta."""
    ca, ta = _malla(alta)
    cb, tb = _malla(baja)
    bva, bvb = _bvh(ca, ta), _bvh(cb, tb)
    lo = np.minimum(ca.min(0), cb.min(0))
    hi = np.maximum(ca.max(0), cb.max(0))
    vistas = {}
    for eje, nombre in ((0, "x"), (1, "y"), (2, "z")):
        u, v = [k for k in range(3) if k != eje]
        lado = max(hi[u] - lo[u], hi[v] - lo[v])
        px = lado / res
        nu = max(1, int(np.ceil((hi[u] - lo[u]) / px)))
        nv = max(1, int(np.ceil((hi[v] - lo[v]) / px)))
        dirv = Vector([1.0 if k == eje else 0.0 for k in range(3)])
        mascaras = []
        for bv in (bva, bvb):
            m = np.zeros((nu, nv), bool)
            for i in range(nu):
                for j in range(nv):
                    o = [0.0, 0.0, 0.0]
                    o[eje] = lo[eje] - 1.0
                    o[u] = lo[u] + (i + 0.5) * px
                    o[v] = lo[v] + (j + 0.5) * px
                    m[i, j] = bv.ray_cast(Vector(o), dirv)[0] is not None
            mascaras.append(m)
        ma, mb = mascaras
        vistas[nombre] = dict(fraccion=float((ma ^ mb).sum() / max(1, ma.sum())),
                              pixel_mm=float(px * 1000.0))
    return dict(vistas=vistas, peor=max(x["fraccion"] for x in vistas.values()))


def normales(alta, baja, n=20000, radio=0.05, peores=40):
    """Sombreado: ángulo entre la normal que la baja INTERPOLA (sus normales de esquina, que
    es lo que viaja en el glTF y lo que ilumina Godot) y la normal de la alta promediada en
    un disco de `radio` metros. En grados, con los `peores` puntos y su posición.

    El promedio es a propósito: la alta trae los solapes del tingladillo y el ruido del
    escaneo, que van a la textura y no a la geometría. Lo que se busca son las «sombras raras»
    de gran escala — normales torcidas por triángulos degenerados o normales partidas
    heredadas — que la distancia y la silueta no ven porque la superficie está en su sitio.
    El signo de la alta no cuenta (las mallas de Meshy traen caras volteadas)."""
    ca, ta = _malla(alta)
    a, b, c = ca[ta[:, 0]], ca[ta[:, 1]], ca[ta[:, 2]]
    fn = np.cross(b - a, c - a)                       # largo = 2·área: ya va ponderada
    fc = (a + b + c) / 3.0
    kd = KDTree(len(fc))
    for i, p in enumerate(fc):
        kd.insert(p, i)
    kd.balance()

    dg = bpy.context.evaluated_depsgraph_get()
    ev = baja.evaluated_get(dg)
    me = ev.to_mesh()
    me.calc_loop_triangles()
    nt = len(me.loop_triangles)
    lp = np.empty(nt * 3, np.int32)
    me.loop_triangles.foreach_get("loops", lp)
    vi = np.empty(nt * 3, np.int32)
    me.loop_triangles.foreach_get("vertices", vi)
    cn = np.empty(len(me.loops) * 3, np.float64)
    me.corner_normals.foreach_get("vector", cn)
    co = np.empty(len(me.vertices) * 3, np.float64)
    me.vertices.foreach_get("co", co)
    ev.to_mesh_clear()
    m = np.array(baja.matrix_world)
    rot = np.linalg.inv(m[:3, :3]).T
    co = co.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3]
    cn = cn.reshape(-1, 3) @ rot.T
    pv = co[vi].reshape(-1, 3, 3)
    nv = cn[lp].reshape(-1, 3, 3)

    area = 0.5 * np.linalg.norm(np.cross(pv[:, 1] - pv[:, 0], pv[:, 2] - pv[:, 0]), axis=1)
    rng = np.random.default_rng(3)
    k = rng.choice(nt, size=n, p=area / area.sum())
    r1 = np.sqrt(rng.random(n))[:, None]
    r2 = rng.random(n)[:, None]
    w = np.hstack([1 - r1, r1 * (1 - r2), r1 * r2])
    pts = (w[:, :, None] * pv[k]).sum(1)
    nb = (w[:, :, None] * nv[k]).sum(1)
    nb /= np.maximum(np.linalg.norm(nb, axis=1, keepdims=True), 1e-12)

    ang = np.empty(n)
    for i in range(n):
        idx = [j for (_, j, _) in kd.find_range(pts[i], radio)] or [kd.find(pts[i])[1]]
        f = fn[idx]
        f = f * np.sign(f @ nb[i])[:, None]
        s = f.sum(0)
        s /= max(np.linalg.norm(s), 1e-12)
        ang[i] = np.degrees(np.arccos(min(1.0, abs(float(s @ nb[i])))))
    orden = np.argsort(-ang)[:peores]
    return dict(media=float(ang.mean()), p95=float(np.percentile(ang, 95)),
                p99=float(np.percentile(ang, 99)), max=float(ang.max()),
                peores=[dict(pos=[round(float(x), 3) for x in pts[i]], grados=round(float(ang[i]), 1))
                        for i in orden])


def topologia(baja):
    """Recuentos leídos de los arreglos crudos, no de bmesh: bmesh descarta en silencio la
    geometría inválida, que es justo la que hay que contar (ver SKILL, «Trampas de medida»)."""
    me = baja.data
    ne = len(me.edges)
    ce = np.empty(len(me.loops), np.int32)
    me.loops.foreach_get("edge_index", ce)
    usos = np.bincount(ce, minlength=ne)
    ev = np.empty(ne * 2, np.int32)
    me.edges.foreach_get("vertices", ev)
    ev = ev.reshape(-1, 2)
    padre = np.arange(len(me.vertices))

    def raiz(i):
        while padre[i] != i:
            padre[i] = padre[padre[i]]
            i = padre[i]
        return i

    for i, j in ev:
        ri, rj = raiz(i), raiz(j)
        if ri != rj:
            padre[ri] = rj
    piezas = len({raiz(i) for i in range(len(me.vertices))})
    co, tri = _malla(baja)
    a, b, c = co[tri[:, 0]], co[tri[:, 1]], co[tri[:, 2]]
    area = 0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1)
    lados2 = ((b - a) ** 2).sum(1) + ((c - b) ** 2).sum(1) + ((a - c) ** 2).sum(1)
    q = 4.0 * np.sqrt(3.0) * area / np.maximum(lados2, 1e-30)
    return dict(triangulos=int(len(tri)), vertices=len(me.vertices),
                borde=int((usos == 1).sum()), no_manifold=int((usos > 2).sum()),
                piezas=int(piezas), degenerados=float((q < 0.3).mean()) if len(q) else 0.0)


def uv(baja, resolucion=4096):
    """Uniformidad = p99/p01 de (área UV / área 3D) por triángulo, y téxeles/mm del conjunto."""
    me = baja.data
    if not me.uv_layers:
        return dict(uniformidad=float("inf"), texeles_mm=0.0, cobertura=0.0)
    me.calc_loop_triangles()
    nt = len(me.loop_triangles)
    lp = np.empty(nt * 3, np.int32)
    me.loop_triangles.foreach_get("loops", lp)
    uvs = np.empty(len(me.loops) * 2, np.float64)
    me.uv_layers.active.data.foreach_get("uv", uvs)
    uvs = uvs.reshape(-1, 2)[lp].reshape(-1, 3, 2)
    vi = np.empty(nt * 3, np.int32)
    me.loop_triangles.foreach_get("vertices", vi)
    co = np.empty(len(me.vertices) * 3, np.float64)
    me.vertices.foreach_get("co", co)
    m = np.array(baja.matrix_world)
    co = (co.reshape(-1, 3) @ m[:3, :3].T)[vi].reshape(-1, 3, 3)
    a3 = 0.5 * np.linalg.norm(np.cross(co[:, 1] - co[:, 0], co[:, 2] - co[:, 0]), axis=1)
    e1, e2 = uvs[:, 1] - uvs[:, 0], uvs[:, 2] - uvs[:, 0]
    auv = 0.5 * np.abs(e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0])
    ok = a3 > 1e-12
    r = auv[ok] / a3[ok]
    p01 = np.percentile(r, 1)
    uniformidad = float(np.percentile(r, 99) / p01) if p01 > 0 else float("inf")
    esc = (a3.sum() / max(auv.sum(), 1e-30)) ** 0.5
    return dict(uniformidad=uniformidad, texeles_mm=float(resolucion / esc / 1000.0),
                cobertura=float(auv.sum()))


# --- veredicto --------------------------------------------------------------------------


def informe(alta, baja, tipo, presupuesto, vista_min=3.0, cerrada=True, vistas=True,
            solo_visible=False, oclusores=()):
    """Todas las medidas y el veredicto. `presupuesto` en triángulos; `vista_min` en metros,
    la distancia más corta a la que el jugador verá la pieza (de ella sale el píxel).
    `solo_visible` y `oclusores` pasan a `desviacion`: imprescindibles en un casco, cuyo
    interior bajo la cubierta es un 26 % de la alta en la balandra."""
    u = UMBRALES[tipo]
    px_mm = vista_min / PX_POR_METRO_A_1M * 1000.0
    r = dict(tipo=tipo, pixel_mm=px_mm, topologia=topologia(baja),
             desviacion=desviacion(alta, baja, solo_visible=solo_visible, oclusores=oclusores),
             cantos=cantos(alta, baja), uv=uv(baja))
    if vistas:
        r["silueta"] = silueta(alta, baja)
    f = []
    t = r["topologia"]
    if t["triangulos"] > presupuesto:
        f.append(f"presupuesto: {t['triangulos']} triángulos > {presupuesto}")
    if t["no_manifold"]:
        f.append(f"{t['no_manifold']} aristas no-manifold")
    if cerrada and t["borde"]:
        f.append(f"{t['borde']} aristas de borde abiertas")
    if t["degenerados"] > u["degenerados"]:
        f.append(f"degenerados {t['degenerados']:.0%} > {u['degenerados']:.0%}")
    d = r["desviacion"]
    if d["ida"]["p95"] > u["p95_ida"] * px_mm:
        f.append(f"ida p95 {d['ida']['p95']:.2f} mm > {u['p95_ida'] * px_mm:.2f}")
    if d["vuelta"]["p95"] > u["p95_vuelta"] * px_mm:
        f.append(f"vuelta p95 {d['vuelta']['p95']:.2f} mm > {u['p95_vuelta'] * px_mm:.2f}")
    if r["cantos"]["p95"] > u["cantos_p95"] * px_mm:
        f.append(f"cantos p95 {r['cantos']['p95']:.2f} mm > {u['cantos_p95'] * px_mm:.2f}")
    if r["uv"]["uniformidad"] > u["uv"]:
        f.append(f"uniformidad UV {r['uv']['uniformidad']:.2f} > {u['uv']}")
    if vistas and r["silueta"]["peor"] > u["silueta"]:
        f.append(f"silueta {r['silueta']['peor']:.2%} > {u['silueta']:.1%}")
    r["fallos"] = f
    r["aprobada"] = not f
    return r
