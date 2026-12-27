import Foundation
import simd
import Testing
import CivicCore
@testable import Felicity

@Test func multiVoltageBottleneck()throws{
    var grid=RoutingGrid()
    grid.count=3
    grid.ducts=[
        FelConduit(u:0,v:1,road:1,length:120,high:25000,low:0,water:0,sewer:0,heat:0,data:0),
        FelConduit(u:1,v:2,road:2,length:90,high:0,low:5000,water:0,sewer:0,heat:0,data:0)]
    var p=UtilityPass(grid)
    p.values[0].generation=16000;p.values[2].ordinary=9000
    try p.execute(grid,.electricity)
    #expect(p.audit.used==0 && p.audit.unserved>0)
    p.values[1].transformer=7000
    p.values[2].essential=3200
    try p.execute(grid,.electricity)
    #expect(p.values[2].priorityMet==3200)
    #expect(p.values[2].served>1500 && p.values[2].served<1800)
    #expect(p.values[1].transformed==5000)
    #expect(p.audit.residual==0 && p.audit.lost>0)
    #expect(p.audit.constrained==1)
    p.values[1].transformer=1700
    try p.execute(grid,.electricity)
    #expect(p.values[2].priorityMet<1700 && p.values[2].served==0)
    #expect(p.values[2].pressure<0.17)
}
@Test func pipeCrossFeedingAndTrade()throws{
    var grid=RoutingGrid();grid.count=4
    for (i,j,a) in [(0,1,9000),(0,2,1600),(1,3,1200),(2,3,2800)] {
        grid.ducts.append(FelConduit(u:Int32(i),v:Int32(j),road:1,length:40,high:0,low:0,water:Int64(a),sewer:0,heat:0,data:0))
    }
    var p=UtilityPass(grid)
    p.values[0].local=10_000;p.values[3].ordinary=4800
    try p.execute(grid,.drinking)
    #expect(p.audit.generated==2800 && p.audit.used>2790)
    #expect(p.audit.residual==0)
    let original=p.values[3].pressure
    p.values[2].external=2000
    try p.execute(grid,.drinking)
    #expect(p.audit.imported==1200 && p.values[3].pressure>original)
    #expect(p.audit.residual==0)
    p.values[3].ordinary=1200
    try p.execute(grid,.drinking)
    #expect(p.audit.imported==0 && p.audit.used==1200)
}
@Test func realSurfaceDrawAndEffluent()throws {
    var c=try City.start(sample:false)
    let point=V2(52,0)
    let cell=Land.index(point)
    c.land.water[cell]=V4(1.6,0,0,0)
    try c.plan.make(.straight,[[-350,-188],[-350,185]],Section(),c.land)
    let g=StreetGraph(c.plan,try Network(c.plan))
    let usages:[Use]=[.power,.waterworks,.waterworks,.treatment,.tower,.tower,.tower,.tower]
    for (i,u) in usages.enumerated(){
        var l=Lot(id:i+1,kind:u,center:V2(-366,-115+Float(i)*33),tangent:[0,1],road:1,index:i*6,district:0,born:-2)
        if u == .waterworks {l.plant=Engineering(intake:.pump,tap:point)}
        if u == .treatment {l.plant=Engineering(treatment:.ecoFilter,tap:V2(72,0))}
        if u == .tower {l.residents=255}
        c.town.lots.append(l)
    }
    c.town.nextID=usages.count+1
    c.town.reconcile()
    let original=c.land.water[cell]
    var managed=c
    OrdinanceEdit.environment(nil,[],[.effluentCleanup]).apply(to:&managed.town)
    try managed.town.step(g,land:managed.land)
    managed.applyIntakes()
    try c.town.step(g,land:c.land)
    let meter=try #require(c.town.reports)
    #expect(meter.pumped>0 && meter.well==0 && meter.flushed>0)
    #expect(meter.residual==0 && meter.bands.allSatisfy{$0.residual==0})
    c.applyIntakes()
    let volume=Double(original.x-c.land.water[cell].x)*16
    #expect(abs(volume-Double(meter.pumped)/1e6)<0.00001)
    let outfall=Land.index(V2(72,0))
    let base=c.land.water[outfall],treated=managed.land.water[outfall]
    #expect(base.w>0 && treated.x==base.x)
    #expect(abs(treated.w/base.w-Abatement.effluentCleanup.residual)<0.001)
    let new=c.land.water[cell]
    c.applyIntakes()
    #expect(c.land.water[cell]==new && new.x>=0)
    c.land.water[cell].x=0.032
    try c.town.step(g,land:c.land)
    let second=try #require(c.town.reports)
    #expect(second.pumped<=112_001)
    #expect(c.town.lots.last!.delivery!.water<0.1)
}
@Test func fieldAdvectionAndAcousticShield()throws {
    var c=try City.start(sample:false)
    let f=V2(-3616,-3424)
    let other=V2(-2900,-3900)
    let source=Lot(id:1,kind:.works,center:f,tangent:[0,1],road:1,index:1,district:0,born:-5,workers:60)
    let receiver=Lot(id:2,kind:.park,center:other,tangent:[0,1],road:1,index:2,district:0,born:-2)
    var graph=StreetGraph(c.plan,try Network(c.plan))
    c.town.environment.autoClimate=false;c.town.environment.wind=V2(1,0)
    c.town.environment.windspeed=14
    var base=c.town.environment,screened=base
    for i in 0..<12 {
        graph.emissions=[RoadEmission(road:1,at:f,attenuation:0,meters:64,designSpeed:1.6)]
        try base.transport([source,receiver],land:c.land,graph:graph,hour:i+2,traffic:[1:200],fire:nil)
        graph.emissions[0]=RoadEmission(road:1,at:f,attenuation:0.85,meters:64,designSpeed:1.6)
        try screened.transport([source,receiver],land:c.land,graph:graph,hour:i+2,traffic:[1:200],fire:nil)
    }
    #expect(base.at(f)>base.at(other))
    #expect(base.at(f+V2(64,0))>base.at(f-V2(64,0))*1.5)
    #expect(screened.local(f).soundLevel<base.local(f).soundLevel)
    #expect(base.local(f).pollution.y>0 && base.local(f).pollution.z>0)
    #expect(base.fields!.cells.allSatisfy{$0.valid})
    c.town.environment=base
    let url=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
    defer{try? FileManager.default.removeItem(at:url)}
    try WorldFile.write(c,to:url)
    let read=try WorldFile.read(url)
    #expect(read.town.environment==base)
}
@Test func autoGalleryLinksDisconnectedFrontagesAndPreservesRoadIsolation()throws{
    let land=flatLab()
    var plan=Plan()
    var legacy=Section.preset(.street)
    legacy.ducts=Conduits(high:170000,low:0,diameter:0,drain:0,thermal:0,fibre:0)
    try plan.make(.straight,[[-380,-235],[-10,-235]],legacy,land)
    try plan.make(.straight,[[-207,18],[184,18]],Section.preset(.avenue),land)
    try plan.make(.straight,[[255,215],[511,215]],Section.preset(.street),land)
    let g=StreetGraph(plan,try Network(plan))
    let grid=g.routing
    let a=try #require(grid.address(g.closest([-100,-235])))
    let b=try #require(grid.address(g.closest([398,215])))
    #expect(g.component[1] != g.component[3])
    #expect(grid.links.count==2 && grid.trunkMetres>900 && grid.links==RoutingGrid(g).links)
    #expect(legacy.pipes.high==170000 && legacy.pipes.low>0 && legacy.pipes.thermal>0)
    for band in UtilityBand.allCases{
        var pass=UtilityPass(grid)
        pass.values[b].ordinary=10000
        try pass.execute(grid,band)
        #expect(pass.audit.used==0)
        pass.values[a].local=30000
        try pass.execute(grid,band)
        #expect(pass.audit.used==10000 && pass.audit.residual==0)
        #expect(pass.edges.contains{$0 != 0})
    }
    for style in [Section.preset(.slip),.preset(.freeway),.preset(.rail)] {
        let duct=style.pipes
        #expect(duct.high>0 && duct.low>0 && duct.fibre>0 && duct.thermal>0 && duct.diameter>0 && duct.drain>0)
    }
}
