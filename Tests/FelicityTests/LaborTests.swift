import Foundation
import CivicCore
import simd
import Testing
@testable import Felicity

struct LaborTests {
    private func separated(_ uses:[(Use,Int)])throws->(City,StreetGraph) {
        let land=flatLab()
        var plan=Plan(),town=Town(sandbox:true)
        for z:Float in [0,260] {
            try plan.make(.straight,[[-510,z],[510,z]],Section.preset(.avenue),land)
        }
        let graph=StreetGraph(plan,try Network(plan))
        for (i,entry) in uses.enumerated() {
            let x=Float(i*106-370),z=Float(entry.1*260)
            let node=graph.nodes[graph.closest([x,z])!]
            var lot=BuildingAsset(entry.0,.district).makeLot(id:i+1,at:[x,z+33],axis:[-1,0],road:node.road,index:node.index,born:-36)
            lot.quality=0.87;lot.reliability=1;lot.workers=lot.jobs;lot.residents=lot.housing
            town.lots.append(lot)
        }
        town.nextID=uses.count+1;town.reconcile()
        var city=City(land:land,plan:plan,town:town)
        let ready=city.reconcilePeople(graph)
        try #require(ready)
        return (city,graph)
    }

    @Test func isolatedOfficesCannotDisplaceLocalWorkers()throws {
        let (initial,graph)=try separated([(.apartment,0),(.office,0),(.office,1)])
        var city=initial
        let workers=try #require(city.town.workingAge)
        try #require(workers>0 && city.town.employed==workers)
        var standalone=city.town,book=CivicJournal()
        try standalone.occupancy(&book,streets:graph)
        #expect(standalone.lots.map(\.workers)==[0,workers,0])
        for _ in 0..<25 {
            city.town.hour+=1
            var journal=CivicJournal()
            try city.town.occupancy(&journal,streets:graph,people:city.people)
            #expect(city.town.lots.map(\.workers)==[0,workers,0])
            let ok=city.reconcilePeople(graph,advance:true,insideTick:true,book:&journal)
            try #require(ok)
            #expect(city.town.employed==workers && city.town.seekingWork==0)
        }
        try city.plan.make(.straight,[[240,-120],[240,380]],.preset(.street),city.land)
        let network=try Network(city.plan),joined=StreetGraph(city.plan,network)
        try city.renew(joined,previous:graph,network:network)
        city.town.hour+=1
        var journal=CivicJournal()
        try city.town.occupancy(&journal,streets:joined,people:city.people)
        let hired=city.reconcilePeople(joined,advance:true,insideTick:true,book:&journal)
        try #require(hired)
        #expect(city.town.employed==workers && city.town.lots[2].workers>0)
        #expect(city.people.contains{$0.employer==3})
    }

    @Test func disconnectedResidentsDoNotInflateLocalOffers()throws {
        let (initial,graph)=try separated([(.apartment,0),(.office,0),(.apartment,1)])
        var town=initial.town,book=CivicJournal()
        let local=initial.people.filter{$0.home==1 && (18..<66).contains($0.years)}.count
        try #require(local>0 && local<town.laborForce)
        try town.occupancy(&book,streets:graph,people:initial.people)
        #expect(town.employed==local && town.lots[1].workers==local)
    }

