import Foundation
import simd
import SwiftUI
import FelicityContracts

extension Studio {
  func regionalClick(_ p:V2) {
    if page==8 || page==9 {return}
    if page==7 {serviceTarget(p);return}
    if page==6 {tradePick(p);return}
    if page==5 {observeLot(p);return}
    if page==4 {pickConduits(p);return}
    if page==1 {
      if trackEditing {metroPoint(p);return}
      if lineType.usesStopPost && (stops.count<32 || transit.relocating != nil) {placeBusStop(p);return}
      guard stops.count<32 else{toast("capacity");return}
      let stop:V2
      if lineType.aerial || lineType == .ferry {stop=p}
      else if let i=built.streets.closest(p,limit:43) {stop=built.streets.nodes[i].xyz.plane}
      else {toast("pickRoad");return}
      if let prior=stops.last,distance_squared(prior,stop)<1 {toast("lineTooClose");return}
      stops.append(stop)
    }else if page==2 {
      if let rideTool,precinct.recreation {installAttraction(rideTool,point:p);return}
      var t=city.town,before=[Lot](),after=[Lot]()
      for i in t.lots.indices where distance(t.lots[i].center,p)<radius {
        before.append(t.lots[i])
        t.lots[i].precinct=precinct
        if let item=precinct.resource,t.lots[i].kind == .works,t.lots[i].industry?.individual != true {t.lots[i].output=item}
        after.append(t.lots[i])
      }
      if before.isEmpty {toast("noLot");return}
      do{try commitTown(t,before:before,after:after)}catch{toast(local(error))}
    }else if armed {
      do {
        var next=city
        if hazard == .wildfire && (city.land.h(p)<=0 || city.land.fluid(p).x>0.21) {toast("landOnly");return}
        if city.town.market.alert?.impactHour != nil {toast("warningBusy");return}
        next.triggerHazard(hazard,at:p,radius:radius)
        if hazard == .wildfire || hazard == .structureBlaze {
          let fire=FireEdit(city.town,next.town)
          guard !fire.after.isEmpty else{toast(hazard == .wildfire ? "fireCapacity":"firePickHome");return}
          var edit=Edit(sites:[],after:[],balanceChange:0)
          edit.lots=nil;edit.fire=fire
          try history.push(edit)
          city=next;armed=false;canUndo=true;canRedo=false;version+=1;dirty=true
          return
        }
        if next.town.market.alert?.impactHour != nil {
          var edit=Edit(sites:[],after:[],balanceChange:0)
          edit.lots=nil;edit.fire=FireEdit(city.town,next.town)
          try history.push(edit)
          city=next;armed=false;canUndo=true;canRedo=false;version+=1;dirty=true
          return
        }
        let b=try BuiltWorld(next)
        try next.surveyPorts(b.net)
        let old=city.town.lots.filter{distance($0.center,p)<radius}
        let new=next.town.lots.filter{distance($0.center,p)<radius}
        var edit=Edit(city.land,next.land);edit.lots=(old,new,0);edit.fire=FireEdit(city.town,next.town)
        try history.push(edit)
        built=b;city=next;armed=false;edited()
      }catch{toast(local(error))}
    }
  }
  func openLine(){
    guard !busy,transit.relocating==nil else{return}
    guard stops.count>=2 else{toast("lineHint");return}
    guard stops.count<=32,city.town.lines.count<128,let id=city.town.availableLineID else{toast("capacity");return}
    guard zip(stops,stops.dropFirst()).allSatisfy({distance_squared($0,$1)>=1}) else{toast("lineTooClose");return}
    var line=Line(id:id,mode:lineType,stops:stops)
    var plan=LineFleet()
    line.applyRapidDefaults(&plan)
    if let choice=transit.draftBody,lineType.choices.contains(choice){plan.vehicle=choice}
    if lineType.duty != nil {plan.depot=transit.draftBase}
    line.fleet=plan
    do{try line.attachPosts(on:city.plan,network:built.net)}catch{toast(local(error));return}
    let selection=city.town.allocation(line,seed:line.id,graph:built.streets)
    if let reject=selection.issue {toast(reject.rawValue);return}
    if plan.vehicle==nil && lineType.duty != nil {line.allocatedBody=selection.body}
    let model=selection.model
    guard let path=line.journey(built.streets,city.town,city.land,reverse:false,model:model) else {toast("invalidRoute");return}
    if lineType.usesStopPost {
      line.measure(path,reverse:false)
      if line.journey(built.streets,city.town,city.land,reverse:true,model:model)==nil {line.direction = .outboundOnly}
    }
    do {
      try commitService(.open(line,at:city.town.lines.count))
      transit.station=0;transit.fleetTab=0
      stops=[];toast("lineAddedNote")
    } catch {toast(local(error))}
  }
  func order(_ amount:Int){
    do{try city.town.order(sector,quantity:amount);version+=1;dirty=true}
    catch{toast("funds")}
  }
}
extension HUD {
  var regionPanel:some View {
    VStack(alignment:.leading,spacing:11){
      switch s.page {
      case 0:managePanel
      case 1:linePanel
      case 2:regionBusiness
      case 4:utilityPanel
      case 5:if s.engineer.survey != nil {OutlookPanel(s:s)}else{peoplePanel}
      case 6:tradePanel
      case 7:dispatchPanel
      case 8:NewsPanel(s:s)
      case 9:EventDesk(s:s)
      default:emergencyPanel
      }
    }
  }
  var linePanel:some View {TransitPanel(s:s)}
  @ViewBuilder var regionBusiness:some View {
    Picker("",selection:$s.precinct){
      ForEach(Precinct.allCases,id:\.self){k in Text(t(k.rawValue)).tag(k)}
    }.labelsHidden()
    slider("radius",$s.radius,8...160,1)
    Text(t("precinctHint")).font(.caption).foregroundStyle(dim)
    let m=town.market
    row("buildingCount",String(town.lots.filter{$0.precinct==s.precinct}.count))
    row("stars",String(repeating:"★",count:m.stars(s.precinct)),.orange)
    if s.precinct.recreation {parkPanel(s.precinct)}
    if let resource=s.precinct.resource {
      row("zoneProduct",t(resource.rawValue))
      row("extractorBonus","+\(value(12+7.5*Float(m.stars(s.precinct)-1),1))%")
    }
    row("study",m.research.formatted())
    Divider();title("arena","ticket")
    intSlider("hotelRate",municipal(\.market.roomPrice),20...350,5," ₣")
    row("tourists",String(m.guests))
    programmePanel
    Divider();title("exchange","chart.line.uptrend.xyaxis")
    Picker("",selection:$s.sector){ForEach(0..<5,id:\.self){i in Text(t(Sector.allCases[i].rawValue)).tag(i)}}.labelsHidden()
    row("exchange",money(m.prices[s.sector]));row("holdings",String(m.holdings[s.sector]))
    if town.unlimited {Text(t("stockNotice")).foregroundStyle(dim)}
    else{HStack{chip("buy",false){s.order(10)};chip("sell",false){s.order(-10)}}}
  }
  @ViewBuilder var emergencyPanel:some View {
    let selected=s.hazard
    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:3),spacing:5){
      optionChips(Hazard.allCases,selected:selected){s.hazard=$0}
    }
    slider("radius",$s.radius,10...160,1)
    feature("autoHelp",municipal(\.market.autoResponse))
    check("naturalHazards",town.market.naturalHazards ?? false){enabled in
      s.city.town.market.naturalHazards=enabled;s.dirty=true;s.version+=1
    }
    if let sensor=selected.detector {
      let count=town.lots.filter{$0.kind==sensor && $0.inService && $0.reliability>0.2 && $0.born+3<=town.hour}.count
      row(sensor.rawValue,"\(count)  ·  \(Int(selected.sensorRadius)) m")
    }
    chip(s.armed ? "cancel":"startHazard",s.armed){s.armed.toggle()}
    Text(t(s.armed ? "pointHazard":"dispatchHint")).foregroundStyle(s.armed ? .orange:dim)
    Divider()
    FireDesk(s:s,compact:true)
    row("damage",String(town.lots.filter(\.damaged).count))
    if let incident=town.market.alert{
      caption(incident.event.rawValue)
      if let due=incident.impactHour {row("warningLead","\(max(0,due-town.hour)) h",.orange)}
      if let site=incident.sensor {row("warningStation","#\(site)")}
      if let count=incident.injured {row("injuryCount",String(count))}
      row("evac",String(incident.evacuated));row("rebuilt",String(incident.rescued))
    }
  }
}
func swatch(_ rgb:Int)->Color {
  Color(red:Double((rgb>>16)&255)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255)
}
