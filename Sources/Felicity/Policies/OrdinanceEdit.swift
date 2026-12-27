import Foundation
import simd

enum AreaService:Sendable {case freeTransit,green}
enum OrdinanceEdit:Sendable {
    indirect case bundle([OrdinanceEdit])
    case access(Int?,TrafficLaw,TrafficLaw)
    case cycling(Int?,CyclePolicy?,CyclePolicy?)
    case environment(Int?,Set<Abatement>,Set<Abatement>)
    case medicine(Int?,HealthPolicy?,HealthPolicy?)
    case shares(Int?,InsuranceShares?,InsuranceShares?)
    case grant(TalentPlan,TalentPlan)
    case hire(TaxiTariff,TaxiTariff)
    case security(Bool,Bool)
    case service(Int?,AreaService,Bool,Bool)
    func apply(to t:inout Town,reverse:Bool=false) {
        var city=t.cityPolicy
        switch self {
        case let .bundle(changes):
            if reverse {for item in changes.reversed(){item.apply(to:&t,reverse:true)}}
            else {for item in changes {item.apply(to:&t)}}
            return
        case let .cycling(id,old,new):
            let value=reverse ? old:new
            if let id {
                guard t.districts.indices.contains(id) else{return}
                t.districts[id].cycles=value
            }else {city.cycles=value}
        case let .access(id,old,new):
            let v=reverse ? old:new
            if let id {
                if t.districts.indices.contains(id) {t.districts[id].traffic=v.bits==0 ? nil:v}
                return
            }
            city.law=v
        case let .shares(id,old,new):
            let next=reverse ? old:new
            guard next?.valid != false else{return}
            if let id {
                if t.districts.indices.contains(id){t.districts[id].insurance=next}
                return
            }
            city.insurance=next
        case let .environment(id,old,new):
            let value=reverse ? old:new
            if let id {
                guard t.districts.indices.contains(id) else{return}
                t.districts[id].abatement=value.isEmpty ? nil:value
                return
            }
            city.abatement=value.isEmpty ? nil:value
        case let .medicine(id,old,new):
            let terms=reverse ? old:new
            if let id {
                if t.districts.indices.contains(id){t.districts[id].health=terms}
                return
            }
            city.health=terms
        case let .grant(old,new):city.talent=reverse ? old:new
        case let .security(old,new):
            let on=reverse ? old:new
            city.stationSecurity=on ? true:nil
            if !on {t.screeners=nil}
        case let .hire(old,new):
            let next=reverse ? old:new
            guard next.valid else{return}
            city.cab=next==TaxiTariff() ? nil:next
        case let .service(id,key,old,new):
            let v=reverse ? old:new
            if let id {
                guard t.districts.indices.contains(id) else{return}
                if key == .green {t.districts[id].green=v}
                else{t.districts[id].freeTransit=v}
                return
            }
            if key == .green {city.green=v} else {city.freeTransit=v}
        }
        t.council=city==CouncilPolicy() ? nil:city
    }
}
extension Studio {
    func adopt(_ measure:OrdinanceEdit){
        if busy {return}
        var record=Edit(sites:[],after:[],balanceChange:0)
        record.lots=nil;record.adoption=measure
        do{
            try history.push(record)
            measure.apply(to:&city.town)
            refreshPolicy(measure)
        }catch{toast(local(error))}
    }
    func refreshPolicy(_ edit:OrdinanceEdit) {
        if case .access=edit {policyChanged();return}
        if case .cycling=edit {cyclingChanged();return}
        city.town.recordOutlook(built.streets)
        dirty=true;version+=1;canUndo=history.canUndo;canRedo=history.canRedo
    }
    func cyclingChanged() {
        city.checkBays(built,geometry:false)
        city.town.cycleReport=CycleReport(city.town)
        city.town.recordOutlook(built.streets)
        dirty=true;version &+= 1;canUndo=history.canUndo;canRedo=history.canRedo;refreshNeeded=true
    }
    func inspectDistrict(_ p:V2) {
        let t=city.town
        let defaultID=t.lot(at:p,range:32).map{t.lots[$0].district} ?? -1
        let value=t.jurisdiction(p,fallback:defaultID)
        guard t.districts.indices.contains(value) else{toast("lawEmpty");return}
        cityWide=false;district=value;showDistrict=true;paintDistrict=false
        if [1,5,6,9].contains(lawTab) {lawTab=0}
    }
    func centerDistrict() {
        districtCursor.update(city.town)
        guard let target=districtCursor.anchors[district] else{toast("lawEmpty");return}
        jumpTo(target,range:clamp(city.rig.camera.range,285,1210))
    }
    func nameDistrict(_ number:Int,_ proposed:String){
        guard city.town.districts.indices.contains(number) else{return}
        var result=String(proposed.trimmingCharacters(in:.whitespacesAndNewlines).prefix(32))
        while result.utf8.count>120{result.removeLast()}
        city.town.districts[number].name=result.isEmpty ? nil:result
        dirty=true;version+=1
    }
}
struct WardFacts {
    var population=0,employed=0,properties=0,cellCount=0
    var area:Float {Float(cellCount)*DistrictMap.cell*DistrictMap.cell/1_000_000}
}
