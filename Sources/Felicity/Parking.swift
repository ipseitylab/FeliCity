import Foundation
import simd

enum ParkingFacility:String,CaseIterable,Codable,Sendable {
    case surfaceLot,underground,parkingDeck
}
struct ParkingModule:Codable,Equatable,Sendable {
    var type:ParkingFacility = .parkingDeck
    var fee=120
    var reservedResidents=false
    var accessible=1
}
extension Lot {
    var spaces:Int {
        guard inService else{return 0}
        if edition != nil && (kind.uniqueInstitution || kind == .prosecutorOffice) {return drivePlan.civicSpaces}
        return min(512,designSpaces+(campus?.parking ?? 0))
    }
    private var designSpaces:Int {
        if !active || precinct == .plaza {return 0}
        if kind == .garage {
            let module=parking ?? ParkingModule()
            switch module.type {
            case .surfaceLot:return 12
            case .underground:return (level+1)*18
            case .parkingDeck:return (level+3)*12
            }
        }
        // Parking supply scales with actual units, including user-directed density.
        // Apartment stalls are below grade. Reserve space for ramps and cores.
        if let estate=compound {return min(512,max(estate.buildings*2,(housing+1)/3+jobs/7))}
        switch kind {
        case .cottage:return 2
        case .eco:return min(32,max(2,housing/6))
        case .rowhouse:return min(30,max(3,housing/3))
        case .tower,.apartment,.mixed:return min(176,max(6,(housing+1)/3+jobs/7))
        case .affordable:return min(116,max(6,housing/5))
        case .finance,.corporate,.office,.tech:return min(152,max(8,jobs/4))
        case .station,.airport,.stadium:return 42+level*8
        case .retail,.organic,.leisure,.department,.hotel:return min(96,max(6,jobs/3))
        default:return jobs>0 ? min(42,max(3,jobs/6)):0
        }
    }
}
struct ParkingBank:Sendable {
    let base:Int
    let road:Int
    let at:Int
    let lot:Int
    let p:V3
    let axis:V2
    let count:Int
    let cents:Int
    let restricted:Bool
    let garage:Bool
    let type:ParkingFacility?
    let accessible:Int
    var drive:PropertyDrive?
    var kerb:KerbReference?
    var center:V2 {p.plane}

