import Foundation
import QuartzCore
import simd
import FelicityContracts

enum HourPass:Int,CaseIterable,Sendable {
    case commands=1,weather,streets,hydrology,environment,events,utilities,relief,land,routines,tourism,trade,routing,avoidance,mobility,emissions,budget,audit
}
struct Schedule:Sendable {
    static let standard=Result{try Schedule()}
    let waves:[[HourPass]]
    init()throws{
        let graph=try Spec.read("tick",as:FelicityContracts.Plan.self)
        let plan=try graph.waves()
        waves=try plan.map{wave in try wave.map{label in
            guard let n=Int(label.dropFirst()),let pass=HourPass(rawValue:n) else{throw Violation("malformedSchedule")}
            return pass
        }}
        guard waves.flatMap({$0}).count==HourPass.allCases.count else{throw Violation("malformedSchedule")}
    }
}
struct PassTimes:Sendable {
    var elapsed=Array(repeating:Double.zero,count:HourPass.allCases.count)
    var completed:UInt32=0
    var total:Double{elapsed.reduce(0,+)}
    var valid:Bool{completed==(1<<HourPass.allCases.count)-1}
    mutating func record(_ p:HourPass,_ start:Double){
        completed |= 1<<(p.rawValue-1)
        elapsed[p.rawValue-1]+=(CACurrentMediaTime()-start)*1000
    }
}
struct HourResult:Sendable {
    var timings=PassTimes()
    var rebuild=false
}
extension Town {
    mutating func venueTickets()->Int64 {
        if let event=market.performance,let start=market.festival,
           hour<start+event.kind.duration,eventVenue(event)==nil {
            market.finishEvent(.eventInterrupted)
        }
        if let event=market.performance,event.kind == .orbitalLaunch,event.launched != true,
           let start=market.festival,hour>=start {
            guard let i=lots.firstIndex(where:{$0.id==event.venue}),event.kind.capacity(lots[i])>0,
                  lots[i].stock[.launchService,default:0]>0 else {
                market.finishEvent(.eventInterrupted)
                return 0
            }
            lots[i].stock[.launchService,default:0]-=1
            lots[i].inventory=lots[i].stock.values.reduce(0,+)
            exchange.consumed+=1
            // The satellite customer's contract and the spectator gate
            // receipts are different transactions.
            lots[i].visitorSales=(lots[i].visitorSales ?? 0)+Product.launchService.value
            market.performance?.launched=true
        }
        var nights = 0
        let income = market.update(&lots,hour,population,happiness,climate:environment,links:gateways,
                                   lines:lines,roomNights:&nights)
        exchange.consumed += nights
        return income
    }

}
extension City {
    @discardableResult
    mutating func advanceClock(_ streets:StreetGraph,stepSeconds:Float=0,network:Network?=nil,secondsPerHour:Float?=nil)throws->HourResult {
        // Reserve a private register before posting the first charge of the hour.
        guard people.prepareMutation() else{throw Violation("capacity")}
        let schema=try Schedule.standard.get()
        var book=CivicJournal(),report=HourResult()
        let oldPopulation=people.count,oldNet=census.net
        let initialLive=town.liveConcertVenue
        let oldGrant=town.granted
        for wave in schema.waves {
            for stage in wave {
                let start=CACurrentMediaTime()
                switch stage {
                case .commands:
                    guard town.hour<49_999_999,oldNet==oldPopulation else{throw Violation("populationDrift")}
                    postTravelExpenses()
                    ingestReceipts()
                    settleOrders()
                    syncShifts()
                    town.hour+=1
                case .weather:
                    if town.environment.zone==nil && town.environment.climateSeed==nil {
                        town.environment.zone=land.region.sheet.manifest.effectiveClimate
                        town.environment.climateSeed=land.region.sheet.manifest.seed
                    }
                    town.environment.advance(hour:town.hour,lots:town.lots,population:town.population,demand:town.demand)
                case .streets:
                    guard streets.nodes.count==streets.routing.vertex.count,town.lots.count<=Town.lotLimit else{throw Violation("invalidRoute")}
                    if town.clearAbandoned()>0 {validateTrips(streets);book.newStructures=true}
                    if let network,town.developSites(network,streets,land:land)>0 {book.newStructures=true}
                    if town.lots.contains(where:{$0.born+3==town.hour}) {book.newStructures=true}
                case .hydrology:
                    try regulateWater()
                case .environment:
                    try town.environment.transport(town.lots,land:land,graph:streets,hour:town.hour,traffic:town.fieldTraffic ?? traffic.counts,fire:town.market.alert,policy:EnvironmentalPolicy(town))
                case .events:
                    if scriptHazard() {book.newStructures=true}
                    if advanceHazards() {book.newStructures=true}
                    if town.advanceFires(on:land) {book.newStructures=true}
                case .utilities:
                    let demand=currentPhones()
                    try town.assess(streets,land:land,demand:demand)
                    applyIntakes()
                case .relief:
                    try departments(streets,book:&book)
                    try operateCampuses(&book)
                    admitAudience(&book)
                    admitClubs(&book)
                case .land:
                    town.advanceSpecialties(streets,&book)
                    town.reviewHiring(traffic.running)
                    try town.occupancy(&book,streets:streets,people:people)
                case .routines:
                    guard reconcilePeople(streets,advance:true,insideTick:true,book:&book) else{throw Violation("populationDrift")}
                    scheduleCampusTravel()
                    eventTrips()
                    clubTrips()
                case .tourism:
                    town.surveyStreets(streets,beginHour:true)
                    town.serviceBikes()
                    town.recordOutlook(streets,advance:true)
                    book.tickets=town.venueTickets()
                case .trade:
                    town.portOperations(land:land,book:&book)
                    town.businesses(&book,graph:streets,individuals:true,surface:land.region.surface,source:land.region.sheet.manifest.seed)
                case .routing:
                    let next=traffic.nextVehicle ?? 0
                    scheduleTraffic(streets,secondsPerHour:secondsPerHour)
                    holdPassengers(since:next)
                    deploy(streets)
                    flyTrafficPatrol(streets)
                    serveOrders(streets)
                    syncShifts()
                case .avoidance:
                    if stepSeconds>0 {tickTraffic(stepSeconds,streets)}
                    else{traffic.countVehicles()}
                case .mobility:
                    try allocateMobility(streets)
                    dispatch(streets)
                    try refreshMobile(streets)
                case .emissions:
                    var measured=traffic.counts
                    for (id,value) in traffic.roadVolumes ?? [:] {measured[id,default:0]+=value/22}
                    town.fieldTraffic=measured
                case .budget:
                    try town.close(book,households:census.settlement,land:land,travel:traffic.statistics.charged)
                case .audit:
                    guard census.net==people.count,town.population==people.count,census.settlement?.residual==0,
                      town.closing?.residual==0,town.reports?.residual==0,traffic.statistics.err==0,
                      oldGrant==0 || town.granted==oldGrant,
                      town.publicWorks?.statistics.residual==0,
                      let market=town.exchange.posted,market.residual==0,market.domesticResidual==0,market.customerResidual==0,
                      market.industryPayroll+market.publicPayroll==census.settlement?.income,
                      town.estates.allSatisfy({$0.medicine?.latest?.valid ?? true}),town.deliveryBalanced,traffic.cabBalanced,town.exchange.balance==town.exchange.stock(town.lots) else{throw Violation("simulationAudit")}
                    publishNews(grant:town.granted-oldGrant)
                    decor.evaluate(town)
                }
                report.timings.record(stage,start)
            }
        }
        guard report.timings.valid else{throw Violation("malformedSchedule")}
        report.rebuild=book.newStructures || initialLive != town.liveConcertVenue
        return report
    }
}
extension Traffic {
    mutating func countVehicles(){
        counts.removeAll(keepingCapacity:true)
        for m in running where m.travelsOnRoad && m.kind != 4 {counts[m.road,default:0]+=1}
    }
}
/// One owner publishes a complete water/mobility/economy epoch. All frame draws
/// and saves retain the old committed state until a matching revision is returned.
struct Advance:Sendable {
    var state:City
    var geometry:Geometry?
    var report:HourResult?
    var cpu:Double=0
    var waterSteps=0
}
actor SimulationWorker {
    let solver:Solver
    init(_ solver:Solver){self.solver=solver}
    static let quantum=1.0/Double(CityCalendar.ticksPerSecond)
    func process(city:City,world:BuiltWorld,steps:Int,auditStride:Int?=nil)async throws->Advance {
        let start=CACurrentMediaTime(),limit=city.calendar.remaining(at:auditStride ?? city.calendar.rate.rawValue)
        guard steps>0,steps<=min(25,limit) else{throw Violation("capacity")}
        let floor=world.geometry.floor
        async let hydro=solver.step(floor.heights,city.land.water,steps:steps)
        async let regional=solver.stepOuter(floor,city.land.outerWater,steps:steps)
        let step=Float(Self.quantum)
        var state=city
        // Water can run as one GPU batch. Departures and settlement must
        // still see the same sequence of calendar ticks at every multiplier.
        // Only the final tick can close an hour (checked against limit above).
        var close=false
        for _ in 0..<steps {
            let prior=state.calendar.within/City.radioInterval
            close=state.calendar.advance(1,at:auditStride)
            if !close {
                state.tickTraffic(step,world.streets)
                if state.calendar.within/City.radioInterval != prior {
                    try state.refreshMobile(world.streets)
                }
            }
        }
        state.land.water=try await hydro
        state.land.outerWater=try await regional
        state.tick+=UInt64(steps)
        var next:Geometry?
        var report:HourResult?
        if close {
            report=try state.advanceClock(world.streets,stepSeconds:step,network:world.net,secondsPerHour:auditStride.map{3600/Float($0)})
            if report?.rebuild==true {next=try Geometry(state,net:world.net)}
        }
        return Advance(state:state,geometry:next,report:report,cpu:(CACurrentMediaTime()-start)*1000,waterSteps:steps)
    }
}
