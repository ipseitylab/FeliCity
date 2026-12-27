import Foundation
import Synchronization
import simd
import FelicityContracts

struct City:Sendable {
  var land:Land
  var plan:Plan
  var town=Town()
  var people=Population()
  var radio=MobileLedger()
  var traffic=Traffic()
  var roadFlow=[LinkMeter]()
  var decor=Scenery()
  var art=[Data]()
  var census=Census()
  var rig=CameraRig()
  var tick:UInt64=0
  var calendar=CityCalendar()
  // An example's autosave slot follows the city through a manual Save As.
  // Both identities are closed enums, never a path supplied by a file.
  var workshop:PlayableCity?
  var tour:PlayableCity?
  var generatedExample:GeneratedExample?
  static func start(sample:Bool)throws->City {
    let land=Land.valley()
    return City(land:land,plan:try sample ? Plan.valley(land):Plan())
  }
}
private extension Lot {
  // A settings edit can be undone hours later. Replay just the fields the
  // player changed, retaining the live inventory, accounts and workforce.
  // Leave structural changes such as rezoning to the full replacement path.
  func applyingSettings(from before:Lot,to after:Lot)->Lot? {
    var recorded=before,live=self
    func copy<T:Equatable>(_ key:WritableKeyPath<Lot,T>) {
      guard before[keyPath:key] != after[keyPath:key] else{return}
      recorded[keyPath:key]=after[keyPath:key]
      live[keyPath:key]=after[keyPath:key]
    }
    // A workshop transform can move, rotate, raise and repaint several
    // buildings at once. Their business and resident ledgers stay live.
    copy(\.center)
    copy(\.tangent)
    copy(\.road)
    copy(\.index)
    copy(\.district)
    copy(\.tint)
    copy(\.foundationOffset)
    copy(\.plant)
    copy(\.campus)
    copy(\.parking)
    copy(\.parkRide)
    copy(\.equipment)
    copy(\.purchaseTerms)
    copy(\.output)
    copy(\.precinct)
    copy(\.areaID)
    copy(\.damaged)
    if before.lodging != after.lodging {
      // Pricing shares a record with prepaid stays and the last night's sales.
      let old=before.lodging ?? HotelLedger(),new=after.lodging ?? HotelLedger()
      var ledger=live.lodging ?? HotelLedger()
      if old.baseRate != new.baseRate {ledger.baseRate=new.baseRate}
      if old.yieldPricing != new.yieldPricing {ledger.yieldPricing=new.yieldPricing}
      live.lodging=after.lodging==nil && ledger==HotelLedger() ? nil:ledger
      recorded.lodging=after.lodging
    }
    return recorded==after ? live:nil
  }
}
struct Edit:Sendable {
  struct Pixel:Sendable {let index:Int;let before,after:Float}
  struct Change:Sendable {let index:Int;let before,after:V4}
  struct PageChange<T:Sendable>:Sendable {var key:Int;var before:[T]?;var after:[T]?}
  var surfaces=[PageChange<UInt32>]()
  init(surfaces:[PageChange<UInt32>],delta:Int64){roads=nil;self.surfaces=surfaces;cashDelta=delta}
  var exterior=[PageChange<Float>]()
  var channels=[PageChange<V4>]()
  var controlWorks:([WaterWorks],[WaterWorks])?
  var polygons:([PlanningArea],[PlanningArea])?
  var districtEdits:DistrictAmendment?
  var fleet:FleetEdit?
  var setback:RoadSetbacks?
  var amendment:RoadAmendment?
  var reposition:SiteTransfer?
  var adoption:OrdinanceEdit?
  var bikeEdit:BikeEdit?
  var development:EstateChange?
  var assignment:WingAssignment?
  var marine:HarborWork?
  var fire:FireEdit?
  init(port:HarborWork,delta:Int64){roads=nil;marine=port;cashDelta=delta}
  var railChanges:(TransitSnapshot,TransitSnapshot)?
  var service:ServiceEdit?
  init(hydraulics:([WaterWorks],[WaterWorks]),delta:Int64){roads=nil;controlWorks=hydraulics;cashDelta=delta}
  let roads:(Plan,Plan)?
  var cashDelta:Int64=0
  var ruleChange:(Int,Control?,Control?)?
  init(street:Int,old:Control?,new:Control?){roads=nil;ruleChange=(street,old,new)}
  var objects:([ObjectSite],[ObjectSite])?
  var models:ModelInsertion?
  init(_ from:[ObjectSite],_ to:[ObjectSite]){roads=nil;objects=(from,to)}
  var lots:([Lot],[Lot],Int64)?
  // Development continues without pushing history. IDs allocated after the
  // edit distinguish new tenants of a plot from intentional workshop overlaps.
  var nextLotID:Int?
  init(sites before:[Lot],after:[Lot],balanceChange:Int64){
    roads=nil;lots=(before,after,balanceChange)
  }
  var grades=[Pixel](),water=[Change]()
  init(_ old:Plan,_ new:Plan){roads=(old,new)}
  init(_ old:Land,_ new:Land) {
    roads=nil
    let before=old.region.detail,after=new.region.detail
    for key in Set(before.keys).union(after.keys) where before[key] != after[key] {
      exterior.append(PageChange(key:key,before:before[key],after:after[key]))
    }
    let a=old.outerWater.blocks,b=new.outerWater.blocks
    for key in Set(a.keys).union(b.keys) where a[key] != b[key] {
      channels.append(PageChange(key:key,before:a[key],after:b[key]))
    }
    for i in old.bed.indices {
      if old.bed[i] != new.bed[i] {grades.append(Pixel(index:i,before:old.bed[i],after:new.bed[i]))}
      if old.water[i] != new.water[i] {water.append(Change(index:i,before:old.water[i],after:new.water[i]))}
    }
  }
  var bytes:Int {
    var total=256+grades.count*MemoryLayout<Pixel>.stride+water.count*MemoryLayout<Change>.stride
    total+=surfaces.count*(SurfaceAtlas.count*8+128)
    total+=exterior.count*RegionalGrid.cells*8+channels.count*RegionalWater.count*32
    if let setback {total+=(setback.before.count+setback.after.count)*24}
    if let fleet {total+=(fleet.old?.count ?? 0)+(fleet.new?.count ?? 0)}
    if let development {total+=development.bytes}
    total+=marine?.bytes ?? 0
    if bikeEdit != nil {total+=3072}
    if let fire {total+=(fire.before.count+fire.after.count)*MemoryLayout<FireSite>.stride+fire.closures.count*MemoryLayout<(Int,Int?,Int?)>.stride}
    if let railChanges {total+=railChanges.0.memory+railChanges.1.memory}
    if let service {total+=service.memory}
    if let update=districtEdits {total+=(update.cells.count+update.sites.count)*MemoryLayout<DistrictAmendment.Swap>.stride}
    if let polygons {total+=(polygons.0+polygons.1).reduce(0){$0+256+$1.outline.ring.count*8}}
    if let works=controlWorks {total+=(works.0.count+works.1.count)*MemoryLayout<WaterWorks>.stride}
    if let roads {
      for plan in [roads.0,roads.1] {for r in plan.roads {total+=128+r.path.count*16}}
    }
    if let setback {total+=setback.moves.count*MemoryLayout<SiteTransfer>.stride}
    if let lots {total+=(lots.0.count+lots.1.count)*MemoryLayout<Lot>.stride}
    total+=models?.bytes ?? 0
    if let o=objects {total+=(o.0.count+o.1.count)*MemoryLayout<ObjectSite>.stride}
    return total
  }
  @discardableResult func apply(_ world:inout City,reverse:Bool)->Bool {
    guard cashDelta != .min,lots?.2 != Int64.min else{return false}
    // A later model-slot or treasury check can still reject a compound
    // command. Keep its earlier field changes private until all succeed.
    var next=world
    guard perform(&next,reverse:reverse) else{return false}
    world=next
    return true
  }
  func restorationIssue(in town:Town,reverse:Bool)->String? {
    guard let nextLotID,town.nextID>nextLotID else{return nil}
    let restoring=lots.map{reverse ? $0.0:$0.1} ?? []
    guard !restoring.isEmpty || reposition != nil else{return nil}
    let replacing=lots.map{reverse ? $0.1.count:$0.0.count} ?? 0
    if town.lots.count-replacing+restoring.count>Town.lotLimit {return "capacity"}
    let newer=town.lots.filter{$0.id>=nextLotID}
    guard !newer.isEmpty else{return nil}
    let parcels=ParcelIndex(newer)
    if restoring.contains(where:{parcels.overlaps(Plot($0),newer)}) {return "plotOccupied"}
    if let reposition,let site=town.lots.first(where:{$0.id==reposition.id}) {
      let address=reverse ? reposition.old:reposition.new
      let plot=Plot(center:address.center,axis:address.tangent,half:site.footprint*0.5)
      if parcels.overlaps(plot,newer) {return "plotOccupied"}
    }
    return nil
  }
  private func perform(_ world:inout City,reverse:Bool)->Bool {
    if restorationIssue(in:world.town,reverse:reverse) != nil {return false}
    if development?.removesLivePavement(in:world.town,reverse:reverse)==true {return false}
    if let service {return service.apply(to:&world,reverse:reverse)}
    if let lots {
      let prior=reverse ? lots.1:lots.0, items=reverse ? lots.0:lots.1
      let institutions=items.filter{$0.kind.uniqueInstitution}
      if !institutions.isEmpty {
        let removed=Set(prior.map(\.id))
        let kinds=Set(institutions.map(\.kind))
        guard kinds.count==institutions.count,!world.town.lots.contains(where:{
          kinds.contains($0.kind) && !removed.contains($0.id)
        }) else{return false}
        // Redo of a new build must still meet the prerequisite. An undo
        // restoring a demolished, inactive bureau preserves its old state.
        if !reverse,let bureau=institutions.first(where:{$0.kind == .financeBureau}),
           !removed.contains(bureau.id),!world.town.cityHallEstablished {return false}
      }
      let incoming=items.compactMap(\.leisureSite).filter(\.unique)
      if !incoming.isEmpty {
        let removed=Set(prior.map(\.id))
        guard Set(incoming).count==incoming.count,!world.town.lots.contains(where:{
          guard let site=$0.leisureSite else{return false}
          return incoming.contains(site) && !removed.contains($0.id)
        }) else{return false}
      }
    }
    if let bikeEdit, !bikeEdit.apply(to:&world.town,reverse:reverse){return false}
    if let marine {
      do {try marine.apply(to:&world.town,reverse:reverse)}catch{return false}
    }
    fire?.apply(to:&world.town,reverse:reverse)
    development?.install(in:&world.town,reverse:reverse)
    assignment?.apply(to:&world.town,reverse:reverse)
    if let railChanges {(reverse ? railChanges.0:railChanges.1).apply(&world)}
    districtEdits?.apply(&world.town,reverse:reverse)
    setback?.apply(to:&world.town,reverse:reverse)
    amendment?.apply(to:&world.town,reverse:reverse)
    reposition?.apply(to:&world.town,reverse:reverse)
    fleet?.apply(to:&world.town,reverse:reverse)
    adoption?.apply(to:&world.town,reverse:reverse)
    if let polygons {
      let restored=reverse ? polygons.0:polygons.1
      let state=Dictionary(uniqueKeysWithValues:world.town.regions.map{($0.id,$0)})
      world.town.areas=restored.map{state[$0.id] ?? $0}
    }
    if let works=controlWorks {world.land.devices=reverse ? works.0:works.1}
    for p in surfaces {world.land.region.surface.pages[p.key]=reverse ? p.before:p.after}
    for p in exterior {world.land.region.detail[p.key]=reverse ? p.before:p.after}
    for p in channels {world.land.outerWater.blocks[p.key]=reverse ? p.before:p.after}
    if !channels.isEmpty {world.land.outerWater.revision &+= 1}
    if !grades.isEmpty || !exterior.isEmpty {world.land.radioRevision &+= 1}
    if let change=ruleChange {world.town.rules[change.0]=reverse ? change.1:change.2}
    if cashDelta != 0,!world.town.reconcile(delta:reverse ? -cashDelta:cashDelta) {return false}
    if let models,!models.apply(to:&world,reverse:reverse){return false}
    if let o=objects {world.decor.sites=reverse ? o.0:o.1}
    if let roads {world.plan=reverse ? roads.0:roads.1}
    if let lots {
      let prior=reverse ? lots.1:lots.0
      var items=reverse ? lots.0:lots.1
      let keys=Set(prior.map(\.id))
      let removed=world.town.lots.filter{keys.contains($0.id)}
      if !prior.isEmpty,prior.count==items.count,zip(prior,items).allSatisfy({$0.id==$1.id}) {
        let positions=Dictionary(uniqueKeysWithValues:removed.indices.map{(removed[$0].id,$0)})
        for i in items.indices {
          guard let index=positions[items[i].id] else{return false}
          if fire != nil {
            items[i]=removed[index].applyingImpact(from:prior[i],to:items[i])
          }else if let updated=removed[index].applyingSettings(from:prior[i],to:items[i]) {
            items[i]=updated
          }
        }
        world.town.services=nil
      }
      world.town.exchange.accountEdit(prior:removed,now:items)
      world.town.lots.removeAll{keys.contains($0.id)}
      world.town.lots+=items
      world.town.lots.sort{$0.id<$1.id}
      guard world.town.reconcile(delta:reverse ? -lots.2:lots.2) else{return false}
    }
    for p in grades {
      guard world.land.bed.indices.contains(p.index) else{return false}
      world.land.bed[p.index]=reverse ? p.before:p.after
    }
    for p in water {
      guard world.land.water.indices.contains(p.index) else{return false}
      world.land.water[p.index]=reverse ? p.before:p.after
    }
    return true
  }
}
struct History {
  var entries=[Edit]()
  var cursor=0,bytes=0
  let cap:Int
  init(cap:Int=128<<20){self.cap=cap}
  var canUndo:Bool {cursor>0}
  var canRedo:Bool {cursor<entries.count}
  mutating func push(_ edit:Edit,nextLotID:Int?=nil)throws{
    var edit=edit
    edit.nextLotID=nextLotID
    let n=edit.bytes
    guard n>=0,n<=cap else{throw Violation("capacity")}
    while entries.count>cursor {bytes-=entries.removeLast().bytes}
    while !entries.isEmpty && (bytes>cap-n || entries.count>=256) {bytes-=entries.removeFirst().bytes}
    if entries.isEmpty {bytes=0}
    entries.append(edit);bytes+=n;cursor=entries.count
  }
  @discardableResult mutating func move(_ city:inout City,undo:Bool)->Bool {
    let index=cursor-(undo ? 1:0)
    if entries.indices.contains(index),let service=entries[index].service {
      let record=service.recording(city.town,reverse:undo)
      let retained=bytes-service.memory
      guard retained>=0,retained<=cap,record.memory<=cap-retained else{return false}
      guard record.apply(to:&city,reverse:undo) else{return false}
      entries[index].service=record
      bytes=retained+record.memory
      cursor+=undo ? -1:1
      return true
    }
    if undo && canUndo,entries[cursor-1].apply(&city,reverse:true) {cursor-=1;return true}
    if !undo && canRedo,entries[cursor].apply(&city,reverse:false) {cursor+=1;return true}
    return false
  }
}
enum WorldFile {
  // Keep only the identities of recently decoded cities. Even on a hit,
  // the archive reader must verify the actual bytes before rotation.
  private static let decoded = Mutex<[Data]>([])
  private static func usableBackup(_ url:URL, digest:Data)throws->Bool {
    if decoded.withLock({ $0.contains(digest) }) {return true}
    do { _=try read(url) }
    catch is DecodingError {return false}
    return true
  }
  private struct Meta:Codable {
    var n:Int
    var next:Int
    var count:Int
    var turnSchema:Int?
    var speedDefaults:[RoadClass:Int]?
    var calendar:CityCalendar?
    var workshop:PlayableCity?
    var tour:PlayableCity?
    var generatedExample:GeneratedExample?
    // Older saves lack this field. An intact checksum alone cannot tell us
    // that a required table was omitted by a previous writer.
    var requiredPages:[String:Int]?
    // Page counts do not encode how many rows were on the final page.
    var recordCounts:[String:Int]?
    // Keep CELL optional on the wire and leave the older, exact dictionary
    // of required row counts unchanged. Zero and an absent count differ.
    var radioTripCount:Int?
    var airfieldCounts:[Int]?
  }
  static let id=Data("Felicity.World.1".utf8)
  static let block=Archive.maximumPart
  static func parts(_ bytes:Int)->Int {(bytes+block-1)/block}
  static func slice<T>(_ data:[T],_ n:Int)->Data{
    data.withUnsafeBytes { bytes in
      let start=n*block
      return Data(bytes:bytes.baseAddress!.advanced(by:start),count:min(block,bytes.count-start))
    }
  }
  static func write(_ city:City,to url:URL,mode:Archive.CompressionMode = .rapid,
                    preservingMapBackups:Bool=false)throws{
    try Task.checkCancellation()
    try validateSnapshot(city)
    if city.people.count != city.town.population || city.census.net != city.people.count {
      var initialized=city
      try initializeRegister(in:&initialized)
      try encode(initialized,to:url,mode:mode,preservingMapBackups:preservingMapBackups)
    } else {
      try encode(city,to:url,mode:mode,preservingMapBackups:preservingMapBackups)
    }
  }
  private static func validateSnapshot(_ city:City)throws{
    try city.plan.validate()
    guard city.land.bed.count==Land.count,city.tick<UInt64.max/2,city.census.validCounters,
          city.radio.archiveTrips(at:city.town.hour).count<=Population.limit,
          city.traffic.regional?.valid != false,city.calendar.valid,city.rig.validArchive,
          city.traffic.reservedCount<=Traffic.cap,city.traffic.parked.count<=Traffic.maxBays,
          city.traffic.validArchiveClock,city.town.cycling?.valid != false,
          city.traffic.bikeReservationsMatch(city.town.cycling) else{throw Violation("badFile")}
    try city.town.validate()
    try city.validateShells()
  }
  private static func initializeRegister(in city:inout City)throws{
    // Only aggregate-only scenarios and old files without POPS need this.
    // Running settlement on a live register can delete people, create new
    // identities or change accounts before the staged comparison even begins.
    let population=city.town.population
    guard population>0,city.people.isEmpty,city.census==Census(),
          city.reconcilePeople(StreetGraph(city.plan,try Network(city.plan))),
          city.people.count==population else{throw Violation("badFile")}
  }
  // Finish encoding the detached headers before starting the nested
  // readback. Large Town and Traffic locals otherwise stay on the worker
  // stack throughout the decoder and its validators in debug builds.
  private static func townPages(_ town:Town,_ encoder:PropertyListEncoder)throws->PagedProperty {
    var core=town;core.areas=nil;core.harbor=nil;core.campuses=nil;core.lots=[];core.metro=nil;core.calls=nil;core.lines=[];core.exchange.incoming=[];core.publicWorks?.operations=[];core.orders?.active=[];core.coverage?.cells=[:]
    core.cycling?.bays=[];core.cycling?.claims=[:]
    core.watch?.posts=[];core.watch?.beats=[];core.watch?.roadIndex=[:]
    return try PagedProperty(encoder.encode(core))
  }
  private static func flowPages(_ traffic:Traffic,_ encoder:PropertyListEncoder)throws->PagedProperty {
    var flow=traffic;flow.obstructed=nil;flow.penalties=nil;flow.running=[];flow.departures=nil;flow.clocks=nil;flow.queues=nil
    flow.parked=[:];flow.parkingLedger?.owners=[:]
    return try PagedProperty(encoder.encode(flow))
  }
  private static func encode(_ city:City,to url:URL,mode:Archive.CompressionMode,
                             preservingMapBackups:Bool)throws{
    let encoder=PropertyListEncoder();encoder.outputFormat = .binary
    let h=parts(Land.count*4),w=parts(Land.count*16),r=city.plan.roads.count
    let residents=parts(city.people.count*MemoryLayout<Resident>.stride)
    let lotCount=(city.town.lots.count+127)/128
    let spaces=city.traffic.parked.keys.sorted()
    let bayPages=(spaces.count+511)/512
    try Task.checkCancellation()
    let townData=try townPages(city.town,encoder)
    let flowData=try flowPages(city.traffic,encoder)
    let controls=city.plan.junctionSettings ?? []
    let policies=(controls.count+7)/8
    let supplemental=try SavePages(city)
    var pages=supplemental.requiredPages
    for (tag,count) in ["MANF":1,"META":1,"JUNC":policies,"LAND":h,"HYDR":w,"NETW":r,
                        "TOWN":townData.count,"FISC":1,"LOTS":lotCount,"POPS":1,"CITZ":residents,
                        "PHIS":city.people.accountPages,"STUD":city.people.studyPages,"PROP":1,"MESH":city.art.count,
                        "FLOW":flowData.count,"BAYS":bayPages,"TRIP":city.traffic.reservedCount] where count>0 {
      pages[tag]=count
    }
    let meta=Meta(n:Land.n,next:city.plan.nextID,count:r,turnSchema:4,speedDefaults:city.plan.speedDefaults,calendar:city.calendar,
                  workshop:city.workshop,tour:city.tour,generatedExample:city.generatedExample,requiredPages:pages,
                  recordCounts:city.archiveRecordCounts,radioTripCount:city.radio.archiveTrips(at:city.town.hour).count,
                  airfieldCounts:city.airfieldCounts)
    let header=Archive.Header(tick:city.tick,seed:0x46454c31,
        count:6+townData.count+flowData.count+supplemental.count+policies+bayPages+h+w+r+lotCount+residents
              + city.people.accountPages+city.people.studyPages+city.art.count+city.traffic.reservedCount)
    try Archive.write(to:url,header:header,mode:mode,validateStaged:{ file in
      // Run the real decoder before rotating backups. This also verifies
      // compressed data, reference integrity and the native resident ledger.
      let copy=try read(file)
      try verifySnapshot(copy,against:city)
    },backupIsUsable:preservingMapBackups ? MapProject.usableBackup:usableBackup){i in
      if i==0 {return .init("MANF",payload:id)}
      if i==1 {return .init("META",payload:try encoder.encode(meta))}
      if i<2+policies {
        let index=i-2,k=index*8
        return .init("JUNC",index:index,payload:try encoder.encode(Array(controls[k..<min(controls.count,k+8)])))
      }
      if i<2+policies+supplemental.count {return try supplemental.part(i-2-policies)}
      let j=i-2-policies-supplemental.count
      if j<h {return .init("LAND",index:j,payload:slice(city.land.bed,j))}
      if j<h+w {return .init("HYDR",index:j-h,payload:city.land.water.slice(j-h,block:block))}
      if j<h+w+r {
        let k=j-h-w
        return .init("NETW",index:k,payload:try encoder.encode(city.plan.roads[k]))
      }
      let townIndex=j-h-w-r
      if townIndex<townData.count {return try townData.part("TOWN",townIndex)}
      let m=townIndex-townData.count
      if m==0 {return .init("FISC",version:2,payload:city.town.funds)}
      if m<=lotCount {
        let index=m-1,start=index*128
        return .init("LOTS",index:index,payload:try encoder.encode(Array(city.town.lots[start..<min(city.town.lots.count,start+128)])))
      }
      if m==lotCount+1 {return .init("POPS",payload:try encoder.encode(city.census))}
      if m<lotCount+2+residents {
        let page=m-lotCount-2
        return .init("CITZ",index:page,payload:city.people.encode(page))
      }
      let personal=m-lotCount-2-residents
      if personal<city.people.accountPages {return .init("PHIS",index:personal,payload:city.people.encode(personal,history:true))}
      let study=personal-city.people.accountPages
      if study<city.people.studyPages {return .init("STUD",index:study,payload:city.people.studyPage(study))}
      let artIndex=study-city.people.studyPages
      if artIndex==0 {return .init("PROP",payload:try encoder.encode(city.decor))}
      if artIndex<=city.art.count {return .init("MESH",index:artIndex-1,payload:city.art[artIndex-1])}
      let flowIndex=artIndex-city.art.count-1
      if flowIndex<flowData.count {return try flowData.part("FLOW",flowIndex)}
      let moving=flowIndex-flowData.count
      if moving<bayPages {
        let low=moving*512,high=min(spaces.count,low+512)
        let group=Dictionary(uniqueKeysWithValues:spaces[low..<high].map{($0,city.traffic.parked[$0]!)})
        return .init("BAYS",index:moving,payload:try encoder.encode(group))
      }
      if moving-bayPages<city.traffic.reservedCount {
        let index=moving-bayPages
        let ride=index<city.traffic.running.count ? city.traffic.running[index]:city.traffic.departures![index-city.traffic.running.count]
        return .init("TRIP",version:TripPage.version,index:index,payload:try encoder.encode(TripPage(ride)))
      }
      return .init("CAMR",required:false,payload:try encoder.encode(city.rig))
    }
  }
  /// Compare live state after the real decoder has rebuilt its derived
  /// indices. In particular, matching counts cannot detect a lost account,
  /// a rounded route coordinate or a discarded pending order.
  static func verifySnapshot(_ copy:City,against source:City)throws {
    guard copy.tick==source.tick,copy.calendar==source.calendar,copy.rig==source.rig,
          copy.workshop==source.workshop,copy.tour==source.tour,copy.generatedExample==source.generatedExample,
          copy.decor==source.decor,copy.art==source.art,copy.plan==source.plan,copy.land.bed==source.land.bed,
          copy.land.water==source.land.water,copy.roadFlow==source.roadFlow else{throw Violation("badFile")}
    try verifyLand(copy.land,source.land)
    try Task.checkCancellation()
    guard copy.census==source.census,copy.people==source.people else{throw Violation("badFile")}
    try verifyTown(copy.town,source.town)
    try Task.checkCancellation()
    guard copy.radio.matchesArchive(source.radio,at:source.town.hour) else{throw Violation("badFile")}
    try verifyTraffic(copy.traffic,source.traffic)
  }
  private static func verifyLand(_ land:Land,_ originalLand:Land)throws {
    guard land.devices==originalLand.devices,land.waterMeter==originalLand.waterMeter,
          land.outerWater.blocks==originalLand.outerWater.blocks,
          land.region.surface==originalLand.region.surface,land.region.detail==originalLand.region.detail,
          land.region.datum?.manifest==originalLand.region.datum?.manifest,
          land.region.datum?.raw==originalLand.region.datum?.raw else{throw Violation("badFile")}
  }
  private static func verifyTown(_ a:Town,_ b:Town)throws {
    guard a.nextID==b.nextID,a.hour==b.hour,a.population==b.population,a.employed==b.employed,
          a.workingAge==b.workingAge,a.ownerDrivers==b.ownerDrivers,a.household==b.household,
          a.revenue==b.revenue,a.expenses==b.expenses,a.ema==b.ema,a.granted==b.granted,
          a.tax==b.tax,a.budget==b.budget,a.roadIncome==b.roadIncome,a.parkingPrice==b.parkingPrice,
          a.networkUpkeep==b.networkUpkeep,a.xp==b.xp,a.happiness==b.happiness,
          a.power==b.power,a.load==b.load,a.water==b.water,a.demand==b.demand,
          a.incidents==b.incidents,a.frontageIncidents==b.frontageIncidents,a.lift==b.lift,
          a.displayName==b.displayName,a.nameKey==b.nameKey,a.development==b.development,
          a.style==b.style,a.streetReview==b.streetReview else{throw Violation("badFile")}
    guard a.rules==b.rules,a.wear==b.wear,a.fieldTraffic==b.fieldTraffic,a.lots==b.lots,
          a.lineID==b.lineID,a.lines==b.lines,a.metro==b.metro,a.coverage==b.coverage,
          (a.areas ?? [])==(b.areas ?? []),(a.campuses ?? [])==(b.campuses ?? []),
          a.watch?.posts==b.watch?.posts,a.watch?.wards==b.watch?.wards,a.watch?.global==b.watch?.global,
          a.vehicles==b.vehicles,a.council==b.council,
          a.clearance==b.clearance,a.screeners==b.screeners,a.bulletins==b.bulletins,
          a.outlook==b.outlook,a.governance==b.governance,a.business==b.business,
          a.treaties==b.treaties,a.irrigation==b.irrigation,a.fiscalPolicy==b.fiscalPolicy,
          a.attraction==b.attraction,a.healthFund==b.healthFund,
          b.growth==nil || a.growth==b.growth,
          a.funds==b.funds,a.closing==b.closing,a.debt==b.debt,a.accounts==b.accounts,
          a.exchange==b.exchange,a.orders==b.orders,a.accidents==b.accidents,
          a.publicWorks==b.publicWorks,a.harbor==b.harbor,
          (a.calls ?? [])==(b.calls ?? []) else{throw Violation("badFile")}
    guard a.market==b.market,
          a.history==b.history,a.gateways==b.gateways,a.districts==b.districts,
          a.schoolReport==b.schoolReport,a.cycleReport==b.cycleReport,a.cycling==b.cycling,
          a.environment==b.environment,a.turbinePower==b.turbinePower,a.reports==b.reports,
          a.enforcement==b.enforcement
    else{throw Violation("badFile")}
  }
  private static func verifyTraffic(_ copy:Traffic,_ source:Traffic)throws {
    var original=source
    original.separateDepartures()
    // The writer omits these derived indexes. Validate the original
    // against the rebuilt copy before the staged file can be installed.
    if let obstructions=original.obstructed,!obstructions.isEmpty,
       obstructions != copy.obstructed {throw Violation("badFile")}
    var ledger=original.garages
    if ledger.owners.isEmpty {ledger.owners=copy.garages.owners}
    guard ledger==copy.garages,copy.parked==original.parked,copy.regional==original.regional,
          copy.options==original.options,copy.counters==original.counters,copy.residual==original.residual,
          copy.exactClock==original.exactClock,copy.time==original.time,copy.phase==original.phase,
          copy.arrivals==original.arrivals,copy.denied==original.denied,copy.crashes==original.crashes,
          copy.nextHour==original.nextHour,copy.average==original.average,copy.clearAfter==original.clearAfter,
          copy.roadVolumes==original.roadVolumes,copy.counts==original.counts,
          original.nextVehicle==nil || copy.nextVehicle==original.nextVehicle,
          copy.cabMeter==original.cabMeter,copy.strategic==original.strategic,
          (copy.penalties ?? [])==(original.penalties ?? []),
          copy.transfers==original.transfers,copy.reports==original.reports,
          copy.handoffs==original.handoffs,copy.cargoReceipts==original.cargoReceipts,
          (copy.clocks ?? [:])==(original.clocks ?? [:]),
          copy.running.elementsEqual(original.running,by:{$0.matchesSnapshot($1)}),
          (copy.departures ?? []).elementsEqual(original.departures ?? [],by:{$0.matchesSnapshot($1)})
    else{throw Violation("badFile")}
  }
  /// A decode owns its scratch tables. Keep them off the worker stack:
  /// a staged write already holds the source city while checking the new
  /// file, and airports and other campuses have nested validators.
  final class Reader {
    private let decoder=PropertyListDecoder()
    private var supplemental=LoadedPages()
    private var policies=[JunctionSettings]()
    private var terrain=[Float](),water=[V4](),roads=[Road](),rig=CameraRig()
    private var decor=Scenery(),art=[Data](),traffic=Traffic()
    private var people=Population(),census:Census?,cardPages=0,studyPages=0
    private var town=Town(),treasury:Data?,legacyFunds:Data?,hasTown=false
    private var meta:Meta?,manifest=false,camera=false,samples=0,hasFlow=false
    private var pages=[String:Int]()
    private var mislabeledTable=false
    private var townData=PagedProperty.Reader(),flowData=PagedProperty.Reader()

