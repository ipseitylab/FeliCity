import Foundation
import FelicityContracts
import simd

extension InterfaceCheck {
    static func kitChecks(_ s:Studio,show:(String) async throws->Void)async throws {
        let url=Bundle.module.url(forResource:"CityKit",withExtension:"felpack",subdirectory:"Resources")!
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("citykit-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:folder)}
        let library=PackLibrary(folder:folder)
        let item=try await library.install(url,reference:s.words.en)
        func load(_ key:String)async throws {
            guard let e=item.manifest.entries.first(where:{$0.key==key}) else{throw Violation(key)}
            let asset=try await library.load(item,key:key,reference:s.words.en)
            try s.useAsset(asset,entry:e)
            s.message=""
        }
        try s.changeCity(CourtFixture.city())
        s.viewRig.camera=Camera(focus:[-37,4,0],yaw:0,pitch:1.1,range:455)
        s.paused=true;s.sun=2.71
        try await load("rapid")
        guard s.section.hasBRT,s.section.rights(0,direction:-1).allowed.allows(.rescue) else{throw Violation("deck kit")}
        let settings=s.gradeInput
        let pegs:[V2]=[[-119,0],[130,0]]
        let tested=EngineeredRoute(stakes:pegs.map{SurveyStake(point:settings.point($0,in:s.city.land,after:nil),incoming:settings.form)})
        let viaduct=try tested.build(s.city.plan,land:s.city.land,style:s.section,id:s.city.plan.nextID)
        guard viaduct.span(at:5) == .bridge,settings.height==11,settings.form == .manualDeck else{throw Violation("grade mismatch")}
        try await show("kit-rapid")
        try await load("whorl")
        s.hubClick([173,122])
        guard s.hub?.design == .crossTurbine,s.hub?.radius==360 else{throw Violation("turbine kit")}
        try await load("crosscity")
        guard s.lineType == .train,s.transit.extent == .exitBoth,s.transit.draftBody == .fast350 else{throw Violation("rail kit")}
        try await load("express")
        guard s.lineType == .brt,s.transit.draftBody == .brtExpress else{throw Violation("transit kit")}
        try await load("school")
        guard s.campus.kind == .universityPark else{throw Violation("university kit")}
        try await load("air")
        guard s.campus.planningAirport,s.campus.airportScale == .metroField else{throw Violation("field kit")}
        try await load("port")
        guard s.marine.module == .oceanTerminal else{throw Violation("port kit")}
        try await load("slopes")
        guard s.brush == .soften,s.radius==46 else{throw Violation("earth kit")}
        try await load("walk")
        guard s.cameraMode == .walk,s.viewRig.camera.fov==64 else{throw Violation("camera kit")}
        try await load("lands")
        guard s.activeLayer == .parcelPrice else{throw Violation("layer kit")}
        try await load("greenworks")
        guard s.planning.production.equipment?.line == .electricLine else{throw Violation("district kit")}
        try await load("garden")
        guard s.planning.pattern == .housingCourt else{throw Violation("residential kit")}
        try await load("council")
        guard let proposal=s.proposedRules,!s.city.town.cityPolicy.checkBags else{throw Violation("rule preview")}
        try await show("kit-proposal")
        let review=RuleReview(proposal,s.city.town.cityPolicy)
        s.adopt(.bundle(review.changes))
        guard s.city.town.cityPolicy.checkBags,s.city.town.cityPolicy.fare.network.allowOutside else{throw Violation("kit approval")}
        s.move(true)
        guard !s.city.town.cityPolicy.checkBags else{throw Violation("kit undo")}
        try await load("lantern")
        let target:V2=[-35,95]
        let design=s.projectSite(target)
        guard design.issue==nil,design.lot.customization?.shell != nil else{throw Violation(design.issue ?? "shell")}
        s.draft=Draft(cursor:target)
        s.click()
        try await s.waitForEdits(timeout:60)
        guard let lot=s.city.town.lots.first,lot.jobs==276,s.city.art.count==1 else{throw Violation("imported workplace "+s.message)}
        s.move(true);try await s.waitForEdits(timeout:60)
        s.move(true);try await s.waitForEdits(timeout:60)
        guard s.city.art.isEmpty,s.detailing.permit==nil else{throw Violation("release model")}
        s.move(false);try await s.waitForEdits(timeout:60)
        s.move(false);try await s.waitForEdits(timeout:60)
        var candidate=s.city;candidate.town.hour=36
        let save=folder.appendingPathComponent("built.fel")
        try WorldFile.write(candidate,to:save)
        try FileManager.default.removeItem(at:item.url)
        try s.changeCity(WorldFile.read(save))
        guard s.city.town.lots.first?.customization?.shell==lot.customization?.shell else{throw Violation("preserve shell")}
        s.inspectMap();s.panel=false;s.message=""
        let door=PropertyDrive(lot,ground:s.city.land.h(lot.center))
        s.viewRig.camera=Camera(focus:door.project([0,37,0]),yaw:0.61,pitch:0.30,range:137)
        try await show("kit-building")
        guard s.words.missing.isEmpty else{throw Violation("Kit localization \(s.words.missing)")}
    }
}

