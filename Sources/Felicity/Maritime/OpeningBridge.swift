import Foundation
import simd
import FelicityContracts

enum SpanDesign:String,CaseIterable,Codable,Sendable {
    case rollingLift,doubleBascule,verticalLift,swingDeck
    var seconds:Float {
        switch self{case .rollingLift:8;case .doubleBascule:7;case .verticalLift:10;case .swingDeck:12}
    }
}
enum SpanState:String,Codable,Sendable{
    case roadOpen,spanWarning,drainingDeck,raisingSpan,waterOpen,loweringSpan,roadRelease
}
enum SpanRequest:String,Codable,CaseIterable,Sendable{
    case spanAuto,roadPriority,waterPriority
}

struct OpeningBridge:Codable,Equatable,Identifiable,Sendable {
    let id:Int
    let design:SpanDesign
    let center:V3
    let axis:V2
    let radius,halfWidth:Float
    var state:SpanState = .roadOpen
    var order:SpanRequest = .spanAuto
    var elapsed:Float=0
    var progress:Float=0
    var quiet:Float=0
    var cycles=0
    var requests=0
    var waiting=0
    var red:Bool {state != .roadOpen && state != .spanWarning}
    var clear:Bool {state == .waterOpen}
    var stopLine:Float {radius+(design == .swingDeck ? halfWidth+6:5.4)}
    var motion:Float {smooth(progress)}
    var raise:Float {24.8}
    var aperture:Float {
        switch design {
        case .rollingLift:return 2*radius*0.74
        case .doubleBascule:return 2*radius*0.76
        case .verticalLift:return 2*radius-4
        case .swingDeck:return 2*radius-halfWidth-4
        }
    }
    var valid:Bool {
        id>0 && id<1_000_000_000 && WorldScale.contains(center.plane) && abs(center.y)<1000
        && abs(length_squared(axis)-1)<0.001 && (10...66).contains(radius) && (1...80).contains(halfWidth)
        && (0...1).contains(progress) && (0...100000).contains(elapsed) && (0...100000).contains(quiet)
        && (0...1_000_000_000).contains(cycles) && (0...10000).contains(requests) && (0...10000).contains(waiting)
        && (state == .raisingSpan || state == .loweringSpan || progress==(state == .waterOpen ? 1:0))
    }
    init(_ road:Road,design:SpanDesign,at hit:Hit,radius:Float,net:Network)throws{
        guard road.navigation==nil else{throw Violation("fixedDeck")}
        guard road.section.profile == .bridge,!road.ring,road.path.count>2,road.id==hit.road,
              (10...66).contains(radius) else{throw Violation("marinePickBridge")}
        self.id=road.id;self.design=design
        center=hit.point;axis=hit.tangent;halfWidth=road.section.half
        self.radius=radius
        guard valid,fits(road),net.junctions.allSatisfy({n in
            !n.arms.contains(where:{$0.road==id}) || distance(n.center.plane,center.plane)>n.span+stopLine+10
        }) else{throw Violation("spanTooShort")}
    }
    func fits(_ r:Road)->Bool {
        guard r.navigation==nil,r.section.profile == .bridge,r.id==id,abs(r.section.half-halfWidth)<0.1,
              let start=r.path.first,let end=r.path.last,
              dot(start.plane-center.plane,axis) < -stopLine-7,
              dot(end.plane-center.plane,axis)>stopLine+7,
              design != .swingDeck || radius>halfWidth+6 else{return false}
        var found=false
        for p in r.path {
            let d=p.plane-center.plane
            if abs(dot(d,axis))>stopLine+6 {continue}
            guard abs(dot(d,perp(axis)))<1.02,abs(p.y-center.y)<1.7 else{return false}
            found=true
        }
        return found
    }
    func admits(_ point:V2,heading:V2,hull:SeaHull,water:Float)->Bool{
        let x=dot(point-center.plane,axis)
        let skew=max(0.05,abs(cross2(axis,heading)))
        // For a swing bridge the deck rotates around the left abutment.
        let offset=design == .swingDeck ? halfWidth*0.5:0
        return abs(x-offset)+(hull.beam*0.5+1.2)/skew<aperture*0.5
            && (design != .verticalLift || water+hull.mast+0.73<center.y+raise-1.35)
    }
    func local(_ pos:V3)->V2{
        let d=pos.plane-center.plane
        return V2(dot(d,axis),dot(d,perp(axis)))
    }
    func deckOccupied(_ m:Move)->Bool{
        guard m.travelsOnRoad,abs(m.position.y-center.y)<4.6 else{return false}
        let p=local(m.position)
        // A slow rider between the stop stripe and the hinge has already
        // committed. Keep the lock until even the trailing axle is outside.
        let gap=abs(p.x)-stopLine-m.dimensions.x*0.5
        return gap < -0.19 && abs(p.y)<halfWidth+m.dimensions.y*0.5+1.1
    }
    /// A vehicle already past the stop bar must clear the deck, including
    /// emergency vehicles, bicycles and pedestrians.
    func limit(_ pos:V3,heading:V2,extent:Float,speed:Float,brake:Float)->Float?{
        guard state != .roadOpen,abs(pos.y-center.y)<5.2 else{return nil}
        let p=local(pos),along=dot(heading,axis)
        guard abs(p.y)<halfWidth+2.2,abs(along)>0.56,p.x*along<0 else{return nil}
        let remaining=abs(p.x)-stopLine-extent
        if remaining < -0.19 {return nil}
        if state == .spanWarning && remaining<speed*speed/max(0.12,brake*2)+0.58*speed{return nil}
        return max(0,remaining)
    }
    mutating func tick(_ dt:Float,requests count:Int,shipInside:Bool,deckBusy:Bool,queue:Int) {
        requests=count;waiting=queue
        elapsed=min(99999,elapsed+dt)
        quiet=shipInside ? 0:min(99999,quiet+dt)
        let requested=count>0 && order != .roadPriority || order == .waterPriority
        func change(_ next:SpanState){state=next;elapsed=0}
        switch state {
        case .roadOpen:
            if requested && (elapsed>=9 || cycles==0) {change(.spanWarning)}
        case .spanWarning:
            if !requested && !shipInside {change(.roadOpen)}
            else if elapsed>=3.2 {change(.drainingDeck)}
        case .drainingDeck:
            if !requested && !shipInside {change(.roadRelease)}
            else if !deckBusy && elapsed>=1.6 {change(.raisingSpan)}
        case .raisingSpan:
            if deckBusy {elapsed=progress*design.seconds;return}
            progress=min(1,elapsed/design.seconds)
            if progress>=1 {change(.waterOpen);quiet=0}
        case .waterOpen:
            // Never lower into a ship. When a road queue builds, cap a group
            // at one opening and let the next ship request the following one.
            if !shipInside && quiet>2 && elapsed>=4 && (!requested || (order == .spanAuto && elapsed>46 && queue>0)) {
                change(.loweringSpan)
            }
        case .loweringSpan:
            if shipInside {state = .raisingSpan;elapsed=progress*design.seconds;return}
            progress=max(0,1-elapsed/design.seconds)
            if progress<=0 {cycles=min(999999999,cycles+1);change(.roadRelease)}
        case .roadRelease:
            if elapsed>1.5 {change(.roadOpen)}
        }
    }
}
