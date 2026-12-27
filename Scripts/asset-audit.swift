// Offline only. No source mesh, texture, material table or cached object is modified.
import Foundation
import ImageIO
import Metal
import simd
#if FEL_RUNTIME
import FelicityContracts
@testable import Felicity
#endif

private typealias Point = SIMD3<Float>
private typealias Face = SIMD3<Int32>

private struct Metrics: Codable {
    var triangles = 0, weldedVertices = 0, duplicateFaces = 0, slivers = 0
    var boundaryEdges = 0, nonManifoldEdges = 0, windingConflicts = 0
    var surfaceM2: Double = 0
    var components = 0, closed = 0, embeddedShellCandidates = 0, embeddedSheetCandidates = 0
    var densityWarnings = 0, animatedComponents = 0
    var truncated = false
    var duplicateExamples = [Int](), embeddedExamples = [Int]()
}

private struct Island {
    var low = Point(repeating: .infinity), high = Point(repeating: -.infinity)
    var faces = [Int]()
    var open = false, moving = false
    var area: Double = 0
    var joint: Int32?
    var span: Float {simd_reduce_max(high-low)}
}

private struct Edge {
    var first: Int
    var forward: Bool
    var uses = 1
}

/// Weld positions to a 10 micrometre grid. Keep independently animated
/// surfaces separate even if they meet in the reference pose.
private struct ShellScanner {
    var points = [Point](), joints = [Int32](), faces = [Face]()
    var ids = [SIMD4<Int32>:Int32]()
    var edges = [UInt64:Edge]()
    var sets = [Int](), areas = [Double]()
    var unique = Set<Face>()
    var metrics = Metrics()

    mutating func vertex(_ p:Point, _ joint:Int32) -> Int32 {
        precondition(all(abs(p) .< Point(repeating:100_000)), "Nonfinite or misplaced geometry")
        let grid = (p*100_000).rounded(.toNearestOrAwayFromZero)
        precondition(simd_reduce_max(abs(grid)) < 2_147_483_648, "Vertex outside welding grid")
        let key = SIMD4(Int32(grid.x),Int32(grid.y),Int32(grid.z),joint)
        if let found=ids[key] {return found}
        let n = Int32(points.count)
        ids[key] = n
        points.append(p)
        joints.append(joint)
        return n
    }

    mutating func root(_ index:Int) -> Int {
        var i=index
        while sets[i] != i {
            let next=sets[i]
            sets[i]=sets[next]
            i=next
        }
        return i
    }

    mutating func triangle(_ a:Int32,_ b:Int32,_ c:Int32) {
        let i=faces.count
        faces.append(Face(a,b,c))
        let p=points[Int(a)], q=points[Int(b)], r=points[Int(c)]
        let area=Double(length(cross(q-p,r-p))) * 0.5
        let lo=min(a,b,c), hi=max(a,b,c)
        if !unique.insert(Face(lo,a+b+c-lo-hi,hi)).inserted {
            metrics.duplicateFaces+=1
            if metrics.duplicateExamples.count<6 {metrics.duplicateExamples.append(i)}
        }
        if area<1e-8 {metrics.slivers+=1}
        areas.append(area)
        metrics.surfaceM2+=area
        sets.append(i)
        for (x,y) in [(a,b),(b,c),(c,a)] where x != y {
            let id=UInt64(min(x,y))<<32 | UInt64(max(x,y))
            if var edge=edges[id] {
                let r1=root(i),r2=root(edge.first)
                if r1 != r2 {sets[r1]=r2}
                if edge.uses==1 && edge.forward == (x<y) {metrics.windingConflicts+=1}
                edge.uses+=1
                edges[id]=edge
            } else {edges[id]=Edge(first:i,forward:x<y)}
        }
    }

