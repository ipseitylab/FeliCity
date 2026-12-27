import Foundation
import simd
import FelicityContracts

enum Precinct:String,Codable,CaseIterable,Sendable {
  case unassigned,gardens,amusement,zoo,reserve,farms,ranching,forestry,quarry,stoneWorks,drilling,fishery,tradeSchool,artsCollege,campus,airfield,plaza,market,resort,arena
  case vegetableFields,cottonFields,coalMines
  var resource:Product?{
    switch self{
    case .ranching:return .livestock
    case .stoneWorks:return .stone
    case .forestry:return .timber
    case .farms:return .grain
    case .vegetableFields:return .vegetables
    case .cottonFields:return .cotton
    case .coalMines:return .coal
    case .quarry:return .ore
    case .drilling:return .oil
    case .fishery:return .fish
    default:return nil
    }
  }
}
enum Hazard:String,Codable,CaseIterable,Sendable {
  case earthquake,tsunami,tornado,sinkhole,meteor,wildfire,storm,deluge,structureBlaze
  var wet:Bool {self == .tsunami || self == .deluge}
  var impact:Float {
    switch self {case .meteor:return 1;case .earthquake,.tsunami,.tornado:return 0.77;default:return 0.48}
  }
}
struct Emergency:Codable,Equatable,Sendable {
  var event:Hazard
  var point:V2
  var reach:Float
  var until:Int
  var evacuated:Int=0
  var rescued=0
  var impactHour:Int?
  var sensor:Int?
  var injured:Int?
}
enum Sector:String,Codable,CaseIterable,Sendable {case housing,retail,works,finance,leisure}
struct Market:Codable,Equatable,Sendable {
  var prices=Array(repeating:Int64(10000),count:5)
  var holdings=Array(repeating:0,count:5)
  var cost=Array(repeating:Int64.zero,count:5)
  var volume:Int64=0
  var guests=0,attendance=0,research=0
  var roomPrice=120,eventTicket=40
  var festival:Int?
  var prestige=[Precinct:Int]()
  var income:Int64=0
  var visitors=[Precinct:Int]()
  var alert:Emergency?
  var autoResponse=true
  var admission:[Precinct:Int]?
  var parks:[Precinct:ParkAdmission]?
  var rides:[ParkReceipt]?
  var performance:TicketOffice?
  var eventKind:EventKind?
  var eventVenue:Int?
  var clubs:[Int:CommunityClub]?
  var laterShows:[EventSlot]?
  var eventHistory:[EventResult]?
  var leadTime:Int?
  var naturalHazards:Bool?
  var valid:Bool {
    let maximum:Int64=1_000_000_000_000_000_000
    guard prices.count==5,prices.allSatisfy({(1...1_000_000).contains($0)}),
          holdings.count==5,holdings.allSatisfy({(0...1_000_000_000).contains($0)}),
          cost.count==5,cost.allSatisfy({(-maximum...maximum).contains($0)}),
          (0...maximum).contains(volume),(20...350).contains(roomPrice),(10...165).contains(eventTicket),
          (4...168).contains(leadTime ?? 5),(0...51_000_000).contains(festival ?? 0),
          performance?.valid != false,performance==nil || festival != nil,validProgramme,validClubs,
          (1...1_000_000_000).contains(eventVenue ?? 1),
          (eventHistory?.count ?? 0)<=EventResult.limit,eventHistory?.allSatisfy(\.valid) != false,
          admission?.allSatisfy({$0.key.recreation && (0...80).contains($0.value)}) != false,
          rides?.count ?? 0 <= ParkRide.limit,rides?.allSatisfy(\.valid) != false,
          parks?.allSatisfy({$0.key.recreation && $0.value.valid}) != false,
          (0...maximum).contains(income),
          visitors.values.allSatisfy({(0...1_000_000_000_000_000).contains($0)}),
          prestige.values.allSatisfy({(0...1_000_000_000_000_000).contains($0)}),
          [guests,attendance,research].allSatisfy({(0...1_000_000_000_000_000).contains($0)}) else{return false}
    return alert?.valid ?? true
  }
}
extension Town {
  mutating func order(_ i:Int,quantity:Int)throws{
    guard market.valid,market.prices.indices.contains(i),quantity != 0,
          (-1000...1000).contains(quantity) else{throw Violation("funds")}
    var t=try treasury
    guard t.regime == .accountable,Self.cashRange.contains(t.cash) else{throw Violation("funds")}
    // At most 1,000 shares at 1,000,000 cents. Calculate the whole
    // commission once, with the same integer rounding on both sides.
    let gross=market.prices[i]*Int64(quantity),fee=abs(gross)/200
    guard t.cash>=gross+fee || gross<0 else{throw Violation("funds")}
    var next=market
    next.holdings[i]+=quantity;next.cost[i]+=gross+fee;next.volume+=abs(gross)
    guard next.valid else{throw Violation("funds")}
    _=try t.close(population:population,revenue:max(0,-gross),expenses:max(0,gross)+fee,dailyEMA:ema,dailyCommitments:expenses)
    guard Self.cashRange.contains(t.cash) else{throw Violation("funds")}
    market=next;funds=t.encode()
  }
  mutating func emergency(_ event:Hazard,at point:V2,radius:Float) {
    let incident=Emergency(event:event,point:point,reach:radius,until:hour+18)
    if event == .structureBlaze {
      guard let i=lots.indices.filter({lots[$0].inService && distance(lots[$0].center,point)<radius})
          .min(by:{distance_squared(lots[$0].center,point)<distance_squared(lots[$1].center,point)}) else{return}
      if structureFire(at:i,heat:0.564) != nil {
        market.alert=Emergency(event:event,point:lots[i].center,reach:min(48,radius),until:hour+18)
      }
      return
    }
    if event == .wildfire {
      environment.startWildfire(point,radius:radius,hour:hour)
      market.alert=incident
      return
    }
    if let warning=detect(event,at:point){
      var pending=incident
      pending.impactHour=hour+warning.hours
      pending.until+=warning.hours
      pending.sensor=warning.id
      market.alert=pending
    }else{impact(incident)}
  }
}
enum TransitKind:String,Codable,CaseIterable,Sendable {
  case bus,coach,trolley,brt,subway,train,freightRail,monorail,gondola,ferry,helicopter,blimp,taxi,bike,walking,airline
  var aerial:Bool {[Self.helicopter,.blimp,.gondola,.airline].contains(self)}
  var rail:Bool {[Self.subway,.train,.freightRail,.monorail].contains(self)}
  var model:Int {
    if rail{return 3}
    switch self {
    case .bike:return 9
    case .walking:return 4
    case .ferry:return 5
    case .helicopter:return 6
    case .airline:return 7
    case .blimp:return 8
    case .gondola:return 10
    case .taxi:return 0
    default:return 2
    }
  }
  var capacity:Int {choices[0].limit(cars:choices[0].cars) }
  var rate:Float {self == .brt ? 19.4:[14,11,12,20,1.5,9,33,65,13,5,7][model]}
}
struct LineFleet:Codable,Equatable,Sendable {
  var skipped=Set<Int>()
  var dwell=16
  var seats:Int?
  var depot:Int?
  var spacing=true
  var maintenance=100
  var modelID:Int?
  var vehicle:TransitBody?
  var headway:Int?,offset:Int?,consist:Int?
  var first:Int?,last:Int?
  var peakService:Bool?
}
struct Line:Codable,Sendable,Equatable {
  var id:Int
  var mode:TransitKind
  var stops:[V2]
  var callsAt:[BusCall]?
  var brokenRoute:Bool?
  var direction:SingleDirection?
  var vehicles=3,fare=160,paint=0x128575
  var enabled=true,express=false
  var name:String?
  var route:MetroRoute?
  var legMetres:[Float]?
  var dispatches:TransitReport?
  var readings:[Ridership]?
  var fleet:LineFleet?
  /// Derived dispatch choice for an automatically assigned line.
  var allocatedBody:TransitBody?
  var servedStops:[V2] {
    if express && stops.count>2 {return [stops[0],stops[stops.count-1]]}
    return stops.enumerated().filter{fleet?.skipped.contains($0.offset) != true}.map(\.element)
  }
  var taxiStock:VehicleModel?
  var interchange:RegionalCount?
  var dwellSeconds:Float{Float(fleet?.dwell ?? 16)}
  var lastService = -100
  var riders=0
  var profit:Int64=0
  func journey(_ graph:StreetGraph,_ t:Town,_ land:Land,reverse:Bool,model:VehicleModel?=nil)->Journey? {
    if let route {
      return t.metro?.journey(route,line:self,reverse:reverse)
    }
    if mode.usesStopPost && (!intact || !runs(back:reverse)) {return nil}
    var p=servedStops
    if express && p.count>2 {p=[p.first!,p.last!]}
    if reverse {p.reverse()}
    guard p.count>1 else{return nil}
    var route=Journey(points:[],roads:[],seconds:0)
    let pattern=reverse ? Array(through.reversed()):through
    for (leg,pair) in zip(p,p.dropFirst()).enumerated(){
      let (a,b)=pair
      if mode.aerial || mode == .ferry {
        let n=Int(max(1,distance(a,b)/6))
        for j in 0...n {
          let f=Float(j)/Float(n),xy=lerp(a,b,f),base=land.h(xy)
          if mode == .ferry && base >= -0.1 && land.depth(xy)<0.35 {return nil}
          let y=mode == .ferry ? base+land.depth(xy):base+(mode == .gondola ? 31:120)+sin(f*Float.pi)*22
          route.points.append(xyz(xy,y))
        }
        route.seconds+=distance(a,b)/mode.rate
      }else{
        if mode == .brt && callsAt==nil {return nil}
        let byFoot=mode == .walking || mode == .bike
        let closed=Set(t.incidents.keys).union(t.lift.filter{$0.value}.keys)
        let trip:Journey?
        if byFoot {
          guard let i=graph.closest(a,limit:44),let j=graph.closest(b,limit:44),i != j else{return nil}
          trip=graph.route(i,j,control:t.rules,walk:true,transit:true,wear:t.wear,closures:closed,bike:mode == .bike)
        }
        else {
          var profile=TravelProfile(user:mode.permission,stock:model ?? body.rollingStock)
          if let stock=model ?? body.rollingStock {
            let power:PowerSource=body == .batteryBus || body == .trolleybus ? .batteryDrive:stock.power
            guard graph.policies(t).restrict(&profile,mode:mode.duty?.regulatedClass,power:power) else{return nil}
          }
          if let callsAt,mode.usesStopPost {
            guard pattern.indices.contains(leg+1),callsAt.count==stops.count,
              let first=callsAt[pattern[leg]].berth(graph,reversing:reverse,mode:mode),
              let last=callsAt[pattern[leg+1]].berth(graph,reversing:reverse,mode:mode) else{return nil}
            if mode == .brt && model != .rapidBus && (model != nil || body != .brtExpress) {
              for index in [pattern[leg],pattern[leg+1]] {
                let stop=callsAt[index]
                if graph.styles[stop.road]?.brtBerth(reverse ? -stop.forward:stop.forward)?.left==true {return nil}
              }
            }
            profile.startOn=first.at;profile.finishOn=last.at
            trip=graph.drive(first.node,last.node,profile:profile,control:t.rules,wear:t.wear,closures:closed)
          }else {
            guard let i=graph.closest(a,limit:44),let j=graph.closest(b,limit:44),i != j else{return nil}
            trip=graph.drive(i,j,profile:profile,control:t.rules,wear:t.wear,closures:closed)
          }
        }
        guard let trip else{return nil}
        route.join(trip)
      }
      route.stops.insert(route.points.count-1)
    }
    return route
  }
}
extension City {
  mutating func dispatch(_ graph:StreetGraph,only service:Int?=nil){
    for i in town.lines.indices where (service==nil || town.lines[i].id==service) && town.lines[i].operating(town.hour) && town.lines[i].route==nil {
      var line=town.lines[i]
      let mode=line.mode
      let active=traffic.running.filter{$0.line==line.id}
      let model=town.assignedStock(&line,seed:line.id &* 897 &+ town.hour &* 113 &+ active.count,graph:graph)
      if mode.duty != nil && model==nil {continue}
      if let model,model.aerial,!model.canDepart(town.environment,span:0) {continue}
      guard active.count<line.vehicles,town.hour-line.lastService>=max(1,10/line.vehicles),
        active.allSatisfy({$0.distance>$0.length/Float(line.vehicles+1)}) else{continue}
      var back=town.hour%2==0
      var plan=line.journey(graph,town,land,reverse:back,model:model)
      if plan==nil {back.toggle();plan=line.journey(graph,town,land,reverse:back,model:model)}
      guard let path=plan else{continue}
      let before=traffic.running.count
      let paint:FleetPaint=mode == .taxi ? .cityTaxi:.civicTransit
      traffic.add(path,origin:line.configuration.depot ?? 0,to:0,kind:mode.model,rate:line.body.speed,
                  line:line.id,color:mode == .taxi ? paint.color:line.paint,model:model,look:paint,body:line.body)
      if traffic.running.count>before {
        let used=Set(active.compactMap{$0.driver?.departure}.filter{$0.back==back}.map(\.start))
        let run=line.departureLoad(back:back,hour:town.hour,calls:town.calls ?? [],excluding:used)
        let j=traffic.running.count-1
        traffic.running[j].driver?.departure=run
        traffic.running[j].driver?.riders=run.aboard(after:0)
        town.lines[i].taxiStock=line.taxiStock
        town.lines[i].allocatedBody=line.allocatedBody
        town.lines[i].lastService=town.hour
      }
    }
  }
}
