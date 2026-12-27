import AppKit
import MetalKit
import FelicityContracts
import simd

enum Soak {
  static func run()throws {
    let start=Date()
    print("FeliCity / Release / 730 days per scale. Resident cohort kernel and coupled city are separate loads.")
    for n in [100_000,1_000_000] {
      var census=Census(),p=[Resident]()
      p.reserveCapacity(n)
      for i in 0..<n {
        var r=census.newPerson(i/240+1)
        if (18...65).contains(r.years) {r[2]=Int32(i%1430+1)}
        p.append(r)
      }
      var peak=0,check:Int64=0,first:UInt64=0
      for day in 1...730 {
        let before=census.deaths
        for i in p.indices {
          if !census.age(&p[i],day:day,air:0.30,care:0.85,school:0.89,levy:9) {
            // Keep the target scale fixed by restocking the vacated household slot.
            p[i]=census.newPerson(i/240+1,baby:census.deaths%2==0)
          }
        }
        peak=max(peak,census.deaths-before)
        guard census.net==n,p.count==n else{throw Violation("population drift")}
        if day==1 {first=rss()}
        if day%365==0 {
          check=p.reduce(0){$0+$1.savings}
          print("Residents \(n) day \(day) births \(census.births) deaths \(census.deaths) max daily \(peak) sum of balances \(check) RSS day 1 / now \(first>>20) / \(rss()>>20) MiB")
        }
      }
      guard census.deaths>0,rss()<first+256*1024*1024 else{throw Violation("resident soak")}
    }
    var c=try City.alder()
    let streets=StreetGraph(c.plan,try Network(c.plan))
    var minPopulation=c.town.population,maxPopulation=c.town.population
    var volume=0
    for i in 1...(24*730) {
      try c.town.step(streets,land:c.land)
      c.reconcilePeople(streets,advance:true)
      if i%4==0 {c.traffic.schedule(&c.town,people:c.people,net:streets)}
      for _ in 0..<3 {c.traffic.advance(0.5,town:&c.town,net:streets)}
      let town=c.town
      guard town.exchange.stock(town.lots)==town.exchange.balance,c.census.net==town.population else{throw Violation("stock or population drift")}
      minPopulation=min(town.population,minPopulation);maxPopulation=max(town.population,maxPopulation)
      if i%720==0 {
        guard c.traffic.arrivals>volume else{throw Violation("traffic stopped")}
        volume=c.traffic.arrivals
      }
      if i%(24*365)==0 {
        print("Alder hourly systems day \(i/24) people \(minPopulation)...\(maxPopulation) delivered trips \(c.traffic.arrivals) goods \(town.exchange.produced) RSS \(rss()>>20) MiB")
      }
    }
    try c.town.validate()
    print(String(format:"Elapsed %.2f s. No OS pressure generated. Traffic dispatch sampled every fourth hour.",Date().timeIntervalSince(start)))
  }
  static func rss()->UInt64 {
    var info=mach_task_basic_info()
    var count=mach_msg_type_number_t(MemoryLayout.size(ofValue:info)/MemoryLayout<integer_t>.size)
    let status=withUnsafeMutablePointer(to:&info){p in
      p.withMemoryRebound(to:integer_t.self,capacity:Int(count)){task_info(mach_task_self_,task_flavor_t(MACH_TASK_BASIC_INFO),$0,&count)}
    }
    return status==KERN_SUCCESS ? info.resident_size:0
  }
}
extension City {
  static func metropolis()throws->City {
    var c=try City.alder()
    let origin=c.plan.nextID
    var s=Section.preset(.street);s.trees=true
    let grids:[(V2,V2,Int)]=[([-860,-467],[-538,-108],4),([-815,0],[-540,289],3),([-583,297],[-190,594],4),([-650,-665],[-190,-448],4)]
    for (a,b,k) in grids {try c.plan.make(.grid,[a,b],s,c.land,grid:k)}
    let net=try Network(c.plan,land:c.land),g=StreetGraph(c.plan,net)
    var counter=[Int:Int]()
    for road in c.plan.roads where road.id>=origin {
      let p=road.path
      for i in stride(from:4,to:p.count-4,by:3) {
        for side:Float in [-1,1] {
          let n=perp(unit((p[i+1]-p[i-1]).plane))
          let key=g.component[road.id,default:0],j=counter[key,default:0]
          let group:[Use]=[.power,.waterworks,.school,.clinic,.park,.telecom,.police,.heating,.garbage]
          let choices:[Use]=[.tower,.mixed,.office,.tower,.retail,.tech,.apartment,.finance,.affordable,.corporate,.station,.hotel,.tower,.department,.stadium,.park]
          let use=j<group.count ? group[j]:(j%25==0 ? .power:j%19==0 ? .waterworks:choices[j%choices.count])
          do {try c.town.zone(p[i].plane+n*side*16,as:use,in:j%4,net:net,streets:g,land:c.land,instant:true);counter[key,default:0]+=1}
          catch {continue}
        }
      }
    }
    c.town.networkUpkeep=c.plan.upkeep
    for _ in 0..<22 {try c.town.step(g,land:c.land)}
    c.reconcilePeople(g)
    c.traffic=Traffic();c.traffic.schedule(&c.town,people:c.people,net:g,seed:true);c.holdPassengers(since:0)
    c.rig.camera=Camera(focus:V3(-479,28,-136),yaw:0.44,pitch:0.52,range:822)
    return c
  }
}
final class Samples:@unchecked Sendable {
  private var ms=[Double]()
  private var errors=0
  private let lock=NSLock()
  func add(_ x:Double,ok:Bool){lock.withLock{ms.append(x);if !ok {errors+=1}}}
  func read()->([Double],Int){lock.withLock{(ms.sorted(),errors)}}
}
@MainActor
enum ProfileRun {
  static func run(_ d:MTLDevice,at folder:URL,trace:Bool)throws{
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    let win=NSWindow(contentRect:NSRect(x:0,y:0,width:1100,height:680),styleMask:[.titled],backing:.buffered,defer:false)
    let v=MTKView(frame:win.contentView!.bounds,device:d)
    v.framebufferOnly=false;v.isPaused=true;v.autoResizeDrawable=false
    win.contentView=v;win.title="FeliCity";win.center();win.orderFront(nil)
    (v.layer as? CAMetalLayer)?.displaySyncEnabled=false
    var c:City
    let built:BuiltWorld
    let large=CommandLine.arguments[1]=="--million-render"
    if large {
      let scenario=try CityGenerator.layout(blocks:42)
      c=scenario.city
      let geometry=try Geometry(c,net:scenario.network)
      built=BuiltWorld(network:scenario.network,geometry:geometry,streets:scenario.graph)
      let above=geometry.checkElevation()
      print("Terrain clearance, \(above.failed) / \(above.points) intrusions, worst \(above.worst) m at \(above.position)")
      c.town.environment.solarClock=false
      try c.advanceClock(built.streets)
    }else{
      c=try City.metropolis()
      built=try BuiltWorld(c)
    }
    let r=try Renderer(d)
    print("Device \(d.name) RAM \(ProcessInfo.processInfo.physicalMemory>>30) GiB, \(ProcessInfo.processInfo.operatingSystemVersionString)")
    print("Scene \(c.town.population) residents, \(c.town.lots.count) lots, \(c.traffic.running.count) mobile agents, \(built.geometry.verts.count/3) static triangles, \(built.geometry.forest.count) meshlets")
    print("MetalFX temporal, displaySyncEnabled=false, with traffic movement. Excludes SwiftUI, simulation hourly updates, captures and PNG encoding.")
    if !trace && !large {try WorldFile.write(c,to:folder.appendingPathComponent("Metropolis.fel"))}
    for w in (trace ? [1920]:[1920,3840,5120]) {
      let h=w*9/16
      v.releaseDrawables()
      v.autoResizeDrawable=false
      let output=CGSize(width:w,height:h)
      v.drawableSize=output
      (v.layer as? CAMetalLayer)?.drawableSize=output
      print("Requested \(w)x\(h), MTKView \(v.drawableSize), layer \((v.layer as? CAMetalLayer)?.drawableSize ?? .zero)")
      func present(_ url:URL?=nil)throws {
        let end=CACurrentMediaTime()+10
        while true {
          if try autoreleasepool(invoking:{try r.draw(v,city:c,geometry:built.geometry,revision:1,waterRevision:1,mode:.temporal,low:false,contours:false,sunAngle:0.82,capture:url)}) {break}
          if CACurrentMediaTime()>end {throw Violation("Drawable timeout")}
          Thread.sleep(forTimeInterval:0.00015)
        }
      }
      func drain()throws{
        for slot in r.slots {guard slot.ready.wait(timeout:.now()+5) == .success else{throw Violation("GPU stalled")};slot.ready.signal()}
      }
      for _ in 0..<12{try present()}
      try drain()
      guard let target=r.targets,target.outputW==w,target.outputH==h,target.reconstructing else{throw Violation("Output resolution mismatch \(r.targets?.outputW ?? -1) × \(r.targets?.outputH ?? -1)")}
      if trace {
        let manager=MTLCaptureManager.shared()
        guard manager.supportsDestination(.gpuTraceDocument) else{throw Violation("Capture unsupported")}
        let desc=MTLCaptureDescriptor();desc.captureObject=d;desc.destination = .gpuTraceDocument
        desc.outputURL=folder.appendingPathComponent("FeliCity-\(Int(Date().timeIntervalSince1970)).gputrace")
        try manager.startCapture(with:desc)
        try present();try drain();manager.stopCapture()
        print("Frame capture: \(desc.outputURL!.lastPathComponent)");break
      }
      try present(folder.appendingPathComponent("Metropolis-\(w).png"))
      try drain()
      let n=120,samples=Samples()
      r.stats=samples
      let start=CACurrentMediaTime()
      for _ in 0..<n {
        c.rig.camera.yaw+=0.0006
        c.tickTraffic(1.0/60,built.streets)
        c.tick+=1
        try present()
      }
      try drain()
      let dt=CACurrentMediaTime()-start
      r.stats=nil
      let (values,errors)=samples.read()
      guard values.count==n,errors==0 else{throw Violation("incomplete GPU samples \(values.count) errors \(errors)")}
      print(String(format:"%d × %d from %d × %d | %d frames | %.2f FPS | GPU p50 %.2f ms p95 %.2f ms | %llu MiB peak Metal allocation | %d draws",w,h,target.width,target.height,n,Double(n)/dt,values[n/2],values[n*95/100],r.high>>20,r.visible))
    }
    win.orderOut(nil)
  }
}
