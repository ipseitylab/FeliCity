import Foundation
import simd

enum RequestKind:String,Sendable,Codable,CaseIterable {
    case hotMeal,localParcel,oversizeParcel
    var duty:FleetDuty {
        switch self {case .hotMeal:.mealDuty;case .localParcel:.parcelDuty;case .oversizeParcel:.logisticsDuty}
    }
    var prep:Int {self == .hotMeal ? 1:2}
    var reach:Float {self == .hotMeal ? 1250:self == .localParcel ? 2490:3600}
}
enum OrderStage:String,Sendable,Codable {
    case packing,waitingForDriver,collecting,leavingShop,atDoor,returningToBase,orderComplete,orderVoid
}
enum DispatchIssue:String,Sendable,Codable {
    case notOnNetwork,baseClosed,crewBusy,noDriver,curbBlocked,noAllowedVehicle,weatherHold,customerMoved,cannotCollect,expiredMeal,failedJourney,staleParcel
}
struct PreparedFood:Sendable,Codable,Equatable {
    var product:Product
    var portions:Int
    var expires:Int
    var valid:Bool {product.edible && (0...16).contains(portions) && (0...51_000_000).contains(expires)}
    func canServe(_ item:Product,at hour:Int)->Bool {
        portions>0 && product==item && expires>=hour
    }
}
extension Product {
    var edible:Bool {
        switch self {case .bread,.preparedMeals,.food,.snacks,.beverage,.fish,.vegetables:true;default:false}
    }
    var portions:Int {self == .snacks || self == .beverage ? 16:self == .food ? 12:8}
}
struct DeliveryReceipt:Sendable,Codable,Equatable {
    let id,vehicle:Int
    let atDoor:Bool
    // Street seconds at unloading, independent of the next hourly close.
    var deliveredAt:Double?
}
struct HomeOrder:Sendable,Codable,Equatable,Identifiable {
    let id,buyer,shop,address,base:Int
    let purpose:RequestKind
    let item:Product
    let price,fee:Int64
    let placed,ready:Int
    var courier:Int=0
    var dropNumber:Int?
    var routeStops:Int?
    var vehicle:Int?
    var model:VehicleModel?
    var stage:OrderStage = .packing
    var problem:DispatchIssue?
    var dispatched:Double?
    var atDoor:Double?
    var closed:Int?
    var attempted=0
    var fraction:Float=0
    var gratuity:Int64=0
    var due:Int {ready+(purpose == .hotMeal ? 6:24)}
    var tripLimit:Double {purpose == .hotMeal ? 390:780}
    func timeout(at hour:Int,now:Double)->DispatchIssue? {
        guard !paid else{return nil}
        let stale:DispatchIssue=purpose == .hotMeal ? .expiredMeal:.staleParcel
        guard hour>=placed,ready>=placed,ready-placed<=purpose.prep else{return stale}
        guard vehicle != nil else{return hour>due ? stale:nil}
        guard let stamp=dispatched,stamp.isFinite,stamp>=0,now>=stamp-0.15 else{return stale}
        // Both clocks are persisted. Corrupt or abandoned trips cannot hold
        // a portion indefinitely, even if the street clock has been reset.
        return now-stamp>tripLimit || hour>due+Int(ceil(tripLimit/1.5)) ? stale:nil
    }
    var total:Int64 {price+fee}
    var paid:Bool {atDoor != nil}
    var holdsParcel:Bool {purpose != .hotMeal && !paid && stage != .orderVoid}
    var valid:Bool {
        [id,shop,address,base].allSatisfy{(1..<2_000_000_000).contains($0)} &&
        (1...Int(Int32.max)).contains(buyer) &&
        shop != address && price>0 && price<10_000_000 && (0...500_000).contains(fee) &&
        (0...51_000_000).contains(placed) && (placed...51_000_000).contains(ready) &&
        (1...8).contains(routeStops ?? 1) && (dropNumber ?? 1)>0 && (dropNumber ?? 1)<=(routeStops ?? 1) &&
        (0...1).contains(fraction) && (0...1000).contains(attempted) && (0...fee).contains(gratuity) &&
        (model.map{purpose.duty.choices.contains($0)} ?? true) && (0...1e10).contains(atDoor ?? 0) &&
        (0...1e10).contains(dispatched ?? 0) && (1..<Traffic.maxArchiveVehicleID).contains(vehicle ?? 1) &&
        (0...51_000_000).contains(closed ?? 0) && (0...Int(Int32.max)).contains(courier)
    }
}
struct DeliveryAccount:Sendable,Codable,Equatable {
    var accepted=0,delivered=0,meals=0,parcels=0,large=0,cancelled=0,discarded=0
    var expiredMeals:Int?
    var expiredParcels:Int?
    var lateMeals:Int?
    var byAir=0,byRobot=0,byRider=0,rejected=0,delayed=0
    var paid:Int64=0,merchants:Int64=0,carriers:Int64=0,earnings:Int64=0
    var seconds:Double=0
    var difference:Int64 {paid-merchants-carriers-earnings}
    var mean:Double {seconds/Double(max(1,delivered))}
    var valid:Bool {
        [accepted,delivered,meals,parcels,large,cancelled,discarded,byAir,byRobot,byRider,rejected,delayed].allSatisfy{(0...1_000_000_000_000).contains($0)}
        && (0...cancelled).contains(expiredMeals ?? 0) && (0...cancelled).contains(expiredParcels ?? 0)
        && (0...(expiredMeals ?? 0)).contains(lateMeals ?? 0)
        && [paid,merchants,carriers,earnings].allSatisfy{(0...300_000_000_000_000_000).contains($0)}
        && (0...1e16).contains(seconds) && difference==0 && delivered==meals+parcels+large
    }
}
struct DeliveryDesk:Sendable,Codable,Equatable {
    static let limit=384
    var active=[HomeOrder]()
    var history=[HomeOrder]()
    var balance=DeliveryAccount()
    var serial=1
    var meals=true,parcels=true,autonomous=true
    var mealFee=275,parcelFee=475
    var monthly=[Int]()
    var daily=0
    // Absent in older files. Do not append another empty day when a
    // midnight snapshot is reopened or the same settlement is retried.
    var lastDailyClose:Int?
    var valid:Bool {
        (1..<2_000_000_000).contains(serial) && active.count<=Self.limit && history.count<=48 &&
        (0...2500).contains(mealFee) && (0...3500).contains(parcelFee) && monthly.count<=30 &&
        (0...1_000_000_000_000).contains(daily) && monthly.allSatisfy{(0...1_000_000_000_000).contains($0)} &&
        (0...51_000_000).contains(lastDailyClose ?? 0) && (lastDailyClose ?? 0)%24==0 &&
        Set(active.map(\.id)+history.map(\.id)).count==active.count+history.count && balance.valid &&
        active.allSatisfy{$0.valid && $0.closed==nil && $0.id<serial && $0.stage != .orderComplete && $0.stage != .orderVoid} &&
        history.allSatisfy{$0.valid && $0.closed != nil && $0.id<serial && $0.stage==($0.paid ? .orderComplete:.orderVoid)}
    }
    var sealed:Int {active.reduce(0){$0+($1.holdsParcel ? 1:0)}}
    mutating func archive(_ order:HomeOrder,hour:Int) {
        var receipt=order
        receipt.closed=hour;receipt.stage=order.paid ? .orderComplete:.orderVoid
        history.append(receipt)
        if history.count>48 {history.removeFirst()}
    }
}
extension Town {
    var couriers:DeliveryDesk {orders ?? DeliveryDesk()}
    var deliveryBalanced:Bool {
        guard let orders else{return exchange.inDelivery ?? 0 == 0}
        return orders.balance.difference==0 && orders.sealed==(exchange.inDelivery ?? 0)
        && orders.balance.accepted==orders.balance.delivered+orders.balance.cancelled+orders.active.filter{!$0.paid}.count
    }
}
extension Lot {
    var menu:Product? {
        if kind == .leisure || kind == .hotel {return .food}
        return storefront && product.edible ? product:nil
    }
    func hasMeal(at hour:Int)->Bool {
        guard let item=menu else{return false}
        return stock[item,default:0]>0 || pantry?.canServe(item,at:hour)==true
    }
    var acceptsOrders:Bool {trading && inService && reliability>0.18 && workers>0 && enterprise?.solvent != false}
    var parcelItem:Product? {
        guard storefront || kind == .warehouse else{return nil}
        // Households can order consumer goods. Raw ore, fuel, chemicals,
        // and other process inputs remain in the industrial trade network.
        switch product {
        case .medicine,.paper,.textiles,.electronics,.smartphone,.furniture,.lumber:return product
        default:return nil
        }
    }
    var bulkyGoods:Bool {product == .furniture || product == .lumber}
    var loadingBays:Int {
        if kind == .servicePoint || kind == .post || kind == .postHub {return clamp(availableVehicles,1,16)}
        let extra=asset?.edition == .regional ? 2:asset?.edition == .district ? 1:0
        return clamp(1+workers/17+extra,1,12)
    }
}
