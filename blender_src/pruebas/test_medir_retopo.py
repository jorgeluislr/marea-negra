"""Pruebas de medir_retopo.py sobre mallas sintéticas de forma conocida.

Se lanzan con Blender en segundo plano, sin abrir ningún .blend del proyecto:

    "C:\\Program Files\\Blender Foundation\\Blender 5.2\\blender.exe" -b --factory-startup
        --python blender_src/pruebas/test_medir_retopo.py

Devuelve código 1 si falla alguna. Cada prueba compara contra una cifra que se sabe de
antemano por geometría (una esfera escalada un 10 %, un cubo con los cantos redondeados), no
contra lo que el medidor diga hoy: así un medidor que devuelve cero no puede dar verde.
"""

import os
import sys
import traceback

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import medir_retopo as mr  # noqa: E402


def _limpiar():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)


def _esfera(nombre, subdiv=6, radio=1.0):
    me = bpy.data.meshes.new(nombre)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radio)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(nombre, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def _cubo(nombre, lado=1.0, bisel=0.0, cortes=0):
    me = bpy.data.meshes.new(nombre)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=lado)
    if cortes:
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=cortes, use_grid_fill=True)
    if bisel:
        bmesh.ops.bevel(bm, geom=bm.verts[:] + bm.edges[:], offset=bisel, segments=4,
                        affect="EDGES", profile=0.5)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(nombre, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def _decimar(ob, ratio):
    d = ob.modifiers.new("dec", "DECIMATE")
    d.ratio = ratio
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier=d.name)


# ---------------------------------------------------------------------------


def prueba_misma_malla_da_cero():
    _limpiar()
    a = _esfera("alta")
    b = _esfera("baja")
    d = mr.desviacion(a, b, n=4000)
    assert d["ida"]["p95"] < 0.01 and d["vuelta"]["p95"] < 0.01, d


def prueba_esfera_escalada_mide_el_escalon():
    # Radio 1 m contra 1,1 m: toda la superficie está a 100 mm, en las dos direcciones.
    _limpiar()
    a = _esfera("alta")
    b = _esfera("baja", radio=1.1)
    d = mr.desviacion(a, b, n=4000)
    for lado in ("ida", "vuelta"):
        assert 95.0 < d[lado]["media"] < 105.0, d


def prueba_la_vuelta_ve_lo_que_la_ida_no():
    # Una baja que es solo media esfera: sus puntos están TODOS sobre la alta (ida ~0),
    # pero media alta queda a ~1 m de ella. Es el caso que una sola dirección da por bueno.
    _limpiar()
    a = _esfera("alta")
    b = _esfera("baja")
    bm = bmesh.new()
    bm.from_mesh(b.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_center_median().z < 0],
                     context="FACES")
    bm.to_mesh(b.data)
    bm.free()
    d = mr.desviacion(a, b, n=4000)
    assert d["ida"]["p95"] < 1.0, d
    assert d["vuelta"]["p95"] > 500.0, d


def prueba_lo_oculto_no_cuenta_en_la_vuelta():
    # La alta es una esfera con otra dentro (lo que el casco de Meshy tiene bajo la cubierta)
    # y la baja, solo la de fuera. La interior está a 500 mm de la baja pero no se ve desde
    # ningún sitio: con `solo_visible` la vuelta tiene que bajar de cientos de mm a casi cero.
    _limpiar()
    fuera = _esfera("alta", subdiv=5)
    dentro = _esfera("dentro", subdiv=5, radio=0.5)
    bpy.context.view_layer.objects.active = fuera
    fuera.select_set(True)
    dentro.select_set(True)
    bpy.ops.object.join()
    b = _esfera("baja", subdiv=5)
    todo = mr.desviacion(fuera, b, n=4000)
    visible = mr.desviacion(fuera, b, n=4000, solo_visible=True)
    assert todo["vuelta"]["p95"] > 300.0, todo
    assert visible["vuelta"]["p95"] < 5.0, visible
    assert 0.15 < visible["oculta"] < 0.30, visible   # la interior es 1/5 del área


def prueba_un_oclusor_tapa_lo_de_dentro():
    # Un cuenco abierto por arriba: su fondo interior se ve por la boca... hasta que se le
    # pone una tapa como oclusor, que es lo que hace la cubierta con el interior del casco.
    _limpiar()
    me = bpy.data.meshes.new("cuenco")
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=48, v_segments=24, radius=1.0)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_center_median().z > 0.3],
                     context="FACES")
    # Con grosor, como un casco: una lámina sin grosor se ve por las dos caras (el rayo que
    # sale «hacia dentro» arranca ya al otro lado) y su fondo nunca quedaría oculto.
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.05)
    bm.to_mesh(me)
    bm.free()
    cuenco = bpy.data.objects.new("cuenco", me)
    bpy.context.scene.collection.objects.link(cuenco)
    # La tapa, montada sobre el borde MEDIDO: puesta a ojo deja una rendija entre el borde y
    # ella, y por la rendija escapan los rayos del fondo (así falló la primera versión).
    borde = max(v.co.z for v in me.vertices)
    tapa = _cubo("tapa", lado=3.0)
    tapa.scale = (1.0, 1.0, 0.02)
    tapa.location = (0.0, 0.0, borde)
    bpy.context.view_layer.update()
    abierto = mr.desviacion(cuenco, cuenco, n=4000, solo_visible=True)
    tapado = mr.desviacion(cuenco, cuenco, n=4000, solo_visible=True, oclusores=[tapa])
    assert abierto["oculta"] < 0.05, abierto
    assert tapado["oculta"] > 0.35, tapado


