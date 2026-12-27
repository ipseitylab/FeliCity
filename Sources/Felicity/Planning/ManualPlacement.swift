import Foundation
import SwiftUI
import FelicityContracts

/// A placement template is local to one catalogue entry. Its result is saved
/// on the built lot, leaving the shared catalogue and neighbours unchanged.
struct ManualPlacement:Equatable {
    let asset:BuildingAsset
    var role:Use
    var level=1
    var shell:CommunityShell?
    var lock=false,protect=false
    var overrideResidents=false,overrideJobs=false
    var homes:Int,workplaces:Int
    init(_ asset:BuildingAsset) {
        self.asset=asset
        role=asset.specialization?.target ?? asset.use
        homes=asset.housing;workplaces=asset.jobs
    }
    mutating func select(_ type:Use) {
        guard type.category != 3,asset.specialization==nil else{return}
        role=type
        let defaults=BuildingAsset(type,asset.edition)
        if !overrideResidents {homes=defaults.housing}
        if !overrideJobs {workplaces=defaults.jobs}
    }
    var modified:Bool {shell != nil || lock || protect || overrideResidents || overrideJobs || level != 1 || role != (asset.specialization?.target ?? asset.use)}
    static func allows(_ use:Use,court:Bool,yard:Bool)->Bool {
        use.category != 3 && (!court || use.primary == .residential) && (!yard || use.primary == .industrial)
    }
    func apply(_ site:inout Lot) {
        guard modified,site.kind.category != 3,site.wing==nil,site.appearance==asset else{return}
        var rules=site.customization ?? PropertyRules()
        // A permit can predate the change from one building to a court.
        // Keep the measured footprint and the resulting save consistent.
        if role != site.kind,site.license==nil,Self.allows(role,court:site.compound != nil,yard:site.yard != nil) {
            rules.exterior=site.kind
            site.kind=role
        }
        if site.compound==nil {rules.shell=shell}
        rules.levelLock=lock
        rules.protectedLease=protect
        if overrideResidents {rules.housing=clamp(homes,site.residents,2000)}
        if overrideJobs {rules.jobs=clamp(workplaces,0,3000)}
        site.level=clamp(level,1,5)
        site.license?.grade=site.level
        site.customization=rules
    }
}

struct PlacementButton:View {
    @ObservedObject var s:Studio
    @State private var show=false
    private var asset:BuildingAsset {s.selectedAsset}
    private var settings:ManualPlacement {
        guard let p=s.detailing.permit,p.asset==asset else{return ManualPlacement(asset)}
        return p
    }
    private func link<T>(_ path:WritableKeyPath<ManualPlacement,T>)->Binding<T> {
        Binding(get:{settings[keyPath:path]},set:{v in
            var p=settings;p[keyPath:path]=v;s.detailing.permit=p;s.refreshNeeded=true
        })
    }
    var body:some View {
        let h=HUD(s:s)
        BadgeButton(symbol:"slider.horizontal.3",title:s.text("manualPermit"),active:settings.modified){show.toggle()}
            .popover(isPresented:$show,arrowEdge:.top) {
                VStack(alignment:.leading,spacing:12) {
                    h.title("manualPermit","building.2")
                    h.caption(asset.label)
                    if let shell=settings.shell,s.city.decor.names.indices.contains(shell.index) {
                        h.row("packmodel",s.embeddedModelTitle(shell.index))
                    }
                    if asset.specialization==nil {
                        let fixedYard=s.planning.manualYard(asset) != nil
                        let court=asset.housingStyle(s.planning.pattern) != nil
                        let roles=Use.allCases.filter{ManualPlacement.allows($0,court:court,yard:fixedYard)}
                        Picker(s.text("manualUse"),selection:Binding(get:{roles.contains(settings.role) ? settings.role:asset.use},set:{r in
                            var p=settings;p.select(r);s.detailing.permit=p;s.refreshNeeded=true
                        })) {
                            ForEach(roles,id:\.self){k in Text(s.text(k.rawValue)).tag(k)}
                        }
                    }
                    h.intSlider("manualGrade",link(\.level),1...5,1,"")
                    h.feature("manualLock",link(\.lock))
                    h.feature("manualProtect",link(\.protect))
                    Divider()
                    h.feature("manualHomes",link(\.overrideResidents))
                    if settings.overrideResidents {h.intSlider("residents",link(\.homes),0...2000,1,"")}
                    h.feature("manualJobs",link(\.overrideJobs))
                    if settings.overrideJobs {h.intSlider("deckJobs",link(\.workplaces),0...3000,1,"")}
                    h.chip("manualReset",false){s.detailing.permit=nil;s.refreshNeeded=true}
                }.padding(16).frame(width:292).preferredColorScheme(.dark)
            }
    }
}

struct ClearancePolicy:Codable,Sendable,Equatable {
    var ruins=false,vacancy=false
    var lastCount=0
}

extension Town {
    /// Apply once per civil day before zoning growth. Don't evict an occupant,
    /// delete a site with a waybill or interrupt the fire and service response.
    @discardableResult mutating func clearAbandoned()->Int {
        guard hour%24==0,var policy=clearance,policy.ruins || policy.vacancy else{return 0}
        var reserved=Set<Int>()
        for run in publicWorks?.operations ?? [] {reserved.insert(run.provider);reserved.insert(run.destination)}
        for job in exchange.incoming {reserved.insert(job.source);reserved.insert(job.destination)}
        for order in orders?.active ?? [] {reserved.insert(order.address);reserved.insert(order.base);reserved.insert(order.shop)}
        for fire in environment.fires?.sites ?? [] where fire.burning {reserved.insert(fire.lot)}
        var removed=[Lot]()
        for l in lots {
            if removed.count>=64 {break}
            guard l.kind.category != 3,l.residents==0,l.workers==0,l.wing==nil,l.campus==nil,
                  l.customization?.protectedLease != true,!reserved.contains(l.id) else{continue}
            let bankrupt=l.enterprise?.insolventSince.map{hour-$0>=48} ?? false
            let uninhabitable=l.standardHomes>0 && (l.marketOutlook?.hardship ?? 0)>=168 && l.born+168<=hour
            if l.damaged ? policy.ruins:policy.vacancy && (bankrupt || uninhabitable) {removed.append(l)}
        }
        policy.lastCount=removed.count;clearance=policy
        guard !removed.isEmpty else{return 0}
        let ids=Set(removed.map(\.id))
        exchange.accountEdit(prior:removed,now:[])
        lots.removeAll{ids.contains($0.id)}
        setbacks.subtract(ids);services=nil
        return removed.count
    }
}
extension HUD {
    private func enabled(_ field:WritableKeyPath<ClearancePolicy,Bool>)->Binding<Bool> {
        Binding(get:{(s.city.town.clearance ?? ClearancePolicy())[keyPath:field]},set:{v in
            var p=s.city.town.clearance ?? ClearancePolicy()
            p[keyPath:field]=v;s.city.town.clearance=p;s.dirty=true;s.version &+= 1
        })
    }
    @ViewBuilder var clearancePanel:some View {
        let policy=town.clearance ?? ClearancePolicy()
        feature("manualRuins",enabled(\.ruins))
        feature("manualVacancy",enabled(\.vacancy))
        if policy.ruins || policy.vacancy {
            caption("manualClearanceHint").fixedSize(horizontal:false,vertical:true)
            row("manualCleared",String(policy.lastCount))
        }
    }
}
