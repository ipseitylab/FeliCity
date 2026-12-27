import Foundation
import Metal
import simd
import FelicityContracts

final class Fleet {
  let cars:MotorPool
  let walkers:FootTraffic
  var batches=[CarBatch]()
  private(set) var launchPlume:LaunchPlume?
  let buffer:MTLBuffer
  let ranges:[Range<Int>]
  private var byType:[[V4]]
  private var roster=[Int:Line]()
  private var railManifest=RailManifest()
  private var arrivals=PlatformQueue()
  private var away=Set<Int>()
  private var occupiedStands=Set<Int>()
  private var readyCarriers=[Int:Int]()
  private var carrierByID=[Int:AirService]()

  private final class LoadBox:@unchecked Sendable {
    let lock=NSLock()
    var buffer:MTLBuffer?
    var ranges:[Range<Int>]?
    var cars:MotorPool?
    var walkers:FootTraffic?
    var error:Error?
  }

  private static func loadFleetBuffer(_ d:MTLDevice)throws->(MTLBuffer,[Range<Int>]) {
    guard let url=Bundle.module.url(forResource:"Fleet",withExtension:"mesh",subdirectory:"Resources") else{throw Violation("fleet")}
    let file=try FileSnapshot.read(url,limit:FleetLayout.byteLimit,followLinks:false)
    let layout=try FleetLayout(file)
    var spans=layout.spans,total=layout.vertexCount
    let extra=ScenicBalloon.meshes + LaunchDisplay.meshes
    for mesh in extra {
      spans.append(total..<(total+mesh.count))
      total+=mesh.count
    }
    guard let b=d.makeBuffer(length:total*16,options:.storageModeShared) else{throw Violation("fleet")}
    var start=layout.vertexCount
    for mesh in extra {
      mesh.withUnsafeBytes {raw in b.contents().advanced(by:start*16).copyMemory(from:raw.baseAddress!,byteCount:raw.count)}
      start+=mesh.count
    }
    file.withUnsafeBytes { raw in
      guard let src=raw.baseAddress else{return}
      let dst=b.contents()
      for i in layout.spans.indices {
        let count=spans[i].count*16
        memcpy(dst.advanced(by:spans[i].lowerBound*16),src.advanced(by:layout.fileOffsets[i]),count)
      }
    }
    return (b,spans)
  }

  init(_ d:MTLDevice)throws {
    let box=LoadBox()
    DispatchQueue.concurrentPerform(iterations:2) { worker in
      autoreleasepool {
        do {
          if worker==0 {
            let (b,spans)=try Self.loadFleetBuffer(d)
            let pool=try MotorPool(d)
            box.lock.withLock {box.buffer=b;box.ranges=spans;box.cars=pool}
          } else {
            let foot=try FootTraffic(d)
            box.lock.withLock {box.walkers=foot}
          }
        } catch {
          box.lock.withLock {if box.error==nil {box.error=error}}
        }
      }
    }
    if let err=box.error {throw err}
    guard let b=box.buffer,let spans=box.ranges,let pool=box.cars,let foot=box.walkers else{throw Violation("fleet")}
    buffer=b;ranges=spans;cars=pool;walkers=foot
    byType=Array(repeating:[],count:spans.count)
  }

