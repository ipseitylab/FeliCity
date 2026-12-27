import Foundation
import simd
import FelicityContracts

enum Snap:String,CaseIterable,Codable,Sendable {case node,angle,length,grid,parallelAxis,extensionLine,contour}
struct SnapResult {
  var p:V2
  var active=[Snap]()
  var guides:[[V2]]=[]
}
enum Surveyor {
  static func snap(_ cursor:V2,from origin:V2?,enabled:Set<Snap>,plan:Plan,net:Network,land:Land,tolerance:Float)->SnapResult {
    var result=SnapResult(p:cursor)
    if enabled.contains(.node){
      if let n=net.junctions.map({$0.center.plane}).min(by:{distance($0,cursor)<distance($1,cursor)}),distance(n,cursor)<tolerance*1.4 {return SnapResult(p:n,active:[.node])}
      if let hit=net.nearest(cursor,limit:tolerance){
        var p=hit.point.plane
        if let road=plan.roads.first(where:{$0.id==hit.road}) {
          for end in [road.path.first!,road.path.last!] where distance(end.plane,cursor)<tolerance*1.3 {p=end.plane}
        }
        return SnapResult(p:p,active:[.node],guides:[[p-hit.tangent*80,p+hit.tangent*80]])
      }
    }
    if enabled.contains(.grid) {
      result.p=(cursor/Float(8)).rounded(.toNearestOrAwayFromZero)*Float(8)
      let q=result.p
      result.active.append(.grid)
      for d in [V2(1,0),V2(0,1)] {result.guides.append([q-96*d,q+96*d])}
    }
    if let a=origin,distance(a,result.p)>1 {
      let v=result.p-a
      var theta=atan2(v.y,v.x),len=length(v)
      if enabled.contains(.angle) {
        let step=Float.pi/12
        theta=(theta/step).rounded()*step
        result.active.append(.angle)
      }
      if enabled.contains(.parallelAxis),let edge=net.nearest(cursor,limit:180) ?? net.nearest(a,limit:180){
        var axis=edge.tangent
        if dot(axis,v)<0 {axis = -axis}
        if dot(unit(v),axis)>0.97 {
          theta=atan2(axis.y,axis.x);result.active.append(.parallelAxis)
          result.guides.append([edge.point.plane-axis*250,edge.point.plane+axis*250])
        }
      }
      if enabled.contains(.length){len=max(10,(len/10).rounded()*10);result.active.append(.length)}
      let u=V2(cos(theta),sin(theta))
      result.p=a+u*len
      result.guides.append([a-u*40,result.p+u*50])
    }
    if enabled.contains(.extensionLine) {
      var best=tolerance
      var line:[V2]=[]
      for node in net.junctions {
        for arm in node.arms {
          let a=node.center.plane,axis=arm.outward
          let v=cursor-a
          let error=abs(cross2(v,axis))
          if length(v)<300 && error<best {
            best=error;result.p=a+axis*dot(v,axis);line=[a,result.p+axis*35]
          }
        }
      }
      if !line.isEmpty {result.guides.append(line);result.active.append(.extensionLine)}
    }
    if enabled.contains(.contour){
      func gradient(_ p:V2)->V2 {
        let dx=V2(2,0),dy=V2(0,2)
        return V2(land.h(p+dx)-land.h(p-dx),land.h(p+dy)-land.h(p-dy))/4
      }
      let target=origin.map{land.h($0)} ?? (land.h(cursor)/2).rounded()*2
      func project(_ p:V2)->V2 {
        var q=p
        for _ in 0..<5 {
          let g=gradient(q)
          q-=g*clamp((land.h(q)-target)/max(0.0001,length_squared(g)),-90,90)
        }
        return q
      }
      let p=project(result.p)
      if distance(p,cursor)<max(28,tolerance*2) && abs(land.h(p)-target)<0.25 {
        result.p=p;result.active.append(.contour)
        for sign:Float in [-1,1] {
          var line=[p]
          for _ in 0..<13 {let q=line.last!;line.append(project(q+perp(unit(gradient(q)))*5*sign))}
          result.guides.append(line)
        }
      }
    }
    result.p=simd_clamp(result.p,V2(repeating:4-WorldScale.half),V2(repeating:WorldScale.half-4))
    return result
  }
}
extension Plan {
  static func valley(_ land:Land)throws->Plan {
    var p=Plan()
    var arterial=Section()
    arterial.trees=true
    try p.make(.spline,[V2(-830,50),V2(-385,-66),V2(-204,-60),V2(80,-10),V2(302,40),V2(660,-50)],arterial,land)
    var st=Section.preset(.street)
    st.trees=true
    try p.make(.spline,[V2(-325,-720),V2(-270,-290),V2(-204,-60),V2(-168,130),V2(-90,430)],st,land)
    try p.make(.roundabout,[V2(-204,-60)],st,land,radius:32)
    var fast=Section.preset(.freeway)
    fast.lanes=3;fast.median=false;fast.lamps=true
    try p.make(.parallel,[V2(205,-740),V2(175,-365),V2(295,20),V2(215,350),V2(220,790)],fast,land,gap:24)
    try p.make(.spline,[V2(-750,360),V2(-360,200),V2(-14,172),V2(320,164),V2(464,255)],st,land)
    return p
  }
}
