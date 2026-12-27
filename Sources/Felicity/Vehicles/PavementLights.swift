import Metal
import simd
import FelicityContracts

/// One spatial cluster table per in-flight frame. Position, body, wheel
/// stations and lights are derived from the same pose as the draw. The
/// fragment shader looks up just the current cell on a pavement receiver.
struct ContactFrame:Sendable {
    let halfWidth,track,back,front:Float
    init(_ x:Float,_ t:Float,_ a:Float,_ b:Float) {
        halfWidth=x;track=t;back=a;front=b
    }
    static let calibrated=Dictionary(uniqueKeysWithValues:VehicleModel.allCases.map{($0,geometry($0))})
    private static func geometry(_ model:VehicleModel)->Self {
        if model.taxi || model == .patrolSUV {
            let car=CoachProfile(model)
            return Self(car.half,car.track*0.5,car.axles[0],car.axles[1])
        }
        let h=model.long*0.5
        if model.isRail {return Self(1.469,0.794,2.719-h,h-2.719)}
        switch model {
        case .deliveryBot:return Self(0.596,0.51,-0.773,0.758)
        case .courierMoto,.courierScooter:return Self(0.317,0,-0.708,0.71)
        case .city12:return Self(1.265,1.145,-3.33,3.21)
        case .shuttle8:return Self(1.196,1.145,-2.451,1.514)
        case .link16,.rapidBus:return Self(1.265,1.145,-5.01,5.02)
        case .fireTender,.ladderTruck,.rescueRig,.boxTruck,.voltTruck,.tractorTrailer:return Self(1.22,1.17,1.677-h,h-1.361)
        case .airLift,.rescueRotor:return Self(0.924,0.77,-1.39,1.816)
        case .cargoQuad,.patrolQuad:return Self(0.341,0.173,-0.185,0.185)
        default:
            let x:Float = model == .compactVan ? 0.892:model == .stepVan || model == .ambulance ? 1.062:0.993
            return Self(x,x-0.05,0.911-h,h-0.951)
        }
    }
}

struct PavementEmitter:Sendable {
    var center,axis,wheels:V4
    var length:Float {axis.w*2}
    var lamps:Int {Int(wheels.w)}
    var heading:V2 {V2(axis.x,axis.y)}
    func height(at plane:V2)->Float {
        center.y+dot(plane-center.xyz3.plane,heading)*axis.z
    }
}

final class PavementLights {
    typealias Cell=SIMD16<UInt16>
    static let side=64,cellSize:Float=11,capacity=2048
    static let cells=side*side
    static let offset=16+cells*MemoryLayout<Cell>.stride
    static let bytes=offset+capacity*MemoryLayout<PavementEmitter>.stride
    let buffer:MTLBuffer
    private let tile:UnsafeMutablePointer<Cell>
    private let emit:UnsafeMutablePointer<PavementEmitter>
    private let uniform:UnsafeMutablePointer<V4>
    private(set) var count=0
    private(set) var start=V2.zero
    private var night=false
    private var focus=V2.zero
    private var active=false
    init(_ device:MTLDevice)throws {
        guard let b=device.makeBuffer(length:Self.bytes,options:.storageModeShared) else{throw Violation("capacity")}
        buffer=b
        b.label="Contact patches and headlamps"
        let raw=b.contents()
        uniform=raw.bindMemory(to:V4.self,capacity:1)
        tile=raw.advanced(by:16).bindMemory(to:Cell.self,capacity:Self.cells)
        emit=raw.advanced(by:Self.offset).bindMemory(to:PavementEmitter.self,capacity:Self.capacity)
        uniform.pointee = .zero
    }