    private func unpack<T:BitwiseCopyable>(_ part:Archive.Part,_ dest:inout [T]) throws {
      let stride=MemoryLayout<T>.stride
      guard part.payload.count%stride==0,dest.count+part.payload.count/stride<=Land.count else{throw Violation("badFile")}
      let count=part.payload.count/stride
      // Data may be unaligned. Copy directly into reserved, aligned array
      // storage, avoiding a per-sample load and append for all 513² cells.
      part.payload.withUnsafeBytes { raw in
        dest.append(contentsOf:[T](unsafeUninitializedCapacity:count){out,initialized in
          UnsafeMutableRawBufferPointer(out).copyMemory(from:raw)
          initialized=count
        })
      }
    }

    func accept(_ p:Archive.Part)throws {
      guard try decodeKnownPart(p) else{return}
      if p.required {pages[p.tag,default:0]+=1}
      else if p.tag != "CAMR",p.tag != "CELL",p.tag != "TILE" {mislabeledTable=true}
    }

    // Only extensions the reader skips may be absent from the inventory.
    // A recognized table cannot opt out of the check by clearing a flag.
    private func decodeKnownPart(_ p:Archive.Part)throws->Bool {
      if p.tag=="FISC" {
        guard p.index==0 else{throw Violation("badFile")}
        treasury=try Treasury(bytes:p.payload,schema:p.version).encode()
        if p.version==1 {legacyFunds=p.payload}
        return true
      }
      if p.tag=="TRIP" {
        guard traffic.running.count<Traffic.cap else{throw Violation("capacity")}
        traffic.running.append(try TripPage.read(p,with:decoder))
        return true
      }
      if p.tag=="TOWN" {
        guard !hasTown else{throw Violation("badFile")}
        if let bytes=try townData.accept(p,declared:meta?.requiredPages?[p.tag]) {
          town=try decoder.decode(Town.self,from:bytes)
          hasTown=true
        }
        return true
      }
      if p.tag=="FLOW" {
        guard !hasFlow,traffic.running.isEmpty,traffic.parked.isEmpty else{throw Violation("badFile")}
        if let bytes=try flowData.accept(p,declared:meta?.requiredPages?[p.tag]) {
          traffic=try decoder.decode(Traffic.self,from:bytes)
          guard traffic.regional?.valid != false,traffic.running.isEmpty,traffic.departures==nil,traffic.clocks==nil,
                traffic.queues==nil,traffic.parked.count<=Traffic.cap,traffic.validArchiveClock else{throw Violation("badFile")}
          hasFlow=true
        }
        return true
      }
      guard p.version==1 else {if !p.required{return false};throw Violation("badFile")}
      if try supplemental.accept(p,decoder){return true}
      switch p.tag {
      case "MANF": guard p.index==0 && p.payload==WorldFile.id else{throw Violation("badFile")};manifest=true
      case "META":
        let m=try decoder.decode(Meta.self,from:p.payload)
        guard manifest,p.index==0,m.n==Land.n,m.calendar?.valid != false,
              (0...Population.limit).contains(m.radioTripCount ?? 0),
              (0...4).contains(m.turnSchema ?? 0),(0...Plan.maxRoads).contains(m.count) else{throw Violation("badFile")}
        meta=m;terrain.reserveCapacity(Land.count);water.reserveCapacity(Land.count)
      case "JUNC":
        let page=try decoder.decode([JunctionSettings].self,from:p.payload)
        guard policies.count==p.index*8,(1...8).contains(page.count),policies.count+page.count<=65536 else{throw Violation("capacity")}
        policies+=page
      case "LAND":try unpack(p,&terrain)
      case "HYDR":try unpack(p,&water)
      case "NETW":
        guard roads.count<Plan.maxRoads else{throw Violation("capacity")}
        let road=try decoder.decode(Road.self,from:p.payload);samples+=road.path.count
        guard samples<=Plan.maxSamples else{throw Violation("capacity")}
        roads.append(road)
      case "LOTS":
        guard hasTown,town.lots.count==p.index*128,town.lots.count<Town.lotLimit else{throw Violation("badFile")}
        let page=try decoder.decode([Lot].self,from:p.payload)
        guard (1...128).contains(page.count),town.lots.count+page.count<=Town.lotLimit else{throw Violation("badFile")}
        town.lots+=page
      case "BAYS":
        let slots=try decoder.decode([Int:Parking].self,from:p.payload)
        guard hasFlow,traffic.parked.count==512*p.index else{throw Violation("badFile")}
        guard (1...512).contains(slots.count),traffic.parked.count+slots.count<=Traffic.maxBays else{throw Violation("capacity")}
        for (key,v) in slots {
          guard traffic.parked[key]==nil else{throw Violation("badFile")}
          traffic.parked[key]=v
        }
      case "PROP":
        guard p.index==0 else{throw Violation("badFile")}
        decor=try decoder.decode(Scenery.self,from:p.payload)
      case "MESH":guard art.count<Scenery.modelLimit else{throw Violation("capacity")};art.append(p.payload)
      case "POPS":
        guard p.index==0 else{throw Violation("badFile")}
        census=try decoder.decode(Census.self,from:p.payload)
        guard let census,census.validCounters,(0...Population.limit).contains(census.net),
              !hasTown || town.population==census.net else{throw Violation("badFile")}
        if let inventory=meta?.requiredPages {
          // Reject inconsistent page counts before allocating a large roll.
          let n=census.net
          guard inventory["CITZ",default:0]==parts(n*MemoryLayout<Resident>.stride),
                inventory["PHIS",default:0]==Population.pages(n,per:Population.accountsPerPage),
                inventory["STUD"].map({$0>0 && $0==Population.pages(n,per:Population.studiesPerPage)}) ?? true
          else{throw Violation("badFile")}
        }
      case "CITZ":
        guard cardPages==0 else{throw Violation("badFile")}
        if let total=census?.net ?? (hasTown ? town.population:nil) {
          guard (0...Population.limit).contains(total),people.count<total,
                p.payload.count==min(total-people.count,Population.wirePerPage)*MemoryLayout<Resident>.stride
          else{throw Violation("badFile")}
        }
        try people.load(p)
      case "PHIS":guard p.index==cardPages else{throw Violation("badFile")};try people.load(p);cardPages+=1
      case "STUD":
        guard p.index==studyPages,cardPages==people.accountPages else{throw Violation("badFile")}
        try people.loadStudies(p);studyPages+=1
      case "CAMR":
        rig=try decoder.decode(CameraRig.self,from:p.payload)
        guard p.index==0,rig.validArchive else{throw Violation("badFile")};camera=true
      default:if p.required {throw Violation("badFile")};return false
      }
      return true
    }

