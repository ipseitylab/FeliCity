import Foundation
import Testing
import simd
@testable import Felicity

@Test func roadRestrictions()throws {
  let flat=Land(bed:Array(repeating:4,count:Land.count),water:Array(repeating:.zero,count:Land.count))
  var plan=Plan()
  try plan.make(.straight,[[-200,0],[200,0]],Section(),flat)
  try plan.make(.straight,[[0,-200],[0,200]],Section(),flat)
  let net=try Network(plan),g=StreetGraph(plan,net)
  let a=try #require(g.closest([-120,0])),b=try #require(g.closest([0,120]))
  let u=g.nodes[a].road,v=g.nodes[b].road
  let normal=try #require(g.route(a,b))
  #expect(normal.roads==[u,v])
  var rule=Control(speed:15,signal:true,toll:600)
  let slow=try #require(g.route(a,b,control:[u:rule]))
  #expect(slow.seconds>normal.seconds)
  rule.allowTrucks=false
  #expect(g.route(a,b,control:[u:rule],truck:true)==nil)
  #expect(g.route(a,b,control:[u:rule],walk:true) != nil)
  rule.blockedTurns.insert(v)
  #expect(g.route(a,b,control:[u:rule])==nil)
  #expect(g.route(a,b,closures:[v])==nil)
}
@Test func alderSaveAndBlackout()throws {
  var c=try City.alder()
  let file=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
  defer{try? FileManager.default.removeItem(at:file)}
  let net=try Network(c.plan),g=StreetGraph(c.plan,net)
  c.town.rules[1]=Control(speed:60,signal:true,toll:130,blockedTurns:[2,4])
  try WorldFile.write(c,to:file)
  let restored=try WorldFile.read(file)
  #expect(restored.town.lots==c.town.lots)
  #expect(restored.town.funds==c.town.funds)
  #expect(restored.town.rules==c.town.rules)
  #expect(c.town.population>1000 && c.town.employed>1000)
  let previous=c.town.population
  c.town.lots.removeAll{$0.kind == .power || $0.kind == .solar}
  for _ in 0..<10 {try c.town.step(g,land:c.land)}
  #expect(c.town.population<previous && c.town.load>0 && c.town.power==0)
  #expect(c.town.lots.allSatisfy{$0.reliability==0})
}
@Test func fiscalCrossoverInSimulation()throws {
  var town=Town()
  for i in 1...40 {
    var block=Lot(id:i,kind:.tower,center:[Float(i)*20,0],tangent:[1,0],road:1,index:i,district:0,born:0)
    block.residents=i==40 ? 54:255
    town.lots.append(block)
  }
  town.nextID=41;town.reconcile()
  #expect(town.population==9999 && town.unlimited)
  try town.pay(1000000)
  town.lots[39].residents=55;town.reconcile()
  #expect(!town.unlimited && town.balance==50_000_000)
  try town.pay(20000)
  town.lots[39].residents=54;town.reconcile()
  try town.pay(12345)
  town.lots[39].residents=55;town.reconcile()
  #expect(!town.unlimited && town.balance==49_980_000)
  try town.validate()
}
@Test func economyAndTraffic()throws {
  var c=try City.alder()
  let g=StreetGraph(c.plan,try Network(c.plan))
  #expect(c.census.net==c.people.count && c.people.count==c.town.population)
  #expect(Set(c.people.map(\.number)).count==c.people.count)
  #expect(c.town.exchange.stock(c.town.lots)==c.town.exchange.balance)
  for i in 0..<48 {
    try c.town.step(g,land:c.land)
    c.reconcilePeople(g,advance:true)
    if i%4==0 {c.traffic.schedule(&c.town,people:c.people,net:g)}
    for _ in 0..<15 {c.traffic.advance(0.1,town:&c.town,net:g)}
    #expect(c.town.exchange.stock(c.town.lots)==c.town.exchange.balance)
    #expect(c.town.population==c.census.net)
    #expect(c.town.employed==c.town.lots.reduce(0,{$0+$1.workers}))
  }
  #expect(c.traffic.arrivals>0 && c.town.exchange.produced>0)
  #expect(c.people.contains{$0[7]>0})
  let file=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
  defer{try? FileManager.default.removeItem(at:file)}
  try WorldFile.write(c,to:file)
  let restored=try WorldFile.read(file)
  #expect(restored.people==c.people)
  #expect(restored.traffic.running.map(\.position)==c.traffic.running.map(\.position))
  #expect(restored.traffic.parked.count==c.traffic.parked.count)
  #expect(restored.town.environment==c.town.environment)
  #expect(restored.town.exchange.incoming==c.town.exchange.incoming)
}
@Test func localFactory()throws {
  var c=try City.alder()
  let g=StreetGraph(c.plan,try Network(c.plan))
  let i=try #require(c.town.lots.firstIndex{$0.kind == .works})
  c.town.lots[i].output = .electronics
  c.town.lots[i].stock=[.metal:12,.plastic:8]
  c.town.lots[i].reliability=1;c.town.lots[i].workers=24
  var e=Commerce()
  e.imports=false
  var sites=[c.town.lots[i]]
  e.process(&sites,graph:g,hour:5)
  #expect(e.stock(sites)==20)
  #expect(sites[0].stock[.electronics]==4)
  #expect(sites[0].stock[.metal]==10)
  #expect(sites[0].stock[.plastic]==6)
}
@Test func serviceAndDisaster()throws {
  var c=try City.alder()
  let g=StreetGraph(c.plan,try Network(c.plan))
  let r=try #require(c.plan.roads.first{$0.section.kind == .street && $0.path.count>10})
  let stops=[r.path[1].plane,r.path[r.path.count/2].plane,r.path[r.path.count-2].plane]
  var line=Line(id:1,mode:.bus,stops:stops)
  #expect(line.journey(g,c.town,c.land,reverse:false) != nil)
  line.mode = .train
  #expect(line.journey(g,c.town,c.land,reverse:false)==nil)
  line.mode = .ferry
  #expect(line.journey(g,c.town,c.land,reverse:false)==nil)
  line.mode = .bus
  c.traffic=Traffic()
  c.town.lines.append(line)
  c.town.lineID=2
  c.dispatch(g)
  #expect(c.traffic.running.first?.kind==2)
  c.town.emergency(.earthquake,at:c.town.lots[0].center,radius:110)
  #expect(c.town.lots[0].damaged)
  let f=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
  defer{try? FileManager.default.removeItem(at:f)}
  try WorldFile.write(c,to:f)
  let read=try WorldFile.read(f)
  #expect(read.town.market.alert?.event == .earthquake)
  #expect(read.town.lines.first?.stops==stops)
}
@Test func marketSettlement()throws {
  var t=Town()
  #expect(throws:(any Error).self){try t.order(0,quantity:10)}
  var treasury=try t.treasury
  _=try treasury.close(population:12000,revenue:0,expenses:0,dailyEMA:0,dailyCommitments:0)
  t.funds=treasury.encode();t.population=12000
  let before=t.balance
  try t.order(0,quantity:10)
  #expect(t.balance==before-100500 && t.market.holdings[0]==10)
  try t.order(0,quantity:-10)
  #expect(t.balance==before-1000 && t.market.holdings[0]==0)
  #expect(throws:(any Error).self){try t.order(0,quantity:-1)}
}
@Test func projectAccountingAndSun()throws {
  let original=try City.start(sample:false)
  var c=original
  var t=try c.town.treasury
  _=try t.close(population:10000,revenue:0,expenses:0,dailyEMA:0,dailyCommitments:0)
  c.town.funds=t.encode();c.town.population=10000
  let before=c.town.balance
  try c.plan.make(.straight,[[-334,0],[-109,0]],Section(),c.land)
  let cost=c.plan.cost(from:original.plan)
  #expect(cost>0 && c.plan.upkeep>0)
  try c.town.pay(cost)
  #expect(c.town.balance==before-cost)
  let e=Environment()
  #expect(e.sun(12).w>0.95 && e.sun(0).w==0)
}
