import Foundation
import simd
import FelicityContracts

extension PublicWorks {
    mutating func deposit(_ job:ServiceRun,in t:inout Town,people:inout Population,base:Int,target:Int?,book:inout WorksAudit,slots:[Int:Int]?=nil)->Bool {
        let provider=t.lots[base]
        if !provider.inService || provider.reliability<0.10 {return false}
        let efficiency=provider.efficiency
        var hub=provider.desk
        let roadToll=(job.route?.toll ?? 0)+(job.reverse?.toll ?? 0)
        let distance=(job.route?.metres ?? 0)+(job.reverse?.metres ?? 0)
        let cost=job.kind.flight ? (job.vehicle ?? .rescueRotor).serviceCost(job):distance/8+95+roadToll
        if let alarm=job.alarm {
            if job.truck==nil {t.suppress(job,share:1)}
            if t.environment.fires?.sites.first(where:{$0.id==alarm}).map({!$0.burning && !$0.failed})==true {book.protected+=1}
        }else if job.caseID>0 {
            guard let i=t.accidents?.firstIndex(where:{$0.id==job.caseID}) else{return false}
            if job.kind == .wrecker {t.accidents?[i].towed=true}
            if job.kind.handler == .paramedic {
                t.accidents?[i].medical=true;book.saved+=job.amount
                if job.person>0 {t.clinicalResponse(job.person,base:base,home:target,people:&people,defaultGain:18,expense:&book.expense,slots:slots)}
            }
        }else if let i=target {
            let l=t.lots[i]
            var v=l.desk
            // Capacity can change on the road, and older saves may have
            // several vehicles bound for the same last place.
            let amount=min(job.amount,provider.availableIntake(for:job.kind) ?? job.amount)
            switch job.kind.handler {
            case .fireEngine:v.fire=0;book.protected+=1
            case .paramedic:
                let n=min(amount,v.patients);v.patients-=n
                if v.patientID==job.person {v.patientID=0}
                if n>0,job.person>0 {t.clinicalResponse(job.person,base:base,home:i,people:&people,defaultGain:min(45,Int(23*efficiency)),expense:&book.expense,slots:slots)}
                book.saved+=n
            case .evacuate:
                let n=max(0,min(amount,l.residents-v.sheltered))
                v.sheltered+=n;hub.sheltered+=n
                t.market.alert?.evacuated+=n
            case .searchUnit:
                if l.damaged && t.market.autoResponse {
                    let charge=l.kind.build/5
                    // All crews draw on the same opening balance until close().
                    // The city receives its own road toll back on this run.
                    let committed=max(0,book.expense-book.income)
                    guard t.unlimited || charge+Int64(cost-roadToll)<=t.balance-committed else{return false}
                    book.expense+=charge
                    t.lots[i].damaged=false;t.lots[i].born=t.hour-1
                    t.market.alert?.rescued+=1;v.fire=0;book.protected+=1
                }
            case .deathcare:
                let n=min(amount,v.deaths)
                v.deaths-=n;hub.buried+=Int64(n);book.burials+=n
            case .patrolFlight:
                v.lastPatrol=t.hour
                v.crime*=job.vehicle == .patrolQuad ? 0.694:0.618
            case .beatCar:
                let n=min(amount,v.suspects,3)
                v.suspects-=n;hub.custody+=n;v.lastPatrol=t.hour
                v.crime*=0.36;book.arrests+=n
            case .detaineeVan,.reentry:
                let n=min(amount,v.custody)
                v.custody-=n;hub.custody+=n;book.transfers+=n
            case .mailRoute:
                let n=min(v.mail,amount);v.mail-=n
                hub.outbox+=n;v.lastMail=t.hour;book.letters+=n
                book.income+=Int64(n)*38
            case .postalPickup:
                let n=min(v.outbox,amount);v.outbox-=n
                hub.outbox+=n;v.lastTransfer=t.hour
            case .refuse:
                let collected=min(Int64(amount),v.refuse)
                v.refuse-=collected;hub.store+=collected
                v.lastCollection=t.hour;book.picked+=collected
            case .binTransfer:
                let n=min(Int64(amount),v.store);v.store-=n;hub.store+=n;v.lastTransfer=t.hour
            case .cashTransit:
                v.lastBank=t.hour;v.crime*=0.62
                let receipts=max(0,l.enterprise?.ledger.retail ?? 0)
                book.income+=receipts/130
            case .plazaVan:v.lastSupplied=t.hour
            default:break
            }
            t.lots[i].serviceRecord=v
        }else if job.kind == .gritter {deicer[job.road]=1}
        else if job.kind == .pavingCrew {t.wear[job.road]=max(0,t.wear[job.road,default:0]-0.61)}
        else{return false}
        hub.visits+=1;hub.staffTime+=Int(job.seconds)
        t.lots[base].serviceRecord=hub
        book.answered[job.kind,default:0]+=1
        book.returned+=1;book.responseSeconds+=Double(job.seconds)
        if job.kind.flight {book.sky+=1}
        book.expense+=Int64(cost);book.income+=Int64(roadToll)
        return true
    }
    private mutating func intake(_ t:inout Town,_ g:StreetGraph,results:[FleetResponse],moving:[Move],
                                 people:inout Population,book:inout WorksAudit) {
        if operations.isEmpty{return}
        let slots=Dictionary(uniqueKeysWithValues:t.lots.indices.map{(t.lots[$0].id,$0)})
        let normal=ServiceRoads(g,t)
        let emergency=ServiceRoads(g,t,rescue:true)
        var receipts=[Int:Bool](),vehicles=[Int:Float]()
        for event in results {receipts[event.job]=event.interrupted}
        for move in moving {
            if let job=move.driver?.taskID {vehicles[job]=clamp(move.distance/max(0.1,move.length),0,1)}
        }
        var remaining=[ServiceRun]();remaining.reserveCapacity(operations.count/5)
        for var operation in operations {
            guard let base=slots[operation.provider],operation.destination==0 || slots[operation.destination] != nil else{
                book.abandoned+=1;continue
            }
            if operation.truck != nil {
                if let interrupted=receipts[operation.id] {
                    operation.failed=interrupted;operation.completed = !interrupted
                }else if let progress=vehicles[operation.id] {operation.progress=progress}
                else{operation.failed=true}
            }else{
                let condition=operation.kind.user == .rescue ? emergency:normal
                let fuel:UInt32=operation.kind.user == .rescue ? 0:UInt32(operation.kind.duty.regulatedClass?.bit(operation.vehicle?.power ?? .batteryDrive) ?? 0)
                if !operation.kind.flight && (operation.route?.open(condition.flows,fuel:fuel) != true || operation.reverse?.open(condition.flows,fuel:fuel) != true) {
                    operation.failed=true
                }
                let elapsed=Float(t.hour-operation.start)*3600
                operation.progress=clamp(elapsed/max(1,operation.seconds),0,1)
                operation.completed=elapsed>=operation.seconds
            }
            if operation.failed {book.abandoned+=1}
            else if operation.completed {
                if !deposit(operation,in:&t,people:&people,base:base,target:slots[operation.destination],book:&book,slots:slots){book.abandoned+=1}
                else{serviceCount+=1}
            }else{remaining.append(operation)}
        }
        operations=remaining
    }
    func balance(_ lots:[Lot])->Int64 {
        lots.reduce(Int64.zero){sum,l in
            guard let record=l.serviceRecord else{return sum}
            return sum+record.refuse+record.store
        }
    }
    private mutating func processing(_ t:inout Town,book:inout WorksAudit) {
        var reserve:[Int]=[]
        let postHub=t.lots.contains{$0.kind == .postHub && $0.inService}
        let media=t.market.alert != nil
        for i in t.lots.indices {
            let l=t.lots[i]
            if l.isBuffer && l.active {reserve.append(i)}
            guard let record=l.serviceRecord else{continue}
            var v=record
            if !media {v.sheltered=0}
            if l.inService {
                if l.kind == .prison && v.custody>0 && (t.hour+l.id)%168==0 {
                    let n=max(1,v.custody/16);v.custody-=n;v.released+=n
                }
                if l.kind == .postHub || (!postHub && l.kind == .post) {
                    let speed=l.kind == .postHub ? 6500:230
                    let n=min(v.outbox,speed*l.level)
                    v.outbox-=n;v.sorted+=n
                }
                if l.kind == .garbage && l.reliability>0.2 {
                    let facility=l.engineer.waste
                    let kg=Double(420+l.level*360+300*l.civic.buffer)*Double(l.efficiency)
                    let limit=Int64(kg*1000*Double(l.reliability))
                    let cap=min(v.store,limit)
                    let sort=l.civic.upgrades.contains(.refuseSorter) ? Int64(9):0
                    var reused:Int64=0,burned:Int64=0,closed:Int64=0
                    switch facility {
                    case .collectionDepot:reused=cap*(31+sort)/100;closed=cap-reused
                    case .transferStation:break
                    case .landfill:
                        let capacity=Int64(55_000_000_000)*(1+Int64(l.civic.buffer+l.level))
                        closed=min(cap,max(0,capacity-v.buried));v.buried+=closed
                        book.capacity+=capacity-v.buried
                    case .sorting:reused=cap*(58+sort)/100;closed=cap-reused
                    case .recovery:reused=cap*(76+sort)/100;burned=cap-reused
                    case .incinerator:burned=cap*86/100;closed=cap-burned
                    }
                    book.recycled+=reused;book.fuel+=burned;book.disposed+=closed
                    v.store-=reused+burned+closed
                }
            }
            if v != record {t.lots[i].serviceRecord=v}
        }
        salvage+=book.recycled;combustible+=book.fuel
        // Clean streams leave the municipal mass balance only once. The remaining
        // grams carry over to form full industrial lots on the next settlement.
        let parcel:Int64=85_000
        for i in reserve where salvage>=parcel {
            guard [.metal,.plastic,.paper,.textiles,.lumber,.minerals,.stone].contains(t.lots[i].product) else{continue}
            let p=t.lots[i].product
            let room=max(0,t.exchange.customs.protectedStock*2-(t.lots[i].stock[p] ?? 0))
            let n=min(room,Int(salvage/parcel))
            if n<1 {continue}
            t.lots[i].changeUnsettledStock(p,by:n);t.lots[i].inventory+=n
            t.exchange.recovered=(t.exchange.recovered ?? 0)+n
            salvage-=Int64(n)*parcel
        }
        // Regional recyclers buy the excess once the storage silos are full.
        let maxSalvage:Int64=2_000_000_000
        if salvage>maxSalvage {
            book.income+=(salvage-maxSalvage)/42
            salvage=maxSalvage
        }
        if combustible>2_500_000_000 {
            let burned=combustible-2_500_000_000
            ash+=burned/6;combustible-=burned;book.expense+=burned/114
        }
        t.environment.recycled+=Double(book.recycled)*0.001
        book.closing=balance(t.lots)
        book.stock=t.lots.reduce(0){$0+($1.serviceRecord?.store ?? 0)}
        t.environment.waste=Double(book.closing)*0.001
    }
    mutating func process(_ town:inout Town,network g:StreetGraph,people:inout Population,
                       vehicles:[Move],receipts:[FleetResponse])throws->WorksAudit {
        var book=WorksAudit()
        book.opening=balance(town.lots)
        for road in deicer.keys.sorted(){
            let v=deicer[road,default:0]-0.053
            deicer[road]=v>0 ? v:nil
        }
        intake(&town,g,results:receipts,moving:vehicles,people:&people,book:&book)
        regionalResponse(&town,graph:g,people:&people,book:&book)
        let backlog=demands(&town,g,book:&book)
        book.waiting=backlog.count
        if enabled && !backlog.isEmpty {
            var staging=ResponsePool(town,g,active:operations)
            let priorities=backlog.enumerated().sorted{a,b in
                let x=a.element.task.priority*80+a.element.urgency,y=b.element.task.priority*80+b.element.urgency
                return x==y ? a.offset<b.offset:x>y
            }
            for (_,call) in priorities {
                let allowance=shifts[call.task] ?? 100
                if operations.count==Self.limit || allowance<=0 ||
                    (allowance<100 && hashF(call.road*713+call.place*1927+town.hour*111)*100>=Float(allowance)) {
                    book.declined+=1;continue
                }
                if let assignment=staging.dispatch(call,lots:town.lots,number:next) {
                    operations.append(assignment);next+=1;book.dispatched+=1
                }else {book.missing[call.task,default:0]+=1;book.declined+=1}
            }
        }
        processing(&town,book:&book)
        book.active=operations.count
        guard book.residual==0 else{throw Violation("refuseAudit")}
        statistics=book
        return book
    }
}
