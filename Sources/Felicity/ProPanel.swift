import SwiftUI

extension HUD {
  @ViewBuilder var finishPicker:some View {
    HStack {caption("paintTone");Spacer()
      ForEach(s.colors.indices,id:\.self){i in
        Button{s.designColor=i}label:{
          Circle().fill(swatch(s.colors[i])).frame(width:17,height:17).overlay(Circle().stroke(.white,lineWidth:s.designColor==i ? 2:0))
        }.buttonStyle(.plain)
      }
    }
  }
  @ViewBuilder var transformControls:some View {
    slider("changeX",$s.shift,-80...80,0.5)
    slider("changeZ",$s.depth,-80...80,0.5)
    slider("changeY",$s.rise,-20...45,0.5)
    if s.craft == .relocate || s.craft == .editDetails {
      slider("orientation",$s.rotation,-180...180,1,"°")
      Picker(t("detailAlignment"),selection:$s.detailing.alignment) {
        ForEach(DetailAlignment.allCases.filter{s.craft == .editDetails || $0 == .detailGround || $0 == .detailRelative},id:\.self){k in Text(t(k.rawValue)).tag(k)}
      }
      HStack {
        feature("detailMirror",$s.detailing.mirror)
        feature("detailRepaint",$s.detailing.repaint)
      }
      if s.detailing.repaint {finishPicker}
    }
  }
  @ViewBuilder var sculptPanel:some View{
    if let road=s.selectedRoad {
      row("address","#\(road.id)")
      transformControls
      chip("nodeChange",true){s.sculpt(move:true)}
      feature("crosswalk",Binding(get:{road.section.crosswalk ?? true},set:{v in s.sculpt{$0.crosswalk=v}}))
      Picker(t("corner"),selection:Binding(get:{Int(road.section.corners ?? 6)},set:{v in s.sculpt{$0.corners=Float(v)}})){
        ForEach([3,6,9,12,16,20],id:\.self){i in Text("\(i) m").tag(i)}
      }
      Picker(t("zoneSide"),selection:Binding(get:{road.section.zoning ?? 3},set:{v in s.sculpt{$0.zoning=v}})){
        ForEach(0..<4,id:\.self){i in Text(t(["noSide","leftSide","rightSide","twoSides"][i])).tag(i)}
      }
      if road.section.count>0 {
        Divider()
        title("activeLane","road.lanes")
        LaneRibbon(s,road.section,s.nodeLane){s.nodeLane=$0}
        SpeedDial(s:s,name:"limit",speed:s.selectedLane.limit,
                  fallback:road.section.defaultSpeed(clamp(s.nodeLane,0,road.section.count-1),control:s.rule,
                                                     template:s.city.plan.speedDefaults?[road.section.kind]),
                  maxSpeed:road.section.kind == .rail ? 350:160){v in s.editLane{$0.limit=v}}
        HStack{chip("vehicleRights",false){s.showRights()};chip("laneSpeeds",false){s.showSpeeds()}}
        let connected=Set(s.built.net.junctions.filter{$0.arms.contains(where:{$0.road==road.id})}.flatMap{$0.arms.map(\.road)})
        ChoiceField(s,t("targetRoad"),selection:Binding(get:{s.selectedLane.destination ?? 0},set:{v in
          s.editLane{$0.destination=v==0 ? nil:v;$0.lane=nil}
        }),choices:[0]+connected.sorted()){id in
          guard id != 0,let a=s.built.streets.styles[id] else{return GameOption(t("autoLane"),"arrow.triangle.branch")}
          return GameOption(t(a.kind.rawValue)+" #\(id)","road.lanes","\(a.count) "+t("lanes"),badge:"\(Int(a.half*2)) m")
        }
        if let target=s.selectedLane.destination,let style=s.built.streets.styles[target] {
          HStack{caption("targetLane");Spacer();chip("autoLane",s.selectedLane.lane==nil){s.editLane{$0.lane=nil}}}
          LaneRibbon(s,style,s.selectedLane.lane ?? -1){j in s.editLane{$0.lane=j}}
        }
        feature("links",$s.links)
        corridorLightPicker
        if s.rule.signal {
          intSlider("cycle",streetRule(\.cycle),15...120,5," s")
          intSlider("phase",streetRule(\.phaseOffset),0...120,1," s")
        }
      }
    }else{Text(t("pickNode")).foregroundStyle(dim)}
  }
  @ViewBuilder var assetPanel:some View {
    if s.craft == .placeModel {
      Picker("",selection:$s.detail){ForEach(Detail.allCases,id:\.self){v in Text(t(v.rawValue)).tag(v)}}.labelsHidden()
      if s.detail == .customModel && !s.city.art.isEmpty {
        Picker("",selection:Binding(get:{s.currentModelIndex},set:{s.meshID=$0})){ForEach(s.city.decor.names.indices,id:\.self){i in Text(s.embeddedModelTitle(i)).tag(i)}}.labelsHidden()
        finishPicker
        if s.city.art.indices.contains(s.currentModelIndex) {CommunityAssetPanel(s:s,data:s.city.art[s.currentModelIndex])}
      }
      if s.detail == .lamp {finishPicker}
      if s.detail == .customModel {feature("detailMirror",$s.detailing.mirror)}
      slider("changeY",$s.rise,-20...45,0.5)
      detailArrangement
    }
    if s.craft == .forest || (s.craft == .placeModel && s.detail == .tree) {treeControls}
    if s.craft == .removeDetail {detailTypePicker}
    if s.craft == .placeModel || s.craft == .forest {slider("sizeFactor",$s.scale,0.1...4,0.1,"×")}
    if s.craft == .placeModel || s.craft == .prefab {slider("orientation",$s.rotation,-180...180,1,"°")}
    if s.craft == .prefab {
      Text(s.blueprint?.displayName(s.words.active(s.chinese).locale) ?? t("loadPattern")).foregroundStyle(accent)
      if let models=s.blueprint?.models,!models.isEmpty {
        row("detailBundledModels",String(models.count))
        Text(models.map(\.name).joined(separator:" · ")).font(.caption).foregroundStyle(dim)
      }
      feature("detailMirror",$s.detailing.mirror)
    }
  }
  var scenarioPanel:some View {ScenarioEditor(s:s)}
  var workshopPanel:some View {
    let selected=s.craft
    return VStack(alignment:.leading,spacing:11){
      LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:2),spacing:5) {
        optionChips(Craft.allCases,selected:selected,key:{$0 == .sculpt ? "sculptNode":$0.rawValue}){
          s.chooseDetailTool($0)
        }
      }
      if [.sculpt,.removeDetail,.forest].contains(selected) || ([.relocate,.editDetails].contains(selected) && s.detailing.pick != .detailMarquee){slider("radius",$s.radius,5...160,1)}
      feature("collision",$s.overrideCollision)
      switch selected {
      case .sculpt:sculptPanel
      case .relocate,.editDetails:detailSelection
      case .scenario:scenarioPanel
      default:assetPanel
      }
      Divider()
      chip("loadModel",false){s.readFile("loadModel")}
      chip("loadPattern",false){s.readFile("loadPattern")}
      LanguagePanel(s:s)
      exportMapPanel
    }
  }
}
