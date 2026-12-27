import Foundation
import simd
import FelicityContracts
import SwiftUI

enum CivicAction:String,CaseIterable {case site,zoneUpgrade,inspect,paintDistrict,demolish,campusPlanner,harborPlanner,bikePlanner}
extension City {
  static func alder()throws->City {try alderLayout().city}
  static func alderLayout()throws->CityGenerator.Prepared {
    // Building the freeway reaches the full road-design stack. Construct
    // it before allocating the population and settlement temporaries.
    let land=Land.valley()
    var plan=try Plan.valley(land)
    var st=Section.preset(.street);st.lamps=true
    let first=plan.nextID
    try plan.make(.straight,[[-350,-416],[-350,259]],Section(),land)
    try plan.make(.grid,[[-526,-416],[-166,-104]],st,land,grid:4)
    try plan.make(.grid,[[-526,4],[-253,259]],st,land,grid:3)
    _=try plan.ensureApproach(land:land,start:[-200,-145])
    let net=try Network(plan,land:land)
    for joint in net.junctions where joint.arms.count>=4 && joint.paved && !joint.isCircle {
      let main=joint.arms.contains{$0.style.kind == .avenue}
      if main || joint.center.x < -305 {
        var settings=joint.settings
        settings.signal=SignalProgram.automatic(joint.arms,duration:main ? 56:42,offset:Int(joint.center.x/12))
        plan.set(settings,at:joint)
      }
    }
    return try populateAlder(land,plan,first,net)
  }
  @inline(never)
  private static func populateAlder(_ land:Land,_ plan:Plan,_ first:Int,_ net:Network)throws->CityGenerator.Prepared {
    let configured=try Network(plan,land:land)
    let graph=StreetGraph(plan,configured)
    var town=Town()
    let service:[Use]=[.power,.waterworks,.clinic,.school,.fire,.park,.police,.garbage,.station]
    let products:[Use]=[.tower,.retail,.mixed,.corporate,.office,.apartment,.hotel,.department,.tech,.tower,.finance,.affordable,.works,.warehouse,.eco,.rowhouse]
    var prior:[Int:Int]=[:]
    for r in plan.roads where r.id>=first && r.border==nil {
      try Task.checkCancellation()
      let p=r.path
      for i in stride(from:4,to:p.count-4,by:3){
        for sign:Float in [-1,1] {
          let district=Int(p[i].z>0 ? 2:0)+Int(p[i].x > -350 ? 1:0)
          let choice=Int(hashF(town.nextID*921)*Float(products.count-1))
          let key=graph.component[r.id] ?? 0
          let k=prior[key,default:0]
          let central=distance(p[i].plane,[-375,-240])<172
          var use:Use=central ? products[choice] : [.rowhouse,.retail,.cottage,.apartment,.mixed,.office,.park,.works][choice%8]
          if k<service.count {use=service[k]}
          else if k%39==0 {use = .waterworks}
          else if k%43==0 {use = .power}
          let q=p[i].plane+perp(unit((p[i+1]-p[i-1]).plane))*sign*14
          do {try town.zone(q,as:use,in:district,net:net,streets:graph,land:land,instant:true);prior[key,default:0]+=1}
          catch {continue}
        }
      }
    }
    try town.establishGovernment(near:[-248,-132],network:net,streets:graph,land:land)
    town.serviceSites(on:net,streets:graph,land:land)
    town.gateways=plan.gatesWithBoundary([])
    town.networkUpkeep=plan.upkeep
    for _ in 0..<30 {
      try Task.checkCancellation()
      try town.step(graph,land:land)
    }
    var city=City(land:land,plan:plan,town:town)
    guard city.reconcilePeople(graph) else{throw Violation("populationDrift")}
    city.traffic.schedule(&city.town,people:city.people,net:graph,seed:true,land:city.land)
    city.holdPassengers(since:0)
    city.rig.camera=Camera(focus:V3(-248,23,-132),yaw:0.57,pitch:0.55,range:665)
    return .init(city:city,network:configured,graph:graph)
  }
}
extension Studio {
  var siteIndex:Int? {city.town.lots.firstIndex{$0.id==siteID}}
  var streetID:Int {roadID ?? city.plan.roads.first?.id ?? 0}
  var rule:Control {city.town.rules[streetID] ?? Control(speed:built.streets.styles[streetID]?.kind == .freeway ? 100:50,inheritsSpeed:true)}
  func applyRule(_ value:Control) {
    let id=streetID
    guard id>0,city.town.rules[id] != value else{return}
    do {
      try history.push(Edit(street:id,old:city.town.rules[id],new:value))
      city.town.rules[id]=value;city.validateTrips(built.streets,affected:[id])
      canUndo=true;canRedo=false;dirty=true;version+=1
    }catch{toast(local(error))}
  }
  func makeSandbox(){
    startPreparedCity {try PreparedCity(City.startingLayout(sample:false,sandbox:true))}
  }
  func townClick(_ p:V2,double:Bool=false){
    if tool == .manage && page != 0 {regionalClick(p);return}
    if tool == .manage {
      trip=nil;chooseAccess(p,screen:cursorScreen);return
    }
    if action == .bikePlanner {placeBikeBay(p);return}
    if action == .harborPlanner {harborClick(p,double:double);return}
    if action == .campusPlanner {estateClick(p,double:double);return}
    if action == .zoneUpgrade {applyPlanning(p,double:double);return}
    if action == .inspect {
      trip=nil
      if let j=city.town.lot(at:p,range:28) {siteID=city.town.lots[j].id;panel=true;version+=1}
      else {siteID=nil;panel=false}
      return
    }
    do {
      var t=city.town
      var prior=[Lot](),added=[Lot]()
      switch action {
      case .site:
        let count=t.lots.count
        if wholeRow,!use.uniqueInstitution,selectedAsset.leisureSite==nil,planning.focus?.individual != true,let hit=built.net.nearest(p,limit:56),let r=city.plan.roads.first(where:{$0.id==hit.road}){
          let side:Float=dot(p-hit.point.plane,perp(hit.tangent))>0 ? 1:-1
          let path=built.net.fitted(r)
          for i in stride(from:1,to:path.count-1,by:3) {
            let at=path[i].plane+perp(unit((path[i+1]-path[i-1]).plane))*side*(r.section.half+10)
            try? t.zone(at,as:use,in:district,net:built.net,streets:built.streets,land:city.land,edition:selectedAsset.edition,radio:selectedAsset.radio,pattern:planning.housingStyle(use),yard:planning.manualYard(selectedAsset))
          }
          if t.lots.count==count {throw Violation("plotOccupied")}
        }else {try t.zone(p,as:use,in:district,net:built.net,streets:built.streets,land:city.land,edition:selectedAsset.edition,radio:selectedAsset.radio,pattern:planning.housingStyle(use),yard:planning.manualYard(selectedAsset),leisureSite:selectedAsset.leisureSite)}
        if let policy=planning.focus {try t.designate(Array(count..<t.lots.count),as:policy)}
        try t.commission(Array(count..<t.lots.count),program:planning.production.applicable(to:use,branch:planning.focus))
        if let permit=detailing.permit,permit.asset==selectedAsset {
          if let shell=permit.shell,!shell.installed(in:city.art) {throw Violation("presetModel")}
          for i in count..<t.lots.count {permit.apply(&t.lots[i])}
        }
        added=Array(t.lots.dropFirst(count))
      case .demolish:
        guard let i=t.lot(at:p) else{throw Violation("noLot")}
        prior=[t.lots.remove(at:i)];t.reconcile()
      case .paintDistrict:
        if drawingDistrict {applyDistrict([p])}else{inspectDistrict(p)};return
      case .inspect,.zoneUpgrade,.campusPlanner,.harborPlanner,.bikePlanner:return
      }
      try commitTown(t,before:prior,after:added)
      if let last=added.last {siteID=last.id;if let asset=last.appearance {rememberAsset(asset)}}
    }catch {toast(local(error))}
  }
  func commitTown(_ town:Town,before:[Lot],after:[Lot])throws {
    var town=town
    var edit=Edit(sites:before,after:after,balanceChange:town.balance-city.town.balance)
    if let current=town.streetReview,!before.isEmpty {
      var pending=current
      for site in before where current.contains(site.id) {
        if let updated=after.first(where:{$0.id==site.id}),Plot(updated).obstructed(by:built.net,except:updated.road) {continue}
        pending.remove(site.id)
      }
      if current != pending {town.setbacks=pending;edit.setback=RoadSetbacks(current,pending)}
    }
    if city.town.regions != town.regions{edit.polygons=(city.town.regions,town.regions)}
    try commitMunicipal(town,change:edit)
  }
  func inspectCommute() {
    guard let i=siteIndex,let a=built.streets.address(city.town.lots[i]) else {return}
    let land=city.town.lots[i]
    let components=built.streets.component
    let options=city.town.lots.filter{
      $0.id != land.id && $0.availableJobs>0 && $0.born+3<=city.town.hour && components[$0.road]==components[land.road]
    }.sorted{distance($0.center,land.center)<distance($1.center,land.center)}
    for goal in options.prefix(16){
      if let b=built.streets.address(goal),let path=built.streets.route(a,b,control:city.town.rules){trip=path;return}
    }
    trip=nil;toast("noRoute")
  }

}
