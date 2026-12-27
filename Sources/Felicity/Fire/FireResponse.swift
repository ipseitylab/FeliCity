import Foundation
import simd
import FelicityContracts

enum SuppressionMethod:Int,CaseIterable,Sendable {
    case pump,ladder,heli,lift,drone
    var litres:Float {
        switch self {case .pump:6100;case .ladder:3920;case .heli:2130;case .lift:730;case .drone:132}
    }
    var seconds:Float {
        switch self {case .pump:14;case .ladder:21;case .heli:11;case .lift:12;case .drone:9}
    }
    func delivery(_ elapsed:Float)->Float {
        let t=elapsed/seconds
        switch self {
        case .pump:return smooth((t-0.14)/0.78)
        case .ladder:return smooth((t-0.36)/0.48)
        case .heli:return smooth((t-0.16)/0.52)
        case .lift:return (smooth((t-0.14)/0.25)+smooth((t-0.54)/0.27))*0.5
        case .drone:return smooth((t-0.12)/0.71)
        }
    }
    func efficacy(high:Bool,forest:Bool)->Float {
        switch self {
        case .pump:high ? 0.37:forest ? 0.53:0.85
        case .ladder:high ? 0.89:forest ? 0.46:0.64
        case .heli:forest ? 0.92:high ? 0.61:0.47
        case .lift:forest ? 0.63:high ? 0.68:0.55
        case .drone:forest ? 0.24:high ? 0.36:0.32
        }
    }
}
extension VehicleModel {
    var suppression:SuppressionMethod {
        switch self {
        case .ladderTruck:.ladder
        case .rescueRotor,.attackRotor:.heli
        case .airLift,.suppressionLift:.lift
        case .waterDrone:.drone
        default:.pump
        }
    }
}
extension Lot {
    var highFire:Bool {(customization?.floors ?? asset?.floors ?? kind.floors)>=5}
}
extension DispatchTarget {
    func bestResponse(_ choices:[VehicleModel],_ lots:[Lot],_ positions:[Int:Int])->[VehicleModel] {
        guard alarm != nil,choices.count>1 else{return choices}
        let tower=positions[place].map{lots[$0].highFire} ?? false
        let preference:[VehicleModel]
        if choices[0].aerial {
            if place==0 || urgency>130 {preference=[.attackRotor,.suppressionLift,.rescueRotor,.airLift,.waterDrone]}
            else if tower {preference=[.suppressionLift,.attackRotor,.waterDrone,.airLift,.rescueRotor]}
            else if urgency<115 {preference=[.waterDrone,.suppressionLift,.attackRotor,.airLift,.rescueRotor]}
            else {preference=[.suppressionLift,.attackRotor,.airLift,.rescueRotor,.waterDrone]}
        }else{
            preference=tower ? [.ladderTruck,.fireTender,.rescueRig]:[.fireTender,.ladderTruck,.rescueRig]
        }
        guard let model=preference.first(where:{choices.contains($0)}) else{return choices}
        return [model]
    }
}

extension Town {
    func alarms(_ g:StreetGraph,pending:Set<Int64>)->[DispatchTarget] {
        guard let fires=environment.fires, fires.active>0 else{return []}
        var result=[DispatchTarget]()
        for site in fires.sites where site.burning {
            let parcel=site.forest ? nil:lots.first(where:{$0.id==site.lot})
            let idx=site.forest ? g.closest(site.point,limit:62,frontage:true):nil
            let node=idx.flatMap{g.routing.address($0)}
            let address=parcel.map(g.corridor) ?? node ?? -1
            let road=parcel?.road ?? idx.map{g.nodes[$0].road} ?? 1
            let pendingGround=pending.contains(ServiceRun.alarmKey(site.id,air:false))
            let pendingAir=pending.contains(ServiceRun.alarmKey(site.id,air:true))
            let combined=site.heat>=0.48 || (parcel?.highFire==true && site.heat>0.31) || site.forest
            if !combined && (pendingGround || pendingAir) {continue}
            func request(_ kind:CallKind,_ fallback:Bool) {
                result.append(DispatchTarget(task:kind,place:site.lot,address:address,point:site.point,
                      district:parcel?.district ?? -1,road:max(1,road),quantity:1,urgency:92+Int(site.heat*80),
                      alarm:site.id,relief:fallback))
            }
            if address>=0 && !pendingGround {request(.fireEngine,!combined)}
            if (combined || address<0) && !pendingAir {request(.airSuppression,false)}
        }
        return result
    }
    mutating func suppress(_ job:ServiceRun,share:Float) {
        guard share>0,let id=job.alarm,let group=environment.fires,
              let flame=group.sites.first(where:{$0.id==id && $0.burning}) else{return}
        let method=(job.vehicle ?? .fireTender).suppression
        let index=flame.forest ? nil:lots.firstIndex{$0.id==flame.lot}
        let high=index.map{lots[$0].highFire} ?? false
        let agent=method.efficacy(high:high,forest:flame.forest)
        let coverage=clamp(1.16-max(0,flame.radius-21)*0.0066,0.37,1)
        let fuel=clamp(1.18-flame.fuel*0.19,0.92,1.1)
        let supply:Float=job.kind.flight ? 1:0.72+0.28*(index.map{lots[$0].reliability} ?? 1)
        let dose=share*agent*coverage*fuel*supply
        environment.fires?.wet(id,dose:dose,litres:share*method.litres*supply,flying:job.kind.flight,hour:hour)
        if let i=index {lots[i].indicateHeat(max(0,flame.heat-dose)<0.038 ? 0:flame.heat-dose)}
    }
    mutating func discharge(_ jobID:Int,model:VehicleModel,was:Float,remaining:Float) {
        let method=model.suppression
        let share=method.delivery(method.seconds-remaining)-method.delivery(method.seconds-was)
        guard share>0,let job=publicWorks?.operations.first(where:{$0.id==jobID && $0.alarm != nil}) else{return}
        suppress(job,share:share)
    }
}