    func book(_ ordinal:Int,to:Int,privateAccess:Bool)->SpaceBooking{
        if let drive {
            let spot=drive.berth(ordinal)
            return SpaceBooking(key:base+ordinal,lot:to,road:road,position:spot.position,facing:spot.heading,
                                price:privateAccess ? 0:cents,garage:lot,point:at,hide:!drive.layout.visibleParking,crossFall:drive.layout.crossFall)
        }
        return SpaceBooking(key:base+ordinal,lot:to,road:road,position:p,facing:axis,price:privateAccess ? 0:cents,
                            garage:lot,point:at,hide:garage,grade:kerb?.grade)
    }
}
struct ParkingIndex:Sendable {
    var sites=[ParkingBank]()
    var grid=[Int:[Int]]()
    var total=0
    var byLot=[Int:Int]()
    var allKeys=Set<Int>()
    static let reach:Float=80
    static func bin(_ point:V2)->Int {Int(floor(point.x/reach))+Int(floor(point.y/reach))*4096}
    init(){}
    mutating func append(_ site:ParkingBank){
        if site.lot>0 {byLot[site.lot]=sites.count}
        grid[Self.bin(site.center),default:[]].append(sites.count)
        sites.append(site);total+=site.count;allKeys.insert(site.base)
    }
    init(curbs graph:StreetGraph, plan:Plan, network:Network) {
        for road in plan.roads {
            guard let first=graph.first[road.id] else{continue}
            KerbLot.visit(road,network,base:first){append($0.bank)}
        }
    }
    func driveway(_ key:Int?)->PropertyDrive? {
        guard let key,key>0,let j=byLot[key>>12],key&4095<sites[j].count else{return nil}
        return sites[j].drive
    }
    init(graph:StreetGraph,town:Town,land:Land?=nil){
        if !graph.curbs.sites.isEmpty {
            let exclusions=KerbExclusions(town)
            for site in graph.curbs.sites where exclusions.permits(site) {append(site)}
        }
        for lot in town.lots where lot.spaces>0 && lot.born+3<=town.hour {
            guard let i=graph.address(lot),let style=graph.styles[lot.road],style.kind != .freeway && style.kind != .rail else{continue}
            let module=lot.kind == .garage ? (lot.parking ?? ParkingModule(fee:town.parkingPrice)):nil
            guard let drive=PropertyDrive(lot,along:graph,land:land) else{continue}
            let p=drive.base,axis=drive.axis
            let restricted=module?.reservedResidents ?? (lot.housing>0 && lot.kind != .mixed)
            let held=min(lot.spaces,max(0,module?.accessible ?? 0))
            append(ParkingBank(base:lot.id<<12,road:lot.road,at:i,lot:lot.id,p:p,axis:axis,count:lot.spaces,
                               cents:module?.fee ?? 0,restricted:restricted,garage:true,type:module?.type,accessible:held,drive:drive))
        }
    }
    /// Find actual off-street facilities and kerb spaces without scanning the city.
    /// High occupancy increases the circling penalty. Private spaces stay with the address.
    func choices(near target:Lot,graph g:StreetGraph,occupied:Set<Int>,capacity:[Int:Int],
                 fee:Int,radius:Float,walkingSpeed:Float=1.4,disabled:Bool=false,budget:Int64=Int64.max,
                 maxResults:Int=8,owners:Population?=nil)->[SpaceBooking] {
        let bin=Self.bin(target.center),n=min(8,max(1,Int(ceil(radius/Self.reach))))
        guard let component=g.component[target.road] else{return []}
        var choices=[(cost:Float,booking:SpaceBooking)]()
        for y in -n...n {for x in -n...n {
            guard let items=grid[bin+y*4096+x] else{continue}
            for j in items {
                let site=sites[j],direct=target.id==site.lot
                guard g.component[site.road]==component,(!site.restricted || direct) else{continue}
                let meters=distance(site.center,target.center)
                if !direct && meters>radius {continue}
                let first=disabled ? 0:site.accessible
                guard first<site.count else{continue}
                let count=max(capacity[site.base,default:0],site.lot>0 ? owners?.cars(at:site.lot) ?? 0:0)
                if count>=site.count {continue}
                guard let index=(first..<site.count).first(where:{!occupied.contains(site.base+$0) && owners?.taken(site.base+$0) != true}) else{continue}
                var booking=site.book(index,to:target.id,privateAccess:direct && site.type==nil)
                if site.lot==0 {booking.price=fee}
                if Int64(booking.price)>max(0,budget) {continue}
                let load=Float(count)/Float(site.count)
                let search=load*load*24+max(0,meters-50)*0.22
                let price=Float(booking.price)*3600/2250
                let walking=meters/max(0.7,walkingSpeed)
                let score=walking+price+search+(direct ? 0:7)
                if choices.count<maxResults || score<choices.last!.cost {
                    let at=choices.firstIndex{$0.cost>score || ($0.cost==score && $0.booking.key>booking.key)} ?? choices.count
                    choices.insert((score,booking),at:at)
                    if choices.count>maxResults {choices.removeLast()}
                }
            }
        }}
        return choices.map{$0.booking}
    }
}
struct GarageLedger:Codable,Sendable,Equatable {
    var owners=[Int:Int]()     // citizen -> occupied bay
    var charging=[Int:Int64]() // debits posted to the individual on the next accounting pass
    // The toll portion of each combined debit. Older bills lack this split.
    var tolls:[Int:Int64]?
    var tickets=0
    var earned:Int64=0
    var missed=0
    var searchMeters:Float=0
    var returned=0
    mutating func bill(_ id:Int,cents:Int64,toll:Bool)->Bool {
        guard (1...Int(Int32.max)).contains(id),(0...Int64(Int32.max)).contains(cents) else{return false}
        if cents==0 {return true}
        let previous=charging[id]
        guard previous != nil || charging.count<Traffic.maxBays,
              (previous ?? 0)<=Int64(Int32.max)-cents else{return false}
        charging[id]=(previous ?? 0)+cents
        if toll {
            if tolls==nil {tolls=[:]}
            tolls?[id,default:0]+=cents
        }
        return true
    }
}
struct BayInventory:Sendable {
    var busy=Set<Int>()
    var occupied=[Int:Int]()
    init(_ traffic:Traffic) {
        for key in traffic.parked.keys {reserve(key)}
        for move in traffic.departures ?? [] {if let b=move.driver?.parking {reserve(b.key)}}
        for m in traffic.running {
            if let b=m.driver?.parking {reserve(b.key)}
        }
    }
    static func base(_ key:Int)->Int {key<0 ? key:(key>>12)<<12}
    mutating func reserve(_ key:Int){
        if busy.insert(key).inserted {occupied[Self.base(key),default:0]+=1}
    }
    mutating func release(_ key:Int){
        if busy.remove(key) != nil {occupied[Self.base(key),default:0]-=1}
    }
}
extension Journey {
    mutating func prepend(_ point:V3,road:Int) {
        guard points.count>1 else{return}
        let first=points[0],delta=distance(point,first)
        if delta<0.1 {return}
        let old=self,axis=unit((points[1]-first).plane)
        let r=min(5.8,delta*0.42)
        let aim=unit(first.plane-point.plane)
        let p=point.plane,q=first.plane
        let outer=p+unit(aim+axis*0.08)*r,inner=q-axis*r
        var path=[V3](),length:Float=0
        for i in 0...10 {
            let t=Float(i)/10
            let v=xyz(Alignment.cubic(p,outer,inner,q,t),mixF(point.y,first.y,smooth(t)))
            if let prev=path.last {length+=distance(prev,v)}
            path.append(v)
        }
        self=Journey(points:path,roads:[road],seconds:length/2.5,segments:Array(repeating:road,count:path.count),
                     guide:old.guide.map{Itinerary(user:$0.user,distance:length)})
        join(old)
    }
    mutating func parkAt(_ reservation:SpaceBooking) {
        guard let last=points.last else{return}
        let delta=distance(last,reservation.position)
        guard delta>0.12 else{return}
        let begin=points.count>1 ? unit((last-points[points.count-2]).plane):reservation.facing
        let end=reservation.facing
        let p=last.plane,q=reservation.position.plane
        let reach=min(delta*0.33,3.8)
        var meters:Float=0
        for i in 1...9 {
            let t=Float(i)/9
            let u=Alignment.cubic(p,p+begin*reach,q-end*reach,q,t)
            let next=xyz(u,mixF(last.y,reservation.position.y,smooth(t)))
            meters+=distance(points.last!,next);points.append(next)
            segments.append(reservation.road)
        }
        seconds+=meters/2.4
        guide?.distance+=meters
    }
}
extension Traffic {
    var garages:GarageLedger {parkingLedger ?? GarageLedger()}
    mutating func vacate(_ key:Int) {
        releaseObstruction(key)
        guard let owner=parked.removeValue(forKey:key)?.owner else{return}
        if parkingLedger?.owners[owner]==key {parkingLedger?.owners.removeValue(forKey:owner)}
        if transfers==nil {transfers=[]}
        transfers?.append(TripResolution(actor:owner,destination:0,interrupted:true,releaseBay:true))
        parkingLedger?.missed+=1
    }
    mutating func dropInvalidBays(_ index:ParkingIndex,town:Town,graph:StreetGraph?=nil) {
        recheckKerbs(index)
        var removed=[Int]()
        for (key,car) in parked where car.owner != nil {
            if key<0 {
                if car.unmarked==true {
                    if let graph,graph.layBy(key)==nil {removed.append(key)}
                }
                continue
            }
            guard let drive=index.driveway(key),let k=index.byLot[drive.site] else{removed.append(key);continue}
            let berth=drive.berth(key&4095)
            let pose=V4(berth.position,berth.heading.x)
            if pose==car.pose && car.road==drive.road && car.address==index.sites[k].at &&
                car.hidden == !drive.layout.visibleParking && car.attitude.x==berth.heading.y && car.attitude.w==drive.layout.crossFall {continue}
            var resited=car
            resited.pose=pose;resited.attitude.x=berth.heading.y;resited.attitude.w=drive.layout.crossFall
            resited.road=drive.road;resited.address=index.sites[k].at
            resited.hidden = !drive.layout.visibleParking
            parked[key]=resited
        }
        for key in removed {vacate(key)}
    }
    func canExitDriveway(from p:V3,at entry:V3)->Bool {
        let lane=entry-p,d=length(lane)
        guard d>0.05 else{return true}
        let time=clamp(d/3.6,1.1,4)
        for vehicle in running where vehicle.travelsOnRoad && vehicle.kind != 4 {
            let at=vehicle.position
            if abs(at.y-entry.y)>3 || distance_squared(at,entry)>10000 {continue}
            let forward=vehicle.dir
            let along=dot((entry-at).plane,forward)
            let half=vehicle.dimensions.x*0.5
            if abs(cross2((entry-at).plane,forward))<2.85 && along > -half-4 &&
                along<half+4+vehicle.rate*(time+0.75){return false}
            let t=clamp(dot(at-p,lane)/(d*d),0,1)
            if distance_squared(at,p+t*lane)<pow(half+3.25,2) {return false}
        }
        return true
    }
    /// Reserve a space before releasing the current one. If all fail, preserve the car
    /// and let the person choose a non-driving mode. No spawn is dropped at the kerb.
    mutating func commute(_ person:Resident,origin:Lot,destination:Lot,town:Town,streets g:StreetGraph,
                          index:ParkingIndex,bookings:inout BayInventory,seed:Float=0,owners:Population?=nil,
                          purpose:Int=0,queues:QueueSurvey?=nil)->Bool {
        let identity=person.number
        guard parked.count+running.count<Self.maxBays || parkingLedger?.owners[identity] != nil else{return false}
        let key=owners?.card(identity)?.parked
        if owners != nil && (key==nil || key==0) {return false}
        let old=parkingLedger?.owners[identity]
        let prior=old.flatMap{parked[$0]}
        let fromKey=old ?? key.map(Int.init)
        let selected=prior?.model ?? VehicleModel.owner(identity)
        let permission=g.policies(town)
        var source=g.address(origin)
        var start=prior?.pose.xyz3
        if let prior {
            let meters=simd_distance(origin.center,prior.pose.xyz3.plane)
            if meters>Float(preferences.parkSearch)+65 {return false}
            if let k=prior.address,g.nodes.indices.contains(k),g.nodes[k].road==prior.road {source=k}
            else {source=g.closest(prior.pose.xyz3.plane,limit:40)}
        } else if let key,key>0,let j=index.byLot[Int(key>>12)] {
            let sourceGarage=index.sites[j]
            guard distance(sourceGarage.center,origin.center)<Float(preferences.parkSearch)+65 else{return false}
            source=sourceGarage.at
            start=sourceGarage.book(Int(key&4095),to:origin.id,privateAccess:true).position
        } else if key != nil || origin.id != person.home && seed==0 {return false}
        guard let a=source,let b=g.address(destination) else{return false}
        var choices=index.choices(near:destination,graph:g,occupied:bookings.busy,capacity:bookings.occupied,
                                 fee:town.parkingPrice,radius:Float(preferences.parkSearch),
                                 disabled:person.fitness<35,budget:person.savings,owners:owners)
        let habits=RoadHabits(person.degree,neighbours:origin.settlement?.schooling?.attainment)
        if owners != nil,let ticket=detourParking(person,origin,destination,habits,g,town,index,bookings,selected,first:choices.first) {
            choices.insert(ticket,at:0)
        }
        let closed=Set(town.incidents.keys).union(town.lift.filter{$0.value}.keys)
        for space in choices.prefix(4) {
            let target=space.point ?? b
            guard a != target else{continue}
            var profile=TravelProfile(user:selected.roadMode ?? .privateCar,stock:selected,driverID:identity)
            guard permission.restrict(&profile,mode:.household,power:selected.power) else{return false}
            profile.valuePerHour=Float(1550+person.degree*730)
            profile.destinationFee=space.price;profile.avoidLanes.formUnion(town.blockedLanes)
            profile.variation=0.06;profile.clock=simulationTime;profile.dynamic=preferences.laneChoice
            profile.preferences(person,origin,destination,hour:town.hour,purpose:purpose,
                                leisure:preferences.leisureRoutes,queues:queues)
            if let fromKey,prior?.unmarked==true {profile.startOn=g.layBy(fromKey,leaving:true)}
            let outBay=prior.flatMap{v in fromKey.flatMap{index.marked($0,near:v.pose.xyz3.plane)}}
            let inBay=index.marked(space.key,near:space.position.plane)
            if let site=outBay {
                guard let anchor=g.parallelAnchor(site,car:selected,profile:profile,rules:town.rules,blocked:closed) else{continue}
                profile.startOn=anchor
            }
            if space.unmarked==true {profile.finishOn=g.layBy(space.key)}
            if let site=inBay {
                guard let anchor=g.parallelAnchor(site,car:selected,profile:profile,rules:town.rules,blocked:closed) else{continue}
                profile.finishOn=anchor
            }
            let from=fromKey.flatMap(index.driveway)?.curbPoint ?? start?.plane ?? origin.curbPoint
            let to=index.driveway(space.key)?.curbPoint ?? space.position.plane
            if obstructed != nil,seed==0,profile.startOn==nil,let fromKey,let drive=index.driveway(fromKey),
               !planDeparture(drive,at:a,car:selected,graph:g,profile:&profile,rules:town.rules,closed:closed) {
                // A blocked car keeps its existing bay and ownership. The
                // resident can use another mode until the driveway is free.
                return false
            }
            guard var trip=g.curbTrip(a,target,from:from,to:to,profile:profile,town:town,usage:counts,closed:closed) else{continue}
            if let start,seed==0 {
                let front=trip.points[0]
                if let fromKey,let drive=index.driveway(fromKey) {
                    guard canExitDriveway(from:drive.approach?.first ?? drive.project(drive.layout.driveFront),at:front) else{continue}
                    trip.leave(drive,slot:fromKey&4095)
                }else{
                    guard canExitDriveway(from:start,at:front) else{continue}
                    if let site=outBay {
                        guard trip.parallelPark(site,car:selected,leaving:true) else{continue}
                    }else{trip.prepend(start,road:g.nodes[a].road)}
                }
            }
            if let drive=index.driveway(space.key) {trip.enter(drive,slot:space.key&4095)}
            else if let site=inBay {
                guard trip.parallelPark(site,car:selected,leaving:false) else{continue}
            }else {trip.parkAt(space)}
            let paint=prior.map{Int($0.attitude.y)} ?? selected.rgb(identity,paint:.privateUse)
            if add(trip,origin:origin.id,to:destination.id,kind:0,rate:13,color:paint,offset:seed,
                   passenger:identity,booking:space,model:selected,look:.privateUse) {
                if profile.user == .privateCar {running[running.count-1].driver?.roadHabits=habits}
                bookings.reserve(space.key)
                if let old {
                    releaseObstruction(old)
                    parked.removeValue(forKey:old);bookings.release(old)
                    parkingLedger?.owners.removeValue(forKey:identity)
                    parkingLedger?.returned+=1
                }
                if parkingLedger==nil {parkingLedger=GarageLedger()}
                parkingLedger?.searchMeters+=distance(destination.center,space.position.plane)
                return true
            }
            break
        }
        if parkingLedger==nil {parkingLedger=GarageLedger()}
        parkingLedger?.missed+=1
        return false
    }