    private func validatedPlan(_ m:Meta,tick:UInt64)throws->Plan {
      if m.requiredPages != nil || m.recordCounts != nil {
        // Cross-check the inventory against invariants outside the inventory.
        // Otherwise dropping a whole table and its entry could erase accounts.
        let singletons=["MANF","META","WMET","FISC","POPS","PROP"]
        guard !mislabeledTable,m.requiredPages.map({$0==pages}) ?? true,singletons.allSatisfy({pages[$0]==1}),
              hasTown,hasFlow,pages["TOWN"] != nil,pages["FLOW"] != nil,
              pages["LAND"]==parts(Land.count*4),pages["HYDR"]==parts(Land.count*16),
              pages["NETW",default:0]==m.count,pages["CITZ",default:0]==parts(people.count*MemoryLayout<Resident>.stride),
              pages["PHIS",default:0]==people.accountPages,cardPages==people.accountPages
        else{throw Violation("badFile")}
      }
      guard studyPages==people.studyPages,
        roads.count==m.count,terrain.count==Land.count,water.count==Land.count,
        census != nil || people.isEmpty,
        terrain.allSatisfy({(-60...220).contains($0)}),
        water.allSatisfy({$0.x>=0 && $0.x<1000 && abs($0.y)<20000 && abs($0.z)<20000 && $0.w>=0 && $0.w<1e6}),
        tick<UInt64.max/2 else{throw Violation("badFile")}
      let plan=Plan(roads:roads,nextID:m.next,junctionSettings:policies.isEmpty ? nil:policies,speedDefaults:m.speedDefaults);try plan.validate()
      // The old TOWN mirror can still contain the 17-byte peak ledger.
      // Require an exact match before dropping its historical peak. A
      // partially upgraded mirror must agree with the canonical v2 bytes.
      if let legacyFunds,hasTown,town.funds==legacyFunds,let treasury {town.funds=treasury}
      if hasTown ? treasury != town.funds : treasury != nil {throw Violation("badFile")}
      try town.validate(awaitingPages:true)
      return plan
    }

