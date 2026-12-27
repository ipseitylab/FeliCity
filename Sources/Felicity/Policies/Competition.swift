import Foundation

/// Economic simulation rules. A site represents an operating subsidiary.
/// Ownership survives a change of activity. An independent spin-off keeps
/// its own employees, cash, orders, inventory and operating history.
struct CompanyControl:Codable,Equatable,Sendable {
    var parent:Int
    var dailyLocal:Double=0
    var measured:Product?
    var fine:Int64=0
    var sanctioned:Int?
    var separated:Int?
    var valid:Bool {
        (0...6).contains(parent) && (0...1e15).contains(dailyLocal) &&
        (0...100_000_000_000).contains(fine) && (0...51_000_000).contains(sanctioned ?? 0) &&
        (0...51_000_000).contains(separated ?? 0)
    }
    static func foundingParent(_ l:Lot)->Int {
        guard let b=l.industry,b != .policyInstitute else{return 0}
        // Related divisions often co-locate. Independent entrants and rival
        // groups also participate, including in the same line of business.
        let core:Int=switch b {
        case .internetHub,.aiStudio,.dataLab,.modelLab,.cloudDistrict,.softwareCampus:1
        case .chipDesign,.acceleratorLab,.chipPark,.opticsWorks,.displayWorks,.phoneFactory,.phoneShop:2
        case .financialInfo,.financialCentre,.mobilePay,.consultancy:3
        case .gameStudio,.creativeStudio,.mediaQuarter,.soundStage:4
        case .lifeScience,.researchPark,.pharmaceutical,.thinkTank:5
        case .evDealer,.evFactory,.autoWorks,.autoRepair,.shipbuilding,.dryDock,.orbitalPark,.spaceport:6
        default:0
        }
        if core==0 {return 0}
        switch l.id%7 {
        case 0:return 0
        case 4,5:return core==1 ? 2:1
        default:return core
        }
    }
    mutating func record(_ ledger:CompanyStatement,product:Product) {
        if measured != product {dailyLocal=0;measured=product}
        // Exponentially weighted domestic turnover. No exports, stock values,
        // grants, unfilled orders or market capitalisation enter the shares.
        dailyLocal=min(1e15,max(0,dailyLocal*(23.0/24)+Double(ledger.local+ledger.retail+(ledger.publicContracts ?? 0))))
    }
}

extension Lot {
    var owner:Int {industry == .policyInstitute ? 0:enterprise?.control?.parent ?? CompanyControl.foundingParent(self)}
    var supportService:Product? {
        if storefront || kind == .hotel || kind == .leisure {return .mobileSettlement}
        guard kind.primary == .business else{return nil}
        switch product {
        case .aiService,.foundationModel,.cloudCompute,.policyAdvice:return nil
        default:return .foundationModel
        }
    }
    var hasSubscription:Bool {
        guard let supportService else{return false}
        return (stock[supportService] ?? 0)>0 || (enterprise?.subscriptionHours ?? 0)>0
    }
    var linkedInputs:[Product] {ingredientsToBuy+(supportService.map{[$0]} ?? [])}
}

struct IndustryNetwork {
    private var portfolio=[Int:Set<Product>]()
    private var competitors=[Product:Set<Int>]()
    var models=false,payments=false
    init(_ lots:[Lot]) {
        for l in lots where l.trading && !l.isBuffer && l.active && l.workers>0 && l.enterprise?.solvent != false {
            let p=l.product
            if p == .foundationModel {models=true}
            if p == .mobileSettlement {payments=true}
            guard l.industry != nil,l.industry != .policyInstitute else{continue}
            let owner=l.owner
            if owner>0 && !l.storefront {portfolio[owner,default:[]].insert(p)}
            competitors[p,default:[]].insert(owner==0 ? -l.id:owner)
        }
    }
    func efficiency(_ lot:Lot,hour:Int)->Float {
        guard lot.industry != nil else{return 1}
        var factor:Float=1
        if let products=portfolio[lot.owner],lot.linkedInputs.contains(where:products.contains) {factor+=0.1}
        if let n=competitors[lot.product]?.count {factor+=0.02*Float(min(3,n-1))}
        if let split=lot.enterprise?.control?.separated {
            factor-=0.16*clamp(1-Float(hour-split)/168,0,1)
        }
        return factor
    }
}

