import Foundation
import simd

/// A price estimate in the game's currency, per square metre. Components are
/// changes to the baseline index and can be displayed without recomputing rents.
struct ParcelValue:Sendable {
    let ground,access,services,occupancy,burden:Float
    init(_ field:EcologyCell,lot:Lot?=nil,catchment c:Catchment=Catchment()) {
        ground=0.18+0.52*field.amenity.x+0.15*field.amenity.y
        let station=min(1,c.station)
        access=0.16*station+0.044*field.amenity.z+(c.shop>0 ? 0.035:0)
        let social=min(1,(c.care+c.safety+c.education+c.fire)*0.32)
        services=0.17*social+0.092*min(1,c.park)
        if let l=lot {
            let used=l.housing>0 ? Float(l.residents)/Float(l.housing):Float(l.workers)/Float(max(l.jobs,1))
            occupancy=0.14*(clamp(used,0,1)-0.56)+0.12*(l.quality-0.5)+0.032*Float(l.level-1)
        }else{occupancy=0}
        let intensity=field.pollution.x*0.26+field.pollution.y*0.19+field.pollution.z*0.12
        let nuisance=0.13*min(1,field.climate.x*1.5)+0.16*field.climate.w
        burden=min(0.63,intensity+nuisance+(lot?.damaged==true ? 0.29:0))
    }
    var index:Float {clamp(ground+access+services+occupancy-burden,0.08,2.25)}
    var price:Int {Int((index*3600).rounded())}
    var shade:Float {clamp((index-0.3)/1.08,0,1)}
}
extension Town {
    func price(at i:Int)->ParcelValue {
        let l=lots[i]
        let catchment=services.flatMap{$0.values.indices.contains(i) ? $0.values[i]:nil} ?? Catchment()
        return ParcelValue(environment.local(l.center),lot:l,catchment:catchment)
    }
}
extension Lot {
    var supplyHealth:Float {
        guard active,enterprise?.solvent != false else{return 0}
        guard let f=enterprise else{return reliability}
        let filled=f.orders==0 ? 1:min(1,Float(f.fulfilled)/Float(f.orders))
        let missed=f.missed ?? 0
        let retained=1-Float(missed)/Float(max(1,(f.counter ?? 0)+missed))
        let shelf:Float=storefront && stock[product,default:0]==0 ? 0.45:1
        return min(1,(0.45*filled+0.27*retained+0.28*min(1,f.throughput))*reliability*shelf)
    }
}
extension Town {
    func neighbourhoodShop(_ i:Int)->Int? {
        guard let services,services.values.indices.contains(i) else{return nil}
        let id=services.values[i].shop
        return id>0 ? lots.firstIndex(where:{$0.id==id}):nil
    }
    func provisionRating(at i:Int)->Float {
        let l=lots[i]
        if l.housing==0 {return l.supplyHealth}
        let shop=services.flatMap{$0.values.indices.contains(i) ? $0.values[i].shop:nil}
        let district=exchange.posted?.districtSales?[l.district]
        let retention=district?.capture ?? 0.5
        let staple=district?.foodShare ?? 0.5
        let access:Float=shop==nil ? 0.5:shop==0 ? 0:1
        let home=(retention*0.49+staple*0.31+access*0.20)*l.reliability
        return l.trading ? (l.supplyHealth+home)*0.5:home
    }
}
extension EcologyCell {
    var healthy:Float {
        let risk=0.78*pollution.x+0.44*pollution.y+0.39*pollution.z+0.14*climate.x
        return 1/(1+4.2*risk)
    }
}

