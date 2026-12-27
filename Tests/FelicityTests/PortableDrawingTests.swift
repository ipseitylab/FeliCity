import Foundation
import Testing
import Metal
import simd
@testable import Felicity

struct PortableDrawingTests {
    func tetrahedron(_ radius:Float=1)->Data {
        var result=Data()
        let a=V3(-radius,0,-radius),b=V3(radius,0,-radius),c=V3(0,0,radius),top=V3(0,radius,0)
        for point in [a,b,c,a,top,b,b,top,c,a,c,top] {
            withUnsafeBytes(of:point){result.append(contentsOf:$0.prefix(12))}
        }
        return result
    }
    func sample()throws->Drawing {
        let parts=[
            ObjectSite(kind:.customModel,point:[2,4],height:1,yaw:0.4,size:2,color:0x136ac4,mesh:2,flipped:true),
            ObjectSite(kind:.lamp,point:[12,0],size:4),
            ObjectSite(kind:.customModel,point:[18,6],size:0.7,mesh:0),
            ObjectSite(kind:.customModel,point:[27,2],mesh:1)
        ]
        return try Drawing.capture(parts,at:[2,4],day:70,id:"test.highlights",
            art:[tetrahedron(1),tetrahedron(2),tetrahedron(2)],names:["A.gltf","B.usda","C.json"])
    }

