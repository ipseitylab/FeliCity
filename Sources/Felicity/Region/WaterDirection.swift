import Foundation
import simd
import FelicityContracts
import CivicCore

/// Directions can come from a live current, head difference, an authored
/// course or the survey that made the river. A sea, lake or tidal slack can
/// genuinely have no upstream; never substitute wind for water movement.
struct ChannelIndex:Sendable {
    struct Part:Sendable {
        var a,b:V2
        var radius:Float
        var delta:V2 {b-a}
    }
    struct Node:Sendable {
        var low,high:V2
        var lo,hi:Int
        var left=0,right=0
    }
    private var lines=[Part]()
    private var tree=[Node]()
    init(_ spec:MapManifest) {
        let reaches=spec.channels ?? Self.generated(spec)
        for reach in reaches {
            for (a,b) in zip(reach.path,reach.path.dropFirst()) where distance_squared(a,b)>0.01 {
                lines.append(.init(a:a,b:b,radius:reach.width*0.5))
            }
        }
        if !lines.isEmpty {_=branch(0,lines.count)}
    }
    private mutating func branch(_ a:Int,_ b:Int)->Int {
        var low=V2(repeating:Float.infinity),high = -low
        for j in a..<b {
            let e=lines[j]
            low=simd_min(low,simd_min(e.a,e.b)-e.radius)
            high=simd_max(high,simd_max(e.a,e.b)+e.radius)
        }
        let id=tree.count
        tree.append(Node(low:low,high:high,lo:a,hi:b))
        if b-a>8 {
            let i=high.x-low.x>high.y-low.y ? 0:1
            lines[a..<b].sort{$0.a[i]+$0.b[i]<$1.a[i]+$1.b[i]}
            let mid=(a+b)/2
            let left=branch(a,mid),right=branch(mid,b)
            tree[id].left=left;tree[id].right=right
        }
        return id
    }
    func heading(_ p:V2)->V2? {
        if tree.isEmpty{return nil}
        var best:Float=1,dir:V2?
        func find(_ n:Int) {
            let node=tree[n]
            if p.x<node.low.x || p.y<node.low.y || p.x>node.high.x || p.y>node.high.y{return}
            if node.right>0 {find(node.left);find(node.right);return}
            for i in node.lo..<node.hi {
                let edge=lines[i],v=edge.delta
                let u=clamp(dot(p-edge.a,v)/length_squared(v),0,1)
                let d=distance_squared(p,edge.a+v*u)/(edge.radius*edge.radius)
                if d<best {best=d;dir=unit(v)}
            }
        }
        find(0)
        return dir
    }
    /// These are survey curves, built with the relief generator's seed
    /// and the local settlement transform. Imported elevation rasters can
    /// supply their own, including an explicit empty list for still basins.
    static func generated(_ spec:MapManifest)->[ChannelSurvey] {
        var lines=[ChannelSurvey]()
        func course(_ from:Float,_ to:Float,_ width:Float,_ f:(Float)->V2) {
            let steps=clamp(Int(ceil(abs(to-from)/48)),1,1023)
            let p=(0...steps).map{f(mixF(from,to,Float($0)/Float(steps)))}
            lines.append(ChannelSurvey(p,width:width))
        }
        let plan=Subdivision(spec)
        if plan.quays {
            let origin=plan.center+plan.vector(V2(0,plan.axis))
            let radius=plan.span/2+701
            course(-radius,radius,2*plan.width+92){origin+plan.vector([$0,plan.waterline($0)])}
        }
        let phase=fel_survey_phase(spec.seed)
        func river(_ z:Float)->Float {740*sin(z*0.00056+phase)+161*sin(z*0.00138+phase*0.75)}
        switch spec.form {
        case .valley:
            func valley(_ z:Float)->V2 {
                let dx=smooth((abs(z)-1050)/2400)*(380*sin(z*0.00108)+690*sin(z*0.00042))
                let sea:Float=12900+1300*sin(z/1850)+380*sin(z/485)
                return V2(Land.river(z)+dx+smooth((z-6900)/3900)*sea*0.81,z)
            }
            course(-16384,6900,172,valley)
            course(6900,10300,420,valley)
            course(10300,16384,1376,valley)
            course(-7250,-140,128){V2($0,4210-sin($0/310)*150)}
        case .estuary:
            course(-16384,2400,536){V2(river($0),$0)}
            course(2400,12640,1500){V2(river($0),$0)}
            course(1080,12640,565){z in
                let fork=river(z)+(z-1090)*0.57+320*sin(z*0.00138+phase*0.75)
                return V2(fork,z)
            }
        case .mesa:
            course(-16384,5820,240){V2(river($0)*1.49,$0)}
            course(10100,16384,240){V2(river($0)*1.49,$0)}
        case .fjord,.isles,.strait,.heightfield,.lagoon,.caldera:break
        }
        return lines
    }
}
struct WaterHeading:Sendable {
    enum Source:String,Sendable {case localDischarge,riverSurvey,surfaceGradient,slackWater}
    var axis:V2 = .zero
    var speed:Float=0
    var source:Source = .slackWater
}
extension Land {
    /// Average discharge over the wetted cross-section, never the velocities
    /// of dry or almost-dry cells. An actual reversal overrides the chart.
    func waterHeading(_ p:V2)->WaterHeading {
        let sample=fluid(p)
        guard sample.x>0.055 else{return WaterHeading()}
        let d:Float=RegionalGrid.inCore(p) ? 4:8
        var body=sample*3
        for q in [V2(d,0),V2(-d,0),V2(0,d),V2(0,-d)] {
            let c=fluid(p+q)
            if c.x>0.055 {body+=c}
        }
        let velocity=V2(body.y,body.z)/body.x
        let speed=length(velocity)
        if speed>=0.024 {return WaterHeading(axis:unit(velocity),speed:speed,source:.localDischarge)}
        let step=d*2
        func head(_ q:V2)->Float {
            if let a=wetStage(p-q),let b=wetStage(p+q){return a-b}
            return 0
        }
        let gradient=V2(head([step,0]),head([0,step]))
        if length_squared(gradient)>0.0036 {
            return WaterHeading(axis:unit(gradient),source:.surfaceGradient)
        }
        if let v=region.datum?.hydrograph.heading(p) {
            return WaterHeading(axis:v,source:.riverSurvey)
        }
        return WaterHeading()
    }
}
