import Foundation
import simd

private struct TradeBook {
    var firms:[Enterprise]
    var initial:[Int64]
    var totals=BusinessAudit()
    var prices=[Product:Quotation]()
    var market=HouseholdMarket()
    // Public buyers share a small daily contract by road component.
    // They do not compete with household shopping budgets.
    var institutions=[Int:[Product:Int]]()
    var handling=Fulfilment()
    // Landlords' maintenance allowance is part of rent already collected.
    // It is neither a second household charge nor a municipal purchase.
    struct Area:Hashable {let district:Int,network:Int}
    var maintenance=[Area:Int64]()
    var queued=[Int:Int]()
    let desk:TradeConditions
    init(_ lots:[Lot],conditions c:TradeConditions,quotes:[Product:Quotation]?,graph:StreetGraph) {
        desk=c;market.clock=c.hour;market.network=graph.component
        if c.actual {totals.publicPayroll+=c.stationPayroll}
        firms=Array(repeating:Enterprise(),count:lots.count);initial=Array(repeating:0,count:lots.count)
        for item in Product.allCases {
            var q=Quotation(price:quotes?[item]?.price ?? item.value)
            q.pressure=quotes?[item]?.pressure ?? 0
            prices[item]=q
        }
        for i in lots.indices {
            let l=lots[i]
            market.enroll(l,actual:c.actual,includeSeller:false)
            if c.actual,l.housing>0,let rent=l.settlement?.rent,rent>=4,
               let connection=graph.component[l.road] {
                let key=Area(district:l.district,network:connection)
                maintenance[key,default:0]+=rent/4
                totals.repairBudget=(totals.repairBudget ?? 0)+rent/4
            }
            if (l.kind == .hospital || l.kind == .clinic),l.inService,l.reliability>0.2,
               c.hour>=l.born+3,c.hour%24==l.id%24,let area=graph.component[l.road] {
                let units=l.kind == .hospital ? 3:1
                for product in [Product.novelDrug,.biologicDrug,.medicalDevice] {
                    institutions[area,default:[:]][product,default:0]+=units
                    prices[product]?.wanted+=units
                }
            }
            if l.industry == .policyInstitute,l.active,c.hour%24==l.id%24,let area=graph.component[l.road] {
                let demand=min(18,l.workers/6)
                institutions[area,default:[:]][.policyAdvice,default:0]+=demand
                prices[.policyAdvice]?.wanted+=demand
            }
            if l.trading {
                initial[i]=l.carryingValue()-(l.pendingStockValue ?? 0)
                // Check-ins and launches consume stock before trade. Restore
                // only its opening book value so the sale also retires the asset.
                if let revenue=l.visitorSales {
                    if l.industry == .spaceport {
                        let missions=revenue/Product.launchService.value
                        initial[i]+=missions*Product.launchService.value
                        prices[.launchService]?.sold+=Int(missions)
                    }else if let stay=l.lodging,stay.gross>0 {
                        let nights=stay.gross/Int64(stay.quote*100)
                        initial[i]+=nights*Product.rooms.value
                        prices[.rooms]?.sold+=Int(nights)
                    }
                }
                firms[i]=l.enterprise ?? Enterprise()
                firms[i].begin(l,c)
                if c.actual,l.isBuffer,l.active,firms[i].solvent {handling.register(i,l,network:graph.component[l.road] ?? -l.road)}
            }else if c.actual {totals.publicPayroll+=l.settlement?.payroll ?? 0}
        }
        totals.shoppers=market.funding
    }
    static func code(_ address:Int,_ product:Product)->Int{(address<<8)+product.index}
    mutating func enqueue(_ leg:Shipment){
        let slot=Self.code(leg.destination>0 ? leg.destination:-leg.source,leg.item)
        queued[slot,default:0]+=leg.amount
    }
    // Transfer inventory to the seller's in-transit account. The closing
    // stock used by finish() is on-site only, so offset its delta until a
    // receipt or return releases the consignment.
    mutating func dispatch(_ i:Int,_ item:Product,_ count:Int,lots:inout [Lot]) {
        lots[i].stock[item,default:0]-=count
        initial[i]-=Int64(count)*item.value
        firms[i].dispatched=(firms[i].dispatched ?? 0)+count
    }
    mutating func deliver(_ cargo:Shipment,supplier:Int?,buyer:Int?,lots:inout [Lot],policy:FreightPolicy) {
        let value=cargo.invoice ?? 0
        let n=cargo.amount
        let toll=Int64(cargo.journey?.toll ?? 0)
        let metres=Int64(cargo.journey?.metres ?? 0)
        let fee=(metres*Int64(policy.transportRate)/100+Int64(n*17))*(cargo.item.digital ? 0:1)+toll
        if let i=buyer {
            lots[i].stock[cargo.item,default:0]+=n
            firms[i].received=(firms[i].received ?? 0)+n
        }
        if !cargo.prepaid {
            if let client=buyer ?? supplier,!cargo.item.digital,!lots[client].isBuffer {
                handling.handle(district:lots[client].district,network:market.network[lots[client].road] ?? -lots[client].road,
                                client:client,units:n,value:value,accounts:&firms)
            }
            if let a=supplier,let b=buyer {
                firms[a].ledger.local+=value;firms[b].ledger.materials+=value
                firms[b].ledger.shipping+=fee
            } else if let a=supplier {
                let duty=value*Int64(policy.exportDuty)/100
                firms[a].ledger.outside+=value;firms[a].ledger.shipping+=fee+duty
                totals.duty+=duty;prices[cargo.item]?.outbound+=n
            } else if let b=buyer {
                let duty=value*Int64(policy.tariff)/100
                firms[b].ledger.imports+=value;firms[b].ledger.shipping+=fee+duty
                totals.duty+=duty;prices[cargo.item]?.inbound+=n
            }
            totals.tolls+=toll
        }
        totals.deliveries+=1
    }
    mutating func finish(_ lots:inout [Lot]) {
        totals.outsideShopping=market.leakage;totals.districtSales=market.sales
        handling.distribute(&firms)
        for i in lots.indices where lots[i].trading {
            lots[i].inventory=lots[i].stock.values.reduce(0,+)
            let skill=lots[i].skill,value=lots[i].carryingValue()-initial[i]
            let effect=firms[i].settle(&lots[i],conditions:desk,skill:skill,closingAssets:value)
            let record=firms[i]
            if effect || (lots[i].enterprise?.solvent ?? true) != record.solvent {totals.altered=true}
            totals.add(record.ledger)
            totals.staff+=lots[i].workers;totals.lines+=1
            if !record.solvent {totals.insolvent+=1}
            if record.ledger.investment>0 {totals.startups+=1}
            lots[i].enterprise=record;lots[i].visitorSales=nil;lots[i].doorstepSales=nil
            lots[i].pendingStockValue=nil
        }
        for p in Product.allCases {prices[p]?.close(p)}
    }
}

