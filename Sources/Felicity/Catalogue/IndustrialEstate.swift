import Foundation
import simd

extension SpecialUse {
    var fascia:String {
        switch self {
        case .displayWorks:"NOVA"
        case .opticsWorks:"IRIS"
        case .spaceport:"ORBIT"
        case .dryDock:"DOCK"
        case .evFactory:"电动汽车工厂"
        case .phoneFactory:"手机工厂"
        case .autoRepair:"汽车修理厂"
        case .bakery:"面包烘焙店"
        case .mealCounter:"配餐店"
        case .evDealer:"电动汽车展厅"
        case .phoneShop:"手机专卖店"
        default:""
        }
    }
}

extension Exterior {
    /// The public side stays at +z. Extra land buys whole bays, crop rows,
    /// tanks and truck courts. Loading doors remain at human scale.
    mutating func industrialEstate() {
        let branch=asset.specialization
        if let branch,branch.advancedSector || branch.dedicatedProduct != nil {
            advancedCampus(branch)
            if spec.yard != nil {
                if let f=spec.fittings {productionEquipment(f,at:datum)}
                fitOut()
            }
            return
        }
        if branch == .agricultural && spec.yield == .preparedMeals {
            commissary()
            if spec.yard != nil {
                if let f=spec.fittings {productionEquipment(f,at:datum)}
                fitOut()
            }
            return
        }
        if branch == .evFactory || branch == .phoneFactory {
            assemblyCampus(vehicles:branch == .evFactory)
            if spec.yard != nil {
                if let f=spec.fittings {productionEquipment(f,at:datum)}
                fitOut()
            }
            return
        }
        let processing=spec.yield?.ingredient.isEmpty == false
        let farm=branch == .agricultural && !processing,wood=branch == .forestry && !processing
        let mill=branch == .agricultural && processing
        let quarry=(branch == .quarry && !processing) || spec.yield == .steel
        let oil=branch == .oilExtraction || branch == .refineries || spec.yield == .petrochemical
        let tech=branch == .industrialTech || branch == .pharmaceutical
        let warehouse=type == .warehouse
        let front=farm ? min(d-7.25,d*0.57):d*0.4,back = -d*(farm ? 0.946:0.79)
        let inset=(farm || wood || quarry || mill || oil) ? 0.82:0.42
        let rear=min(front-4.42,back+(front-back)*Float(inset))
        let hallDepth=front-rear
        let centre=(front+rear)*0.5
        let width=w*1.72
        let stripe=tech ? 0x1c64a3:mill ? 0xbc8433:warehouse ? 0xb84931:0x467481
        let accent=farm ? farmPaint:stripe
        let top:Float=tech ? 12.7:warehouse ? 10.3:farm || wood ? 6.8:8.53
        block(0,centre,top,width,hallDepth,top,wood || farm && spec.yield == .livestock ? Finish.cedar:tech ? Finish.ceramic:Finish.seam,top:Finish.roof)
        block(0,centre,top-0.55,width+0.12,hallDepth+0.13,0.43,accent)
        block(0,centre,top-1.18,width+0.08,hallDepth+0.09,tech ? 2.48:0.86,Finish.curtain)
        let bays=max(2,Int(width/(farm ? 8.7:5.18))),step=width/Float(bays)
        for i in 0..<bays {
            let x=(Float(i)+0.5)*step-width/2
            tier=1
            let height:Float=warehouse ? 4.59:4.02
            let frame=min(4.1,step-0.89)
            block(x,front+0.13,height+0.23,frame+0.41,0.33,height+0.23,Finish.graphite)
            block(x,front+0.34,height,frame,0.17,height,tech && i==0 ? Finish.lobby:Finish.shutter)
            block(x,front+0.72,height+0.46,frame+0.67,1.65,0.18,accent,soffit:true)
            tier=2
            for k:Float in [-1,1] {
                post(x+k*(frame/2+0.19),front+0.78,0,0.98,0.092,0xeeb637,sides:6)
                let apron=d-front
                slab(x+k*step*0.49,front+apron*0.49,0.046,0.081,apron*0.72,Finish.stripe)
            }
            block(x,front+0.58,height+0.31,2,0.09,0.09,Finish.beacon)
        }
        tier=0
        if let branch,!branch.fascia.isEmpty {
            shopSign(branch.fascia,at:[0,5.15,front+0.41],width:min(10.2,width*0.69))
        }
        if wood || farm {
            let ridges=max(1,Int(width/(farm && spec.yield != .vegetables ? 15:7))),span=width/Float(ridges)
            let roof=spec.yield == .vegetables ? Finish.skylight:spec.yield == .livestock ? 0x8c4838:Finish.seam
            for bay in 0..<ridges {
                let x=(Float(bay)+0.5)*span-width/2
                pitched(x,centre,top,span-0.12,hallDepth+0.53,1.31,roof,Finish.skylight)
            }
        }else{
            screen(0,centre,top,width,hallDepth,0.47,Finish.alloy)
            let units=min(8,max(1,Int(width/5)))
            for i in 0..<units {
                let x=(Float(i)+0.5)*width/Float(units)-width/2
                chiller(x,centre,top)
            }
        }
        let run=rear-back
        let z=(rear+back)/2
        if farm {
            cultivation(width:width,from:back,to:rear)
        }else if wood {
            slab(0,z,0.057,width,run-0.52,Finish.grass)
            let count=max(1,Int(width/4))
            for i in 0..<count {
                let x=width*((Float(i)+0.5)/Float(count)-0.5)
                for offset in stride(from:back+2,to:rear-1,by:4) {tree(x,offset,3.2)}
            }
        }else if oil || quarry || mill {
            let count=max(2,Int(width/8.5)),cell=width/Float(count)
            for i in 0..<count {
                let x=(Float(i)+0.5)*cell-width/2
                let radius=min(3,cell*0.32,run*0.29)
                vessel([x,z],0,mill ? 14.5:oil ? 11.3:6.1,radius,oil || mill ? Finish.steel:Finish.concrete)
                if !oil {post(x,z,3.5,3.87,radius+0.06,0xd99c27,sides:16)}
            }
        }else if run>5 {
            let n=max(1,Int(width/16)),span=width/Float(n)
            for i in 0..<n {
                let x=(Float(i)+0.5)*span-width/2
                let base=tech ? Finish.ceramic:Finish.louvers
                block(x,z,6.3,span-1.1,run-2,6.3,base,top:Finish.roof)
                panels([x,z],6.4,min(7,Int((span-2)/2)),rows:min(5,Int((run-2)/2.6)))
            }
        }
        tier=0;datum=top
        if spec.yard != nil {
            if let f=spec.fittings {productionEquipment(f,at:top)}
            fitOut()
        }
    }

}

