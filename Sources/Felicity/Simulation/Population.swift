import Foundation
import FelicityContracts
import CivicCore

/// Immutable readers may retain a simulation snapshot during encoding and inspection.
/// One mutable owner enters the C++ job graph. Its dispatch group joins before return.
struct Population:RandomAccessCollection,MutableCollection,ExpressibleByArrayLiteral,Sendable,Equatable {
    typealias Index=Int
    typealias Element=Resident
    static let limit=Int(FEL_POPULATION_LIMIT)
    static let accountsPerPage=Archive.maximumPart/Int(fel_roll_card_size())
    static let studiesPerPage=Archive.maximumPart/MemoryLayout<FelStudy>.stride
    static let wirePerPage=Archive.maximumPart/MemoryLayout<Resident>.stride
    private final class Storage:@unchecked Sendable {
        let ref:OpaquePointer
        init() {ref=fel_roll_create()!}
        init?(copying other:Storage) {
            guard let copy=fel_roll_copy(other.ref) else{return nil}
            ref=copy
        }
        deinit {fel_roll_destroy(ref)}
    }
    // Derived caches are local to a snapshot. Neither this revision nor the
    // native indexes are part of the resident's persistent account.
    private(set) var locationRevision:UInt64=0
    private var store=Storage()
    private var ref:OpaquePointer {store.ref}
    var pointerView:OpaquePointer{ref}
    init(){}
    init(arrayLiteral values:Resident...) {
        if !values.isEmpty {precondition(values.withUnsafeBytes{fel_roll_write(ref,0,Int32(values.count),$0.baseAddress)==1})}
    }
    var startIndex:Int{0}
    var endIndex:Int{Int(fel_roll_count(ref))}
    var count:Int{endIndex}
    var residentBytes:Int{Int(fel_roll_bytes(ref))}
    var visits:Int{Int(fel_roll_visit_count(ref))}
    static func pages(_ rows:Int,per capacity:Int)->Int {(rows+capacity-1)/capacity}
    var accountPages:Int{Self.pages(count,per:Self.accountsPerPage)}
    var studyPages:Int {
        fel_roll_studying(ref)==0 ? 0:Self.pages(count,per:Self.studiesPerPage)
    }
    func study(_ actor:Int)->FelStudy? {
        guard fel_roll_studying(ref)>0,let i=find(actor) else{return nil}
        var entry=FelStudy()
        guard fel_roll_studies(ref,Int32(i),1,&entry,0)==1,
              entry.program>0 || entry.award>0 || entry.history>0 else{return nil}
        return entry
    }
    func classmate(in degree:UniversityDegree,sites:[Int32],after actor:Int,direction:Int32)->Int? {
        guard !sites.isEmpty,let previous=Int32(exactly:actor) else{return nil}
        let result=sites.withUnsafeBufferPointer {
            fel_roll_classmate(ref,Int32(degree.rawValue),$0.baseAddress,Int32($0.count),previous,direction)
        }
        return result>0 ? Int(result):nil
    }
    func studyPage(_ page:Int)->Data {
        let first=page*Self.studiesPerPage,n=Swift.min(Self.studiesPerPage,count-first)
        var data=Data(count:n*MemoryLayout<FelStudy>.stride)
        let ok=data.withUnsafeMutableBytes{fel_roll_studies(ref,Int32(first),Int32(n),$0.baseAddress,0)}
        precondition(ok==1)
        return data
    }
    mutating func loadStudies(_ part:Archive.Part)throws {
        guard (0..<Self.pages(Self.limit,per:Self.studiesPerPage)).contains(part.index) else{throw Violation("badFile")}
        let first=part.index*Self.studiesPerPage,n=Swift.min(Self.studiesPerPage,count-first)
        guard n>0,n*MemoryLayout<FelStudy>.stride==part.payload.count else{throw Violation("badFile")}
        guard prepareMutation() else{throw Violation("capacity")}
        let ok=part.payload.withUnsafeBytes{raw in
            fel_roll_studies(ref,Int32(first),Int32(n),UnsafeMutableRawPointer(mutating:raw.baseAddress!),1)
        }
        guard ok==1 else{throw Violation("badFile")}
    }
    // Never continue a failed copy-on-write against a shared save snapshot.
    mutating func prepareMutation()->Bool {
        if isKnownUniquelyReferenced(&store){return true}
        guard let copy=Storage(copying:store) else{return false}
        store=copy
        return true
    }
    subscript(row:Int)->Resident {
        get {
            var p=Resident.zero
            let ok=withUnsafeMutableBytes(of:&p){fel_roll_read(ref,Int32(row),1,$0.baseAddress)}
            precondition(ok==1)
            return p
        }
        set{
            precondition(prepareMutation(), "Failed to isolate resident register")
            locationRevision &+= 1
            var p=newValue
            let ok=withUnsafeBytes(of:&p){fel_roll_write(ref,Int32(row),1,$0.baseAddress)}
            precondition(ok==1)
        }
    }
    func find(_ id:Int)->Int? {
        guard let id=Int32(exactly:id) else{return nil}
        let i=fel_roll_pos(ref,id)
        return i<0 ? nil:Int(i)
    }
    func member(_ lot:Int,index:Int=0,employed:Bool=false)->Resident? {
        guard let lot=Int32(exactly:lot),let index=Int32(exactly:index),index>=0 else{return nil}
        let i=fel_roll_member(ref,lot,index,employed ? 1:0)
        return i<0 ? nil:self[Int(i)]
    }
    func card(_ id:Int)->FelCard? {
        guard let i=find(id) else{return nil}
        var a=FelCard()
        return fel_roll_card(ref,Int32(i),&a)==1 ? a:nil
    }
    func events(_ id:Int)->[(type:Int,day:Int,value:Int)] {
        guard var a=card(id),a.historyHead>0 else{return []}
        let n=Int(a.historyHead)
        return withUnsafeBytes(of:&a.events){bytes in
            (Swift.max(0,n-8)..<n).reversed().map {k in
                let v=Int(bytes.load(fromByteOffset:(k%8)*4,as:UInt32.self))
                return ((v>>20)&31,v&0xfffff,(v>>25)&127)
            }
        }
    }
    func plannedVisits()->[FelVisit] {
        let n=visits
        if n==0{return []}
        return [FelVisit](unsafeUninitializedCapacity:n){out,initialized in
            initialized=fel_roll_trips(ref,0,Int32(n),out.baseAddress)==1 ? n:0
        }
    }
    mutating func collect(_ notice:PenaltyNotice,day:Int)->Int64 {
        guard let actor=Int32(exactly:notice.actor),actor>0,let day=Int32(exactly:day),day>=0 else{return 0}
        guard prepareMutation() else{return 0}
        return Int64(fel_roll_penalty(ref,actor,notice.kind.fine,day,Int32(notice.kind.rawValue)))
    }
    // IDs are sparse. Clamping a corrupt ID to Int32.max would debit a
    // different, legitimate person. Check amounts before copying the roll.
    @discardableResult mutating func charge(_ id:Int,cents:Int64,on day:Int)->Int64 {
        guard let actor=Int32(exactly:id),actor>0,let day=Int32(exactly:day),day>=0,
              (0...Int64(Int32.max)).contains(cents),let row=find(id),let entry=card(id) else{return 0}
        let paid=Swift.min(cents,self[row].savings-Int64(Int32.min),Int64(Int32.max)-Int64(entry.travel))
        guard paid>0 || cents==0 else{return 0}
        guard prepareMutation() else{return 0}
        return fel_roll_charge(ref,actor,Int32(paid),day)==1 ? paid:0
    }
    mutating func payOrder(buyer:Int,courier:Int,total:Int64,wage:Int64,on day:Int,meal:Bool)->Bool {
        guard let buyer=Int32(exactly:buyer),buyer>0,let courier=Int32(exactly:courier),courier>=0,
              let price=Int32(exactly:total),price>0,let income=Int32(exactly:wage),(0...price).contains(income),
              let day=Int32(exactly:day),day>=0 else{return false}
        guard prepareMutation() else{return false}
        return fel_roll_delivery(ref,buyer,courier,price,income,day,meal ? 1:0)==1
    }
    mutating func arrive(_ id:Int,at site:Int,day:Int,status:Int=0,fare:Int=0) {
        guard let actor=Int32(exactly:id),actor>0,let site=Int32(exactly:site),site>=0,
              let day=Int32(exactly:day),day>=0,let fare=Int32(exactly:fare),fare>=0,
              status==0 || status==2 || status==4 else{return}
        guard prepareMutation() else{return}
        if fel_roll_arrival(ref,actor,site,Int32(status),day,fare)==1 {locationRevision &+= 1}
    }
    mutating func step(_ tally:inout FelCycle,_ places:inout [FelPlace])->Bool {
        var faculties=[FelFaculty]()
        return step(&tally,&places,&faculties)
    }
    mutating func step(_ tally:inout FelCycle,_ places:inout [FelPlace],_ faculties:inout [FelFaculty])->Bool {
        guard prepareMutation() else{return false}
        locationRevision &+= 1
        return places.withUnsafeMutableBufferPointer{sites in
            faculties.withUnsafeMutableBufferPointer{courses in
                fel_roll_step_academic(ref,&tally,sites.baseAddress,Int32(sites.count),courses.baseAddress,Int32(courses.count))==1
            }
        }
    }
    mutating func withTransaction<T>(or failure:T,_ task:(OpaquePointer)->T)->T {
        guard prepareMutation() else{return failure}
        locationRevision &+= 1
        return task(store.ref)
    }
    func audit(serial:Int)->Bool{
        guard let value=Int32(exactly:serial) else{return false}
        return fel_roll_audit(ref,value,0)==1
    }
    static func ==(a:Self,b:Self)->Bool {
        if a.store===b.store{return true}
        guard a.count==b.count,a.studyPages==b.studyPages else{return false}
        for page in 0..<a.studyPages where a.studyPage(page) != b.studyPage(page) {return false}
        for page in 0..<Self.pages(a.count,per:wirePerPage) where a.encode(page) != b.encode(page) {return false}
        for page in 0..<a.accountPages where a.encode(page,history:true) != b.encode(page,history:true) {return false}
        return true
    }
    func encode(_ page:Int,history:Bool=false)->Data {
        let stride=history ? Int(fel_roll_card_size()):MemoryLayout<Resident>.stride
        let capacity=history ? Self.accountsPerPage:Self.wirePerPage
        let start=page*capacity,n=Swift.min(capacity,count-start)
        var payload=Data(count:n*stride)
        let check=payload.withUnsafeMutableBytes{b in
            history ? fel_roll_cards(ref,Int32(start),Int32(n),b.baseAddress,0)
                  : fel_roll_read(ref,Int32(start),Int32(n),b.baseAddress)
        }
        precondition(check==1)
        return payload
    }
    mutating func load(_ part:Archive.Part)throws {
        let history=part.tag=="PHIS"
        guard history || part.tag=="CITZ" else{throw Violation("badFile")}
        let stride=history ? Int(fel_roll_card_size()):MemoryLayout<Resident>.stride
        let capacity=history ? Self.accountsPerPage:Self.wirePerPage
        guard (0..<Self.pages(Self.limit,per:capacity)).contains(part.index) else{throw Violation("badFile")}
        let row=part.index*capacity,n=part.payload.count/stride
        guard n>0,n<=capacity,n*stride==part.payload.count,row>=0,row+n<=Self.limit,
              history ? row+n<=count && n==Swift.min(capacity,count-row):row==count else{throw Violation("badFile")}
        guard prepareMutation() else{throw Violation("capacity")}
        let ok=part.payload.withUnsafeBytes{b in
            history ? fel_roll_cards(ref,Int32(row),Int32(n),UnsafeMutableRawPointer(mutating:b.baseAddress!),1)
                  : fel_roll_write(ref,Int32(row),Int32(n),b.baseAddress)
        }
        if ok != 1 {throw Violation("badFile")}
    }
}

