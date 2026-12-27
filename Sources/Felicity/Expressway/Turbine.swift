import Foundation
import simd
import FelicityContracts

extension TransferCurve {
    /// Sweep to the right then spiral left through the inside quadrant.
    /// The off-centre apex keeps opposite turns on separate sides of the
    /// diagonal and gives the same handedness with reversed road IDs.
    func turbine(_ a:V2,_ u:V2,_ b:V2,_ v:V2)throws->[V2] {
        let det=cross2(u,v)
        guard det < -0.36 else{throw Violation("rampEnds")}
        let first=cross2(b-a,v)/det,last=cross2(u,b-a)/det
        let small=min(first,last),large=max(first,last)
        guard small>55,large<small*3.1,large<1800 else{throw Violation("rampLength")}
        let pivot=a+first*u
        let width=min(small*0.28,radius)
        let direction=unit(u*1.22-v*0.78)
        let guide=width*clamp(1+dot(u,v)*0.4,0.68,1.32)
        let inlet=a+u*(first*0.31)+perp(u)*(guide*0.17)
        let outlet=b-v*(last*0.43)+perp(v)*(guide*0.11)
        let arc=Alignment.spline([a,inlet,pivot-direction*guide,outlet,b],start:u,end:v)
        guard arc.count>4,arc.count<3600 else{throw Violation("rampLength")}
        return arc
    }
}

/// Follow each host's actual height for the first part of the taper.
/// Ease its running grade to zero before climbing on the detached ribbon.
/// Distances here are metres of horizontal travel, not vertex indices.
struct RampCrest {
    struct End {
        let socket:RampSocket
        let base,lead,run,transition:Float
        init(_ socket:RampSocket,level:Float) {
            self.socket=socket
            lead=socket.taper*0.57
            base=socket.at(lead*0.77).y
            let rise=abs(level-base-0.018)
            transition=clamp(rise*1.95,8,20)
            run=max(46,rise/0.093+transition)
        }
        func height(_ d:Float,_ level:Float)->Float {
            if d<lead {
                let start=lead*0.54
                let m=max(0,d-start)
                return socket.at(d-0.5*m*m/(lead-start)).y + 0.018*(d/lead).quinticEase
            }
            let m=clamp(d-lead,0,run)
            let ease:Float
            if m<transition {ease=m*m/(2*transition)}
            else if m>run-transition {let x=run-m;ease=run-transition-x*x/(2*transition)}
            else{ease=m-transition*0.5}
            return mixF(base+0.018,level,ease/(run-transition))
        }
    }
    let low,high:End
    let length,level,delay:Float
    init(_ a:RampSocket,_ b:RampSocket,level:Float,length:Float,stagger:Bool)throws {
        self.length=length;self.level=level
        low=End(a,level:level);high=End(b,level:level)
        let slack=length-low.lead-high.lead-low.run-high.run
        guard slack>=0 else{throw Violation("rampGradient")}
        // Two left turns cross one another near the lower approach. Use
        // spare length before the upper crossing to stagger the climbs.
        delay=stagger && !a.service ? min(slack,max(0,length*0.573-low.run-low.lead)):0
    }
    func height(_ s:Float)->Float {
        if s<low.lead+low.run+delay {return low.height(min(s,max(low.lead,s-delay)),level)}
        if length-s<high.lead+high.run {return high.height(length-s,level)}
        return level
    }
}