extension Exterior {
    /// Sealed production hall and loading docks, with a separate staff entry
    /// behind the clear corner. The roof separates cooler intake and exhaust.
    private mutating func commissary() {
        let span=w*1.76,depth=d*1.066
        let office=min(13.7,span*0.415),hall=span-office
        let x=(office-span)*0.5,front=d*0.334,z=front-depth/2
        let y:Float=8.18
        let glass=Loop([x,z+0.49],[office/2,depth/2+0.53],1.29,segments:7)
        volume(glass,0,3.76,Finish.lobby)
        volume(glass,3.76,y,Finish.reflective,roof:Finish.roof)
        fins(glass,from:0.15,to:y,spacing:1.39,width:0.083,depth:0.099,material:Finish.steel)
        volume(glass.scaled(1.034),y-0.27,y+0.16,Finish.ceramic,roof:Finish.roof,bottom:Finish.steel)
        let lobby=Loop([x,front+0.97],[office/2+0.11,1.42],0.68)
        volume(lobby,3.55,3.81,Finish.alloy,roof:Finish.seam,bottom:Finish.cedar)
        door(x,front+1.03,min(2.86,office*0.41))
        nameplate("中央厨房",.jade,at:[x,3.864,front+2.551],width:min(6.6,office*0.87),height:0.962)
        for s:Float in [-1,1] {
            streetPlanter(x+s*office*0.36,front+1.81,office*0.192)
            glow(x+s*office*0.251,front+1.84,3.37)
        }
        block(office/2,z,y-0.44,hall+0.32,depth,y-0.44,Finish.ceramic,top:Finish.roof)
        block(office/2,z,y-1.21,hall+0.44,depth+0.15,1.45,Finish.curtain)
        block(office/2,z,y-0.61,hall+0.49,depth+0.25,0.263,0x298076)
        screen(office/2,z,y-0.44,hall,depth,0.56,Finish.alloy)
        let n=max(2,Int(hall/5.06)),pitch=hall/Float(n)
        let awning=min(3.65,d*0.21)
        block(office/2,front+awning/2,4.65,hall+0.47,awning,0.265,Finish.alloy,top:Finish.seam,soffit:true)
        block(office/2,front+awning,4.64,hall+0.47,0.08,0.19,0x218175)
        for i in 0..<n {
            let u=span/2-pitch*(Float(i)+0.5),doorWidth=min(3.15,pitch-1.04)
            tier=1
            block(u,front+0.17,4.15,doorWidth+0.68,0.48,4.15,Finish.graphite)
            block(u,front+0.42,3.86,doorWidth,0.087,3.86,Finish.shutter)
            block(u,front+0.47,2.8,doorWidth-0.38,0.041,0.5,Finish.curtain)
            for s:Float in [-1,1] {
                let edge=u+s*(doorWidth/2+0.17)
                block(edge,front+0.54,4.04,0.26,0.24,3.89,Finish.rubber)
                post(edge,front+1.09,0,0.96,0.098,0xf1b743,sides:6)
                slab(u+s*pitch*0.431,front+d*0.246,0.04,0.086,d*0.414,Finish.stripe)
            }
            nameplate(String(format:"%02d",n-i),.ochre,at:[u,4.49,front+awning+0.192],width:1.493,height:0.573)
            block(u,front+awning-0.46,4.38,2.61,0.16,0.042,Finish.beacon)
            if i%2==0 {glow(u,front+awning-0.34,4.29)}
            chiller(u,z-depth*0.21,y-0.44)
            let r=min(0.6,pitch*0.123)
            post(u,z+1.4,y-0.44,y+1.63,r,Finish.steel,sides:12)
            post(u,z+1.4,y+1.37,y+1.81,r*1.3,Finish.louvers,sides:12,cap:Finish.alloy)
        }
        tier=0
        panels([x,z],y+0.19,max(1,Int((office-1.46)/2)),rows:max(1,Int((depth-1.68)/2.62)))
        if depth>18 {panels([office/2,z+depth*0.306],y-0.26,Int((hall-1.61)/2),rows:Int(depth*0.102))}
        for s:Float in [-1,1] {
            for v in stride(from:-d*0.68,to:front,by:5.84){tree(s*(w-0.66),v,3.78)}
        }
        datum=y
    }
}

