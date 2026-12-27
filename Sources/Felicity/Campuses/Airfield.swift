import Foundation
import simd
import FelicityContracts

enum AirsideKind:String,CaseIterable,Codable,Sendable {
    case runwayStrip,taxiStrip,contactStand,freightStand,wideStand,heavyStand
    var stand:Bool {self != .runwayStrip && self != .taxiStrip}
    var freight:Bool {self == .freightStand || self == .heavyStand}
    var width:Float {
        switch self {case .runwayStrip:45;case .taxiStrip:20;case .contactStand:48;case .freightStand:60;case .wideStand:92;case .heavyStand:83}
    }
    var length:ClosedRange<Float> {
        switch self {case .runwayStrip:730...4500;case .taxiStrip:18...2500;case .contactStand,.freightStand:39...130;case .wideStand,.heavyStand:77...158}
    }
    var price:Int64 {self == .runwayStrip ? 26500:stand ? (width>72 ? 77500:42800):8900}
}
struct Airside:Codable,Equatable,Sendable,Identifiable {
    let id:Int
    let kind:AirsideKind
    let a,b:V3
    var span:Float {distance(a.plane,b.plane)}
    var axis:V2 {unit(b.plane-a.plane)}
    var plot:Plot {Plot(center:(a.plane+b.plane)/2,axis:axis,half:[span/2,kind.width/2])}
    var cost:Int64 {Int64(span.rounded(.up))*kind.price}
    var valid:Bool {
        (1...1_000_000).contains(id) && kind.length.contains(span) && abs(a.y)<310 && abs(b.y)<310 &&
        abs(a.y-b.y)/span<0.04 && [a,b].allSatisfy{abs($0.x)<16384 && abs($0.z)<16384}
    }
    func projection(_ p:V2)->V3{
        lerp(a,b,clamp(dot(p-a.plane,axis)/span,0,1))
    }
    func goesInside(_ q:V2)->Bool{plot.contains(q,extra:0.18)}
}
struct AirService:Codable,Equatable,Identifiable,Sendable {
    let id:Int
    var name:String
    var paint:Int
    var type:Airliner
    var corridor:Int?
    var terminalID:Int?
    var enabled=true
    var fleet=2
    var interval=8
    var price=6800
    var sector=670
    var departed=0
    var total=0
    var missed=0
    var queued=0
    var reserved=0
    var mostRecent=0
    var lastOut,lastIn:Int?
    var sales:Int64=0
    var expenses:Int64=0
    var lastHour:Int?
    var profit:Int64 {sales-expenses}
    var valid:Bool {
        (1...1_000_000).contains(id) && name.utf8.count<=150 && (1...0xffffff).contains(paint) &&
        (1...24).contains(fleet) && (2...48).contains(interval) && (0...95000).contains(price) &&
        (80...10500).contains(sector) && (1..<1_000_000_000).contains(terminalID ?? 1) && (1...1_000_000_000).contains(corridor ?? 1) &&
        (0...50_000_000).contains(lastHour ?? 0) && [departed,total,missed].allSatisfy{(0...100_000_000_000).contains($0)} &&
        (0...type.capacity).contains(lastIn ?? 0) && (0...type.capacity).contains(lastOut ?? 0) &&
        [queued,reserved,mostRecent].allSatisfy{(0...100_000).contains($0)} &&
        [sales,expenses].allSatisfy{(0...100_000_000_000_000_000).contains($0)}
    }
}
struct GroundRoute:Equatable,Sendable,Codable {
    let stand,strip:Int
    let truck:Bool
    let links:[Int]
    let waypoints:[V3] // parking centre to departure threshold
    let end:V3
    var available:Float {guard let a=waypoints.last else{return 0};return distance(a,end)}
    var valid:Bool {
        (1...1_000_000).contains(stand) && (1...1_000_000).contains(strip) && (2...256).contains(waypoints.count)
        && (1...128).contains(links.count) && links.allSatisfy{(1...1_000_000).contains($0)}
        && (waypoints+[end]).allSatisfy{abs($0.x)<16384 && abs($0.z)<16384 && abs($0.y)<320}
        && (600...4510).contains(available)
    }
}
struct Sortie:Equatable,Sendable,Codable {
    var carrier:Int
    var type:Airliner
    var color:Int
    var began:Double
    var times:[Float]
    var points:[V3]
    var pushed:Int
    var ground:GroundRoute
    var load:AirManifest?
    var cabin:FlightCabin?
    var turn:Float
    var length:Float {2*(times.last ?? 0)+turn}
    var valid:Bool {
        guard load?.valid(type) != false,cabin?.valid(type) != false,ground.valid,(1...1_000_000).contains(carrier),(1...0xffffff).contains(color),
              began>=0,began.isFinite,(10...14400).contains(turn),(4...1024).contains(points.count),
              times.count==points.count,pushed>0,pushed<points.count,times.first==0 else{return false}
        for k in points.indices {
            let p=points[k]
            if abs(p.x)>32000 || abs(p.z)>32000 || !p.y.isFinite || abs(p.y)>1900 || !p.x.isFinite || !p.z.isFinite {return false}
            if !(0...14_400).contains(times[k]) || k>0 && times[k]<=times[k-1] {return false}
        }
        return true
    }
}
struct Airfield:Codable,Equatable,Sendable {
    static let maxPaving=768,maxStands=192,maxAirlines=72,maxActive=48
    var counters:AirfieldCounters?
    var level=1
    var pavements=[Airside]()
    var carriers=[AirService]()
    var aircraft=[Sortie]()
    var nextSurface=1,nextService=1
    var board=[GroundRoute]()
    var tower=false,hangar=false,hotel=false
    var passenger:Int?,cargo:Int?,station:Int?
    var loading=0,freight=0,passengers=0,cancelled=0
    var forwarded,received:Int?
    var migration:AirMigration?
    var integrated=false
    var lastGate:Int?
    var bytes:Int {
        256+(migration?.bytes ?? 0)+pavements.count*64+carriers.count*256+board.reduce(0){$0+128+$1.waypoints.count*16} +
          aircraft.reduce(0){$0+128+$1.points.count*20}
    }
    var movements:Int{carriers.reduce(0){$0+$1.departed}}
    var stands:[Airside]{pavements.filter{$0.kind.stand}}
    var longest:Float{pavements.filter{$0.kind == .runwayStrip}.map(\.span).max() ?? 0}
    var ready:Bool {tower && !board.isEmpty && (passenger != nil || cargo != nil)}
    func valid(in area:Boundary)->Bool{
        guard migration?.valid != false,(1...5).contains(level),counters?.valid != false,
              pavements.count<=Self.maxPaving,stands.count<=Self.maxStands,carriers.count<=Self.maxAirlines,
              aircraft.count<=Self.maxActive,board.count<=Self.maxStands,Set(board.map(\.stand)).count==board.count,
              (1...1_000_001).contains(nextSurface),(1...1_000_001).contains(nextService),
              Set(pavements.map(\.id)).count==pavements.count,Set(carriers.map(\.id)).count==carriers.count,
              pavements.allSatisfy({$0.valid && $0.id<nextSurface && $0.plot.corners.allSatisfy(area.contains)}),
              carriers.allSatisfy({$0.valid && $0.id<nextService}),board.allSatisfy(\.valid),aircraft.allSatisfy(\.valid),
              [loading,freight,passengers,cancelled,forwarded ?? 0,received ?? 0].allSatisfy({(0...100_000_000_000).contains($0)}) else{return false}
        let surfaces=Dictionary(uniqueKeysWithValues:pavements.map{($0.id,$0.kind)})
        func connected(_ route:GroundRoute)->Bool {
            surfaces[route.strip] == .runwayStrip &&
            surfaces[route.stand]?.stand==true && surfaces[route.stand]?.freight==route.truck &&
            route.links.first==route.stand && route.links.last==route.strip &&
            route.links.dropFirst().dropLast().allSatisfy{surfaces[$0] == .taxiStrip}
        }
        return board.allSatisfy(connected) && aircraft.allSatisfy{flight in
            carriers.contains{$0.id==flight.carrier && $0.type==flight.type} &&
            flight.ground.truck==flight.type.cargo && connected(flight.ground)
        }
    }
    func anchor(_ q:V2)->V2 {
        var best:Float=25
        var target=q
        for s in pavements {
            for p in [s.a,s.b,s.projection(q)] {
                let d=distance(p.plane,q)
                if d<best {best=d;target=p.plane}
            }
        }
        return target
    }
    func design(_ kind:AirsideKind,from start:V2,to finish:V2,in area:Boundary,land:Land,net:Network,
                lots:[Lot],rail:Railway)throws->Airside{
        let a=anchor(start),b=anchor(finish)
        guard kind.length.contains(distance(a,b)) else{throw Violation(kind == .runwayStrip ? "runwayLength":"taxiLength")}
        guard pavements.count<Self.maxPaving,nextSurface<1_000_001,!kind.stand || stands.count<Self.maxStands else{throw Violation("capacity")}
        func datum(_ p:V2)->V3{
            let point=pavements.map{$0.projection(p)}.first{distance_squared(p,$0.plane)<0.01}
            return point ?? xyz(p,land.h(p)+0.16)
        }
        let line=Airside(id:nextSurface,kind:kind,a:datum(a),b:datum(b))
        let plot=line.plot
        guard line.valid,abs(line.a.y-line.b.y)/line.span<(kind == .runwayStrip ? 0.017:0.034) else{throw Violation("stripGrade")}
        guard area.encloses(plot) && plot.corners.allSatisfy({land.territory.owns($0,margin:1)}) else{throw Violation("outsideCampus")}
        guard !plot.obstructed(by:net),!lots.contains(where:{plot.overlaps(Plot($0))}),
              !rail.stations.values.contains(where:{$0.servesHouse && plot.overlaps($0.plot)}) else{throw Violation("stripClear")}
        for other in pavements where plot.overlaps(other.plot,clearance:0.12) {
            if other.kind == .runwayStrip && kind != .taxiStrip || kind == .runwayStrip && other.kind != .taxiStrip ||
               other.kind.stand && kind.stand {throw Violation("stripClear")}
            if abs(dot(other.axis,line.axis))>0.98 && max(distance(a,other.projection(a).plane),distance(b,other.projection(b).plane))<3 {throw Violation("stripClear")}
        }
        let divisions=Int(ceil(line.span/12))
        for i in 0...divisions {
            let o=lerp(line.a,line.b,Float(i)/Float(divisions))
            for side:Float in [-0.47,0,0.47] {
                let p=o.plane+plot.z*side*kind.width
                if land.depth(p)>0.12 || abs(land.h(p)-o.y)>5.4 {throw Violation("stripGrade")}
            }
        }
        return line
    }
    mutating func pave(_ item:Airside)throws {
        guard item.valid,item.id==nextSurface,pavements.count<Self.maxPaving,!item.kind.stand || stands.count<Self.maxStands else{throw Violation("staleWork")}
        pavements.append(item);nextSurface+=1;survey()
    }
    mutating func lift(_ id:Int)throws {
        guard !aircraft.contains(where:{$0.ground.links.contains(id)}) else{throw Violation("livePavement")}
        pavements.removeAll{$0.id==id};survey()
    }
    mutating func createRoute(_ type:Airliner,localName:String,corridor:Int?=nil)throws {
        guard nextService<=1_000_000,carriers.count<Self.maxAirlines else{throw Violation("capacity")}
        let colors=[0x15887e,0xd66a28,0x214e94,0xc94550,0x735691]
        var flight=AirService(id:nextService,name:localName,paint:colors[(nextService-1)%colors.count],type:type,corridor:corridor)
        if type.cargo {flight.price=825}
        carriers.append(flight);nextService+=1
    }
}
