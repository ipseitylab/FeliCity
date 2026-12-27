"""Check built-in archives and diagnose lean asset violations without rewriting geometry."""
import hashlib,json,math,pathlib,struct,re
import argparse,collections,csv,subprocess,tempfile

if not __debug__:
    raise SystemExit("Run the integrity checks without -O or PYTHONOPTIMIZE.")
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--procedural',action='store_true',help='Include compiled buildings, ports, vessels and pedestrians')
parser.add_argument('--strict',action='store_true',help='Include procedural assets and fail for lean geometry or budget findings')
parser.add_argument('--report',type=pathlib.Path,help='Write per-level JSON diagnostics')
parser.add_argument('--csv',type=pathlib.Path,help='Write a sortable UTF-8 model inventory with level budgets')
parser.add_argument('--products',type=pathlib.Path,help='SwiftPM Products/Release directory from swift test -c release')
args=parser.parse_args()
if args.csv and args.report and args.csv.resolve()==args.report.resolve():
    parser.error('--csv and --report need different output files')
root=pathlib.Path(__file__).resolve().parents[1]
resources=root/'Sources/Felicity/Resources'
textures=resources/'Materials'
sources=json.loads((textures/'sources.json').read_text())
assert {p.name for p in textures.iterdir() if not p.name.startswith('.') and p.name!='sources.json'}=={s['file'] for s in sources}
total=0
for row in sources:
    b=(textures/row['file']).read_bytes()
    assert hashlib.sha256(b).hexdigest()==row['sha256'] and row['license']=='CC0-1.0'
    total+=len(b)
