import Foundation
import simd

/// Keep the current physical surface when several roads share the same
/// screen location. Query local cells only, including wide pavements.
struct EyeLevel:Sendable {
    static let height:Float=1.72
    let net:Network
    let floor:GroundSurface
    let parcels:ParcelIndex
    let plots:[Lot]
    init(net:Network,floor:GroundSurface,parcels:ParcelIndex=ParcelIndex(),plots:[Lot]=[]) {
        self.net=net;self.floor=floor;self.parcels=parcels;self.plots=plots
    }
    private func edges(_ p:V2,_ run:(Network.Segment,V3,V2)->Void) {
        let key=Network.key(p)
        for z in -2...2 {for x in -2...2 {
            guard let list=net.cells[key+x+z*2048] else{continue}
            for segment in list where !segment.rail {
                let v=segment.b-segment.a,d=v.plane
                let fraction=clamp(dot(p-segment.a.plane,d)/max(0.000001,length_squared(d)),0,1)
                run(segment,segment.a+v*fraction,unit(d))
            }
        }}
    }
    func surface(_ p:V2,near elevation:Float)->Float {
        let ground=floor.height(p)
        var chosen=ground,delta=abs(ground-elevation)
        edges(p){edge,q,d in
            let v=p-q.plane
            guard abs(dot(v,perp(d)))<=edge.half+0.08,abs(dot(v,d))<0.22 else{return}
            let candidate=abs(q.y-elevation)
            // Rise up a low curb, never jump onto a viaduct or through the
            // roof of a bore. Geometry can include several near-coincident
            // markings, so keep the closest deck when on a graded crossing.
            if candidate<delta || candidate<0.55 && q.y>chosen && chosen==ground {
                chosen=q.y;delta=candidate
            }
        }
        return chosen
    }
    private func blocked(_ p:V2)->Bool {
        let key=ParcelIndex.key(p)
        let range=Int(ceil((parcels.largestRadius+2)/48))
        for z in -range...range {for x in -range...range {
            guard let items=parcels.cells[key+x+4096*z] else{continue}
            for i in items where plots.indices.contains(i) {
                let lot=plots[i]
                if [.park,.cemetery,.solar,.wind].contains(lot.kind) {continue}
                let plot=Plot(lot)
                if !plot.contains(p) {continue}
                let local=V2(dot(p-plot.center,plot.x),dot(p-plot.center,plot.z))
                if let court=lot.compound {
                    if court.blocks.contains(where:{abs($0.x-local.x)<10.1 && abs($0.y-local.y)<6.9}) {return true}
                }else if simd_reduce_max(abs(local)-plot.half)<(-2.9) {return true}
            }
        }}
        return false
    }
    func start(at focus:V3)->V3 {
        var best:V3?
        var cost:Float=65
        let p=focus.plane,ground=floor.height(p)
        // An aerial map focus often sits above the ground. Start on the
        // sidewalk facing the active parcel. Only select a high deck if the
        // focus was deliberately aligned with its surveyed level.
        edges(p){edge,q,d in
            let high=abs(q.y-ground)>2.4
            if high && abs(q.y-focus.y)>1.75 {return}
            if edge.covered && abs(q.y-focus.y)>0.95 {return}
            let n=perp(d),side:Float=dot(p-q.plane,n)<0 ? -1:1
            let landing=q.plane+n*(max(0.25,edge.half-1.2)*side)
            let weight=distance(landing,p)+abs(q.y-focus.y)*0.48
            if weight<cost && !blocked(landing) {
                cost=weight;best=xyz(landing,q.y+Self.height)
            }
        }
        if let best {return best}
        if blocked(p) {
            for radius in stride(from:Float(4),through:124,by:4) {
                for d:V2 in [[0,1],[0,-1],[1,0],[-1,0]] {
                    let q=p+radius*d
                    if !blocked(q),simd_reduce_max(abs(q))<WorldScale.half {
                        return xyz(q,floor.height(q)+Self.height)
                    }
                }
            }
        }
        return xyz(p,ground+Self.height)
    }
    func step(from eye:V3,by shift:V3)->V3 {
        let limit=V2(repeating:WorldScale.half-2)
        func test(_ delta:V2)->V3? {
            let q=simd_clamp(eye.plane+delta,-limit,limit)
            let feet=eye.y-Self.height
            let y=surface(q,near:feet)
            if abs(y-feet)>max(0.64,length(delta)*0.98) {return nil}
            if abs(y-floor.height(q))<3 && blocked(q) && !blocked(eye.plane) {return nil}
            return xyz(q,y+Self.height)
        }
        if let point=test(shift.plane) {return point}
        if abs(shift.x)>0.0001,let x=test([shift.x,0]) {return x}
        if abs(shift.z)>0.0001,let z=test([0,shift.z]) {return z}
        return eye
    }
}

extension Studio {
    var eyeLevelActive:Bool {cameraMode == .walk || cameraMode == .free}
    var pavement:EyeLevel {
        EyeLevel(net:built.net,floor:built.geometry.floor,parcels:built.geometry.cache.parcels,plots:city.town.lots)
    }
    func toggleEyeLevel(_ mode:CameraMode) {
        if cameraMode==mode {restoreAerial();return}
        if !inspecting && tool != .camera {
            // Keep a partially drawn road and other active construction
            // drafts intact. Mouse drags only look around until returning.
            motion=nil;discardPreview()
        }
        camera(mode)
        projection.move()
    }
    func restoreAerial(){
        stopMoving();leaveVehicle()
        if let previous=aerialReturn {
            viewRig.camera=previous;cameraMode=previous.mode;fov=previous.fov
            aerialReturn=nil
        }else{
            let pos=viewRig.camera.focus
            var cam=Camera(focus:xyz(pos.plane,built.geometry.floor.height(pos.plane)+2.5),yaw:viewRig.camera.yaw,
                           pitch:0.75,range:210)
            cam.fov=47;viewRig.camera=cam;cameraMode = .orbit;fov=cam.fov
        }
        projection.move();refreshNeeded=true;version &+= 1
    }
    func orbitByMouse(dx:Float,dy:Float,precise:Bool=false) {
        guard dx.isFinite,dy.isFinite else{return}
        let turn=V2(dx,bindings.reversedLook ? -dy:dy)*Float(bindings.camera.rotation)*0.01
        gestures.addLook(turn,precise:precise)
    }
    func zoomCamera(_ change:Float, discrete:Bool=false, precise:Bool=false) {
        gestures.addZoom(change*Float(bindings.camera.zoom)*0.01,discrete:discrete,precise:precise)
    }
}

