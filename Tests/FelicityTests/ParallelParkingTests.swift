import Foundation
import simd
import Testing
@testable import Felicity

struct ParallelParkingTests {
    private func road()throws->(City,StreetGraph) {
        let land=flatLab(4)
        var plan=Plan()
        var section=Section.preset(.street)
        section.parts=[Strip(.sidewalk),Strip(.parking),Strip(.drive,direction:-1),
                       Strip(.drive),Strip(.parking),Strip(.sidewalk)]
        try plan.make(.straight,[[-225,0],[225,0]],section,land)
        for j in plan.roads[0].path.indices {
            let x=plan.roads[0].path[j].x
            plan.roads[0].path[j].y+=x*0.016
        }
        let n=try Network(plan,land:land)
        return (City(land:land,plan:plan,town:Town(sandbox:true)),StreetGraph(plan,n))
    }

    @Test(arguments:[false,true])
    func approachesCorrectSideAndCompletesWithFollowingTraffic(_ reverse:Bool)throws {
        var (c,g)=try road()
        let sign:Float=reverse ? -1:1
        let bank=try #require(g.curbs.sites.first{abs($0.center.x)<4 && $0.axis.x*sign>0})
        let permit=bank.book(0,to:2,privateAccess:false)
        let slope=try #require(permit.grade)
        #expect(abs(slope-0.016*sign)<0.0001)
        var profile=TravelProfile(user:.privateCar,stock:.cirrus)
        let stop=g.parallelAnchor(bank,car:.cirrus,profile:profile,rules:[:],blocked:[])
        let startStop=try #require(stop)
        profile.finishOn=startStop
        let start=try #require(g.closest([-119*sign,0]))
        let roadTrip=g.drive(start,bank.at,profile:profile)
        var trip=try #require(roadTrip)
        let fits=trip.parallelPark(bank,car:.cirrus,leaving:false)
        try #require(fits)
        let access=try #require(trip.guide?.access?.last)
        try trip.guide?.validate()
        #expect(access.valid && access.kerb != nil)
        #expect(trip.points.last==permit.position && trip.points.count==trip.segments.count)
        let move=c.traffic.add(trip,origin:1,to:2,kind:0,rate:10,passenger:68,booking:permit,model:.cirrus)
        try #require(move)
        let follower=g.route(try #require(g.closest([-172*sign,0])),try #require(g.closest([155*sign,0])))
        let thru=try #require(follower)
        let following=c.traffic.add(thru,origin:5,to:3,kind:0,rate:11,model:.vector)
        try #require(following)
        var backwards=false,stopped=false,paused=false,lowest:Float=1,closest:Float=500
        for _ in 0..<750 {
            c.tickTraffic(0.1,g)
            guard let car=c.traffic.running.first(where:{$0.driver?.passengerID==68}) else{break}
            if car.reversing {
                lowest=min(lowest,dot(car.heading,bank.axis))
                if car.rate>0.3 {backwards=true}
                if car.rate==0 {stopped=true}
            }
            if backwards && !car.reversing && car.rate==0 {paused=true}
            for vehicle in c.traffic.running where vehicle.driver?.passengerID != 68 {
                closest=min(closest,distance(car.position,vehicle.position))
            }
        }
        #expect(backwards && stopped && paused)
        #expect(lowest>0.52 && lowest<0.97)
        let final=c.traffic.parked[permit.key]
        #expect(final?.attitude.z==slope && final?.owner==68)
        #expect(closest>2.6)
        profile.finishOn=nil
        profile.startOn=stop
        let exit=g.drive(bank.at,try #require(g.closest([150*sign,0])),profile:profile)
        var departure=try #require(exit)
        let leaving=departure.parallelPark(bank,car:.cirrus,leaving:true)
        #expect(leaving)
        try departure.guide?.validate()
        #expect(departure.points.first==bank.p)
        #expect(departure.guide?.access?.first?.backwards(0)==true)
    }

    @Test func movedGarageReissuesArrivingReservationWithoutChangingPrice()throws {
        var lab=try MotorLab([.cottage,.garage],step:181)
        let g=lab.graph
        lab.city.town.lots[1].parking=ParkingModule(type:.surfaceLot,fee:87)
        let old=ParkingIndex(graph:g,town:lab.city.town,land:lab.city.land)
        let slot=try #require(old.byLot[2])
        let ticket=old.sites[slot].book(7,to:2,privateAccess:false)
        let drive=try #require(old.driveway(ticket.key))
        let road=g.route(try #require(g.closest([-345,0])),old.sites[slot].at)
        var trip=try #require(road)
        trip.enter(drive,slot:7)
        let moved=lab.city.traffic.add(trip,origin:1,to:2,kind:0,rate:12,passenger:9,booking:ticket,model:.cirrus)
        try #require(moved)
        lab.city.town.lots[1].center.y+=6
        lab.city.town.lots[1].parking?.fee=120
        lab.city.validateTrips(g,previous:g)
        let car=try #require(lab.city.traffic.running.first)
        let fresh=try #require(car.driver?.parking)
        #expect(fresh.position==ticket.position+[0,0,6] && car.route.last==fresh.position)
        #expect(fresh.key==ticket.key && fresh.price==87)
        lab.city.town.lots.removeLast()
        lab.city.validateTrips(g,previous:g)
        #expect(lab.city.traffic.running.isEmpty && lab.city.traffic.garages.tickets==0)
    }
}

