import Foundation
import simd
import FelicityContracts

private extension Lot {
    func canBookDeliveryCost(_ item:Product)->Bool {
        (pendingStockValue ?? 0)>=item.value-1_000_000_000_000
    }
}

extension DeliveryDesk {
    /// Reserve a sealed parcel or one individual portion. A new batch of
    /// cooked food consumes exactly one wholesale unit, even across saves.
    mutating func place(_ kind:RequestKind,buyer:Resident,home:Lot,vendor:Int,provider:Lot,
                        town t:inout Town)->Int? {
        guard t.lots.indices.contains(vendor),(0..<50_000_000).contains(t.hour),
              (0...2500).contains(mealFee),(0...3500).contains(parcelFee) else{return nil}
        let seller=t.lots[vendor]
        let meal=kind == .hotMeal
        guard (1..<1_999_999_998).contains(serial),active.count<Self.limit,home.id==buyer.home,home.id != seller.id,
              balance.accepted<1_000_000_000_000,
              buyer.years>=16,seller.acceptsOrders,provider.inService,provider.duties.contains(kind.duty),
              !active.contains(where:{$0.buyer==buyer.number && !$0.paid}),
              let item=meal ? seller.menu:seller.parcelItem else{return nil}
        let distance=simd_distance(home.center,seller.center)
        guard distance<=kind.reach else{return nil}
        let price=t.exchange.price(item)
        guard (1...100_000_000).contains(price) else{return nil}
        let value=meal ? max(100,price*133/100/Int64(item.portions)):price*(kind == .localParcel ? 121:113)/100
        let surcharge=Int(distance/175)*(kind == .oversizeParcel ? 47:18)
        let serviceCharge=Int64((meal ? mealFee:parcelFee)+surcharge+(kind == .oversizeParcel ? 1450:0))
        let order=HomeOrder(id:serial,buyer:buyer.number,shop:seller.id,address:home.id,base:provider.id,
                            purpose:kind,item:item,price:value,fee:serviceCharge,placed:t.hour,ready:t.hour+kind.prep)
        // A wholesale quote can be larger than a representable retail
        // order. Validate the final price before reserving any inventory.
        guard order.valid,buyer.savings>=order.total+75 else{return nil}
        if meal {
            var batch=seller.pantry
            var discarded=0
            if let opened=batch,!opened.canServe(item,at:t.hour) {
                guard opened.valid else{return nil}
                discarded=opened.portions
                batch=nil
            }
            if batch==nil {
                // A rejected order leaves the old batch and its statistics
                // intact. Only a successful replacement discards it once.
                guard seller.stock[item,default:0]>0,t.exchange.consumed<Int.max/16,
                      seller.canBookDeliveryCost(item),
                      balance.discarded<=1_000_000_000_000-discarded else{return nil}
                balance.discarded+=discarded
                batch=PreparedFood(product:item,portions:item.portions,expires:t.hour+9)
                t.lots[vendor].changeUnsettledStock(item,by: -1)
                t.lots[vendor].inventory=max(0,seller.inventory-1)
                t.exchange.consumed+=1
            }
            batch?.portions-=1
            t.lots[vendor].pantry=batch
        }else{
            guard seller.stock[item,default:0]>0,(t.exchange.inDelivery ?? 0)<Self.limit else{return nil}
            t.lots[vendor].stock[item,default:0]-=1
            t.lots[vendor].inventory=max(0,seller.inventory-1)
            t.exchange.inDelivery=(t.exchange.inDelivery ?? 0)+1
        }
        serial+=1;active.append(order);balance.accepted+=1
        return order.id
    }
    private mutating func void(_ ticket:inout HomeOrder,reason:DispatchIssue,seller:Int?,town t:inout Town) {
        guard !ticket.paid else{return}
        if ticket.holdsParcel {
            t.exchange.inDelivery=(t.exchange.inDelivery ?? 0)-1
            if let i=seller {
                t.lots[i].stock[ticket.item,default:0]+=1
                t.lots[i].inventory+=1
            }else{t.exchange.loss+=1}
        }else{balance.discarded+=1}
        ticket.problem=reason;ticket.stage = .orderVoid
        balance.cancelled+=1
        if reason == .expiredMeal {
            balance.expiredMeals=(balance.expiredMeals ?? 0)+1
            if ticket.vehicle != nil {balance.lateMeals=(balance.lateMeals ?? 0)+1}
        }else if reason == .staleParcel {balance.expiredParcels=(balance.expiredParcels ?? 0)+1}
    }
    private mutating func confirm(_ ticket:inout HomeOrder,now:Double,seller:Int,carrier:Int?,town t:inout Town,
                                  people:inout Population)->Bool {
        guard !ticket.paid,ticket.valid,(0...1e10).contains(now),daily<1_000_000_000_000,
              people.find(ticket.buyer) != nil else{return false}
        let partner=ticket.courier
        let wages:Int64=partner>0 && people.find(partner) != nil ? ticket.fee*74/100:0
        // buyer debit = seller price + courier wage + residual fee.
        // The same shop can receive both the price and the fee. Check the
        // combined credit and every posting before touching either account.
        let revenue=ticket.fee-wages
        var payee:Int?=seller
        if let carrier {
            if t.lots[carrier].trading {payee=carrier}
            else if t.lots[carrier].kind.category==3 {payee=nil}
        }
        let cap:Int64=1_000_000_000_000
        let sellerCredit=ticket.price+(payee==seller ? revenue:0)
        guard (t.lots[seller].doorstepSales ?? 0)<=cap-sellerCredit else{return false}
        if let payee,payee != seller,(t.lots[payee].doorstepSales ?? 0)>cap-revenue {return false}
        if payee==nil,t.roadIncome>Int64.max/256-revenue {return false}
        if ticket.holdsParcel {
            guard (t.exchange.inDelivery ?? 0)>0,t.exchange.consumed<Int.max/16,
                  t.lots[seller].canBookDeliveryCost(ticket.item) else{return false}
        }
        var next=balance
        next.paid+=ticket.total;next.earnings+=wages;next.merchants+=ticket.price;next.carriers+=revenue
        next.delivered+=1
        next.seconds+=max(0,now-(ticket.dispatched ?? now))
        switch ticket.purpose {
        case .hotMeal:next.meals+=1
        case .localParcel:next.parcels+=1
        case .oversizeParcel:next.large+=1
        }
        if let model=ticket.model {
            if model.aerial {next.byAir+=1}
            if model == .deliveryBot {next.byRobot+=1}
            if model == .courierMoto || model == .courierScooter {next.byRider+=1}
        }
        guard next.valid else{return false}
        guard people.payOrder(buyer:ticket.buyer,courier:wages>0 ? partner:0,total:ticket.total,wage:wages,on:t.day,
                              meal:ticket.purpose == .hotMeal) else{return false}
        t.lots[seller].doorstepSales=(t.lots[seller].doorstepSales ?? 0)+sellerCredit
        if let payee,payee != seller {
            t.lots[payee].doorstepSales=(t.lots[payee].doorstepSales ?? 0)+revenue
        }else if payee==nil {t.roadIncome+=revenue}
        if ticket.holdsParcel {
            // Packing moved the unit into transit. Its book value remains
            // with the seller until payment, so a return costs nothing.
            t.lots[seller].pendingStockValue=(t.lots[seller].pendingStockValue ?? 0)-ticket.item.value
            t.exchange.inDelivery=(t.exchange.inDelivery ?? 0)-1
            t.exchange.consumed+=1
        }
        ticket.atDoor=now;ticket.gratuity=wages;ticket.stage = .atDoor;ticket.problem=nil
        balance=next;daily+=1
        return true
    }
    mutating func collect(town t:inout Town,people:inout Population,traffic:inout Traffic) {
        if t.hour%24==0,lastDailyClose != t.hour {
            lastDailyClose=t.hour
            monthly.append(daily);daily=0
            if monthly.count>30 {monthly.removeFirst()}
        }
        defer {traffic.handoffs=nil}
        if active.isEmpty {return}
        let moment=traffic.simulationTime
        let sites=Dictionary(uniqueKeysWithValues:t.lots.indices.map{(t.lots[$0].id,$0)})
        var vehicles=[Int:Int](),finished=[Int:DeliveryReceipt]()
        for i in traffic.running.indices {
            if let state=traffic.running[i].driver,let order=state.deliveryID {
                vehicles[order]=i
                for item in state.consignments ?? [] {vehicles[item.order]=i}
            }
        }
        for r in traffic.handoffs ?? [] {finished[r.id]=r}
        var keep=[HomeOrder](),cancelled=[Int:Int]()
        keep.reserveCapacity(active.count)
        for var job in active {
            let seller=sites[job.shop],carrier=sites[job.base]
            let response=finished[job.id]
            let index=vehicles[job.id]
            let vehicle=index.map{traffic.running[$0]}
            let state=vehicle?.driver
            let dropped=state != nil && state?.id==job.vehicle && (state?.stopIndex ?? 0)>=(state?.drop(job.id) ?? Int.max)
            let receipt=dropped || response != nil && response?.vehicle==job.vehicle && response?.atDoor==true
            var cancel:DispatchIssue?
            if !job.paid {
                // A completed stop is final even if the seller closes before
                // the hourly settlement. Legacy receipts have no street time.
                let deliveredAt=response?.vehicle==job.vehicle ? response?.deliveredAt:nil
                let timestamp=receipt ? (deliveredAt ?? moment):moment
                if let expired=job.timeout(at:t.hour,now:timestamp){cancel=expired}
                else if receipt,let seller {
                    if !confirm(&job,now:timestamp,seller:seller,carrier:carrier,town:&t,people:&people){cancel = .cannotCollect}
                }
                else if seller==nil || carrier==nil || seller.map({!t.lots[$0].trading})==true {cancel = .baseClosed}
                else if sites[job.address]==nil || people.find(job.buyer)==nil {cancel = .customerMoved}
                else if job.vehicle != nil && (state==nil || state?.id != job.vehicle) {cancel = .failedJourney}
            }
            if let cancel {
                void(&job,reason:cancel,seller:seller,town:&t)
                if let index,let state,state.id==job.vehicle {cancelled[state.id]=index}
                if cancel != .expiredMeal {archive(job,hour:t.hour)}
            }else if let m=vehicle,let state {
                if job.paid && moment-(job.atDoor ?? moment)>job.tripLimit {
                    archive(job,hour:t.hour);continue
                }
                job.fraction=clamp(m.distance/max(0.1,m.length),0,1)
                if job.paid {job.stage=state.dwell>0 ? .atDoor:.returningToBase}
                else{job.stage=state.stopIndex+1<(state.unloading ?? 1) ? .collecting:.leavingShop}
                keep.append(job)
            }else if job.paid {job.fraction=1;archive(job,hour:t.hour)}
            else{keep.append(job)}
        }
        if !cancelled.isEmpty {
            for job in keep {
                if let id=job.vehicle {cancelled[id]=nil}
            }
            for i in cancelled.values {
                // Keep the original path and final garage approach. Voided orders
                // must neither bill nor generate a second arrival on the way back.
                traffic.running[i].driver?.emptyReturn=true
                traffic.running[i].stops.removeAll()
                traffic.running[i].stopMetres=nil
            }
        }
        active=keep
    }
}
extension City {
    mutating func settleOrders(){
        guard var desk=town.orders else{return}
        town.orders=nil
        desk.collect(town:&town,people:&people,traffic:&traffic)
        town.orders=desk
    }
}