    private func baseCity(_ m:Meta,plan:Plan,tick:UInt64)throws->City {
      guard m.generatedExample==nil || (m.tour==nil && m.workshop==nil) else{throw Violation("badFile")}
      if let workshop=m.workshop {
        guard workshop.workshopFile != nil,try town.treasury.regime == .sandbox else{throw Violation("badFile")}
      }
      if let tour=m.tour {
        guard m.workshop==nil,tour.workshopFile==nil,try town.treasury.regime == .sandbox else{throw Violation("badFile")}
      }
      return City(land:Land(bed:terrain,water:water),plan:plan,town:town,census:census ?? Census(),rig:camera ? rig:CameraRig(),tick:tick,calendar:m.calendar ?? CityCalendar(),workshop:m.workshop,tour:m.tour,generatedExample:m.generatedExample)
    }

    private func restoreServices(in city:inout City)throws {
      try supplemental.apply(&city)
      try city.town.validate()
      try city.town.validateTransit()
      guard city.town.deliveryBalanced,traffic.cabBalanced,
            traffic.running.allSatisfy({$0.driver?.validDrops != false && $0.validWagons}) else{throw Violation("badFile")}
      if !supplemental.penalties.isEmpty {
        guard traffic.penalties==nil else{throw Violation("badFile")}
        traffic.penalties=supplemental.penalties
      }
      guard traffic.bikeReservationsMatch(city.town.cycling) else{throw Violation("badFile")}
      try traffic.restoreParkingIndexes()
      try traffic.restoreVehicleIDs()
      traffic.separateDepartures()
      guard (traffic.departures?.count ?? 0)<=Traffic.waitingLimit else{throw Violation("capacity")}
      try decor.validate(art);city.decor=decor;city.art=art;city.traffic=traffic
      try city.validateShells()
      if !supplemental.clockTable.isEmpty {city.traffic.clocks=supplemental.clockTable}
    }

