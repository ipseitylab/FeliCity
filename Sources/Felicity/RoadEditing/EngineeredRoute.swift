import Foundation
import simd
import FelicityContracts

enum Formation:String,CaseIterable,Codable,Sendable {
    case followGrade,manualDeck,coveredBore,reinforcedBank,retainingFace
    var icon:String {
        switch self {
        case .followGrade:"point.topleft.down.to.point.bottomright.curvepath"
        case .manualDeck:"road.lanes.curved.right"
        case .coveredBore:"mountain.2.fill"
        case .reinforcedBank:"triangle.lefthalf.filled"
        case .retainingFace:"rectangle.split.3x3"
        }
    }
}
enum BankTreatment:Int,Codable,Sendable {case natural,mesh,wall}
enum ElevationReference:String,CaseIterable,Sendable {case relativeTerrain,absoluteDatum,holdLevel,gradePercent}
struct SurveyStake:Codable,Equatable,Sendable {
    var point:V3
    var incoming:Formation = .followGrade
    var host:Int?
    var valid:Bool {
        abs(point.x)<=WorldScale.half && abs(point.z)<=WorldScale.half && abs(point.y)<=300 &&
        (host.map{(1..<1_000_000_000).contains($0)} ?? true)
    }
}
struct EngineeredRoute:Codable,Equatable,Sendable {
    var stakes=[SurveyStake]()
    var curved=true
    var valid:Bool { (2...128).contains(stakes.count) && stakes.allSatisfy(\.valid) }
    /// Use real lane-centre sockets for a one-lane ramp between two through
    /// roads. A local side street terminating at a junction keeps that junction.
    private func sockets(_ plan:Plan,_ style:Section)throws->(RampSocket,RampSocket,StackRamp)? {
        guard style.kind == .slip,style.count==1,style.sign(0)==1,
              let first=stakes.first,let last=stakes.last,
              let a=plan.roads.first(where:{$0.id==first.host}),
              let b=plan.roads.first(where:{$0.id==last.host}),a.id != b.id,
              a.deckCandidate,b.deckCandidate else{return nil}
        let u=Chainage(a.path),v=Chainage(b.path)
        let m=u.closest(first.point.plane),n=v.closest(last.point.plane)
        guard min(m,n,u.length-m,v.length-n)>14 else{return nil}
        func side(_ r:Road,_ use:V2,_ tangent:V2)->Int {
            let preferred=dot(use,tangent)<0 ? -1:1
            return r.section.driveSide(preferred).isEmpty ? -preferred:preferred
        }
        let p=side(a,(stakes[1].point-first.point).plane,u.tangent(m))
        let q=side(b,(last.point-stakes[stakes.count-2].point).plane,v.tangent(n))
        let length=distance(first.point.plane,last.point.plane)
        let taper=clamp(length*0.126,30,62)
        guard let start=RampSocket(a,axis:u,sign:p,station:m,out:true,taper:taper,upper:false,rise:nil,fitted:true),
              let end=RampSocket(b,axis:v,sign:q,station:n,out:false,taper:taper,upper:true,rise:nil,fitted:true),
              start.inside,end.inside else{throw Violation("rampLength")}
        var link=StackRamp(lower:a.id,upper:b.id,lowAt:m,highAt:n,sign:p,alignment:q*p,climbing:true)
        link.edge=start.service ? start.shelf+3.04:0
        link.taper=taper;link.shelter=start.apron+12
        if end.service {link.upperEdge=end.shelf+3.04;link.upperShelter=end.apron+12}
        link.adjusted=true
        return (start,end,link)
    }
    func build(_ plan:Plan,land:Land,style:Section,id:Int)throws->Road {
        guard valid,style.valid,zip(stakes,stakes.dropFirst()).allSatisfy({distance($0.point.plane,$1.point.plane)>=6}) else{throw Violation("short")}
        var s=style
        s.elevation=0;s.profile = .automatic
        var nodes=stakes
        let sockets=try sockets(plan,style)
        var lead=V2?.none,exit=V2?.none
        if let (a,b,_)=sockets {
            nodes[0].point=a.body;nodes[nodes.count-1].point=b.body
            lead=a.bearing;exit = -b.bearing
        }else if curved {
            for i in [0,nodes.count-1] {
                guard let trunk=plan.roads.first(where:{$0.id==nodes[i].host}) else{continue}
                let axis=Chainage(trunk.path),at=axis.closest(nodes[i].point.plane)
                nodes[i].point=axis.point(at)
                let vec=i==0 ? nodes[1].point-nodes[0].point:nodes[i].point-nodes[i-1].point
                let cosine=dot(unit(vec.plane),axis.tangent(at))
                if abs(cosine)>0.78 {
                    let bearing=axis.tangent(at)*(cosine<0 ? -1:1)
                    if i==0 {lead=bearing}else{exit=bearing}
                }
            }
        }
        let points=nodes.map{$0.point.plane}
        guard zip(points,points.dropFirst()).allSatisfy({distance($0,$1)>5}) else{throw Violation("short")}
        var xy=[V2]()
        if curved || sockets != nil {
            xy=Alignment.spline(points,start:lead,end:exit)
        }else{
            xy=[points[0]]
            for (a,b) in zip(points,points.dropFirst()) {xy+=Alignment.line(a,b).dropFirst()}
        }
        guard xy.count<=8192,xy.count>1,xy.allSatisfy({land.territory.owns($0,margin:s.half)}) else{throw Violation("tileBoundary")}
        let axis=Chainage(xy.map{xyz($0,0)})
        var indices=[0]
        for p in points.dropFirst() {
            let start=indices.last!+1
            guard start<xy.count,let i=xy[start...].firstIndex(where:{distance_squared($0,p)<0.0004}) else{throw Violation("tightCurve")}
            indices.append(i)
        }
        let stations=indices.map{axis.stations[$0]}
        let grades=(1..<nodes.count).map{i in
            (nodes[i].point.y-nodes[i-1].point.y)/max(0.01,stations[i]-stations[i-1])
        }
        let limit=s.designSlope
        guard grades.allSatisfy({abs($0)<=limit+0.0001}) else{throw Violation("rangeGrade")}
        // A tangent on either side of a crest/sag enters a parabolic vertical
        // transition. Keep the surveyed elevations exact, including level ties.
        var tangent=[Float](repeating:0,count:nodes.count)
        for i in 1..<nodes.count-1 {
            let a=grades[i-1],b=grades[i]
            if a*b>0 {tangent[i]=2*a*b/(a+b)}
        }
        if nodes[0].host==nil {tangent[0]=grades[0]}
        if nodes.last?.host==nil {tangent[nodes.count-1]=grades.last!}
        var path=axis.path
        var forms=[Formation]()
        for j in 1..<nodes.count {
            let start=stations[j-1],span=stations[j]-start
            let m=grades[j-1],a=tangent[j-1],b=tangent[j]
            let blend=min(0.24,36/span,max(0,(limit-abs(m))/limit*0.84))
            let middle=(m-0.5*blend*(a+b))/(1-blend)
            for i in indices[j-1]...indices[j] {
                let t=(axis.stations[i]-start)/span
                let h:Float
                if t<blend {h=a*t+(middle-a)*t*t/(2*blend)}
                else if t>1-blend {
                    let tail=1-t
                    h=m-b*tail-(middle-b)*tail*tail/(2*blend)
                }else{h=middle*t+0.5*blend*(a-middle)}
                path[i].y=nodes[j-1].point.y+h*span
                if i>indices[j-1] {forms.append(nodes[j].incoming)}
            }
            path[indices[j]]=nodes[j].point
        }
        if let (a,b,_)=sockets {
            let front=Array(a.samples().dropLast()),back=Array(b.samples().reversed().dropFirst())
            path=front+path+back
            forms=Array(repeating:.followGrade,count:front.count)+forms+Array(repeating:.followGrade,count:back.count)
        }
        guard path.count<=8192 else{throw Violation("capacity")}
        if curved || sockets != nil {
            let survey=Survey(path)
            if survey.radius<max(s.half*1.12,sockets==nil ? 5:16) {throw Violation("tightCurve")}
        }
        var road=Road(id:id,path:path,section:s,connector:sockets?.2)
        road.manual=sockets==nil ? nil:self
        try road.setFormations(forms,land:land)
        return road
    }
    func apply(to plan:inout Plan,net:Network,land:Land,style:Section,protecting:Town?)throws {
        var next=plan
        net.adoptCurves(stakes.compactMap{$0.host==nil ? nil:$0.point.plane},in:&next)
        let road=try build(next,land:land,style:style,id:next.nextID)
        next.roads.append(road);next.nextID+=1
        if road.connector==nil && (style.stacking == .interchange || style.crossDesign != nil) {
            try next.designStacks(starting:road.id,land,net,protecting:protecting)
        }
        try next.validate()
        plan=next
    }
}