extension Exterior {
    private var farmPaint:Int {
        switch spec.yield {
        case .grain:0xc38a2f
        case .livestock:0x954735
        case .cotton:0x54769b
        default:0x287764
        }
    }

    private mutating func cultivation(width:Float,from start:Float,to end:Float) {
        let z=(start+end)*0.5,run=end-start
        let crop=spec.yield
        // Keep the headland clear of every door and separate it from the
        // concrete apron. Larger plots have room for a service track.
        slab(0,z,0.052,w*2,run+1.16,Finish.grass)
        slab(0,z,0.063,width,run-0.64,crop == .livestock ? 0x849b54:0x765537)
        if run>16 {
            for side:Float in [-1,1] {
                for row in stride(from:start+3,to:end-2,by:8.5) {
                    tree(side*w*0.928,row,3.4)
                }
            }
        }
        if crop == .livestock {
            paddock(width:width-1,from:start+0.88,to:end-0.88)
        }else if crop == .vegetables {
            let bays=max(2,Int(width/7.2)),step=(width-1)/Float(bays)
            let depth=run-2.1
            for i in 0..<bays {
                let x=(Float(i)+0.5-Float(bays)/2)*step
                block(x,z,2.65,step-0.5,depth,2.6,Finish.jade)
                pitched(x,z,2.65,step-0.37,depth+0.22,1.3,Finish.skylight,Finish.jade)
                tier=2
                for dz in stride(from:-depth/2,to:depth/2+0.05,by:3.6) {
                    for side:Float in [-1,1] {
                        let edge=x+side*(step-0.37)*0.5
                        block(edge,z+dz,2.69,0.085,0.11,2.6,Finish.alloy)
                        beam([edge,2.7,z+dz],[x,4,z+dz],0.09,Finish.alloy)
                    }
                }
                tier=0
            }
        }else{
            let cotton=crop == .cotton
            let n=max(4,Int(width/(cotton ? 1.42:1.05)))
            let step=(width-0.8)/Float(n)
            let beds=max(1,Int(run/19)),length=(run-1.6)/Float(beds)
            for i in 0..<n {
                let x=(Float(i)+0.5-Float(n)/2)*step
                for j in 0..<beds {
                    let row=start+0.8+(Float(j)+0.5)*length
                    let tint=cotton ? (i%3==1 ? 0x557943:0x688642):(i%4==0 ? 0xc69f45:0xd5b859)
                    let h:Float=(cotton ? 0.81:0.63)+hashF(77*i+j)*0.119
                    block(x,row,h,step*(cotton ? 0.78:0.94),length-0.53,h-0.07,tint)
                    if cotton {
                        tier=2
                        for k in 0..<5 {
                            let at=row+length*(Float(k)*0.18-0.36)
                            slab(x+(k%2==0 ? 0.14:-0.14),at,h+0.015,0.36,length*0.083,0xe7dec4)
                        }
                        tier=0
                    }
                }
            }
        }
        tier=0
    }

