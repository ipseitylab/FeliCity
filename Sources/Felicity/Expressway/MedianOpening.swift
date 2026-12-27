import Foundation
import simd
import FelicityContracts

/// A protected U-turn is an actual break in the divider. Location and
/// aperture are measured in metres along the edited road, outside junctions.
struct MedianOpening:Codable,Equatable,Sendable,Identifiable {
    let id:Int
    var station:Float
    static let widthRange:ClosedRange<Float>=9...54
    static let minimumBorrowWidth:Float=18
    var width:Float=19
    var widthBounds:ClosedRange<Float> {
        self.borrow==nil ? Self.widthRange:Self.minimumBorrowWidth...Self.widthRange.upperBound
    }
    var direction:Direction = .forward
    // Zero selects the first opposite lane with sufficient turning radius.
    var landing=0
    /// The shared entry has one approach. Retain the stored sign for saves
    /// written before U-turns and borrowing used the same direction.
    var borrow:Int?
    var borrowOnly:Bool?
    var sign:Int {direction == .reverse ? -1:1}
    mutating func face(_ next:Direction) {
        direction=next == .reverse ? .reverse:.forward
        if borrow != nil {borrow=sign}
    }
    var valid:Bool {
        (1..<1_000_000_000).contains(id) && (0...100000).contains(station)
        && direction != .both && (borrow==nil || borrow==sign) && (borrowOnly != true || borrow != nil)
        && Self.widthRange.contains(width) && (0...8).contains(landing)
    }
    func allows(_ sign:Int)->Bool {borrowOnly != true && sign==self.sign && direction != .both}
    func covers(_ m:Float,margin:Float=0)->Bool {abs(m-station)<=width*0.5+margin}
}
extension MedianOpening {
    init(from decoder:Decoder)throws {
        let data=try decoder.container(keyedBy:CodingKeys.self)
        let dir=try data.decode(Direction.self,forKey:.direction)
        let loan=try data.decodeIfPresent(Int.self,forKey:.borrow)
        self.init(id:try data.decode(Int.self,forKey:.id),station:try data.decode(Float.self,forKey:.station),
                  width:try data.decode(Float.self,forKey:.width),direction:dir,
                  landing:try data.decode(Int.self,forKey:.landing),borrow:loan,
                  borrowOnly:try data.decodeIfPresent(Bool.self,forKey:.borrowOnly))
        if loan == 1 || loan == -1 {direction=loan == 1 ? .forward:.reverse}
        else if dir == .both {direction = .forward}
    }
}
enum MedianNode:Sendable {case turningHead,midBlock}
extension Section {
    var twoWayRoad:Bool {
        kind != .rail && kind != .slip && (0..<count).contains{role($0) == .drive && sign($0)>0}
        && (0..<count).contains{role($0) == .drive && sign($0)<0}
    }
    func driveSide(_ dir:Int)->[Int] {
        let lanes=(0..<count).filter{role($0) == .drive && sign($0)==dir && !reversible($0)}
        return dir>0 ? lanes:Array(lanes.reversed())
    }
    // Median boundaries are permanent civil geometry, even while a lane
    // is draining or running in reverse. Ramps still use fixed lanes only.
    func medianLanes(_ dir:Int)->[Int] {
        let lanes=(0..<count).filter{role($0) == .drive && sign($0)==dir}
        return dir>0 ? lanes:Array(lanes.reversed())
    }
    /// Outer boundaries of the median, even with an asymmetric cross section.
    var middleEdges:V2? {
        guard let a=medianLanes(-1).first,let b=medianLanes(1).first,b>a else{return nil}
        let x=offset(a)+widthOfLane(a)*0.5,y=offset(b)-widthOfLane(b)*0.5
        if custom && layout.contains(where:{range in
            range.center>x && range.center<y && ![StripKind.green,.pierReserve,.shoulder].contains(range.strip.kind)
        }) {return nil}
        return [x,y]
    }
    var allowsMedian:Bool {kind != .freeway && twoWayRoad && middleEdges != nil}
}
extension Road {
    var cutsValid:Bool {
        guard let openings else{return true}
        guard openings.count<=96,!openings.isEmpty,!ring,section.allowsMedian,
              openings.allSatisfy(\.valid),Set(openings.map(\.id)).count==openings.count else{return false}
        let count=Chainage(path).length
        var previous:Float=8
        for opening in openings {
            guard opening.station-opening.width*0.5>=previous,opening.station+opening.width*0.5<=count-8 else{return false}
            previous=opening.station+opening.width*0.5+10
        }
        return true
    }
    func medianClear(_ at:Float,margin:Float=0)->Bool {
        openings?.contains{$0.covers(at,margin:margin)}==true
    }
    func validateOpening(_ value:MedianOpening,_ net:Network)throws {
        let path=net.fitted(self)
        let axis=Chainage(path)
        guard value.valid,!ring,section.allowsMedian else{throw Violation("medianUnavailable")}
        let m=value.station,w=value.width/2
        guard m>=w+8,m<=axis.length-w-8,!(openings ?? []).contains(where:{$0.id != value.id && abs($0.station-m)<w+$0.width*0.5+10})
            else{throw Violation("medianSpace")}
        for j in net.byRoad[id] ?? [] {
            let n=net.junctions[j]
            let required=n.arms.filter{$0.road==id}.compactMap{$0.mouth?.reach}.max() ?? n.span
            if distance(n.center.plane,axis.point(m).plane)<w+required+6 {throw Violation("medianSpace")}
        }
        if (navigation ?? []).contains(where:{axis.stations[$0.from]-w<m && axis.stations[$0.to]+w>m}) {throw Violation("medianSpace")}
        try validateBorrowing((openings ?? []).filter{$0.id != value.id}+[value],net:net)
        guard dot(axis.tangent(m-w),axis.tangent(m+w))>0.92,
              let node=Junction.atDivider(self,axis:axis,opening:value,terminal:nil),
              value.borrowOnly==true || node.links.contains(where:{node.turn($0) == .turnAround}) else{throw Violation("medianRadius")}
    }
}
extension Junction {
    /// Only these explicit turn paths and real junction turn permissions
    /// connect opposing carriageways. No length-zero reversal at a frontage.
    static func atDivider(_ r:Road,axis:Chainage,opening:MedianOpening?,terminal:Bool?)->Junction? {
        let s=r.section
        guard axis.length>11,s.twoWayRoad,!r.ring else{return nil}
        let m=opening?.station ?? (terminal==true ? axis.length:0)
        if m<0 || m>axis.length {return nil}
        let p=axis.point(m),t=axis.tangent(m),normal=axis.normal(m),pos=axis.position(m)
        var node=Junction(center:p)
        node.returnPoint=terminal==nil ? .midBlock:.turningHead
        node.divider=opening
        let signs:[Int]=terminal.map{$0 ? [1]:[-1]} ?? [-1,1]
        for dir in signs {node.arms.append(Arm(road:r.id,along:-dir,outward:-t*Float(dir),pos:pos,style:s))}
        for sign in signs {
            let u=Float(sign)
            if terminal==nil {
                for i in 0..<s.count where s.sign(i)==sign || s.reversible(i) {
                    let root=p+xyz(normal*s.offset(i),0)
                    let shift=xyz(t*u*2.7,0)
                    node.links.append(Connector(from:LaneEnd(road:r.id,lane:i,along:-sign),
                        to:LaneEnd(road:r.id,lane:i,along:sign),points:[root-shift,root,root+shift]))
                }
            }
            if opening?.allows(sign)==false {continue}
            let inbound=s.medianLanes(sign),opposite=s.medianLanes(-sign)
            guard let i=terminal==nil ? inbound.first:inbound.last,!opposite.isEmpty else{continue}
            let a=s.offset(i)
            let lane:Int
            if terminal != nil {lane=opposite.last!}
            else if let rank=opening?.landing,rank>0 {lane=opposite[min(rank,opposite.count)-1]}
            else {lane=opposite.first(where:{abs(s.offset($0)-a)>8.12}) ?? opposite.last!}
            let b=s.offset(lane)
            let radius=abs(a-b)/2
            if radius<1.25 {continue}
            if let opening,radius+1.52>opening.width/2 {continue}
            let reach=terminal==nil ? radius:min(radius,s.half-0.61)
            var points=[V3]()
            for j in 0...28 {
                let theta=Float.pi*Float(j)/28
                let x=sin(theta)*reach*u
                let z=mixF(a,b,(1-cos(theta))*0.5)
                let q=terminal==nil ? axis.point(m+x)+xyz(axis.normal(m+x)*z,0):p+xyz(t*x+normal*z,0)
                points.append(q)
            }
            node.links.append(Connector(from:LaneEnd(road:r.id,lane:i,along:-sign),
                to:LaneEnd(road:r.id,lane:lane,along:-sign),points:points))
        }
        return node.links.isEmpty ? nil:node
    }
}
