import Foundation
import simd
import Testing
import FelicityContracts
@testable import Felicity

@Suite(.serialized)
struct StreetOrderTests {
    func road(_ section:Section = .preset(.avenue))throws->(City,Network,StreetGraph){
        var c=City(land:flatLab(),plan:Plan(),town:Town(sandbox:true))
        try c.plan.make(.straight,[[-481,0],[481,0]],section,c.land)
        let network=try Network(c.plan,land:c.land)
        let graph=StreetGraph(c.plan,network)
        c.town.hour=43;c.town.environment.wet=0;c.town.environment.snow=0
        return (c,network,graph)
    }
    func avenue()throws->(City,StreetGraph) {
        var (c,n,g)=try road()
        try c.town.zone([-255,21],as:.apartment,in:0,net:n,streets:g,land:c.land,instant:true,edition:.district)
        try c.town.zone([160,21],as:.office,in:1,net:n,streets:g,land:c.land,instant:true,edition:.district)
        c.town.lots[0].residents=70;c.town.reconcile();c.town.hour+=12
        let ok=c.reconcilePeople(g,advance:true)
        try #require(ok)
        return (c,g)
    }
    func route(_ g:StreetGraph,_ lane:Int,_ from:Float = -320,_ to:Float=380)throws->Journey {
        let a=try #require(g.closest([from,0])),b=try #require(g.closest([to,0]))
        return try #require(g.drive(a,b,profile:TravelProfile(originLane:lane,destinationLane:lane)))
    }
    @Test func educationPolicingAndExposure()throws {
        let a=RoadHabits(0,neighbours:0),b=RoadHabits(4,neighbours:1)
        for offense in DrivingOffense.allCases {
            let free=a.probability(offense,pressure:1,camera:false,patrol:false)
            #expect(free>b.probability(offense,pressure:1,camera:false,patrol:false)*6)
            #expect(free>a.probability(offense,pressure:1,camera:true,patrol:false))
            #expect(free>a.probability(offense,pressure:1,camera:false,patrol:true))
        }
        var (c,g)=try avenue()
        let town=c.town
        let first=try #require(town.lots.first)
        c.town.districts[first.district].cycles=CyclePolicy(cameras:true)
        c.town.surveyStreets(g)
        let local=try #require(c.town.watch)
        #expect(local.local(first.district).cameras>0)
        #expect(local.local(1).daily==0)
        c.town.council=CouncilPolicy(cycles:CyclePolicy(cameras:true,airWatch:true))
        c.town.surveyStreets(g)
        let global=try #require(c.town.watch)
        #expect(global.posts.count>local.posts.count && global.local(nil).daily>local.local(nil).daily)
        #expect(global.local(nil).patrol>0 && global.local(nil).lenses>0)
        #expect(global.posts.allSatisfy{global.hasView(1,at:$0.position)})
        #expect(!global.hasView(2,at:global.posts[0].position))
        var baseline=town
        try c.town.close(CivicJournal(),land:c.land)
        try baseline.close(CivicJournal(),land:c.land)
        #expect(c.town.expenses==baseline.expenses+global.local(nil).daily)
        #expect(c.town.accounts?.fines==0 && c.town.closing?.residual==0)
    }
    @Test func mixedSectionCamerasNeverTakeCycleSpace()throws {
        var s=Section.preset(.avenue)
        s.customize()
        s.parts=[Strip(.sidewalk),Strip(.nonMotor,direction:-1),Strip(.drive,direction:-1),
                 Strip(.drive),Strip(.green),Strip(.nonMotor),Strip(.sidewalk)]
        let ranges=s.layout
        for sign:Float in [-1,1] {
            let x=try #require(s.cameraMount(side:sign))
            let base=try #require(ranges.first{$0.left<x && $0.right>x})
            #expect(base.strip.kind==(sign>0 ? .green:.sidewalk))
            #expect(min(x-base.left,base.right-x)>0.18)
        }
        let (_,_,g)=try road(s)
        let mount=try #require(s.cameraMount(side:1))
        try #require(!g.cameraPosts.isEmpty)
        #expect(g.cameraPosts.allSatisfy{abs($0.position.z-mount)<0.08})
    }
    @Test func patrolIsStaffedWeatherLimitedAndBilledPerDeparture()throws {
        let lab=try MotorLab([.police,.apartment,.office])
        var c=lab.city
        c.town.council=CouncilPolicy(cycles:CyclePolicy(airWatch:true))
        c.town.lots[0].fleet=FleetSelection(enabled:[.airPatrol:[.airLift]])
        c.town.surveyStreets(lab.graph)
        let baseline=try #require(c.town.watch?.local(nil))
        #expect(baseline.beats>0 && baseline.cameras==0)
        c.flyTrafficPatrol(lab.graph)
        #expect(c.traffic.running.isEmpty)
        c.town.lots[0].fleet=FleetSelection(enabled:[.airPatrol:[.patrolQuad]])
        c.town.environment.lockedWeather = .thunderstorm
        c.flyTrafficPatrol(lab.graph)
        #expect(c.traffic.running.isEmpty)
        c.town.environment.lockedWeather=nil
        let workers=c.town.lots[0].workers
        c.town.lots[0].workers=0
        c.flyTrafficPatrol(lab.graph)
        #expect(c.traffic.running.isEmpty)
        c.town.lots[0].workers=workers
        c.flyTrafficPatrol(lab.graph);c.flyTrafficPatrol(lab.graph)
        let flight=try #require(c.traffic.running.first)
        #expect(flight.model == .patrolQuad && flight.driver?.patrolBase==c.town.lots[0].id)
        #expect(c.traffic.running.count==1 && flight.route.count>40)
        let billed=try #require(c.town.watch?.local(nil))
        #expect(billed.flights==1 && billed.daily>baseline.daily)
        c.town.surveyStreets(lab.graph)
        #expect(c.town.watch?.local(nil).flights==1)
        c.town.surveyStreets(lab.graph,beginHour:true)
        #expect(c.town.watch?.local(nil).flights==0)
        c.town.council=nil;c.town.surveyStreets(lab.graph)
        #expect(c.town.watch==nil)
    }
    @Test func parkedVehicleOccupiesKerbAndDebitsExactlyOnce()throws {
        var (c,g)=try avenue()
        c.town.council=CouncilPolicy(cycles:CyclePolicy(cameras:true));c.town.surveyStreets(g)
        let town=c.town,l=town.lots[1],inventory=ParkingIndex(graph:g,town:town,land:c.land)
        let actor=try #require(c.people.first{r in r.years>=18 && (c.people.card(r.number)?.parked ?? 0)>0})
        let ticket=try #require(g.unmarkedStop(l,town:town,occupied:[],inventory:inventory,width:1.94,length:4.61))
        #expect(ticket.position.z>5 && ticket.position.z<8 && ticket.key<0 && ticket.unmarked==true)
        let start=try #require(g.closest([-320,0])),node=try #require(ticket.point)
        let lane=try #require(g.layBy(ticket.key))
        var trip=try #require(g.drive(start,node,profile:TravelProfile(originLane:3,finishOn:lane)))
        trip.parkAt(ticket)
        let identity=actor.number
        let id=try #require((1...1000).first{
            hashF((RoadHabits.seed(identity,1,town.hour) ^ ($0 &* 5647)) &+ 0x361828)<0.52
        })
        c.traffic.nextVehicle=id
        let ok=c.traffic.add(trip,origin:1,to:2,kind:0,rate:13,passenger:identity,booking:ticket,model:.cirrus)
        try #require(ok)
        c.holdPassengers(since:id)
        for _ in 0..<1000 where !c.traffic.running.isEmpty {c.tickTraffic(0.1,g)}
        #expect(c.traffic.parked[ticket.key]?.owner==identity && c.traffic.parked[ticket.key]?.unmarked==true)
        #expect(c.traffic.obstructed?.count==1 && c.traffic.penalties?.count==1)
        #expect(c.town.enforcement?.today(nil).parking==1)
        #expect(c.town.roadIncome==0)
        c.ingestReceipts()
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url)
        var read=try WorldFile.read(url)
        #expect(read.traffic.penalties==c.traffic.penalties)
        #expect(read.traffic.obstructed==c.traffic.obstructed)
        let i=try #require(read.people.find(identity)),opening=read.people[i].savings
        read.postTravelExpenses();read.postTravelExpenses()
        let paid=Int64(DrivingOffense.illegalParking.fine)
        #expect(opening-read.people[i].savings==paid)
        #expect(read.people.events(identity).last?.type==26 || read.people.events(identity).first?.type==26)
        #expect(read.town.enforcement?.today(nil).receipts==paid)
        try read.town.close(CivicJournal(),land:read.land)
        #expect(read.town.accounts?.fines==paid*24 && read.town.closing?.residual==0)
        #expect(read.town.revenue==read.town.accounts?.total)
        try read.town.close(CivicJournal(),land:read.land)
        #expect(read.town.accounts?.fines==0)
        try #require(g.fitsKerb(ticket.key,ticket.position,1.94))
        var cleared=read
        let vacant=StreetGraph(Plan(),try Network(Plan()))
        cleared.traffic.revalidate(vacant,cleared.town)
        #expect(cleared.traffic.parked[ticket.key]==nil && cleared.traffic.parkingLedger?.owners[identity]==nil)
        #expect(cleared.traffic.obstructed==nil)
        cleared.ingestReceipts()
        // The underlying parking ledger automatically finds a free stall
        // at the owner's home when a street space is withdrawn.
        let moved=try #require(cleared.people.card(identity))
        #expect(moved.parked>0 && Int(moved.parked>>12)==actor.home)
        #expect(cleared.people.validReservations)
        let path=try route(g,3)
        read.traffic.options=TrafficOptions(laneChoice:false)
        let second=read.traffic.add(path,origin:1,to:2,kind:0,rate:15,model:.cirrus)
        try #require(second)
        var nearest=Float.infinity,sawPass=false
        for _ in 0..<1100 {
            guard let move=read.traffic.running.first else{break}
            if abs(move.position.x-ticket.position.x)<3 {
                nearest=min(nearest,abs(move.position.z-ticket.position.z))
                sawPass=sawPass || move.driver?.weave?.avoidance==true
            }
            read.tickTraffic(0.1,g)
        }
        #expect(sawPass && nearest>2.08)
        #expect(read.traffic.running.isEmpty && read.traffic.arrivals>=2)
    }
    @Test func tightDrivewayClearsBothBumpers()throws {
        var (c,g)=try avenue()
        c.traffic=Traffic()
        let l=c.town.lots[1]
        let a=try #require(g.closest([-140,0])),b=try #require(g.address(l))
        let property=try #require(PropertyDrive(l,along:g,land:c.land))
        var trip=try #require(g.curbTrip(a,b,from:V2(-140,15),to:property.curbPoint,
                                       profile:TravelProfile(),town:c.town,usage:[:],closed:[]))
        let gate=try #require(trip.points.last)
        let axis=unit((gate-trip.points[trip.points.count-2]).plane)
        let center=gate.plane-axis*3.65+perp(axis)*0.568
        let size=V2(2.585,1.01)
        let car=Parking(pose:V4(xyz(center,gate.y),axis.x),attitude:V4(axis.y,0,0,0),road:l.road,release:9999)
        var obstacle=KerbObstruction(car)
        obstacle.half=size
        c.traffic.obstructed=[-31:obstacle]
        trip.enter(property,slot:0)
        let ok=c.traffic.add(trip,origin:1,to:l.id,kind:0,rate:12,model:.citrine)
        try #require(ok)
        let parked=Plot(center:center,axis:axis,half:size)
        var peak:Float=0,borrowed=false,usedEntrance=false,minimum:Float=10
        for _ in 0..<620 {
            guard let m=c.traffic.running.first else{break}
            peak=max(peak,m.wait)
            if m.driver?.weave?.approachNormal != nil {borrowed=true}
            if m.onSite != nil {usedEntrance=true}
            if distance_squared(m.position.plane,center)<16*16 {
                let moving=Plot(center:m.position.plane,axis:m.dir,half:m.dimensions*0.5)
                let gaps=[parked.x,parked.z,moving.x,moving.z].map{
                    abs(dot(moving.center-parked.center,$0))-moving.extent($0)-parked.extent($0)
                }
                minimum=min(minimum,gaps.max() ?? 0)
            }
            c.tickTraffic(0.1,g)
        }
        #expect(peak<1 && borrowed && usedEntrance)
        #expect(minimum>0.08)
        #expect(c.traffic.running.isEmpty && c.traffic.arrivals==1 && c.traffic.meter.removed==0)
    }
    @Test func congestionShoulderIsARealLaneExcursion()throws{
        var (c,_,g)=try road(.preset(.freeway))
        let path=try route(g,5),lane=try #require(path.guide?.segments.first?.entry)
        let profile=g.lanes.lanes[lane],axis=try #require(g.styles[1])
        let shift=try #require(axis.shoulderDisplacement(profile,width:1.86))
        #expect(shift>2.9 && shift<3.4)
        var custom=axis;custom.customize()
        #expect(custom.shoulderDisplacement(profile,width:1.86)==nil)
        custom.parts?.append(Strip(.shoulder,width:2.9))
        #expect(custom.shoulderDisplacement(profile,width:1.86) != nil)
        let actor=try #require((1...1000).first{
            hashF(RoadHabits.seed($0,1,c.town.hour) ^ (profile.corridor &* 15917) ^ 0x3418)<0.1
        })
        let first=c.traffic.add(path,origin:1,to:2,kind:0,rate:1.5,offset:0.183,model:.cirrus)
        let next=c.traffic.add(path,origin:1,to:2,kind:0,rate:11,offset:0.145,passenger:actor,model:.estuary)
        try #require(first && next)
        // Keep the queue leader slow after departure as well.
        c.traffic.running[0].cruise=1.5
        c.traffic.running[1].driver?.roadHabits=RoadHabits(0,neighbours:0)
        var peak:Float=0,least:Float=999,tally=0
        for _ in 0..<180 {
            if c.traffic.running.count>1 {
                let m=c.traffic.running[1],v=c.traffic.running[0]
                peak=max(peak,m.position.z-m.basePosition.z)
                if abs(m.position.x-v.position.x)<4.7 {least=min(least,distance(m.position.plane,v.position.plane))}
                if m.driver?.weave?.shoulder==true {tally+=1}
            }
            c.tickTraffic(0.1,g)
        }
        #expect(peak>2.8 && least>2.25 && least<4)
        #expect(tally>10 && c.traffic.running[1].driver?.weave==nil)
        #expect(c.town.enforcement?.today(nil).shoulder==1)
        #expect((c.traffic.penalties?.count ?? 0)<=1)
    }
}

