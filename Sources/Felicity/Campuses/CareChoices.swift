import SwiftUI

struct CareChoices:View {
    @ObservedObject var s:Studio
    let district:Int?
    @State private var draft:InsuranceShares?
    @State private var lock:CarePayer?
    @State private var moving=false
    @State private var details=false
    private var h:HUD {HUD(s:s)}
    private var town:Town {s.city.town}
    private func t(_ key:String)->String{s.text(key)}
    private var current:HealthPolicy? {district.map{town.districts[$0].health} ?? town.cityPolicy.health}
    private var policy:HealthPolicy {current ?? town.cityPolicy.health ?? .publicInsurance}
    private var stored:InsuranceShares? {district.map{town.districts[$0].insurance} ?? town.council?.insurance}
    private var rates:InsuranceShares {draft ?? town.insurance(district)}
    private var local:Bool {district==nil || current != nil}
    private func color(_ who:CarePayer)->Color {
        switch who {case .patient:StudioPalette.sky;case .employer:StudioPalette.amber;case .government:StudioPalette.aqua}
    }
    private func submit(_ next:InsuranceShares?) {
        defer{draft=nil}
        guard local,next?.valid != false,stored != next else{return}
        s.adopt(.shares(district,stored,next))
    }
    private func payer(_ who:CarePayer)->some View {
        let held=lock==who
        return HStack(spacing:6) {
            Image(systemName:who.icon).foregroundStyle(color(who)).frame(width:15)
            Text(t(who.label)).lineLimit(1).minimumScaleFactor(0.69).frame(width:69,alignment:.leading)
            Slider(value:Binding(get:{Double(rates[who])},set:{v in
                let proposal=rates.setting(who,to:Int(v.rounded()),locking:lock)
                if moving {draft=proposal}else{submit(proposal)}
            }),in:0...100,step:1,onEditingChanged:{started in
                moving=started
                if !started,let draft {submit(draft)}
            }).tint(color(who)).controlSize(.small).disabled(held)
                .accessibilityLabel(t(who.label))
            Text("\(rates[who])%").monospacedDigit().foregroundStyle(color(who)).frame(width:37,alignment:.trailing)
            Button{lock=held ? nil:who}label:{
                Image(systemName:held ? "lock.fill":"lock.open").foregroundStyle(held ? color(who):dim)
                    .frame(width:23,height:23).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(t(held ? "payerRelease":"payerLock")+t(who.label))
                .help(t(held ? "payerRelease":"payerLock"))
        }.instrument(11.6)
    }
    private var allocation:some View {
        GeometryReader{p in
            HStack(spacing:0){
                ForEach(CarePayer.allCases,id:\.self){k in
                    color(k).frame(width:p.size.width*CGFloat(rates[k])/100)
                }
            }
        }.frame(height:6).clipShape(Capsule())
    }
    private func account(_ category:InsuranceClass)->some View {
        let contract=CoverageTerms(subscriber:category,policy:policy,shares:rates)
        let payment=contract.premium
        return GridRow{
            Text(t(category.label)).foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.7)
            Text(h.preciseMoney(payment.resident))
            Text(h.preciseMoney(payment.total))
            Text("\(contract.covered)%").foregroundStyle(category == .individual ? StudioPalette.amber:accent)
        }
    }
    private var sheet:some View {
        Grid(alignment:.trailing,horizontalSpacing:7,verticalSpacing:4) {
            GridRow{
                Text(t("careMember")).gridColumnAlignment(.leading)
                Text(t("ownPremium"))
                Text(t("grossPremium"))
                Text(t("coverRate"))
            }.foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.69)
            account(.employed)
            account(.individual)
            account(.civilService)
        }.instrument(11.2).monospacedDigit().frame(maxWidth:.infinity,alignment:.leading)
    }
    private var ledger:some View {
        let spent=town.healthFund?.lastDay(town.hour,ward:district) ?? HealthSpending()
        return VStack(alignment:.leading,spacing:5){
            h.row("paidPersonal",h.preciseMoney(spent.premium.resident))
            h.row("careEmployerPaid",h.preciseMoney(spent.premium.employer))
            h.row("paidGovernment",h.preciseMoney(spent.premium.government))
            h.row("civilCover",h.preciseMoney(spent.premium.civil))
            h.row("pooledBenefit",h.preciseMoney(spent.insurance),accent)
            let balance=town.healthFund?.balance ?? 0
            h.row("carePoolBalance",h.preciseMoney(balance),balance<0 ? StudioPalette.coral:accent)
        }.padding(.top,5)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            h.title("healthFunding","cross.case.fill")
            Picker(t("healthFunding"),selection:Binding(get:{district==nil ? Optional(policy):current},
              set:{value in draft=nil;lock=nil;s.adopt(.medicine(district,current,value))})){
                if district != nil {Text(t("followCity")).tag(HealthPolicy?.none)}
                ForEach(HealthPolicy.allCases,id:\.self){v in Text(t(v.rawValue)).tag(Optional(v))}
            }.labelsHidden().pickerStyle(.segmented)
            if policy == .publicInsurance {
                allocation
                VStack(spacing:2) {
                    ForEach(CarePayer.allCases,id:\.self){k in payer(k)}
                }.disabled(!local)
                HStack {
                    Text(t(local ? "shareSum":"shareLocal")).font(.caption).foregroundStyle(dim)
                    Spacer(minLength:4)
                    if local {
                        Button(t(district==nil ? "careReset":"useMainShares")){lock=nil;submit(nil)}
                            .controlSize(.small).disabled(stored==nil)
                    }
                }
                Divider()
                sheet
                Text(t("insuranceRules")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                DisclosureGroup(t("careDay"),isExpanded:$details){ledger}.instrument(11.7)
            }else{
                let publicOnly=policy == .universalCare
                h.row(publicOnly ? "carePublic":"carePatient","100%",publicOnly ? accent:StudioPalette.sky)
            }
        }.padding(10).recess(12).onChange(of:district){_,_ in draft=nil;lock=nil}
    }
}
extension HUD {
    func preciseMoney(_ cents:Int64)->String {
        let n=cents.magnitude
        return (cents<0 ? "−₣":"₣")+(n/100).formatted()+"."+String(format:"%02d",Int(n%100))
    }
}
extension CampusPanel {
    @ViewBuilder func clinical(_ group:Campus,_ office:HealthSystem)->some View{
        let stock=town.members(group.id)
        let ids=Set(stock.compactMap{$0.wing?.specialty})
        let choices=Specialty.allCases.filter{ids.contains($0)}
        let key=choices.contains(choice.specialty) ? choice.specialty:choices.first ?? .generalCare
        let team=office.teams[key] ?? MedicalTeam()
        let visiting=team.expertUntil>town.hour
        let policies=town.cityPolicy.health ?? .publicInsurance
        let cost=team.price(key)
        let beds=office.admissions.filter{$0.unit==key}.count
        let qualified=stock.contains{$0.wing?.specialty==key && $0.wing?.unit != .bedTower}
        CareChoices(s:s,district:nil)
        if choices.isEmpty {
            note("careSetup",StudioPalette.amber)
        }else{
            separator("medicalField","stethoscope")
            HStack{
                ChoiceField(s,t("medicalField"),selection:Binding(get:{key},set:{s.campus.specialty=$0}),choices:choices,card:s.departmentCard)
                Merit(level:team.stars)
            }
            HStack {
                GaugeLabel(title:t("careCases"),value:team.consultations.formatted(),icon:"person.2.fill",color:tone)
                Spacer()
                GaugeLabel(title:t("careBeds"),value:"\(beds) / \(team.beds)",icon:"bed.double.fill",color:StudioPalette.sky)
                Spacer()
                GaugeLabel(title:t("careQuality"),value:"\(team.quality)%",icon:"heart.text.square",color:StudioPalette.coral)
            }.padding(10).recess(11)
            if !qualified {note("careNoClinic",StudioPalette.amber)}
            h.row("careConsultFee",h.money(cost),tone)
            let plan=CoverageTerms(subscriber:.employed,policy:policies,shares:town.insurance())
            h.row("careEstimated",h.money(cost-plan.refund(cost)))
            if policies == .publicInsurance {
                let independent=CoverageTerms(subscriber:.individual,policy:policies,shares:town.insurance())
                h.row("careEstIndependent",h.money(cost-independent.refund(cost)))
            }
            if team.ceiling>100 {
                h.intSlider("careFeeFactor",Binding(get:{min(team.requestedRate,team.ceiling)},set:{v in
                    s.updateMedical(key,at:group.id){$0.requestedRate=v}
                }),50...Float(team.ceiling),5)
            }else{note("careAdvance")}
            HStack{
                h.chip(visiting ? "endConsult":"visitingExpert",visiting){
                    s.updateMedical(key,at:group.id){$0.expertUntil=visiting ? 0:town.hour+1+HealthSystem.expertContract}
                }.disabled(!qualified)
                Text(visiting ? "\(team.expertUntil-town.hour) h":h.money(HealthSystem.expertHourly)+"/h").instrument(12,weight:.bold)
            }
            note("visitingTerms")
            h.row("careSubsidies",h.compactMoney(team.cityRevenue))
            h.row("pooledBenefit",h.compactMoney(team.insuranceRevenue ?? 0))
            h.row("careFeesPaid",h.compactMoney(team.patientRevenue))
            if team.waived>0 {h.row("careForgiven",h.compactMoney(team.waived))}
            h.row("careExpertTotal",h.compactMoney(office.expertCost))
            h.row("careReferral","\(team.referrals)  /  \(office.missed)")
            if let receipt=office.latest {
                separator("careLatest","doc.text")
                h.row(receipt.unit.rawValue,"#\(receipt.actor)  ·  "+t(receipt.terms.rawValue))
                h.row("careBill",h.money(receipt.amount),accent)
                h.row("carePatient",h.money(receipt.patient))
                h.row(receipt.terms == .publicInsurance ? "pooledBenefit":"carePublic",h.money(receipt.subsidy))
                if receipt.relief>0 {h.row("careForgiven",h.money(receipt.relief))}
                h.chip("resident",false){s.changeManagement(5);s.observe(receipt.actor)}
            }
        }
    }
}
