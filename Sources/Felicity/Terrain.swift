import Foundation
import simd
import FelicityContracts

typealias V2 = SIMD2<Float>
typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>
func clamp<T: Comparable>(_ value:T, _ a:T, _ b:T) -> T { min(b,max(a,value)) }
func perp(_ p:V2)->V2 { V2(-p.y,p.x) }
func unit(_ p:V2)->V2 { p / max(0.00001, length(p)) }
func cross2(_ a:V2,_ b:V2)->Float {a.x*b.y-a.y*b.x}
func lerp<T: SIMD>(_ a:T,_ b:T,_ u:Float)->T where T.Scalar == Float { a+(b-a)*u }
func mixF(_ a:Float,_ b:Float,_ t:Float)->Float { a+(b-a)*t }
func smooth(_ x:Float)->Float {let t=clamp(x,0,1); return t*t*(3-2*t)}
func xyz(_ p:V2,_ h:Float)->V3 {V3(p.x,h,p.y)}
extension SIMD3 where Scalar == Float { var plane:V2 {V2(x,z)} }
func hashF(_ i:Int)->Float {
  var n=UInt32(truncatingIfNeeded:i) &+ 0x734bf389
  n=(n^(n>>16)) &* 0x7feb352d
  n=(n^(n>>15)) &* 0x846ca68b
  return Float((n^(n>>16)) & 0xffffff)/Float(1<<24)
}
func noise(_ p:V2)->Float {
  let k=Int(floor(p.x))+Int(floor(p.y))*1973
  let x=smooth(p.x-floor(p.x)),y=smooth(p.y-floor(p.y))
  return mixF(mixF(hashF(k),hashF(k+1),x),mixF(hashF(k+1973),hashF(k+1974),x),y)
}
enum Brush:String,CaseIterable,Codable,Sendable {case raise,lower,level,slope,soften,flood,drain}
struct Land:Sendable {
  static let n=513, count=n*n
  static let dx:Float=4, half:Float=1024
  var radioRevision:UInt64=0
  var devices=[WaterWorks]()
  var waterMeter=WaterVariation()
  var region=RegionalSurface()
  var outerWater=RegionalWater()
  let territory=Territory()
  var bed:[Float]
  var water:WaterColumns
  init(bed:[Float],water:[V4]) {
    self.bed=bed;self.water=WaterColumns(water)
  }
  static func point(_ i:Int)->V2 { V2(Float(i%n),Float(i/n))*dx - half }
  static func coords(_ p:V2)->V2 { (p+half)/dx }
  static func index(_ p:V2)->Int {
    let q=coords(p)
    return clamp(Int(q.x.rounded()),0,n-1)+n*clamp(Int(q.y.rounded()),0,n-1)
  }
  static func sample(_ data:[Float],_ p:V2)->Float {
    let q=simd_clamp(coords(p),.zero,V2(repeating:Float(n-1)))
    let i=min(Int(q.x),n-2),j=min(Int(q.y),n-2),k=i+j*n
    let x=q.x-Float(i),y=q.y-Float(j)
    return mixF(mixF(data[k],data[k+1],x),mixF(data[k+n],data[k+n+1],x),y)
  }
  func h(_ p:V2)->Float {region.h(p,core:bed)}
  func surface(_ p:V2)->Float {if !RegionalGrid.inCore(p){return h(p)+depth(p)};let i=Self.index(p);return max(h(p),bed[i]+water[i].x)}
  static func river(_ z:Float)->Float {55+sin(z*0.006)*63+sin(z*0.014+0.8)*18}
  static func valley()->Self {
    var b=[Float](repeating:0,count:count),w=[V4](repeating:.zero,count:count)
    for i in b.indices {
      let p=point(i)
      let d=abs(p.x-river(p.y))-(54+13*cos(p.y*0.011)+6*noise(p/32))
      let hills=smooth((length(p*V2(1,0.87))-230)/650)
      let rough=noise(p/48)*2.2+noise(p/18)*0.5+noise(p/7)*0.16
      let mountain=hills*(noise(p/210)*126+noise(p/76)*19)
      let bank=2+noise(p/165)*8+rough+mountain
      let floor=Float(-6)+noise(p/56)*1.8
      let edge=mixF(floor,1.1,smooth((d+22)/32))
      b[i]=mixF(edge,bank,smooth((d-10)/82))
      w[i].x=max(0,-b[i])
    }
    var land=Land(bed:b,water:w)
    land.region.datum=SurveySheet.legacy
    return land
  }
  static func box(_ a:V2,_ b:V2,_ margin:Float,_ body:(Int,V2)->Void) {
    let lo=coords(simd_min(a,b)-margin),hi=coords(simd_max(a,b)+margin)
    if lo.x>Float(n-1) || lo.y>Float(n-1) || hi.x<0 || hi.y<0 {return}
    let x0=clamp(Int(floor(lo.x)),0,n-1),x1=clamp(Int(ceil(hi.x)),0,n-1)
    let y0=clamp(Int(floor(lo.y)),0,n-1),y1=clamp(Int(ceil(hi.y)),0,n-1)
    for j in y0...y1 {for i in x0...x1 {let k=j*n+i;body(k,point(k))}}
  }
  /// Slope and level use the untouched survey, even across many samples of one stroke.
  mutating func paint(_ brush:Brush,from a:V2,to b:V2,radius:Float,strength:Float) {
    regionalPaint(brush,from:a,to:b,radius:radius,strength:strength)
    let before=bed,start=h(a),end=h(b)
    Self.box(a,b,radius) {i,p in
      let t=clamp(dot(p-a,b-a)/max(0.001,length_squared(b-a)),0,1)
      let d=distance(p,lerp(a,b,t))/radius
      if d>=1 {return}
      let f=smooth((1-d)*1.5),s=before[i]
      let n=Self.n
      switch brush {
      case .raise: bed[i]=min(220,s+strength*f)
      case .lower: bed[i]=max(-60,s-strength*f)
      case .level: bed[i]=mixF(s,start,f)
      case .slope: bed[i]=mixF(s,mixF(start,end,t),f)
      case .soften:
        if i%n>0 && i%n<n-1 && i>=n && i<before.count-n {
          let m=(before[i-1]+before[i+1]+before[i-n]+before[i+n])*0.25
          bed[i]=mixF(s,m,f)
        }
      case .flood: water[i].x=min(80,water[i].x+strength*f)
      case .drain: water[i] *= max(0,1-strength*f/max(1e-6,water[i].x))
      }
    }
  }
  var volume:Double {water.withValues{$0.reduce(0){$0+Double($1.x)}}*Double(Self.dx*Self.dx)}
}
