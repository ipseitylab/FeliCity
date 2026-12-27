import Foundation
import FelicityContracts
import simd

enum Detail:String,Codable,CaseIterable,Sendable {case tree,stone,lamp,customModel}
struct ObjectSite:Codable,Sendable,Equatable {
  var kind:Detail,point:V2
  var height:Float=0,yaw:Float=0,size:Float=1
  var color=0xb7b0a2,mesh=0
  var planting:Cultivation?
  var flipped:Bool?
  var valid:Bool{(planting == nil || (kind == .tree && planting?.valid == true)) && abs(point.x)<WorldScale.half && abs(point.y)<WorldScale.half && abs(height)<=120 && yaw.isFinite && (0.05...60).contains(size) && (0...0xffffff).contains(color)}
}
struct Drawing:Codable,Sendable {
  struct Operation:Codable,Sendable {
    var kind:Detail,x:Float,z:Float,size:Float
    var height:Float?,yaw:Float?,color:Int?
    var planting:Cultivation?
    var model:Int?
    var flipped:Bool?
  }
  var version:Int,id:String,operations:[Operation]
  var localizedNames:[String:String]?
  var models=[EmbeddedModel]()
  enum CodingKeys:String,CodingKey {case version,id,operations,localizedNames}
  func displayName(_ locale:String)->String {
    localizedNames.flatMap{LanguagePack.localizedName($0,locale:locale)} ?? id
  }
  static func legacy(_ bytes:Data)throws->Drawing{
    guard bytes.count<=smallLimit else{throw Violation("capacity")}
    struct Header:Decodable {let version:Int}
    if try JSONDecoder().decode(Header.self,from:bytes).version==3 {
      return try JSONDecoder().decode(BlueprintProgram.self,from:bytes).evaluate()
    }
    let drawing=try JSONDecoder().decode(Drawing.self,from:bytes)
    guard (1...2).contains(drawing.version) else{throw Violation("badFile")}
    try drawing.validateStatic()
    return drawing
  }
  static func capture(_ sites:[ObjectSite],at pivot:V2,day:Int,id:String,
                      art:[Data]=[],names:[String]=[])throws->Drawing {
    guard (1...128).contains(sites.count) else{throw Violation("detailLimit")}
    var models=[EmbeddedModel](),slots=[Int:Int]()
    let operations=try sites.map{s in
      let q=s.point-pivot
      if s.kind == .customModel,slots[s.mesh]==nil {
        guard art.indices.contains(s.mesh),names.indices.contains(s.mesh) else{throw Violation("badFile")}
        let data=art[s.mesh]
        if let known=models.firstIndex(where:{$0.data==data}) {slots[s.mesh]=known}
        else {
          guard models.count<Scenery.modelLimit else{throw Violation("capacity")}
          slots[s.mesh]=models.count
          models.append(.init(name:names[s.mesh],data:data))
        }
      }
      return Operation(kind:s.kind,x:q.x,z:q.y,size:s.size,height:s.height,
                       yaw:s.yaw.remainder(dividingBy:2*Float.pi),color:s.color,planting:s.planting?.rebased(to:day),
                       model:s.kind == .customModel ? slots[s.mesh]:nil,flipped:s.kind == .customModel ? s.flipped:nil)
    }
    guard operations.allSatisfy({abs($0.x)<=512 && abs($0.z)<=512}) else{throw Violation("detailLimit")}
    let value=Drawing(version:models.isEmpty ? 2:4,id:id,operations:operations,models:models)
    try value.validateStatic()
    return value
  }
  func run(at p:V2,angle:Float,day:Int=0,mirror:Bool=false)->[ObjectSite] {
    let dir=V2(cos(angle),sin(angle))
    return operations.map{op in
      let x=mirror ? -op.x:op.x
      let heading=op.yaw ?? 0
      var tree=op.planting;tree?.day=day
      return ObjectSite(kind:op.kind,point:p+dir*x+perp(dir)*op.z,height:op.height ?? 0,
                        yaw:angle+(mirror ? Float.pi-heading:heading),size:op.size,
                        color:op.color ?? 0xb7b0a2,mesh:op.model ?? 0,planting:tree,
                        flipped:mirror && op.kind == .customModel ? !(op.flipped ?? false):op.flipped)
    }
  }
}
struct Scenery:Codable,Sendable,Equatable {
  static let siteLimit=4096,modelLimit=24
  var sites=[ObjectSite]()
  var names=[String]()
  var goal=0
  var deadline=0
  var outcome=0
  var challenge:ScenarioProgress?
  mutating func evaluate(_ town:Town){
    if goal==0 || outcome != 0 {return}
    if challenge != nil {outcome=challenge!.check(town,goal:goal,deadline:deadline);return}
    if town.population>=goal {outcome=1}
    else if town.day>=deadline {outcome = -1}
  }
  func validate(_ raw:[Data])throws{
    guard challenge?.valid != false,(-1...1).contains(outcome),names.count==raw.count,raw.count<=Self.modelLimit,sites.count<=Self.siteLimit,
      raw.allSatisfy({$0.count%36==0 && !$0.isEmpty && $0.count<=36*18000}),
      sites.allSatisfy({$0.valid && ($0.kind != .customModel || names.indices.contains($0.mesh))}),
      (0...2_000_000).contains(goal),(0...1_000_000).contains(deadline) else{throw Violation("badFile")}
    for data in raw {
      try data.withUnsafeBytes{bytes in
        for i in stride(from:0,to:bytes.count,by:4) {
          guard abs(bytes.loadUnaligned(fromByteOffset:i,as:Float.self))<501 else{throw Violation("badFile")}
        }
      }
    }
  }
}
enum AssetAdapter {
  private static let converter=DispatchSemaphore(value:1)
  static func read(_ url:URL,limit:Int)throws->Data {
    try FileSnapshot.read(url,limit:limit)
  }
  static func reload(_ source:URL)async throws->(asset:CommunityModel,stamp:FileStamp) {
    let work=Task.detached(priority:.utility){
      let stamp=FileStamp(source)
      let asset=try bake(source)
      try Task.checkCancellation()
      guard stamp==FileStamp(source) else{throw Violation("fileChanged")}
      return (asset,stamp)
    }
    return try await withTaskCancellationHandler(operation:{try await work.value},onCancel:{work.cancel()})
  }
  static func ingest(_ source:URL)throws->Data {try bake(source).levels[0]}
  static func bake(_ source:URL)throws->CommunityModel {
    try Task.checkCancellation()
    guard source.isFileURL else {throw Violation("badFile")}
    if source.pathExtension.lowercased()=="json" {
      return try CommunityModel.unpack(read(source,limit:3<<20))
    }
    let input=FileStamp(source)
    guard ["gltf","glb","usdz","usd","usda","usdc"].contains(source.pathExtension.lowercased()),
      input.isReadableSource(limit:(64<<20)-1),
      let script=Bundle.module.url(forResource:"Convert",withExtension:"pyc",subdirectory:"Resources")
        ?? Bundle.module.url(forResource:"Convert",withExtension:"py",subdirectory:"Resources") else{throw Violation("badFile")}
    #if FELICITY_PLAYER
    try PlayerIntegrity.verify()
    #endif
    let app=URL(fileURLWithPath:"/Applications/Blender.app/Contents/MacOS/Blender")
    guard FileManager.default.isExecutableFile(atPath:app.path) else{throw Violation("needBlender")}
    let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    defer{try? FileManager.default.removeItem(at:temp)}
    let output=temp.appendingPathComponent("vertices")
    guard converter.wait(timeout:.now()) == .success else{throw Violation("busy")}
    defer{converter.signal()}
    try Task.checkCancellation()
    let convert=Process()
    convert.executableURL=app
    convert.currentDirectoryURL=temp
    let options=["--background","--factory-startup","--offline-mode","--disable-autoexec","-t","4","--python-exit-code","1"]
    // Blender's -P reads text. Pass the signed bytecode path as a separate
    // argument and restore the adapter's normal input/output argument list.
    let invocation=script.pathExtension=="pyc"
      ? ["--python-expr","import runpy,sys;runpy.run_path(sys.argv.pop(sys.argv.index('--')+1),run_name='__main__')","--",script.path]
      : ["-P",script.path,"--"]
    convert.arguments=options+invocation+[source.path,output.path]
    convert.standardOutput=FileHandle.nullDevice
    try convert.run()
    let deadline=ContinuousClock.now.advanced(by:.seconds(75))
    while convert.isRunning {
      if Task.isCancelled || ContinuousClock.now>=deadline {
        convert.terminate()
        for _ in 0..<25 where convert.isRunning {Thread.sleep(forTimeInterval:0.04)}
        if convert.isRunning {kill(convert.processIdentifier,SIGKILL)}
        convert.waitUntilExit()
        try Task.checkCancellation()
        throw Violation("modelTimeout")
      }
      Thread.sleep(forTimeInterval:0.04)
    }
    try Task.checkCancellation()
    guard FileStamp(source)==input else{throw Violation("fileChanged")}
    guard convert.terminationReason == .exit,convert.terminationStatus==0 else{throw Violation("badFile")}
    let data=try read(output,limit:18000*36)
    let kind=source.pathExtension.lowercased()
    let type=(kind=="usda" || kind=="usdc") ? "usd":kind
    guard let format=Descriptor.Source.Format(rawValue:type) else{throw Violation("badFile")}
    return try CommunityModel(data,format:format)
  }
}
extension Geometry {
  mutating func dress(_ c:City) {
    let objects=CommunityModel.renderMeshes(c.art,for:c.decor.sites)
    for item in c.decor.sites {
      if clipped {return}
      let p=item.point,h=Land.sample(floor,p)+item.height
      switch item.kind {
      case .tree,.stone:forest.append(V4(xyz(p,h),item.size*(item.kind == .tree ? 1:-1)))
      case .lamp:
        lamps.append(xyz(p,h+item.size))
        post(p,h,h+item.size,0.105,item.color);post(p,h+item.size,h+item.size+0.3,0.44,0xffeeb8)
      case .customModel:
        guard objects.indices.contains(item.mesh),objects[item.mesh].count.isMultiple(of:36) else{continue}
        let object=objects[item.mesh],dir=V2(cos(item.yaw),sin(item.yaw))
        object.withUnsafeBytes{b in
          func v(_ j:Int)->V3 {
            let a=b.loadUnaligned(fromByteOffset:j,as:Float.self)
            let y=b.loadUnaligned(fromByteOffset:j+4,as:Float.self)
            let z=b.loadUnaligned(fromByteOffset:j+8,as:Float.self)
            return xyz(p+(dir*a+perp(dir)*(item.flipped==true ? -z:z))*item.size,h+y*item.size)
          }
          for j in stride(from:0,to:b.count,by:36) {
            if clipped {return}
            if item.flipped==true {tri(v(j),v(j+24),v(j+12),item.color)}
            else{tri(v(j),v(j+12),v(j+24),item.color)}
          }
        }
      }
    }
  }
}
