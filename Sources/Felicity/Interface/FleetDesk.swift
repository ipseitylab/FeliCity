import SwiftUI
import simd

enum Exhibition:Equatable,Sendable {
    case building(BuildingAsset)
    case vehicle(VehicleModel,FleetPaint)
}

/// Journal only the selection. Undo never restores a stale building, rewinds
/// an ambulance already in flight, or refunds a delivery which has arrived.
struct FleetEdit:Sendable {
    let site:Int?
    let task:FleetDuty
    let old,new:[VehicleModel]?
    func apply(to t:inout Town,reverse:Bool=false) {
        func update(_ source:FleetSelection?)->FleetSelection? {
            var next=source ?? FleetSelection()
            next.enabled[task]=reverse ? old:new
            return next.enabled.isEmpty ? nil:next
        }
        if let site {
            guard let i=t.lots.firstIndex(where:{$0.id==site}) else{return}
            t.lots[i].fleet=update(t.lots[i].fleet)
        }else {t.vehicles=update(t.vehicles)}
    }
}
extension Studio {
    func refreshFleet(_ role:FleetDuty) {
        switch role {
        case .freightDuty,.logisticsDuty:city.town.exchange.invalidatePaths()
        case .coachDuty,.taxiDuty,.railDuty:city.town.prepareTransit(graph:built.streets)
        default:break
        }
        canUndo=history.canUndo;canRedo=history.canRedo
        dirty=true;version+=1
    }
    func setRoster(_ selection:[VehicleModel]?) {
        let building=customFleetSite
        guard !busy,fleetSite==nil || building?.duties.contains(duty)==true else{return}
        let records=building == nil ? city.town.vehicles:building?.fleet
        let old=records?.enabled[duty]
        let requested=selection.map{v in duty.choices.filter{v.contains($0)}}
        guard requested != old else{return}
        if requested?.isEmpty==true {toast("garageMin");return}
        if let requested,let site=building,let line=site.flightLine,line.duty==duty,
           !requested.contains(where:{line.supports($0) && city.town.models(duty).contains($0)}) {
            toast(line.helidecks==0 ? "garageAddRoof":"garageMin");return
        }
        let change=FleetEdit(site:building?.id,task:duty,old:old,new:requested)
        var record=Edit(sites:[],after:[],balanceChange:0)
        record.lots=nil;record.fleet=change
        do {
            try history.push(record)
            change.apply(to:&city.town)
            refreshFleet(duty)
        }catch{toast(local(error))}
    }
    func toggleVehicle(_ model:VehicleModel) {
        let site=customFleetSite
        let current=site?.fleet?.enabled[duty] ?? city.town.models(duty)
        if site != nil && !city.town.models(duty).contains(model) && !current.contains(model) {
            toast("garageGlobalOff");return
        }
        let new=current.contains(model) ? current.filter{$0 != model}:current+[model]
        guard !new.isEmpty else{toast("garageMin");return}
        setRoster(new.count==duty.choices.count ? nil:new)
    }
    func vehicleName(_ l:Lot)->String {
        text(l.asset?.label ?? l.kind.rawValue)+"  #\(l.id)"
    }
    func useFleet(_ task:FleetDuty){
        guard customFleetSite?.duties.contains(task) != false else{return}
        duty=task
        garageFocus=nil
    }
    func chooseOrder(_ order:HomeOrder) {
        orderID=order.id
        trip=nil
        if let id=order.vehicle,let agent=city.traffic.running.first(where:{$0.driver?.id==id && $0.driver?.drop(order.id) != nil}) {
            jumpTo(agent.position.plane,range:agent.model?.aerial == true ? 178:95)
            trip=Journey(points:agent.route,roads:agent.alignment,seconds:0)
        }else if let item=city.town.lots.first(where:{$0.id==(order.paid ? order.address:order.shop)}) {
            jumpTo(item.center,range:156)
        }
    }
}
extension FleetDuty {
    var symbol:String {
        switch self {
        case .taxiDuty:return "car.fill"
        case .courtDuty:return "building.columns.fill"
        case .patrolDuty:return "shield.lefthalf.filled"
        case .airPatrol:return "scope"
        case .medicalDuty:return "cross.case.fill"
        case .airAmbulance:return "heart.text.square.fill"
        case .fireDuty:return "flame.fill"
        case .rescueAirDuty:return "airplane.departure"
        case .postDuty:return "envelope.fill"
        case .logisticsDuty:return "truck.box.fill"
        case .mealDuty:return "fork.knife"
        case .parcelDuty:return "shippingbox.fill"
        case .worksDuty:return "wrench.adjustable.fill"
        case .freightDuty:return "truck.box.badge.clock.fill"
        case .coachDuty:return "bus.fill"
        case .railDuty:return "tram.fill"
        }
    }
    var color:Color {
        switch paint {
        case .cityTaxi,.foodService,.publicWorks:return StudioPalette.amber
        case .policeService:return StudioPalette.sky
        case .healthService:return StudioPalette.aqua
        case .fireService:return StudioPalette.coral
        case .postalService:return StudioPalette.meadow
        case .parcelService:return swatch(0xffcb98)
        case .civicTransit:return StudioPalette.sky
        case .privateUse:return StudioPalette.lavender
        }
    }
    var tip:String {
        switch self{
        case .taxiDuty:return "garageTaxiTip"
        case .airAmbulance,.rescueAirDuty:return "garageAirTip"
        case .airPatrol:return "garagePatrolTip"
        case .parcelDuty,.mealDuty:return "garageDeliveryTip"
        case .coachDuty,.railDuty:return "garageTransitTip"
        case .logisticsDuty:return "garageTruckTip"
        default:return "garageServiceTip"
        }
    }
    static let groups:[[FleetDuty]]=[
        [.taxiDuty,.coachDuty,.railDuty],[.patrolDuty,.airPatrol,.courtDuty,.medicalDuty,.airAmbulance,.fireDuty,.rescueAirDuty],
        [.mealDuty,.parcelDuty,.logisticsDuty,.postDuty],[.worksDuty,.freightDuty]]
}
