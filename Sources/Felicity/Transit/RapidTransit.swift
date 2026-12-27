import Foundation
import simd
import FelicityContracts

enum RailLevel:String,Codable,CaseIterable,Sendable {
    case deepBore,subsurface,atGrade,viaduct
    var altitude:Float{
        switch self{case .deepBore:-30;case .subsurface:-14;case .atGrade:0.64;case .viaduct:10.6}
    }
    var underground:Bool {altitude<0}
    var cost:Int64 {underground ? 82_000: self == .atGrade ? 16_000:51_000}
}
enum PlatformType:String,Codable,CaseIterable,Sendable{
    case island,sidePlatforms,interchange,glassHall,tripleDeck,highSpeedHall
    var width:Float{
        switch self{case .island:15;case .sidePlatforms:18;case .interchange,.glassHall:24;case .tripleDeck:36;case .highSpeedHall:62}
    }
    var doors:Int{self == .tripleDeck ? 12:self == .interchange || self == .highSpeedHall ? 6:3}
    var modern:Bool {self == .tripleDeck || self == .glassHall || self == .highSpeedHall}
    var metro:Bool {self != .highSpeedHall}
    var factor:Int {
        switch self {
        case .tripleDeck:14700
        case .highSpeedHall:25100
        case .glassHall:5650
        case .interchange:7500
        default:4700
        }
    }
    var footprint:V2 {
        switch self {
        case .tripleDeck:[38,23]
        case .glassHall:[22,12]
        case .highSpeedHall:[228,62]
        default:[9.4,4]
        }
    }
}
struct RailStation:Codable,Equatable,Sendable {
    var id:Int
    var title:String?
    var center:V3
    var tangent:V2
    var surface:Float
    var tier:RailLevel
    var design:PlatformType
    var concourse:Int
    var access:[V2]
    var opening:Int
    var elevators=true
    var closed=false
    var busyUntil:Int?
    var stationHouse:Int?
    var levelIndex:Int?
    var portalAxis:V2?
    var border:RailNeighbour?
    var trackSide:Float {design == .highSpeedHall ? 2.55:design == .sidePlatforms ? 2.35:5.35}
    var servesHouse:Bool {border==nil && (stationHouse==nil || stationHouse==id)}
    var mainAxis:V2 {portalAxis ?? tangent}
    var home:V2 {design == .highSpeedHall ? center.plane:access.first ?? center.plane}
    var plot:Plot {Plot(center:home,axis:mainAxis,half:design.footprint*0.5)}
    var accessTime:Float {
        abs(surface-center.y)/(elevators ? 0.95:0.55)+Float(design == .tripleDeck ? 22:design == .interchange ? 24:11)+distance(home,center.plane)/1.55
    }
    var valid:Bool {
        (1...1_000_000).contains(id) && (1...1_000_000).contains(concourse) && (title?.utf8.count ?? 0)<=240 &&
          abs(center.x)<16384 && abs(center.z)<16384 && abs(center.y)<400 && abs(length(tangent)-1)<0.001 &&
          (-60...220).contains(surface) &&
          (border==nil ? (1...8).contains(access.count) :
             access.isEmpty && design == .highSpeedHall && RegionalApproach.toEdge(center.plane) && border==RailNeighbour(center.plane)) &&
          abs(length(mainAxis)-1)<0.001 && (design == .tripleDeck ? tier.underground && stationHouse != nil && (0...2).contains(levelIndex ?? -1):stationHouse==nil && levelIndex==nil) &&
          (design != .highSpeedHall || border != nil || !tier.underground) &&
          access.allSatisfy({abs($0.x)<16384 && abs($0.y)<16384 && distance($0,center.plane)<360})
    }
}
struct TrainYard:Codable,Sendable,Equatable {
    var id:Int
    var platform:Int
    var yard:V3
    var tracks:Int
    var service=100
    var active=true
    var spaces:Int {active ? tracks*4:0}
    var valid:Bool {
        (1...999999).contains(id) && (1...12).contains(tracks) && (50...150).contains(service)
        && abs(yard.x)<16384 && abs(yard.z)<16384 && abs(yard.y)<320
    }
}
struct RailAnchor:Equatable,Sendable {
    var point:V2
    var tier:RailLevel
    var design:PlatformType = .island
    var station:Int?
    var name:String?
}
struct Track:Codable,Sendable,Equatable {
    var id:Int
    var a:Int,b:Int
    var path:[V3]
    var stations:[Float]
    var designSpeed:Int
    var distance:Float
    var grade:Float
    var radius:Float
    var cover:Float
    var closed=false
    var power=true
    var minutesOut:Int=0
    var wear:Float=0
    var blocks:Int {max(1,Int(ceil(distance/270)))}
    var available:Bool {!closed && power && minutesOut==0}
    var valid:Bool {
        guard (1...1_000_000).contains(id),a != b,(2...4096).contains(path.count),
            path.count==stations.count,stations.first==0,stations.last==distance,(0...1).contains(wear),
            (0...7200).contains(minutesOut),(10...350).contains(designSpeed),
            (60...29000).contains(distance),(0...50).contains(grade),radius>=0,radius.isFinite,cover.isFinite
        else{return false}
        for i in path.indices {
            let p=path[i]
            guard abs(p.x)<=16384,abs(p.z)<=16384,abs(p.y)<400 else{return false}
            if i>0 {
                let d=stations[i]-stations[i-1]
                guard d>0,d<=16,abs(d-simd_distance(path[i-1],path[i]))<0.01 else{return false}
            }
        }
        return true
    }
    /// Exact braking and acceleration intervals. Short sections have a triangular
    /// speed profile when they cannot reach the civil speed limit.
    func motion(maximum:Float,acceleration:Float=1.12)->TrainMotion{
        let speed=min(maximum,Float(designSpeed)/3.6)*(1-0.28*wear)
        return TrainMotion(length:distance,top:speed,acceleration:acceleration)
    }
}
struct TrainMotion:Sendable {
    var length:Float,speed:Float,acceleration:Float
    init(length:Float,top:Float,acceleration:Float){
        self.length=length;self.speed=min(top,sqrt(length*acceleration));self.acceleration=acceleration
    }
    var start:Float{speed/acceleration}
    var seconds:Float{length/speed+start}
    func position(_ time:Float)->Float{
        let t=clamp(time,0,seconds)
        if t<start{return acceleration*t*t*0.5}
        if t>seconds-start{return length-acceleration*(seconds-t)*(seconds-t)*0.5}
        return speed*(t-start*0.5)
    }
}
struct MetroRoute:Codable,Sendable,Equatable {
    var stops:[Int]
    var links:[Int] // Negative for a traversal against the survey direction.
    var yard:Int
    var circular:Bool{stops.first==stops.last}
    var valid:Bool{
        (2...32).contains(stops.count) && links.count+1==stops.count &&
        links.allSatisfy({(-1_000_000...1_000_000).contains($0) && $0 != 0})
    }
}
struct TrackPlan:Sendable {
    var accessRoads=[Road]()
    var stations=[RailStation]()
    var tracks=[Track]()
    var yard:TrainYard?
    var route:MetroRoute
    var cost:Int64
    var aligned=[RailStation]()
    var express:TransitBody?
    var length:Float{tracks.reduce(0){$0+$1.distance}}
    var maxSlope:Float{tracks.map(\.grade).max() ?? 0}
    var bend:Float{tracks.map(\.radius).min() ?? 1e6}
    var cover:Float{tracks.map(\.cover).min() ?? 1e6}
}
struct Railway:Codable,Sendable,Equatable {
    var stations=[Int:RailStation]()
    var tracks=[Int:Track]()
    var yards=[Int:TrainYard]()
    var nextStation=1,nextTrack=1,nextYard=1
    var generation:UInt64=0
    var count:Int{tracks.values.reduce(0){$0+$1.path.count}}
    var upkeep:Int64 {
        tracks.values.reduce(0){sum,edge in
            let outer=stations[edge.a]?.border != nil || stations[edge.b]?.border != nil
            return sum+Int64(edge.distance*(outer ? 3:28))
        } +
        Int64(stations.count*75_000+yards.count*45_000)
    }
    var memory:Int{stations.count*288+count*20+yards.count*96+tracks.count*240}
    func validates(_ route:MetroRoute)->Bool {
        guard route.valid,yards[route.yard] != nil else{return false}
        for i in route.links.indices {
            let k=route.links[i]
            guard let edge=tracks[abs(k)],(k>0 ? edge.a:edge.b)==route.stops[i],
                  (k>0 ? edge.b:edge.a)==route.stops[i+1] else{return false}
        }
        return true
    }
    func validate()throws{
        guard stations.count<=1024,tracks.count<=2048,yards.count<=128,count<=240_000,
              (1...1_000_000).contains(nextStation),(1...1_000_000).contains(nextTrack),(1...1_000_000).contains(nextYard)
        else{throw Violation("capacity")}
        for (id,s) in stations {
            guard s.id==id,s.valid,id<nextStation,stations[s.concourse] != nil else{throw Violation("badMetro")}
        }
        try validateHalls()
        for (id,r) in tracks {
            guard id==r.id,r.valid,id<nextTrack,r.path.first==stations[r.a]?.center,
                  r.path.last==stations[r.b]?.center else{throw Violation("badMetro")}
        }
        for (id,y) in yards {
            guard y.valid,y.id==id,id<nextYard,stations[y.platform] != nil else{throw Violation("badMetro")}
        }
    }
    func platform(near p:V2,limit:Float=38,level:RailLevel?=nil)->RailStation? {
        var best:RailStation?,minimum=limit*limit
        for s in stations.values where s.border==nil && (level==nil || s.tier==level) {
            let d=distance_squared(s.center.plane,p)
            if d<minimum || (d==minimum && s.id<(best?.id ?? 0)){best=s;minimum=d}
        }
        return best
    }
    func segment(_ a:Int,_ b:Int)->Int? {
        tracks.values.sorted(by:{$0.id<$1.id}).first(where:{$0.a==a && $0.b==b || $0.a==b && $0.b==a}).map{$0.a==a ? $0.id:-$0.id}
    }
    mutating func construct(_ plan:TrackPlan)throws{
        var next=self
        for node in plan.aligned {
            guard var old=next.stations[node.id],old.design == .tripleDeck,!next.commissioned(node.id) else{throw Violation("staleWork")}
            old.tangent=node.tangent
            guard old==node else{throw Violation("staleWork")}
            next.stations[node.id]=old
        }
        for node in plan.stations{
            guard node.id==next.nextStation else{throw Violation("staleWork")}
            next.stations[node.id]=node;next.nextStation+=1
        }
        for item in plan.tracks{
            guard item.id==next.nextTrack else{throw Violation("staleWork")}
            next.tracks[item.id]=item;next.nextTrack+=1
        }
        if let yard=plan.yard {
            guard yard.id==next.nextYard else{throw Violation("staleWork")}
            next.yards[yard.id]=yard;next.nextYard+=1
        }
        guard next.validates(plan.route) else{throw Violation("badMetro")}
        next.generation &+= 1;try next.validate()
        self=next
    }
}
