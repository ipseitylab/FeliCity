import Foundation
import simd
import Testing
import FelicityContracts
@testable import Felicity

struct EditorKitTests {
    private typealias Lane=EditorPreset.Strip
    private func sample(_ editor:EditorPreset.Surface,_ fields:[String:String],_ lanes:[Lane]?=nil)->EditorPreset {
        EditorPreset(id:"local.test",editor:editor,names:["en":"Example","zh-Hans":"示例"],settings:fields,strips:lanes)
    }
    private func resource(_ name:String)->URL {
        URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path:name)
    }
    @Test func catalogReflectsTheHostAndTheShippingPack()throws {
        let catalog=EditorKit.catalog
        let bytes=try Data(contentsOf:resource("Fixtures/CityKit-Catalog.json"))
        let copy=try JSONDecoder().decode(PresetCatalog.self,from:bytes)
        #expect(copy.editors==catalog.editors && copy.roadUsers==catalog.roadUsers && copy.stripMinimumCM==catalog.stripMinimumCM)
        #expect(catalog.roadUsers==RoadUser.allCases.map(\.rawValue))
        #expect(catalog.stripMinimumCM.count==StripKind.allCases.count)
        let pack=try AssetPack(validating:Data(contentsOf:resource("Sources/Felicity/Resources/CityKit.felpack")))
        let reference=try Words().en
        var editors=Set<EditorPreset.Surface>()
        for item in pack.manifest.entries where item.kind == .preset {
            let value=try PackAsset.decode(pack,entry:item,reference:reference)
            guard case .preset(let kit)=value else{throw Violation("missing preset")}
            editors.insert(kit.preset.editor)
            let source=try Data(contentsOf:resource("Fixtures/CityKit/"+item.key+".felpreset"))
            #expect(try EditorPreset.load(source)==kit.preset)
            if item.key=="lantern" {#expect(kit.model != nil)}
        }
        #expect(editors==Set(EditorPreset.Surface.allCases))
    }
    @Test func rejectMismatchesAndIncompatibleLanes()throws {
        let road=sample(.road,["class":"avenue"],[Lane(kind:"brtPlatform"),
            Lane(kind:"brtLane",direction:-1,widthCM:325,paint:0x864b46,allow:["brtBus","rescue"],speed:72),
            Lane(kind:"brtLane",allow:[])])
        let decoded=try EditorPreset.load(road.encoded())
        #expect(decoded.title(locale:"zh_CN")=="示例")
        let section=try #require(EditorKit(decoded).section)
        #expect(section.valid && section.count==2 && section.parts?[1].paint==0x864b46)
        #expect(section.defaultSpeed(0)==72)
        #expect(section.rights(0,direction:-1).allowed == .group(.brtBus,.rescue))
        #expect(section.rights(1,direction:1).allowed.isEmpty)
        for bad in [
            sample(.road,["width":"70"]),sample(.road,[:],[Lane(kind:"drive",allow:["cargoRail"])]),
            sample(.road,[:],[Lane(kind:"brtLane",widthCM:324)]),sample(.road,[:],[Lane(kind:"green")]),
            sample(.road,[:],[Lane(kind:"bus",allow:["rescue","rescue"])]),
            sample(.road,[:],[Lane(kind:"drive",allow:["other"])]),sample(.road,["class":"rail"],[Lane(kind:"drive")]),
            sample(.transit,["mode":"bus","vehicle":"fast350"]),sample(.transit,["mode":"tram"]),
            sample(.interchange,["rise":"26"]),sample(.terrain,["radius":"-1"]),
            sample(.camera,["mode":"walk","range":"60"]),sample(.ordinance,["allowOutside":"ok"]),
            sample(.district,["use":"office","line":"electricLine"]),sample(.district,["use":"works","stage":"oil"]),
            sample(.building,["use":"hospital","jobs":"900"]),sample(.building,["finish":"glass"])
        ] {
            #expect(throws:Violation.self) {try EditorKit(bad)}
        }
    }
    @Test func proposalIsExplicitAndReversible()throws {
        var city=Town(sandbox:true)
        let old=city.cityPolicy
        let draft=sample(.ordinance,["freeTransit":"true","allowOutside":"true","perKm":"238","stationSecurity":"true"])
        let review=RuleReview(draft,old)
        let batch=OrdinanceEdit.bundle(review.changes)
        #expect(city.cityPolicy==old && review.rows.count==4)
        batch.apply(to:&city)
        let next=city.cityPolicy
        #expect(next.checkBags && next.freeTransit && next.fare.network.allowOutside && next.fare.perKm==238)
        #expect(RuleReview(draft,next).changes.isEmpty)
        batch.apply(to:&city,reverse:true)
        #expect(city.cityPolicy==old)
    }
    @Test func resolveOnlyAPackLocalModelAndEmbedItsGeometry()throws {
        let pack=try AssetPack(validating:Data(contentsOf:resource("Sources/Felicity/Resources/CityKit.felpack")))
        let entry=try #require(pack.manifest.entries.first{$0.key=="lantern"})
        let reference=try Words().en
        let broken=try AssetPack(id:"local.sample",revision:1,title:"missing",assets:[
            .init(key:"test",title:"office",kind:.preset,data:try pack.payload(for:entry.key))])
        #expect(throws:Violation.self) {try PackAsset.validate(broken,reference:reference)}
        let value=try PackAsset.decode(pack,entry:entry,reference:reference)
        guard case .preset(let kit)=value,let data=kit.model?.levels.first else{throw Violation("model")}
        var city=try MotorLab([.office]).city
        let model=ModelInsertion(start:0,entries:[EmbeddedModel(name:"Lantern",data:data)])
        let inserted=model.apply(to:&city,reverse:false)
        #expect(inserted)
        var permit=ManualPlacement(BuildingAsset(.office,.district))
        permit.shell=CommunityShell(index:0,mesh:data,finish:.glass)
        permit.overrideJobs=true;permit.workplaces=276
        permit.apply(&city.town.lots[0])
        let lot=city.town.lots[0]
        #expect(lot.jobs==276)
        let spec=BuildingForm(lot,34)
        let shell=Exterior(spec,art:city.art)
        #expect(shell.envelope.count>500 && shell.height>18 && shell.lamps.count>0)
        let outOfBounds=shell.vertices.contains{simd_reduce_max(abs($0.xyz3.plane)-lot.footprint*0.5)>0.03}
        #expect(!outOfBounds)
        let removed=model.apply(to:&city,reverse:true)
        #expect(!removed)
        try city.validateShells()
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        let loaded=try WorldFile.read(url)
        #expect(loaded.art.first==data && loaded.town.lots[0].customization?.shell==permit.shell)
        city.art[0]=Data()
        #expect(throws:Violation.self){try city.validateShells()}
    }
}

