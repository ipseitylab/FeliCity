import Foundation
import simd

enum StripKind:String,Codable,Sendable,CaseIterable {
  case drive,bus,brtLane,brtPlatform,nonMotor,green,sidewalk,parking,railTrack,shoulder,pierReserve
  // Preserve the measured width, order and lane controls of old drawings.
  // A legacy pedal-only strip now participates in the same mixed facility.
  init(from decoder:Decoder)throws {
    let raw=try decoder.singleValueContainer().decode(String.self)
    guard let kind=Self(rawValue:raw=="bike" ? "nonMotor":raw) else{
      throw DecodingError.dataCorrupted(.init(codingPath:decoder.codingPath,debugDescription:"StripKind"))
    }
    self=kind
  }
  var cycleFacility:Bool{self == .nonMotor}
  var width:Float {
    switch self {
    case .drive:return 3.4
    case .bus:return 3.6
    case .brtLane:return 3.7
    case .brtPlatform:return 4.1
    case .pierReserve:return 4.6
    case .nonMotor:return 2.65
    case .green:return 2.4
    case .sidewalk:return 2.5
    case .parking:return 2.3
    case .railTrack:return 3.6
    case .shoulder:return 1.2
    }
  }
  var busway:Bool {self == .bus || self == .brtLane}
  var active:Bool {self == .drive || busway || cycleFacility || self == .railTrack}
  var minWidth:Float {
    switch self {
    case .drive,.bus,.railTrack:return 2.6
    case .brtLane:return 3.25
    case .brtPlatform:return 3.3
    case .pierReserve:return 3.6
    case .nonMotor:return 1.1
    default:return 0.5
    }
  }
  var icon:String {
    switch self {
    case .drive:return "car.fill"
    case .bus:return "bus.fill"
    case .brtLane:return "bus.doubledecker.fill"
    case .brtPlatform:return "rectangle.split.3x1.fill"
    case .pierReserve:return "square.split.2x1.fill"
    case .nonMotor:return "bicycle.circle.fill"
    case .green:return "leaf.fill"
    case .sidewalk:return "figure.walk"
    case .parking:return "parkingsign"
    case .railTrack:return "tram.fill"
    case .shoulder:return "road.lanes"
    }
  }
}
struct Strip:Codable,Sendable,Equatable {
  var kind:StripKind
  var width:Float
  var direction:Int
  var paint:Int?
  init(_ kind:StripKind,direction:Int=1,width:Float?=nil,paint:Int?=nil){
    self.paint=paint
    self.kind=kind;self.direction=direction;self.width=width ?? kind.width
  }
}
struct StripRange {
  let strip:Strip
  let left:Float,right:Float
  var center:Float {(left+right)*0.5}
}
extension Section {
  static let maxParts=24
  var custom:Bool {parts != nil}
  var layout:[StripRange] {
    var start = -(parts ?? []).reduce(Float(0)){$0+$1.width}*0.5
    return (parts ?? []).map {p in
      let range=StripRange(strip:p,left:start,right:start+p.width)
      start+=p.width
      return range
    }
  }
  var traveling:[StripRange] {layout.filter{$0.strip.kind.active}}
  var count:Int {custom ? traveling.count:lanes}
  func role(_ index:Int)->StripKind {custom ? traveling[index].strip.kind:(kind == .rail ? .railTrack:.drive)}
  var valid:Bool {
    guard (1...45).contains(corners ?? 6),pipes.valid,water?.valid != false else{return false}
    guard let parts else{return policiesValid}
    return parts.contains{$0.kind.active} && parts.count<=Self.maxParts && half<=48 && policiesValid && parts.allSatisfy{
      (0...0xffffff).contains($0.paint ?? 0) && ($0.direction==1 || $0.direction == -1) && $0.width >= $0.kind.minWidth && $0.width<=9
    }
  }
  mutating func customize() {
    if custom{return}
    var list=[Strip]()
    if walk {list.append(Strip(.sidewalk,width:2))}
    for i in 0..<lanes {
      if i==lanes/2 && divide>0 {list.append(Strip(.green,width:divide))}
      list.append(Strip(kind == .rail ? .railTrack:.drive,direction:sign(i),width:lane))
    }
    if walk {list.append(Strip(.sidewalk,width:2))}
    parts=list;walk=false;median=false;way = .both
  }
  mutating func append(_ kind:StripKind,after index:Int?) {
    customize()
    guard var p=parts,p.count<Self.maxParts else{return}
    let i=index.map{clamp($0+1,0,p.count)} ?? p.count
    let d=p.prefix(i).last(where:{$0.kind.active})?.direction ?? p.dropFirst(i).first(where:{$0.kind.active})?.direction ?? 1
    p.insert(Strip(kind,direction:d),at:i)
    if p.reduce(Float(0),{$0+$1.width})<=96 {
      if kind.active {
        var keys=Array(0..<count).map(Optional.some)
        keys.insert(nil,at:p.prefix(i).filter{$0.kind.active}.count)
        remap(keys)
      }
      parts=p
    }
  }
  mutating func remove(_ index:Int) {
    if let p=parts,p.indices.contains(index),p.count>1,(!p[index].kind.active || count>1) {
      if p[index].kind.active {
        var keys=Array(0..<count).map(Optional.some)
        keys.remove(at:p.prefix(index).filter{$0.kind.active}.count)
        remap(keys)
      }
      parts?.remove(at:index)
    }
  }
  mutating func reorder(_ index:Int,by delta:Int) {
    guard let p=parts,p.indices.contains(index),(-index..<p.count-index).contains(delta) else{return}
    moveStrip(index,before:index+delta+(delta>0 ? 1:0))
  }
}
