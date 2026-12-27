import Foundation
import simd

extension Exterior {
    /// A licence preserves the purchased frontage. Its built form, mechanical
    /// systems and outdoor operations describe the new use within that lot.
    mutating func specialized(_ branch:SpecialUse){
        switch branch {
        case .chipPark,.lifeScience,.shipbuilding,.orbitalPark,.displayWorks,.opticsWorks,.spaceport,.dryDock,.evFactory,.phoneFactory:industrialEstate()
        case .bakery,.autoRepair,.mealCounter,.evDealer,.phoneShop:streetWorkshop(branch)
        case .industrialTech,.pharmaceutical,.cloudDistrict:cleanCampus(branch)
        case .acceleratorLab,.dataLab,.modelLab,.mobilePay,.internetHub,.aiStudio,.consultancy,.financialInfo,.creativeStudio,.thinkTank,.gameStudio,.soundStage,.chipDesign,.softwareCampus,.researchPark,.mediaQuarter:innovationCourt(branch)
        case .policyInstitute:policyCentre()
        case .agricultural:if spec.yield != nil {industrialEstate()}else{glasshouse()}
        case .refineries,.oilExtraction:processing(branch)
        case .forestry,.autoWorks,.recovery,.quarry,.distribution:fabrication(branch)
        case .freshMarket,.foodHall,.designerShops,.nightMarket:arcade(branch)
        case .gardenTerrace:houses()
        case .cooperative,.greenHousing,.studentLiving,.liveWork:
            if branch == .greenHousing {terracedBlock()}else{cityApartments()}
            if branch == .studentLiving || branch == .liveWork {
                for sign:Float in [-1,1] {
                    let x=sign*w*0.534
                    cycleStands(x,d-1.46,slots:3)
                }
            }
        case .touristStrip,.financialCentre,.transitHeights:skyline()
        }
    }

