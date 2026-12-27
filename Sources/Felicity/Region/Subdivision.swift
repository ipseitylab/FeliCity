import Foundation
import simd
import FelicityContracts

/// The tidal reach, boulevards and parcel lines share one survey transform.
/// Quay walls, bridge approaches and the beds of the two coves remain editable.
struct Subdivision {
    let plan:SettlementPlan
    let rotation:V2
    let seed:Int
    var center:V2 {plan.center}
    func vector(_ v:V2)->V2 {rotation*v.x+perp(rotation)*v.y}
    func inverse(_ v:V2)->V2 {V2(dot(v,rotation),dot(v,perp(rotation)))}
    var metropolitan:Bool {blocks>=18}
    let blocks:Int
    let pitch:Float
    let main:Int
    let quays:Bool
    let span:Float
    static let nodes=16
    var near:Int {main+1}
    var far:Int {main+4}
    var axis:Float {(Float(main)+2.5-Float(blocks)*0.5)*pitch}
    var width:Float {4.2+pitch*1.17}
    init(_ spec:MapManifest) {
        let n=spec.layout.blocks
        seed=Int(spec.seed);plan=spec.layout
        let theta=spec.layout.degrees*Float.pi/180
        rotation=V2(cos(theta),sin(theta))
        blocks=n;main=max(2,n/2);quays=spec.layout.pattern == .canal && n>=8
        pitch=plan.spacing
        span=Float(n)*pitch
    }
    func waterline(_ x:Float)->Float {
        113*sin(x/660)+58*sin(x/363+0.51)-23*cos(x/256)
    }
    func shore(_ x:Float)->Float {
        let harbour=smooth((x+170)/240)*smooth((720-x)/180)
        return (width+20*harbour+10*sin(x/318))*sqrt(max(0.02,1-pow(max(0,abs(x)-span/2-35)/736,2)))
    }
    func offset(_ u:Float,_ v:Float)->V2 {
        let a=u*pitch-span/2,b=v*pitch-span/2
        if plan.pattern == .orthogonal {return V2(a,b)}
        if plan.pattern == .fan {
            let radius=max(1400,span*1.98)
            let angle=a/radius
            return V2((radius+b)*sin(angle),(radius+b)*cos(angle)-radius)
        }
        if !quays {
            return V2(a+22*sin(b/504)+12*sin((a+b)/671),b+31*sin(a/618)+11*sin((a-b)/315))
        }
        let deviation=smooth(abs(b-axis)/850)
        let edge=smooth(abs(a)/1500)
        let bend=(1-deviation)*34*sin((b-axis)/316)+deviation*(93*sin(b/780)+31*cos((a+b)/527))
        let x=a+bend+edge*46*sin(a/368)
        let z=b+waterline(x)+deviation*(75*cos(x/768+b/533)-43*sin(b/494))
        return V2(x,z)
    }
    func point(_ u:Float,_ v:Float)->V2 {center+vector(offset(u,v))}
    func inlet(_ land:inout Land) {
        if !quays{return}
        let width=span/2+825
        let origin=center+vector(V2(0,axis))
        let a=abs(rotation)*width+abs(perp(rotation))*545
        let minPoint=origin-a,maxPoint=origin+a
        let bed=land.bed
        func carve(_ p:V2,_ old:Float)->Float{
            let local=inverse(p-origin)
            let x=local.x,y=local.y-waterline(x)
            let end=max(0,abs(x)-span/2-35)
            let shoreDist=abs(y)-shore(x)
            let head=end<=732 ? shoreDist:max(shoreDist,end-732)
            let shelf=mixF(-8.7,-1.85,smooth((head+47)/42))
            let quay=abs(x)<span/2-130 && (x > -1050 && x<761 || x>1400)
            let bank=quay ? mixF(-2.0,3.15,smooth((head+4)/9)):mixF(-2,2.08,smooth((head+4)/22))
            let foundation=mixF(quay ? 3.15:2.08,old,smooth((head-21)/95))
            let grade=head < -4 ? shelf:head<21 ? bank:foundation
            let blend=smooth((width-abs(x))/55)*smooth((545-abs(local.y))/72)
            return mixF(old,grade,blend)
        }
        land.region.edit(minPoint,maxPoint,0,core:bed,carve)
        Land.box(minPoint,maxPoint,0){i,p in
            let grade=carve(p,bed[i])
            land.bed[i]=grade
            land.water[i]=V4(max(0,-grade),0,0,0)
        }
    }
    func grid(_ axis:Int,_ key:Int)->[ClosedRange<Int>] {
        let entire=0...blocks
        if !quays{return [entire]}
        if axis==0 {
            return key>near && key<far ? []:[entire]
        }
        if key==main || (key-main)%6==0 || key==0 || key==blocks {return [entire]}
        return [0...near,far...blocks]
    }
    func profile(_ data:[V3],_ offsets:[V2],_ axis:Int,_ index:Int)->[V3] {
        if !quays || axis==0 || data.count<blocks*Self.nodes{return data}
        let height:Float=index==main ? 13.5:11.4
        var path=data
        for i in offsets.indices {
            let q=inverse(offsets[i]-center)
            let delta=abs(q.y-self.axis-waterline(q.x))
            if delta>width+89 {continue}
            let t=smooth((delta-56)/(1.54*pitch-56))
            let ramp=mixF(height,4.5,t)
            path[i].y=mixF(max(path[i].y,ramp),path[i].y,smooth((delta-width-49)/40))
        }
        return path
    }
    struct Character {
        let borough:Int
        let energy:Float
        let residential:Float
        let central:Float
        let oldTown:Bool
        let coast:Bool
        let estate:Bool
        let zone:Int
    }
    func character(row:Int,col:Int)->Character {
        let a=Float(col-main)+0.5,b=Float(row-main)+0.5
        let size=Float(main)
        let x=a/size,z=b/size
        let central=max(0,1-sqrt(x*x+z*z)*0.96)
        let key=(row/3)*128+(col/4)
        let districtChance=hashF(key*891+seed)
        func node(_ u:Float,_ v:Float,_ shape:Float)->Float {exp(-((u-x)*(u-x)+(v-z)*(v-z))*shape)}
        let downtown=node(-0.13,-0.07,16)
        let east=node(0.43,0.29,29)
        let station=node(0.76,-0.52,40)
        let market=node(-0.63,0.41,32)
        let business=max(downtown,east*0.82,station*0.71,market*0.51)
        let historical=metropolitan && ((x < -0.18 && x > -0.56 && z>0.11 && z<0.54) ||
            (x>0.15 && x<0.54 && z > -0.58 && z < -0.23))
        let coast=quays && (row==near-1 || row==far)
        let industrial=metropolitan && (x>0.7 && z<0.05 && z > -0.30 || x < -0.77 && z < -0.35)
        let mix=metropolitan ? max(0,min(1,0.49+central*0.36+0.54*(districtChance-0.5))):0.74
        let borough=(row>=main ? 2:0)+(col>=main ? 1:0)
        return Character(borough:borough,energy:business,residential:mix,central:central,oldTown:historical,
                         coast:coast,estate:industrial,zone:key)
    }
}
