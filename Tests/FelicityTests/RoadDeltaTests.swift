import Foundation
import simd
import Testing
@testable import Felicity

struct RoadDeltaTests {
    @Test func roadEditsKeepOnlyUnchangedCorridorHistory() throws {
        let land=flatLab()
        var plan=Plan()
        for z:Float in [0,320] {
            try plan.make(.straight,[[-440,z],[440,z]],.preset(.street),land)
        }
        var net=try Network(plan,land:land)
        var old=StreetGraph(plan,net)
        var city=City(land:land,plan:plan)
        let jam=LinkMeter(counts:[1500,10,200,1490],performance:[1,1,0.8,0])
        let quiet=LinkMeter(counts:[10,0,0,10],performance:[1,0.05,0,0])
        city.roadFlow=old.lanes.runs.map{$0.road==1 ? jam:quiet}
        city.traffic.roadVolumes=[1:1500,2:10]
        city.town.fieldTraffic=[1:68,2:1]
        for (mode,points) in [(DrawMode.erase,[V2(0,0)]),(.straight,[V2(-440,-320),V2(440,-320)])] {
            try plan.make(mode,points,.preset(.street),land,existing:net)
            city.plan=plan
            net=try Network(plan,land:land)
            let graph=StreetGraph(plan,net)
            try city.renew(graph,previous:old,network:net)
            #expect(city.roadFlow==graph.lanes.runs.map{$0.road==2 ? quiet:LinkMeter()})
            #expect(city.traffic.roadVolumes==[2:10])
            #expect(city.town.fieldTraffic==[2:1])
            old=graph
        }
        #expect(city.roadFlow.contains(quiet))
        #expect(city.roadFlow.contains(LinkMeter()))
    }

    func audit(_ c:City,_ revised:Plan)throws {
        let net=try Network(c.plan,land:c.land)
        let cached=try Geometry(c,net:net)
        let a=try Preview(city:c,next:revised,base:net,erase:false,cached:cached)
        let b=try Preview(city:c,next:revised,base:net,erase:false)
        let u=a.world,v=b.world
        #expect(a.net.refreshed)
        #expect(a.price==b.price && a.bad==b.bad)
        #expect(a.net.byRoad==b.net.byRoad)
        #expect(a.net.junctions.map(\.center)==b.net.junctions.map(\.center))
        #expect(a.net.junctions.flatMap{$0.links.map(\.points)}==b.net.junctions.flatMap{$0.links.map(\.points)})
        #expect(a.net.piers.map(\.top)==b.net.piers.map(\.top))
        #expect(u.floor.heights==v.floor.heights)
        #expect(u.floor.region.detail==v.floor.region.detail)
        #expect(u.verts.count==v.verts.count)
        #expect(u.verts.elementsEqual(v.verts))
        #expect(u.forest.elementsEqual(v.forest))
        #expect(u.lamps.elementsEqual(v.lamps))
        #expect(u.treeMask.elementsEqual(v.treeMask))
        #expect(u.cityMesh.roadways.count==v.cityMesh.roadways.count)
        #expect(zip(u.cityMesh.roadways,v.cityMesh.roadways).allSatisfy{
            $0.a==$1.a && $0.b==$1.b && $0.flank==$1.flank && $0.shape==$1.shape
        })
        #expect(a.vertices.elementsEqual(b.vertices))
    }
    @Test func closeMouthAndCrossing()throws {
        var c=try City.start(sample:false)
        c.land.bed=Array(repeating:4,count:Land.count);c.land.water=WaterColumns(repeating:.zero)
        try c.plan.make(.grid,[[-510,-485],[-110,-90]],.preset(.street),c.land,grid:4)
        for path:[V2] in [[[-375,-600],[-375,17]],[[-510,-485],[-699,-477]],[[-410,-485],[-388,-620]],[[-710,-670],[-390,-670]]] {
            var revised=c.plan
            try revised.make(.straight,path,Section(),c.land)
            try audit(c,revised)
        }
    }
    @Test func regionalGridPreviewParity()throws {
        let c=try CityGenerator.layout(blocks:14).city
        let anchor=c.land.region.sheet.manifest.layout.center
        var revised=c.plan
        try revised.make(.straight,[anchor+V2(-221,768),anchor+V2(206,956)],.preset(.street),c.land)
        try audit(c,revised)
    }
    @Test func projectionsMatchBruteForce()throws {
        let scene=try CityGenerator.layout(blocks:6)
        let center=scene.city.land.region.sheet.manifest.layout.center
        let camera=Camera(focus:xyz(center,10),yaw:0.47,pitch:0.5,range:460)
        let lens=Projection(camera:camera,size:V2(1200,730))
        var source=scene.network;source.clusters=[:]
        var slow=Magnet(),fast=Magnet()
        for i in 0..<112 {
            let p=V2(hashF(i)*1200,hashF(i*173)*730)
            let x=slow.acquire(p,projection:lens,plan:scene.city.plan,network:source,start:nil)
            let y=fast.acquire(p,projection:lens,plan:scene.city.plan,network:scene.network,start:nil)
            #expect(x?.target==y?.target && x?.point==y?.point)
            let q=center+p-500
            #expect(source.nearest(q,limit:43)?.road==scene.city.plan.nearest(q,limit:43)?.road)
        }
    }
}