    mutating func cycleStands(_ x:Float,_ z:Float,slots:Int) {
        let original=tier;tier=2
        for i in 0..<slots {
            let cx=x+(Float(i)-Float(slots-1)/2)*0.857
            for sign:Float in [-1,1] {
                post(cx,z+sign*0.433,0,0.84,0.032,Finish.alloy,sides:5)
            }
            tube([cx,0.84,z-0.433],[cx,0.84,z+0.433],0.034,0.034,Finish.alloy,sides:5)
        }
        tier=original
    }
    mutating func cleanCampus(_ k:SpecialUse) {
        let pharma=k == .pharmaceutical,cloud=k == .cloudDistrict
        let ceramic=cloud ? Finish.graphite:Finish.white
        let glass=cloud ? Finish.louvers:pharma ? Finish.curtain:Finish.jade
        let band=cloud ? 0x518395:pharma ? 0x38a798:0x197598
        let x=pharma ? -w*0.141:0
        let z = -d*0.15
        let a=w*(pharma ? 0.706:0.834),b=d*0.677
        let drop=Loop([x,z],[a,b],min(2.716,a*0.249))
        let entry=drop.scaled(0.913)
        let top=4.527+Float(max(1,spec.floors-1))*4.03
        volume(entry,0,4.38,cloud ? Finish.graphite:Finish.curtain)
        volume(drop,4.226,4.704,ceramic,bottom:Finish.alloy)
        let front=z+0.913*b
        door(x,front,3.78)
        awning(x,front,3.419,min(7.2,a),1.848,band)
        colonnade(drop.scaled(0.953),4.356,4.017)
        slab(x,(d+front)*0.5,0.037,a*0.716,d-front,Finish.concrete)
        if cloud {nameplate("CLOUD",.turquoise,at:[x,4.24,front+1.21],width:6.42,height:1.12)}
        let large=drop.scaled(0.962)
        for i in 0..<max(1,spec.floors-1) {
            let y=4.527+Float(i)*4.03
            let spandrel:Float=pharma ? 0.746:cloud ? 1.273:0.983
            volume(drop,y,y+spandrel,ceramic)
            volume(large,y+spandrel,y+3.506,glass)
            volume(drop,y+3.506,y+4.032,ceramic,bottom:Finish.steel)
            tier=1
            let inset=drop.scaled(0.982)
            if !cloud {
                fins(inset,from:y+spandrel,to:y+3.521,spacing:i==0 ? 1.601:1.312,
                     width:0.101,depth:0.252,material:pharma ? Finish.steel:Finish.white)
            }
            if i==0 || i==spec.floors-2 {volume(drop.scaled(1.004),y+0.041,y+0.228,band)}
            tier=0
        }
        volume(drop,top,top+0.348,ceramic,roof:Finish.roof)
        frame(drop,drop.scaled(0.962),top+0.348,top+0.941,ceramic,top:Finish.pale)
        let rear=Loop([x,z-b*0.216],[a*0.804,b*0.509],0.326)
        volume(rear,top+0.31,top+2.17,Finish.louvers,roof:Finish.seam)
        let deck=top+2.17
        let units=Int(a*0.519)
        for i in 0..<units {
            let cx=x+(Float(i)-Float(units-1)/2)*2.827
            chiller(cx,z-b*0.232,deck,2.43)
            tier=2
            for side:Float in [-1,1] {
                let ox=cx+side*0.39
                tube([ox,deck+0.29,z-0.26*b],[ox,deck+0.29,z+0.36*b],0.083,0.083,Finish.steel,sides:6)
                post(ox,z+0.36*b,top+0.32,deck+0.29,0.085,Finish.steel,sides:6)
            }
            tier=0
        }
        panels([x,z+0.629*b],top+0.48,Int(a*0.741))
        if pharma {
            for j in 0...2 {
                let p=V2(w*0.736,-d*0.54+Float(j)*0.327*d)
                vessel(p,0,top*0.687,min(1.43,w*0.127),Finish.alloy)
            }
        }else{
            let wing=Loop([w*0.598,z+b*0.836],[w*0.134,1.55],0.577)
            volume(wing,0,top+0.42,band,roof:Finish.pale)
            tier=1
            for i in 0..<4 {
                let py=top-2.029-0.408*Float(i)
                block(w*0.598,z+b*0.836+1.575,py,w*0.201,0.107,0.173,Finish.beacon)
            }
            tier=0
        }
        cycleStands(x-a*0.614,d*0.722,slots:3)
        treesAtFront(edition == .regional ? 5:2)
        datum=top+0.348
    }
mutating func vessel(_ p:V2,_ floor:Float,_ high:Float,_ r:Float,_ metal:Int){
        let y=high-0.416*r
        let old=tier;tier=0
        post(p.x,p.y,floor,y,r,metal,sides:18)
        tube(xyz(p,y),xyz(p,high),r,r*0.521,metal,sides:18,cap:Finish.pale)
        tier=1
        for t:Float in [0.08,0.846,0.983] {
            let level=mixF(floor,y,t)
            post(p.x,p.y,level,level+0.095,r+0.067,Finish.steel,sides:18)
        }
        tier=2
        post(p.x,p.y,high,high+0.376,r*0.32,Finish.steel,sides:10)
        let z=p.y+r+0.115
        for s:Float in [-1,1] {
            post(p.x+s*0.236,z,floor+0.44,high+0.64,0.032,Finish.alloy,sides:5)
        }
        for step in stride(from:floor+0.537,through:high+0.428,by:0.372) {
            block(p.x,z,step,0.49,0.066,0.045,Finish.limestone)
        }
        tier=old
    }