    private func restorePopulationAndTurns(in city:inout City,meta m:Meta)throws {
      if let census {
        // Station jobs depend on LINE, METR and TUBE. Build the native
        // index only after those pages are attached and validated. Keep
        // the register uniquely owned until then, avoiding a full clone.
        guard people.count==city.town.population,census.net==people.count,
              cardPages==0 || cardPages==people.accountPages,
              people.restoreIndexes(city.town.lots,teams:city.town.metroWatch().teams),
              people.audit(serial:census.serial) else{throw Violation("badFile")}
        city.people=people
      }else if city.town.population>0 {
        try WorldFile.initializeRegister(in:&city)
      }
      if m.turnSchema==4 {
        if city.traffic.running.contains(where:{$0.guide?.gates.isEmpty==false}) ||
            city.traffic.departures?.contains(where:{$0.guide?.gates.isEmpty==false})==true {
          let graph=StreetGraph(city.plan,try Network(city.plan,land:city.land))
          if !city.traffic.matchesTurns(graph.lanes) {
            // Early schema-4 maps can have shifted turn table indices.
            // Rebind by the two saved lane ends, never by index alone.
            city.traffic.joinDepartures()
            guard city.traffic.restoreTurns(graph.lanes) else{throw Violation("badFile")}
            city.traffic.separateDepartures()
          }
        }
      }else if city.traffic.running.contains(where:{$0.guide?.gates.isEmpty==false}) || city.traffic.departures?.isEmpty==false {
        city.traffic.joinDepartures()
        defer{city.traffic.separateDepartures()}
        let graph=StreetGraph(city.plan,try Network(city.plan,land:city.land))
        if !city.traffic.restoreTurns(graph.lanes) {city.validateTrips(graph)}
      }
    }