print(f"Material images {len(sources)} SHA-256 matches | {total/2**20:.1f} MiB compressed | CC0")
b=(resources/'Fleet.mesh').read_bytes()
offset=0
catalog=json.loads((root/'Sources/FelicityContracts/Specs/budgets.json').read_text())
count=0
fleet=['Comet','Hauler','Metrobus','Interurban','Walker','Sound','Rotor','Airliner','Zephyr','Bicycle','Gondola']
for k,name in enumerate(fleet):
    levels=[]
    for lod in range(4):
        n,=struct.unpack_from('<I',b,offset)
        offset+=4
        assert n%3==0 and n>0
        levels.append(n//3)
        budget=catalog['citizen' if k==4 else 'vehicle']['triangles'][lod]
        assert levels[-1]<=budget,(name,lod,n,budget)
        for i in range(0,n,3):
            a,p,q=[struct.unpack_from('<4f',b,offset+j*16) for j in range(3)]
            offset+=48
            assert all(math.isfinite(x) for v in [a,p,q] for x in v)
            assert a[3]==p[3]==q[3] and 0<=a[3]<=0xffffff
            u=[p[i]-a[i] for i in range(3)]
            v=[q[i]-a[i] for i in range(3)]
            area=sum((u[i]*v[(i+1)%3]-v[i]*u[(i+1)%3])**2 for i in range(3))
            assert area>1.e-15
            count+=1
    assert all(a>b for a,b in zip(levels,levels[1:]))
    print(f"{name:14} {levels}")
assert offset==len(b)
print(f"Fleet {count} finite non-degenerate triangles across all LODs | {offset} bytes")
def checked_object(entries):
    result={}
    for name,value in entries:
        assert name not in result, 'Duplicate translation field '+name
        result[name]=value
    return result

keys=signatures=None
for locale in ['en','zh-Hans']:
    pack=json.loads((resources/(locale+'.json')).read_text(),object_pairs_hook=checked_object)
    assert pack['locale']==locale and pack['namespace']=='world'
    schema={k:v['args'] for k,v in pack['messages'].items()}
    if signatures is not None: assert schema==signatures, 'Different translation argument types'
    signatures=schema
    en=set(pack['messages'])
    if keys:assert en==keys
    keys=en
    assert all(m['pattern'].strip() for m in pack['messages'].values())
print(f"Language keys en = zh-Hans = {len(keys)}")
names=set()
# These helpers take a localization key, including less frequent hints,
# ledger entries, menu choices and radio announcements.
calls = ('t|text|caption|feature|title|row|toast|metric|icon|chip|slider|intSlider|'
         'note|hint|numeric|separator|ledgerPair|reading|say|section|menuAction|delta|message|line|loadContent')
literal = re.compile(r'\b(?:'+calls+r')\(\s*"([A-Za-z][A-Za-z0-9_]*)"(?!\s*\+)')
for f in resources.parent.rglob('*.swift'):
    names.update(literal.findall(f.read_text()))
# Resident history is indexed by persisted numeric codes.
events=(resources.parent/'Simulation'/'HouseholdsPanel.swift').read_text()
event_table=re.search(r'\bstatic let eventKeys\s*=\s*\[([^]]+)\]',events)
assert event_table, 'Resident event table not found'
names.update(re.findall(r'"([A-Za-z][A-Za-z0-9_]*)"',event_table.group(1)))
for prefix, typ, source in [('lineType','TransitKind','Region.swift'),('growth','BuildingEdition','Catalogue/BuildingLibrary.swift')]:
    body=(resources.parent/source).read_text().split('enum '+typ+':',1)[1]
    names.update(prefix+n for n in re.search(r'\bcase ([A-Za-z,]+)',body).group(1).split(','))
# Check dynamic enum-derived keys that a literal-only scan cannot see.
for file,typ,prefix in [
    ('Communication/CityRadio.swift','RadioChannel',''),('Region.swift','Hazard',''),
    ('Region.swift','Precinct',''),('Simulation/CityEvents.swift','EventKind',''),
    ('Simulation/CityBulletins.swift','CityTopic','feed'),('Simulation/Ecology.swift','WeatherKind',''),
    ('Region/GroundPanel.swift','Layer','')]:
    body=(resources.parent/file).read_text().split('enum '+typ+':',1)[1].split('{',1)[1].split('}',1)[0]
    rows=re.findall(r'^\s*case\s+([a-zA-Z, ]+)$',body,re.M)
    assert rows,typ
    names.update(prefix+item.strip() for row in rows for item in row.split(','))
for typ in ['Cover','Deposit']:
    block=(resources.parent/'Region'/'SurfaceAtlas.swift').read_text().split('enum '+typ+':',1)[1]
    cases=re.search(r'case ([a-zA-Z,]+)',block).group(1).split(',')
    names.update(typ.lower()+str(i) for i in range(len(cases)))
missing=sorted(n for n in names if 'world.'+n.lower() not in keys)
assert not missing,missing
print(f"Literal and derived UI keys covered {len(names)}")
# Live traffic uses the indexed motor library in addition to Fleet.mesh.
motor=(resources/'Motors.mesh').read_bytes()
catalogue=(resources.parent/'Vehicles'/'VehicleCatalogue.swift').read_text()
vehicles=re.findall(r'^\s*case ([a-zA-Z0-9,]+)',catalogue.split('enum VehicleModel:',1)[1].split('var fixedWing:',1)[0],re.M)
models=','.join(vehicles).split(',')
levels=4*len(models)
tag,vertex_bytes,index_bytes=struct.unpack_from('<III',motor)
header=(3+levels*2)*4
version=int(re.search(r'version:UInt32 = (0x[\da-f]+)',(resources.parent/'Vehicles'/'MotorPool.swift').read_text()).group(1),16)
assert tag==version and vertex_bytes%16==index_bytes%4==0
assert len(motor)==header+vertex_bytes+index_bytes
counts=struct.unpack_from('<'+'I'*levels,motor,12)
bases=struct.unpack_from('<'+'I'*levels,motor,12+levels*4)+(vertex_bytes//16,)
assert bases[0]==0
# Inspect the exact 16-byte GPU representation, including the extra
# 32 m tiles used by wide bodies. Equal positions at different joints may
# separate when animated, so report those independently of rigid slivers.
def unpack_vertex(position):
    x,y,z=struct.unpack_from('<3h',motor,position)
    joint=struct.unpack_from('<I',motor,position+12)[0]>>8
    if 64<=joint<1024:
        tile=joint-64
        x+=(tile%3-1)*65536
        y+=(tile//3%3-1)*65536
        z+=(tile//9%3-1)*65536
        joint=tile//27
    assert joint<=34 or joint>=1024
    return x,y,z,joint
def area_zero(a,b,c):
    x,y,z=b[0]-a[0],b[1]-a[1],b[2]-a[2]
    u,v,w=c[0]-a[0],c[1]-a[1],c[2]-a[2]
    return x*v==y*u and y*w==z*v and z*u==x*w
at=header+vertex_bytes
rigid_slivers=moving_seams=0
for i,n in enumerate(counts):
    capacity=bases[i+1]-bases[i]
    assert n>0 and n%3==0 and 0<capacity<=65535
    triangles=struct.unpack_from('<'+str(n)+'H',motor,at)
    assert max(triangles)<capacity,(models[i//4],i%4)
    table=[unpack_vertex(header+16*j) for j in range(bases[i],bases[i+1])]
    count=0
    for j in range(0,n,3):
        a,b,c=table[triangles[j]],table[triangles[j+1]],table[triangles[j+2]]
        if area_zero(a,b,c):
            if a[3]==b[3]==c[3]:count+=1
            else:moving_seams+=1
    if count: print(f"{models[i//4]} LOD {i%4} • {count} zero-area rigid faces")
    rigid_slivers+=count
    at+=2*(n+n%2)
assert at==len(motor)
print(f"Packed audit • {rigid_slivers} zero-area rigid faces • {moving_seams} collapsed articulated faces at rest")
assert rigid_slivers==0, "Packed fleet contains invisible rigid triangles"
print(f"Motor archive {len(models)} bodies / {levels} LOD meshes / {bases[-1]} vertices / {sum(counts)//3} faces")
art=resources/'Catalogue'
thumbs=list(art.glob('*.png'))
radio={'voiceGSM','packetUMTS','urbanNR','satelliteEarth','municipalWiFi'}
assert {x.name for x in art.glob('telecom-*.png')}=={'telecom-'+x+'.png' for x in radio}
assert all('world.'+x.lower() in keys for x in radio)
for name in models:
    assert any(art.glob('fleet-'+name+'-*.png')),name
for tile in thumbs:
    png=tile.read_bytes()
    assert png.startswith(b'\x89PNG\r\n\x1a\n') and min(struct.unpack_from('>II',png,16))>=192,tile
    assert png.endswith(b'IEND\xaeB\x60\x82'),tile
print(f"Catalogue {len(thumbs)} PNG previews, including all vehicle models")

# Compile a temporary offline scanner. For generated assets use the same
# testable product as Swift Testing, without rebuilding or mutating it.
def fingerprint(path):
    digest=hashlib.sha256()
    with path.open('rb') as stream:
        for part in iter(lambda:stream.read(1<<20),b''):digest.update(part)
    return digest.hexdigest()

expanded=args.procedural or args.strict or args.products is not None
with tempfile.TemporaryDirectory(prefix='felicity-asset-audit-') as scratch:
    work=pathlib.Path(scratch)
    executable=work/'scanner'
    command=['xcrun','swiftc','-target','arm64-apple-macosx27.0','-swift-version','6','-O']
    if expanded:
        products=(args.products or root/'.build/release').resolve()
        objects=list((products/'ExecutableModules').glob('Felicity-*-testable.o'))
        if len(objects)!=1:
            raise SystemExit('Expected one Felicity testable object. Run swift test -c release --disable-xctest first or set --products.')
        # SwiftPM looks for Bundle.module next to the host executable.
        # The standalone scanner runs outside Products/Release.
        for bundle in products.glob('Felicity_*.bundle'):
            (work/bundle.name).symlink_to(bundle, target_is_directory=True)
        archive_id=fingerprint(objects[0])
        maps=products.parent.parent/'Intermediates.noindex'/'GeneratedModuleMaps'
        command+=['-D','FEL_RUNTIME','-I',str(products)]
        for target in ['CivicCore','FelCodec']:
            command+=['-Xcc','-fmodule-map-file='+str(maps/(target+'.modulemap'))]
        command+=[str(objects[0])]+[str(products/(n+'.o')) for n in ['CivicCore','FelCodec','FelicityContracts']]
        command+=['-lc++','-licucore','-lz','-lcompression']
    command+=['Scripts/asset-audit.swift','-o',str(executable)]
    subprocess.run(command,cwd=root,check=True)
    (work/'names.json').write_text(json.dumps(dict(fleet=fleet,motors=models)))
    subprocess.run([executable,work/'names.json',work/'scan.json'],cwd=root,check=True)
    audit=json.loads((work/'scan.json').read_text())
audit['format']=1
audit['procedural']=expanded
audit['inputs']={p.name:fingerprint(p) for p in
                 [resources/'Motors.mesh',resources/'Fleet.mesh',textures/'sources.json',
                  root/'Sources/FelicityContracts/Specs/budgets.json']}
if expanded:
    if fingerprint(objects[0])!=archive_id:
        raise SystemExit('Testable product changed during audit. Retry when the build is complete.')
    audit['inputs']['Felicity-testable.o']=archive_id

def summarize(records):
    levels=[row for item in records for row in item['levels']]
    result={key:sum(row[key] for row in levels) for key in [
        'triangles','duplicateFaces','slivers','nonManifoldEdges','densityWarnings',
        'embeddedShellCandidates','embeddedSheetCandidates','truncated']}
    result.update(assets=len(records),levels=len(levels),
                  overBudget=sum(bool(row['overBudget']) for row in levels),
                  overBudgetModels=sum(any(row['overBudget'] for row in item['levels']) for item in records),
                  missingLevels=sum(len(item['levels'])<4 for item in records),
                  invalidChains=sum(not item['validChain'] for item in records),
                  needingReview=sum(bool(item['findings']) for item in records))
    return result

for item in audit['assets']:
    limits=catalog[item['category']]['triangles']
    findings=[]
    chain=[row['triangles'] for row in item['levels']]
    item['validChain']=len(chain)==4 and min(chain)>0 and all(a>b for a,b in zip(chain,chain[1:]))
    if len(chain)!=4:findings.append('missingLevels')
    if not all(a>b for a,b in zip(chain,chain[1:])):findings.append('nonDecreasingLevels')
    if min(chain)==0:findings.append('emptyLevel')
    for level,row in enumerate(item['levels']):
        row['limit']=limits[level]
        row['overBudget']=max(0,row['triangles']-limits[level])
        for key in ['overBudget','duplicateFaces','slivers','nonManifoldEdges','densityWarnings',
                    'embeddedShellCandidates','embeddedSheetCandidates','truncated']:
            if row[key]:findings.append('L%d.%s'%(level,key))
    item['findings']=findings
audit['summary']=summarize(audit['assets'])
audit['categories']={name:summarize([i for i in audit['assets'] if i['category']==name])
                     for name in sorted({item['category'] for item in audit['assets']})}
audit['groups']={}
for name in sorted({i['source'] for i in audit['assets']}):
    group=[i for i in audit['assets'] if i['source']==name]
    stats=audit['groups'][name]=summarize(group)
    print('{:<14} {assets:3d} models / {levels:3d} levels | {overBudget} over cap | {invalidChains} incomplete or nondecreasing chains | '
          '{duplicateFaces} duplicates | {embeddedShellCandidates} closed and {embeddedSheetCandidates} open enclosure candidates'.format(name,**stats))
    worst=max(group,key=lambda a:a['levels'][0]['overBudget'])
    if worst['levels'][0]['overBudget']:
        print('  Largest L0 overrun: {} • {} > {}'.format(worst['name'],worst['levels'][0]['triangles'],worst['levels'][0]['limit']))

table=audit['textures']
assert [t['file'] for t in table]==[s['file'] for s in sources]+['StencilAtlas']
audit['logicalTextureBytes']=sum(t['logicalBytes'] for t in table)
audit['materialFileBytes']=total
audit['previewCount']=len(thumbs)
audit['largestPreviewRGBA8Bytes']=max(math.prod(struct.unpack_from('>II',p.read_bytes(),16))*4 for p in thumbs)
audit['textureFindings']=[]
if not audit.get('heapBytes'):
    audit['textureFindings'].append('noMetalDevice')
    print('No Metal device. Logical mip bytes only.')
else:
    print('Metal heap plan ({}) • {:,.0f} logical mip bytes / {:,.0f} planned / {:,.0f} pool limit'.format(
          audit['device'],audit['logicalTextureBytes'],audit['heapBytes'],audit['heapLimit']))
    if audit['heapBytes']>audit['heapLimit']:audit['textureFindings'].append('texturePoolExceeded')

# These are actual per-species texture references in World.metal. Count
# shared bark once per logical asset but only once in the global heap plan.
audit['treeMaterialReferences']={}
for name,indices in [('broadleaf',[24,25,26,27,28]),('conifer',[24,25,29,30])]:
    size=sum(table[i]['logicalBytes'] for i in indices)
    limit=catalog['tree']['textureKiB']*1024
    audit['treeMaterialReferences'][name]=dict(slots=indices,logicalBytes=size,cap=limit)
    if size>limit:audit['textureFindings'].append(name+'TextureOverrun')
    print(f'{name} material references • {size:,} logical mip bytes / {limit:,} cap')

audit['diagnosticsClear']=not audit['summary']['needingReview'] and not audit['textureFindings']
print('Geometry review • {needingReview} / {assets} models flagged • {truncated} level checks ran out of ray budget'.format(**audit['summary']))
print('Class budgets • {overBudgetModels} models with {overBudget} over-budget levels • {missingLevels} missing LOD chains'.format(**audit['summary']))
if not expanded:print('Packed assets only. Use --procedural for the generated catalogue.')
if not audit['diagnosticsClear']:
    print('Lean asset diagnostics found violations. See --report FILE for model names and per-level findings.')
if args.report:
    args.report.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile('w',dir=args.report.parent,delete=False) as out:
        json.dump(audit,out,ensure_ascii=False,sort_keys=True,indent=2)
        out.write('\n')
    pathlib.Path(out.name).replace(args.report)
if args.csv:
    # Keep the four expected levels in fixed columns, including absent levels.
    # A blank cell is missing data. Zero is a measured value.
    columns=['来源','模型','类别','字节','需要复核','四档递减','超额档数','超额面数合计']
    columns += [f'L{i} {label}' for i in range(4) for label in ('三角面','上限','超额')]
    features={'duplicateFaces':'重复面','nonManifoldEdges':'非流形边','slivers':'极小面',
              'densityWarnings':'密度提醒','embeddedShellCandidates':'内壳候选',
              'embeddedSheetCandidates':'内片候选','truncated':'检查未完成'}
    args.csv.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile('w',encoding='utf-8-sig',newline='',dir=args.csv.parent,delete=False) as out:
        sheet=csv.writer(out)
        sheet.writerow(columns+list(features.values())+['复核项'])
        def excess(item):
            return sum(row['overBudget'] for row in item['levels'])
        for item in sorted(audit['assets'],key=lambda a:(-excess(a),a['source'],a['name'])):
            levels=item['levels']
            row=[item['source'],item['name'],item['category'],item['bytes'],
                 int(bool(item['findings'])),int(item['validChain']),
                 sum(bool(level['overBudget']) for level in levels),excess(item)]
            for i in range(4):
                row += [levels[i][k] for k in ('triangles','limit','overBudget')] if i<len(levels) else [None]*3
            sheet.writerow(row+[sum(level[k] for level in levels) for k in features]+[' | '.join(item['findings'])])
    pathlib.Path(out.name).replace(args.csv)
if args.strict and not audit['diagnosticsClear']:raise SystemExit(2)