extension Road {
    func bank(_ edge:Int)->BankTreatment {
        if let banks,banks.indices.contains(edge) {return banks[edge]}
        return .natural
    }
    mutating func setFormations(_ forms:[Formation],land:Land)throws {
        surveyWorks(land)
        var parts=[CivilSpan](),edges=[BankTreatment](),covered=false
        for i in forms.indices {
            let point=(path[i]+path[i+1])*0.5
            let terrain=land.h(point.plane),rise=point.y-terrain
            var ground=BankTreatment.natural
            var type=span(at:i)
            switch forms[i] {
            case .followGrade:break
            case .manualDeck:
                if rise < -0.35 {throw Violation("deckBuried")}
                type = .bridge
            case .coveredBore:
                let normal=perp(unit((path[i+1]-path[i]).plane))*(section.half+0.62)
                let roof=min(terrain,land.h(point.plane-normal),land.h(point.plane+normal))
                if roof-point.y>section.tunnelRoof+0.8 {type = .tunnel;covered=true}
                else {type=nil;ground = .wall}
            case .reinforcedBank,.retainingFace:
                guard abs(rise)<32,land.depth(point.plane)<0.45 else{throw Violation("bankDepth")}
                ground=forms[i] == .retainingFace ? .wall:.mesh;type=nil
            }
            edges.append(ground)
            if let type {
                if let last=parts.last,last.end==i,last.form==type {parts[parts.count-1].end+=1}
                else{parts.append(CivilSpan(form:type,start:i,end:i+1))}
            }
        }
        if forms.contains(.coveredBore) && !covered {throw Violation("shortBore")}
        works=parts;banks=edges.contains(where:{$0 != .natural}) ? edges:nil
    }
}
