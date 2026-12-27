import SwiftUI
import FelicityContracts
extension Studio {
  func modifyLot(_ f:(inout Lot)->Void,cost:Int64=0){
    guard let i=siteIndex else{return}
    do {
      var t=city.town
      try t.pay(cost);let before=t.lots[i];f(&t.lots[i])
      try commitTown(t,before:[before],after:[t.lots[i]])
    }catch{toast(local(error))}
  }
  func lift(_ id:Int){
    if let span=city.town.harbor?.span(id),let k=city.town.harbor?.bridges.firstIndex(where:{$0.id==id}) {
      city.town.harbor?.bridges[k].order=span.order == .waterPriority ? .spanAuto:.waterPriority
      dirty=true;version+=1;return
    }
    // Only a previously lifted legacy deck may be closed here.
    guard city.town.lift[id]==true else{toast("fixedDeck");return}
    guard city.traffic.counts[id,default:0]==0 else{toast("occupiedBridge");return}
    do {
      var c=city;c.town.lift[id]=nil
      let geo=try Geometry(c,net:built.net)
      city=c;built.geometry=geo;edited()
    }catch{toast(local(error))}
  }
  func credit(_ n:Int64) {
    do{try city.town.loan(n);dirty=true;version+=1}
    catch{toast("funds")}
  }
}
extension HUD {
  @ViewBuilder func propertyActions(_ l:Lot)->some View {
    plantPanel(l)
    if l.kind == .hotel {lodgingPanel(l)}
    if l.kind == .park {rideEditor(l)}
    if l.kind == .port {
      chip("harborPlanner",true){s.openHarbor(l.id)}
    }
    if let key=l.seafood {
      row("portTrade",t(key.rawValue),accent)
      if key != .fishLanding {chip("restoreTrade",false){
        do{try s.commitPort(.specialization(l.id,key,nil))}catch{s.toast(s.local(error))}
      }}
    }
    if let staff=l.localTeam {
      title("recruiting","person.badge.plus")
      row(staff.role.rawValue,"\(l.deliveryStaff) / \(staff.posts)",accent)
      row("localWorkload",String(staff.load))
    }
    if l.kind == .garage {
      let module=l.parking ?? ParkingModule(fee:town.parkingPrice)
      Picker(t("parking"),selection:Binding(get:{module.type},set:{v in
        s.modifyLot{lot in var next=module;next.type=v;lot.parking=next}
      })){
        ForEach(ParkingFacility.allCases,id:\.self){type in Text(t(type.rawValue)).tag(type)}
      }
      numeric("parkingPrice",module.fee,0...1500,step:20,unit:" ¢"){v in s.modifyLot{lot in var next=module;next.fee=v;lot.parking=next}}
      check("privateOnly",module.reservedResidents){v in s.modifyLot{lot in var next=module;next.reservedResidents=v;lot.parking=next}}
      let used=s.city.people.cars(at:l.id)
      row("parkingCapacity","\(used) / \(l.spaces)")
      numeric("parkingAccess",module.accessible,0...min(l.spaces,10)){v in s.modifyLot{lot in var next=module;next.accessible=v;lot.parking=next}}
    }
    if l.seafood==nil && (l.kind == .works || l.kind == .warehouse || l.kind == .port || l.kind.category==1) {
      if l.leisureSite != nil || l.industry?.individual == true || l.industry?.sector != nil || l.industry?.field == .knowledgeSector || l.industry?.field == .creativeSector {
        if l.farmKitchen {row("focus_centralKitchen",t(l.product.rawValue),accent)}
        else {row("zoneProduct",t(l.product.rawValue),accent)}
        if let yard=l.dispatchYard {
          row("dispatchBays","\(l.stock[.electricCar] ?? 0) / \(yard.capacity)",accent)
        }
      }else{
        let choices=Product.allCases.filter{item in
            if item == .autoService || item == .bread || item.fixedSite {return false}
            if item.professional || l.storefront && item.industrialOnly {return false}
            if l.kind == .works && item.industrialOnly && item.index>=Product.silicaWafer.index {return false}
            return l.kind != .works || (item != .flour && item != .electricCar && item != .smartphone && item != .preparedMeals)
        }
        ChoiceField(s,t("raw"),hint:t("productHelp"),selection:Binding(get:{l.product},set:{v in s.modifyLot{$0.output=v}}),
                    choices:choices,card:s.marketCard)
      }
      if l.provision && !l.recipe.isEmpty {
        Text(l.recipe.map{t($0.rawValue)}.joined(separator:" + ")+" → "+t(l.product.rawValue)).font(.caption).foregroundStyle(accent)
      }
      forStock(l)
    }
    track(l)
  }
  func forStock(_ l:Lot)->some View {
    ForEach(Product.allCases.filter{l.stock[$0,default:0]>0},id:\.self){k in row(k.rawValue,"\(l.stock[k,default:0])")}
  }
  @ViewBuilder var operatorStats:some View {
    let flow=s.city.traffic
    PanelRows {
      row("moving",String(flow.running.count))
      row("parked",String(flow.parked.count))
      row("crash",String(town.incidentCount))
      row("travelSpeed",value(flow.average)+" km/h")
    }
    intSlider("parkingPrice",municipal(\.parkingPrice),0...800,10," ¢")
  }
  @ViewBuilder var industry:some View {
    let env=town.environment
    PanelRows {
      row("gridHV",value(env.hv,0))
      row("groundwater",value(Float(env.aquifer),0)+" m³")
      row("sewage",value(Float(env.sewage),0)+" m³")
      row("waste",value(Float(env.waste),0)+" kg")
      row("onlineEndpoints",value(env.bandwidth,0))
      row("heating",value(env.heating,0))
    }
    Divider();title("climate","cloud.sun")
    ClimateCard(s:s,code:Binding(get:{town.environment.zone},set:{zone in
      let profile=s.city.land.region.sheet.manifest.profile(for:zone)
      var environment=town.environment
      environment.zone=zone;environment.latitude=profile.latitude;environment.rainfall=profile.rain
      municipal(\.environment).wrappedValue=environment
    }),latitude:env.latitude,rain:env.rainfall ?? 1,selectedDay:town.day)
    feature("seasons",municipal(\.environment.autoClimate))
    Picker(t("weatherMode"),selection:municipal(\.environment.lockedWeather)){
      Text(t("naturalWeather")).tag(WeatherKind?.none)
      ForEach(WeatherKind.allCases,id:\.self){w in Text(t(w.rawValue)).tag(Optional(w))}
    }.labelsHidden()
    PanelRows {
      row("weatherMode",t(env.state.rawValue))
      row("windSpeed",value(env.velocity)+" m/s")
    }
    row("latitude",value(env.latitude)+"°")
    feature("solarClock",municipal(\.environment.solarClock))
    row("temperature",value(env.temperature)+" °C")
    row("rain",percent(env.wet))
    row("snow",percent(env.snow))
    Divider();title("commerce","shippingbox")
    feature("imports",municipal(\.exchange.imports))
    PanelRows {
      row("inbound",town.exchange.imported.formatted());row("outbound",town.exchange.exported.formatted())
      row("freight",String(town.exchange.incoming.reduce(0){$0+$1.amount}))
    }
    Divider()
    ResearchPanel(s:s)
    Divider()
  }
}
