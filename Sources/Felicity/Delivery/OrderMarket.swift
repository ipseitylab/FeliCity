import Foundation
import simd

/// Linear pass over the town once per settlement. Queries for a restaurant or
/// collection point only inspect nearby cells and rotate ties deterministically.
struct OrderMarket {
    private static let cell:Float=384
    private var shops=[Int:[Int]](),hubs=[Int:[Int]]()
    var homes=[Int]()
    var map=[Int:Int]()
    var stock:Set<RequestKind>=[]
    private var inService=[Int:Int]()
    private var waiting=[Int:Int]()
    private var graph:StreetGraph?
    private var visiting=[Int:Float]()
    func doorstepCost(_ id:Int)->Float {
        let load=visiting[id,default:0]
        return load*load*93
    }
    static func slot(_ p:V2)->Int {Int(floor(p.x/cell))+Int(floor(p.y/cell))*512}
    init(_ town:Town,graph:StreetGraph?=nil,vehicles:[Move]=[]) {
        self.graph=graph
        // Include collections booked by independent couriers and empty
        // returns. Active tickets alone miss both after a delivery.
        for car in vehicles where car.kind<=2 {
            guard let route=car.guide?.access else{continue}
            for call in route where call.singleGate==true && call.end>car.distance {
                let remaining=call.start-car.distance
                let pressure:Float=remaining<0 ? 1.5+min(3,car.wait/12):remaining<95 ? 1:remaining<390 ? 0.47:0.18
                visiting[call.lot,default:0]+=pressure
            }
        }
        var seen=Set<Int>()
        for order in town.orders?.active ?? [] {
            if let vehicle=order.vehicle {
                if seen.insert(vehicle).inserted {inService[order.base,default:0]+=1}
            }else{waiting[order.shop,default:0]+=1}
        }
        map.reserveCapacity(town.lots.count)
        for i in town.lots.indices {
            let site=town.lots[i]
            map[site.id]=i
            if site.residents>0 && !site.damaged {homes.append(i)}
            if !site.inService || site.reliability<=0.18 || site.born+3>town.hour {continue}
            let key=Self.slot(site.center)
            if site.kind == .post || site.kind == .postHub || site.kind == .servicePoint || site.kind == .warehouse {
                hubs[key,default:[]].append(i)
            }
            if !site.acceptsOrders {continue}
            if site.hasMeal(at:town.hour) {
                shops[key,default:[]].append(i);stock.insert(.hotMeal)
            }else if let pack=site.parcelItem,site.stock[pack,default:0]>0 {
                shops[key,default:[]].append(i)
                stock.insert(site.bulkyGoods ? .oversizeParcel:.localParcel)
            }
        }
    }
    mutating func reserve(_ id:Int,at base:Int){
        waiting[id,default:0]+=1
        visiting[id,default:0]+=0.68
        if base != id {visiting[base,default:0]+=0.68}
    }
    func vendor(_ kind:RequestKind,near address:Lot,town t:Town,seed:Int)->Int? {
        let tile=Self.slot(address.center),r=Int(ceil(kind.reach/Self.cell))
        var best:Int?,low=Float.infinity
        for d in 0...r {
            for y in -d...d {for x in -d...d where abs(x)==d || abs(y)==d {
                guard let group=shops[tile+x+512*y] else{continue}
                for j in group {
                    let l=t.lots[j]
                    if l.id==address.id {continue}
                    if kind == .hotMeal {
                        guard l.hasMeal(at:t.hour) else{continue}
                    }else{
                        guard let p=l.parcelItem,l.stock[p,default:0]>0,
                              (kind == .oversizeParcel)==l.bulkyGoods else{continue}
                    }
                    let distance=simd_distance(address.center,l.center)
                    guard distance>21,distance<=kind.reach else{continue}
                    let drivers=inService[l.id,default:0]+waiting[l.id,default:0]
                    let capacity=max(1,l.deliveryFleetLimit)
                    let pressure=Float(drivers)/Float(capacity)
                    let backlog=pressure*pressure*(kind == .oversizeParcel ? 535:kind == .hotMeal ? 115:210)
                        + (drivers>=capacity && kind == .hotMeal ? 163:0)
                    var roadPenalty:Float=0
                    if let g=graph,g.component[l.road] != g.component[address.road] {
                        if kind == .oversizeParcel || !t.couriers.autonomous {continue}
                        roadPenalty=580
                    }
                    let base=distance+hashF(seed &* 11983 &+ j)*134
                    let score=base+(l.district==address.district ? 0:86)+backlog+roadPenalty+doorstepCost(l.id)
                    if score<low {low=score;best=j}
                }
            }}
            if low<Float(max(0,d-1))*Self.cell {break}
        }
        return best
    }
    func contractor(_ type:RequestKind,shop:Lot,home:Lot,town t:Town,seed:Int)->Lot? {
        // The local shop or a designated carrier owns the job from placement
        // to receipt. A queue creates vacancies, never a fleet transfer.
        let direct=shop.duties.contains(type.duty)
        if type == .hotMeal {return direct ? shop:nil}
        if direct && (type == .oversizeParcel || hashF(seed &* 1199)<0.61) {return shop}
        let tile=Self.slot(shop.center)
        var best:Int?,low:Float=1150
        for y in -3...3 {for x in -3...3 {
            guard let region=hubs[tile+x+y*512] else{continue}
            for i in region {
                let site=t.lots[i]
                guard site.id != home.id,site.id != shop.id,site.civic.assign(home.district),site.duties.contains(type.duty),
                      !t.models(type.duty,at:site).isEmpty else{continue}
                if site.kind == .warehouse && type != .oversizeParcel {continue}
                if let g=graph,g.component[site.road] != g.component[shop.road] {continue}
                let d=distance(shop.center,site.center)+distance(site.center,home.center)*0.113+min(690,doorstepCost(site.id))
                if d<low {low=d;best=i}
            }
        }}
        return best.map{t.lots[$0]} ?? (direct ? shop:nil)
    }
}
extension DeliveryDesk {
    mutating func request(_ market:OrderMarket,town t:inout Town,people:Population) {
        guard active.count<Self.limit,!market.homes.isEmpty,!market.stock.isEmpty else{return}
        let hour=t.hour%24
        let lunch=hour==7 || hour==8 || (11...13).contains(hour) || (17...20).contains(hour)
        let day=(7...21).contains(hour)
        let dinner=meals && (lunch || hour>=20 || hour<2 && t.population>7000) && market.stock.contains(.hotMeal)
        let local=parcels && day && market.stock.contains(.localParcel)
        let bulk=parcels && day && market.stock.contains(.oversizeParcel)
        if !dinner && !local && !bulk {return}
        let count=min(Self.limit-active.count,20,max(1,t.population/(lunch ? 4500:14500)))
        let trials=min(108,max(5,count*5),market.homes.count*2)
        let start=t.hour &* 457 &+ serial &* 29
        var search=market
        var taken=0
        for k in 0..<trials where taken<count {
            let seed=start &+ k &* 619
            let index=(start+k)%market.homes.count
            let home=t.lots[market.homes[index]]
            let draw=hashF(seed &* 117)
            let kind:RequestKind
            if dinner && (draw<(lunch ? 0.73:0.39) || (!local && !bulk)) {kind = .hotMeal}
            else if bulk && (!local || hashF(seed+1)<0.219) {kind = .oversizeParcel}
            else if local {kind = .localParcel}
            else {continue}
            let offset=min(home.residents-1,Int(hashF(seed+13)*Float(home.residents)))
            var person:Resident?
            for j in 0..<min(5,home.residents) {
                guard let buyer=people.member(home.id,index:(offset+j)%home.residents),buyer.years>=16,buyer.savings>1300 else{continue}
                if active.contains(where:{$0.buyer==buyer.number && !$0.paid}){continue}
                person=buyer;break
            }
            guard let buyer=person,
                  let vendor=search.vendor(kind,near:home,town:t,seed:seed),
                  let issuer=search.contractor(kind,shop:t.lots[vendor],home:home,town:t,seed:seed) else{continue}
            if place(kind,buyer:buyer,home:home,vendor:vendor,provider:issuer,town:&t) != nil {
                search.reserve(t.lots[vendor].id,at:issuer.id);taken+=1
            }
        }
        if count>taken {balance.rejected+=count-taken}
    }
}
