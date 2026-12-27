import Foundation

/// Integer cents. This is the breakdown of the very same purses used by the
/// clearing house. Neighbouring homes never report a firm's wholesale turnover
/// as local retail access.
struct DistrictShopping:Codable,Equatable,Sendable {
    var purse:Int64=0,local:Int64=0,foodBudget:Int64=0,groceries:Int64=0
    var outside:Int64 {purse-local}
    var capture:Float {purse>0 ? Float(local)/Float(purse):0}
    var foodShare:Float {foodBudget>0 ? Float(groceries)/Float(foodBudget):0}
    var valid:Bool {
        (0...100_000_000_000_000_000).contains(purse) && (0...purse).contains(local)
            && (0...purse).contains(foodBudget) && (0...min(local,foodBudget)).contains(groceries)
    }
}
/// Split the actual household expenditure by need and road component. Only
/// remote services can sell across a gap in the street network. Goods must
/// reach shop shelves before they can be charged to a household.
struct HouseholdMarket {
    enum Need:Int,CaseIterable {
        case groceries,durables,health,leisure,finance,media
        static func classify(_ l:Lot)->Self? {
            if l.product.professional {return nil}
            if l.storefront {
                if l.product.industrialOnly {return nil}
                switch l.product {
                case .smartphone,.electricCar,.autoService,.furniture,.electronics,.vehicle:return .durables
                case .medicine:return .health
                default:return .groceries
                }
            }
            if l.kind == .leisure || l.kind == .hotel {return .leisure}
            if l.product == .banking {return .finance}
            if l.product.digital {return .media}
            return nil
        }
        var remote:Bool {self == .finance || self == .media}
        func allocation(_ cash:Int64)->Int64 {
            switch self {
            case .durables:return cash*14/100
            case .health:return cash*7/100
            case .leisure:return cash*13/100
            case .finance:return cash*9/100
            case .media:return cash*15/100
            case .groceries:return cash-cash*14/100-cash*7/100-cash*13/100-cash*9/100-cash*15/100
            }
        }
    }
    struct Pocket:Hashable {
        let need:Need
        let district,network:Int
    }
    struct Share {
        var money:Int64=0,attraction:Int64=0
        var asking:Int64=0
        var opening:Int64=0,remaining:Int64=0
        func budget(for appeal:Int64)->Int64 {
            guard appeal>0,attraction>0,money>0 else{return 0}
            // The fraction is at most one. Only the product needs a
            // wider register to keep all cents before integer division.
            return Int64(Int128(money)*Int128(appeal)/Int128(max(appeal,attraction)))
        }
    }
    var clock=0
    var network=[Int:Int]()
    var sales=[Int:DistrictShopping]()
    private var pockets=[Pocket:Share]()
    var funding:Int64 {sales.values.reduce(0){$0+$1.purse}}
    var leakage:Int64 {sales.values.reduce(0){$0+$1.outside}}
    private func pocket(_ l:Lot,_ need:Need)->Pocket {
        Pocket(need:need,district:l.district,network:need.remote ? 0:(network[l.road] ?? -l.road))
    }
    private static func reach(_ l:Lot,_ category:Need)->Int64 {
        guard l.active,l.reliability>0.1,l.enterprise?.solvent != false,l.workers>0 else{return 0}
        let connected=category.remote ? l.delivery?.businessAccess ?? 1:1
        if connected<0.18 {return 0}
        let price=l.enterprise?.perUnit ?? 1.86
        let value=l.staffedCapacity*(0.5+l.quality)*connected*clamp(1.86/price,0.65,1.38)
        let acceptsPay=l.supportService == .mobileSettlement && l.hasSubscription
        return Int64(max(1,Int(value*(acceptsPay ? 1.13:1))))
    }
    mutating func enroll(_ l:Lot,actual:Bool,includeSeller:Bool=true) {
        if l.housing>0 {
            let cash=actual ? l.settlement?.consumption ?? 0:Int64(l.residents)*106
            let d=l.district
            sales[d,default:DistrictShopping()].purse+=cash
            sales[d]?.foodBudget+=Need.groceries.allocation(cash)
            if cash>0 {
                for need in Need.allCases {
                    let key=pocket(l,need)
                    pockets[key,default:Share()].money+=need.allocation(cash)
                }
            }
        }
        if includeSeller,l.trading,let need=Need.classify(l) {
            let key=pocket(l,need)
            pockets[key,default:Share()].attraction+=Self.reach(l,need)
        }
    }
    // Aggregate only what can actually be sold in this hour. In particular
    // an empty shelf is not an alternative for the first customer in line.
    mutating func offer(_ l:Lot,price:Int64,quantity:Int) {
        guard quantity>0,let need=Need.classify(l) else{return}
        let appeal=Self.reach(l,need)
        guard appeal>0 else{return}
        let key=pocket(l,need)
        guard var share=pockets[key],share.money>0 else{return}
        share.attraction+=appeal
        share.asking+=price*Int64(quantity)
        share.remaining=share.asking
        share.opening=share.money
        pockets[key]=share
    }
    // A sealed bid for the available baskets in a connected local market.
    // All sellers see the same pressure, including the last in the rotation.
    // Beyond the reservation price residents take their money outside.
    func clearingPrice(_ l:Lot,ask:Int64)->Int64 {
        guard let need=Need.classify(l),!need.remote,
            let group=pockets[pocket(l,need)],group.asking>0,group.opening>group.asking else{return ask}
        let bid=Int128(ask)*Int128(group.opening)/Int128(group.asking)
        return Int64(min(Int128(ask)*8,bid,Int128(Int64.max)))
    }
    mutating func allocate(_ l:Lot,price:Int64,stock:Int,capacity:Int)->(sold:Int,missed:Int) {
        guard let need=Need.classify(l) else{return (0,0)}
        let group=pocket(l,need)
        let appeal=Self.reach(l,need)
        guard appeal>0,var share=pockets[group],share.attraction>0 else{return (0,0)}
        var budget=share.budget(for:appeal)
        if share.remaining>0,share.opening<share.asking {
            // Reallocate demand that a lightly stocked shop cannot serve.
            // Keep a quarter of each bid sensitive to quality and access.
            let value=min(share.remaining,price*Int64(min(stock,capacity)))
            let available=Int64(Int128(share.money)*Int128(value)/Int128(share.remaining))
            budget=available+(budget-available)/4
            share.remaining-=value
        }
        share.attraction=max(0,share.attraction-appeal)
        let unit=max(1,price)
        var items=budget/unit
        let fraction=Float(budget%unit)/Float(unit)
        if hashF(l.id &* 2099+clock &* 7177)<fraction {items+=1}
        // On a clearing bid all listed stock is covered by the opening
        // purse. In a buyers' market retain price/quality competition.
        if !need.remote,share.asking>0,share.asking<=share.opening {
            items=max(items,Int64(min(stock,capacity)))
        }
        let requested=Int(min(items,share.money/unit))
        let count=min(stock,capacity,requested)
        let charge=Int64(count)*unit
        share.money-=charge
        pockets[group]=share
        if count>0 {
            sales[l.district]?.local+=charge
            if need == .groceries {sales[l.district]?.groceries+=charge}
        }
        return (count,requested-count)
    }
}
