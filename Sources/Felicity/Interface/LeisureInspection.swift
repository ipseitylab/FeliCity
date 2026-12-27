import Foundation
import simd
import FelicityContracts

/// Exercise the catalogue, shoreline rule and default camera through the
/// same model selection and placement paths used in a new sandbox.
extension InterfaceCheck {
    static func leisureChecks(_ s:Studio,show:(String) async throws -> Void) async throws {
        let land = try HarborInspection.coast()
        var c = City(land:land,plan:Plan(),town:Town(sandbox:true))
        let street = Section.preset(.avenue)
        for x:Float in [-104,-349,-573] {
            try c.plan.make(.straight,[[x,-472],[x,472]],street,land)
        }
        for z:Float in [-405,-162,162,405] {
            try c.plan.make(.straight,[[-626,z],[-104,z]],street,land)
        }
        let n = try Network(c.plan,land:land), g = StreetGraph(c.plan,n)
        func place(_ model:BuildingAsset,_ x:Float,_ z:Float) throws {
            do {
                try c.town.zone([x,z],as:model.use,in:0,net:n,streets:g,land:land,
                                instant:true,edition:model.edition,leisureSite:model.leisureSite)
            } catch {throw Violation("\(model.id) at \(x),\(z) • \(error)")}
            let i = c.town.lots.count-1
            c.town.lots[i].quality=0.9
            c.town.lots[i].reliability=1
        }
        try place(BuildingAsset(.skyBeacon),-132,0)
        try place(BuildingAsset(.commonwealthSquare),-132,89)
        try place(BuildingAsset(.artMuseum,.regional),-132,-76)
        try place(BuildingAsset(.stadium,.regional),-132,-280)
        try place(BuildingAsset(.islandResort),-81,-52)
        try place(BuildingAsset(.waterfrontPavilion),-81,45)
        try place(BuildingAsset(.yachtClub),-81,-250)
        try place(BuildingAsset(.thermalBaths),-81,105)
        try place(BuildingAsset(.sportsComplex),-375,-263)
        try place(BuildingAsset(.footballGround),-375,237)
        try place(BuildingAsset(.tennisClub),-375,345)
        try place(BuildingAsset(.basketballCourt),-132,345)
        try place(BuildingAsset(.immunizationGarden),-81,261)
        try place(BuildingAsset(.sanctuaryGarden),-81,347)
        try place(BuildingAsset(.meetingBridge),-81,-337)
        try place(BuildingAsset(.remembranceQuay),-598,-310)
        try place(BuildingAsset(.berlinPassage),-598,282)
        try place(BuildingAsset(.balanceCourt),-598,-232)
        try place(BuildingAsset(.choicePavilion),-598,210)
        let memory:[LeisureSite] = [.genomeGallery,.holocaustMemorial,.labourMemorial,.unGarden,
                                     .climateForum,.ozoneHall,.resistanceMemorial,.silkRoadCourt,.apolloPlaza,.farSideHall]
        let stations:[Float] = [-311,-233,-92,-17,62,230,320]
        for (i,site) in memory.enumerated() {
            try place(BuildingAsset(site),i<7 ? -323:-375,stations[i<7 ? i:i-5])
        }
        for z: Float in [-331,-276,-209,-96,-41,11,61,109,203,243,288,343] {
            try place(BuildingAsset(.apartment,.district),-548,z)
            if z > -155 && (z<165 || z>321) {try place(BuildingAsset(.office,.district),-598,z)}
        }
        try place(BuildingAsset(.park,.regional),-135,209)
        try place(BuildingAsset(.park,.district),-135,254)
        try place(BuildingAsset(.park,.local),-135,295)
        for x:Float in [-295,-258,-222] {
            try place(BuildingAsset(.tower,.district),x,-138)
            try place(BuildingAsset(.office,.district),x,138)
        }
        c.town.environment.solarClock=false
        c.town.recordOutlook(g)
        try s.changeCity(c)
        s.inspectMap();s.paused=true;s.message="";s.sun=2.68
        s.focusVenue(c.town.lots[0])
        try await show("leisure-skyline")
        s.viewRig.camera=Camera(focus:xyz(c.town.lots[1].center,11),yaw:-1.38,pitch:0.24,range:87)
        try await show("leisure-square")
        s.viewRig.camera=Camera(focus:[-52,8,-2],yaw:0.97,pitch:0.61,range:179)
        try await show("leisure-water")
        try await memorialChecks(s,show:show)
        s.chooseCivic(.site)
        for site:LeisureSite in [.footballGround,.harbourArena,.thermalBaths,.skyBeacon,.resistanceMemorial,.ozoneHall,.genomeGallery,.meetingBridge,.berlinPassage] {
            s.chooseAsset(BuildingAsset(site))
            guard s.selectedAsset.leisureSite==site else {throw Violation("venue selection")}
            try await show("leisure-"+site.collection.rawValue)
        }
        s.selectFacility(c.town.lots[0].id)
        try await show("leisure-inspector")
        s.selectFacility(c.town.lots[2].id)
        s.openEventDesk(c.town.lots[2])
        try await show("leisure-gallery")
        s.selectFacility(c.town.lots[3].id)
        s.openEventDesk(c.town.lots[3])
        try await show("leisure-events")
        guard s.city.town.scheduleEvent(.stadiumGame,after:8,at:c.town.lots[3].id) else {throw Violation("event booking")}
        s.version+=1
        try await show("leisure-scheduled")
        let gallery = c.town.lots[2].id
        guard s.city.town.scheduleEvent(.galleryEvening, after: 34, at: gallery),
              s.city.town.setClub(CommunityClub(), at: gallery) else { throw Violation("leisure calendar") }
        s.version += 1
        try await show("leisure-calendar")
        s.selectFacility(gallery)
        try await show("leisure-community")
        try await concertChecks(s,land:land,show:show)
        guard s.words.missing.isEmpty else {throw Violation("Leisure localization \(s.words.missing)")}
    }

