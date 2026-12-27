import Foundation
import simd
import FelicityContracts

enum EstateTool:String,CaseIterable,Sendable {case chooseGround,addFacilities,runCampus,airsidePlan}
enum EstateShape:String,CaseIterable,Sendable {case campusPolygon,campusBrush,campusRectangle}
enum UniversityPage: String, CaseIterable, Sendable {
    case uniOverview, uniDegrees, uniHousing, uniResearch, uniSports
    var symbol: String {
        switch self {
        case .uniOverview: "calendar"
        case .uniDegrees: "graduationcap.fill"
        case .uniHousing: "bed.double.fill"
        case .uniResearch: "flask.fill"
        case .uniSports: "trophy.fill"
        }
    }
}
struct CampusControl {
    var selected:Int?
    var kind:CampusKind = .medicalPark
    var shape:EstateShape = .campusRectangle
    var tool:EstateTool = .chooseGround
    var outline=[V2]()
    var diameter:Float=330
    var expanding=false
    var placement=CampusPlacement(unit:.outpatientHall)
    var placing=false
    var specialty:Specialty = .generalCare
    var universityPage: UniversityPage = .uniOverview
    var degree: UniversityDegree = .bachelor
    var carrier:Int?
    var aircraft:Airliner = .coastalJet
    var airPage:AirportSection = .flightControls
    var strip:AirsideKind = .runwayStrip
    var removeStrip=false
    var masterPlan=false
    var airportScale:AirportScale = .twinField
    var bearing=0
    var offer:AirportEarthwork?
    var pin:V2?
    var planningAirport:Bool {masterPlan && tool == .chooseGround && kind.airport && !expanding}
    func requestedPlan(_ cursor:V2?)->AirportPlan? {
        guard planningAirport,let p=pin ?? cursor else{return nil}
        return AirportPlan(size:airportScale,center:p,angle:bearing)
    }
    mutating func clearAirport(){pin=nil;offer=nil}
    var snapshots=false
    var shapeHint:String {
        switch shape {case .campusBrush:"campusBrushHint";case .campusPolygon:"campusPolygonHint";case .campusRectangle:"campusRectangleHint"}
    }
    func boundary(toward p:V2?=nil)->Boundary {
        switch shape {
        case .campusBrush:
            return Boundary.disc(at:p ?? outline.first ?? .zero,radius:diameter/2)
        case .campusRectangle:
            guard let a=outline.first,let b=p ?? outline.last else{return Boundary(ring:[])}
            return Boundary(ring:[a,[b.x,a.y],b,[a.x,b.y]])
        case .campusPolygon:
            return Boundary(ring:outline+(p.map{[$0]} ?? []))
        }
    }
}
/// Structural edits restore geometry, reserving the latest attendance,
/// active flights and the receipts already settled by the city clock.
struct EstateChange:Sendable {
    func removesLivePavement(in town:Town,reverse:Bool)->Bool {
        guard let id=old?.id ?? new?.id,let live=town.estates.first(where:{$0.id==id})?.flights else{return false}
        if (reverse ? old:new)?.flights == nil {
            let removed=Set(town.lots.lazy.filter{$0.wing?.campus==id}.map(\.id))
            if !live.aircraft.isEmpty ||
                town.gateways?.contains(where:{$0.mode == .airCorridor && removed.contains($0.terminal ?? 0)})==true ||
                town.exchange.incoming.contains(where:{removed.contains($0.air?.terminal ?? 0)}) {return true}
        }
        let remaining=Set(((reverse ? old:new)?.flights?.pavements ?? []).map(\.id))
        return live.aircraft.contains{!remaining.isSuperset(of:$0.ground.links)}
    }
    let old,new:Campus?
    var bytes:Int {(old?.bytes ?? 0)+(new?.bytes ?? 0)}
    func install(in town:inout Town,reverse:Bool) {
        let entry=reverse ? old:new
        guard let id=entry?.id ?? old?.id ?? new?.id else{return}
        if var value=entry {
            if let index=town.campuses?.firstIndex(where:{$0.id==id}),let current=town.campuses?[index] {
                value.medicine=current.medicine;value.college=current.college;value.name=current.name
                value.reservations=current.reservations
                if var live=current.flights,let layout=value.flights {
                    live.pavements=layout.pavements;live.nextSurface=max(layout.nextSurface,live.nextSurface)
                    live.survey();value.flights=live
                }
                town.campuses?[index]=value
            }else{town.estates.append(value)}
        }else{town.estates.removeAll{$0.id==id}}
        town.services=nil
    }
}
extension Studio {
    var activeEstate:Campus? {city.town.estates.first{$0.id==campus.selected}}
    var onCampus:Bool {tool == .city && action == .campusPlanner}
    var estateBuilding:Bool {onCampus && campus.tool == .addFacilities && campus.placing && activeEstate != nil}
    var campusHint:String{
        if let problem=draft.problem{return problem}
        if campus.planningAirport {return campus.pin==nil ? "chooseAirportSite":"airportStubs"}
        if campus.tool == .chooseGround {return campus.shapeHint}
        if activeEstate==nil {return "pickEstate"}
        if campus.tool == .airsidePlan {return campus.removeStrip ? "liftStripTip":campus.strip.stand ? "standTip":"stripTip"}
        if estateBuilding {return "campusSiteHint"}
        return "pickWing"
    }
    func pickCampus(_ group:Campus,tab:EstateTool = .addFacilities,center:Bool=false){
        if !onCampus {chooseCivic(.campusPlanner)}
        if campus.selected != group.id {
            campus.universityPage = .uniOverview
            campus.degree = .bachelor
        }
        campus.clearAirport();campus.outline=[];campus.selected=group.id;campus.kind=group.kind;campus.placing=false
        campus.expanding=false;campus.tool=tab;campus.carrier=group.flights?.carriers.first?.id
        campus.airPage = .flightControls
        campus.specialty=group.medicine?.active.first ?? .generalCare
        campus.placement=CampusPlacement(unit:group.kind.modules[0])
        siteID=nil;panel=true;refreshNeeded=true;draft=Draft()
        if center {jumpTo(group.center,range:clamp(length(group.area.high-group.area.low)*0.92,150,3900))}
    }
    func manageUniversity(_ group: Campus, page: UniversityPage, degree: UniversityDegree? = nil) {
        pickCampus(group, tab: .runCampus)
        campus.universityPage = page
        if let degree { campus.degree = degree }
    }
    func configureCampus(_ id:Int,_ body:(inout Campus)->Void) {
        guard !busy,let i=city.town.campuses?.firstIndex(where:{$0.id==id}),var entry=city.town.campuses?[i] else{return}
        body(&entry)
        guard entry.valid else{toast("invalidCampus");return}
        city.town.campuses?[i]=entry;dirty=true;version+=1
    }
    func updateMedical(_ key:Specialty,at id:Int,_ change:(inout MedicalTeam)->Void) {
        configureCampus(id){c in
            var value=c.medicine?.teams[key] ?? MedicalTeam()
            change(&value);c.medicine?.teams[key]=value
        }
    }
    func amendWing(_ lot:Lot,clinic:Specialty?=nil,subject:Subject?=nil) {
        guard !busy,let key=city.town.lots.firstIndex(where:{$0.id==lot.id}),let part=lot.wing else{return}
        var t=city.town
        if let clinic,part.unit.department {t.lots[key].wing?.clinic=clinic;campus.specialty=clinic}
        if let subject,part.unit.faculty {t.lots[key].wing?.faculty=subject}
        t.services=nil
        guard let revised=t.lots[key].wing,revised != part else{return}
        var edit=Edit(sites:[],after:[],balanceChange:0)
        edit.assignment=WingAssignment(lot:lot.id,before:part,after:revised)
        do{try commitMunicipal(t,change:edit)}catch{toast(local(error))}
    }
    func setEstateTool(_ page:EstateTool) {
        campus.clearAirport();campus.outline=[];campus.tool=page;campus.placing=false;campus.expanding=false
        campus.removeStrip=false;draft=Draft();message="";refreshNeeded=true
    }
    func selectUnit(_ unit:CampusUnit) {
        siteID=nil;message="";campus.tool = .addFacilities;campus.placing=true;campus.placement.unit=unit
        switch unit {
        case .artsStudio:campus.placement.faculty = .performingArts
        case .workshopHall:campus.placement.faculty = .engineeringCourse
        case .labSchool:campus.placement.faculty = .lifeSciences
        default:break
        }
        refreshNeeded=true
    }
    func blueprint(_ p:V2,_ group:Campus)->BuildingProposal{
        let survey=CampusSurvey(town:city.town,land:city.land,net:built.net,streets:built.streets,
                                parcels:built.geometry.cache.parcels,group:group)
        var proposal=survey.propose(p,campus.placement,district:district)
        if proposal.valid && campus.placement.unit == .hubTerminal {
            do {
                let roads=try city.terminalApproach(Plot(proposal.lot),net:built.net,first:city.plan.nextID)
                proposal.accessRoads=roads
                proposal.cost+=roads.reduce(0){$0+$1.construction}
            }catch{proposal.issue="terminalAccessSpace"}
        }
        return proposal
    }
    func estateUpdate(_ next:Town,old:Campus?,new:Campus?)throws{
        var e=Edit(sites:[],after:[],balanceChange:next.balance-city.town.balance)
        e.development=EstateChange(old:old,new:new)
        if old?.flights?.pavements==new?.flights?.pavements || old==nil && new?.flights?.pavements.isEmpty != false {
            try history.push(e);city.town=next
            dirty=true;version+=1;canUndo=history.canUndo;canRedo=history.canRedo
        }else{try commitMunicipal(next,change:e)}
    }
    func finishCampus(_ q:V2?=nil) {
        guard !busy else{return}
        do{
            var town=city.town
            let shape=campus.boundary(toward:q)
            if campus.expanding,let prior=activeEstate,let index=town.estates.firstIndex(where:{$0.id==prior.id}) {
                guard shape.valid,shape.within(city.land.territory),shape.area>=2500 else{throw Violation("campusBoundary")}
                guard !town.estates.contains(where:{$0.id != prior.id && $0.area.intersects(shape)}) else{throw Violation("otherCampus")}
                var copy=prior;copy.area=shape
                guard copy.valid,town.members(prior.id).allSatisfy({shape.encloses(Plot($0))}) else{throw Violation("outsideCampus")}
                town.campuses?[index]=copy;try estateUpdate(town,old:prior,new:copy)
                pickCampus(copy)
            }else{
                let key=try town.reserveCampus(campus.kind,shape,land:city.land)
                guard let new=town.estates.first(where:{$0.id==key}) else{throw Violation("invalidCampus")}
                try estateUpdate(town,old:nil,new:new)
                pickCampus(new)
            }
        }catch{toast(local(error))}
    }
    func retireCampus() {
        guard !busy,let current=activeEstate else{return}
        var town=city.town
        guard town.members(current.id).isEmpty,current.flights?.pavements.isEmpty != false else{toast("occupiedCampus");return}
        town.estates.removeAll{$0.id==current.id}
        do{try estateUpdate(town,old:current,new:nil);campus=CampusControl();siteID=nil}catch{toast(local(error))}
    }
    func airportProposal(_ site:Campus,at p:V2)throws->Airside {
        guard let air=site.flights,let start=campus.outline.first else{throw Violation("stripTip")}
        return try air.design(campus.strip,from:start,to:p,in:site.area,land:city.land,net:built.net,
                              lots:city.town.lots,rail:city.town.rapid)
    }
    func airsideClick(_ p:V2,site:Campus)throws {
        guard let air=site.flights,let i=city.town.campuses?.firstIndex(where:{$0.id==site.id}) else{return}
        var town=city.town,after=site
        if campus.removeStrip {
            guard let chosen=air.pavements.filter({$0.plot.contains(p,extra:1.2)}).min(by:{
                distance(p,$0.projection(p).plane)<distance(p,$1.projection(p).plane)
            }) else{throw Violation("liftStripTip")}
            try after.flights?.lift(chosen.id)
        }else if campus.outline.isEmpty {
            campus.outline=[air.anchor(p)];refreshNeeded=true;return
        }else{
            let proposal=try airportProposal(site,at:p)
            try after.flights?.pave(proposal)
            try town.pay(proposal.cost)
        }
        town.campuses?[i]=after;try estateUpdate(town,old:site,new:after)
        campus.outline=[];refreshNeeded=true
    }
    func estateClick(_ p:V2,double:Bool) {
        if campus.planningAirport {surveyAirport(at:p);return}
        if campus.tool == .chooseGround {
            switch campus.shape {
            case .campusBrush:finishCampus(p)
            case .campusRectangle:
                if campus.outline.isEmpty {campus.outline=[p]}else{finishCampus(p)}
            case .campusPolygon:
                if double || campus.outline.count>=3 && distance(p,campus.outline[0])<5 {finishCampus();return}
                if campus.outline.count<128 && distance(p,campus.outline.last ?? p+1)>1 {campus.outline.append(p)}
            }
            return
        }
        guard let current=activeEstate else{setEstateTool(.chooseGround);return}
        do{
            if campus.tool == .airsidePlan {try airsideClick(p,site:current);return}
            if estateBuilding {
                let proposal=blueprint(p,current)
                var town=city.town
                try town.addWing(proposal)
                if proposal.accessRoads.isEmpty {
                    try commitTown(town,before:[],after:[proposal.lot])
                }else{
                    var edit=try Edit(city.plan,city.installing(proposal.accessRoads))
                    edit.lots=([],[proposal.lot],town.balance-city.town.balance)
                    try commitMunicipal(town,change:edit)
                }
                siteID=proposal.lot.id;campus.placing=false
            }else if let site=city.town.lot(at:p,range:9),let w=city.town.lots[site].wing,
                      let campusSite=city.town.estates.first(where:{$0.id==w.campus}) {
                pickCampus(campusSite,tab:campus.tool)
                siteID=city.town.lots[site].id
                if let key=w.specialty {campus.specialty=key}
            }else if let group=city.town.estates.first(where:{$0.area.contains(p)}) {
                pickCampus(group,tab:group.kind.academic ? .runCampus : .addFacilities)
            }else{siteID=nil}
        }catch{toast(local(error))}
    }
    func newAirline(_ model:Airliner) {
        guard let group=activeEstate,var air=group.flights else{return}
        let id=air.nextService
        let terminal=air.assignedTerminal(AirService(id:id,name:"",paint:1,type:model))
        let key=city.town.gateways?.first{$0.mode == .airCorridor && $0.enabled && $0.terminal==terminal && terminal != nil}?.id
        do{
            try air.createRoute(model,localName:text("routeTitle")+" \(id)",corridor:key)
            if key != nil {air.carriers[air.carriers.count-1].terminalID=terminal}
            configureCampus(group.id){$0.flights=air}
            campus.carrier=id;campus.airPage = .flightControls
        }catch{toast(local(error))}
    }
    func updateFlight(_ id:Int,_ change:(inout AirService)->Void){
        guard let current=activeEstate,let i=current.flights?.carriers.firstIndex(where:{$0.id==id}) else{return}
        configureCampus(current.id){c in
            if var entry=c.flights?.carriers[i]{change(&entry);c.flights?.carriers[i]=entry}
        }
    }
    func undoCampusPoint(){
        if !campus.outline.isEmpty {campus.outline.removeLast();draft.problem=nil;refreshNeeded=true}
    }
}
/// An editor undo changes the assignment only, never the money, staff,
/// residents, utility delivery or damage acquired since the edit.
struct WingAssignment:Sendable {
    let lot:Int
    let before,after:CampusWing
    func apply(to town:inout Town,reverse:Bool) {
        guard let i=town.lots.firstIndex(where:{$0.id==lot}),let item=town.lots[i].wing,
              item.campus==before.campus,item.unit==before.unit else{return}
        let wing=reverse ? before:after
        town.lots[i].wing?.clinic=wing.clinic
        town.lots[i].wing?.faculty=wing.faculty
        town.services=nil
    }
}