    func assembled(tick:UInt64)throws->City {
      guard let m=meta else{throw Violation("badFile")}
      try Task.checkCancellation()
      let plan=try validatedPlan(m,tick:tick)
      var city=try baseCity(m,plan:plan,tick:tick)
      try restoreServices(in:&city)
      if let count=m.radioTripCount,count != city.radio.trips.count {throw Violation("badFile")}
      if let counts=m.airfieldCounts,counts != city.airfieldCounts {throw Violation("invalidCampus")}
      try Task.checkCancellation()
      try restorePopulationAndTurns(in:&city,meta:m)
      if let counts=m.recordCounts,counts != city.archiveRecordCounts {throw Violation("badFile")}
      if city.town.growth==nil {city.town.seedGrowth()}
      return city
    }
  }

  static func read(_ url:URL)throws->City {
    let state=Reader()
    let (header,digest)=try Archive.scanWithDigest(url,visit:state.accept)
    let city=try state.assembled(tick:header.tick)
    decoded.withLock { entries in
      if !entries.contains(digest) {
        if entries.count>=32 {entries.removeFirst()}
        entries.append(digest)
      }
    }
    return city
  }
  /// Repair the playable copy before
  /// constructing its render mesh and traffic graph, including backup loads.
  static func recoverForPlay(_ url:URL,backup:Int?=nil,expected:FileStamp?=nil)throws->(City,Bool,BuiltWorld) {
    try recoverGeneration(url,backup:backup) { candidate,recovered in
      // The number of a backup is positional. Another save can put a
      // different city at the same URL between menu discovery and decoding.
      func checkSelection() throws {
        if let expected, FileStamp(candidate,followLinks:false) != expected {throw Violation("fileChanged")}
      }
      try checkSelection()
      var city=try read(candidate)
      try checkSelection()
      try Task.checkCancellation()
      let (network,graph)=try city.prepareHighways()
      try Task.checkCancellation()
      let world=BuiltWorld(network:network,geometry:try Geometry(city,net:network),streets:graph)
      let prepared=try PreparedCity(city,world:world,restored:true)
      return (prepared.city,recovered,world)
    }
  }
  static func recover(_ url:URL)throws->(City,Bool) {
    try recoverGeneration(url) { candidate,recovered in (try read(candidate),recovered) }
  }
  /// A readable archive may still fail while constructing its playable world.
  /// Retry the entire operation, preserving the primary error if all fail.
  static func recoverGeneration<T>(_ url:URL,backup:Int?=nil,load:(URL,Bool)throws->T)throws->T {
    try Task.checkCancellation()
    if let backup {
      let files=Archive.generations(url)
      guard backup>0,files.indices.contains(backup) else{throw Violation("badFile")}
      // A player chose this exact generation. Never silently open another.
      return try load(files[backup],true)
    }
    do {return try load(url,false)}
    catch is CancellationError {throw CancellationError()}
    catch {
      for other in Archive.generations(url).dropFirst() {
        try Task.checkCancellation()
        do {return try load(other,true)}
        catch is CancellationError {throw CancellationError()}
        catch {continue}
      }
      throw error
    }
  }
}
