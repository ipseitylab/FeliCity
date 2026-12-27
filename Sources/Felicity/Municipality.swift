import Foundation
import simd
import FelicityContracts

enum Use:String,CaseIterable,Codable,Sendable {
  case cottage,rowhouse,apartment,mixed,affordable,tower,eco
  case retail,department,hotel,leisure,organic
  case works,warehouse,office,corporate,tech,finance
  case park,school,clinic,police,fire,garbage,waterworks,power,solar,station
  case transformer,telecom,heating,treatment,maintenance,garage,port,wind,post,university,stadium,airport,shelter,bank
  case hospital,traumaBase,cemetery,crematorium,fireBase,forestWatch,policeHQ,courthouse,jail,prison
  case middleSchool,college,welfareCenter,snowDepot,postHub,servicePoint,taxiStand,disasterResponse
  case quakeStation,offshoreBuoy,weatherRadar,observatory,evacuationHub
  case artMuseum,operaHouse,publicLibrary,scienceCentre
  case kindergarten,seniorHigh
  case civicHall,legalAid
  case cityHall,financeBureau,prosecutorGeneral,prosecutorOffice
  var uniqueInstitution:Bool {self == .cityHall || self == .financeBureau || self == .prosecutorGeneral}
  var governmentFacility:Bool {group == .governance}
  var daySchool:Bool {self == .kindergarten || self == .school || self == .middleSchool || self == .seniorHigh}
  var secondary:Bool {self == .middleSchool || self == .seniorHigh}
  var category:Int {
    switch self {
    case .cottage,.rowhouse,.apartment,.mixed,.affordable,.tower,.eco:return 0
    case .retail,.department,.hotel,.leisure,.organic:return 1
    case .works,.warehouse,.office,.corporate,.tech,.finance:return 2
    default:return 3
    }
  }
  var capacity:Int {
    switch self {
    case .cottage:return 6
    case .rowhouse:return 18
    case .apartment:return 64
    case .mixed:return 84
    case .affordable:return 115
    case .tower:return 255
    case .eco:return 36
    default:return 0
    }
  }
  var jobs:Int {
    switch self {
    case .cityHall:return 90
    case .financeBureau:return 48
    case .prosecutorGeneral:return 76
    case .prosecutorOffice:return 32
    case .civicHall:return 64
    case .legalAid:return 29
    case .artMuseum:return 58
    case .operaHouse:return 84
    case .publicLibrary:return 36
    case .scienceCentre:return 78
    case .hospital:return 115
    case .traumaBase,.fireBase:return 26
    case .cemetery,.servicePoint,.taxiStand,.snowDepot:return 14
    case .crematorium,.welfareCenter,.courthouse,.postHub,.evacuationHub,.disasterResponse:return 34
    case .policeHQ,.prison,.college:return 85
    case .middleSchool,.jail:return 42
    case .kindergarten:return 17
    case .seniorHigh:return 65
    case .weatherRadar,.observatory,.forestWatch,.quakeStation:return 8
    case .works:return 76
    case .warehouse:return 18
    case .retail,.organic,.leisure,.mixed:return 27
    case .office,.department,.hotel:return 92
    case .corporate,.finance,.tech:return 202
    case .telecom,.maintenance,.port,.university,.airport,.bank,.stadium,.post:return 64
    case .school,.waterworks,.power,.garbage,.station,.fire,.police,.clinic:return 16
    default:return 0
    }
  }
  var floors:Int {
    switch self {
    case .cottage,.rowhouse,.retail,.organic,.leisure,.works,.warehouse,.jail,.cemetery,.servicePoint,.snowDepot,.postHub:return 2
    case .hospital,.policeHQ,.college:return 8
    case .artMuseum,.publicLibrary,.scienceCentre,.operaHouse:return 4
    case .cityHall:return 9
    case .prosecutorGeneral:return 8
    case .financeBureau,.civicHall:return 6
    case .prosecutorOffice:return 4
    case .courthouse,.middleSchool,.welfareCenter:return 4
    case .kindergarten:return 2
    case .seniorHigh:return 5
    case .apartment,.eco,.department,.school,.clinic:return 5
    case .mixed,.affordable,.office:return 9
    case .hotel:return 14
    case .tower,.finance,.corporate,.tech:return 19
    default:return 3
    }
  }
  var build:Int64 {
    if group == .cultureGroup {return self == .publicLibrary ? 3_400_000:6_900_000}
    return Int64(category==3 ? (self == .park ? 6400:26000):floors*850)*100}
  var upkeep:Int64 {Int64(category==3 ? (self == .park ? 36:230):6)*100}
}
private let lotAllProducts=Product.allCases
struct Lot:Codable,Equatable,Sendable {
  var id:Int
  var kind:Use
  var center:V2
  var tangent:V2
  var road:Int
  var index:Int
  var district:Int
  var born:Int
  var fleet:FleetSelection?
  var edition:BuildingEdition?
  var leisureSite:LeisureSite?
  // Older saves used small multi-sport lots. Never expand one under its neighbours.
  var fullSizeStadium:Bool?
  var pattern:ResidentialPattern?
  var residents=0,workers=0
  var quality:Float=0
  var reliability:Float=0
  var cash:Int64=2_000_000
  var profit:Int64=0
  var inventory=0
  var stock=[Product:Int]()
  var output:Product?
  var seafood:SeafoodRole?
  var intermodal:Bool?
  var product:Product {
    if let seafood {return seafood.output}
    if let output {return output}
    switch kind {
    case .finance,.bank:return .banking
    case .corporate:return id%3==1 ? .banking:.connectivity
    case .tech:return .software
    case .office:return id%2==0 ? .media:.software
    case .hotel:return .rooms
    case .leisure:return .recreation
    case .works:return precinct.resource ?? lotAllProducts[id%27]
    case .department:
      switch id%4 {
      case 0:return .furniture
      case 1:return .electronics
      case 2:return .vehicle
      default:return .medicine
      }
    case .organic:return id%2==0 ? .vegetables:.fish
    case .retail,.mixed:
      switch id%4 {
      case 0:return .food
      case 1:return .snacks
      case 2:return .beverage
      default:return .medicine
      }
    case .warehouse,.port:return lotAllProducts[(id*7)%27]
    default:return .food
    }
  }
  var enterprise:Enterprise?
  var equipment:WorksProcess?
  var purchaseTerms:PurchaseTerms?
  var campus:CivicBuilding?
  var wing:CampusWing?
  var serviceRecord:Doorstep?
  var visitorSales:Int64?
  // Net asset value acquired or lost between trade closings, in cents.
  // Optional for cities saved before the first unsettled landing.
  var pendingStockValue:Int64?
  var lodging:HotelLedger?
  var parkRide:ParkRide?
  var doorstepSales:Int64?
  var pantry:PreparedFood?
  var localTeam:LocalStaff?
  var pulse:ResidentPulse?
  var workTravel:WorkTravel?
  var vacanciesOnShift:Int {
    guard let staff=localTeam,staff.posts>0,inService,reliability>=0.21,enterprise?.solvent != false else{return 0}
    return min(10000-fixedJobs,staff.posts)
  }
  var availableJobs:Int {
    if !inService || enterprise?.solvent==false {return 0}
    let hiring=enterprise?.hiring ?? 1
    let ordinary=reliability>=1 ? roster(hiring):max(0,Int(Float(fixedJobs)*hiring*reliability))
    return min(fixedJobs,ordinary)+vacanciesOnShift
  }
  var level=1
  var tint=0
  var foundationOffset:Float?
  var damaged=false
  var parking:ParkingModule?
  var precinct:Precinct = .unassigned
  var areaID:Int?
  var yard:IndustrialYard?
  var license:ZoningLicense?
  var customization:PropertyRules?
  var settlement:PlaceLedger?
  var plant:Engineering?
  var delivery:Availability?
  var transmitter:StationMeter?
  var tenancy:CoTenancy?
  var marketOutlook:LeaseOutlook?
  var standardHomes:Int {
    if wing?.unit == .residenceHall{return 196}
    if let n=customization?.housing{return n}
    if let zoning=license{return max(zoning.branch.housing*blockCount,zoning.reservedHomes)}
    return expandedSize(asset?.housing ?? kind.capacity)*blockCount
  }
  var jobs:Int {min(10000,fixedJobs+(localTeam?.posts ?? 0))}
  var fixedJobs:Int {
    if let w=wing{return w.unit.staff+(campus?.staff ?? 0)}
    if let n=customization?.jobs{return n}
    if let yard,let asset {
        let jobs=license.map{(farmKitchen ? 42:$0.branch.employment)*(100+($0.grade-1)*6)/100} ?? asset.jobs
        return min(3000,Int(Float(jobs)*yard.scale(asset)))
    }
    if let zoning=license{return (farmKitchen ? 42:zoning.branch.employment)*blockCount*(100+(zoning.grade-1)*6)/100}
    return (asset?.jobs ?? kind.jobs)*blockCount+(campus?.staff ?? 0)+(intermodal==true ? 380:0)
  }
  var vacancies:Int {max(0,housing-residents)}
  var active:Bool {!damaged}
}
struct District:Codable,Equatable,Sendable {
  var name:String?
  var traffic:TrafficLaw?
  var cycles:CyclePolicy?
  var abatement:Set<Abatement>?
  var health:HealthPolicy?
  var insurance:InsuranceShares?
  var style:Architecture?
  var tax:Int=8
  var green=false,freeTransit=false
  var service=100
}
struct LedgerPoint:Codable,Equatable,Sendable {
  var people:Int;var revenue,expenses:Int64
}
struct Town:Codable,Sendable {
  static let lotLimit=65536
  static let cashRange=(-Int64.max/8)...(Int64.max/8)
  static let districtLimit=128
  var clearance:ClearancePolicy?
  var lots=[Lot]()
  var campuses:[Campus]?
  var harbor:Harbor?
  var hasHarbor:Bool {
    borrowing get {
      switch harbor {
      case .none:return false
      case .some:return true
      }
    }
  }
  var hasAccidents:Bool {
    borrowing get {
      switch accidents {
      case .none:return false
      case .some(let list):return !list.isEmpty
      }
    }
  }
  var areas:[PlanningArea]?
  var style:Architecture?
  var nameKey:String?
  var displayName:String?
  var gateways:[OutsideLink]?
  var vehicles:FleetSelection?
  var orders:DeliveryDesk?
  var streetReview:Set<Int>?
  var council:CouncilPolicy?
  var coverage:DistrictMap?
  var attraction:TalentReport?
  var publicWorks:PublicWorks?
  var accidents:[RoadIncident]?
  var turbinePower:[Int:Float]?
  var reports:NetworkTotals?
  var schoolReport:SchoolCensus?
  var cycling:CycleService?
  var cycleReport:CycleReport?
  var watch:WatchGrid?
  var enforcement:EnforcementJournal?
  var accounts:RevenueBreakdown?
  var healthFund:MedicalLedger?
  var governance:GovernanceOffice?
  var business:BusinessClimate?
  var treaties:GridExchange?
  var irrigation:[DrawWater]?
  var meters:PipeReadings?
  var services:ServiceCoverage?
  var fiscalPolicy:FiscalPolicy?
  var nextID=1
  var hour=8
  var population=0,employed=0
  var workingAge:Int?
  var ownerDrivers:Int?
  var screeners:SecurityRoll?
  var power:Float=0,load:Float=0,water:Float=0,demand:Float=0
  var happiness:Float=0
  var outlook:CommunitySurvey?
  var revenue:Int64=0,expenses:Int64=0,granted:Int64=0,ema:Int64=0
  var household:Int64=0
  var debt:Int64=0
  var tax=10
  var budget=100
  var districts=Array(repeating:District(),count:4)
  var rules=[Int:Control]()
  var history=[LedgerPoint]()
  var closing:TreasuryAudit?
  var funds=Treasury().encode()
  var xp=0
  var growth:CityGrowth?=CityGrowth()
  var metro:Railway?
  var calls:[StationCall]?
  var lines=[Line]()
  var lineID=1
  var market=Market()
  var bulletins:CityBulletins?
  var fieldTraffic:[Int:Int]?
  var environment=Environment()
  var exchange=Commerce()
  var wear=[Int:Float]()
  var incidents=[Int:Int]()
  /// Damaged frontages are addressed by lot. Only explicit road closures
  /// use alignment IDs, since a single alignment can cross the whole map.
  var frontageIncidents:[Int:Int]?
  var lift=[Int:Bool]()
  var development=Set<String>()
  var parkingPrice=120
  var roadIncome:Int64=0
  var networkUpkeep:Int64=0
  var treasury:Treasury {get throws {try Treasury(bytes:funds,schema:2)}}
  var balance:Int64 {(try? treasury.cash) ?? 0}
  var unlimited:Bool {(try? treasury.regime) != .accountable}
  var day:Int {hour/24}
  init(sandbox:Bool=false){funds=Treasury(sandbox:sandbox).encode()}
  func lot(at point:V2,range:Float=20)->Int? {
    var minimum=range,index:Int?
    for i in lots.indices {
      let d=distance(point,lots[i].center)
      if lots[i].edition != nil && d<max(39,length(lots[i].footprint)*0.5+0.01) && Plot(lots[i]).contains(point) {return i}
      if d<minimum {minimum=d;index=i}
    }
    return index
  }
  mutating func pay(_ amount:Int64,allowDebt:Bool=false)throws{
    guard amount>=0 else{throw Violation("funds")}
    var t=try treasury
    guard allowDebt || unlimited || t.cash>=amount else{throw Violation("funds")}
    _=try t.close(population:population,revenue:0,expenses:amount,dailyEMA:ema,dailyCommitments:expenses)
    guard Self.cashRange.contains(t.cash) else{throw Violation("funds")}
    funds=t.encode()
  }
  /// A building always has a measured street frontage. Only dry, free plots are accepted.
  mutating func zone(_ p:V2,as use:Use,in district:Int,net:Network,streets:StreetGraph,land:Land,instant:Bool=false,privateBuild:Bool=false,boundary:Boundary?=nil,edition:BuildingEdition?=nil,radio:ExchangeNode?=nil,pattern:ResidentialPattern?=nil,yard:IndustrialYard?=nil,leisureSite:LeisureSite?=nil)throws{
    guard (1..<999_999_999).contains(nextID) else{throw Violation("capacity")}
    guard abs(p.x)<=WorldScale.half,abs(p.y)<=WorldScale.half else{throw Violation("tileBoundary")}
    if let leisureSite,leisureSite.plan.use != use || edition == nil {throw Violation("zoneMismatch")}
    // Legacy callers may omit an edition. These institutions always need a measured parcel.
    if let edition=edition ?? (use.uniqueInstitution ? .district:use == .prosecutorOffice ? .local:nil) {
      let branch:SpecialUse? = yard == .launchRange(edition) ? .spaceport:nil
      let selected=leisureSite.map{BuildingAsset($0)} ?? BuildingAsset(use,edition,branch:branch,radio:radio)
      var result=proposal(p,asset:selected,district:district,net:net,streets:streets,land:land,boundary:boundary,free:privateBuild,pattern:pattern,yard:yard)
      if let key=result.issue {throw Violation(key)}
      if instant {result.lot.born-=12}
      if !privateBuild {try pay(result.cost)}
      lots.append(result.lot)
      nextID+=1
      return
    }
    guard lots.count<Town.lotLimit,districts.indices.contains(district),let i=streets.closest(p,limit:60,frontage:true) else{throw Violation("streetNeeded")}
    let n=streets.nodes[i]
    guard let style=streets.styles[n.road],style.kind != .rail && style.kind != .freeway && style.kind != .slip && style.profile != .bridge else{throw Violation("streetNeeded")}
    let side:Float=dot(p-n.xyz.plane,n.normal)<0 ? -1:1
    if let zone=style.zoning,zone==0 || (zone==1 && side>0) || (zone==2 && side<0){throw Violation("streetNeeded")}
    let center=n.xyz.plane+n.normal*side*(style.half+14)
    guard boundary?.contains(center) != false,land.territory.owns(center,margin:16),land.h(center)>0.4,
      !net.occupied(center,except:n.road,extra:12),
      !lots.contains(where:{distance($0.center,center)<($0.edition==nil ? 23.5:length($0.footprint)*0.5+14)}) else{throw Violation("plotOccupied")}
    let facing=perp(n.normal)*side
    for sign:Float in [-1,1] {
      let q=center+facing*10*sign
      guard abs(land.h(q)-land.h(center))<6 && land.depth(q)<0.13 else{throw Violation("plotOccupied")}
    }
    if !privateBuild {try pay(use.build)}
    lots.append(Lot(id:nextID,kind:use,center:center,tangent:facing,road:n.road,index:n.index,district:jurisdiction(center,fallback:district),born:hour-(instant ? 12:0)))
    nextID+=1
  }
  mutating func connect(_ streets:StreetGraph) {
    if var gates=gateways {
      for i in gates.indices where gates[i].railGate==nil && streets.first[gates[i].road]==nil {
        guard let point=gates[i].corridor?.last else{continue}
        var best:Float=Float.greatestFiniteMagnitude
        gates[i].road=0
        for road in streets.first.keys.sorted() {
          let first=streets.first[road]!,end=first+(streets.size[road] ?? 1)-1
          for node in [first,end] {
            let value=distance_squared(point,streets.nodes[node].xyz.plane)
            if value<best {best=value;gates[i].road=road;gates[i].far=node==end}
          }
        }
      }
      gateways=gates
    }
    connectLots(streets)
  }
  mutating func connectLots(_ streets:StreetGraph) {
    for i in lots.indices {
      if let key=streets.streetAccess(lots[i]) {
        lots[i].road=streets.nodes[key].road;lots[i].index=streets.nodes[key].index
      }else{lots[i].road=0;lots[i].index=0}
    }
  }
  mutating func assess(_ graph:StreetGraph,land:Land,demand:MobileDemand?=nil)throws {
    let catchments=coverage(graph)
    var works=ServiceDispatch(graph,self)
    try works.evaluate(&self,land:land,catchments:catchments,demand:demand)
  }
  func validate(awaitingPages:Bool=false)throws {
    // Do this before any derived capacity, address lookup or sum. A decoded
    // count can be a full-width Int even when its in-game range is small.
    guard (1..<1_000_000_000).contains(nextID), (0...Population.limit).contains(population),
          (0..<50_000_000).contains(hour),lots.count<=Town.lotLimit,(4...Self.districtLimit).contains(districts.count) else{throw Violation("badFile")}
    try validateSites()
    guard validArchiveEconomy,validArchiveServices else{throw Violation("badFile")}
    guard market.valid,bulletins?.valid != false,lots.lazy.filter({$0.parkRide != nil}).count<=ParkRide.limit else{throw Violation("badFile")}
    guard (0...64).contains(clearance?.lastCount ?? 0) else{throw Violation("badFile")}
    guard environment.climateValid else{throw Violation("badClimate")}
    if !awaitingPages {try validateCampuses();try validateLeisureSites()}
    let t=try treasury
    guard Self.cashRange.contains(t.cash) else{throw Violation("badFile")}
    try validateLinks(awaitingPages:awaitingPages)
    try validateOffices()
    for lot in lots {try lot.validateContents(hour:hour)}
    // Once a market has closed, its cumulative flows must account for
    // every unit in shops, in transit and out for delivery. The HAUL
    // table is still detached during the first validation pass.
    if !awaitingPages,exchange.posted != nil,exchange.balance != exchange.stock(lots) {throw Violation("badFile")}
    guard (treaties?.valid ?? true),(environment.fields?.domain.valid ?? true),(fiscalPolicy?.valid ?? true),population<=Population.limit,lines.count<=128,lines.allSatisfy({(1...30).contains($0.vehicles) && (0...2000).contains($0.fare) && (2...32).contains($0.stops.count) && $0.stops.allSatisfy{abs($0.x)<=WorldScale.half && abs($0.y)<=WorldScale.half}}),market.prices.count==5,market.cost.count==5,market.holdings.count==5,
          population==lots.reduce(0,{$0+$1.residents}),history.count<=720,
          growth?.valid != false,(0...1_000_000_000_000_000).contains(xp),
          history.allSatisfy(\.valid),
          (0...35).contains(tax),(50...150).contains(budget),
          (0...1_000_000_000_000).contains(debt),population==t.population,
          districts.allSatisfy({$0.validName && $0.law.valid && $0.insurance?.valid != false && (0...30).contains($0.tax) && (50...150).contains($0.service)}) else{throw Violation("badFile")}
  }
  private func validateSites()throws {
    var identifiers=Set<Int>(),institutions=Set<Use>()
    identifiers.reserveCapacity(lots.count)
    for lot in lots {
      try lot.validateSite(nextID:nextID,districtCount:districts.count)
      guard identifiers.insert(lot.id).inserted else{throw Violation("badFile")}
      if lot.kind.uniqueInstitution,!institutions.insert(lot.kind).inserted {throw Violation("badFile")}
    }
    if let review=streetReview,!review.isSubset(of:identifiers) {throw Violation("badFile")}
  }
  private func validateLinks(awaitingPages:Bool)throws {
    guard rules.values.allSatisfy(\.validArchive) else{throw Violation("invalidRoute")}
    guard lines.allSatisfy(\.valid),Set(lines.map(\.id)).count==lines.count,lineID>0,lineID<1_000_000_000,
          (calls?.count ?? 0)<=1_048_576,calls?.allSatisfy(\.valid) != false else{throw Violation("badMetro")}
    guard regions.count<=256,Set(regions.map(\.id)).count==regions.count,regions.allSatisfy({$0.valid && districts.indices.contains($0.district)}) else{throw Violation("invalidArea")}
    guard lots.allSatisfy({l in l.license.map{$0.valid && $0.branch.target==l.kind} ?? true}) else{throw Violation("badFile")}
    guard screeners?.valid != false,(0...Population.limit).contains(workingAge ?? 0),(0...Traffic.cap).contains(ownerDrivers ?? 0) else{throw Violation("badFile")}
    guard outlook?.valid != false else{throw Violation("badFile")}
    guard harbor?.valid != false else{throw Violation("invalidHarbor")}
    if let sites=frontageIncidents {
      guard sites.count<=Self.lotLimit,sites.allSatisfy({$0.key>0 && (0...51_000_000).contains($0.value)})
      else{throw Violation("badFile")}
    }
    if !awaitingPages {try validatePortLinks()}
  }
  private func validateOffices()throws {
    guard governance?.valid != false,business?.valid != false,healthFund?.valid != false,cycling?.valid != false,(council?.valid ?? true),(coverage?.valid(districts.count) ?? true),(attraction?.valid ?? true),orders?.valid ?? true,vehicles?.valid ?? true,publicWorks?.valid ?? true,accidents?.allSatisfy(\.valid) ?? true,(accidents?.count ?? 0)<=256,
          OutsideLink.withinCapacity(gateways),gateways?.allSatisfy(\.valid) ?? true,Set(gateways?.map(\.id) ?? []).count==gateways?.count ?? 0,
          exchange.posted?.districtSales?.allSatisfy({(0..<Self.districtLimit).contains($0.key) && $0.value.valid}) != false,
          exchange.customs.valid,exchange.incoming.count<=exchange.capacity,exchange.incoming.allSatisfy(\.valid) else{throw Violation("badFile")}
  }
}

