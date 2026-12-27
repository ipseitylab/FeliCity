import Foundation
import simd

extension Section {
  var pedestrian:Bool {custom ? parts!.contains{$0.kind == .sidewalk}:walk}
  func sidewalk(_ side:Int)->Float {
    if let parts {
      let strip=side<0 ? parts.first:parts.last
      return strip?.kind == .sidewalk ? strip!.width:0
    }
    return walk ? 2:0
  }
}
struct Mouth:Sendable {
  let center:V2
  let tangent:V2
  let index:Int
  let ring:Bool
  let reach:Float
  var lead:Float=0
  var stop:V2 {center-tangent*lead}
}
extension Junction {
  var isCircle:Bool {arms.contains{$0.mouth?.ring==true}}
  var paved:Bool {arms.count>=3 && !ramp && arms.allSatisfy{$0.mouth != nil}}
  mutating func design(_ map:[Int:Road],stations:[Int:[Float]]) {
    if arms.count<3 || ramp {return}
    arms.sort{atan2($0.outward.y,$0.outward.x)<atan2($1.outward.y,$1.outward.x)}
    let size=span
    for i in arms.indices {
      let arm=arms[i]
      guard let r=map[arm.road] else{return}
      let p=r.path,last=p.count-1
      var reach=max(10,min(17,size+3))
      for other in [arms[(i+1)%arms.count],arms[(i+arms.count-1)%arms.count]] {
        let u=arm.outward,v=other.outward
        let cosine=clamp(dot(u,v),-1,1)
        let sinAngle=abs(cross2(u,v))
        if sinAngle<0.03 {continue}
        let intersect=(other.style.half+arm.style.half*cosine)/sinAngle
        let cornerRadius:Float = active?.shape?.radius ?? arm.style.corners ?? (arm.style.kind == .freeway ? 12:6.5)
        let setback=cornerRadius*sqrt(max(0,(1+cosine)/max(0.01,1-cosine)))
        reach=max(reach,min(max(55,size*3.4),intersect+setback+(arm.style.pedestrian || landing(arm)>0 ? 4.6:1.6)))
      }
      reach *= active?.shape?.stretch ?? 1
      let dir=arm.along
      var limit=r.ring ? Float(last):max(1,(dir>0 ? Float(last)-arm.pos:arm.pos)-0.995)
      for t in stations[arm.road] ?? [] {
        var gap=(t-arm.pos)*Float(dir)
        if r.ring && gap < -0.1 {gap+=Float(last)}
        if gap>0.01 {limit=min(limit,gap*0.46)}
      }
      var index=dir>0 ? Int(ceil(arm.pos)):Int(floor(arm.pos))
      index=clamp(index,0,last)
      var traveled=abs(Float(index)-arm.pos)
      func step(_ j:Int)->Int {
        if r.ring {return (j+dir+last)%last}
        return j+dir
      }
      while traveled+1<=limit {
        let next=step(index)
        if !p.indices.contains(next) || distance(p[index].plane,center.plane)>=reach {break}
        traveled+=1;index=next
      }
      var t=unit(p[min(index+1,last)].plane-p[max(0,index-1)].plane)
      if r.ring && (index==last || index==0) {t=unit(p[1].plane-p[last-1].plane)}
      let d=distance(p[index].plane,center.plane)
      if d<0.65 {return}
      arms[i].mouth=Mouth(center:p[index].plane,tangent:t*Float(dir),index:index,ring:r.ring,reach:d)
    }
    if paved && !isCircle {
      // The end of the cross-section mesh may sit well upstream of
      // the crossing. Retain the straight approaches up to the kerbs.
      var limits=[Float](repeating:.infinity,count:arms.count)
      for i in arms.indices {
        let b=(i+1)%arms.count
        let c=KerbReturn(arms[i],arms[b],node:self,quality:0)
        limits[i]=min(limits[i],c.startLead)
        limits[b]=min(limits[b],c.endLead)
      }
      for i in arms.indices {
        let arm=arms[i]
        let space=arm.mouth!.reach-4.8
        let value=min(limits[i]-(hasCrossing(arm) ? 4.1:0.7),space)
        arms[i].mouth?.lead=max(0,value)
      }
    }
  }
  func hiddenSegments(_ id:Int,last:Int)->Set<Int> {
    var hidden=Set<Int>()
    guard paved else{return hidden}
    for arm in arms where arm.road==id {
      guard let m=arm.mouth else{continue}
      var at=clamp(arm.along>0 ? Int(floor(arm.pos+0.001)):Int(ceil(arm.pos-0.001)),0,last)
      if m.ring && at==last {at=0}
      let end=(m.ring && m.index==last) ? 0:m.index
      var iterations=0
      while at != end && iterations<last {
        if at==0 && arm.along<0 {at=last}
        let segment=arm.along>0 ? at+1:at
        if segment<1 || segment>last {break}
        hidden.insert(segment)
        at+=arm.along
        if m.ring && at==last {at=0}
        iterations+=1
      }
    }
    return hidden
  }
}