  func prepare(_ city:City,_ slot:FrameSlot,_ data:FrameData,pads:[ParkedRotor],dispatch:[DispatchSite],launchSites:[LaunchSite]=[],platforms:[StopPost]=[])throws {
    let traffic=city.traffic
    for i in byType.indices where !byType[i].isEmpty {byType[i].removeAll(keepingCapacity:true)}
    let blend=clamp(Float(traffic.residual ?? 0)*10,0,1)
    let clock=Float(traffic.simulationTime.truncatingRemainder(dividingBy:3600))
    let lines=city.town.lines
    roster.removeAll(keepingCapacity:true)
    for line in lines where roster[line.id]==nil {roster[line.id]=line}
    slot.pavement.begin(focus:city.rig.camera.focus,daylight:data.season.x)
    cars.begin(data,pavement:slot.pavement)
    walkers.clear()
    for (index,m) in traffic.running.enumerated() {
      let (p,d)=m.renderedPose(blend)
      if let party=m.party {
        let px=cars.visible(p+V3(0,0.8,0),radius:party.mode.riding || party.isGroup ? 1.63:1.09)
        walkers.submit(index:index,party:party,back:(m.driver?.stopIndex ?? 0)>0,pixels:px)
        if px>9,let model=m.model,model.roadMode != nil {
          let v=AutoInstance(model,p,dir:d,velocity:m.rate,paint:m.look ?? .privateUse,rgb:m.livery)
          slot.pavement.project(model,v,driving:true)
        }
        continue
      }
      let key=m.driver?.passengerID ?? m.driver?.id ?? 0
      let kind=m.kind
      let line=m.line>0 ? roster[m.line]:nil
      if let asset=m.bodyModel(line:line,town:city.town) {
        if asset.isRail {
          let tint=m.look ?? m.driver?.assignment?.duty.paint ?? (line?.mode == .taxi ? .cityTaxi:line != nil ? .civicTransit:.privateUse)
          let rgb=tint == .privateUse ? (m.livery>0 ? m.livery:asset.rgb(key,paint:tint)):tint == .civicTransit ? m.livery:tint.color
          let roll=(blend-1)*m.rate*0.1
          asset.consist(line?.consist ?? (1+(m.driver?.wagons?.wagons ?? 0))){stock,station,span,back in
            let gear=RunningGear(m.sampleVehicle(roll+station+span),m.sampleVehicle(roll+station-span))
            let heading:Float=back ? -1:1
            let body=AutoInstance(stock,gear.point,dir:gear.dir*heading,slope:gear.slope*heading,
                 velocity:m.rate*heading,paint:tint,rgb:rgb,distance:m.distance*heading,
                 interior:PassengerInterior(m.driver?.riders ?? 0,line?.ratedCapacity ?? 0))
            cars.emit(stock,body)
          }
          continue
        }
        let pixels=cars.visible(p,radius:asset.long*0.713)
        if pixels<=0 {continue}
        let tangent=m.route[m.cursor]-m.route[m.cursor-1]
        let grade=tangent.y/max(0.1,length(tangent.plane))
        let tint=m.look ?? m.driver?.assignment?.duty.paint ?? (line?.mode == .taxi ? .cityTaxi:line != nil ? .civicTransit:.privateUse)
        let rgb=tint == .privateUse ? (m.livery>0 ? m.livery:asset.rgb(key,paint:tint)):tint == .civicTransit ? m.livery:tint.color
        // A taking-off aircraft can have a vertical velocity while still
        // facing along the departure corridor.
        let dir=length_squared(d)>0.81 ? d:V2(0,1)
        let sign:Float=m.reversing ? -1:1
        var slope=asset.aerial ? clamp(grade*0.112,-0.131,0.091):grade*sign
        var grounded=p
        if !asset.aerial,m.travelsOnRoad,let frame=ContactFrame.calibrated[asset] {
          let contact=m.roadContact(frame,position:p,axis:dir,blend:blend)
          slope=contact.slope
          // Lane samples run above the markings for clear navigation. The
          // tyres, unlike routing samples, need to contact the wearing course.
          grounded.y=contact.height-(asset.group == .busFleet ? 0.072:0.087)
        }
        var pose=AutoInstance(asset,grounded,dir:dir,slope:slope,velocity:m.rate*sign,paint:tint,rgb:rgb,
               distance:m.guide?.access==nil && m.guide?.turns==nil ? m.distance+(blend-1)*m.rate*0.1:((m.driver?.wheelAngle ?? 0)*0.35+(blend-1)*m.rate*0.1*sign),time:clock,route:m.line,bend:m.bend(asset,blend:blend)+m.parkingRoll)
        if asset.group == .busFleet {
          pose.motion.z=PassengerInterior.bus(m.driver,line,city.plan,asset,blend:blend).packed()
        }
        if m.driver?.assignment == .fireEngine && (m.driver?.dwell ?? 0)>0 {pose.motion.w=1024}
        cars.emit(asset,pose,scale:pixels)
      }else{
        let q=data.vp*V4(p,1)
        guard q.w>0,abs(q.x)<q.w+40,abs(q.y)<q.w+40 else{continue}
        let tangent=m.route[m.cursor]-m.route[m.cursor-1]
        let grade=tangent.y/max(0.1,length(tangent.plane))
        let lod=q.w
        let id=kind*4+(lod<80 ? 0:lod<245 ? 1:lod<950 ? 2:3)
        guard (0..<ScenicBalloon.offset).contains(id) else{continue}
        byType[id].append(V4(p,d.x));byType[id].append(V4(d.y,Float(m.livery),grade,m.rate))
      }
    }
    city.drawBalloons(&byType,matrix:data.vp)
    launchPlume=city.drawLaunch(&byType,sites:launchSites,matrix:data.vp)
    if let venues=city.town.campuses {
      for c in venues {
        guard let air=c.flights else{continue}
        for flight in air.aircraft {
          if let pose=flight.airframe(at:traffic.simulationTime,phase:clock) {
            cars.emit(flight.type.model,pose,driving:false)
          }
        }
        let assigned=air.parkingPlan()
        occupiedStands.removeAll(keepingCapacity:true)
        readyCarriers.removeAll(keepingCapacity:true)
        carrierByID.removeAll(keepingCapacity:true)
        for carrier in air.carriers {
          if carrierByID[carrier.id]==nil {carrierByID[carrier.id]=carrier}
          if carrier.enabled {readyCarriers[carrier.id]=carrier.fleet}
        }
        for jet in air.aircraft {
          readyCarriers[jet.carrier,default:0]-=1
          occupiedStands.insert(jet.ground.stand)
        }
        for gate in air.stands {
          guard !occupiedStands.contains(gate.id),
                let id=assigned[gate.id],readyCarriers[id,default:0]>0,
                let line=carrierByID[id] else{continue}
          readyCarriers[line.id,default:0]-=1
          let model=line.type.model
          let p=lerp(gate.a,gate.b,0.5)
          var pose=AutoInstance(model,p+[0,0.048,0],dir:gate.axis,paint:.civicTransit,rgb:line.paint)
          pose.configure(line.type,gear:0,phase:0)
          cars.emit(model,pose,driving:false)
        }
      }
    }
    if let rail=city.town.metro {
      railManifest.refresh(city.town.calls ?? [],hour:city.town.hour,lines:roster)
      for line in lines {
        guard let route=line.route,let head=line.body.rollingStock else{continue}
        for train in line.positions(rail,clock:traffic.simulationTime) {
          let interior=railManifest.interior(train,line)
          head.consist(train.cars){car,offset,span,back in
            guard let (p,inside)=train.location(offset+span,on:route,in:rail),
                  let (q,tunnel)=train.location(offset-span,on:route,in:rail),
                  !inside || !tunnel else{return}
            let gear=RunningGear(p,q)
            let sign:Float=back ? -1:1
            let v=AutoInstance(car,gear.point,dir:gear.dir*sign,slope:gear.slope*sign,
                 velocity:train.speed*sign,paint:.civicTransit,rgb:line.paint,distance:train.progress*Float(train.direction)*sign,
                 interior:interior,flipped:back,carOffset:offset,longPlatform:train.longPlatform)
            cars.emit(car,v)
          }
        }
      }
    }
    if !pads.isEmpty {
      away.removeAll(keepingCapacity:true)
      for job in city.town.publicWorks?.operations ?? [] {
        if let k=job.landingPad {away.insert(job.provider*16+k)}
      }
      let lots=city.town.lots
      for pad in pads where !away.contains(pad.base*16+pad.bay) {
        let pixels=cars.visible(pad.position,radius:8)
        if pixels<=0 {continue}
        let lot:Lot
        if lots.indices.contains(pad.lotIndex),lots[pad.lotIndex].id==pad.base {lot=lots[pad.lotIndex]}
        else if let other=lots.first(where:{$0.id==pad.base}) {lot=other}
        else{continue}
        if lot.damaged || !lot.inService {continue}
        let use=pad.line.duty
        let list=city.town.models(use,at:lot)
        guard let model=pad.line.assigned(pad.bay,from:list,shift:city.town.hour/24) else{continue}
        let v=AutoInstance(model,pad.position,dir:pad.heading,paint:use.paint,rgb:use.paint.color)
        cars.emit(model,v,scale:pixels,driving:false)
      }
    }
    // Use the vehicle renderer so dispatch changes never rebuild city geometry
    // or occupy public parking. Each row faces its own shipping aisle.
    for bank in dispatch {
      let heading=perp(V2(bank.site.axis.x,bank.site.axis.y))
      for i in 0..<bank.parked(in:city.town.lots) {
        let at=bank.site.world(bank.layout.spot(i))
        let size=cars.visible(at,radius:4.2)
        if size<0.22 {continue}
        let dir=(i/bank.layout.columns).isMultiple(of:2) ? heading:-heading
        let car=AutoInstance(.cirrus,at,dir:dir,rgb:DispatchYard.color(i))
        cars.emit(.cirrus,car,scale:size,driving:false)
      }
    }
    for (id,p) in traffic.parked where p.hidden != true {
      let size=cars.visible(p.pose.xyz3,radius:4.2)
      if size<0.22 {continue}
      let asset=p.model ?? VehicleModel.owner(p.owner ?? id)
      if let bike=asset.roadMode {
        walkers.parked(p.pose.xyz3,V2(p.pose.w,p.attitude.x),p.attitude.z,id:p.owner ?? id,
                       mode:bike == .motorcycle ? .motorcycle:.electric,pixels:size)
        continue
      }
      let at=p.pose.xyz3-V3(0,id<0 ? 0.081:0.076,0)
      let v=AutoInstance(asset,at,dir:V2(p.pose.w,p.attitude.x),slope:p.attitude.z,rgb:Int(p.attitude.y),bend:p.attitude.w)
      cars.emit(asset,v,scale:size,driving:false)
    }
    if let posts=city.town.watch {walkers.roadsideCameras(posts,cars)}
    if let scheme=city.town.cycling {walkers.parkingAreas(scheme,cars)}
    arrivals.present(city,lines:roster,posts:platforms,in:walkers,cars:cars)
    try cars.stage(slot)
    try walkers.stage(slot,traffic.running,blend:blend,time:clock+blend*0.1)
    batches.removeAll(keepingCapacity:true)
    var offset=0
    for i in ranges.indices where !byType[i].isEmpty {
      let batch=byType[i]
      let size=min(batch.count*16,slot.vehicles.length-offset)
      guard size>=32 else{break}
      batch.withUnsafeBytes {src in slot.vehicles.contents().advanced(by:offset).copyMemory(from:src.baseAddress!,byteCount:size)}
      batches.append(CarBatch(number:i,first:offset,count:size/32))
      offset+=size
    }
  }
  func draw(_ encoder:DrawPass,_ pipeline:MTLRenderPipelineState,_ auto:MTLRenderPipelineState,_ person:MTLRenderPipelineState,
            _ slot:FrameSlot,_ data:inout FrameData){
    encoder.gpu.setRenderPipelineState(pipeline)
    encoder.uniform(data,0,.vertex)
    encoder.buffer(buffer,1)
    for batch in batches {
      let r=ranges[batch.number]
      encoder.buffer(slot.vehicles,2,offset:batch.first)
      encoder.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:r.lowerBound,vertexCount:r.count,instanceCount:batch.count)
    }
    cars.encode(encoder,auto,slot)
    walkers.encode(encoder,person,slot)
  }
}
