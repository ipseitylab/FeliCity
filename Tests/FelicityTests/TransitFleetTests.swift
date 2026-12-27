import simd
import Foundation
import Testing
@testable import Felicity

private func maximumSpeed(_ body:TransitBody,limit:Int?=nil)throws->Float {
    let terrain=flatLab()
    var p=Plan()
    let track=(0...2400).map{V3(Float($0)*6-7200,3.5,77)}
    p.add(track,Section.preset(.rail))
    let graph=StreetGraph(p,try Network(p))
    var line=Line(id:3,mode:.train,stops:[[-6970,77],[6970,77]])
    line.fleet=LineFleet(vehicle:body)
    var world=City(land:terrain,plan:p,town:Town(sandbox:true))
    world.town.lines=[line]
    if let limit {world.town.rules[1]=Control(speed:limit)}
    world.dispatch(graph)
    let start=try #require(world.traffic.running.first)
    #expect(start.model==body.rollingStock)
    #expect(start.guide?.user == .train)
    var peak:Float=0
    for _ in 0..<590 {
        world.tickTraffic(1,graph)
        guard let train=world.traffic.running.first else{break}
        peak=max(peak,train.rate*3.6)
    }
    #expect(world.traffic.arrivals==1)
    return peak
}
@Test func trainCruiseAndTrackLimitsArePhysical()throws {
    let slow=try maximumSpeed(.commuter)
    let a=try maximumSpeed(.fast250)
    let b=try maximumSpeed(.fast300)
    let c=try maximumSpeed(.fast300,limit:110)
    let local=try maximumSpeed(.standard120)
    let d=try maximumSpeed(.fast350)
    let highLimit=try maximumSpeed(.fast350,limit:250)
    print("Operating peaks km/h",local,slow,a,b,d,c,highLimit)
    #expect((119...121).contains(local))
    #expect((349...351).contains(d))
    #expect((249...251).contains(highLimit))
    #expect((159...161).contains(slow))
    #expect((249...251).contains(a))
    #expect((299...301).contains(b))
    #expect((109...111).contains(c))
}
@Test func curvesAndStopsBoundLineSpeed() {
    let trip=Journey(points:[[0,0,0],[0,0,4000],[0,0,4050],[50,0,4050],[500,0,4050]],roads:[1],seconds:60,stops:[4])
    let envelope=OperatingCurve(trip,stock:.rapid300,speed:300/3.6,stockBody:.fast300)
    #expect(envelope.maximum(2,1)<9)
    #expect(envelope.maximum(1,1)>envelope.maximum(2,1))
    #expect(envelope.maximum(1,0)>75)
    #expect(envelope.maximum(4,1)<0.45)
}
@Test func depotControlsTaxiAndBusAtSource()throws{
    var lab=try MotorLab([.station,.taxiStand,.apartment])
    lab.city.town.lots[0].fleet=FleetSelection(enabled:[.coachDuty:[.link16]])
    lab.city.town.lots[1].fleet=FleetSelection(enabled:[.taxiDuty:[.lagoon]])
    var bus=Line(id:4,mode:.bus,stops:[[-360,0],[81,0],[405,0]])
    bus.fleet=LineFleet(depot:1)
    var taxi=Line(id:5,mode:.taxi,stops:[[-280,0],[250,0]])
    taxi.fleet=LineFleet(depot:2)
    lab.city.town.lines=[bus,taxi]
    lab.city.town.prepareTransit()
    lab.city.dispatch(lab.graph)
    let cars=lab.city.traffic.running
    let b=try #require(cars.first{$0.line==4}),v=try #require(cars.first{$0.line==5})
    #expect(b.model == .link16 && b.look == .civicTransit)
    #expect(v.model == .lagoon && v.look == .cityTaxi)
    #expect(v.guide?.user == .taxiCab)
    #expect(b.dimensions.x==16 && lab.city.town.lines[0].seatCount==116)
    #expect(TransitBody.feeder8.seats<TransitBody.cityBus.seats)
}
@Test func packedAutomotiveSurfacesRetainDetails()throws {
    for model in VehicleModel.allCases {
        for level in 0...3 {
            let mesh=CoachMesh(model,lod:level)
            #expect(!mesh.vertices.isEmpty && mesh.vertices.count%3==0)
            let ok=mesh.vertices.allSatisfy{v in
                let copy=PackedCarVertex(v).unpacked
                return v.point.w==copy.point.w && v.normal.w==copy.normal.w &&
                    simd_distance(v.point.xyz3,copy.point.xyz3)<0.00045 &&
                    dot(v.normal.xyz3,copy.normal.xyz3)>0.99994
            }
            #expect(ok,"\(model.rawValue) LOD \(level)")
        }
    }
}
@Test func pinnedTransitModelSurvivesDepotAndOrdinanceChanges()throws{
    let lab=try MotorLab([.station,.taxiStand,.apartment])
    var t=lab.city.town
    var bus=Line(id:1,mode:.bus,stops:[[-305,0],[302,0]])
    bus.fleet=LineFleet(seats:78,depot:1,vehicle:.cityBus)
    t.lines=[bus]
    t.lots[0].fleet=FleetSelection(enabled:[.coachDuty:[.link16]])
    t.prepareTransit(graph:lab.graph)
    #expect(t.lines[0].dispatches==nil)
    #expect(t.allocation(t.lines[0],seed:0).issue == .serviceNoOverlap)
    #expect(t.lines[0].fleet==bus.fleet && t.lines[0].seatCount==VehicleModel.city12.passengerLimit)
    t.lots[0].fleet=FleetSelection(enabled:[.coachDuty:[.city12]])
    var law=TrafficLaw()
    law[.bus] = .electricOnly
    t.council=CouncilPolicy(law:law)
    t.prepareTransit(graph:lab.graph)
    #expect(t.allocation(t.lines[0],seed:0,graph:lab.graph).issue == .serviceLaw)
    #expect(t.lines[0].dispatches==nil)
    var automatic=bus;automatic.id=2
    automatic.fleet=LineFleet(depot:1)
    t.lines.append(automatic)
    t.prepareTransit(graph:lab.graph)
    #expect(t.lines[1].body == .batteryBus)
    #expect(t.lines[1].dispatches != nil)
    #expect(t.lines[1].fleet?.vehicle==nil)
    t.council=nil
    t.prepareTransit(graph:lab.graph)
    #expect(t.lines[0].fleet==bus.fleet && t.lines[0].body == .cityBus)
    #expect(t.lines[1].body == .cityBus)
    #expect(t.lines.allSatisfy{$0.dispatches != nil})
}
@Test func fleetQuantizationKeepsAnimationAndOuterTiles() {
    let p=SIMD4<Int64>(70003,-1041,3168,8)
    let q=SIMD4<Int64>(70009,-1035,3174,8)
    let r=SIMD4<Int64>(70004,-1040,3169,8)
    #expect(PackedCarVertex.collapsed(p,q,r,articulated:false))
    #expect(!PackedCarVertex.collapsed(p,q,r,articulated:true))
    let hinge=SIMD4<Int64>(70003,-1041,3168,22)
    #expect(!PackedCarVertex.collapsed(p,q,hinge,articulated:false))
    #expect(PackedCarVertex.collapsed(p,q,p,articulated:true))
    for point in [V3(35.96,4.13,-32.61),V3(-36.967,2.821,31.723),V3(-16.007,20.75,38.66)] {
        let v=CoachVertex(point:V4(point,2200),normal:V4(0,1,0,13))
        let grid=PackedCarVertex(v).gridPoint
        #expect(grid.w==21)
        for j in 0...2 {#expect(grid[j]==Int64((point[j]*2048).rounded()))}
    }
}
