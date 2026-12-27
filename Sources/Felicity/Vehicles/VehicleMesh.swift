import simd
import Foundation

/// Automotive finishes are separate from the city palette. Door gaps, lights,
/// mirrors, glazing and tyres retain their own normals and coating response.
enum AutoFinish {
    static let paint = -1, glass = -2, chrome = -3, tyre = -4, alloy = -5, trim = -6
    static let tail = -7, led = -8, amber = -9, lens = -10, seam = -11, beacon = -12
    static let band = -13, secondary = -14, emblem = -15, route = -16, grille = -17
    static let carbon = -18, roofGlass = -19, reflector = -20
    static let optic = -21, leather = -22, satin = -23, blackGlass = -24, tread = -25, brakeDisc = -26
    static let windscreen = -27, quarterWindow = -28, rearWindow = -29
    static let lettering = -30, plate = -31, serviceCode = -32, crest = -33, textile = -34
    static let ceramic = -35, transitLine = -36, passengerGlass = -37
    static let vestibule = -38, doorGlass = -39, aircraftWindow = -40
}
struct CoachVertex:Sendable,Hashable {
    var point:V4,normal:V4
}
struct CoachMesh:Sendable {
    let model:VehicleModel,lod:Int
    var vertices=[CoachVertex]()
    /// 0 stationary, 1 main rotor, 2..9 electric rotors, negative for
    /// livery-specific roof hardware, and 100+ for rolling wheel assemblies.
    var joint:Float=0
    var detail:Bool {lod==0}
    var middle:Bool {lod<=1}
    var medium:Bool {lod<3}
    init(_ model:VehicleModel,lod:Int=0) {
        self.model=model;self.lod=lod
        vertices.reserveCapacity([13440,4230,1314,294][lod])
        switch model.group {
        case .motorCars,.urbanCabs:passengerBody()
        case .busFleet:bus()
        case .railFleet:train()
        case .lightVans,.largeTrucks:commercial()
        case .rescueFleet:
            if model == .patrolSUV {passengerBody()}else{commercial()}
        case .aerialFleet:
            if let type=model.airliner,type.designed {wideBody(TransportShape(type))}
            else if model.fixedWing {jetliner()}else{airframe()}
            if model == .suppressionLift || model == .attackRotor || model == .waterDrone {waterTank()}
        case .deliveryFleet:lastMile()
        }
    }
    mutating func vertex(_ p:V3,_ n:V3,_ m:Int) {
        vertices.append(CoachVertex(point:V4(p,Float(m)),normal:V4(n,joint)))
    }
    mutating func tri(_ a:V3,_ b:V3,_ c:V3,_ m:Int) {
        let nn=cross(b-a,c-a),len=length(nn)
        if len<1e-9 {return}
        let n=nn/len
        vertex(a,n,m);vertex(b,n,m);vertex(c,n,m)
    }
    mutating func quad(_ a:V3,_ b:V3,_ c:V3,_ d:V3,_ m:Int){
        tri(a,b,c,m);tri(a,c,d,m)
    }
    mutating func box(_ c:V3,_ size:V3,_ color:Int,roof:Int?=nil,base:Bool=false) {
        let low=c-size/2,high=c+size/2
        let a=low,b=V3(high.x,low.y,low.z),d=V3(low.x,low.y,high.z),e=V3(high.x,low.y,high.z)
        let h=V3(0,size.y,0)
        quad(a,b,b+h,a+h,color);quad(b,e,e+h,b+h,color)
        quad(e,d,d+h,e+h,color);quad(d,a,a+h,d+h,color)
        quad(a+h,d+h,e+h,b+h,roof ?? color)
        if base {quad(d,e,b,a,AutoFinish.trim)}
    }
    /// Use derivatives in the local patch domain. This avoids hard edges
    /// between the polynomial stations of a stamped door or curved canopy.
    mutating func skin(_ u:Int,_ v:Int,_ m:Int,range:ClosedRange<Float> = 0...1,_ f:(Float,Float)->V3) {
        let row=u+1
        var data=[CoachVertex]()
        data.reserveCapacity(row*(v+1))
        for j in 0...v {for i in 0...u {
            let s=Float(i)/Float(u),t=Float(j)/Float(v)
            let p=f(s,t)
            let ds=f(min(1,s+0.001),t)-f(max(0,s-0.001),t)
            let dt=f(s,min(1,t+0.001))-f(s,max(0,t-0.001))
            let a=cross(ds,dt)
            let n=length_squared(a)<1e-19 ? V3(0,1,0):normalize(a)
            var mat=m
            // Automotive glazing uses a 2-bit panel code and two ten-bit
            // coordinates in the existing integral material word.
            if m<=AutoFinish.windscreen && m>=AutoFinish.rearWindow {
                let lens=Int((mixF(range.lowerBound,range.upperBound,s)*1023).rounded())
                let tint=Int((t*1023).rounded())
                mat = -(0x800000 | ((-m-27)<<20) | (clamp(lens,0,1023)<<10) | tint)
            }
            if m<=AutoFinish.lettering && m>=AutoFinish.crest {
                let x=Int((s*1023).rounded()),y=Int((t*1023).rounded())
                mat = -(0x400000 | ((-m-30)<<20) | (x<<10) | y)
            }
            data.append(CoachVertex(point:V4(p,Float(mat)),normal:V4(n,joint)))
        }}
        for j in 0..<v {for i in 0..<u {
            let a=j*row+i,b=a+row
            vertices.append(data[a]);vertices.append(data[b]);vertices.append(data[a+1])
            vertices.append(data[b]);vertices.append(data[b+1]);vertices.append(data[a+1])
        }}
    }
    mutating func tube(_ a:V3,_ b:V3,_ r:Float,_ material:Int,other:Float?=nil,sides:Int=7,cap:Bool=false) {
        if distance_squared(a,b)<0.00000001 {return}
        let axis=normalize(b-a)
        let n=normalize(cross(axis,abs(axis.y)<0.92 ? V3(0,1,0):V3(0,0,1)))
        let up=cross(axis,n)
        var last=n
        for i in 1...sides {
            let u=Float(i)*2*Float.pi/Float(sides)
            let next=cos(u)*n+sin(u)*up
            let rr=other ?? r
            let p=a+r*last,q=a+r*next,s=b+rr*next,t=b+rr*last
            vertex(p,last,material);vertex(q,next,material);vertex(s,next,material)
            vertex(p,last,material);vertex(s,next,material);vertex(t,last,material)
            if cap {tri(b,s,t,material);tri(a,p,q,material)}
            last=next
        }
    }
    mutating func edge(_ path:[V3],_ width:Float,_ color:Int,sides:Int=4){
        if path.count<2 {return}
        for i in 1..<path.count {tube(path[i-1],path[i],width,color,sides:sides)}
    }
    mutating func bead(_ center:V3,_ size:V3,_ mat:Int,steps:Int=12) {
        skin(steps,max(3,steps/2),mat){u,v in
            let a=u*2*Float.pi,b=Float.pi*(v-0.5)
            let f=V3(cos(a)*cos(b),sin(b),sin(a)*cos(b))
            return center+size*f
        }
    }
    /// A revolved stepped tyre with a separate rim, brake disc, calliper,
    /// machined split spokes, hub fasteners and sidewall shoulder.
    mutating func wheels(track:Float,axles:[Float],radius:Float,tire:Float,spokes:Int=6,axleY:Float?=nil) {
        let n=[32,16,9,6][lod],y=axleY ?? radius
        let r=radius
        for z in axles {for side:Float in [-1,1] {
            let old=joint
            joint=Float(100+Int(((z+32)*1024).rounded())*256+Int((r*256).rounded()))
            let o=V3(track*0.5*side,y,z)
            let axis=V3(side,0,0)
            func point(_ a:Float,_ f:Float,_ width:Float)->V3{
                o+V3(side*width,sin(a)*r*f,cos(a)*r*f)
            }
            func shoulder(_ f:Float,_ x:Float,_ g:Float,_ z:Float,_ color:Int) {
                for i in 0..<n {
                    let a=Float(i)*2*Float.pi/Float(n),b=Float(i+1)*2*Float.pi/Float(n)
                    quad(point(a,f,x),point(b,f,x),point(b,g,z),point(a,g,z),color)
                }
            }
            let edge=tire*0.5
            if detail {
                if track>0 || side>0 {shoulder(0.94,-edge,1,-edge*0.67,AutoFinish.tyre)}
                if track>0 || side>0 {shoulder(1,-edge*0.67,1,edge*0.66,AutoFinish.tread)}
                shoulder(1,edge*0.66,0.94,edge*0.96,AutoFinish.tyre)
                shoulder(0.94,edge*0.96,0.86,edge,AutoFinish.tyre)
                shoulder(0.86,edge,0.72,edge*0.98,AutoFinish.tyre)
            }else{
                shoulder(1,-edge,1,edge,AutoFinish.tyre)
                shoulder(1,edge,0.72,edge,AutoFinish.tyre)
            }
            if medium {shoulder(0.72,edge,0.655,edge*0.97,AutoFinish.alloy)}
            let depth=edge*0.57
            if middle {
                shoulder(0.655,edge*0.97,0.64,depth,AutoFinish.trim)
                shoulder(0.64,depth,0.56,depth,AutoFinish.trim)
                shoulder(0.56,depth,0,depth,AutoFinish.brakeDisc)
                if detail {
                    let rolling=joint;joint=0
                    box(o+axis*(edge*0.656)+V3(0,0,r*0.41),[tire*0.11,r*0.49,r*0.202],0x934132)
                    joint=rolling
                }
            }else if medium {shoulder(0.66,edge,0,edge,0x454b51)}
            else{shoulder(0.72,edge,0,edge,0x757d81)}
            if medium {
                for j in 0..<spokes {
                    let a=Float(j)*Float.pi*2/Float(spokes)
                    let width:Float=detail ? 0.113:0.128
                    let h=edge*1.012
                    let begin=point(a-0.263,0.164,h*1.123),end=point(a+0.169,0.16,h*1.123)
                    let b=point(a-width,0.69,h),c=point(a+width,0.69,h)
                    if detail {
                        let ridge=point(a,0.543,h*1.217)
                        tri(begin,b,ridge,AutoFinish.alloy);tri(b,c,ridge,AutoFinish.chrome)
                        tri(c,end,ridge,AutoFinish.alloy);tri(end,begin,ridge,AutoFinish.alloy)
                        quad(begin,b,b-axis*0.031,begin-axis*0.037,AutoFinish.trim)
                        quad(c,end,end-axis*0.037,c-axis*0.031,AutoFinish.trim)
                    }else{quad(begin,b,c,end,AutoFinish.alloy)}
                    if detail {
                        quad(point(a+0.045,0.27,h),point(a+0.18,0.69,h),point(a+0.29,0.69,h),point(a+0.16,0.25,h),AutoFinish.chrome)
                        let u=point(a,0.133,h*1.16)
                        tube(u,u+axis*0.014,0.009,AutoFinish.trim,sides:5,cap:true)
                    }
                }
                tube(o+axis*(edge*0.63),o+axis*(edge*1.155),r*0.184,AutoFinish.alloy,sides:middle ? 12:6,cap:true)
                if detail {tube(o+axis*(edge*1.155),o+axis*(edge*1.224),r*0.093,AutoFinish.trim,sides:12,cap:true)}
            }
            joint=old
        }}
    }

}
extension CoachMesh {
    mutating func wheelSkirt(_ x:Float,_ z:Float,_ radius:Float){
        let sign:Float=x>0 ? 1:-1
        let segments=detail ? 22:12
        let edge=radius+0.045
        for i in 0..<segments {
            func point(_ j:Int,_ r:Float,_ shift:Float)->V3 {
                let a=mixF(-0.349,Float.pi+0.349,Float(j)/Float(segments))
                return V3(x+shift*sign,radius+r*sin(a),z+cos(a)*r)
            }
            quad(point(i,edge-0.063,0.018),point(i+1,edge-0.063,0.018),point(i+1,edge,0.054),point(i,edge,0.054),AutoFinish.trim)
            if detail {quad(point(i,edge,0.054),point(i+1,edge,0.054),point(i+1,edge+0.023,0.009),point(i,edge+0.023,0.009),AutoFinish.paint)}
        }
    }
}