    @Test func selfContainedFileAndHistory()throws {
        let drawing=try sample()
        #expect(drawing.version==4 && drawing.models.count==2)
        let file=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).felbp")
        let save=file.appendingPathExtension("fel")
        defer{try? FileManager.default.removeItem(at:file);try? FileManager.default.removeItem(at:save)}
        try drawing.encoded().write(to:file,options:.atomic)
        let loaded=try Drawing.read(file)
        #expect(try loaded.encoded()==drawing.encoded())
        var city=City(land:flatLab(),plan:Plan())
        city.art=[tetrahedron(1)];city.decor.names=["Local.gltf"]
        let edit=try loaded.installation(in:city,at:[50,60],angle:.pi/2,day:37,mirror:true)
        #expect(city.decor.sites.isEmpty && city.art.count==1)
        #expect(edit.models?.entries.count==1 && edit.bytes>city.art[0].count)
        var history=History()
        try history.push(edit)
        let installed=edit.apply(&city,reverse:false)
        #expect(installed && city.decor.sites.count==4)
        let sites=city.decor.sites
        #expect(sites.map(\.mesh)==[1,0,0,1] && sites[0].flipped==false && sites[2].flipped==true)
        #expect(sites[0].color==0x136ac4 && sites[0].height==1 && sites[0].size==2)
        #expect(distance(sites[1].point,[54,50])<0.001)
        #expect(city.decor.names==["Local.gltf","C.json"])
        try WorldFile.write(city,to:save)
        let reloaded=try WorldFile.read(save)
        #expect(reloaded.art==city.art && reloaded.decor.sites==sites && reloaded.decor.names==city.decor.names)
        let undone=history.move(&city,undo:true)
        #expect(undone && city.decor.sites.isEmpty && city.art==[tetrahedron(1)] && city.decor.names==["Local.gltf"])
        let redone=history.move(&city,undo:false)
        #expect(redone && city.art.count==2 && city.decor.sites==sites)
        let again=try loaded.installation(in:city,at:[-12,34],angle:0,day:0,mirror:false)
        #expect(again.models==nil)
    }

    @Test func legacyLimitDoesNotTruncateEmbeddedGeometry()throws {
        var mesh=Data()
        for z in 0..<32 {
            for x in 0..<32 {
                let p=V3(Float(x),0,Float(z)),u=p+V3(1,0,0),v=p+V3(0,0,1)
                for q in [p,v,u,u,v,p+V3(1,0,1)] {
                    withUnsafeBytes(of:q){mesh.append(contentsOf:$0.prefix(12))}
                }
            }
        }
        let model=ObjectSite(kind:.customModel,point:.zero)
        let pack=try Drawing.capture([model],at:.zero,day:0,id:"test.large",art:[mesh],names:["grid"])
        let bytes=try pack.encoded()
        #expect(bytes.count>Drawing.smallLimit && bytes.count<=Drawing.fileLimit)
        let loaded=try Drawing.load(bytes)
        #expect(loaded.models.first?.data==mesh)
        let command=try loaded.installation(in:City(land:flatLab(),plan:Plan()),at:.zero,angle:0,day:1,mirror:false)
        var tiny=History(cap:mesh.count)
        #expect(throws:(any Error).self){try tiny.push(command)}
        #expect(!tiny.canUndo && tiny.bytes==0)
    }

    @Test func boundedAndVerified()throws {
        let drawing=try sample()
        var data=try drawing.encoded()
        data[data.count-35] ^= 1
        #expect(throws:(any Error).self){try Drawing.load(data)}
        #expect(throws:(any Error).self){try Drawing.load(data.prefix(16))}
        #expect(throws:(any Error).self){try Drawing.load(JSONEncoder().encode(drawing))}
        #expect(throws:(any Error).self){try Drawing.load(Data(repeating:32,count:64<<10))}
        var bad=drawing
        bad.models[0]=EmbeddedModel(name:"A",data:Data(repeating:0,count:36))
        #expect(throws:(any Error).self){try Drawing.load(bad.encoded())}
        bad=drawing;bad.operations[0].model=Int.max
        #expect(throws:(any Error).self){try Drawing.load(bad.encoded())}
        bad=drawing;bad.models[1]=bad.models[0]
        #expect(throws:(any Error).self){try Drawing.load(bad.encoded())}
        bad=drawing;bad.models[1]=EmbeddedModel(name:"../escape",data:drawing.models[1].data)
        #expect(throws:(any Error).self){try Drawing.load(bad.encoded())}
        var city=City(land:flatLab(),plan:Plan())
        city.art=(0..<24).map{tetrahedron(Float($0+3))};city.decor.names=(0..<24).map{String($0)}
        #expect(throws:(any Error).self){try drawing.installation(in:city,at:.zero,angle:0,day:0,mirror:false)}
        #expect(city.art.count==24 && city.decor.sites.isEmpty)
    }

    @Test @MainActor func placementRollbackAndReuse()async throws {
        let studio=try Studio(#require(MTLCreateSystemDefaultDevice()))
        studio.chooseDetailTool(.prefab)
        studio.blueprint=try Drawing.load(sample().encoded())
        let start=studio.history.cursor
        #expect(throws:(any Error).self){try studio.placeDetails([16380,150])}
        #expect(studio.city.art.isEmpty && studio.history.cursor==start)
        studio.overrideCollision=true
        try studio.placeDetails([1200,1300]);try await studio.waitForEdits()
        #expect(studio.city.art.count==2 && studio.city.decor.sites.count==4)
        studio.detailing.pick = .detailRadius
        studio.chooseDetailTool(.editDetails);studio.radius=50
        try studio.selectDetails([1200,1300])
        studio.exportPattern(paste:true);try await studio.waitForEdits()
        #expect(studio.craft == .prefab && studio.blueprint?.models.count==2)
        studio.overrideCollision=false
        #expect(throws:(any Error).self){try studio.placeDetails([1200,1300])}
        #expect(studio.history.cursor==start+1 && studio.city.art.count==2)
        studio.move(true);try await studio.waitForEdits()
        #expect(studio.city.decor.sites.isEmpty && studio.city.art.isEmpty)
        studio.move(false);try await studio.waitForEdits()
        #expect(studio.city.decor.sites.count==4 && studio.city.art.count==2)
        studio.move(true);try await studio.waitForEdits()
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("grid.glb")
        try studio.installModel(ModelOrigin(url:url,stamp:FileStamp(url),data:tetrahedron(3)))
        #expect(!studio.canRedo && studio.city.art==[tetrahedron(3)])
        studio.move(true);try await studio.waitForEdits()
        #expect(studio.city.art.isEmpty && studio.city.decor.names.isEmpty)
    }
}
