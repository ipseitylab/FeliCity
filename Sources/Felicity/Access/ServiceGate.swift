import Foundation
import simd

extension DriveLayout {
    // Per-property curb cuts, with a continuous pair of ramps where a
    // forecourt is wide enough for one-way passenger circulation.
    var through:Bool {splitAccess || kind == .medical || kind == .patio}
    var pathZ:Float {court != nil ? d-7.64:splitAccess ? d-2.16:d*0.848}
    var exitX:Float {court.map{HousingCourt(edition:$0).gateX} ?? min(w-2.18,w*(splitAccess ? 0.724:0.746))}
    var entryX:Float {-exitX}
    var gateWidth:Float {min(width,2*max(1.43,w-abs(aisle)-0.28))}
    var shoulder:Float {through ? 1.78:gateWidth/2}
    var visible:Bool {kind != .aviation || w<13}
    /// Envelope of the approach, including the throat behind an oblique
    /// entrance and the full cross aisle of a circulation loop. The same
    /// interval applies to every planted bed and its attached furniture.
    var clearForecourt:V2 {
        let margin=gateWidth/2+0.26
        var low=aisle-margin,high=aisle+margin
        for gate in gates {
            low=min(low,gate.x-gate.half-0.26)
            high=max(high,gate.x+gate.half+0.26)
        }
        return V2(low,high)
    }
    func crosses(_ x:Float)->Bool {
        gates.contains{abs(x-$0.x)<=$0.half+0.04}
    }
}

