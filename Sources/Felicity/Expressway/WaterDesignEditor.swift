import SwiftUI

struct WaterDesignEditor:View {
    @ObservedObject var s:Studio
    private var h:HUD{HUD(s:s)}
    private var spec:WaterDesign{s.section.water ?? WaterDesign(.surveySpan)}
    private func set(_ mutate:(inout WaterDesign)->Void) {
        var next=spec;mutate(&next)
        s.section.water=next.form == .surveySpan ? nil:next
    }
    var systemField:ChoiceField<WaterStructure>{
        ChoiceField(s,s.text("bridgeFamily"),hint:s.text("selectSpanSystem"),
                    selection:Binding(get:{spec.form},set:{v in set{$0=WaterDesign(v)}}),
                    choices:WaterStructure.allCases){form in
            let bounds=form.limits
            let span=form.permanent ? "\(bounds.lowerBound) – \(bounds.upperBound) m":s.text(form == .localBeam ? "beamUse":"surveyUse")
            return GameOption(s.text(form.rawValue),"water.waves",span,hue:StudioPalette.sky,
                              badge:form.permanent ? "↕ \(form.suggestedHeight) m":"",bridge:form)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:7){
            systemField
            if spec.form.permanent {
                h.numeric("principalSpan",spec.mainLength,spec.form.limits,step:5,unit:" m"){v in set{$0.mainLength=v}}
                h.numeric("mainHeight",spec.clearHeight,6...95,unit:" m"){v in set{$0.clearHeight=v}}
                h.numeric("spanLocation",spec.position,10...90,step:1,unit:"%"){v in set{$0.position=v}}
            }
            if spec.form != .surveySpan || !s.draft.survey.civil.openings.isEmpty {
                Text(s.text(spec.form == .localBeam ? "bridgeLowHint":"bridgeFixedHint"))
                    .font(.system(size:11)).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}