private extension Lot {
  func validateSite(nextID:Int,districtCount:Int)throws {
    guard id>0, id<nextID, (0..<districtCount).contains(district),
          Int32(exactly:road) != nil, Int32(exactly:index) != nil,
          (1...5).contains(level), (0...Population.limit).contains(residents),
          (0...Population.limit).contains(workers), (-50_000_000...50_000_000).contains(born),
          abs(quality)<=10, abs(reliability)<=10, customization?.valid != false,
          (0...0xffffff).contains(tint), (0...10_000_000_000).contains(inventory),
          (0...1_000_000).contains(parking?.fee ?? 0), (0...512).contains(parking?.accessible ?? 0),
          tenancy?.valid != false else{throw Violation("badFile")}
  }
  func validateContents(hour:Int)throws {
    if let sample=workTravel {
        guard Int(sample.hour)<=hour,(1...UInt32(Int32.max)).contains(sample.seconds) else{throw Violation("badFile")}
    }
    if let yard=yard {
        guard let asset=asset,yard.fits(yard.ordinary ? asset:(appearance ?? asset)),kind.primary == .industrial,wing==nil else{throw Violation("badFile")}
    }
    guard pattern != .housingCourt || compound != nil,abs(foundationOffset ?? 0)<=120,lodging?.valid != false,parkRide?.valid != false,(transmitter?.valid ?? true),(pulse?.valid ?? true),(localTeam?.valid ?? true),(tenancy?.valid ?? true),(marketOutlook?.valid ?? true),(0...1_000_000_000_000).contains(doorstepSales ?? 0),pantry?.valid ?? true,fleet?.valid ?? true,campus?.valid ?? true,serviceRecord?.valid ?? true,enterprise?.valid ?? true,
      (enterprise?.staffing?.lastHour ?? 0)<=hour,
      stock.values.allSatisfy({(0...100_000_000).contains($0)}),
      (-100_000_000_000_000_000...100_000_000_000_000_000).contains(cash) else{throw Violation("badFile")}
    guard plant?.valid ?? true,delivery?.valid ?? true,abs(center.x)<WorldScale.half,
          abs(center.y)<WorldScale.half,abs(length(tangent)-1)<0.01,residents<=housing
    else{throw Violation("badFile")}
  }
}

extension Town {
  @discardableResult mutating func reconcile(delta:Int64=0)->Bool {
    // Publish the census and the treasury as one transaction. A reversal
    // must also be representable as a positive Int64 expense.
    guard delta != .min,var bank=try? treasury else{return false}
    var next=0
    for lot in lots {
      guard (0...Population.limit-next).contains(lot.residents) else{return false}
      next+=lot.residents
    }
    guard (try? bank.replayPayment(delta)) != nil,
          let bill=try? bank.close(population:next,revenue:0,expenses:0,
                                   dailyEMA:ema,dailyCommitments:expenses),
          Self.cashRange.contains(bank.cash) else{return false}
    if let notices=frontageIncidents {
      let live=Set(lots.map(\.id))
      let retained=notices.filter{live.contains($0.key) && $0.value>hour}
      frontageIncidents=retained.isEmpty ? nil:retained
    }
    population=next
    if bill.grant>0 {granted=bill.grant}
    funds=bank.encode()
    return true
  }
}