    mutating func finishParking(_ m:Move,town:inout Town) {
        guard let ticket=m.driver?.parking,let id=m.driver?.passengerID else{return}
        guard parked[ticket.key]==nil else{denied+=1;return}
        let old=parkingLedger?.owners[id]
        guard parked.count<Self.maxBays || old.flatMap({parked[$0]?.owner})==id else{denied+=1;return}
        if parkingLedger==nil {parkingLedger=GarageLedger()}
        if ticket.unmarked != true,parkingLedger?.bill(id,cents:Int64(ticket.price),toll:false) != true {
            denied+=1;return
        }
        if let old,parked[old]?.owner==id {
            releaseObstruction(old)
            parked.removeValue(forKey:old)
        }
        parkingLedger?.owners[id]=ticket.key
        let pose=V4(ticket.position,ticket.facing.x)
        parked[ticket.key]=Parking(pose:pose,attitude:V4(ticket.facing.y,Float(m.livery),ticket.grade ?? 0,ticket.crossFall ?? 0),
            road:ticket.road,release:town.hour+5,owner:id,address:ticket.point,model:m.model,hidden:ticket.hide,unmarked:ticket.unmarked)
        if ticket.unmarked==true,let car=parked[ticket.key] {
            if obstructed==nil {obstructed=[:]}
            obstructed?[ticket.key]=KerbObstruction(car)
            observe(.illegalParking,m,at:ticket.position,road:ticket.road,town:&town)
            return
        }
        parkingLedger?.tickets+=1
        parkingLedger?.earned+=Int64(ticket.price)
        town.roadIncome+=Int64(ticket.price)
    }
}
extension City {
    mutating func postTravelExpenses() {
        collectPenalties()
        guard let bills=traffic.parkingLedger?.charging,!bills.isEmpty else{return}
        // Parking receipts were booked at arrival. Reverse only the unpaid
        // portion if the owner left or an account has reached its limit.
        var unpaid:Int64=0,unpaidParking:Int64=0
        for (id,cents) in bills {
            let missing=cents-people.charge(id,cents:cents,on:town.day)
            // Apply a partial payment to parking first, then tolls.
            unpaid+=missing
            unpaidParking+=max(0,missing-(traffic.parkingLedger?.tolls?[id] ?? 0))
        }
        let reversal=min(unpaidParking,traffic.parkingLedger?.earned ?? 0)
        traffic.parkingLedger?.earned-=reversal
        town.roadIncome-=unpaid
        traffic.parkingLedger?.charging=[:]
        traffic.parkingLedger?.tolls=nil
    }
}
