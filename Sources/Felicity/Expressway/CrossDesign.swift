import Foundation
import simd
import FelicityContracts

/// Independent horizontal alignments. This preference affects only new
/// grade-separated crossings. Stacked parallel carriageways have their
/// own treatment for reserving a strip and drawing on/off ramps.
enum CrossDesign:String,Codable,Sendable,CaseIterable {
    case crossSurvey,crossStraight,crossOuter,crossLeaf,crossFly,crossTurbine,crossDiamond
    static func layout(_ links:[Road])->Self {
        let forms=Set(links.compactMap{$0.connector?.bend?.form})
        if forms.contains(.diamondRamp) {return .crossDiamond}
        if forms.contains(.turbineRamp) {return .crossTurbine}
        if forms.contains(.loopRamp) {return .crossLeaf}
        if forms.contains(.skyRamp) {return .crossFly}
        return links.isEmpty ? .crossStraight:.crossOuter
    }
    static func selection(_ a:Road,_ b:Road)->Self? {
        guard a.deckCandidate,b.deckCandidate,a.section.stacking != .viaduct,
              b.section.stacking != .viaduct else{return nil}
        if a.section.crossDesign == .crossStraight || b.section.crossDesign == .crossStraight {return nil}
        if let forced=a.section.crossDesign ?? b.section.crossDesign {return forced}
        // Ordinary overpasses are through bridges. A pair of motorways or
        // an explicitly connected express deck can be fitted automatically.
        if a.section.stacking == .interchange || b.section.stacking == .interchange ||
            (a.section.kind == .freeway && b.section.kind == .freeway) {return .crossSurvey}
        return nil
    }
}

struct TransferCurve:Codable,Equatable,Sendable {
    enum Form:String,Codable,Sendable {case rightSlip,loopRamp,skyRamp,turbineRamp,diamondRamp}
    var form:Form
    var ground,deck:Float
    var radius:Float
    var summit:Float?
    // With short, varying-height approaches the climb follows the curved
    // branch instead of reserving a long parallel stretch on the host.
    var fittedRise:Bool?
    var followsCurve:Bool {form == .turbineRamp || fittedRise == true}
    var valid:Bool {
        (0...100_000).contains(ground) && (0...100_000).contains(deck)
        && (19...1800).contains(radius) && (-200...300).contains(summit ?? 0)
        && (form == .skyRamp || followsCurve) == (summit != nil)
        && !(form == .loopRamp && followsCurve)
        && !(form == .diamondRamp && followsCurve)
    }
}

/// A parallel acceleration or deceleration lane. Both ends use the host's
/// lane centre and tangent, including reversed and asymmetric sections.
struct RampSocket {
    let axis:Chainage
    let road:Road
    let sign,away:Int
    let station,offset,shelf,apron,taper:Float
    let service:Bool
    init?(_ r:Road,axis:Chainage,sign:Int,station:Float,out:Bool,taper:Float,upper:Bool,rise:Float?,fitted:Bool=false) {
        guard let lane=r.section.driveSide(sign).last else{return nil}
        self.axis=axis;road=r;self.sign=sign;self.station=station
        self.away=out ? sign:-sign
        self.taper=taper
        offset=r.section.offset(lane)*Float(sign)
        let edge=offset+r.section.widthOfLane(lane)/2
        service=r.section.walk || (0..<r.section.count).contains{i in
            r.section.offset(i)*Float(sign)>edge && r.section.role(i) != .drive
        }
        shelf=service ? edge+3.76:max(edge+3.74,r.section.half+3.34)
        var extra:Float=service ? (fitted ? 126:108):0
        if service && fitted {
            let gain=axis.point(station+Float(away)*156).y-axis.point(station).y
            extra+=clamp((gain-1.55)*12,0,75)
        }
        if let rise {
            apron=max(taper,extra,25+abs(rise-axis.point(station).y)*13.8)
        }else{apron=max(taper,extra)}
    }
    var inside:Bool {
        let end=station+Float(away)*apron
        return min(station,end)>13 && max(station,end)<axis.length-13
    }
    func at(_ d:Float)->V3{
        let m=station+Float(away)*d
        let v=axis.normal(m)*Float(sign)
        let x=mixF(offset,shelf,(d/taper).quinticEase)
        return axis.point(m)+xyz(v*x,0)
    }
    var body:V3 {at(apron)}
    var bearing:V2 {unit((at(apron)-at(apron-1.8)).plane)}
    func samples()->[V3] {
        let steps=max(18,Int(ceil(apron/2.25)))
        return (0...steps).map{at(apron*Float($0)/Float(steps))}
    }
}

extension TransferCurve {
    // A quintic Bézier has zero endpoint curvature: the first three
    // control points and last three control points are collinear.
    static func turn(_ a:V2,_ u:V2,_ b:V2,_ v:V2,outer:Bool,early:Bool=false)throws->[V2] {
        let determinant=cross2(u,v)
        guard abs(determinant)>0.36,(determinant>0)==outer else{throw Violation("rampEnds")}
        let sa=cross2(b-a,v)/determinant,sb=cross2(u,b-a)/determinant
        guard min(sa,sb)>24,max(sa,sb)<min(sa,sb)*3.2 else{throw Violation("rampLength")}
        let m:Float=outer ? (early ? 0.124:0.202):0.277
        let n:Float=outer ? (early ? 0.238:0.412):0.539
        let p1=a+u*(m*sa),p2=a+u*(n*sa),p3=b-v*(n*sb),p4=b-v*(m*sb)
        let count=max(30,Int(ceil((sa+sb)/2.76)))
        guard count<=2400 else{throw Violation("rampLength")}
        var path=[V2]();path.reserveCapacity(count+1)
        for i in 0...count {
            let t=Float(i)/Float(count),s=1-t
            let t2=t*t,t3=t2*t,s2=s*s,s3=s2*s
            let first=a*(s3*s2)+p1*(5*s3*s*t)+p2*(10*s3*t2)
            let second=p3*(10*s2*t3)+p4*(5*s*t3*t)+b*(t2*t3)
            path.append(first+second)
        }
        return path
    }
    // Integrate heading with short linear-curvature easements at each end.
    // A quintic correction fits independently edited tie points without
    // changing either tangent. Reject excessive distortion in the survey.
    func loop(_ a:V2,_ u:V2,_ b:V2,_ v:V2)throws->[V2] {
        let angle=atan2(cross2(u,v),dot(u,v))
        guard angle < -0.61,angle > -2.47 else{throw Violation("rampEnds")}
        let theta=Float.pi*2+angle
        let eased:Float=0.052
        let length=theta*radius/(1-eased),count=max(96,Int(ceil(length/1.95)))
        guard count<=3200 else{throw Violation("rampLength")}
        let ds=length/Float(count),right=perp(u)
        var path=[V2.zero];path.reserveCapacity(count+1)
        var delta=V2.zero
        for i in 0..<count {
            let t=(Float(i)+0.5)/Float(count)
            let f:Float
            if t<eased {f=t*t/(2*eased*(1-eased))}
            else if t>1-eased {let e=1-t;f=1-e*e/(2*eased*(1-eased))}
            else{f=(t-eased/2)/(1-eased)}
            let k=f*theta
            delta+=(u*cos(k)+right*sin(k))*ds
            path.append(delta)
        }
        let error=b-a-delta
        guard simd_length(error)<radius*0.96 else{throw Violation("rampGradient")}
        for i in path.indices {
            path[i]+=a+error*(Float(i)/Float(count)).quinticEase
        }
        return path
    }
}