    func begin(focus:V3,daylight:Float) {
        if count>0 || !active {memset(tile,0,Self.offset-16)}
        count=0
        self.focus=focus.plane
        start=(floor(focus.plane/Self.cellSize)-Float(Self.side/2))*Self.cellSize
        night=daylight<0.995
        uniform.pointee=V4(start.x,start.y,1/Self.cellSize,0)
        active=true
    }
    func frame(_ i:Int)->PavementEmitter {precondition((0..<count).contains(i));return emit[i]}
    func occupants(_ plane:V2)->Cell {
        let c=floor((plane-start)/Self.cellSize)
        if any(c .< 0) || any(c .>= Float(Self.side)) {return .zero}
        return tile[Int(c.x)+Int(c.y)*Self.side]
    }
    func project(_ model:VehicleModel,_ pose:AutoInstance,driving:Bool) {
        let o=pose.origin.xyz3
        guard active,count<Self.capacity,length_squared(o.plane-focus)<335*335,
              let frame=ContactFrame.calibrated[model] else{return}
        let h=model.long*0.5
        let d=V2(pose.origin.w,pose.hue.x)
        let grade=clamp(pose.hue.z,-0.245,0.245)
        let k=1/sqrt(1+grade*grade)
        var lamps=0
        if driving && night && !model.aerial {
            let role=Int(pose.motion.x)
            if model.isRail {
                switch model {
                case .cargoWagon,.railCoach,.urbanCoach,.regionalCoach:lamps=0
                default:lamps=pose.hue.w.sign == .minus ? 2:1
                }
            }else{
                lamps=3
                if (2...4).contains(role) {lamps |= 1<<role}
            }
        }
        func piece(_ mid:V3,_ span:Float,_ axis:V2,_ back:Float,_ front:Float,_ light:Int) {
            let entry=PavementEmitter(center:V4(mid,frame.halfWidth),axis:V4(axis.x,axis.y,grade,span*k),
                                      wheels:V4(back*k,front*k,frame.track,Float(light)))
            self.add(entry)
        }
        if model.articulatedBus || model == .tractorTrailer {
            let bus=model.articulatedBus
            let pivot:Float=bus ? -1.14:3.421
            let angle=(pose.motion.x-floor(pose.motion.x))*2-1
            let rear=d*cos(angle)+perp(d)*sin(angle)
            let mid=(h+pivot)*0.5,back=(pivot-h)*0.5
            let frontAxle:Float=bus ? 2.21:3.083
            let rearAxle:Float=bus ? frame.back:frame.back+2.27
            piece(o+xyz(d,grade)*mid*k,-back,d,frontAxle-mid,frame.front-mid,lamps&1)
            let kingpin=o+xyz(d,grade)*pivot*k
            piece(kingpin-xyz(rear,grade)*mid*k,mid,rear,frame.back-back,rearAxle-back,lamps&2)
        }else{
            piece(o,h,d,frame.back,frame.front,lamps)
        }
    }

    /// Both soles fit in one cell entry. Use their skinned joint transforms
    /// for contact so swinging a foot lightens the patch directly beneath it.
    func steps(_ pose:WalkPose,_ joints:UnsafeMutableBufferPointer<V4>) {
        guard active,count<Self.capacity,distance_squared(focus,pose.point.plane)<58*58 else{return}
        func sole(_ leg:Int,_ side:Float)->V3 {
            let offset=leg*3
            let x=joints[offset],y=joints[offset+1],z=joints[offset+2]
            let foot=WalkPose.ankle(side)+V3(0,-0.077,0.057)
            return x.xyz3*foot.x+y.xyz3*foot.y+z.xyz3*foot.z+V3(x.w,y.w,z.w)
        }
        let a=sole(5,-1),b=sole(11,1)
        add(PavementEmitter(center:V4(a,0.17*pose.scale),
                            axis:V4(pose.aim.x,pose.aim.y,pose.scale,0.54),
                            wheels:V4(b,32)))
    }

    private func add(_ item:PavementEmitter) {
        guard count<Self.capacity else{return}
        let d=item.heading
        let head:Float=item.lamps&1==1 ? 21:0
        let rear:Float=item.lamps&2==2 ? 4:0
        let side:Float=item.lamps&28 != 0 ? 6:head>0 ? 5.8:item.center.w+1.15
        let centre=item.center.xyz3.plane+d*((head-rear)*0.5)
        let extent=abs(d)*(item.axis.w+0.97+(head+rear)*0.5)+abs(perp(d))*side
        let lo=floor((centre-extent-start)/Self.cellSize),hi=floor((centre+extent-start)/Self.cellSize)
        let x0=max(0,Int(lo.x)),x1=min(Self.side-1,Int(hi.x))
        let y0=max(0,Int(lo.y)),y1=min(Self.side-1,Int(hi.y))
        guard x0<=x1,y0<=y1 else{return}
        if count==0 {uniform.pointee.w=1}
        // Give physical contacts priority over distant light cones.
        for y in y0...y1 {
            for x in x0...x1 {
                let key=y*Self.side+x
                let n=Int(tile[key][0])
                if n>=15 {
                    let midpoint=start+(V2(Float(x),Float(y))+0.5)*Self.cellSize
                    func cost(_ e:PavementEmitter)->Float {
                        let v=midpoint-e.center.xyz3.plane
                        let t=clamp(dot(v,e.heading),-e.axis.w,e.axis.w)
                        return length_squared(v-e.heading*t)+(e.lamps==32 ? 9:0)
                    }
                    var worst=cost(item),replace=0
                    for j in 1...n {
                        let radius=cost(emit[Int(tile[key][j])])
                        if radius>worst {worst=radius;replace=j}
                    }
                    if replace>0 {tile[key][replace]=UInt16(count)}
                    continue
                }
                tile[key][0]=UInt16(n+1)
                tile[key][n+1]=UInt16(count)
            }
        }
        emit[count]=item
        count+=1
    }
}