    private func inside(_ origin:Point,_ shell:Island) -> Bool {
        for direction:Point in [[1,0.043,0.271],[0.313,1,0.127],[0.035,0.139,1]] {
            var hits=0
            for i in shell.faces {
                let f=faces[i], a=points[Int(f.x)]
                let u=points[Int(f.y)]-a, v=points[Int(f.z)]-a
                let h=cross(direction,v)
                let d=dot(u,h)
                if abs(d)<1e-10 {continue}
                let s=origin-a, w=dot(s,h)/d
                if w<0 || w>1 {continue}
                let q=cross(s,u), z=dot(direction,q)/d
                if z>=0 && w+z<=1 && dot(v,q)/d>0 {hits+=1}
            }
            if hits.isMultiple(of:2) {return false}
        }
        return true
    }

    mutating func finish() -> Metrics {
        metrics.weldedVertices=points.count
        metrics.triangles=faces.count
        var index=[Int:Int](), islands=[Island]()
        var memberships=[Int]()
        for (i,f) in faces.enumerated() {
            let r=root(i)
            if index[r]==nil {index[r]=islands.count;islands.append(Island())}
            let g=index[r]!
            memberships.append(g)
            islands[g].faces.append(i)
            islands[g].area+=areas[i]
            for vertex in [Int(f.x), Int(f.y), Int(f.z)] {
                let p=points[vertex]
                islands[g].low=simd_min(islands[g].low,p)
                islands[g].high=simd_max(islands[g].high,p)
                if islands[g].joint == nil {islands[g].joint=joints[vertex]}
                if islands[g].joint != joints[vertex] {islands[g].moving=true}
            }
        }
        for edge in edges.values where edge.uses != 2 {
            islands[memberships[edge.first]].open=true
            if edge.uses==1 {metrics.boundaryEdges+=1} else {metrics.nonManifoldEdges+=1}
        }
        for shell in islands {
            if shell.moving {metrics.animatedComponents+=1}
            if !shell.open {metrics.closed+=1}
            if shell.faces.count>=22 {
                var local=Set<Int32>()
                for i in shell.faces {
                    let f=faces[i]
                    local.insert(f.x);local.insert(f.y);local.insert(f.z)
                }
                if Double(local.count)>max(64,shell.area*2048) {metrics.densityWarnings+=1}
            }
        }
        metrics.components=islands.count
        // Conservative broad phase. Only test smaller components whose entire
        // bounding box is strictly inside a closed component on the same joint.
        // A budget stop is visible in the output, never counted as a clean scan.
        let sorted=islands.sorted {
            $0.span==$1.span ? $0.faces[0]<$1.faces[0] : $0.span>$1.span
        }
        var marked=Set<Int>(), budget=3_000_000
        for (j,outer) in sorted.enumerated() where !outer.open && !outer.moving && outer.faces.count>=4 {
            for i in (j+1)..<sorted.count {
                budget-=1
                if budget<0 {metrics.truncated=true;return metrics}
                let inner=sorted[i]
                guard !inner.moving, inner.joint==outer.joint,
                      simd_reduce_min(inner.low-outer.low)>1e-5,
                      simd_reduce_min(outer.high-inner.high)>1e-5, !marked.contains(i) else {continue}
                let samples=[inner.faces[0],inner.faces[inner.faces.count/2],inner.faces.last!]
                var pass=true
                for k in samples {
                    budget-=3*outer.faces.count
                    if budget<0 {metrics.truncated=true;return metrics}
                    let f=faces[k]
                    if !inside((points[Int(f.x)]+points[Int(f.y)]+points[Int(f.z)])/3,outer) {pass=false;break}
                }
                if pass {
                    marked.insert(i)
                    if inner.open {metrics.embeddedSheetCandidates+=1} else {metrics.embeddedShellCandidates+=1}
                    if metrics.embeddedExamples.count<6 {metrics.embeddedExamples.append(inner.faces[0])}
                }
            }
        }
        return metrics
    }
}

