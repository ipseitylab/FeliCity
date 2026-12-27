"""Exercise the shipped Blender bridge with self-contained, binary and packaged meshes."""
import base64
import json
from pathlib import Path
import struct
import subprocess
import tempfile
import zipfile

ROOT=Path(__file__).resolve().parents[1]
BLENDER='/Applications/Blender.app/Contents/MacOS/Blender'
ADAPTER=ROOT/'Sources/Felicity/Resources/Convert.py'
FIXTURE=ROOT/'Fixtures/Beacon.gltf'


def run(path,work,reject=None):
    with tempfile.TemporaryDirectory(dir=work) as root:
        dest=Path(root)/'vertices'
        proc=subprocess.run([BLENDER,'--background','--factory-startup','--offline-mode','--disable-autoexec',
                             '-t','4','--python-exit-code','1','-P',str(ADAPTER),'--',str(path),str(dest)],
                            cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=75)
        if reject:
            if not proc.returncode or reject not in proc.stdout or dest.exists():
                raise RuntimeError(proc.stdout)
            print(path.name,'rejected',reject)
            return
        if proc.returncode or not dest.exists():
            raise RuntimeError(proc.stdout)
        mesh=dest.read_bytes()
        if len(mesh)!=6*36:
            raise RuntimeError(f'{path.name} triangle count')
        print(path.name,len(mesh)//36,'triangles')
        return mesh


def main():
    with tempfile.TemporaryDirectory() as scratch:
        work=Path(scratch)
        baseline=run(FIXTURE,work)
        doc=json.loads(FIXTURE.read_text())
        binary=base64.b64decode(doc['buffers'][0].pop('uri').split(',')[1])
        content=json.dumps(doc).encode()
        content+=b' '*(-len(content)%4)
        glb=work/'binary.glb'
        glb.write_bytes(struct.pack('<4sIII4s',b'glTF',2,28+len(content)+len(binary),len(content),b'JSON')
                        +content+struct.pack('<I4s',len(binary),b'BIN\0')+binary)
        (work/'positions.bin').write_bytes(binary)
        doc['buffers'][0]['uri']='positions.bin'
        linked=work/'linked.gltf'
        linked.write_text(json.dumps(doc))
        if run(linked,work)!=baseline or run(glb,work)!=baseline:
            raise RuntimeError('glTF buffer packaging changed geometry')
        usd=ROOT/'Fixtures/Beacon.usda'
        archive=work/'beacon.usdz'
        with zipfile.ZipFile(archive,'w',compression=zipfile.ZIP_STORED) as z:
            entry=zipfile.ZipInfo(usd.name)
            count=(-(30+len(usd.name)+4))%64
            entry.extra=struct.pack('<HH',0x1986,count)+bytes(count)
            z.writestr(entry,usd.read_bytes())
        if run(usd,work)!=run(archive,work):
            raise RuntimeError('USDZ changed geometry')
        for label,bad,reason in [
            ('outside',{'uri':'../positions.bin'},'external reference'),
            ('negative',{'byteLength':-1},'byteLength budget'),
            ('truncated',{'byteLength':4096},'buffer length'),
        ]:
            source=work/(label+'.gltf')
            source.write_text(json.dumps({**doc,'buffers':[{**doc['buffers'][0],**bad}]}))
            run(source,work,reason)
        doc['accessors'][0]['count']=2000000
        source=work/'too-many.gltf'
        source.write_text(json.dumps(doc))
        run(source,work,'count budget')


if __name__=='__main__':
    main()
