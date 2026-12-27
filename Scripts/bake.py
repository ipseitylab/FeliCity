"""Felicity fleet. Run in Blender's background mode. Units in metres, +Y is forward."""
import bpy, math, struct
from pathlib import Path
from math import sin, cos, pi
root = Path(__file__).resolve().parent.parent
bpy.ops.wm.read_factory_settings(use_empty=True)
out = (root/'Sources/Felicity/Resources/Fleet.mesh').open('wb')
paints = {}
body, glass, tire, hub, stop, lamp, trim = 0, 0x304858, 0x232629, 0x9EA4A4, 0xBB2121, 0xFEF6DC, 0x525B63

def face(c, *pts):
    faces.append(tuple(range(len(points), len(points)+len(pts))))
    points.extend(pts)
    colors.append(c)

def loft(c, rings, close=True):
    for a,b in zip(rings, rings[1:]):
        n=len(a)
        for i in range(n):
            j=(i+1)%n
            face(c,a[i],a[j],b[j],b[i])
    if close:
        face(c,*reversed(rings[0]))
        face(c,*rings[-1])

def rect(x,y,z,w,d,r=0):
    a,b=x-w/2,x+w/2
    u,v=y-d/2,y+d/2
    if not r: return [(a,u,z),(b,u,z),(b,v,z),(a,v,z)]
    return [(a+r,u,z),(b-r,u,z),(b,u+r,z),(b,v-r,z),(b-r,v,z),(a+r,v,z),(a,v-r,z),(a,u+r,z)]

def box(c,x,y,z,w,d,h,r=0):
    loft(c,[rect(x,y,z,w,d,r),rect(x,y,z+h,w,d,r)])

def wheels(w, axles, radius, detail):
    for sign in (-1,1):
        for y in axles:
            n=[18,9,5][detail]
            def circle(r,x):
                return [(sign*x,y+cos(2*pi*i/n)*r,radius+sin(2*pi*i/n)*r) for i in range(n)]
            loft(tire,[circle(radius,w/2-.13),circle(radius,w/2+.04)])
            if detail==0:
                face(hub,*circle(radius*.68,w/2+.044))
                face(trim,*circle(radius*.23,w/2+.049))
                for i in range(5):
                    a=i*2*pi/5
                    ring=[(sign*(w/2+.047),y+(cos(a)*.46+cos(j*pi/3)*.12)*radius,radius*(1+sin(a)*.46+sin(j*pi/3)*.12)) for j in range(6)]
                    face(trim,*ring)

def ground(k,lod):
    w,d,h=[(1.88,4.64,1.47),(2.45,7.3,3.48),(2.52,11.7,3.22),(2.85,18.7,3.65)][k]
    if lod==2:
        box(body,0,0,.13,w,d,h*.55)
        box(glass,0,0,h*.55+.13,w*.96,d*(.62 if k==0 else .99),h*.33)
        return
    if k==0:
        loft(body,[rect(0,0,.19,1.68,4.38,.2),rect(0,0,.39,w,d,.22),rect(0,-.06,.84,1.84,4.46,.23),rect(0,-.11,.96,1.76,4.12,.21)])
        loft(glass,[rect(0,-.2,.953,1.75,3.34,.18),rect(0,-.31,1.40,1.43,1.94,.17)])
        loft(body,[rect(0,-.31,1.4,1.45,1.98,.17),rect(0,-.31,h,1.34,1.87,.18)])
        for a in [-1,1]:
            if not lod:
                box(body,a*.948,.57,.97,.23,.17,.108,.048)
                for j in [-1,1]:
                    box(hub,.919*a,-.6+j*.78,.822,.025,.19,.035)
                    x=.882*a
                    face(trim,(x,-.34,.956),(x,-.24,.956),(.719*a,-.28,1.407),(.719*a,-.37,1.407))
            box(lamp,.59*a,2.259,.54,.41,.08,.114,.025)
            box(stop,.58*a,-2.303,.59,.45,.1,.14,.03)
        box(trim,0,2.297,.34,.79,.085,.21,.03)
        box(lamp,0,-2.321,.42,.49,.026,.135)
        wheels(w,[-1.49,1.41],.347,lod)
        return
    box(trim,0,0,.38,w-.3,d-.24,.46)
    if k==1:
        box(0xC7CCCB,0,-1.1,.8,w,5.08,2.68,.1)
        box(body,0,2.53,.54,w,2.22,1.16,.18)
        box(glass,0,2.49,1.7,w-.13,2.16,.95,.18)
        box(body,0,2.4,2.65,w-.16,2.11,.23,.19)
        if not lod:
            for i in range(18):
                box(hub,0,-3.4+i*.26,.89,w+.022,.026,2.45)
    else:
        box(body,0,0,.34,w,d,1.07,.18)
        box(glass,0,0,1.41,w-.048,d-.08,1.18,.14)
        box(body,0,0,2.59,w,d,h-2.59,.21)
        box(hub,0,-.9,h,1.7,3.5,.18,.12)
        for i in range(1,int(d/1.33)):
            box(trim,0,-d/2+i*1.33,1.41,w,.084,1.18)
        for i in [-.28,.24]:
            box(glass,w/2,i*d,.43,.08,1.2,2.13)
            box(hub,w/2+.05,i*d,.43,.03,.08,2.1)
    for a in [-1,1]:
        box(lamp,.84*a,d*.5,.73,.39,.091,.14)
        box(stop,.84*a,-d*.5,.73,.39,.091,.14)
    wheels(w,[-d*.33,d*.34],.44,lod)