private func checkScanner() {
    func tetrahedron(_ mesh: inout ShellScanner, _ corner:Point,_ span:Float,_ joint:Int32=0) {
        let a=mesh.vertex(corner,joint), b=mesh.vertex(corner+Point(span,0,0),joint)
        let c=mesh.vertex(corner+Point(0,span,0),joint), d=mesh.vertex(corner+Point(0,0,span),joint)
        mesh.triangle(a,c,b);mesh.triangle(a,b,d);mesh.triangle(a,d,c);mesh.triangle(b,c,d)
    }
    var probe=ShellScanner()
    tetrahedron(&probe,.zero,10)
    tetrahedron(&probe,Point(repeating:1),1)
    tetrahedron(&probe,Point(repeating:5),1) // inside AABB, outside tetrahedron
    tetrahedron(&probe,Point(repeating:2.5),0.2,17) // separate joint
    let enclosed=probe.finish()
    precondition(enclosed.closed==4 && enclosed.embeddedShellCandidates==1 && !enclosed.truncated)
    var interior=ShellScanner()
    tetrahedron(&interior,.zero,8)
    let u=interior.vertex([1,1,1],0),v=interior.vertex([2,1,1],0),w=interior.vertex([1,2,1],0)
    interior.triangle(u,v,w)
    let sheet=interior.finish()
    precondition(sheet.embeddedSheetCandidates==1 && sheet.boundaryEdges==3)
    var duplicate=ShellScanner()
    tetrahedron(&duplicate,.zero,1)
    duplicate.triangle(0,2,1)
    let bad=duplicate.finish()
    precondition(bad.duplicateFaces==1 && bad.nonManifoldEdges==3)
}

private struct Asset: Codable {
    var source, name, category: String
    var levels: [Metrics]
    var bytes: Int
}

private struct Texture: Codable {
    var file, format: String
    var width, height, mipLevels, logicalBytes: Int
    var heapBytes: Int?
}
private struct Inspection: Codable {
    var assets = [Asset]()
    var textures = [Texture]()
    var device: String?
    var heapLimit: Int?
    var heapBytes: Int?