extension Commerce {
    private mutating func deliveries(_ lots:inout [Lot],desk:ShippingDesk,accounts b:inout TradeBook) {
        let clock=desk.calendar.hour
        var pending=[Shipment]();pending.reserveCapacity(incoming.count)
        for var f in incoming {
            let a=desk.indices[f.source],d=desk.indices[f.destination]
            let removed=(a==nil && f.source>0) || (d==nil && f.destination>0)
            let incompatible=(a.map{!lots[$0].trading} ?? false) || (d.map{!lots[$0].trading} ?? false)
            let available=d.map{lots[$0].active && b.firms[$0].solvent} ?? true
            var abort=removed || incompatible || f.status == .returning
            var arrived=f.status == .received
            if let ticket=f.air,ticket.stage.waitsForAircraft {
                // A disabled route stops accepting waybills immediately. A
                // flight in the air keeps custody through its scheduled return.
                if !ticket.stage.aboard && clock-(f.created ?? clock)>720 {abort=true}
                if ticket.stage.aboard || !abort {pending.append(f);b.enqueue(f);continue}
            }
            if let note=f.sea,note.offshore {
                // No land-side cancellation can confiscate freight already
                // aboard. Wait for a signed berth hand-off before settlement.
                let afloat=note.stage.aboard || note.stage == .yardLift
                if !afloat && clock-(f.created ?? clock)>=96 {abort=true}
                if afloat || !abort {
                    pending.append(f);b.enqueue(f);continue
                }
            }
            if !abort && !arrived && f.status != .hauling {
                if f.prepaid {arrived=clock>=f.due}
                else {
                    let terminal=f.port.flatMap{desk.calendar.portals[$0]}
                    let from=a.map{desk.stations[$0]} ?? terminal ?? -1
                    let to=d.map{desk.stations[$0]} ?? terminal ?? -1
                    let enabled=f.port==nil || desk.gates.contains{$0.link.id==f.port}
                    if !(f.journey?.open(desk.calendar.roads.flows,fuel:desk.mask(a)) ?? false) || desk.mask(a) == .max,!f.item.digital {
                        f.journey=desk.connection(from,to,seller:a)
                        if let route=f.journey {
                            f.secondsLeft=route.seconds+240;b.totals.rebooked+=1
                        }
                    }
                    let online=f.item.digital && a.map{lots[$0].delivery?.businessAccess ?? 1>0.2} != false
                        && d.map{lots[$0].delivery?.businessAccess ?? 1>0.2} != false
                    if available && enabled && (f.journey != nil || online) {
                        let remaining=max(0,(f.secondsLeft ?? f.journey?.seconds ?? 0)-3600)
                        let duration=max(1,(f.journey?.seconds ?? 0)+1200)
                        f.secondsLeft=remaining;f.progress=clamp(1-remaining/duration,0,1)
                        f.state = .inMotion;arrived=remaining<=0
                    }else{
                        f.waiting=(f.waiting ?? 0)+1;f.state = .held
                        b.totals.interrupted+=1;abort=(f.waiting ?? 0)>=8
                    }
                }
            }
            if arrived && !abort && f.air?.stage == .toAirport {
                f.air?.stage = .exportShed;f.progress=1;f.state = .held;f.vehicle=nil
                pending.append(f);b.enqueue(f);continue
            }
            if arrived && !abort && f.sea?.stage == .toPort {
                f.sea?.stage = .quayside;f.progress=1;f.state = .held
                pending.append(f);b.enqueue(f);continue
            }
            if (abort || arrived),f.sellerOwned==true,let i=a {
                b.initial[i]+=Int64(f.amount)*f.item.value
            }
            if abort {
                if let i=a,lots[i].trading {lots[i].stock[f.item,default:0]+=f.amount}
                else{loss+=f.amount}
                b.totals.returned+=1
            }else if arrived {
                b.deliver(f,supplier:a,buyer:d,lots:&lots,policy:desk.policy)
                if f.destination==0 {exported+=f.amount}
            }else{pending.append(f);b.enqueue(f)}
        }
        incoming=pending
    }
    private mutating func order(_ item:Product,_ amount:Int,from:Int,to:Int,route:HaulPath?,price:Int64,portal:Int?=nil,sea:SeaNote?=nil,air:AirWaybill?=nil,accounts b:inout TradeBook) {
        let now=b.desk.hour,id=serial ?? 1
        serial=id+1
        let loading:Float=item.digital ? 3:Float(600+Int(hashF(id &* 1877)*1850))
        let seconds=(route?.seconds ?? 0)+loading
        let due=now+max(1,Int(ceil(seconds/3600)))
        let consignment=Shipment(source:from,destination:to,amount:amount,item:item,due:due,serial:id,journey:route,
                           state:.loading,created:now,secondsLeft:seconds,progress:0,invoice:Int64(amount)*price,port:portal,sea:sea,air:air,sellerOwned:from>0 ? true:nil)
        shipped+=amount;incoming.append(consignment);b.enqueue(consignment)
    }
    private mutating func buy(_ request:CargoOrder,_ lots:inout [Lot],graph:StreetGraph,
                              desk:inout ShippingDesk,accounts b:inout TradeBook,offers:inout OfferIndex) {
        let i=request.site,l=lots[i],need=request.item
        let policy=desk.policy
        let price=b.prices[need]!.price
        let required=l.supportService != need
        b.prices[need]?.wanted+=request.wanted
        var placed=0
        defer {
            let shortage=request.wanted-placed
            b.prices[need]?.shortage+=shortage
            if required {
                b.firms[i].orders+=request.wanted
                b.firms[i].fulfilled+=placed
                b.firms[i].lostSales+=shortage
            }
        }
        if incoming.count>=capacity {return}
        let candidates=offers.candidates(for:request,lots:lots,streets:graph,policy:policy)
        var bids=[(index:Int,path:HaulPath?,price:Float)]()
        for k in candidates {
            let digital=need.digital
            if digital && (lots[k].delivery?.businessAccess ?? 1)<0.18 {continue}
            let route=digital ? nil:desk.connection(desk.stations[k],desk.stations[i],seller:k)
            guard route != nil || digital else{continue}
            let seconds=(route?.seconds ?? 2)+Float(route?.toll ?? 0)*0.59
            let boundary:Float=lots[k].district==l.district ? 0:l.procurement == .districtContracts ? 410:policy.localFirst ? 65:0
            let n=offers.units(need,at:k)
            let preferred=l.owner>0 && lots[k].owner==l.owner
            let score=(seconds+boundary+Float(max(0,request.wanted-n))*8)*(preferred ? 0.72:1)
            bids.append((k,route,lots[k].product != need ? score*0.65:score))
            if (l.owner==0 || preferred) && score<35 && n>=request.wanted {break}
        }
        // A partly stocked warehouse can share an order with another plant.
        // Bound fan-out so a nearly empty shelf cannot spawn dozens of trucks.
        bids.sort{$0.price==$1.price ? $0.index<$1.index:$0.price<$1.price}
        for bid in bids.prefix(3) {
            if placed==request.wanted || incoming.count>=capacity {return}
            let k=bid.index
            let count=min(offers.units(need,at:k),request.wanted-placed)
            guard count>0 else{continue}
            b.dispatch(k,need,count,lots:&lots)
            offers.ship(need,count:count,from:k)
            b.prices[need]?.sold+=count
            placed+=count
            let quoted=lots[k].product != need ? price*73/100:lots[k].isBuffer ? price*106/100:l.isBuffer ? price*94/100:price
            order(need,count,from:lots[k].id,to:l.id,route:bid.path,price:quoted,accounts:&b)
        }
        if placed<request.wanted,incoming.count<capacity,imports,!need.professional,l.procurement != .cityMakers,
           let (k,route)=desk.gateway(graph,site:i,outward:false,item:need) {
            var count=min(desk.gates[k].inbound,request.wanted-placed)
            let note=desk.gates[k].book(need,count:&count,outward:false)
            let air=desk.gates[k].bookAir(need,count:&count,outward:false)
            guard count>0 else{return}
            desk.gates[k].inbound-=count;desk.gates[k].link.lastIn+=count
            imported+=count;placed+=count
            order(need,count,from:0,to:l.id,route:route,price:need.value*108/100,portal:desk.gates[k].link.id,sea:note,air:air,accounts:&b)
        }
    }
}
extension Commerce {
    private func limit(_ l:Lot,firm:Enterprise,settings:TradeConditions,network:IndustryNetwork)->Int {
        if !l.active || l.reliability<0.1 || l.workers<=0 || !firm.solvent{return 0}
        let base=Float(max(0,l.workers-l.deliveryStaff)*max(1,l.level))/12
        let assisted=l.supportService == .foundationModel && l.hasSubscription
        // A staffed rack supplies parallel clients. Running out of cards,
        // power, network service or technicians still stops the rack.
        let computing=l.industry == .cloudDistrict && l.product == .cloudCompute
        if computing && l.dataReadiness<0.1 {return 0}
        let rack:Float=computing ? 3*l.dataReadiness:1
        let factor=network.efficiency(l,hour:settings.hour)*(assisted ? 1.16:1)*rack
        if !settings.actual{return max(1,Int(base*factor))}
        let signal=l.delivery?.businessAccess ?? 1
        let utility=l.reliability*(l.product.digital ? 0.42+0.58*signal:0.92+0.08*signal)
        let education=max(0.45,1-max(0,0.22*Float(l.skill)-firm.skills)*0.82)
        let tech=min(1.74,0.8+0.18*Float(l.level))
        var rate=l.staffedCapacity/11*education*utility*tech*l.specializationGain
        if l.kind == .works {rate*=l.process.productivity(skills:firm.skills)}
        rate*=settings.geology?.productivity(l.product,at:l.center) ?? settings.deposits.productivity(l.product,at:l.center)
        if !computing,let license=l.license,license.branch.utilities.z>2 {rate*=0.42+0.58*signal}
        if l.product == .vegetables || l.product == .grain || l.product == .cotton {
            let climate=cos(Float(settings.month-6)*Float.pi/6)
            rate*=0.78+0.33*climate
        }
        if l.precinct.resource==l.product {
            let rank=settings.precinctRanks[l.precinct] ?? 1
            rate*=1.12+0.075*Float(rank-1)
        }
        return max(0,Int(rate*factor+hashF(l.id*809+settings.hour*37)))
    }
    private mutating func produce(_ i:Int,_ lots:inout [Lot],_ b:inout TradeBook,
                                  capacity:Int) {
        let l=lots[i],p=l.product
        guard !l.isBuffer else{return}
        // A repair is performed against an order. A workshop holds spare
        // parts, never an inventory of completed future appointments.
        let workshop=l.industry == .autoRepair
        if p == .cloudCompute && l.industry == .cloudDistrict {
            // Installed cards last 168 productive hours. Connectivity is a
            // running input. Idle racks neither wear out nor mint compute.
            let available=b.firms[i].computeHours ?? 0
            let count=min(capacity,l.stock[.connectivity] ?? 0,max(0,capacity*6-(l.stock[p] ?? 0)))
            if count>0 && (available>0 || (l.stock[.gpuBoard] ?? 0)>0) {
                if available==0 {lots[i].stock[.gpuBoard,default:0]-=1;consumed+=1}
                b.firms[i].computeHours=(available==0 ? 168:available)-1
                lots[i].stock[.connectivity,default:0]-=count
                lots[i].stock[p,default:0]+=count;produced+=count
                b.firms[i].manufactured=count;b.prices[p]?.produced+=count
            }
        }else if l.provision && !workshop {
            let recipe=l.recipe
            let output=p.fixedSite ? 1:max(1,recipe.count)
            let limit=p.fixedSite ? 1:(l.dispatchYard?.capacity ?? max(80,capacity*6))
            let room=max(0,limit-(l.stock[p] ?? 0))
            var count=min(capacity,room/output)
            for ingredient in recipe {count=min(count,l.stock[ingredient] ?? 0)}
            if count>0 {
                if recipe.isEmpty {mined+=count}
                for ingredient in recipe {lots[i].stock[ingredient,default:0]-=count}
                // A mission or a hull is one completed unit, not three ships.
                if p.fixedSite {consumed+=count*(recipe.count-1)}
                let result=count*output
                produced+=result;lots[i].stock[p,default:0]+=result
                b.firms[i].manufactured=result;b.prices[p]?.produced+=result
            }
        }
    }
    private func shelfPrice(_ l:Lot,firm:Enterprise,quotes:[Product:Quotation])->Int64 {
        let p=l.product
        let markup=firm.perUnit ?? (l.storefront ? 1.86:l.kind == .hotel ? 1.69:1.14)
        var base=quotes[p]?.price ?? p.value
        if l.kind == .leisure || l.kind == .hotel {
            // No wholesale bid for a room is not a discount on the food
            // and linen consumed to prepare it. Quote per output unit.
            let inputs=l.recipe
            let cost=inputs.reduce(Int64(0)){$0+(quotes[$1]?.price ?? $1.value)}
            base=max(base,cost/Int64(max(1,inputs.count)))
        }
        return Int64((Double(base)*Double(markup)).rounded())
    }
    private mutating func sell(_ i:Int,_ lots:inout [Lot],_ b:inout TradeBook,capacity:Int,ask:Int64) {
        let l=lots[i],p=l.product
        guard !l.isBuffer else{return}
        let workshop=l.industry == .autoRepair
        let shelf:Product=workshop ? .autoParts:p
        let supply=l.stock[shelf] ?? 0
        let retail=b.desk.actual ? b.market.clearingPrice(l,ask:ask):ask
        let (sold,missed)=supply==0 ? (0,0):b.market.allocate(l,price:retail,stock:supply,capacity:workshop ? capacity:capacity*3)
        b.firms[i].missed=missed
        b.firms[i].counter=sold
        if sold>0 {
            let sales=Int64(sold)*retail
            lots[i].stock[shelf,default:0]-=sold;consumed+=sold
            if workshop {
                b.firms[i].manufactured=sold;b.prices[p]?.produced+=sold
            }
            b.firms[i].ledger.retail+=sales;b.totals.retail+=sales
            if l.storefront,!p.service,b.desk.actual {
                b.handling.pack(district:l.district,network:b.market.network[l.road] ?? -l.road,
                                client:i,units:sold,value:sales,accounts:&b.firms)
            }
            b.prices[p]?.sold+=sold
        }
        if let optional=l.supportService,optional == .foundationModel ? b.firms[i].manufactured>0:sold>0 {
            let hours=b.firms[i].subscriptionHours ?? 0
            if hours>0 {b.firms[i].subscriptionHours=hours-1}
            else if (l.stock[optional] ?? 0)>0 {
                lots[i].stock[optional,default:0]-=1
                consumed+=1;b.firms[i].subscriptionHours=optional == .mobileSettlement ? 23:7
            }
        }
    }
    private mutating func exportServices(_ i:Int,_ lots:inout [Lot],_ b:inout TradeBook,
                                         capacity:Int,customs policy:FreightPolicy) {
        let l=lots[i],p=l.product
        if p.digital && p != .policyAdvice && !l.isBuffer && policy.exports {
            let access=l.delivery?.businessAccess ?? 1
            let orders=Float(0.61)+0.22*hashF(l.id*3+b.desk.hour/24)
            let clients=Float(capacity)*access*orders*Float(max(1,l.recipe.count))
            let quantity=min(l.stock[p] ?? 0,Int(clients+hashF(l.id*487+b.desk.hour*17)))
            if quantity>0 {
                let revenue=p.value*Int64(quantity)*86/100,duty=revenue*Int64(policy.exportDuty)/100
                b.firms[i].ledger.outside+=revenue;b.firms[i].ledger.shipping+=duty
                b.firms[i].dispatched=(b.firms[i].dispatched ?? 0)+quantity;b.totals.duty+=duty
                lots[i].stock[p,default:0]-=quantity;exported+=quantity;b.prices[p]?.outbound+=quantity
                b.prices[p]?.offered-=quantity
            }
        }
    }
    @discardableResult
    mutating func clear(_ lots:inout [Lot],graph:StreetGraph,conditions c:TradeConditions)->[OutsideLink] {
        let policy=customs
        let network=IndustryNetwork(lots)
        var b=TradeBook(lots,conditions:c,quotes:quotes,graph:graph)
        var desk=ShippingDesk(lots,graph:graph,conditions:c,policy:policy)
        deliveries(&lots,desk:desk,accounts:&b)
        var orders=[CargoOrder](),optionalOrders=[CargoOrder](),trading=[(Int,Int,Int64)](),digital=[(Int,Int)]()
        let start=lots.isEmpty ? 0:c.hour*173%lots.count
        orders.reserveCapacity(lots.count/6)
        for k in lots.indices {
            let i=(k+start)%lots.count
            let l=lots[i]
            guard l.trading else{continue}
            let cap=limit(l,firm:b.firms[i],settings:c,network:network)
            guard cap>0 else{continue}
            let product=l.product
            if product.digital {digital.append((i,cap))}
            produce(i,&lots,&b,capacity:cap)
            let ask=shelfPrice(l,firm:b.firms[i],quotes:b.prices)
            trading.append((i,cap,ask))
            if !l.isBuffer {
                let workshop=l.industry == .autoRepair
                let available=lots[i].stock[workshop ? .autoParts:product] ?? 0
                b.market.offer(l,price:ask,quantity:min(available,workshop ? cap:cap*3))
            }
        }
        for (i,cap,ask) in trading {
            sell(i,&lots,&b,capacity:cap,ask:ask)
            let l=lots[i],product=l.product
            if product == .merchantShip,l.industry == .dryDock,policy.exports,
               c.hour%24==l.id%24,lots[i].stock[product,default:0]>0,
               let k=desk.gates.indices.first(where:{
                   let gate=desk.gates[$0]
                   return gate.link.mode == .seaLane && gate.outbound>0 &&
                        desk.connection(desk.stations[i],gate.corridor,seller:i) != nil
               }) {
                // Hand over at the port. A delivered vessel never becomes
                // a box of road freight or consumes another carrier's hold.
                let price=product.value,duty=price*Int64(policy.exportDuty)/100
                b.firms[i].ledger.outside+=price;b.firms[i].ledger.shipping+=duty
                b.firms[i].dispatched=1;b.totals.duty+=duty;b.prices[product]?.outbound+=1
                lots[i].stock[product,default:0]-=1;exported+=1
                desk.gates[k].outbound-=1;desk.gates[k].link.lastOut+=1
            }
            if !b.institutions.isEmpty,!l.isBuffer,let region=graph.component[l.road],
               let demand=b.institutions[region]?[product],demand>0 {
                let n=min(demand,lots[i].stock[product] ?? 0)
                if n>0 {
                    b.institutions[region]?[product]=demand-n
                    b.firms[i].ledger.publicContracts=Int64(n)*product.value
                    b.firms[i].dispatched=n;b.prices[product]?.sold+=n
                    lots[i].stock[product,default:0]-=n;consumed+=n
                }
            }
            var needs=l.ingredientsToBuy
            if product == .fish && c.fishing.contains(l.id) {needs=[]}
            if let service=l.supportService,(b.firms[i].subscriptionHours ?? 0)<=2,service == .foundationModel ? network.models:network.payments {
                needs.append(service)
            }
            for p in needs {
                let stock=lots[i].stock[p] ?? 0
                let card=p == .gpuBoard && product == .cloudCompute
                if card && (b.firms[i].computeHours ?? 0)>12 {continue}
                let optional=l.supportService==p
                // Stock against expected use, not an invariant forty-eight
                // units per application. Retail turns smaller batches faster,
                // while large plants can procure a full manufacturing run.
                let shop=c.actual && ((l.storefront && !l.makesOnSite) || l.kind == .hotel || l.kind == .leisure)
                let target=shop ? clamp(cap/12,4,24):clamp(cap,5,128)
                let nominal=card || optional ? 1:l.isBuffer ? policy.protectedStock:target
                let low=l.procurement == .extraSafetyStock ? nominal*2:nominal
                if stock>=low {continue}
                let code=TradeBook.code(l.id,p)
                if let n=b.queued[code],n>=low-stock {continue}
                let high=card || optional ? 1:l.isBuffer ? low*3:low*2
                let batch=shop ? low:!c.actual || l.isBuffer ? 48:clamp(cap,48,128)
                let scarce=c.actual && (quotes?[p]?.pressure ?? 0)>0.65 && !p.digital
                let tranche=scarce ? min(batch,max(4,cap/12)):batch
                let amount=min(tranche,max(0,high-stock-(b.queued[code] ?? 0)))
                if amount>0 {
                    let order=CargoOrder(item:p,site:i,wanted:amount,reserve:low)
                    if optional {optionalOrders.append(order)}else{orders.append(order)}
                }
            }
            if l.product.digital || !l.storefront {
                let reserve=l.isBuffer ? policy.protectedStock/3:0
                b.prices[product]?.offered+=max(0,(lots[i].stock[product] ?? 0)-reserve)
            }
        }
        for region in b.institutions.values {
            for (product,n) in region {b.prices[product]?.shortage+=n}
        }
        var suppliers=OfferIndex(lots,policy:policy)
        // A buffer replenishes after producers and points of sale. It
        // cannot displace the final buyer of a scarce load it would resell.
        for order in orders where !lots[order.site].isBuffer {
            buy(order,&lots,graph:graph,desk:&desk,accounts:&b,offers:&suppliers)
        }
        for order in orders where lots[order.site].isBuffer {
            buy(order,&lots,graph:graph,desk:&desk,accounts:&b,offers:&suppliers)
        }
        // Required inputs clear before optional subscriptions and exports.
        for order in optionalOrders where suppliers.available[order.item,default:0]>0 {
            buy(order,&lots,graph:graph,desk:&desk,accounts:&b,offers:&suppliers)
        }
        for (i,cap) in digital {exportServices(i,&lots,&b,capacity:cap,customs:policy)}
        // Local maintenance contractors pick up spare materials after
        // production orders. Consume on handover, before exporting surplus.
        if !b.maintenance.isEmpty {
            for (i,cap,_) in trading {
                let l=lots[i],p=l.product
                guard l.kind == .works,let stock=l.stock[p],stock>0,
                      let connection=graph.component[l.road] else{continue}
                switch p {
                case .concrete,.stone,.minerals,.lumber,.steel,.metal,.chemicals,
                     .plastic,.textiles,.furniture,.electronics:break
                default:continue
                }
                let key=TradeBook.Area(district:l.district,network:connection)
                guard let budget=b.maintenance[key] else{continue}
                let price=b.prices[p]?.price ?? p.value
                let count=min(Int(budget/price),stock,cap)
                guard count>0 else{continue}
                let amount=Int64(count)*price
                b.maintenance[key]=budget-amount
                b.firms[i].ledger.repairs=amount
                b.firms[i].dispatched=(b.firms[i].dispatched ?? 0)+count
                b.prices[p]?.sold+=count;b.prices[p]?.wanted+=count
                lots[i].stock[p,default:0]-=count;consumed+=count
            }
        }
        if policy.exports && !desk.gates.isEmpty {
            for (i,_,_) in trading {
                if incoming.count>=capacity {break}
                let l=lots[i],p=l.product
                if l.storefront || p.service || (b.queued[TradeBook.code(-l.id,p)] ?? 0)>0 {continue}
                let high=l.isBuffer ? policy.protectedStock*3:min(32,(l.dispatchYard?.capacity ?? 96)/3)
                guard let stock=l.stock[p],stock>high,let (gate,route)=desk.gateway(graph,site:i,outward:true,item:p) else{continue}
                var n=min(48,desk.gates[gate].outbound,stock-high/2)
                let note=desk.gates[gate].book(p,count:&n,outward:true)
                let air=desk.gates[gate].bookAir(p,count:&n,outward:true)
                guard n>0 else{continue}
                b.dispatch(i,p,n,lots:&lots)
                desk.gates[gate].outbound-=n;desk.gates[gate].link.lastOut+=n
                order(p,n,from:l.id,to:0,route:route,price:p.value*92/100,portal:desk.gates[gate].link.id,sea:note,air:air,accounts:&b)
            }
        }
        b.finish(&lots)
        // The registry debits the fund on the next real household cycle.
        // Never transfer an old statement again when reopening a save.
        if c.actual,let paid=b.totals.dividends {dividendFund=(dividendFund ?? 0)+paid}
        posted=b.totals;quotes=b.prices
        var next=demand ?? DemandCurve()
        next.update(lots,books:b.totals,rates:c);demand=next
        var links=c.links
        for station in desk.gates {
            if let i=links.firstIndex(where:{$0.id==station.link.id}){links[i]=station.link}
        }
        return links
    }
}
