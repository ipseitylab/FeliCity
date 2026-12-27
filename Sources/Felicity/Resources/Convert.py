"""Felicity Blender adapter. No startup scene, add-ons, or embedded scripts."""
import sys, bpy, struct, math, json, zipfile
from urllib.parse import unquote, urlsplit
from pathlib import Path
src,dest=sys.argv[sys.argv.index('--')+1:]
def preflight(path):
    if not path.is_file() or not (0 < path.stat().st_size < 64<<20):
        raise ValueError('source budget')
    suffix=path.suffix.lower()
    binary=None
    if suffix=='.usdz':
        with zipfile.ZipFile(path) as archive:
            entries=archive.infolist()
            if len(entries)>4096 or sum(f.file_size for f in entries)>512<<20:
                raise ValueError('package budget')
            for entry in entries:
                name=Path(entry.filename)
                if name.is_absolute() or '..' in name.parts or ':' in entry.filename or chr(92) in entry.filename:
                    raise ValueError('entry path')
        return
    if suffix not in ('.gltf','.glb'): return
    if suffix=='.glb':
        with open(path,'rb') as stream:
            magic,version,length,size,kind=struct.unpack('<4sIII4s',stream.read(20))
            if magic!=b'glTF' or version!=2 or length!=path.stat().st_size or size>length-20 or kind!=b'JSON':
                raise ValueError('GLB header')
            doc=json.loads(stream.read(size))
            if stream.tell()<length:
                n,kind=struct.unpack('<I4s',stream.read(8))
                if kind!=b'BIN\x00' or n>length-stream.tell(): raise ValueError('GLB data')
                binary=stream.read(n)
    else:
        with path.open('rb') as handle:
            doc=json.loads(handle.read(64<<20))
    if doc.get('asset',{}).get('version')!='2.0' or len(doc.get('nodes',[]))>4096:
        raise ValueError('glTF manifest')
    if len(doc.get('materials',[]))>4 or doc.get('skins'):
        raise ValueError('static building budget')
    buffers=doc.get('buffers',[])
    def volume(items,field,limit):
        total=0
        for part in items:
            value=part[field]
            if type(value) is not int or value<=0 or value>limit-total:
                raise ValueError(field+' budget')
            total+=value
    if not 1<=len(buffers)<=128: raise ValueError('buffer count')
    volume(buffers,'byteLength',64<<20)
    volume(doc.get('accessors',[]),'count',2_000_000)
    # Blender does not need images, animations or materials to bake a static
    # mesh. Import only a private, bounded copy of the referenced geometry.
    base=path.parent.resolve()
    work=Path(dest).parent
    for index,buf in enumerate(buffers):
        raw=buf.get('uri')
        if not raw:
            if binary is None or index: raise ValueError('missing GLB buffer')
            blob=binary
        elif raw.startswith('data:'):
            import base64
            header,encoded=raw.split(',',1)
            if not header.endswith(';base64'): raise ValueError('buffer encoding')
            blob=base64.b64decode(encoded,validate=True)
        else:
            url=urlsplit(raw)
            rel=Path(unquote(url.path))
            if url.scheme or url.netloc or rel.is_absolute() or '..' in rel.parts or chr(92) in raw:
                raise ValueError('external reference')
            resource=(base/rel).resolve(strict=True)
            if not resource.is_relative_to(base) or not resource.is_file():
                raise ValueError('resource path')
            with resource.open('rb') as handle:
                blob=handle.read(buf['byteLength']+4)
        if not buf['byteLength']<=len(blob)<=buf['byteLength']+3: raise ValueError('buffer length')
        buf['uri']='mesh-%d.bin'%index
        (work/buf['uri']).write_bytes(blob[:buf['byteLength']])
    for key in ('images','textures','samplers','materials','animations'):
        doc.pop(key,None)
    for mesh in doc.get('meshes',[]):
        for prim in mesh.get('primitives',[]):
            prim.pop('material',None)
    copy=work/'static.gltf'
    copy.write_text(json.dumps(doc,separators=(',',':')),encoding='utf-8')
    return str(copy)

src=preflight(Path(src)) or src
bpy.ops.wm.read_factory_settings(use_empty=True)
if Path(src).suffix.lower() in ('.glb','.gltf'):
    bpy.ops.import_scene.gltf(filepath=src)
else:
    bpy.ops.wm.usd_import(filepath=src,import_materials=False,import_cameras=False,import_lights=False)
# The static ornament importer does not retain uncompressed source textures.
for image in bpy.data.images:
    if max(image.size)>8192:raise ValueError('texture size')
deps=bpy.context.evaluated_depsgraph_get()
triangles=[]
for obj in bpy.context.scene.objects:
    if obj.type!='MESH' or obj.hide_render:continue
    ref=obj.evaluated_get(deps)
    mesh=ref.to_mesh()
    mesh.calc_loop_triangles()
    if len(mesh.loop_triangles)+len(triangles)>18000:raise ValueError('class budget')
    for tri in mesh.loop_triangles:
        v=[ref.matrix_world @ mesh.vertices[i].co for i in tri.vertices]
        if (v[1]-v[0]).cross(v[2]-v[0]).length<2.e-8:raise ValueError("degenerate face")
        triangles.append(v)
    ref.to_mesh_clear()
if not triangles:raise ValueError('empty')
points=[v for tri in triangles for v in tri]
bounds=[(min(v[i] for v in points),max(v[i] for v in points)) for i in range(3)]
x,y,z=(sum(bounds[0])/2,sum(bounds[1])/2,bounds[2][0])
if any(not math.isfinite(q) or abs(q)>1.e6 for pair in bounds for q in pair): raise ValueError('bounds')
if max(b-a for a,b in bounds)>500:raise ValueError('footprint')
with open(dest,'wb') as out:
    for v in points:out.write(struct.pack('<fff',v.x-x,v.z-z,y-v.y))