    mutating func materials(_ folder:URL) throws {
        struct Entry: Decodable {let file:String}
        let manifest=try JSONDecoder().decode([Entry].self,from:Data(contentsOf:folder.appendingPathComponent("sources.json")))
        let gpu=MTLCreateSystemDefaultDevice()
        device=gpu?.name
        var largest=0, total=0
        for (i,name) in (manifest.map(\.file)+["StencilAtlas"]).enumerated() {
            var width=512, height=512
            if name != "StencilAtlas" {
                let path=folder.appendingPathComponent(name)
                guard let source=CGImageSourceCreateWithURL(path as CFURL,nil),
                      let attrs=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
                      let w=attrs[kCGImagePropertyPixelWidth] as? Int,
                      let h=attrs[kCGImagePropertyPixelHeight] as? Int,
                      (1...16384).contains(w),(1...16384).contains(h) else {fatalError("Invalid texture \(name)")}
                width=w;height=h
            }
            // Match Materials.targetFormat and its stochastic stencil atlas.
            let pixel:MTLPixelFormat, bytes:Int, label:String
            if name.hasSuffix(".hdr") {pixel = .rgb9e5Float; bytes=4; label="RGB9E5"}
            else if name == "StencilAtlas" || name.contains("_alpha_") {pixel = .r8Unorm; bytes=1; label="R8"}
            else if name.contains("_arm_") || name.contains("_nor_gl_") && ![1,4,7,10].contains(i) {
                pixel = .rg8Unorm; bytes=2; label="RG8"
            } else {pixel = .bgra8Unorm; bytes=4; label="BGRA8"}
            let spec=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:pixel,width:width,height:height,mipmapped:true)
            spec.usage=bytes<4 && name != "StencilAtlas" ? [.shaderRead,.shaderWrite]:.shaderRead
            spec.storageMode = .private
            var logical=0
            for level in 0..<spec.mipmapLevelCount {logical+=max(1,width>>level)*max(1,height>>level)*bytes}
            var heap:Int?
            if let req=gpu?.heapTextureSizeAndAlign(descriptor:spec) {
                precondition(req.size>0 && req.align>0)
                let allocated=(req.size+req.align-1) & ~(req.align-1)
                largest=max(largest,req.align)
                total+=allocated
                heap=allocated
            }
            textures.append(Texture(file:name,format:label,width:width,height:height,mipLevels:spec.mipmapLevelCount,
                                    logicalBytes:logical,heapBytes:heap))
        }
        if let gpu {
            heapBytes=total+largest
            #if FEL_RUNTIME
            let cap=try Capacity(physicalBytes:ProcessInfo.processInfo.physicalMemory,workingSetBytes:gpu.recommendedMaxWorkingSetSize)
            heapLimit=cap[.textures]<<20
            #else
            let ram=Int(ProcessInfo.processInfo.physicalMemory>>20)
            let working=Int(gpu.recommendedMaxWorkingSetSize>>20)
            heapLimit=(min(ram*3/8,working/2,12288)/64*9)<<20
            #endif
        }
    }

    mutating func fleet(_ root:URL, names:[String]) throws {
        let archive=try Data(contentsOf:root.appendingPathComponent("Fleet.mesh"),options:.mappedIfSafe)
        archive.withUnsafeBytes { raw in
            var at=0
            for (k,name) in names.enumerated() {
                let start=at
                var levels=[Metrics]()
                for _ in 0..<4 {
                    let n=Int(raw.loadUnaligned(fromByteOffset:at,as:UInt32.self))
                    at+=4
                    precondition(n>0 && n%3==0 && n<=(raw.count-at)/16)
                    var mesh=ShellScanner(), ids=[Int32]()
                    for j in 0..<n {
                        let point=raw.loadUnaligned(fromByteOffset:at+16*j,as:SIMD4<Float>.self)
                        ids.append(mesh.vertex(Point(point.x,point.y,point.z),0))
                    }
                    for j in stride(from:0,to:n,by:3) {mesh.triangle(ids[j],ids[j+1],ids[j+2])}
                    at+=16*n
                    levels.append(mesh.finish())
                }
                assets.append(Asset(source:"Fleet.mesh",name:name,category:k==4 ? "citizen":"vehicle",levels:levels,bytes:at-start))
            }
            precondition(at==raw.count)
        }
    }

    mutating func motors(_ root:URL, names:[String]) throws {
        let archive=try Data(contentsOf:root.appendingPathComponent("Motors.mesh"),options:.mappedIfSafe)
        archive.withUnsafeBytes { raw in
            let levels=names.count*4
            func number(_ i:Int)->Int {Int(raw.loadUnaligned(fromByteOffset:i*4,as:UInt32.self))}
            let offset=(3+2*levels)*4, bytes=number(1)
            var at=offset+bytes
            precondition(at+number(2)==raw.count && bytes%16==0)
            for (id,name) in names.enumerated() {
                var scans=[Metrics](), size=0
                for k in 0..<4 {
                    let i=id*4+k, count=number(3+i)
                    let base=number(3+levels+i)
                    let end=i+1==levels ? bytes/16:number(4+levels+i)
                    precondition(count>0 && count%3==0 && count<=(raw.count-at)/2 && base<end && end<=bytes/16)
                    var mesh=ShellScanner(), ids=[Int32]()
                    for index in base..<end {
                        let o=offset+index*16
                        var joint=Int32(raw.loadUnaligned(fromByteOffset:o+12,as:UInt32.self)>>8)
                        var point=Point.zero
                        var page=joint-64
                        for axis in 0..<3 {
                            let value=raw.loadUnaligned(fromByteOffset:o+axis*2,as:Int16.self)
                            point[axis]=Float(value)/2048
                            if (64..<1024).contains(joint) {point[axis]+=Float(page%3-1)*32;page/=3}
                        }
                        if (64..<1024).contains(joint) {joint=page}
                        ids.append(mesh.vertex(point,joint))
                    }
                    func idAt(_ j:Int)->Int32 {ids[Int(raw.loadUnaligned(fromByteOffset:at+2*j,as:UInt16.self))]}
                    for j in stride(from:0,to:count,by:3) {mesh.triangle(idAt(j),idAt(j+1),idAt(j+2))}
                    scans.append(mesh.finish())
                    size+=(end-base)*16+(count+count%2)*2
                    at+=(count+count%2)*2
                }
                assets.append(Asset(source:"Motors.mesh",name:name,category:"vehicle",levels:scans,bytes:size))
            }
            precondition(at==raw.count)
        }
    }

    #if FEL_RUNTIME
    mutating func exterior(_ source:String,_ name:String,_ category:String,_ model:Exterior) {
        var scans=[Metrics]()
        let proxy=model.farProxy
        let levels=[model.vertices,model.envelope+model.features,model.envelope,proxy]
        for vertices in levels {
            precondition(vertices.count%3==0)
            var mesh=ShellScanner()
            for j in stride(from:0,to:vertices.count,by:3) {
                let a=mesh.vertex(vertices[j].xyz3,0)
                let b=mesh.vertex(vertices[j+1].xyz3,0)
                let c=mesh.vertex(vertices[j+2].xyz3,0)
                mesh.triangle(a,b,c)
            }
            scans.append(mesh.finish())
        }
        assets.append(Asset(source:source,name:name,category:category,levels:scans,bytes:(model.count+proxy.count)*16))
    }

    mutating func catalogue() {
        for item in BuildingAsset.catalogue {
            let cat = item.use == .stadium || item.use == .airport || item.use == .operaHouse ? "landmark"
                : item.floors <= 3 ? "low":item.floors <= 9 ? "medium":"high"
            exterior("BuildingAsset",item.id,cat,Exterior(BuildingForm(item)))
        }
        for part in CampusUnit.allCases where !part.shared {
            exterior("CampusUnit",part.artwork,"landmark",Exterior(BuildingForm(part)))
        }
        for part in WharfKind.allCases {exterior("WharfKind",part.rawValue,"landmark",Exterior(wharf:part))}
        for part in SeaHull.allCases {
            for loaded in [false,true] {
                exterior("SeaHull",part.rawValue+(loaded ? "-laden":"-empty"),"vehicle",Exterior(hull:part,loaded:loaded))
            }
        }
        for kind in StreetMesh.allCases {
            var scans=[Metrics](), size=0
            for level in 0...3 {
                var source=PersonMesh()
                source.build(kind,level:level)
                size+=source.vertices.count*MemoryLayout<WalkVertex>.stride+source.indices.count*4
                var mesh=ShellScanner()
                let keys=source.vertices.map {mesh.vertex($0.p.xyz3,Int32($0.n.w))}
                precondition(source.indices.count%3==0)
                for i in stride(from:0,to:source.indices.count,by:3) {
                    let tri=source.indices[i..<(i+3)]
                    mesh.triangle(keys[Int(tri[i])],keys[Int(tri[i+1])],keys[Int(tri[i+2])])
                }
                scans.append(mesh.finish())
            }
            let cat = !kind.prop ? "citizen" : kind.rawValue < StreetMesh.buggy.rawValue ? "vehicle":"prop"
            assets.append(Asset(source:"StreetMesh",name:String(describing:kind),category:cat,levels:scans,bytes:size))
        }
    }
    #endif
}

private struct Lists: Decodable {var fleet,motors:[String]}
private func inspect() throws {
    checkScanner()
    let args=CommandLine.arguments
    let names=try JSONDecoder().decode(Lists.self,from:Data(contentsOf:URL(fileURLWithPath:args[1])))
    let source=URL(fileURLWithPath:"Sources/Felicity/Resources")
    var report=Inspection()
    try report.materials(source.appendingPathComponent("Materials"))
    try report.fleet(source,names:names.fleet)
    try report.motors(source,names:names.motors)
    #if FEL_RUNTIME
    precondition(VehicleModel.allCases.map(\.rawValue)==names.motors)
    report.catalogue()
    #endif
    let encoder=JSONEncoder()
    encoder.outputFormatting=[.sortedKeys]
    try encoder.encode(report).write(to:URL(fileURLWithPath:args[2]),options:.atomic)
}
try inspect()
