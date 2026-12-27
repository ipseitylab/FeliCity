import Foundation
import simd
import FelicityContracts

extension StackRamp {
    /// Clothoid-like lateral easements and a vertical curve with a constant
    /// grade central section. The deck starts only once clear of the merge.
    static func gradeFraction(_ fraction:Float)->Float {
        let f=clamp(fraction,0,1)
        let blend:Float=0.16
        if f<blend {return f*f/(2*blend*(1-blend))}
        if f>1-blend {let x=1-f;return 1-x*x/(2*blend*(1-blend))}
        return (f-blend*0.5)/(1-blend)
    }
    func build(_ l:Road,_ h:Road,land:Land,id:Int,axes:StackSurvey.Pair?=nil,network:Network?=nil)throws->Road {
        if let bend {return try bend.build(self,l,h,land:land,id:id,axes:axes,network:network)}
        let a=axes?.ground ?? Chainage(l.path),b=axes?.deck ?? Chainage(h.path)
        guard let lowLane=l.section.driveSide(sign).last,let highLane=h.section.driveSide(upperSign).last else{throw Violation("rampEnds")}
        let x=a.closest(b.point(highAt).plane)
        let y=b.closest(a.point(lowAt).plane)
        let len=(x-lowAt)*Float(away)
        guard len>140,(highAt-y)*Float(away*alignment)>140,len<2400,
              min(lowAt,highAt,a.length-lowAt,b.length-highAt)>=12,
              abs(dot(a.tangent(x),b.tangent(highAt)))>0.94,
              distance_squared(a.point(x).plane,b.point(highAt).plane)<182,
              distance_squared(a.point(lowAt).plane,b.point(y).plane)<182 else{throw Violation("rampLength")}
        let low=l.section.offset(lowLane)*Float(sign),high=h.section.offset(highLane)*Float(upperSign)
        let lowEdge=low+l.section.widthOfLane(lowLane)*0.5
        let highEdge=h.section.half
        let bias=dot((b.point(y)-a.point(lowAt)).plane,a.normal(lowAt))*Float(sign)
        let peak=max(lowEdge+4.35,highEdge+bias+3.54,high+bias+5.38)
        let ease=min(max(66,20*sqrt(max(1,peak-min(low,high+bias)))),len*0.415)
        let flat=min(ease*0.54,len*0.19)
        let side=Float(sign),dir=Float(upperSign)
        let count=max(64,Int(ceil(len/2)))
        var path=[V3]()
        path.reserveCapacity(count+1)
        var bridge:Int?,shelter:Float=0
        for i in 0...count {
            let t=Float(i)/Float(count),u=mixF(lowAt,x,t),v=mixF(y,highAt,t)
            let p=a.point(u),q=b.point(v)
            let outward=a.normal(u)*side,up=b.normal(v)*dir
            let station=t*len
            let nose=(station/ease).quinticEase,tail=((len-station)/ease).quinticEase
            let lateral=dot((q-p).plane,outward)
            let rim=max(peak,lateral+highEdge+3.5)
            let grade=Self.gradeFraction((station-flat)/(len-2*flat))
            let approach=p.plane+outward*mixF(low,rim,nose)
            let departure=q.plane+up*mixF(high,rim-lateral,tail)
            let pos=lerp(approach,departure,t.quinticEase)
            let lift=mixF(p.y,q.y,grade)
            if lift-p.y<5.15 {shelter=station}
            let end=i==0 || i==count
            let point=xyz(pos,lift+(end ? 0:0.017*nose*tail))
            if bridge==nil && lift-p.y>1.22 {bridge=i}
            if let net=network,i%3==0 && !end {
                var danger=false
                net.around(pos){s in
                    if s.road==lower || s.road==upper || s.road==id || s.covered || danger {return}
                    let d=(s.b-s.a).plane
                    let f=clamp(dot(pos-s.a.plane,d)/max(length_squared(d),0.00001),0,1)
                    let other=lerp(s.a,s.b,f)
                    if distance_squared(pos,other.plane)<pow(s.half+2.74,2) && abs(other.y-lift)<6.11 {danger=true}
                }
                if danger {throw Violation("rampConflict")}
            }
            guard land.territory.owns(pos,margin:3) else{throw Violation("tileBoundary")}
            path.append(point)
        }
        let survey=Survey(path)
        guard survey.grade<=10.1,survey.radius>25,let bridge else{throw Violation("rampGradient")}
        if !climbing {path.reverse()}
        var copy=self
        copy.edge=peak+3.26;copy.taper=ease;copy.shelter=max(shelter,len-ease*0.97-14)
        var s=Section.preset(.slip)
        s.configure(0,LaneControl(limit:50))
        let end=path.count-1
        let span=CivilSpan(form:.bridge,start:climbing ? bridge:0,end:climbing ? end:end-bridge)
        return Road(id:id,path:path,section:s,group:h.id,works:[span],connector:copy)
    }
}
