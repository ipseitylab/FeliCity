import Foundation
import simd
import FelicityContracts

enum AirportScale:String,CaseIterable,Sendable,Codable {
    case cityField,twinField,metroField
    var count:Int {self == .metroField ? 4:self == .cityField ? 1:2}
    var length:Float {self == .metroField ? 4040:self == .cityField ? 2360:3460}
    var frontage:Float {self == .metroField ? 2360:self == .cityField ? 1160:1840}
    var extent:V2 {
        switch self {
        case .cityField:[1490,755]
        case .twinField:[2160,1040]
        case .metroField:[2700,2060]
        }
    }
    var sides:[Float] {self == .cityField ? [-1]:[-1,1]}
}

struct AirportPlan:Sendable,Equatable {
    struct Segment:Sendable {
        let kind:AirsideKind
        let a,b:V2
    }
    struct Module:Sendable {
        let unit:CampusUnit
        let center,axis,curb:V2
        var plot:Plot {Plot(center:center,axis:axis,half:unit.dimensions/2)}
    }
    let size:AirportScale
    let center:V2
    let angle:Int
    var axis:V2 {let a=Float(angle)*Float.pi/180;return [cos(a),sin(a)]}
    var normal:V2 {perp(axis)}
    var box:Plot {Plot(center:center,axis:axis,half:size.extent)}
    var area:Boundary {Boundary(ring:box.corners)}
    var shift:Float {size == .cityField ? 296:0}
    func location(_ x:Float,_ z:Float)->V2 {center+axis*x+normal*(z+shift)}
    var roads:[(V2,V2,Section)] {
        let end=size.frontage
        var links=[(V2,V2,Section)]()
        for side:Float in [-1,1] {
            var section=Section.preset(.avenue)
            section.trees = size == .cityField;section.lamps = size == .cityField
            links.append((location(-end,side*65),location(end,side*65),section))
        }
        for x:Float in [91-end,0,end-91] {
            links.append((location(x,-65),location(x,65),Section.preset(.street)))
        }
        return links
    }
    var modules:[Module] {
        var items=[Module]()
        let offset=Section.preset(.avenue).half+2.67
        func site(_ part:CampusUnit,_ x:Float,_ side:Float,inner:Bool=false){
            let sign=inner ? -side:side
            let z=side*65
            let center=location(x,z+sign*(offset+part.dimensions.y/2))
            items.append(Module(unit:part,center:center,axis:axis * -sign,curb:location(x,z+sign*12)))
        }
        for side in size.sides {
            for k:Float in [-1,1] {
                if size == .cityField {
                    site(.passengerTerminal,132*k,side)
                    for x:Float in [237,333,429,525,621] {site(.departurePier,x*k,side)}
                    site(k>0 ? .cargoTerminal:.hangarBay,753*k,side)
                    site(.departurePier,872*k,side)
                }else{
                    site(.hubTerminal,210*k,side)
                    for x:Float in [486,724,962] {site(.hubGallery,x*k,side)}
                    if size == .metroField {
                        site(.hubTerminal,1240*k,side)
                        site(.hubGallery,1526*k,side)
                        site(.departurePier,1722*k,side)
                        for x:Float in [1827,1922,2017] {site(.cargoTerminal,x*k,side)}
                        site(.hangarBay,2125*k,side)
                    }else{
                        site(.hubGallery,1200*k,side)
                        site(.cargoTerminal,1410*k,side)
                        site(.hangarBay,1535*k,side)
                    }
                }
                site(.railLink,k*210,side,inner:true)
                site(.carPark,k*349,side,inner:true)
                site(.layoverHotel,k*497,side,inner:true)
                if size == .metroField {
                    site(.carPark,k*1130,side,inner:true)
                    site(.railLink,k*1240,side,inner:true)
                    site(.motorCourt,k*1340,side,inner:true)
                }
            }
            site(.airControl,72,side,inner:true)
        }
        return items
    }
    var segments:[Segment] {
        var result=[Segment]()
        func pave(_ kind:AirsideKind,_ x:Float,_ z:Float,_ u:Float,_ v:Float){
            result.append(Segment(kind:kind,a:location(x,z),b:location(u,v)))
        }
        for side in size.sides {
            let strip:Float=side*(size == .cityField ? 668:758)
            let half:Float=size == .metroField ? 1830:size.length/2
            let apron=side*333,hold=strip-side*155
            let end=half-62
            pave(.runwayStrip,-half,strip,half,strip)
            // The inner runway has an independent parallel taxiway with
            // angled exits. The outer taxiway never crosses an active strip.
            if size == .metroField {
                let outside=side*1640
                let outerHold=outside-side*165
                let limit=size.length/2
                pave(.runwayStrip,limit,outside,-limit,outside)
                pave(.taxiStrip,35,apron,2210,apron)
                pave(.taxiStrip,2210,apron,2210,outerHold)
                pave(.taxiStrip,2210,outerHold,0,outerHold)
                pave(.taxiStrip,0,outerHold,74-limit,outerHold)
                for k:Float in [-1,1] {
                    pave(.taxiStrip,(limit-74)*k,outerHold,(limit-74)*k,outside)
                    pave(.taxiStrip,845*k,outerHold,1060*k,outside)
                }
                pave(.taxiStrip,-35,apron,-2210,apron)
                pave(.taxiStrip,-2210,apron,-2210,hold)
                pave(.taxiStrip,-2210,hold,0,hold)
                pave(.taxiStrip,-end,apron,-end,hold)
            }else{
                pave(.taxiStrip,-end,apron,0,apron)
                pave(.taxiStrip,0,apron,end,apron)
                pave(.taxiStrip,-end,hold,0,hold)
                for k:Float in [-1,1] {pave(.taxiStrip,end*k,apron,end*k,hold)}
            }
            pave(.taxiStrip,0,hold,end,hold)
            for k:Float in [-1,1] {
                pave(.taxiStrip,end*k,hold,end*k,strip)
                pave(.taxiStrip,half*0.35*k,hold,half*0.50*k,strip)
            }
            for k:Float in [-1,1] {
                let n=size == .metroField ? 28:size == .cityField ? 12:20
                var x:Float=size == .metroField ? 43:62
                for j in 0..<n {
                    let freight=j>=(size == .metroField ? 24:size == .cityField ? 10:18)
                    let kind:AirsideKind
                    if freight {kind=(j%2==0 && size != .cityField) ? .heavyStand:.freightStand}
                    else{kind=j%4==1 ? .wideStand:.contactStand}
                    let u=x+kind.width*0.5
                    pave(kind,k*u,apron,k*u,side*211)
                    x+=kind.width+13
                }
            }
        }
        return result
    }
    var estimate:Int64 {
        var total=modules.reduce(Int64.zero){$0+$1.unit.price}
        for line in segments {total+=Int64(distance(line.a,line.b).rounded(.up))*line.kind.price}
        for (a,b,s) in roads {total+=Int64(distance(a,b)*2.1*s.half*200)}
        for deck in viaducts {total+=deck.road(id:1){_ in 0}.construction}
        return total
    }
}

