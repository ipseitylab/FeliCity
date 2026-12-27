import Foundation
import Testing
import simd
import CivicCore
@testable import Felicity

@Test func combustionClassesAndPrivateSlotsMatch() {
    for id in 1...4096 {
        let asset=VehicleModel.owner(id)
        #expect(UInt32(FleetClass.household.bit(asset.power))==fel_owner_fuel(UInt32(id)))
    }
    var law=TrafficLaw(),local=TrafficLaw()
    law[.household] = .excludeCombustion
    local[.freight] = .electricOnly
    let applied=local.applying(law)
    #expect(applied.denies(.household,power:.fuelDrive))
    #expect(!applied.denies(.household,power:.hybridDrive))
    #expect(applied.denies(.freight,power:.hybridDrive))
    #expect(!applied.denies(.freight,power:.batteryDrive))
    #expect(!applied.denies(.bus,power:.fuelDrive))
    #expect(!law.denies(.freight,power:.fuelDrive))
    #expect(TrafficLaw.fleet(.electricOnly).valid)
}
@Test func emptyDistrictBrushPersistsAndAffectsFutureLots()throws {
    var lab=try MotorLab([.apartment,.retail])
    var town=lab.city.town
    town.districts.append(District(name:"Southbank"))
    let origin=V2(145,42)
    let changed=try town.adjustDistrict(4,at:origin,radius:64,territory:lab.city.land.territory)
    #expect(changed.sites.isEmpty && !changed.cells.isEmpty)
    let net=try Network(lab.city.plan)
    let proposal=town.proposal([142,19],asset:BuildingAsset(.retail,.local),district:0,net:net,
                               streets:lab.graph,land:lab.city.land)
    #expect(proposal.lot.district==4)
    changed.apply(&town,reverse:true)
    #expect(town.jurisdiction(origin,fallback:1)==1)
    changed.apply(&town,reverse:false)
    #expect(town.jurisdiction(origin,fallback:1)==4)
    var law=TrafficLaw();law[.freight] = .excludeCombustion
    town.districts[4].traffic=law
    town.council=CouncilPolicy(green:true,freeTransit:true,talent:.innovationGrant)
    lab.city.town=town
    let url=FileManager.default.temporaryDirectory.appendingPathComponent("wards-\(UUID().uuidString).fel")
    defer{try? FileManager.default.removeItem(at:url)}
    try WorldFile.write(lab.city,to:url)
    let c=try WorldFile.read(url)
    #expect(c.town.zoning==town.zoning)
    #expect(c.town.law(4)==law && c.town.cityPolicy==town.cityPolicy)
    #expect(c.town.gratis(3) && c.town.eco(2))
}
@Test func restrictedCorridorReroutesMembersAndFreight()throws {
    var plan=Plan()
    let land=flatLab(),street=Section.preset(.avenue)
    for z:Float in [0,155]{try plan.make(.straight,[[-436,z],[436,z]],street,land)}
    for x:Float in [-181,182]{try plan.make(.straight,[[x,-135],[x,330]],street,land)}
    let graph=StreetGraph(plan,try Network(plan))
    var town=Town()
    _=try town.adjustDistrict(2,at:.zero,radius:45,territory:land.territory)
    var law=TrafficLaw()
    law[.household] = .excludeCombustion;law[.freight] = .electricOnly
    town.districts[2].traffic=law
    let p=graph.policies(town)
    let a=try #require(graph.closest([-363,0])),b=try #require(graph.closest([381,0]))
    var diesel=TravelProfile()
    let eligible=p.restrict(&diesel,mode:.household,power:.fuelDrive)
    #expect(eligible && !diesel.avoidRuns.isEmpty)
    var hybrid=TravelProfile()
    _=p.restrict(&hybrid,mode:.household,power:.hybridDrive)
    let original=try #require(graph.drive(a,b,profile:hybrid))
    let detour=try #require(graph.drive(a,b,profile:diesel))
    #expect(original.roads==[1])
    #expect(detour.roads.contains(2) && detour.seconds>original.seconds)
    let roads=ServiceRoads(graph,town)
    let x=Int(graph.routing.vertex[a]),y=Int(graph.routing.vertex[b])
    let table=try #require(graph.carriers.table(graph,rules:[:],user:.freightTruck,targets:[Int32(y)]))
    let regular=try #require(table.route(x,y,roads))
    let rerouted=try #require(table.route(x,y,roads,fuel:UInt32(FleetClass.freight.bit(.hybridDrive))))
    #expect(rerouted.metres>regular.metres && rerouted.roads(graph).contains(2))
}
@Test func subsidyPaysRealQualifiedArrivalsAndSharingTapers()throws {
    var lab=try MotorLab([.apartment,.office])
    lab.city.town.lots[0].residents=0
    lab.city.town.lots[0].reliability=1;lab.city.town.lots[0].quality=1
    lab.city.town.reconcile()
    _=lab.city.reconcilePeople(lab.graph)
    var reference=lab.city.town
    var standard=CivicJournal()
    try reference.occupancy(&standard)
    lab.city.town.council=CouncilPolicy(talent:.talentWelcome)
    let n=lab.city.town.lots[0].standardHomes
    let initial=lab.city.census.serial
    var results=0
    for _ in 0..<6 {
        lab.city.town.hour+=1
        var book=CivicJournal()
        try lab.city.town.occupancy(&book)
        let row=try #require(lab.city.town.attraction)
        #expect(row.expense*24==book.extra)
        if results==0 {#expect(lab.city.town.population>reference.population)}
        results+=row.recruited
        let ok=lab.city.reconcilePeople(lab.graph,advance:true)
        #expect(ok)
        try lab.city.town.close(book,households:lab.city.census.settlement,land:lab.city.land)
        #expect(lab.city.town.closing?.residual==0)
    }
    let before=lab.city.town.lots[0].residents
    #expect(results>0 && before>n)
    #expect(before<=n+max(1,n*15/100))
    let sponsored=lab.city.people.filter{p in p.number>initial && lab.city.people.events(p.number).contains(where:{$0.type==19})}
    #expect(sponsored.count==results)
    #expect(sponsored.allSatisfy{$0.degree>=3})
    lab.city.town.council?.talent = .standardGrowth
    var stop=CivicJournal()
    try lab.city.town.occupancy(&stop)
    #expect(lab.city.town.lots[0].residents>=before-max(1,n/38))
    #expect(lab.city.town.lots[0].housing>=lab.city.town.lots[0].residents)
    #expect(stop.extra==0)
}
@Test func fullSharedHomesKeepTheSameResidentsAndOnlyPayRentSupport()throws{
    for plan in [TalentPlan.skillsPilot,.innovationGrant,.talentWelcome] {
        var lab=try MotorLab([.tower,.apartment,.mixed])
        lab.city.town.council=CouncilPolicy(talent:plan)
        var town=lab.city.town
        for i in town.lots.indices {
            town.lots[i].quality=0.97
            town.lots[i].reliability=1
        }
        for _ in 0..<12 {
            var bill=CivicJournal();try town.occupancy(&bill);town.hour+=1
        }
        lab.city.town=town
        let synced=lab.city.reconcilePeople(lab.graph)
        #expect(synced)
        let ids=lab.city.people.map(\.number)
        let population=town.population
        #expect(population>town.lots.reduce(0){$0+$1.standardHomes})
        for _ in 0..<72 {
            var bill=CivicJournal()
            try lab.city.town.occupancy(&bill)
            let report=try #require(lab.city.town.attraction)
            #expect(report.recruited==0 && report.grants==0 && report.support>0)
            #expect(bill.extra==report.support*24 && lab.city.town.population==population)
            let ok=lab.city.reconcilePeople(lab.graph)
            #expect(ok && lab.city.people.map(\.number)==ids)
            lab.city.town.hour+=1
        }
    }
}
@Test func lowerIncentivesOnlyWindDownExcessLeases()throws{
    var t=try MotorLab([.tower]).city.town
    t.lots[0].quality=1;t.lots[0].reliability=1
    t.council=CouncilPolicy(talent:.talentWelcome)
    var bill=CivicJournal()
    for _ in 0..<6 {try t.occupancy(&bill)}
    let before=t.population
    t.council?.talent = .skillsPilot
    for _ in 0..<36 {
        let current=t.population
        try t.occupancy(&bill)
        #expect(t.population<=current && t.attraction?.grants==0)
        #expect(t.population>=t.lots[0].standardHomes+t.lots[0].extraPlaces(.skillsPilot))
    }
    #expect(t.population<before)
}