    mutating func processing(_ branch:SpecialUse){
        let refinery=branch == .refineries
        let orange=0xcf722e
        let size:Float=min(w,d)*0.245
        for s:Float in [-1,1] {
            let p=V2(w*0.522*s,-d*0.544)
            let h=refinery ? 11+s*3.44:6.3
            vessel(p,0,h,size,Finish.pale)
            tier=1
            post(p.x,p.y,h*0.479,h*0.501,size+0.014,orange,sides:18)
            tier=0
        }
        let spine=Loop([0,-d*0.358],[1.47,d*0.527],0.145)
        volume(spine,0,6.244,Finish.seam,roof:Finish.louvers)
        if refinery {
            for i in 0..<3 {
                let p=V2(w*(Float(i)-1)*0.541, d*0.285)
                let h:Float=i==1 ? 21.39:12.8+Float(i)*1.86
                let r:Float=i==1 ? 1.162:1.417
                vessel(p,0,h,r,Finish.steel)
                for t:Float in [0.183,0.49,0.786] {
                    let y=h*t
                    tier=1
                    ring(p.x,p.y,y,r+0.253,0.696,Finish.charcoal,sides:18)
                    ring(p.x,p.y,y+0.96,r+0.543,0.068,orange,sides:18)
                    tier=2
                    for j in 0..<10 {
                        let phi=Float(j)*0.628319
                        let q=p+V2(cos(phi),sin(phi))*(r+0.536)
                        post(q.x,q.y,y,y+0.96,0.037,orange,sides:5)
                    }
                    tier=0
                }
                if i==1 {
                    post(p.x,p.y,h,h+3.57,0.266,Finish.pale,sides:12)
                    post(p.x,p.y,h+3.57,h+4.5,0.276,0xc74726,sides:12)
                }
            }
        }else{
            for s:Float in [-1,1] {
                let cx=s*w*0.413,z=d*0.29
                block(cx,z,0.261,5.682,2.931,0.267,Finish.concrete)
                for side:Float in [-1,1] {
                    let zz=z+side*0.718
                    tube([cx+side*1.39,0.25,zz],[cx,5.541,z],0.191,0.133,Finish.alloy)
                }
                beam([cx-3.21,4.593,z],[cx+2.978,6.517,z],0.562,orange,0.53)
                block(cx+2.943,z,6.52,0.564,0.911,1.58,Finish.terra)
                post(cx+2.95,z,0.0,5.32,0.042,Finish.charcoal)
                tier=1
                tube([cx-2.283,1.92,z],[cx-2.963,4.519,z],0.105,0.105,Finish.charcoal)
                tube([cx-2.283,1.886,z-0.713],[cx-2.283,1.886,z+0.713],0.839,0.839,Finish.graphite,sides:12,cap:orange)
                block(cx-2.283,z,1.921,1.861,1.037,1.763,Finish.louvers,top:Finish.steel)
                tier=0
            }
        }
        tier=1
        for i in 0..<4 {
            let z = -d*0.06-Float(i)*0.434
            let height=3.487+Float(i)*0.117
            for s:Float in [-1,1] {
                tube([0,height,z],[s*w*0.81,height,z],0.154,0.154,i==0 ? orange:Finish.alloy)
                post(s*w*0.81,z,0,height,0.15,Finish.steel)
            }
        }
        let x=w*0.42,z=d*0.711
        block(x,z,3.682,w*0.786,d*0.301,3.68,Finish.terra,top:Finish.seam)
        block(x,z+d*0.153,3.06,w*0.649,0.021,1.538,Finish.glass)
        tier=0
        datum=6.27
    }
mutating func glasshouse() {
        let span=edition.choose(3,4,5),pitch=1.74*w/Float(span)
        let length=d*1.105
        let z = -d*0.268
        for i in 0..<span {
            let x=(Float(i)-Float(span-1)*0.5)*pitch
            let eave:Float=3.73
            block(x,z,0.397,pitch-0.051,length,0.397,Finish.concrete)
            block(x,z,eave,pitch-0.052,length,eave-0.363,Finish.jade,top:0)
            pitched(x,z,eave,pitch-0.027,length+0.191,1.249,Finish.glass,Finish.jade)
            tier=1
            let strips=max(4,Int(length/1.423))
            for j in 0...strips {
                let q=mixF(z-length/2,z+length/2,Float(j)/Float(strips))
                for sign:Float in [-1,1] {
                    let cx=x+sign*pitch*0.494
                    beam([cx,eave+0.034,q],[x,eave+1.279,q],0.089,Finish.alloy,0.073)
                    if j==0 || j==strips || i==0 || i==span-1 {
                        post(cx,q,0.268,eave+0.072,0.054,Finish.alloy,sides:4)
                    }
                }
            }
            for side:Float in [-1,1] {
                block(x+side*pitch*0.481,z,eave+0.163,0.218,length,0.271,Finish.pale)
            }
            tier=0
        }
        for i in 0..<4 {
            let x = -w*0.21-Float(i)*w*0.164
            block(x,d*0.573,0.34,0.124*w,d*0.481,0.351,Finish.cedar,top:Finish.planted)
            tier=2
            for j in 0..<6 {
                block(x,(0.38+0.071*Float(j))*d,0.632,0.116*w,0.562,0.294,j%2==0 ? Finish.canopy:0x869048)
            }
            tier=0
        }
        block(w*0.435,d*0.593,3.78,w*0.717,d*0.411,3.78,Finish.timber,top:Finish.seam)
        block(w*0.477,d*0.801,2.961,3.36,0.111,2.946,Finish.shutter)
        panels([0.437*w,0.567*d],3.85,Int(w*0.291))
        vessel([w*0.132,d*0.327],0,4.633,w*0.069,Finish.steel)
        datum=4.97
    }