enum CompetitionAction:String {case corporateFine,breakUp}
struct CompetitionReview {
    struct Line {
        let product:Product
        var turnover:Double=0
        var share:Double=0
        var hhi=0
    }
    struct Group {
        let id:Int
        var members=[Int]()
        var markets=[Line]()
        var exposed=0,workers=0
        var eligible=false
        var assessment:Int64=0
        var cooldown=0
        var concentration:Double {markets.first?.share ?? 0}
        var pending:Int64=0
        var turnover:Double {markets.reduce(0){$0+$1.turnover}}
        var canFine:Bool {eligible && assessment>0 && cooldown==0 && pending==0}
        var canDivide:Bool {eligible && members.count>1 && pending==0}
    }
    var groups=[Group]()
    var cityEfficiency:Float=1
    static func charge(_ l:Lot)->Int64 {
        guard let control=l.enterprise?.control,control.measured==l.product,l.active,l.enterprise?.solvent==true else{return 0}
        return min(100_000_000_000,max(0,l.cash)/5,Int64(control.dailyLocal*0.05))
    }
    init(_ town:Town) {
        let network=IndustryNetwork(town.lots)
        var parents=[Int:Group](),revenues=[Product:[Int:Double]]()
        var total:Float=0,staff:Float=0
        for i in town.lots.indices {
            let l=town.lots[i]
            guard l.trading,!l.isBuffer,l.industry != .policyInstitute else{continue}
            let owner=l.owner,control=l.enterprise?.control,p=l.product
            if l.active && l.enterprise?.solvent != false {
                if l.industry != nil {
                    total+=Float(l.workers)*network.efficiency(l,hour:town.hour)
                    staff+=Float(l.workers)
                }
                if control?.measured==p,let revenue=control?.dailyLocal,revenue>=1 {
                    revenues[p,default:[:]][owner==0 ? -l.id:owner,default:0]+=revenue
                }
            }
            if owner==0 {continue}
            if parents[owner]==nil {parents[owner]=Group(id:owner)}
            parents[owner]?.members.append(i)
            parents[owner]?.workers+=l.workers
            parents[owner]?.assessment+=Self.charge(l)
            parents[owner]?.pending+=control?.fine ?? 0
            if let last=control?.sanctioned {
                let remain=max(0,last+720-town.hour)
                if remain>(parents[owner]?.cooldown ?? 0) {parents[owner]?.cooldown=remain}
            }
        }
        cityEfficiency=staff>0 ? total/staff:1
        for id in parents.keys.sorted() {
            guard var group=parents[id] else{continue}
            let products=Set(group.members.map{town.lots[$0].product})
            for p in products {
                let sales=revenues[p] ?? [:],revenue=sales[id] ?? 0
                let sum=sales.values.reduce(0,+)
                let shares=sum>0 ? sales.values.map{$0/sum}:[]
                let hhi=Int((shares.reduce(0){$0+$1*$1}*10000).rounded())
                let share=sum>0 ? revenue/sum:0
                group.markets.append(Line(product:p,turnover:revenue,share:share,hhi:hhi))
                if share>=0.60 && revenue>=Double(p.value)*3 && hhi>=2500 {group.eligible=true}
            }
            group.markets.sort{$0.share==$1.share ? $0.product.rawValue<$1.product.rawValue:$0.share>$1.share}
            group.exposed=town.lots.lazy.filter{$0.trading && $0.active && $0.owner != id && $0.linkedInputs.contains(where:products.contains)}.count
            groups.append(group)
        }
        groups.sort{$0.concentration==$1.concentration ? $0.id<$1.id:$0.concentration>$1.concentration}
    }
}

extension Town {
    @discardableResult mutating func enforceCompetition(_ action:CompetitionAction,group id:Int)->Bool {
        guard let group=CompetitionReview(self).groups.first(where:{$0.id==id}),
              action == .corporateFine ? group.canFine:group.canDivide else{return false}
        for i in group.members {
            var firm=lots[i].enterprise ?? Enterprise()
            var control=firm.control ?? CompanyControl(parent:id)
            switch action {
            case .corporateFine:
                control.fine=CompetitionReview.charge(lots[i]);control.sanctioned=hour
            case .breakUp:
                control.parent=0;control.separated=hour
            }
            firm.control=control;lots[i].enterprise=firm
        }
        return true
    }
}