    private mutating func paddock(width:Float,from start:Float,to end:Float) {
        let z=(start+end)*0.5,depth=end-start
        // Covered feeding area, two rails and an opening towards the shed.
        let span=min(width-2,14),roof=min(depth*0.52,5)
        let at=start+roof*0.65
        pitched(0,at,3.1,span,roof,0.81,Finish.seam,Finish.cedar)
        for sign:Float in [-1,1] {
            let u=sign*width/2
            for side:Float in [-1,1] {
                block(sign*(span/2-0.27),at+side*(roof/2-0.19),3.19,0.21,0.21,3.15,Finish.steel)
            }
            tier=1
            for h:Float in [0.56,1.12] {
                block(u,z,h,0.1,depth,0.125,Finish.pale)
                block(u/2,start,h,width/2,0.1,0.125,Finish.pale)
                block(u/2+sign,end,h,width/2-2,0.1,0.125,Finish.pale)
            }
            let n=max(2,Int(ceil(depth/3.8)))
            for k in 0...n {
                block(u,start+depth*Float(k)/Float(n),1.27,0.13,0.13,1.22,Finish.pale)
            }
            for x in stride(from:2 as Float,to:width/2,by:3.4) {
                for v in [start,end] {block(sign*x,v,1.27,0.13,0.13,1.22,Finish.pale)}
            }
            tier=0
        }
        block(0,at,0.68,span-2.1,0.76,0.63,Finish.concrete,top:0xb69c5d)
        if depth>9 {
            for k in 0..<3 {
                let x=Float(k)*1.49-width/2+1.4
                tube([x,0.71,end-2.3],[x,0.71,end-0.74],0.64,0.64,0xc39b48,sides:10,cap:0xdcb45d)
            }
        }
    }
}

