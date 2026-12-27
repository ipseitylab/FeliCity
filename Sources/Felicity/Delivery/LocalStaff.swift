import Foundation
import CivicCore

enum FieldRole:String,Sendable,Codable {
    case mealRider,mailCarrier,haulDriver
}
struct LocalStaff:Sendable,Codable,Equatable {
    var role:FieldRole
    var load=0,pressure=0,quiet=0,posts=0
    // Number of ordinary seats offered at this site's last hiring round.
    // Workers added above the offer form the local delivery shift.
    var regularOffer:Int?
    var valid:Bool {
        (0...100000).contains(load) && (0...12).contains(pressure) && (0...120).contains(quiet) && (0...18).contains(posts) && (0...10000).contains(regularOffer ?? 0)
    }
    /// Hire against sustained demand, then retain through quiet periods.
    /// A vacancy has no effect on fleet capacity until a resident fills it.
    mutating func review(_ demand:Int,busy:Bool,open:Bool,capacity:Int){
        load=min(100000,max(0,demand))
        let baseline=role == .haulDriver ? 3:role == .mailCarrier ? 2:1
        let target=open ? min(capacity,max(busy ? posts+1:0,max(0,load-baseline))):0
        if target>posts {
            quiet=0;pressure+=busy ? 2:1
            if pressure>=3 {posts=min(target,posts+1);pressure=0}
        }else{
            pressure=max(0,pressure-1)
            if target<posts && !busy {
                quiet+=1
                if quiet>=72 {posts=max(0,posts-1);quiet=0}
            }else{quiet=0}
        }
    }
}
extension Lot {
    var deliveryStaff:Int {
        guard let staff=localTeam,staff.posts>0 else{return 0}
        let extra=vacanciesOnShift
        guard extra>0 else{return 0}
        let ordinary=staff.regularOffer ?? max(0,availableJobs-extra)
        return min(extra,max(0,workers-ordinary))
    }
}
extension Town{
    var occupiedJobs:Int {employed+(ownerDrivers ?? 0)}
    var laborForce:Int {max(occupiedJobs,workingAge ?? Int(Float(population)*0.64))}
    var seekingWork:Int {max(0,laborForce-occupiedJobs)}
    var unemployment:Float {Float(seekingWork)/Float(max(1,laborForce))}
    mutating func reviewHiring(_ running:[Move]){
        var workloads=[Int:Int](),kinds=[Int:FieldRole](),saturated=Set<Int>(),assigned=Set<Int>()
        for job in orders?.active ?? [] {
            if let vehicle=job.vehicle {
                if job.courier==0 || !assigned.insert(vehicle).inserted {continue}
            }else if (job.problem == .crewBusy || job.problem == .noDriver) {
                saturated.insert(job.base)
            }
            if job.purpose == .hotMeal {kinds[job.base] = .mealRider}
            else if kinds[job.base]==nil {kinds[job.base] = .haulDriver}
            workloads[job.base,default:0]+=1
        }
        for run in publicWorks?.operations ?? [] where run.kind == .mailRoute || run.kind == .postalPickup {
            kinds[run.provider] = .mailCarrier
            workloads[run.provider,default:0]+=1
        }
        for item in exchange.incoming where item.source>0 && !item.item.digital && item.sea?.offshore != true && item.air?.stage.waitsForAircraft != true {
            if kinds[item.source]==nil {kinds[item.source] = .haulDriver}
            workloads[item.source,default:0]+=1
        }
        // A slow delivery cannot release the employee while the vehicle is
        // still returning. No new job is created for a parcel counted above.
        for m in running where m.driver?.emptyReturn==true && m.origin>0 {
            if let d=m.driver,d.courierID != nil || d.operatorID != nil,assigned.insert(d.id).inserted {
                workloads[m.origin,default:0]+=1
            }
        }
        for i in lots.indices {
            let lot=lots[i],id=lot.id
            guard kinds[id] != nil || lot.localTeam != nil else{continue}
            let postal=lot.kind == .post || lot.kind == .postHub
            let distribution=lot.kind == .servicePoint || lot.kind == .warehouse || lot.kind == .port || lot.kind == .department || lot.kind == .works
            guard postal || distribution || lot.menu != nil || lot.localTeam != nil else{continue}
            let kind=postal ? FieldRole.mailCarrier:kinds[id] ?? lot.localTeam?.role ?? .haulDriver
            let n=workloads[id,default:0]
            let hot=saturated.contains(id) || postal && n>0 && n>=lot.availableVehicles
            let needStaff=hot || n>1
            if lot.localTeam==nil && !needStaff {continue}
            var team=lot.localTeam ?? LocalStaff(role:kind)
            if n>0 {team.role=kind}
            let capacity=min(postal || distribution ? 18:10,max(1,lot.fixedJobs/3+2))
            let open=lot.inService && lot.reliability>0.21 && lot.enterprise?.solvent != false && lot.fixedJobs>0
            team.review(n,busy:open && hot,open:open,capacity:capacity)
            lots[i].localTeam=team.posts==0 && !needStaff && team.pressure==0 ? nil:team
        }
    }
}
extension Population {
    func freeOwners(hour:Int,limit:Int)->[Int]{
        let bound=Swift.min(112,Swift.max(0,limit))
        guard bound>0 else{return []}
        let offset=Int32((hour &* 8501)&0x7fffffff)
        return [Int32](unsafeUninitializedCapacity:bound){buffer,count in
            count=Int(fel_roll_free_drivers(pointerView,offset,Int32(bound*46),Int32(bound),buffer.baseAddress))
        }.map{Int($0)}
    }
    func localOperator(_ lot:Lot,seed:Int,busy:Set<Int>,exclude:Int=0)->Int?{
        guard (1...Self.limit).contains(lot.workers) else{return nil}
        let shift=lot.deliveryStaff,ordinary=lot.workers-shift
        let span=Swift.max(1,ordinary)
        let start=(seed%span+span)%span
        for k in 0..<Swift.min(24,lot.workers){
            let offset=k<shift ? lot.workers-1-k:(start+k-shift)%span
            guard let worker=member(lot.id,index:offset,employed:true),worker.number != exclude,
                  (18..<66).contains(worker.years),worker.fitness>=30,!busy.contains(worker.number),
                  let card=card(worker.number),card.flags & 10 == 0,card.due==0 else{continue}
            return worker.number
        }
        return nil
    }
    mutating func payDriver(_ id:Int,net:Int,tax:Int,day:Int)->Bool{
        guard let actor=Int32(exactly:id),actor>0,let cents=Int32(exactly:net),cents>=0,
              let levy=Int32(exactly:tax),levy>=0,let date=Int32(exactly:day),date>=0 else{return false}
        return withTransaction(or:false){fel_roll_operator_payment($0,actor,cents,levy,date)==1}
    }
}
extension Traffic {
    var assignedPeople:Set<Int> {
        var used=Set(regional?.visiting.map(\.actor) ?? [])
        for m in departures ?? [] {
            if let id=m.driver?.passengerID {used.insert(id)}
            m.driver?.street?.reserve(in:&used)
        }
        for m in running {
            guard let d=m.driver else{continue}
            if let id=d.passengerID {used.insert(id)}
            d.street?.reserve(in:&used)
            if let id=d.operatorID ?? d.courierID {used.insert(id)}
        }
        return used
    }
}
extension City {
    mutating func syncShifts(){
        let workers=traffic.running.compactMap{move -> Int32? in
            guard let d=move.driver,let id=d.operatorID ?? d.courierID,
                  let actor=Int32(exactly:id),actor>0 else{return nil}
            return d.cab==nil ? actor:-actor
        }
        let active=people.withTransaction(or:town.ownerDrivers ?? 0){roll in
            workers.withUnsafeBufferPointer{Int(fel_roll_shifts(roll,$0.baseAddress,Int32($0.count)))}
        }
        town.ownerDrivers=active>0 ? active:nil
    }
}
