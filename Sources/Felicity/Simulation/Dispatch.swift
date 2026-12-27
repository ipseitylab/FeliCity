import Foundation
import simd
import FelicityContracts

enum CallKind:String,Codable,Sendable,CaseIterable {
    case fireEngine,airSuppression,paramedic,airMedic,searchUnit,rescueAir,evacuate,wrecker
    case deathcare,beatCar,detaineeVan,reentry,refuse,binTransfer,postalPickup,mailRoute,cashTransit,gritter,pavingCrew,plazaVan,patrolFlight
    func carries(_ count:Int,in unit:VehicleModel)->Bool {
        switch handler {
        case .paramedic,.beatCar,.evacuate:count<=unit.passengerLimit
        case .detaineeVan,.reentry:count<=unit.detaineeLimit
        default:true
        }
    }
    var priority:Int {
        switch self {
        case .fireEngine,.airSuppression,.paramedic,.airMedic,.evacuate,.rescueAir,.searchUnit:7
        case .wrecker,.deathcare:6
        case .beatCar,.gritter:5
        case .patrolFlight:2
        case .refuse,.pavingCrew,.plazaVan:4
        case .detaineeVan,.binTransfer,.reentry:3
        default:2
        }
    }
    var disaster:Bool {priority>=6}
    var flight:Bool {self == .airMedic || self == .airSuppression || self == .rescueAir || self == .patrolFlight}
    var user:RoadUser {
        switch self {
        case .gritter,.pavingCrew,.refuse,.binTransfer,.postalPickup,.mailRoute,.plazaVan,.cashTransit,.detaineeVan,.reentry:return .serviceVan
        default:return .rescue
        }
    }
    var fleetKind:Int {
        if flight{return 6}
        switch self {
        case .refuse,.binTransfer,.wrecker,.pavingCrew,.gritter,.fireEngine,.searchUnit:return 1
        case .evacuate:return 2
        default:return 0
        }
    }
    var livery:Int {
        switch self {
        case .fireEngine,.airSuppression:return 0xb73629
        case .paramedic,.airMedic:return 0xf6f5e8
        case .searchUnit,.rescueAir,.wrecker,.pavingCrew,.gritter:return 0xe7a746
        case .beatCar,.patrolFlight,.reentry,.detaineeVan:return 0x234676
        case .refuse,.binTransfer:return 0x47785a
        case .deathcare:return 0x25282b
        case .mailRoute,.postalPickup:return 0xc44737
        case .evacuate:return 0xf0bd37
        default:return 0xb4c6c5
        }
    }
    var handler:CallKind {
        switch self {
        case .airSuppression:return .fireEngine
        case .airMedic:return .paramedic
        case .rescueAir:return .searchUnit
        default:return self
        }
    }
    var seconds:Float {
        switch self {
        case .refuse,.postalPickup,.cashTransit,.mailRoute,.plazaVan:return 84
        case .gritter,.pavingCrew:return 720
        case .detaineeVan,.binTransfer,.deathcare,.beatCar:return 430
        case .patrolFlight:return 295
        case .fireEngine,.airSuppression:return 1250
        case .searchUnit,.rescueAir:return 2180
        default:return 540
        }
    }
}
extension Use {
    var jobsServed:[CallKind] {
        switch self {
        case .clinic,.hospital:return [.paramedic]
        case .traumaBase:return [.airMedic]
        case .cemetery,.crematorium:return [.deathcare]
        case .fire:return [.fireEngine,.searchUnit]
        case .fireBase:return [.airSuppression]
        case .police,.policeHQ:return [.beatCar,.patrolFlight]
        case .jail,.courthouse:return [.detaineeVan]
        case .prison:return [.reentry]
        case .shelter,.evacuationHub:return [.evacuate]
        case .servicePoint:return [.refuse,.plazaVan]
        case .garbage:return [.refuse,.binTransfer]
        case .post:return [.mailRoute]
        case .postHub:return [.postalPickup]
        case .bank:return [.cashTransit]
        case .maintenance:return [.pavingCrew,.wrecker,.gritter]
        case .snowDepot:return [.gritter,.wrecker]
        case .disasterResponse:return [.searchUnit,.wrecker,.evacuate]
        default:return []
        }
    }
}
struct Doorstep:Codable,Equatable,Sendable {
    // Integer grams, individual letters, cases and patients. Facilities use
    // the same record for received cargo and the waiting transfer queue.
    var refuse:Int64=0,store:Int64=0,buried:Int64=0
    var mail=0,outbox=0,sorted=0,deaths=0,patients=0,patientID=0
    var suspects=0,custody=0,released=0,sheltered=0,casualties=0
    var fire:Float=0,crime:Float=0,heat:Float=0,availability:Float=1
    var lastMail=0,lastBank=0,lastCollection=0,lastPatrol=0,lastTransfer=0,lastSupplied=0
    var staffTime=0,visits=0
    var valid:Bool {
        (0...Int(Int32.max)).contains(patientID) && (0...1_000_000_000_000).contains(visits)
            && (0...1_000_000_000_000_000_000).contains(staffTime)
            && [refuse,store,buried].allSatisfy{(0...10_000_000_000_000).contains($0)}
            && [mail,outbox,sorted,deaths,patients,suspects,custody,released,sheltered,casualties].allSatisfy{(0...1_000_000_000).contains($0)}
            && [fire,crime,heat,availability].allSatisfy{(0...1).contains($0)}
            && [lastMail,lastBank,lastCollection,lastPatrol,lastTransfer,lastSupplied].allSatisfy{(0...51_000_000).contains($0)}
    }
}
extension Lot {
    var desk:Doorstep {serviceRecord ?? Doorstep()}
    var availableVehicles:Int {
        guard inService,reliability>0.22 else{return 0}
        let staffed=fixedJobs>0 ? Float(max(0,workers-deliveryStaff))/Float(fixedJobs):1
        let extraTeam=kind == .post || kind == .postHub || kind == .servicePoint ? deliveryStaff:0
        let base=kind == .disasterResponse ? 9:kind == .garbage || kind == .post ? 5:3
        let shift=clamp(0.34+staffed,0.3,1)
        if let asset {
            let extra=civic.count(.helipad)+2*max(0,level-1)+civic.fleet
            if asset.fleet==0 && extra==0 {return 0}
            return max(1,Int(Float(asset.fleet+extra)*shift)+extraTeam)
        }
        return max(1,Int(Float(base+2*level+civic.fleet)*shift*efficiency)+extraTeam)
    }
}
struct DispatchTarget:Sendable {
    var task:CallKind
    var place:Int
    var address:Int
    var point:V2
    var district:Int
    var road:Int
    var quantity:Int
    var urgency:Int
    var patient:Int=0
    var incident:Int=0
    var alarm:Int?
    var relief:Bool=true
    var key:Int64 {
        if let alarm {return ServiceRun.alarmKey(alarm,air:task.flight)}
        let id=incident>0 ? 2_000_000_000+incident:place>0 ? place:1_000_000_000+road
        return ServiceRun.key(task,id)
    }
}
struct ServiceRun:Codable,Equatable,Sendable {
    var id:Int,kind:CallKind
    var provider:Int,destination:Int,road:Int
    var origin:V2,goal:V2
    var start:Int,seconds:Float
    var amount:Int
    var caseID=0,person=0
    var alarm:Int?
    var route:HaulPath?
    var reverse:HaulPath?
    var truck:Int?
    var landingPad:Int?
    var vehicle:VehicleModel?
    var progress:Float=0
    var completed=false,failed=false
    var valid:Bool {
        (1...1_000_000_000_000).contains(id) && (1..<1_000_000_000).contains(provider)
            && (0..<1_000_000_000).contains(destination) && (0..<1_000_000_000).contains(caseID)
            && (0...51_000_000).contains(start) && (0...Int(Int32.max)).contains(person)
            && (1..<Traffic.maxArchiveVehicleID).contains(truck ?? 1)
            && (caseID==0 || (destination==0 && (kind == .wrecker || kind.handler == .paramedic)))
            && (vehicle.map{kind.duty.choices.contains($0) && kind.carries(amount,in:$0)} ?? true) && (landingPad.map{(0...7).contains($0)} ?? true) && (1..<1_000_000_000).contains(road)
            && (alarm.map{kind.handler == .fireEngine && (1...1_000_000_000).contains($0)} ?? true)
            && abs(goal.x)<WorldScale.half && abs(goal.y)<WorldScale.half
            && abs(origin.x)<WorldScale.half && abs(origin.y)<WorldScale.half
            && (0...1e7).contains(seconds) && (0...1).contains(progress) && (0...10_000_000_000).contains(amount)
            && (route?.valid ?? true) && (reverse?.valid ?? true)
    }
    static func alarmKey(_ id:Int,air:Bool)->Int64 { -(Int64(id)*2+(air ? 1:0)) }
    static func key(_ task:CallKind,_ place:Int)->Int64 {
        Int64(place)*32+Int64(CallKind.allCases.firstIndex(of:task.handler)!)
    }
    var key:Int64 {
        if let alarm {return Self.alarmKey(alarm,air:kind.flight)}
        let code=caseID>0 ? 2_000_000_000+caseID:destination>0 ? destination:1_000_000_000+road
        return Self.key(kind,code)
    }
}
struct FleetResponse:Codable,Sendable,Equatable {
    var job:Int,interrupted:Bool
}
struct WorksAudit:Codable,Equatable,Sendable {
    var opening:Int64=0,generated:Int64=0,recycled:Int64=0,fuel:Int64=0,disposed:Int64=0,closing:Int64=0
    var picked:Int64=0,stock:Int64=0,capacity:Int64=0
    var expense:Int64=0,income:Int64=0
    var answered=[CallKind:Int]()
    var missing=[CallKind:Int]()
    var responseSeconds:Double=0
    var regionalResponses:Int?
    var waiting=0,active=0,dispatched=0,returned=0,declined=0,abandoned=0,sky=0
    var protected=0,letters=0,arrests=0,transfers=0,saved=0,burials=0
    var residual:Int64 {opening+generated-recycled-fuel-disposed-closing}
}
struct PublicWorks:Codable,Equatable,Sendable {
    static let limit=8192
    var operations=[ServiceRun]()
    var statistics=WorksAudit()
    var next=1
    var serviceCount=0
    var ash:Int64=0,salvage:Int64=0,combustible:Int64=0
    var deicer=[Int:Float]()
    var shifts=[CallKind:Int]()
    var enabled=true
    var detailed=72
    var defaultResponse=true
    var valid:Bool {
        (1...1_000_000_000_000).contains(next) && operations.count<=Self.limit && (0...240).contains(detailed)
        && (0...256).contains(statistics.regionalResponses ?? 0) && (0...1_000_000_000_000).contains(serviceCount)
        && shifts.values.allSatisfy{(0...100).contains($0)} && deicer.values.allSatisfy{(0...1).contains($0)}
        && [ash,salvage,combustible].allSatisfy{(0...1_000_000_000_000_000).contains($0)} && operations.allSatisfy(\.valid)
    }
}
