import Foundation
import simd
import FelicityContracts

extension InterfaceCheck {
    static func airportChecks(_ s:Studio,show:(String) async throws->Void)async throws {
        var initial=try City.start(sample:false)
        initial.town=Town(sandbox:true)
        initial.town.environment.solarClock=false
        try initial.provideRegionalRoad()
        try s.changeCity(initial)
        s.chooseCivic(.campusPlanner)
        s.campus.kind = .airPortCity;s.campus.masterPlan=true
        s.campus.airportScale = .metroField;s.campus.bearing=12
        s.paused=true;s.sun=2.89;s.showMaps=false;s.message=""
        s.surveyAirport()
        try await s.waitForEdits(timeout:80)
        guard let bid=s.campus.offer else{throw Violation("Airport site · "+s.message)}
        try await show("field-offer")
        s.buildAirport()
        try await s.waitForEdits(timeout:180)
        guard let airport=s.activeEstate,let air=airport.flights,air.stands.count==112,air.board.count==112 else{
            throw Violation("New field · "+s.message)
        }
        try await show("field-ground")
        s.move(true);try await s.waitForEdits(timeout:180)
        guard s.city.town.estates.isEmpty,s.city.plan.roads.count==initial.plan.roads.count else{throw Violation("Undo airport")}
        s.move(false);try await s.waitForEdits(timeout:180)
        guard s.city.town.estates.last?.flights==air else{throw Violation("Redo airport")}
        var state=s.city
        let plan=bid.layout
        state.town.hour=12
        for i in state.town.lots.indices {state.town.lots[i].reliability=1}
        var field=air
        let fleet:[Airliner]=[.coastalJet,.passengerJet,.oceanJet,.doubleDeckJet,.continentalCargo]
        for i in 0..<24 {
            try field.createRoute(fleet[i%fleet.count],localName:"FC \(110+i*3)")
            field.carriers[i].queued=field.carriers[i].type.cargo ? 0:72+i
            field.carriers[i].fleet=3
        }
        var journal=CivicJournal()
        field.operate(state.town.lots,town:state.town,at:0,book:&journal)
        state.town.campuses?[0].flights=field
        try s.changeCity(state)
        s.pickCampus(state.town.estates[0],tab:.runCampus)
        s.campus.airPage = .terminalFlow
        s.message=""
        let a=Float(plan.angle)*Float.pi/180
        let focus=plan.location(-295,-187)
        let h=state.land.h(focus)
        s.viewRig.camera=Camera(focus:xyz(focus,h+15),yaw:a-0.53,pitch:0.69,range:817)
        try await show("field-flow")
        s.inspectMap();s.panel=false
        s.frameAirport(plan)
        s.viewRig.camera.focus=xyz(plan.center,h)
        try await show("field-runways")
        s.viewRig.camera=Camera(focus:xyz(focus,h+15),yaw:a+2.78,pitch:0.36,range:392)
        try await show("field-plane")
        let entry=plan.location(193,-87)
        s.viewRig.camera=Camera(focus:xyz(entry,state.land.h(entry)+10),yaw:a+0.78,pitch:0.27,range:127)
        try await show("field-terminal")
        guard s.words.missing.isEmpty else{throw Violation("Airport localization \(s.words.missing)")}
    }
}