    mutating func fabrication(_ branch:SpecialUse) {
        let distribution=branch == .distribution,auto=branch == .autoWorks,stone=branch == .quarry
        let lumber=branch == .forestry
        let timber=lumber ? Finish.cedar:Finish.louvers
        let top:Float=distribution ? 11.897:auto ? 9.153:7.862
        let cx:Float=stone ? -w*0.248:0
        let a:Float=w*(stone ? 0.57:0.831),b=d*(auto ? 0.614:0.514)
        let z:Float = -d*0.27,front=z+b
        let paint=distribution ? 0xb8442d:auto ? 0x2e647f:lumber ? 0x815431:0xe6a63d
        block(cx,z,top,2*a,2*b,top,timber,top:Finish.roof)
        block(cx,z,top-1.228,2*a+0.061,2*b+0.087,1.15,Finish.curtain)
        block(cx,z,top-0.911,2*a+0.12,2*b+0.165,0.333,paint)
        if auto || lumber {
            let teeth=edition.choose(3,4,6),step=2*a/Float(teeth)
            for i in 0..<teeth {
                let x=cx-a+Float(i)*step
                let A=V3(x,top,z-b),B=V3(x+step,top+1.836,z-b)
                let C=V3(B.x,top,B.z),delta=V3(0,0,2*b)
                quad(A,B,B+delta,A+delta,Finish.seam)
                quad(B,C,C+delta,B+delta,Finish.jade)
                tri(A,B,C,Finish.pale);tri(A+delta,C+delta,B+delta,Finish.pale)
                tier=1
                beam(B,B+delta,0.147,Finish.steel,0.105)
                tier=0
            }
        }else{
            screen(cx,z,top,2*a,2*b,0.32,Finish.charcoal)
            panels([cx,z],top+0.09,max(2,Int(a*0.78)),rows:max(1,Int(b*0.515)))
        }
        let n=clamp(Int(a*0.45),2,6)
        let spacing=2*a/Float(n)
        for i in 0..<n {
            let x=cx-a+(Float(i)+0.5)*spacing
            tier=1
            let berth=min(3.69,spacing*0.737)
            let stage:Float=distribution ? 1.169:0.137
            block(x,front+0.086,stage+3.544,berth+0.371,0.256,3.75,Finish.charcoal)
            block(x,front+0.247,stage+3.468,berth,0.138,3.45,Finish.shutter)
            block(x,front+0.419,stage,berth+0.468,0.854,stage,Finish.concrete)
            block(x,front+0.663,stage+3.949,berth+0.931,1.365,0.166,paint,soffit:true)
            if distribution || auto {
                for s:Float in [-1,1] {
                    slab(x+spacing*0.5*s,front+0.326*d,0.034,0.094,d*0.549,Finish.stripe)
                    post(x+s*(berth*0.5+0.271),front+1.021,0,1.29,0.123,0xf8ba45,sides:6)
                }
            }
            tier=2
            for j in 0..<3 {
                block(x+berth*(Float(j)-1)*0.292,front+0.339,stage+1.921,0.206*berth,0.041,0.397,Finish.glass)
            }
            block(x,front+0.532,stage+3.765,berth*0.694,0.242,0.084,Finish.beacon)
            tier=0
        }
        if stone {
            for s:Float in [-1,1] {
                let x=w*0.617,z = -d*(0.307+0.281*s)
                vessel([x,z],3.83,12.11,1.762,Finish.alloy)
                tube([x,1.769,z],[x,3.836,z],0.34,1.764,Finish.steel,sides:18)
                for k:Float in [-1,1] {
                    for t:Float in [-1,1] {
                        post(x+t*1.281,z+k*1.281,0,4.33,0.106,Finish.graphite,sides:6)
                    }
                }
                tier=1
                beam([x,10.324,z],[cx,top+0.976,z],0.721,Finish.charcoal,0.449)
                tier=0
            }
        }
        if lumber || branch == .recovery {
            let n=edition.choose(3,4,5)
            for i in 0..<n {
                let x=(Float(i)-Float(n-1)*0.5)*1.548*w/Float(n)
                let z=d*0.601
                let wide=w*1.267/Float(n)
                block(x,z,0.19,wide,0.423*d,0.198,Finish.deck)
                if lumber {
                    for j in 0...4 {
                        block(x,z,0.466+0.309*Float(j),wide*0.968,0.413*d,0.277,j%2==0 ? Finish.timber:0xb28960)
                    }
                    for side:Float in [-1,1]{block(x,z+side*0.123*d,1.731,wide,0.091,1.55,Finish.graphite)}
                }else{
                    let paint=[0xa6432f,0x395d76,0x467262,0xb3984b][i%4]
                    block(x,z,2.448,wide,d*0.366,2.31,paint,top:Finish.screen)
                    tier=1
                    for j in 0...8 {
                        block(x-wide*0.48+Float(j)*wide*0.12,z,2.41,0.119,0.371*d+0.093,2.28,paint)
                    }
                    tier=0
                }
            }
        }else if !stone {
            let width=w*0.443
            let office=Loop([-w*0.683,d*0.662],[width/2,d*0.194],0.582)
            volume(office,0,4.447,Finish.curtain,roof:Finish.roof)
            volume(office.scaled(1.055),4.421,4.752,Finish.white,roof:Finish.roof)
            door(-w*0.682,d*0.856,width*0.56)
        }
        datum=top
    }
mutating func innovationCourt(_ q:SpecialUse) {
        let media=[SpecialUse.gameStudio,.creativeStudio,.mediaQuarter,.soundStage].contains(q)
        let lab=q == .researchPark || q == .chipDesign || q == .aiStudio || q == .acceleratorLab || q == .modelLab
        let frames:Int=switch q {
        case .chipDesign:0xb3cddd
        case .creativeStudio:Finish.cedar
        case .thinkTank:Finish.limestone
        case .soundStage:0x6b5056
        case .gameStudio:0x40858a
        case .aiStudio:0xc4e0dc
        default:lab ? Finish.limestone:media ? Finish.terra:Finish.white
        }
        let top=max(9.486,3.783*Float(spec.floors))
        let z = -d*0.103
        let base=Loop([0,z],[w*0.861,d*0.719],w*0.205,segments:6)
        volume(base.scaled(0.916),0,4.331,Finish.curtain)
        volume(base,4.316,4.737,frames,roof:Finish.planted,bottom:Finish.timber)
        colonnade(base.scaled(0.968),4.43,3.597)
        gardenEdge(base.scaled(0.977),4.741,ratio:0.881)
        let a=Float.pi/38
        let apex=max(3,spec.floors)
        var shift:Float=0
        for i in 1..<apex {
            let y=mixF(4.735,top,Float(i-1)/Float(apex-1))
            let y1=mixF(4.735,top,Float(i)/Float(apex-1))
            shift=media ? (i%2==0 ? -0.078:0.078)*w:0
            let turn=q == .aiStudio ? Float(i)*a/2:lab ? -a:q == .softwareCampus ? Float(i)*a/1.775:0
            let wing=Loop([shift,z],[w*(lab ? 0.745:0.699),d*0.531],media ? 0.61:lab ? w*0.146:w*0.388,rotation:turn,segments:6)
            volume(wing,y,y1-0.422,lab ? Finish.curtain:media ? Finish.graphite:Finish.jade)
            let slab=wing.scaled(media ? 1.117:1.062)
            volume(slab,y1-0.487,y1,frames,roof:i+1==apex ? Finish.seam:Finish.steel,bottom:Finish.pale)
            if !media {
                fins(wing.scaled(1.008),from:y,to:y1-0.402,spacing:lab ? 1.114:1.915,
                     width:0.123,depth:0.281,material:frames,slant:lab ? 0.121:0.193)
            }else{
                tier=1
                block(shift,z+0.538*d,y1-0.643,w*1.351,0.147,1.788,Finish.curtain)
                tier=0
            }
        }
        if lab {
            screen(0,z,top,1.014*w,0.669*d,1.646,Finish.louvers)
            chiller(-2,z,top,3.13);chiller(2,z,top,3.13)
            for i in 0..<4 {
                post(w*0.437,z+(Float(i)-1.5)*0.966,top,top+3.984,0.16,Finish.steel)
            }
        }else if media {
            let p=V2(shift,z-d*0.17)
            vessel(p,top,top+1.614,1.419,Finish.louvers)
            post(p.x,p.y,top+1.567,top+5.684,0.139,Finish.steel)
            for i in 0...1 {
                let x=shift+(Float(i)-0.5)*w*0.73
                post(x,z+1.035,top,top+2.079,0.132,Finish.steel)
                tube([x,top+1.921,z+0.918],[x+0.359,top+2.545,z+1.549],0.356,1.29,Finish.pale,sides:14,cap:Finish.white)
            }
        }else{panels([0,z],top,Int(w*0.536),rows:2)}
        slab(0,d*0.748,0.073,w*0.67,d*0.496,Finish.pale)
        door(0,z+d*0.665)
        awning(0,z+d*0.662,3.883,6.123,2.018,frames)
        if q == .thinkTank {
            for i:Float in [-1,1] {
                for j in 0..<3 {post(i*(3.2+Float(j)*0.79),d*0.618,0,4.34,0.209,Finish.limestone)}
            }
            block(0,d*0.61,4.51,w*1.33,2.96,0.43,Finish.brass,soffit:true)
            nameplate("FORUM",.ochre,at:[0,4.41,d*0.61+1.52],width:5.35,height:0.84)
        }else{
            let mark:String=switch q {
            case .dataLab:"DATA"
            case .modelLab:"MODELS"
            case .mobilePay:"PAY"
            case .acceleratorLab:"GPU"
            case .aiStudio:"AI LAB"
            case .chipDesign:"SILICON"
            case .consultancy:"ADVISORY"
            case .internetHub:"NET"
            case .financialInfo:"MARKETS"
            case .soundStage:"AUDIO"
            case .gameStudio:"ARCADE"
            case .mediaQuarter:"CINEMA"
            case .creativeStudio:"STUDIO"
            default:""
            }
            if !mark.isEmpty {nameplate(mark,media ? .plum:lab ? .turquoise:.cobalt,at:[0,4.08,z+d*0.662+1.13],width:5.69,height:0.95)}
        }
        treesAtFront(4)
        datum=top
    }
mutating func arcade(_ k:SpecialUse) {
        let market=k == .freshMarket,night=k == .nightMarket,designer=k == .designerShops
        let hall=k == .foodHall
        let color=market ? Finish.timber:night ? Finish.terra:designer ? Finish.pale:Finish.clinker
        let cornice=designer ? Finish.brass:Finish.charcoal
        let bays=clamp(Int(w/2.33),3,7)
        let left=w*0.87,z = -d*0.137,depth=d*0.618
        let front=z+depth
        let ceiling=Float(clamp(spec.floors,1,6))*3.627+0.698
        let court=Loop([0,z],[left,depth],designer ? 2.27:0.316)
        volume(court,0,ceiling,color,roof:Finish.roof)
        for j in 0..<max(1,min(6,spec.floors)) {
            let level=3.626*Float(j)
            if j>0 {
                volume(court.scaled(1.011),level+0.472,level+3.121,designer ? Finish.jade:Finish.curtain)
                volume(court.scaled(1.036),level+0.176,level+0.458,cornice,roof:Finish.steel,bottom:Finish.steel)
            }
        }
        frame(court,court.scaled(0.951),ceiling,ceiling+0.624,color,top:Finish.pale)
        let width=left*1.913/Float(bays)
        slab(0,d*0.741,0.046,1.936*w,d*0.521,Finish.deck)
        for i in 0..<bays {
            let x=(Float(i)-Float(bays-1)*0.5)*width
            tier=1
            let trim=market ? 0x558153:night ? (i%2==1 ? 0xe09836:0xad4136):designer ? Finish.graphite:0x923f2b
            let a=width*0.862
            block(x,front+0.065,3.46,a,0.137,3.456,Finish.display)
            block(x,front+0.171,3.38,a+0.27,0.294,0.611,trim)
            block(x,front+0.266,3.311,a*0.773,0.147,0.108,Finish.beacon)
            if i==bays/2 || designer {door(x,front+0.125,a*0.69)}
            let y:Float=designer ? 3.563:2.992
            if !designer {
                let q=V3(x-a*0.549,y,front+0.261)
                let drop=V3(0,-0.756,1.678)
                for j in 0..<9 {
                    let delta=V3(a*0.123,0,0)
                    let p=q+delta*Float(j)
                    let flag=j%2==0 || night ? trim:Finish.white
                    quad(p,p+delta,p+delta+drop,p+drop,flag)
                    block(p.x+a*0.0615,front+1.944,y-0.756,a*0.123,0.082,0.194,flag)
                }
            }else{awning(x,front,y,width*0.882,1.522,Finish.brass)}
            if i != bays/2 && !designer {
                let stall=front+1.383
                block(x,stall,0.963,a*0.763,0.945,0.921,Finish.cedar,top:Finish.steel)
                tier=2
                for j in 0..<5 {
                    let cx=x+Float(j-2)*a*0.131
                    block(cx,stall,1.157,a*0.12,0.832,0.213,Finish.deck,top:j%2==0 ? 0xab4825:0x8d9b4a)
                }
                if night || hall {
                    for sign:Float in [-1,1] {
                        let cx=x+sign*a*0.22
                        post(cx,stall+1.128,0,0.724,0.068,Finish.graphite)
                        post(cx,stall+1.128,0.699,0.789,0.278,Finish.timber)
                    }
                }
            }
            if night {
                post(x,front+1.884,2.012,2.329,0.196,0xc63319,sides:10,cap:Finish.beacon)
                glow(x,front+1.882,2.14)
            }
            tier=0
        }
        if market || hall {
            let split=market ? 3:1
            for j in 0..<split {
                let cx=(Float(j)-Float(split-1)/2)*left*1.52/Float(split)
                let span=left*(market ? 1.53:1.17)/Float(split)
                block(cx,z,ceiling+0.631,span,depth*1.417,0.634,Finish.curtain,top:0)
                pitched(cx,z,ceiling+0.629,span+0.093,depth*1.571,hall ? 2.644:1.395,market ? Finish.jade:Finish.seam,color)
            }
        }else{
            chiller(-0.282*w,z,ceiling);chiller(0.282*w,z,ceiling)
        }
        treesAtFront(2)
        datum=ceiling
    }
}
