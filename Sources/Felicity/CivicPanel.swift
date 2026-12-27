import SwiftUI
import FelicityContracts

extension HUD {
  var town:Town {s.city.town}
  func money(_ n:Int64)->String {"₣ "+(n/100).formatted(.number.locale(s.activeLocale))}
  func percent(_ n:Float)->String {value(n*100,0)+"%"}
  func compactMoney(_ cents:Int64)->String {
    let scale=abs(cents)
    if scale<10_000_000{return money(cents)}
    let price=Double(cents)/100
    let locale=s.activeLocale
    return "₣ "+price.formatted(.number.notation(.compactName).precision(.significantDigits(3...4)).locale(locale))
  }
  func municipal<T>(_ kp:WritableKeyPath<Town,T>)->Binding<T>{
    Binding(get:{s.city.town[keyPath:kp]},set:{
      s.city.town[keyPath:kp]=$0
      if T.self==Int.self {s.city.town.recordOutlook(s.built.streets)}
      s.version+=1;s.dirty=true
    })
  }
  func streetRule<T>(_ kp:WritableKeyPath<Control,T>)->Binding<T>{
    Binding(get:{s.rule[keyPath:kp]},set:{v in var rule=s.rule;rule[keyPath:kp]=v;s.applyRule(rule)})
  }
  func intSlider(_ key:String,_ binding:Binding<Int>,_ bounds:ClosedRange<Float>,_ increment:Float=1,_ suffix:String="%")->some View {
    slider(key,Binding(get:{Float(binding.wrappedValue)},set:{binding.wrappedValue=Int($0.rounded())}),bounds,increment,suffix)
  }
  var districts:some View {
    HStack(spacing:7){
      DistrictPicker(s:s)
      BadgeButton(symbol:"map.fill",title:t("lawMore")){s.cityWide=false;s.chooseCivic(.paintDistrict)}
    }
  }
  @ViewBuilder var lotDetails:some View{
    if let i=s.siteIndex {
      let l=town.lots[i]
      FacilityPortrait(s:s,lot:l)
      if let site=l.leisureSite {caption(site.story).fixedSize(horizontal:false,vertical:true)}
      PanelRows {
        let link=l.road>0 ? "#\(l.road)":t("disconnected")
        row("address",link+"  ·  "+s.districtName(l.district),l.road>0 ? .white:StudioPalette.amber)
        row("supply",percent(l.reliability),l.reliability>0.8 ? accent:.orange)
        if l.housing>0 {row("residents","\(l.residents) / \(l.housing)")}
        else {row("lotReadiness",percent(l.quality))}
        if l.canExpandHousing {row("occupiedFloors",String(l.occupiedFloors))}
        if l.jobs>0 {row("employees","\(l.workers) / \(l.jobs)")}
        if let sample=l.workTravel,sample.current(at:town.hour) {
          row("assignedCommute",value(Float(sample.seconds)/60,1)+" min")
        }
        row("facilityLevel","\(l.level) / 5")
        row("air",value(town.environment.at(l.center),2))
        if l.leisureSite?.unique == true {
          row("landmarkQuota","1 / 1",StudioPalette.amber)
          row("localLeisure",percent(town.experience(l).comfort.w),accent)
        }
      }
      if l.housing>0 {
        if l.wing==nil && l.inService && l.born+3<=town.hour && !town.jobComponents(s.built.streets).contains(s.built.streets.component[l.road] ?? 0) {
          caption("noLocalJobs").fixedSize(horizontal:false,vertical:true)
        }else if let id=l.areaID,l.canExpandHousing,l.level<5,l.customization?.levelLock != true,
                 town.areas?.contains(where:{$0.id==id && $0.growth})==true {
          caption("housingUpgradeHint").fixedSize(horizontal:false,vertical:true)
        }
        SenseStrip(s:s,values:town.experience(l).values,district:l.district)
        chip("inspectRoute",s.trip != nil){s.inspectCommute()}
        if let line=s.trip {row("traffic",value(line.seconds,0)+" s")}
      }
      let conflict=town.setbacks.contains(l.id)
      if conflict {
        Label(t("relocateOverlap"),systemImage:"exclamationmark.triangle.fill").foregroundStyle(StudioPalette.amber)
          .font(.system(size:12,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
      }
      HStack(spacing:6) {
        Button{s.beginTransfer(l)}label:{
          Label(t("relocateBuilding"),systemImage:"arrow.up.and.down.and.arrow.left.and.right")
            .instrument(12).frame(maxWidth:.infinity,minHeight:30)
        }.buttonStyle(TouchPoint(on:conflict,hue:StudioPalette.amber))
        if l.damaged {chip("repair",false){s.modifyLot({$0.damaged=false},cost:(l.leisureSite?.plan.build ?? l.kind.build)/3)}}
        else if l.level<5 {chip("levelup",false){s.modifyLot({$0.level+=1},cost:(l.leisureSite?.plan.build ?? l.kind.build)/2)}}
      }
      facilityBrief(l)
      if l.canHostMajorEvent {chip("cityEvents",false){s.openEventDesk(l)}}
      if l.communitySeats > 0 {CommunityEditor(s:s,site:l)}
      FacilityFleet(s:s,lot:l)
      if l.trading {WorksInspector(s:s,site:l).id(l.id)}
      specializationInfo(l)
      propertyActions(l)
      stationOptions(l)
      if let business=l.enterprise {accountDetail(l,business)}
      if l.jobs>0 && l.kind.category != 3 {
        PanelRows {
          row("profit",money(l.profit))
          row("cash",money(l.cash))
          row("inventory","\(l.inventory)")
        }
      }
    }else{Text(t("inspectTip")).foregroundStyle(dim)}
  }
  @ViewBuilder var trafficPanel:some View {
    title("traffic","road.lanes")
    SectionLayers(s:s)
    if let id=s.roadID {
      row("address","#\(id)")
      if let part=s.rightSection {row("nodeSection",value(part.limits.length,1)+" m",StudioPalette.amber)}
      HStack{
        chip("vehicleRights",false){s.showRights()}
        chip("laneSpeeds",false){s.showSpeeds()}
        chip("segmentPolicy",false){s.showSection(.segmentPolicy)}
      }
      row("roadWear",percent(town.wear[id,default:0]))
      if town.harbor?.span(id) != nil || town.lift[id]==true {
        chip("lift",town.harbor?.span(id)?.order == .waterPriority || town.lift[id]==true){s.lift(id)}
      }else if let fixed=s.built.net.longSpans[id] {
        ForEach(fixed,id:\.from){span in
          row(span.form.rawValue,value(span.width,0)+" m")
          row("mainHeight",value(span.designGap,1)+" m")
          row("mainWaterWidth",value(span.clearWidth,1)+" m")
        }
      }
      chip("trafficClear",false){s.clearSectionSelection()}
    }else {Text(t("chooseRoad")).foregroundStyle(dim)}
  }
  var managePanel:some View {
    VStack(alignment:.leading,spacing:11){
      PanelRows {
        row("residents",town.population.formatted(),accent)
        row("jobs",town.occupiedJobs.formatted())
        row("buildingCount",String(town.lots.count))
      }
      title("residentExperience","person.3.fill")
      SenseStrip(s:s,values:town.population>0 ? town.outlook?.city.scores.values:nil)
      BusinessStrip(s:s)
      Divider()
      HStack(spacing:6) {
        title("treasuryLabel","banknote")
        if (try? town.treasury.sandbox)==true {caption("sandbox")}
        else if town.unlimited {
          Text("\(max(0,10000-town.population)) "+t("unlock")).foregroundStyle(accent)
            .multilineTextAlignment(.trailing).fixedSize(horizontal:false,vertical:true)
        }
      }
      if !town.unlimited {row("grant",money(town.granted),accent)}
      RevenuePanel(s:s)
      PanelRows {
        row("cost",money(town.expenses))
        row("roadCost",money(town.networkUpkeep))
        row("healthPremiumCost",money((town.healthFund?.publicCost(town.hour) ?? 0)*24))
        row("orderExpense",money((town.cycleReport?.total.daily ?? 0)+(town.watch?.local(nil).daily ?? 0)))
        row("net",money(town.revenue-town.expenses),town.revenue>=town.expenses ? accent:.orange)
      }
      intSlider("tax",municipal(\.tax),0...35)
      intSlider("budget",municipal(\.budget),50...150,5)
      if !town.unlimited {
        row("loan",money(town.debt))
        HStack(spacing:6){
          chip("credit",false){s.credit(10000000)}
          chip("repay",false){s.credit(-min(town.debt,10000000))}
        }
      }
      Divider();trafficPanel
      operatorStats
      Divider();title("utility","bolt")
      row("powerGrid",value(town.load,0)+" / "+value(town.power,0),town.load>town.power ? .orange:accent)
      row("waterworks",value(town.demand,0)+" / "+value(town.water,0),town.demand>town.water ? .orange:accent)
      industry
      title("policy","map");districts
      intSlider("levy",municipal(\.districts[s.district].tax),0...30)
      intSlider("budget",municipal(\.districts[s.district].service),50...150,5)
      feature("greenPolicy",municipal(\.districts[s.district].green))
      feature("freeTransit",municipal(\.districts[s.district].freeTransit))
      feature("districtColor",$s.showDistrict)
    }
  }
}
extension WeatherKind {
  func symbol(_ day:Bool)->String {
    switch self {
    case .sunshine:return day ? "sun.max.fill":"moon.stars.fill"
    case .rainfall:return "cloud.rain.fill"
    case .thunderstorm:return "cloud.bolt.rain.fill"
    case .hail:return "cloud.hail.fill"
    case .blizzard:return "wind.snow"
    case .snowfall:return "cloud.snow.fill"
    case .mist:return "cloud.fog.fill"
    default:return day ? "cloud.sun.fill":"cloud.moon.fill"
    }
  }
}