def pedestrian(lod):
    if lod==2:
        box(body,0,0,0,.38,.28,1.64)
        return
    n=8 if not lod else 5
    def ring(z,r,b=.83):return [(r*cos(i*2*pi/n),b*r*sin(i*2*pi/n),z) for i in range(n)]
    loft(body,[ring(.78,.16),ring(1.35,.223),ring(1.46,.125)])
    loft(0xba8665,[ring(1.43,.089),ring(1.61,.135),ring(1.72,.118)])
    loft(0x423730,[ring(1.66,.137),ring(1.765,.112),ring(1.78,.073)])
    for a in [-1,1]:
        box(0x313c4f,.094*a,.085*a,.08,.143,.149,.78)
        box(tire,.094*a,.085*a+.06,.02,.148,.244,.102)
        box(body,.225*a,0,.85,.093,.127,.51,.035)
def ferry(lod):
    if lod==2:
        box(body,0,0,0,5,18,1.8)
        box(glass,0,0,1.8,4.8,14,1.2)
        return
    loft(body,[rect(0,0,-.4,4,15,.9),rect(0,0,1.8,6,20,2.52)])
    box(0xeeeeee,0,0,1.8,5.6,14,1.1,.36)
    box(glass,0,0,2.9,5.5,14,.99,.4)
    box(lamp,0,0,3.89,5.7,14,.24,.5)
    if lod==0:box(body,0,-3.4,4.1,1.9,2,2.5,.24)
def transport(k,lod):
    if k==10:
        if lod==2:
            box(body,0,0,0,2,2,.8)
            box(glass,0,0,.8,2,2,1.43)
            return
        box(body,0,0,.1,2.15,2.15,.7,.27)
        box(glass,0,0,.8,2.12,2.12,1.32,.28)
        box(hub,0,0,2.12,2.17,2.17,.18,.18)
        if lod==0:box(trim,0,0,2.3,.14,.14,2.5)
        return
    if k==9:
        wheels(.09,[-.56,.56],.32,lod)
        box(trim,0,0,.33,.07,1.13,.09)
        box(body,0,-.07,.75,.41,.29,.61,.072)
        box(hub,0,.04,1.36,.24,.25,.28,.1)
        for a in [-1,1]:box(trim,a*.13,-.1,.26,.085,.115,.61)
        return
    w,d,h={6:(2.76,9,2.86),7:(3.54,29,3.51),8:(9,32,9)}[k]
    n=[16,10,5][lod]
    def ring(y,r):
        return [(cos(i*2*pi/n)*w*r*.5,y*d,(1+sin(i*2*pi/n)*r)*h*.5) for i in range(n)]
    loft(body,[ring(-.5,.17),ring(-.27,.87),ring(0,1),ring(.34,.94),ring(.46,.63),ring(.50,.09)])
    if k==6:
        box(trim,0,0,h,.17,.17,.84)
        box(tire,0,0,h+.84,12,.23,.05)
        box(tire,0,0,h+.9,.23,12,.05)
        box(glass,0,3.2,1.2,2.43,1.2,1.29,.55)
    if k==7:
        for a in [-1,1]:
            face(hub,(0,-3,1),(a*14,-7.5,2),(a*14,-6.38,2),(0,2.5,1))
            box(trim,a*6,-1.9,.2,1.22,3.63,1.26,.44)
            if lod!=2:
                for i in range(-6,9):
                    box(glass,a*1.706,i,1.86,.22,.42,.46,.06)
    if k==8:box(glass,0,2,-1.1,2.35,4.63,1.44,.57)
    face(trim,(0,-d*.47,h*.5),(0,-d*.51,h*1.61),(0,-d*.44,h*1.61),(0,-d*.29,h*.5))
for k,name in enumerate(['Comet','Hauler','Metrobus','Interurban','Walker','Sound','Rotor','Airliner','Zephyr','Bicycle','Gondola']):
    for lod in range(4):
        faces,points,colors=[],[],[]
        if lod==3:
            w,d,h=[(1.86,4.53,1.37),(2.4,7,2.9),(2.5,11.6,3),(2.85,18,3.4),(.46,.38,1.68),(5,17,3),(2.8,9,3),(3.5,29,3.7),(9,30,9),(.38,1.65,1.5),(2,2,2.28)][k]
            if k==4:face(body,(-.2,0,0),(.2,0,0),(.21,0,h),(-.21,0,h))
            else:box(body,0,0,0,w,d,h)
        elif k<4:ground(k,lod)
        elif k==4:pedestrian(lod)
        elif k==5:ferry(lod)
        else:transport(k,lod)
        mesh=bpy.data.meshes.new(f'{name}.LOD{lod}')
        mesh.from_pydata(points,[],faces)
        for color in sorted(set(colors)):
            if color not in paints:
                m=bpy.data.materials.new('Livery' if color==0 else f'{color:06X}')
                c=color or 0x257997
                m.diffuse_color=tuple(((c>>i)&255)/255 for i in [16,8,0])+(1,)
                paints[color]=m
            mesh.materials.append(paints[color])
        for poly,col in zip(mesh.polygons,colors):
            poly.material_index=mesh.materials.find(paints[col].name)
        mesh.calc_loop_triangles()
        obj=bpy.data.objects.new(mesh.name,mesh)
        bpy.context.collection.objects.link(obj)
        obj.location=(k*8,lod*24,0)
        out.write(struct.pack('<I',3*len(mesh.loop_triangles)))
        for t in mesh.loop_triangles:
            assert t.area>1e-8, (name,t.index)
            for v in t.vertices:
                x,y,z=mesh.vertices[v].co
                out.write(struct.pack('<4f',x,z,y,colors[t.polygon_index]))
        print(mesh.name,len(mesh.loop_triangles))
out.close()
(root/'Art').mkdir(exist_ok=True)
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(root/'Art/Fleet.blend'),compress=True)
