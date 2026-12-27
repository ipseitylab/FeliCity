import Foundation
import simd

extension Geometry {
  /// Populate the diverging/merging triangular gore, using actual separation,
  /// even for a curved trunk. Stop striping once the two roads are independent.
  mutating func gore(_ road:Road,_ path:[V3],_ widths:[Float],_ nodes:[Junction],_ net:Network){
    guard road.section.kind == .slip else{return}
    let xy=path.map(\.plane)
    for j in nodes where j.ramp {
      guard let parent=j.arms.first(where:{$0.road != road.id && $0.style.kind != .slip}) else{continue}
      let tie=j.rampTies?.first(where:{$0.branch==road.id})
      var border=parent.style.asphalt*0.5
      if let tie,tie.lower || tie.link.upperEdge != nil,let outer=parent.style.driveSide(tie.sign).last {
        border=parent.style.offset(outer)*Float(tie.sign)+parent.style.widthOfLane(outer)*0.5
      }
      let reverse=distance(j.center,road.path.last!)<distance(j.center,road.path[0])
      var previous:(V3,V3)?,started=false
      var spacing:Float=0
      for k in path.indices {
        let i=reverse ? path.count-1-k:k
        let p=path[i]
        if distance(j.center,p)>125 {break}
        var foot:V3?,best:Float=50
        net.around(p.plane){edge in
          if edge.road != parent.road {return}
          let d=edge.b-edge.a
          let t=clamp(dot(p.plane-edge.a.plane,d.plane)/max(.ulpOfOne,length_squared(d.plane)),0,1)
          let q=lerp(edge.a,edge.b,t)
          let gap=distance(p.plane,q.plane)
          if gap<best {best=gap;foot=q}
        }
        guard let base=foot,abs(base.y-p.y)<1.5 else{if started{break};continue}
        let direction=unit(p.plane-base.plane)
        let normal=perp(Alignment.tangent(xy,i))
        let side:Float=dot(normal,direction)>0 ? 1:-1
        let outside=base+xyz(direction*(border-0.18),0.08)
        let inside=p-xyz(normal*(side*widths[i]*(road.section.asphalt/2-0.18)),-0.09)
        let gap=dot(inside.plane-outside.plane,direction)
        if gap>7 {break}
        if gap<0.05 {continue}
        if let (x,y)=previous {
          let lift=V3(0,0.044,0)
          quad(x,y,inside,outside,0x474e53)
          stripe(x+lift,outside+lift,0.20,0xf1eedb)
          stripe(y+lift,inside+lift,0.20,0xf1eedb)
          let dist=distance(x,outside)
          spacing+=dist
          if spacing>2.7 && gap>0.45 {
            let center=(x+y)*0.5+lift
            stripe(outside+lift,center,0.31,0xe2dfce);stripe(inside+lift,center,0.31,0xe2dfce)
            spacing-=2.7
          }
        }
        previous=(outside,inside);started=true
      }
    }
  }
}
