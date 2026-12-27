import Foundation
import simd
import FelicityContracts

enum CourtFixture {
    static func city()throws->City {
        let land=Land(bed:Array(repeating:Float(4.3),count:Land.count),water:Array(repeating:.zero,count:Land.count))
        var city=City(land:land,plan:Plan(),town:Town(sandbox:true))
        var section=Section.preset(.street)
        section.trees=false
        for y:Float in [-122,122] {
            try city.plan.make(.straight,[[-332,y],[332,y]],section,land)
        }
        for x:Float in [-173,173] {
            try city.plan.make(.straight,[[x,-249],[x,249]],section,land)
        }
        city.town.environment.solarClock=false
        return city
    }
    static func grow(_ city:inout City,network:Network,graph:StreetGraph) {
        for hour in stride(from:12,through:132,by:6) {
            city.town.hour=hour
            _=city.town.developSites(network,graph,land:city.land)
        }
    }
}
extension InterfaceCheck {
    static func courtChecks(_ s:Studio,show:(String) async throws->Void)async throws {
        try s.changeCity(CourtFixture.city())
        s.chooseCivic(.zoneUpgrade);s.changeBase(.apartment)
        s.planning.pattern = .housingCourt;s.planning.method = .streetBlock
        s.planning.show=true;s.planning.scale = .district
        s.paused=true;s.message="";s.sun=2.71
        s.viewRig.camera=Camera(focus:[-48,4,0],yaw:0,pitch:1.37,range:476)
        s.draft=Draft(cursor:[-12,24]);s.click()
        guard let area=s.city.town.regions.first,area.pattern == .housingCourt else{throw Violation("residential block")}
        s.draft=Draft()
        try await show("court-zone")
        var city=s.city
        CourtFixture.grow(&city,network:s.built.net,graph:s.built.streets)
        guard let lot=city.town.lots.first(where:{$0.tangent.x>0.94 && $0.compound != nil}) else {
            throw Violation("compound frontage")
        }
        try s.changeCity(city)
        s.inspectMap();s.planning.show=false;s.showDistrict=false;s.panel=false;s.message=""
        let p=PropertyDrive(lot,ground:city.land.h(lot.center))
        s.viewRig.camera=Camera(focus:p.project([0,7,0]),yaw:-0.62,pitch:0.9,range:155)
        try await show("court-built")
        s.viewRig.camera=Camera(focus:p.project([0,3.4,p.layout.d-2.4]),yaw:0.22,pitch:0.13,range:25)
        try await show("court-gate")
        s.viewRig.camera=Camera(focus:p.project([-4,1.8,p.layout.d]),yaw:-0.87,pitch:0.58,range:68)
        try await show("court-loop")
        s.chooseCivic(.site);s.chooseAsset(BuildingAsset(.tower,.regional))
        try await show("court-placement")
        guard s.words.missing.isEmpty else{throw Violation("Housing localization \(s.words.missing)")}
    }
}
