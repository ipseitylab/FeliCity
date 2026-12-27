import AppKit
import SwiftUI
import simd
import UniformTypeIdentifiers
import FelicityContracts

extension UTType {
  static var felicityBlueprint:UTType {UTType(filenameExtension:"felbp",conformingTo:.data) ?? .data}
}

enum Craft:String,CaseIterable {
  case sculpt,relocate,editDetails,placeModel,forest,removeDetail,prefab,scenario
  var hint:String{
    switch self {
    case .sculpt:return "pickNode"
    case .relocate,.editDetails:return "multiSelect"
    case .scenario:return "scenario"
    default:return "clickMap"
    }
  }
}
extension Lot {
  var duplicationCost:Int64 {
    if let wing {return wing.unit.price}
    let price=appearance?.price ?? kind.build
    let buildings=compound?.construction(price) ?? price
    let site=asset.flatMap{yard?.extraCost($0)} ?? 0
    return buildings+(industry?.premium ?? 0)+site+process.investment
  }
}
extension Studio {
  var selectedRoad:Road? {city.plan.roads.first{$0.id==roadID}}
  var selectedLane:LaneControl {selectedRoad?.section.laneControl?[nodeLane] ?? LaneControl()}
  var delta:V2 {V2(shift,depth)}
  var rotationRadians:Float {rotation*Float.pi/180}
  var colors:[Int]{[0xbfb9ac,0x946b53,0xb47549,0x6b7b8d,0x426055,0x404448]}
  func workClick(_ p:V2) {
    message=""
    do{
      switch craft {
      case .sculpt:
        let projection=Projection(camera:city.rig.camera,size:dimensions)
        guard let r=built.net.editMark(p,plan:city.plan,land:city.land,level:roadLevel,magnet:10,
                                       view:projection,cursor:cursorScreen) else{throw Violation("pickRoad")}
        roadID=r.road;nodeLane=0
        let node=built.net.junctions.filter{$0.arms.contains{$0.road==r.road}}.min{distance($0.center.plane,p)<distance($1.center.plane,p)}
        if let node,distance(node.center.plane,p)<25 {focusPoint=node.center.plane}
        else {focusPoint=r.point.plane}
        shift=0;depth=0;rise=0;return
      case .relocate,.editDetails:try selectDetails(p)
      case .scenario:return
      default:try placeDetails(p)
      }
    }catch{toast(local(error))}
  }
  func sculpt(_ f:(inout Section)->Void={_ in},move:Bool=false) {
    guard let road=roadID,let point=focusPoint else{return}
    do {
      var c=city
      var members:Set<Int>=[road]
      for j in built.net.byRoad[road] ?? [] where distance(built.net.junctions[j].center.plane,point)<1 {
        members.formUnion(built.net.junctions[j].arms.map(\.road))
      }
      for i in c.plan.roads.indices where members.contains(c.plan.roads[i].id) {
        if c.plan.roads[i].id==road {f(&c.plan.roads[i].section)}
        if move {
          let subject=c.plan.roads[i]
          if subject.connector != nil || c.plan.roads.contains(where:{$0.connector?.touches(subject.id)==true}) {
            throw Violation("editRampAnchors")
          }
          let path=subject.path
          if let border=subject.border {
            let line=Chainage(path),at=line.closest(point),reach=max(25,radius)
            if (border.head>0 && at<reach+border.head) || (border.tail>0 && line.length-at<reach+border.tail) {throw Violation("borderProtected")}
          }
          for j in path.indices {
            let t=smooth(1-distance(path[j].plane,point)/max(25,radius))
            c.plan.roads[i].path[j]+=xyz(delta,rise)*t
          }
          c.plan.roads[i].surveyWorks(c.land)
        }
      }
      try c.plan.validate()
      for r in c.plan.roads where members.contains(r.id) && r.border==nil && !r.path.allSatisfy({c.land.territory.owns($0.plane,margin:r.section.half)}) {throw Violation("tileBoundary")}
      let b=try BuiltWorld(c)
      if move && b.net.crossings.contains(where:{x in
        (members.contains(x.top) || members.contains(x.bottom)) && x.clearance<x.required &&
            !built.net.crossings.contains{$0.top==x.top && $0.bottom==x.bottom && $0.clearance<=x.clearance+0.02}
      }) {throw Violation("unsafe")}
      if move && !overrideCollision && city.town.lots.contains(where:{Plot($0).obstructed(by:b.net,except:$0.road) && !Plot($0).obstructed(by:built.net,except:$0.road)}) {throw Violation("plotOccupied")}
      var change=Edit(city.plan,c.plan)
      let review=RoadSetbacks(city:city,next:b.net,prior:built.net,changed:[road],wider:!move)
      if review.changed {change.setback=review;review.apply(to:&c.town,reverse:false)}
      if move {try c.town.pay(c.plan.cost(from:city.plan));change.cashDelta=c.town.balance-city.town.balance}
      let previous=built.streets
      try history.push(change);city=c;built=b
      if move{focusPoint=point+delta;shift=0;depth=0;rise=0}
      edited(previous:previous)
    }catch{toast(local(error))}
  }
  func editLane(_ mutate:(inout LaneControl)->Void) {
    var value=selectedLane;mutate(&value)
    sculpt{style in
      var items=style.laneControl ?? [:]
      items[nodeLane]=value;style.laneControl=items
    }
  }
  func moveBuildings(copy:Bool=false,erase:Bool=false) {
    guard !busy,!groupIDs.isEmpty,let transform=detailTransform else{return}
    var t=city.town
    let chosen=t.lots.filter{groupIDs.contains($0.id)}
    if !copy {t.lots.removeAll{groupIDs.contains($0.id)}}
    var added=[Lot]()
    var index=ParcelIndex(t.lots)
    do {
      guard chosen.count==groupIDs.count else{throw Violation("noLot")}
      guard erase || chosen.count+t.lots.count<=Town.lotLimit else{throw Violation("capacity")}
      if copy && chosen.count>999_999_999-t.nextID {throw Violation("capacity")}
      if !erase {
        for var l in chosen {
          if copy,l.kind.uniqueInstitution {throw Violation("institutionLimit")}
          if copy,l.leisureSite?.unique==true {throw Violation("landmarkLimit")}
          let center=transform.moved(l.center)
          if center != l.center {
            if l.wing?.approach != nil {throw Violation("invalidCampus")}
            if let k=built.streets.closest(center,limit:max(64,l.footprint.y/2+36),frontage:true) {
              let address=built.streets.nodes[k];l.road=address.road;l.index=address.index
            }else{l.road=0;l.index=0}
            l.district=t.jurisdiction(center,fallback:l.district)
          }
          l.center=center
          l.tangent=unit(transform.rotated(l.tangent))*(transform.mirror ? -1:1)
          if let tint=transform.tint {l.tint=tint}
          let offset=(detailing.alignment == .detailGround ? 0:l.foundationOffset ?? 0)+rise
          guard abs(offset)<=120 else{throw Violation("capacity")}
          l.foundationOffset=offset==0 ? nil:offset
          let plot=Plot(l)
          if l.leisureSite?.waterfront==true && !plot.facesWater(city.land) {throw Violation("venueNeedsCoast")}
          guard plot.corners.allSatisfy({city.land.territory.allows($0)}) else{throw Violation("tileBoundary")}
          if !overrideCollision && (plot.obstructed(by:built.net,except:l.road) || index.overlaps(plot,t.lots)) {throw Violation("plotOccupied")}
          if copy {
            try t.pay(l.duplicationCost)
            var replica=Lot(id:t.nextID,kind:l.kind,center:l.center,tangent:l.tangent,road:l.road,index:l.index,district:l.district,born:t.hour)
            replica.pattern=l.pattern
            replica.leisureSite=l.leisureSite;replica.fullSizeStadium=l.fullSizeStadium;replica.tint=l.tint;replica.edition=l.edition;replica.wing=l.wing;replica.customization=l.customization
            replica.foundationOffset=l.foundationOffset;replica.parking=l.parking;replica.license=l.license
            replica.plant=l.plant;replica.output=l.output;replica.level=l.level
            replica.yard=l.yard;replica.equipment=l.equipment;replica.purchaseTerms=l.purchaseTerms
            t.nextID+=1;l=replica
          }
          l.attachWater(city.land)
          index.add(l);t.lots.append(l);added.append(l)
        }
      }
      t.lots.sort{$0.id<$1.id}
      try t.validateCampuses()
      guard t.reconcile() else{throw Violation("funds")}
      try commitTown(t,before:copy ? []:chosen,after:added)
      groupIDs=Set(added.map(\.id));focusPoint=transform.pivot+delta;resetTransform()
    }catch{toast(local(error))}
  }
  func readFile(_ task:String) {
    guard !busy,!saving else{return}
    let picker=NSOpenPanel()
    picker.allowedContentTypes=task=="loadModel" ? ["gltf","glb","usd","usda","usdc","usdz","json"].compactMap{UTType(filenameExtension:$0)}:task=="loadPattern" ? [.json,.felicityBlueprint]:[.json]
    guard picker.runModal() == .OK,let url=picker.url else{return}
    if task=="loadLanguage" {selectLanguage(at:url);return}
    if task=="loadModel" {
      loadContent("assetLoading"){
        let snapshot=try await AssetAdapter.reload(url)
        return ModelOrigin(url:url,stamp:snapshot.stamp,data:snapshot.asset.levels[0])
      }apply:{[self] model in
        try installModel(model)
        version+=1;toast("assetLoaded")
      }failed:{[self] error in toast(assetMessage(error))}
    }else if task=="loadPattern" {
      loadContent("assetLoading"){
        try Drawing.read(url)
      }apply:{[self] drawing in
        blueprint=drawing;chooseDetailTool(.prefab)
        version+=1;toast("assetLoaded")
      }failed:{[self] error in toast(assetMessage(error))}
    }
  }

}