    @Test func eachRoadNetworkKeepsItsOwnHiringRemaindersAcrossReload()throws {
        let (initial,graph)=try separated([(.apartment,0),(.apartment,1),(.post,0),(.post,1),
                                           (.post,0),(.post,1),(.office,0),(.office,1)])
        var city=initial
        for (i,posts) in [3,6,8,5].enumerated() {
            city.town.lots[i+2].localTeam=LocalStaff(role:.mailCarrier,posts:posts)
        }
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("hiring-\(UUID()).fel")
        defer {try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        let restored=try WorldFile.read(url)
        for snapshot in [city,restored] {
            var town=snapshot.town,book=CivicJournal()
            try town.occupancy(&book,streets:graph,people:snapshot.people)
            for area in 0...1 {
                var local=snapshot.town,journal=CivicJournal()
                local.lots.removeAll{($0.id-1)%2 != area}
                local.population=local.lots[0].residents
                local.workingAge=snapshot.people.filter{$0.home==area+1 && (18..<66).contains($0.years)}.count
                try local.occupancy(&journal)
                let actual=town.lots.filter{($0.id-1)%2==area}
                #expect(actual.map(\.workers)==local.lots.map(\.workers))
                #expect(actual.map(\.deliveryStaff)==local.lots.map(\.deliveryStaff))
                #expect(actual.reduce(0){$0+$1.workers}==local.workingAge)
                #expect(actual.contains{$0.deliveryStaff>0})
            }
        }
    }

    @Test func householdWorkforceTracksBirthdaysAndOwnerShifts()throws {
        let (initial,graph)=try separated([(.apartment,0),(.apartment,1)])
        var city=initial
        city.people[0][3]=18*365-1
        city.people[1][3]=66*365-1
        let ready=city.reconcilePeople(graph)
        try #require(ready)
        let baseline=fel_roll_workforce(city.people.pointerView,1)
        var driver:Int32 = -city.people[1][0]
        let owners=city.people.withTransaction(or:0){fel_roll_shifts($0,&driver,1)}
        #expect(owners==1 && fel_roll_workforce(city.people.pointerView,1)==baseline-1)
        for hour in 25...26 {
            city.town.hour=hour
            let ok=city.reconcilePeople(graph,advance:true)
            try #require(ok)
            #expect(fel_roll_workforce(city.people.pointerView,1)==baseline)
        }
        city.syncShifts()
        let residentCount=city.people.filter{$0.home==1 && (18..<66).contains($0.years)}.count
        #expect(fel_roll_workforce(city.people.pointerView,1)==residentCount)
        city.town.lots[0].residents=0
        let vacated=city.reconcilePeople(graph,advance:true,insideTick:true)
        #expect(vacated && fel_roll_workforce(city.people.pointerView,1)==0)
    }

    @Test func ownerOperatorWithoutRankUsesOwnVehicleAndOnlyPaysTaxOnProfit()throws{
        let lab=try MotorLab([.apartment,.apartment,.apartment,.apartment],step:115)
        var city=lab.city
        let person=try #require(city.people.first{$0.home==2 && $0.years>=21 && $0.savings>1000})
        let addresses=Dictionary(uniqueKeysWithValues:city.town.lots.map{($0.id,lab.graph.address($0)!)})
        let ages=city.people.filter{(18..<66).contains($0.years)}.count
        #expect(city.town.workingAge==ages)
        var policy=city.town.cityPolicy
        var tariff=TaxiTariff()
        tariff.network.owners=false;policy.cab=tariff;city.town.council=policy
        let closed=CabDispatch(town:city.town,addresses:addresses,traffic:city.traffic,limit:3,people:city.people)
        #expect(closed.stations.isEmpty)
        tariff.network.owners=true;tariff.network.levy=14;tariff.network.fareFactor=109
        // Isolate the income levy from consumption tax and dynamic pricing.
        tariff.network.dynamic=false;tariff.network.salesRate=0
        policy.cab=tariff;city.town.council=policy
        let t=city.town
        var offers=CabDispatch(town:t,addresses:addresses,traffic:city.traffic,limit:3,people:city.people)
        let choices=offers.stations.compactMap(\.owner)
        #expect(!choices.isEmpty)
        let wait=t.seekingWork
        let ok=offers.send(person,from:t.lots[1],to:t.lots[2],pickup:addresses[2]!,drop:addresses[3]!,
                           t:t,graph:lab.graph,traffic:&city.traffic,closed:[],land:city.land)
        try #require(ok)
        let car=try #require(city.traffic.running.first)
        let ride=try #require(car.driver?.cab)
        let id=try #require(ride.proprietor)
        // A proprietor who started walking after the offers were built
        // cannot also drive a cab for a different member of the same tick.
        for partner in [true,false] {
            var pool=CabDispatch(town:t,addresses:addresses,traffic:Traffic(),limit:3,people:city.people)
            pool.stations.removeAll{$0.owner != id}
            try #require(!pool.stations.isEmpty)
            var walker=car
            walker.driver?.cab=nil
            walker.driver?.operatorID=nil
            let other=try #require(city.people.first{$0.number != person.number && $0.number != id})
            walker.driver?.street=StreetParty(lead:StreetPerson(person),
                companion:StreetPerson(partner ? other.number:id,29),partner:partner ? StreetPerson(id,35):nil,
                journey:.outing,stop:3)
            var traffic=Traffic()
            traffic.running=[walker]
            let second=pool.send(person,from:t.lots[1],to:t.lots[2],pickup:addresses[2]!,drop:addresses[3]!,
                                 t:t,graph:lab.graph,traffic:&traffic,closed:[],land:city.land)
            #expect(!second && traffic.running.count==1)
        }
        let owner=try #require(city.people.find(id))
        let passenger=try #require(city.people.find(person.number))
        let balance=city.people[owner].savings
        #expect(ride.channel == .ownerApp && choices.contains(id))
        // The two closest homes are equidistant but only the upstream
        // driver can reach this curb without two median-end turns.
        #expect(ride.stand==1 && ride.loop>2000 && ride.metres<180)
        #expect(id != person.number && city.people[owner].employer==0)
        #expect(car.look == .privateUse && car.model == VehicleModel.owner(id) && car.roadUser == .rideHail)
        #expect(ride.levy==14 && ride.quote==tariff.fare(ride.metres)*109/100)
        #expect(city.traffic.cabBalanced)
        city.holdPassengers(since:0);city.syncShifts()
        #expect(city.town.seekingWork==wait-1 && city.town.ownerDrivers==1 && city.town.unemployment<t.unemployment)
        #expect(!city.people.freeOwners(hour:1,limit:112).contains(id))
        #expect(city.people.card(id)!.flags & 48 == 48)
        var interrupted=city
        interrupted.traffic.resetFlow()
        interrupted.ingestReceipts();interrupted.syncShifts()
        #expect(interrupted.town.ownerDrivers==nil && interrupted.traffic.cabs.cancelled==1)
        #expect(interrupted.people[owner].savings==balance && interrupted.traffic.cabs.online.withheld==0)
        #expect(interrupted.people[passenger].savings==person.savings && interrupted.traffic.cabBalanced)
        tariff.network.enabled=false;tariff.network.levy=0;policy.cab=tariff;city.town.council=policy
        for _ in 0..<400 where city.traffic.transfers==nil {city.tickTraffic(0.25,lab.graph)}
        #expect(city.people[passenger].savings==person.savings)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("owner-\(UUID()).fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        city=try WorldFile.read(url)
        let treasury=city.town.roadIncome
        city.ingestReceipts();city.ingestReceipts()
        let receipts=city.traffic.cabs.online
        #expect(receipts.owners==1 && receipts.taxis==0 && receipts.pods==0 && receipts.residual==0)
        #expect(receipts.withheld==Int64((ride.quote-ride.cost)*14/100) && receipts.withheld>0)
        #expect(city.town.roadIncome==treasury+receipts.withheld)
        #expect(receipts.driverNet>0 && city.people[owner].savings==balance+receipts.driverNet)
        #expect(city.people[passenger].savings==person.savings-Int64(ride.quote))
        #expect(city.people.events(id).prefix(2).map(\.type)==[24,23])
        // After drop-off the billed trip is over. The empty vehicle must
        // physically round both ends of this 1,020 m divided avenue.
        var extremes=V2(0,0)
        let returnBudget=4*(35+ride.loop/8)
        for _ in 0..<returnBudget where !city.traffic.running.isEmpty {
            city.tickTraffic(0.25,lab.graph)
            if let m=city.traffic.running.first {
                extremes.x=min(extremes.x,m.position.x);extremes.y=max(extremes.y,m.position.x)
            }
        }
        #expect(extremes.x < -485 && extremes.y > 485 && city.traffic.running.isEmpty)
        city.ingestReceipts();city.syncShifts()
        #expect(city.town.ownerDrivers==nil && city.people.card(id)!.flags & 48 == 0)
        #expect(city.town.seekingWork==wait && city.traffic.cabBalanced && city.traffic.cabs.online==receipts)
    }

    @Test func staffVacancyCannotIncreaseCapacityWithoutAnEmployee()throws{
        let lab=try MotorLab([.retail,.apartment,.apartment,.apartment],step:84)
        var city=lab.city
        let original=city.town.lots[0].deliveryFleetLimit
        let old=city.town.employed
        city.town.lots[0].localTeam=LocalStaff(role:.mealRider,posts:3)
        #expect(city.town.lots[0].deliveryStaff==0 && city.town.lots[0].deliveryFleetLimit==original)
        var journal=CivicJournal()
        city.town.hour=11
        try city.town.occupancy(&journal)
        let filled=city.reconcilePeople(lab.graph)
        #expect(filled)
        let shop=city.town.lots[0]
        #expect(city.town.employed>old && shop.deliveryStaff>0 && shop.deliveryFleetLimit>original)
        #expect(city.people.filter{$0.employer==shop.id}.count==shop.workers)
        #expect(city.people.filter{(18..<66).contains($0.years)}.count==city.town.workingAge)
        for i in 1...60 {
            city.town.hour+=1
            let tick=city.reconcilePeople(lab.graph,advance:true)
            #expect(tick)
            if i%24==0 {
                #expect(city.people.filter{(18..<66).contains($0.years)}.count==city.town.workingAge)
            }
        }
        for _ in 0..<71 {city.town.reviewHiring([])}
        #expect(city.town.lots[0].localTeam?.posts==3)
        city.town.reviewHiring([])
        #expect(city.town.lots[0].localTeam?.posts==2)
    }
    @Test func mailAndGoodsIncreaseOnlyAtTheServingDepot(){
        for role in [FieldRole.mailCarrier,.haulDriver,.mealRider]{
            var staff=LocalStaff(role:role)
            staff.review(5,busy:true,open:true,capacity:4)
            #expect(staff.posts==0)
            for _ in 0..<15 {staff.review(9,busy:true,open:true,capacity:4)}
            #expect(staff.posts==4 && staff.valid)
            for _ in 0..<72 {staff.review(0,busy:false,open:false,capacity:4)}
            #expect(staff.posts==3 && staff.valid)
        }
    }
}
extension LaborTests {
    @Test func postalRecruitmentDuringLaborShortage()throws{
        let lab=try MotorLab([.post,.post,.post,.post,.post,.office,.apartment],step:106)
        var city=lab.city
        city.town.hour=12
        var book=CivicJournal()
        city.town.lots[2].localTeam=LocalStaff(role:.mailCarrier,posts:18)
        let workforce=try #require(city.town.workingAge)
        let open=city.town.lots.reduce(0){$0+$1.availableJobs}
        #expect(workforce<open)
        try city.town.occupancy(&book)
        #expect(city.town.lots.reduce(0){$0+$1.workers}==min(city.town.laborForce,open))
        let ok=city.reconcilePeople(lab.graph)
        #expect(ok)
        let site=city.town.lots[2]
        #expect(site.deliveryStaff>0 && site.deliveryStaff<=site.workers)
        #expect(site.workers<site.availableJobs)
        #expect(site.deliveryStaff<=18 && site.availableVehicles>site.deliveryStaff)
        #expect(city.people.filter{$0.employer==site.id}.count==site.workers)
        #expect(city.town.lots.enumerated().allSatisfy{$0.offset==2 || $0.element.deliveryStaff==0})
        #expect(city.town.employed==city.people.filter{$0.employer>0}.count)
    }
    @Test func vacantDeliveryPositionsStayVacantWithoutLabor()throws{
        let lab=try MotorLab([.post,.retail,.warehouse])
        var city=lab.city
        var book=CivicJournal()
        for i in city.town.lots.indices {
            city.town.lots[i].localTeam=LocalStaff(role:.haulDriver,posts:6)
        }
        try city.town.occupancy(&book)
        let ok=city.reconcilePeople(lab.graph)
        #expect(ok && city.town.lots.allSatisfy{$0.deliveryStaff==0})
        #expect(city.town.employed==0 && city.town.occupiedJobs==0)
    }
}
