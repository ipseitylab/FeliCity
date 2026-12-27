import Foundation
import simd
import Testing
import ImageIO
import CoreGraphics
import FelicityContracts
@testable import Felicity

@Suite(.serialized) struct MapTests {
    private func file(_ name:String)->URL{
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+"."+name)
    }
    @Test func mapSurveyIsolationAndRoutes()throws{
        let maps=try MapCatalogue.bundled()
        #expect(maps.count==7)
        #expect(Set(maps.map(\.form)).count==maps.count)
        var profiles=Set<String>()
        let legacy=Land.valley()
        let marker=V2(8101.5,15500.2)
        let ref=legacy.h(marker)
        for var preset in maps {
            let spec=try MapManifest.decode(preset.json())
            #expect(spec==preset)
            preset.layout.blocks=0
            let setup=try CityGenerator.layout(MapProject(preset))
            try verifySurvey(setup,preset:preset,spec:spec,marker:marker,legacy:legacy,ref:ref,profiles:&profiles)
        }
        #expect(profiles.count==maps.count)
    }
    // Keep assertion temporaries off the stack while building the regional network.
    private func verifySurvey(_ setup:CityGenerator.Prepared,preset:MapManifest,spec:MapManifest,
                              marker:V2,legacy:Land,ref:Float,profiles:inout Set<String>)throws{
        let c=setup.city,region=c.land.region,sheet=region.sheet
        for kind in [Use.cityHall,.financeBureau] {
            let founded=c.town.lots.filter{$0.kind==kind}
            #expect(founded.count==1 && founded[0].born+3<=c.town.hour,"\(preset.id)")
        }
        #expect(sheet.heights.count==RegionalGrid.count)
        #expect(c.town.environment.latitude==preset.latitude)
        #expect(c.town.environment.rainfall==preset.rainfall)
        #expect(c.land.territory.allows(preset.start))
        if spec.layout.blocks==0 {
            // The first view must include dry construction space and a
            // main road. Count usable roads, never the nearby rail line.
            let roads=Plan(roads:c.plan.roads.filter{$0.section.canServeBorder})
            let start=spec.start
            let hit=try #require(roads.nearest(start,limit:32000))
            let label=Comment(rawValue:"\(spec.id) h \(c.land.h(start)), nearest road \(hit.dist) m")
            #expect(c.land.h(start)>=1.2 && c.land.depth(start)<0.01,label)
            #expect(hit.dist<=400,label)
        }
        #expect(c.land.h(marker)+c.land.depth(marker)>=(-0.001))
        #expect(legacy.h(marker)==ref)
        #expect(try Network(c.plan,land:c.land).junctions.count==setup.network.junctions.count)
        let highway=try #require(c.town.gateways?.first{$0.mode == .highwayGate && $0.limit>0})
        let edge=try #require(c.plan.roads.first{$0.id==highway.road})
        #expect(edge.border?.head ?? 0 > 0)
        #expect(RegionalApproach.toEdge(edge.path[0].plane))
        #expect(highway.node(setup.graph) != nil)
        #expect(setup.graph.hasThroughRoad(in:setup.graph.component[edge.id]))
        try RegionalInterchangeTests.verifyInterchange(setup,tag:spec.id)
        #expect(c.town.gateways?.count==preset.routes.count+2)
        #expect(c.town.gateways?.allSatisfy{$0.valid && ($0.node(setup.graph) != nil || $0.limit==0)}==true)
        let wet=sheet.submerged.filter{$0}.count
        #expect(wet>0 && wet<16384)
        profiles.insert("\(wet):\(c.land.h(marker))")
        let url=file("fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url)
        let read=try WorldFile.read(url)
        #expect(read.land.region.sheet.manifest==preset)
        #expect(read.land.h(marker)==c.land.h(marker))
    }
    @Test func mapHeightfields()throws{
        let url=file("felmap"),img=file("png"),city=file("fel")
        defer{for u in [url,img,city]{try? FileManager.default.removeItem(at:u)}}
        let side=128
        let input=(0..<(side*side)).map{UInt16($0*3)}
        let data=input.withUnsafeBytes{Data($0)}
        let picture=CGImage(width:side,height:side,bitsPerComponent:16,bitsPerPixel:16,bytesPerRow:side*2,
            space:CGColorSpaceCreateDeviceGray(),bitmapInfo:.byteOrder16Little,
            provider:CGDataProvider(data:data as CFData)!,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
        let destination=CGImageDestinationCreateWithURL(img as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(destination,picture,nil)
        #expect(CGImageDestinationFinalize(destination))
        let source=try MapProject.fromElevation(img)
        #expect(source.samples==input)
        try source.write(url)
        let project=try MapProject.read(url)
        #expect(project.manifest==source.manifest)
        #expect(project.samples==source.samples)
        let root=try CityGenerator.layout(project)
        #expect(root.city.land.h(V2(-16384,-16384)) == -10)
        #expect(root.city.land.h(V2(0,15601))>root.city.land.h(V2(0,-14000))+90)
        try WorldFile.write(root.city,to:city)
        let read=try WorldFile.read(city)
        #expect(read.land.region.sheet.raw==source.samples)
        #expect(read.land.h(V2(3344,12467))==root.city.land.h(V2(3344,12467)))
    }
    @Test func mapBackupsCanAlternateTerrainAndAuthoredLandscapes() throws {
        #expect(MemoryLayout<MapProject>.stride<MemoryLayout<City>.stride)
        #expect(MemoryLayout<PackAsset>.stride<MemoryLayout<City>.stride)
        print("Map project",MemoryLayout<MapProject>.stride,"asset",MemoryLayout<PackAsset>.stride,"city",MemoryLayout<City>.stride)
        let url=file("felmap")
        let all=Archive.generations(url)
        defer{for f in all {try? FileManager.default.removeItem(at:f)}}
        let first=MapProject(SurveySheet.legacy)
        var second=MapProject(mapFrom:try City.start(sample:false),title:"第二版 · Quay")
        try first.write(url)
        try second.write(url)
        try #require(try MapProject.read(all[1]).manifest==first.manifest)
        second.manifest.start=V2(80,40)
        try second.write(url)
        #expect(try MapProject.read(all[2]).manifest==first.manifest)
        #expect(try MapProject.read(all[1]).backdrop != nil)
        #expect(try MapProject.read(url).manifest==second.manifest)
        try Data([0]).write(to:url,options:.atomic)
        let previous=try MapProject.recover(url)
        #expect(previous.1 && previous.0.backdrop != nil && previous.0.manifest.start != second.manifest.start)
        try Data([1]).write(to:all[1],options:.atomic)
        let older=try MapProject.recover(url)
        #expect(older.1 && older.0.manifest==first.manifest && older.0.backdrop==nil)
        #expect(try Data(contentsOf:url)==Data([0]))
        #expect(throws:(any Error).self){try MapProject.read(url)}
        try FileManager.default.removeItem(at:url)
        #expect(try MapProject.recover(url).0.manifest==first.manifest)
    }

    @Test func authoredLandscapeRoundTrip()throws{
        let url=file("felmap")
        defer{try? FileManager.default.removeItem(at:url)}
        let (plan,p,height)=try exportGarden(to:url)
        let data=try MapProject.read(url)
        let game=try CityGenerator.layout(data,sandbox:true)
        #expect(game.city.town.population==0 && game.city.people.isEmpty)
        #expect(game.city.plan==plan && game.city.land.h(p)==height)
        #expect(game.city.land.territory.allows([-15710,12700]))
    }
    private func exportGarden(to url:URL)throws->(Felicity.Plan,V2,Float){
        let r=try CityGenerator.layout(blocks:7)
        var c=r.city
        let p=c.land.region.sheet.manifest.start
        c.land.paint(.raise,from:p,to:p+V2(5,22),radius:23,strength:2.51)
        let export=MapProject(mapFrom:c,title:"New garden")
        try export.write(url)
        return (c.plan,p,c.land.h(p))
    }
    @Test func paddedElevationRowsAreStableAcrossImports()throws{
        for type in ["public.tiff","public.png"] {
            let url=file(type=="public.tiff" ? "tiff":"png")
            defer{try? FileManager.default.removeItem(at:url)}
            let side=27,stride=32
            let bytes=(0..<(stride*side)).map{UInt8($0 % 233)}
            let provider=try #require(CGDataProvider(data:Data(bytes) as CFData))
            let picture=try #require(CGImage(width:side,height:side,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:stride,
                space:CGColorSpaceCreateDeviceGray(),bitmapInfo:[],provider:provider,decode:nil,
                shouldInterpolate:false,intent:.defaultIntent))
            let destination=try #require(CGImageDestinationCreateWithURL(url as CFURL,type as CFString,1,nil))
            CGImageDestinationAddImage(destination,picture,nil)
            try #require(CGImageDestinationFinalize(destination))
            let one=try MapProject.fromElevation(url)
            let expected=(0..<(side*side)).map { UInt16(bytes[$0/side*stride+$0%side])*257 }
            #expect(one.samples==expected)
            #expect(try MapProject.fromElevation(url).manifest==one.manifest)
            let a=try PackAsset.input(url,key:"main")
            let b=try PackAsset.input(url,key:"main")
            #expect(a.data==b.data)
            let data=try Data(contentsOf:url)
            try data.prefix(data.count/3).write(to:url)
            #expect(throws:(any Error).self){try MapProject.fromElevation(url)}
        }
    }
    @Test func rejectUnusableElevationSources()throws{
        let url=file("png")
        defer{try? FileManager.default.removeItem(at:url)}
        try #require(mkfifo(url.path,0o600)==0)
        #expect(throws:(any Error).self){try MapProject.fromElevation(url)}
        try FileManager.default.removeItem(at:url)
        for (w,h,alpha) in [(16,17,false),(15,15,false),(20,20,true)] {
            let info:CGImageAlphaInfo=alpha ? .premultipliedLast:.none
            let context=try #require(CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                space:CGColorSpaceCreateDeviceGray(),bitmapInfo:info.rawValue))
            let image=try #require(context.makeImage())
            let out=try #require(CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil))
            CGImageDestinationAddImage(out,image,nil)
            try #require(CGImageDestinationFinalize(out))
            #expect(throws:(any Error).self){try MapProject.fromElevation(url)}
        }
    }
    @Test func externalMapNamesMatchSystemLocale()throws{
        var map=SurveySheet.legacy.manifest
        map.names=["en":"River","zh-Hans":"江畔","zh-Hant":"江岸","fr":"Rivière"]
        #expect(map.name("zh_Hans_CN")=="江畔")
        #expect(map.name("ZH_cn")=="江畔")
        #expect(map.name("zh-Hant-TW")=="江岸")
        #expect(map.name("fr_CA")=="Rivière")
        #expect(map.name("de-DE")=="River")
        map.names["en"]="  "
        #expect(throws:(any Error).self){try map.validate()}
    }
    @Test func footprintAndRouteConstraints()throws{
        var m=try MapCatalogue.standard(13)
        m.layout.center=SIMD2(15120,15120)
        #expect(throws:(any Error).self){try m.validate()}
        m.layout.center = .zero
        m.routes=[BorderRoute(.seaLane,[.zero,.zero])]
        #expect(throws:(any Error).self){try m.validate()}
        m.routes=[]
        m.form = .heightfield;m.heights=4097
        #expect(throws:(any Error).self){try MapProject(m,raw:[0,0]).survey()}
        m.version=999
        #expect(throws:(any Error).self){try m.validate()}
    }
}
