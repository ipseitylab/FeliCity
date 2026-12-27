import simd

/// Geometry depends only on installed systems. Production and staffing change
/// every hour and must never trigger a new mesh allocation.
struct FactoryFittings:Hashable,Sendable {
    let combustion:Bool
    let line:ProductionLine
    let units:Set<TreatmentUnit>

    init(_ lot:Lot){
        line=lot.process.line
        units=lot.process.units
        combustion=line != .electricLine && lot.product.footprintFactors.x>0.49
    }
}

extension Exterior {
    /// Service skid on the shed roof. Purpose-built sites already have vessel
    /// farms and varied rooflines, so they use a separate rear service strip.
    mutating func productionEquipment(_ f:FactoryFittings,at deck:Float){
        let old=tier
        defer{tier=old}
        let service=asset.specialization != nil
        if service && f.units.isEmpty && f.line == .traditionalLine {return}
        let wScale=min(1.25,w/9.8)
        let r=service ? min(wScale,d*0.078):wScale
        let x:Float=service ? 0:w*0.177
        let z:Float=service ? -d*0.914:-d*0.48
        let y:Float=service ? 0.23:deck+0.21
        let length:Float=9.35*wScale
        let span:Float=service ? r*1.88:r*2.91
        tier=0
        block(x,z,y,length,span,service ? 0.23:1.58,Finish.louvers,top:Finish.deck)
        let exhaust=x+2.99*wScale
        if f.combustion && !service {
            let h=y+(f.units.contains(.flueFilter) ? 4.78:6.73)
            post(exhaust,z,y,h,0.46*r,Finish.alloy,sides:10,cap:Finish.graphite)
            tier=1
            for level in [h-1.91,h-0.75] {
                post(exhaust,z,level,level+0.53,0.473*r,0xb04a35,sides:10)
            }
            post(exhaust,z,h-0.22,h+0.05,r*0.502,Finish.steel,sides:10,cap:Finish.charcoal)
        }else{
            let h=y+1.27*r
            block(exhaust,z,h,2.03*r,1.46*r,h-y,Finish.ceramic,top:Finish.roof)
            tier=1
            for sign:Float in [-1,1] {
                let u=exhaust+sign*0.454*r
                post(u,z,h,h+0.116,r*0.384,Finish.steel,cap:Finish.graphite)
            }
        }
        if f.units.contains(.flueFilter) {
            tier=0
            let u=x+1.1*wScale
            let top=y+3.68*r
            post(u,z,y,top,0.68*r,Finish.alloy,sides:10,cap:Finish.pale)
            tier=1
            for level in [top-0.53*r,y+0.48*r] {
                post(u,z,level,level+0.15,r*0.704,0x276779,sides:10)
            }
            let feed=y+1.1*r
            tube([u,feed,z],[exhaust,feed,z],0.266,0.266,Finish.steel)
        }
        if f.units.contains(.waterLoop) {
            tier=1
            for n:Float in [1,2.31] {
                let cx=x-wScale*n
                let top=y+2.12*r
                post(cx,z,y,top,0.541*r,0x467782,sides:10)
                tube([cx,top,z],[cx,top+0.30*r,z],0.541*r,0.239*r,Finish.steel,cap:Finish.alloy)
                post(cx,z,y+0.323,y+0.48,0.553*r,Finish.pale,sides:10)
            }
            tier=2
            tube([x-2.31*wScale,y+1.73*r,z],[x-wScale,y+1.73*r,z],0.083,0.083,Finish.alloy,sides:6)
        }
        tier=1
        let c=x-3.67*wScale
        if f.units.contains(.byproductRecovery) {
            block(c,z,y+1.68,1.31*r,r*1.53,1.68,Finish.alloy,top:Finish.seam)
            block(c,z,y+0.61,1.35*r,r*1.57,0.212,0xd19c39)
        }
        if f.units.contains(.soundEnclosure) {
            let screenZ=z+span*0.5-0.06
            block(x,screenZ,y+1.59,length,0.107,1.59,Finish.louvers,top:Finish.pale)
            for i in -2...2 {
                block(x+Float(i)*length*0.246,screenZ,y+1.63,0.066,0.154,1.63,Finish.alloy)
            }
        }
        if !service && f.line != .traditionalLine {
            let size=Int(w*0.419)
            block(x,z+3.14,y-0.04,Float(size)*2.04,2.26,1.57,Finish.alloy,top:Finish.roof)
            if f.line == .electricLine {
                panels([x,z+3.14],y,size)
            }else{
                block(x,z+3.14,y+0.81,Float(size)*1.76,1.44,0.85,Finish.louvers,top:Finish.steel)
            }
        }
    }
}