def prueba_sombreado_suave_contra_plano():
    # Las «sombras raras» son normales mal interpoladas. Una esfera baja con sombreado suave
    # tiene casi la normal de la alta; la misma en plano se desvía la mitad del ángulo entre
    # caras (subdiv 2: ~20° entre caras, así que >6° de p95).
    _limpiar()
    a = _esfera("alta", subdiv=6)
    suave = _esfera("suave", subdiv=2)
    for f in suave.data.polygons:
        f.use_smooth = True
    plana = _esfera("plana", subdiv=2)
    for f in plana.data.polygons:
        f.use_smooth = False
    s = mr.normales(a, suave, n=3000)
    p = mr.normales(a, plana, n=3000)
    assert s["p95"] < 3.0, s
    assert p["p95"] > 6.0, p


def prueba_sombreado_ve_una_normal_torcida():
    # Una sola normal de vértice torcida 60° (lo que deja una normal partida personalizada de
    # Meshy o un triángulo degenerado) tiene que salir en el máximo y localizada.
    _limpiar()
    a = _esfera("alta", subdiv=6)
    b = _esfera("baja", subdiv=3)
    for f in b.data.polygons:
        f.use_smooth = True
    me = b.data
    lista = [tuple(n.vector) for n in me.corner_normals]
    v0 = me.vertices[0]
    torcida = (v0.normal + Vector((0.0, 0.0, 1.7))).normalized() if abs(v0.normal.z) < 0.9 \
        else (v0.normal + Vector((1.7, 0.0, 0.0))).normalized()
    for lp in me.loops:
        if lp.vertex_index == 0:
            lista[lp.index] = tuple(torcida)
    me.normals_split_custom_set(lista)
    r = mr.normales(a, b, n=6000)
    assert r["max"] > 25.0, r
    assert (Vector(r["peores"][0]["pos"]) - v0.co).length < 0.35, r


def prueba_cantos_redondeados_se_detectan():
    # Cubo vivo contra cubo con bisel de 5 cm: la superficie apenas cambia, el canto sí.
    _limpiar()
    a = _cubo("alta", cortes=8)
    b = _cubo("baja", bisel=0.05)
    vivo = _cubo("viva", cortes=2)
    c_mal = mr.cantos(a, b)
    c_bien = mr.cantos(a, vivo)
    assert c_bien["cadenas"] == 12, c_bien
    assert c_bien["p95"] < 1.0, c_bien
    assert c_mal["p95"] > 10.0, c_mal


def prueba_silueta_de_esfera_escalada():
    # Área de la silueta: π·1,1² frente a π·1² = un 21 % más. El medidor tiene que ver
    # entre un 15 y un 27 % de píxeles distintos en cada una de las tres vistas.
    _limpiar()
    a = _esfera("alta")
    b = _esfera("baja", radio=1.1)
    s = mr.silueta(a, b, res=160)
    for eje, v in s["vistas"].items():
        assert 0.15 < v["fraccion"] < 0.27, (eje, s)
    s0 = mr.silueta(a, _esfera("igual"), res=160)
    assert s0["peor"] < 0.01, s0


def prueba_topologia_de_cascara_cerrada():
    _limpiar()
    # En bmesh, subdivisions=1 es el icosaedro (20 caras): con 3 son 20·4² = 320.
    t = mr.topologia(_esfera("baja", subdiv=3))
    assert t["triangulos"] == 320 and t["borde"] == 0 and t["no_manifold"] == 0, t
    assert t["piezas"] == 1, t


def prueba_uv_uniforme_y_estirada():
    # Un plano de 4 quads con UV proporcional da uniformidad 1; estirando una cara, sube.
    _limpiar()
    me = bpy.data.meshes.new("plano")
    bm = bmesh.new()
    bm.loops.layers.uv.new("UVMap")   # sin la capa, calc_uvs no escribe nada
    bmesh.ops.create_grid(bm, x_segments=2, y_segments=2, size=1.0, calc_uvs=True)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("plano", me)
    bpy.context.scene.collection.objects.link(ob)
    assert mr.uv(ob)["uniformidad"] < 1.05, mr.uv(ob)
    uvl = me.uv_layers.active.data
    for lp in me.polygons[0].loop_indices:
        uvl[lp].uv = uvl[lp].uv * 0.2
    assert mr.uv(ob)["uniformidad"] > 3.0, mr.uv(ob)


def prueba_informe_suspende_por_presupuesto():
    _limpiar()
    a = _esfera("alta")
    b = _esfera("baja", subdiv=4)
    _decimar(b, 0.5)
    inf = mr.informe(a, b, tipo="forma_libre", presupuesto=100, vistas=False)
    assert not inf["aprobada"], inf
    assert any("presupuesto" in m for m in inf["fallos"]), inf


PRUEBAS = [v for k, v in sorted(globals().items()) if k.startswith("prueba_")]


def main():
    fallos = 0
    for p in PRUEBAS:
        try:
            p()
            print(f"OK    {p.__name__}")
        except Exception:
            fallos += 1
            print(f"FALLA {p.__name__}")
            traceback.print_exc()
    print(f"{len(PRUEBAS) - fallos}/{len(PRUEBAS)} pruebas en verde")
    sys.stdout.flush()
    os._exit(1 if fallos else 0)


main()
