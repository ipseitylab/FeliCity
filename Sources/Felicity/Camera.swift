import Foundation
import simd

enum CameraMode:String,CaseIterable,Codable,Sendable {case orbit,free,walk,ride,rail}
struct Camera:Codable,Equatable,Sendable {
  var focus=V3(-65,6,30)
  var yaw:Float = 0.33
  var pitch:Float = 0.77
  var range:Float=550
  var mode:CameraMode = .orbit
  var fov:Float=47
  var forward:V3 {V3(sin(yaw)*cos(pitch),-sin(pitch),-cos(yaw)*cos(pitch))}
  var right:V3 {V3(cos(yaw),0,sin(yaw))}
  var up:V3 {cross(right,forward)}
  var eye:V3 {focus-forward*range}
  var valid:Bool { abs(focus.x)<17000 && abs(focus.z)<17000 && abs(focus.y)<3000 && abs(yaw)<10000 && abs(pitch)<1.58 && (0...25000).contains(range) && (20...100).contains(fov) }
  /// Judge cuts in view space. A few metres can replace the entire view at
  /// street level, while a hundred metres may be a small scroll on the map.
  func canReproject(from old:Camera,aspect:Float)->Bool {
    guard mode==old.mode else{return false}
    let angle=min(fov,old.fov) * .pi/360
    let halfHeight=tan(angle)
    let scale=max(8,min(range,old.range))
    let shift=eye-old.eye
    let depth=dot(shift,forward)
    let side=abs(dot(shift,right))/aspect
    let vertical=abs(dot(shift,up))
    return abs(depth)<=scale*0.3 && max(side,vertical)<=scale*halfHeight*0.65 &&
      dot(forward,old.forward)>=cos(angle*0.65) &&
      dot(right,old.right)>=cos(angle*0.65) &&
      tan(max(fov,old.fov) * .pi/360)<=halfHeight*1.25
  }
  func matrix(aspect:Float,relativeTo origin:V3 = .zero)->simd_float4x4 {
    let e=eye-origin,r=right,u=up,f=forward
    let view=simd_float4x4(rows:[V4(r,-dot(r,e)),V4(u,-dot(u,e)),V4(f,-dot(f,e)),V4(0,0,0,1)])
    let t:Float=1/tan(fov * .pi/360)
    // Positive forward distance and infinite reversed-Z.
    return simd_float4x4(rows:[V4(t/aspect,0,0,0),V4(0,t,0,0),V4(0,0,0,0.18),V4(0,0,1,0)])*view
  }
  func pick(_ screen:V2,size:V2,terrain:GroundSurface,plan:Plan,network:Network?=nil)->V2 {
    let v=(screen*2-size)/max(1,size.y)*tan(fov * .pi/360)
    let dir=normalize(forward+right*v.x-up*v.y)
    let e=eye
    var near:Float=0,far:Float=0
    while far<51000 {
      let q=e+dir*far
      let altitude=q.y-Land.sample(terrain,q.plane)
      if altitude<=0 {break}
      near=far;far+=max(1.2,altitude*0.48)
    }
    for _ in 0..<12 {
      let t=(near+far)*0.5,p=e+dir*t
      if p.y<Land.sample(terrain,p.plane) {far=t}else{near=t}
    }
    var p=(e+dir*far).plane
    if dir.y < -0.1 {
      for _ in 0..<2 {
        let near=network.map{$0.nearest(p,limit:28)} ?? plan.nearest(p,limit:28)
        if let h=near,let r=plan.roads.first(where:{$0.id==h.road}) {
          let deck=(e+dir*((h.point.y-e.y)/dir.y)).plane
          if distance(deck,h.point.plane)<r.section.half+4 {p=deck}
        }
      }
    }
    return simd_clamp(p,V2(repeating:4-WorldScale.half),V2(repeating:WorldScale.half-4))
  }
  mutating func orbit(dx:Float,dy:Float){
    turn(yaw:dx*0.005,pitch:dy*0.005)
  }
  mutating func pan(dx:Float,dy:Float) {
    panViewport([dx,dy],height:850)
  }
  mutating func zoom(_ factor:Float,minimum:Float=8){
    dolly(factor,minimum:minimum)
  }
  static func blend(_ a:Camera,_ b:Camera,_ t:Float)->Camera {
    var c=a
    let u=smooth(t)
    c.focus=lerp(a.focus,b.focus,u)
    c.yaw=a.yaw+atan2(sin(b.yaw-a.yaw),cos(b.yaw-a.yaw))*u
    c.pitch=mixF(a.pitch,b.pitch,u);c.fov=mixF(a.fov,b.fov,u)
    // Constant scale ratios read naturally when moving from a whole city
    // to a street. Include a small offset for first-person marks at zero.
    if u<=0 {c.range=a.range}
    else if u>=1 {c.range=b.range}
    else {c.range=clamp((a.range+1)*exp(log((b.range+1)/(a.range+1))*u)-1,0,maximumDistance)}
    c.mode = .rail;return c
  }
}
struct CameraRig:Codable,Equatable,Sendable {
  var camera=Camera(),marks=[Camera]()
  // Adding a personal bookmark keeps the named prefix. Clearing all
  // viewpoints loses it, even if the player later adds the same count.
  var presetViews:Bool?
  var viewNames:[String]?
  var secondsPerView:Int?
  var playOnce:Bool?
  var visual:VisualSettings?
  var route=0,station:Float=0
  mutating func set(_ mode:CameraMode,plan:Plan,land:Land) {
    let c=camera
    if mode == .orbit {
      if let source=land.region.datum {
        let p=source.manifest.start
        camera=Camera(focus:xyz(p,max(0,land.h(p))+6),range:source.manifest.layout.blocks>0 ? 1040:630)
      }else{camera=Camera()}
      return
    }
    if mode == .ride {
      guard let hit=plan.nearest(c.focus.plane,limit:4096),
            let road=plan.roads.first(where:{$0.id==hit.road}) else{return}
      route=hit.road
      var length:Float=0,along:Float=0
      for i in 1..<road.path.count {
        let span=distance(road.path[i-1],road.path[i])
        if i==hit.i {along=length+hit.t*span}
        length+=span
      }
      station=clamp(road.section.way == .reverse ? length-along:along,0,max(0,length-0.5))
    }
    if mode == .free {camera.focus=c.eye}
    if mode == .walk {camera.focus.y=land.surface(c.focus.plane)+EyeLevel.height;camera.pitch=0.05}
    if mode == .rail {station=0}
    camera.range=0;camera.mode=mode
    update(0,plan:plan,floor:GroundSurface(land))
  }
  mutating func update(_ dt:Float,plan:Plan,floor:[Float]) {update(dt,plan:plan,floor:GroundSurface(floor))}
  mutating func update(_ dt:Float,plan:Plan,floor:GroundSurface) {
    switch camera.mode {
    case .walk:
      let ground=Land.sample(floor,camera.focus.plane)
      let feet=camera.focus.y-EyeLevel.height
      if let h=plan.nearest(camera.focus.plane,limit:5),abs(h.point.y-feet)<0.8 {
        camera.focus.y=h.point.y+EyeLevel.height
      }else{camera.focus.y=ground+EyeLevel.height}
    case .ride:
      guard let r=plan.roads.first(where:{$0.id==route}),r.path.count>1 else{camera.takeControl();return}
      station+=dt*15
      var s=station
      let path=r.section.way == .reverse ? Array(r.path.reversed()):r.path
      for i in 1..<path.count {
        let d=distance(path[i-1],path[i])
        if (s<=d || i==path.count-1) && d>0.0001 {
          // Look across the joint. Using just this segment's bearing also
          // teleports the lateral seat offset at every change of heading.
          func nearby(_ offset:Float)->V3 {
            var k=i,t=s+offset,span=d
            while t<0 && k>1 {
              k-=1;span=distance(path[k-1],path[k]);t+=span
            }
            while t>span && k<path.count-1 {
              t-=span;k+=1;span=distance(path[k-1],path[k])
            }
            return lerp(path[k-1],path[k],clamp(t/max(span,0.0001),0,1))
          }
          let reachedEnd=s>=d && i==path.count-1
          if reachedEnd {station-=s-d;s=d}
          let sight=nearby(4)-nearby(-4)
          let dir=normalize(length_squared(sight)>0.0001 ? sight:path[i]-path[i-1])
          let base=lerp(path[i-1],path[i],s/d)
          camera.focus=base+xyz(perp(unit(dir.plane))*(r.section.lanes>=2 ? 2.4:0),1.95)
          camera.yaw=atan2(dir.x,-dir.z);camera.pitch=0.04-asin(clamp(dir.y,-1,1))
          if reachedEnd {camera.takeControl()}
          return
        }
        s-=d
      }
      camera.takeControl()
    case .rail:
      guard marks.count>=2 else{camera=marks.first ?? Camera();return}
      let next=station+dt/Float(clamp(secondsPerView ?? 6,2,30))
      if playOnce==true && next>=Float(marks.count-1) {
        camera=marks[marks.count-1];camera.takeControl()
        station=Float(marks.count-1)
        return
      }
      station=next.truncatingRemainder(dividingBy:Float(marks.count))
      let i=Int(station);camera=Camera.blend(marks[i],marks[(i+1)%marks.count],station-Float(i))
    default:break
    }
  }
}