    /// Compose in model coordinates, including the site's actual foundation
    /// and street orientation. Close shots should survive a different curb snap.
    private static func venueCamera(_ s:Studio,_ lot:Lot,_ target:V3,_ yaw:Float,_ pitch:Float,_ range:Float) {
        let plot=Plot(lot)
        let center=plot.center+plot.x*target.x+plot.z*target.z
        let base=lot.buildingGrade(s.city.land,on:s.built.streets)+0.16
        s.viewRig.camera=Camera(focus:xyz(center,base+target.y),yaw:atan2(plot.x.y,plot.x.x)+yaw,pitch:pitch,range:range)
    }

    private static func memorialChecks(_ s:Studio,show:(String) async throws -> Void) async throws {
        guard let hall=s.city.town.lots.first(where:{$0.leisureSite == .resistanceMemorial}),
              let square=s.city.town.lots.first(where:{$0.leisureSite == .commonwealthSquare}),
              let pavilion=s.city.town.lots.first(where:{$0.leisureSite == .choicePavilion})
        else {throw Violation("missing memorial")}
        let camera=s.viewRig.camera, sun=s.sun
        defer {s.viewRig.camera=camera;s.sun=sun}
        s.sun=0.24
        venueCamera(s,hall,[0,7.6,0],-0.14,0.31,63)
        try await show("leisure-antifascist")
        for side:Float in [-1,1] {
            venueCamera(s,hall,[17.885*side,3.09,11.93],0.24*side,0.045,19.5)
            try await show(side<0 ? "leisure-relief-left":"leisure-relief-right")
        }
        venueCamera(s,hall,[0,9.84,1.53],0,0.015,11.65)
        try await show("leisure-medallion")
        s.sun=3.34
        venueCamera(s,square,[0,11.08,-12.81],0,-0.065,12.5)
        try await show("leisure-square-plaque")
        venueCamera(s,pavilion,[0,2.2,0],-0.17,0.76,55)
        try await show("leisure-choice")
        venueCamera(s,pavilion,[0,3.72,0],0,0.4,17.8)
        try await show("leisure-choice-close")
        venueCamera(s,pavilion,[5.172,1.1,20.79],0,0.04,4.8)
        try await show("leisure-choice-plaque")
    }

    /// The dome needs a full block. Reserve a separate avenue on dry ground,
    /// then book each venue in its own copy, leaving the stadium booking intact.
    private static func concertChecks(_ s:Studio,land:Land,show:(String) async throws -> Void) async throws {
        var city=City(land:land,plan:Plan(),town:Town(sandbox:true))
        try city.plan.make(.straight,[[-620,0],[-104,0]],Section.preset(.avenue),land)
        let net=try Network(city.plan,land:land), streets=StreetGraph(city.plan,net)
        let sites:[(LeisureSite,Float)]=[(.harbourArena,-506),(.pearlDome,-249)]
        for (site,x) in sites {
            let model=BuildingAsset(site)
            try city.town.zone([x,-26],as:model.use,in:0,net:net,streets:streets,land:land,
                               instant:true,edition:model.edition,leisureSite:site)
            let i=city.town.lots.count-1
            city.town.lots[i].quality=0.9
            city.town.lots[i].reliability=1
        }
        city.town.environment.solarClock=false
        try s.changeCity(city)
        s.inspectMap();s.paused=true;s.message="";s.sun=3.89
        let harbour=city.town.lots[0], dome=city.town.lots[1]
        venueCamera(s,harbour,[0,11,0],-0.59,0.43,149)
        try await show("leisure-harbour")
        venueCamera(s,dome,[0,19,0],-0.53,0.47,260)
        try await show("leisure-dome")
        s.selectFacility(dome.id)
        s.openEventDesk(dome)
        guard s.city.town.market.eventKind == .arenaConcert else {throw Violation("concert programme")}
        try await show("leisure-concert-panel")
        for lot in [harbour,dome] {
            var live=city
            guard live.town.scheduleEvent(.arenaConcert,after:14,at:lot.id),
                  let start=live.town.market.festival else {throw Violation("concert booking")}
            live.town.hour=start
            live.town.environment.solarClock=true
            live.town.environment.lockedWeather = .sunshine
            guard live.town.liveConcertVenue==lot.id else {throw Violation("concert opening")}
            try s.changeCity(live)
            s.inspectMap();s.paused=true;s.message=""
            let large=lot.id==dome.id
            let name=large ? "leisure-dome":"leisure-harbour"
            venueCamera(s,lot,[0,16,large ? 30:12],-0.31,0.21,large ? 220:121)
            try await show(name+"-live")
            venueCamera(s,lot,large ? [0,18,70]:[0,16,36],0,-0.15,large ? 43:35)
            try await show(name+"-screen")
        }
    }
}