extension Geometry {
  mutating func stripe(_ a:V3,_ b:V3,_ width:Float,_ color:Int) {
    let dir=unit((b-a).plane)
    let side=xyz(perp(dir)*(width*0.5),0)
    quad(a-side,a+side,b+side,b-side,color)
  }
  mutating func intersection(_ n:Junction) {
    guard n.paved else{return}
    let y=n.center.y,c=n.center
    let arms=n.arms
    let pavement=0x474e53,paint=0xdedfd5
    for index in arms.indices {
      let a=arms[index],b=arms[(index+1)%arms.count]
      let m=a.mouth!,u=m.tangent
      let na=perp(u),w1=a.style.sidewalk(a.along)
      let plus=a.style.half-w1,minus=a.style.half-a.style.sidewalk(-a.along)
      let start=m.center+na*plus
      tri(c,xyz(m.center-na*minus,y),xyz(start,y),pavement)
      let corner=KerbReturn(a,b,node:n,quality:reduced ? 0:cityMesh.active ? 1:2)
      pedestrianReturn(corner,n,from:a,to:b)
      if m.ring {continue}
      func at(_ lateral:Float,_ inward:Float,_ h:Float=0.065)->V3 {
        xyz(m.stop+na*lateral-u*inward,y+h)
      }
      if m.lead>0.001 {approachApron(a,at:y)}
      let walk=n.hasCrossing(a)
      let islands=a.style.islands.map{(middle:$0.middle*Float(a.along),half:$0.half)}
      let control=n.entry(a.id)
      if walk && !reduced {
        let style=control.crosswalkStyle ?? .zebra
        if style == .ladder || style == .pairs {
          for i:Float in [0.86,3.35] {stripe(at(-minus+0.1,i),at(plus-0.1,i),0.19,paint)}
        }
        if style != .pairs {
          let step:Float=style == .diagonal ? 1.15:0.92
          let lean:Float=style == .diagonal ? 0.68:0
          for x in stride(from:-minus+0.38,to:plus-0.5-lean,by:step){
            if islands.contains(where:{abs(x+0.22-$0.middle)<$0.half+0.18}) {continue}
            quad(at(x,0.86),at(x+0.44,0.86),at(x+0.44+lean,3.35),at(x+lean,3.35),paint)
          }
        }
      }
      // Mark the borrowed stop position on the same line as the approach.
      // Reversible strips have no permanent inbound stop marking.
      let loan=n.borrowSites.first{$0.arm==a.id}?.opposing
      for lane in 0..<a.style.count where a.style.sign(lane) == -a.along || (loan==lane && !a.style.reversible(lane)) {
        let arc=a.style
        let width=arc.custom ? arc.traveling[lane].strip.width:arc.lane
        let offset=arc.offset(lane)*Float(a.along)
        let l=offset-width/2,r=offset+width/2
        if n.isCircle || control.priority == .giveWay {
          for x in stride(from:l+0.1,to:r-0.35,by:0.59){tri(at(x,0.7),at(x+0.42,0.7),at(x+0.21,0.12),paint)}
        }else{
          let offset = -0.36-(control.stopOffset ?? 0)
          stripe(at(l+0.06,offset),at(r-0.06,offset),control.priority == .fullStop ? 0.55:0.36,paint)
        }
      }
      if !reduced {
        for island in islands {
          let custom=a.style.custom
          let half=island.half
          let reach=walk ? min(0.73,half):min(2,half*1.15)
          roundedMedian(at(island.middle,0,0),axis:-u,side:na,half:half,long:reach,
                        color:custom ? 0x638249:0x6c8144,edge:0xc8c9ba,height:custom ? 0.17:0.105,detail:cityMesh.active ? 6:16)
          if walk && !cityMesh.active && half>=0.8 {
            let x=island.middle
            quad(at(x-half,0.82,0.031),at(x+half,0.82,0.031),at(x+half,3.43,0.031),at(x-half,3.43,0.031),0xb0aca0)
            for dx:Float in [-half+0.19,half-0.19] {stripe(at(x+dx,0.98),at(x+dx,3.27),0.23,0xd5ab6b)}
          }
        }
      }
    }
    embeddedRails(n)
    if !cityMesh.active || (!reduced && n.arms.contains(where:{$0.style.custom})) {channelize(n)}
  }
}
