import SwiftUI

extension SpecialUse {
    var partners:[SpecialUse] {
        switch self {
        case .evFactory,.evDealer:return [.chipPark,.chipDesign,.opticsWorks]
        case .phoneFactory,.phoneShop:return [.chipPark,.chipDesign,.opticsWorks,.displayWorks]
        case .chipPark:return [.chipDesign,.acceleratorLab,.cloudDistrict,.opticsWorks]
        case .chipDesign,.acceleratorLab:return [.researchPark,.chipPark]
        case .displayWorks:return [.industrialTech,.phoneFactory]
        case .opticsWorks:return [.chipPark,.phoneFactory,.evFactory,.lifeScience]
        case .shipbuilding:return [.dryDock,.quarry,.industrialTech]
        case .dryDock:return [.shipbuilding]
        case .orbitalPark:return [.spaceport,.chipPark,.opticsWorks]
        case .spaceport:return [.orbitalPark]
        case .lifeScience:return [.pharmaceutical,.opticsWorks,.industrialTech]
        case .cloudDistrict:return [.chipPark,.internetHub,.dataLab,.modelLab]
        case .modelLab,.aiStudio,.dataLab:return [.cloudDistrict,.dataLab,.softwareCampus,.modelLab,.aiStudio].filter{$0 != self}
        case .mobilePay:return [.financialCentre,.internetHub]
        case .thinkTank,.policyInstitute:return [.consultancy,.financialInfo,.thinkTank,.policyInstitute].filter{$0 != self}
        case .consultancy:return [.researchPark,.thinkTank]
        case .financialInfo:return [.dataLab,.thinkTank]
        case .gameStudio,.soundStage:return [.creativeStudio,.soundStage,.aiStudio].filter{$0 != self}
        case .creativeStudio:return [.softwareCampus,.soundStage,.gameStudio]
        default:return []
        }
    }
}

struct IndustryLinks:View {
    @ObservedObject var s:Studio
    let branch:SpecialUse
    private func visit(_ b:SpecialUse) {
        if b.individual {s.placeIndividual(b);return}
        s.chooseCivic(.zoneUpgrade);s.changeBase(b.primary.principal)
        s.planning.method = .zonePolygon;s.planning.show=true
        s.planning.focus=b;s.planning.production=ProductionDistrict()
        s.planning.extraction=nil;s.planning.programTab=false
    }
    var body:some View {
        if branch == .spaceport {
            Text(s.text("launchFleetHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }
        if [.aiStudio,.cloudDistrict,.modelLab,.acceleratorLab,.dataLab].contains(branch) {
            Text(s.text("aiStack")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }else if branch == .mobilePay {
            Text(s.text("paymentHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        }
        if !branch.partners.isEmpty {
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:6){
                ForEach(branch.partners,id:\.self){b in
                    HUD(s:s).chip(b.label,false){visit(b)}
                }
            }
        }
    }
}

struct LaunchProgramme:View {
    @ObservedObject var s:Studio
    let lot:Lot
    private var h:HUD {HUD(s:s)}
    var body:some View {
        let town=s.city.town
        let missions=lot.stock[.launchService] ?? 0
        h.row("launchReady",String(missions))
        if let start=town.market.festival,let event=town.market.performance {
            h.row(event.kind.rawValue,"#\(event.venue)")
            if start>town.hour {h.row("eventLead","\(start-town.hour) h")}
            if event.venue==lot.id {h.row("launchAudience","\(event.attendance) / \(event.capacity)")}
        }else if EventKind.orbitalLaunch.capacity(lot)>0 && missions>0 && town.hour>=lot.born+3 {
            h.chip("publicLaunch",false){
                if s.city.town.scheduleEvent(.orbitalLaunch,after:6,at:lot.id) {s.version+=1;s.dirty=true}
            }.disabled(s.busy)
        }else{Text(s.text("needLaunch")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)}
    }
}