extension StreetOrderTests {
    @Test func blockedExitMergesOnlyWhenInnerLaneIsClear() throws {
        var (c,g)=try avenue()
        c.traffic=Traffic()
        let l=c.town.lots[0],goal=c.town.lots[1]
        let a=try #require(g.address(l)),b=try #require(g.address(goal))
        let gate=try #require(PropertyDrive(l,along:g,land:c.land))
        let style=try #require(g.styles[l.road])
        let outer=style.count-1
        let entry=try #require(g.gateStation(a,number:outer,near:gate.curbPoint,leaving:true))
        let lane=g.lanes.lanes[entry.lane]
        let join=g.lanePoint(lane,at:entry.station,offset:lane.offset)
        let along=V2(1,0),stopped=join+V3(10.24,0,0.59)
        let parked=Parking(pose:V4(stopped,1),attitude:V4.zero,road:l.road,release:9999)
        var blocked=KerbObstruction(parked);blocked.half=V2(2.43,0.993)
        #expect(g.constrictsDeparture(a,gate:gate.curbPoint,number:outer,obstacle:stopped,
                                      axis:along,halfLength:2.43))
        #expect(!g.constrictsDeparture(a,gate:gate.curbPoint,number:outer,obstacle:stopped+V3(9,0,0),
                                       axis:along,halfLength:2.43))
        c.traffic.obstructed=[-11:blocked]
        func pick(_ t:Traffic,_ p:inout TravelProfile)->Bool {
            t.planDeparture(gate,at:a,car:.lagoon,graph:g,profile:&p,rules:[:],closed:[])
        }
        var legal=TravelProfile()
        let ok=pick(c.traffic,&legal)
        try #require(ok && legal.originLane==outer-1)
        let shift=try #require(legal.startOn)
        let borrowed=g.lanes.lanes[shift.lane]
        #expect(borrowed.sign==lane.sign && borrowed.role == .drive)
        var barred=TravelProfile(avoidLanes:[shift.lane])
        let wrong=pick(c.traffic,&barred)
        #expect(!wrong && barred.originLane==nil)
        var occupied=c.traffic
        let target=g.lanePoint(borrowed,at:shift.station,offset:borrowed.offset)
        let line=try route(g,outer-1,target.x-4,target.x+86)
        let added=occupied.add(line,origin:0,to:2,kind:0,rate:5,model:.estuary)
        try #require(added)
        var second=TravelProfile()
        let conflict=pick(occupied,&second)
        #expect(!conflict && second.startOn==nil)
        var path=try #require(g.curbTrip(a,b,from:gate.curbPoint,to:goal.curbPoint,
                                         profile:legal,town:c.town,usage:[:],closed:[]))
        path.leave(gate,slot:0)
        let sent=c.traffic.add(path,origin:l.id,to:goal.id,kind:0,rate:12,model:.lagoon)
        try #require(sent)
        let fixed=Plot(center:stopped.plane,axis:along,half:blocked.half)
        var closest=Float.infinity,observed=false
        for _ in 0..<900 {
            guard let m=c.traffic.running.first else{break}
            if distance_squared(m.position.plane,stopped.plane)<13*13 {
                let moving=Plot(center:m.position.plane,axis:m.dir,half:m.dimensions*0.5)
                let gaps=[fixed.x,fixed.z,moving.x,moving.z].map{
                    abs(dot(moving.center-fixed.center,$0))-moving.extent($0)-fixed.extent($0)
                }
                closest=min(closest,gaps.max() ?? 0)
                if m.currentLane==shift.lane {observed=true}
            }
            c.tickTraffic(0.1,g)
        }
        #expect(closest>0.15 && observed)
        #expect(c.traffic.running.isEmpty && c.traffic.arrivals==1 && c.traffic.meter.removed==0)
        #expect(c.traffic.obstructed?[-11]==blocked)
    }
}