struct Accounts:Codable,Equatable,Sendable {
    var updated=0,unhoused=0,trips=0,deferred=0,placements=0
    var opening:Int64=0,closing:Int64=0,capital:Int64=0
    var income:Int64=0,benefits:Int64=0,pensions:Int64=0,tax:Int64=0
    var leases:Int64=0,energy:Int64=0,shopping:Int64=0
    var premiums:Int64?,tuition:Int64?,campusAid:Int64?,dividends:Int64?
    var digest:UInt64=0
    var residual:Int64{
        let study = (campusAid ?? 0) - (tuition ?? 0)
        let receipts=income+pensions+benefits+(dividends ?? 0)
        return closing-opening-(receipts-tax-leases-energy-shopping+capital-(premiums ?? 0)+study)
    }
    init(){}
    init(_ b:FelCycle) {
        updated=Int(b.updated);unhoused=Int(b.withoutLease);trips=Int(b.totalTrips);deferred=Int(b.deferred);placements=Int(b.assignments)
        opening=b.before;closing=b.after;capital=b.migrantBalance
        income=b.income;benefits=b.benefits;pensions=b.pensions;tax=b.taxes;leases=b.rent;energy=b.energy;shopping=b.shopping
        dividends=b.dividends==0 ? nil:b.dividends
        premiums=b.healthPremium==0 ? nil:b.healthPremium
        tuition=b.tuition==0 ? nil:b.tuition
        campusAid=b.campusAid==0 ? nil:b.campusAid
        digest=b.digest
    }
}
extension Population {
    func taken(_ slot:Int)->Bool {fel_roll_taken(pointerView,Int64(slot)) != 0}
    func cars(at building:Int)->Int {
        guard let building=Int32(exactly:building) else{return 0}
        return Int(fel_roll_filled(pointerView,building))
    }
    @discardableResult mutating func reserveForDriver(_ actor:Int,key:Int)->Bool{
        guard let actor=Int32(exactly:actor),actor>0 else{return false}
        guard prepareMutation() else{return false}
        return fel_roll_hold_bay(pointerView,actor,Int64(key))==1
    }
    mutating func restoreIndexes(_ lots:[Lot],teams:[ScreeningTeam]=[])->Bool {
        guard !isEmpty else{return true}
        guard prepareMutation() else{return false}
        var data=lots.map{lot->FelPlace in
            var v=FelPlace()
            v.id=Int32(clamping:lot.id)
            v.spaces=Int32(clamping:lot.spaces)
            v.x=lot.center.x;v.z=lot.center.y
            v.zone=Int32(RegionalGrid.page(lot.center))
            v.target=Int32(clamping:lot.residents)
            v.staff=Int32(clamping:lot.workers)
            return v
        }
        for team in teams {
            var p=FelPlace();p.id=Int32(team.id);p.staff=Int32(team.posts)
            data.append(p)
        }
        return data.withUnsafeBufferPointer{fel_roll_restore_indexes(ref,$0.baseAddress,Int32($0.count))==1}
    }
    var validReservations:Bool {fel_roll_parking_audit(pointerView)==1}
}
extension Population {
    @discardableResult mutating func treat(_ actor:Int,change:Int,on day:Int)->Bool {
        guard let actor=Int32(exactly:actor),actor>0,(-100...100).contains(change),
              let day=Int32(exactly:day),day>=0 else{return false}
        guard prepareMutation() else{return false}
        return fel_roll_medical(pointerView,actor,Int32(change),day)==1
    }
}