extension Exterior {
    /// A short, recessed service lobby. No room geometry is generated once
    /// a car has crossed behind the lintel. Far views use just the recess.
    mutating func serviceGate(_ site:DriveLayout) {
        let x=site.aisle,z=site.portal
        let low=site.grade,top=site.serviceHeight
        let w=site.gateWidth
        let h=site.d-z,mid=site.d-h*0.5
        if site.through {
            let depth=site.d-site.pathZ+1.57
            for side:Float in [-1,1] {
                let cx=side*site.exitX
                slab(cx,site.d-depth/2,0.118,3.48,depth,Finish.asphalt)
            }
            slab(0,site.pathZ,0.116,site.exitX*2+3.42,min(3.42,2*(site.d-site.pathZ)),Finish.asphalt)
            // Preserve a legible walking route from the street to the
            // public entrance, without prescribing a one-way direction
            // that can change with the adjoining roadway.
            let dz=min(1.676,site.d-site.pathZ-0.056)
            if dz>0.26 && site.exitX>4.68 {
                for k in 0..<6 {
                    let p=(Float(k)-2.5)*dz*0.312
                    slab(0,site.pathZ+p,0.125,2.36,0.143*dz,Finish.stripe)
                }
                for side:Float in [-1,1] {
                    let run=site.exitX-3.58
                    slab(side*(1.58+run*0.5),site.pathZ-dz,0.129,run,0.084,0xccbf95)
                    slab(side*(1.58+run*0.5),site.pathZ+dz,0.129,run,0.084,0xccbf95)
                }
            }
        }
        if site.kind == .patio {return}
        let mouth=site.kind == .warehouse || site.kind == .precinct || site.kind == .aviation
        let lum=site.kind == .medical ? 0x168d82:site.kind == .warehouse ? 0xe7a637:0x3783a4
        if abs(site.skew)<0.02 {
            slab(x,mid,low,w,h,Finish.asphalt)
        }else{
            let throat=min(site.d-0.52,z+min(1.43,h*0.34))
            slab(x,(throat+z)/2,low,w,throat-z,Finish.asphalt)
            let left=V3(x-w/2,low,throat),right=V3(x+w/2,low,throat)
            let angle=V3(site.skew,0,site.d-throat)
            quad(left,right,right+angle,left+angle,Finish.asphalt)
        }
        let extensionZ:Float=mouth ? 0.47:site.kind == .medical ? 1.18:min(h-1.19,site.d*0.286)
        let a=z+extensionZ,center=z+0.5*extensionZ
        let thick:Float=mouth ? 0.167:0.269
        block(x,z+0.081,top-0.04,w-0.19,0.139,top-0.05,0x171e23)
        block(x,center,top+0.23,w+thick,extensionZ+0.61,0.393,Finish.graphite,top:Finish.seam,soffit:true)
        block(x,a+0.33,top+0.231,w+thick+0.035,0.075,0.237,Finish.pale)
        for side:Float in [-1,1] {
            let dx=x+side*(w-thick)*0.5
            block(dx,center,top-0.16,thick,extensionZ+0.37,top-0.05,Finish.concrete)
        }
        tier=1
        let banner=a+0.391
        let sign=site.kind == .warehouse ? "货运":site.kind == .medical ? "急救":
                 site.kind == .precinct ? "警务":"P  出入"
        let paint:SignPaint=site.kind == .warehouse ? .ochre:site.kind == .medical ? .vermilion:
            site.kind == .precinct ? .cobalt:.marine
        block(x,banner,top+0.247,w*0.835,0.096,0.378,paint.face,top:Finish.steel)
        block(x,banner+0.038,top+0.279,w*0.923,0.116,0.052,lum)
        tier=2
        notice(sign,at:[x,top+0.049,banner+0.055],height:0.262,paint:paint)
        for side:Float in [-1,1] {
            block(x+side*w*0.326,banner+0.064,top+0.093,0.21,0.026,0.079,0xa6debd)
        }
        block(x,a-0.19,top-0.168,w*0.571,0.139,0.067,Finish.beacon)
        glow(x,a-0.223,top-0.276)
        tier=1
        if site.kind != .medical {
            for side:Float in [-1,1] {
                let dx=x+side*(w*0.5-0.143)
                let length=site.d-a-0.18
                if length>0 {
                    beam([dx,low+0.027,site.d-length],[dx+site.skew,low+0.027,site.d],0.117,Finish.stripe)
                }
                let pz=a+0.383
                block(dx,pz,0.87,0.159,0.147,0.79,Finish.graphite)
                for step in 0...2 {block(dx,pz,0.389+0.177*Float(step),0.163,0.149,0.08,0xf7c65d)}
            }
        }
        if extensionZ>1.03 {
            for j in 0..<3 {
                let p=z+extensionZ*(0.33*Float(j)+0.21)
                block(x,p,top-0.159,2.02,0.083,0.053,Finish.beacon)
            }
        }
        tier=2
        block(x,z+0.161,0.456,w-0.554,0.026,0.252,0x232a2c)
        for j in 0...6 {
            block(x,z+0.162,top-0.31-0.071*Float(j),w-0.422,0.061,0.038,Finish.steel)
        }
        tier=0
    }
}
extension Geometry {
    /// Cache by the doorway design and dimensions only. On a large city
    /// there is no per-address copy of the steel work or the pavement.
    mutating func installGate(_ lot:Lot,_ layout:DriveLayout,at base:Float) {
        guard !layout.isGarage,layout.visible,layout.court==nil else{return}
        // The entrance is part of the new façades. Retain the service lane
        // and kerb cuts without placing a second gate across the storefront.
        if lot.yard != nil || lot.industry?.individual == true || lot.industry == .agricultural {
            guard layout.through else{return}
            var form=BuildingForm(BuildingAsset(.garage,.local))
            var apron=DriveLayout(kind:.patio,half:layout.half)
            apron.splitAccess=true
            form.drive=apron
            let m=cityMesh.library.model(form)
            cityMesh.library.place(LibrarySite(lot,base,height:m.height,spans:m.spans))
            return
        }
        var form=BuildingForm(BuildingAsset(.garage,.local))
        form.drive=layout
        let m=cityMesh.library.model(form)
        let site=LibrarySite(lot,base,height:m.height,spans:m.spans)
        cityMesh.library.place(site)
        for p in m.lamps {lamps.append(site.world(p))}
    }
}
