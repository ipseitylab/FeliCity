import AppKit
import SwiftUI
import simd
import FelicityContracts

extension InterfaceCheck {
    static var streetPages:Set<String> {
        ["clock","street-tray","cycle-tool","cycle-hover","cycle-placed","cycle-map","cycle-law","motor-law",
         "patrol","patrol-ward","care-finance","care-local","care-override","resident-summary","business","business-ward","business-talent","business-burden",
         "city-finance","city-court","city-justice","city-offices","school-shelf","school-single"]
    }
    static func streetChecks(_ s:Studio,show:(String)async throws->Void)async throws {
        var seed=try CycleInspection.build()
        try CycleInspection.morning(&seed)
        try s.changeCity(seed)
        s.inspectMap();s.paused=true
        let field=seed.rig.marks[1]
        s.viewRig.camera=field
        let initial=s.city.calendar
        s.chooseCalendar()
        try await show("clock")
        guard let k=CalendarRate.allCases.firstIndex(of:.observing) else{throw Violation("clock choices")}
        s.optionBook?.select(k)
        guard s.city.calendar.rate == .observing,s.city.calendar.within==initial.within else{throw Violation("pace")}
        s.setCalendar(initial.rate)
        s.openActivity(.transport)
        try await show("street-tray")
        s.chooseCivic(.bikePlanner)
        s.viewRig.camera=seed.rig.marks[0]
        try await show("cycle-tool")
        guard let scheme=s.city.town.cycling else{throw Violation("cycle list")}
        let before=scheme.bays.count
        let search=SidewalkSurvey(s.city,s.built)
        var next:HireBay?
        for y:Float in [13,-13,166,150,-154] {
            for x in stride(from:Float(-256),through:359,by:8.5) {
                let cursor=V2(x,y)
                guard s.bayUnder(cursor)==nil,
                      let proposal=try? search.proposal(cursor,size:s.bikeTool.size) else{continue}
                let camera=Camera(focus:proposal.strip?.center ?? xyz(proposal.center,6.2),yaw:0.217,pitch:0.714,range:53)
                s.viewRig.camera=camera
                let size=V2(1340,832)
                s.pointer(size/2,size:size)
                if let v=s.draft.bicycle,scheme.index(v.id)==nil {
                    next=v;break
                }
            }
            if next != nil {break}
        }
        guard let new=next,s.draft.cursor != nil else{throw Violation("cycle pointer")}
        let placed=new.id
        try await show("cycle-hover")
        s.click()
        guard s.city.town.cycling?.bays.count==before+1,s.city.town.cycling?.index(placed) != nil else{
            throw Violation("cycle click")
        }
        try await show("cycle-placed")
        s.move(true)
        guard s.city.town.cycling?.bays.count==before else{throw Violation("cycle undo")}
        s.move(false)
        guard s.city.town.cycling?.index(placed) != nil else{throw Violation("cycle redo")}
        s.viewRig.camera=seed.rig.marks[4]
        s.pickInformation(.bikeHire)
        try await show("cycle-map")
        s.dismissInformation();s.viewRig.camera=field
        s.openActivity(.cityLaw);s.cityWide=true;s.lawTab=3
        s.cycleLaw(nil){$0.sharing = .orderly;$0.groundOnly=true}
        guard s.city.town.cyclePolicy(0).groundOnly else{throw Violation("cycle law")}
        try await show("cycle-law")
        s.lawTab=0;try await show("motor-law")
        s.lawTab=4
        s.cycleLaw(nil){$0.cameras=true;$0.airWatch=true}
        guard let grid=s.city.town.watch,!grid.beats.isEmpty,grid.local(nil).cameras>0 else{throw Violation("patrol")}
        s.move(true)
        guard s.city.town.watch==nil,s.city.town.cyclePolicy(1).groundOnly else{throw Violation("patrol undo")}
        s.move(false)
        s.city.flyTrafficPatrol(s.built.streets)
        try await show("patrol")
        s.cityWide=false;s.district=1;try await show("patrol-ward")
        s.lawTab=2;s.cityWide=true
        let amended=InsuranceShares(patient:17,employer:41,government:42)
        s.adopt(.shares(nil,nil,amended))
        guard s.city.town.insurance(1)==amended else{throw Violation("insurance")}
        try await show("care-finance")
        s.cityWide=false;try await show("care-local")
        s.adopt(.medicine(1,nil,.publicInsurance))
        let custom=amended.setting(.patient,to:32,locking:.government)
        s.adopt(.shares(1,nil,custom))
        guard s.city.town.insurance(1)==custom,s.city.town.insurance(0)==amended else{throw Violation("local care")}
        try await show("care-override")
        s.move(true)
        guard s.city.town.insurance(1)==amended else{throw Violation("local care undo")}
        s.move(false)
        s.showDistrict=false;s.inspectMap()
        s.showSense(.opportunity);try await show("resident-summary")
        s.inspectBusiness()
        s.engineer.climateFocus = .talent;try await show("business-talent")
        s.engineer.climateFocus = .burden;try await show("business-burden")
        s.engineer.climateFocus = .law;try await show("business")
        s.engineer.area=1;try await show("business-ward")
        s.changeManagement(0);s.panel=true
        try await show("city-finance")
        s.viewRig.camera=seed.rig.marks[1]
        s.addGovernmentFacility(.courthouse)
        try await show("city-justice")
        s.chooseAsset(BuildingAsset(.civicHall,.regional));try await show("city-offices")
        s.chooseAsset(BuildingAsset(.seniorHigh,.district));try await show("school-shelf")
        for (kind,name) in [(Use.courthouse,"city-court"),(.school,"school-single")] {
            guard let site=s.city.town.lots.first(where:{$0.kind==kind}) else{throw Violation(name)}
            s.inspectMap()
            s.viewRig.camera=Camera(focus:xyz(site.center,14),yaw:0.336,pitch:0.416,range:site.footprint.x*1.6)
            s.selectFacility(site.id)
            try await show(name)
        }
        for _ in 0..<4 {s.back()}
        guard s.tool == .city,s.action == .inspect else{throw Violation("final escape")}
        print("Street tools · pointer place/undo/redo · policy undo/redo · \((s.city.town.watch?.local(nil).cameras ?? 0)) cameras · restored inspection")
    }
}
