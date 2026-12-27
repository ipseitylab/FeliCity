import SwiftUI
import simd

struct GradePanel:View {
    @ObservedObject var s:Studio
    var primary:Color {StudioPalette.amber}
    func t(_ id:String)->String {s.text(id)}
    var value:String {
        if let item {return String(format:"%.1f m",item.point.y)}
        switch s.gradeInput.datum {
        case .holdLevel:return t("holdLevel")
        case .relativeTerrain:return String(format:"%+.1f m",s.gradeInput.height)
        case .gradePercent:return String(format:"%+.1f %%",s.gradeInput.grade)
        case .absoluteDatum:return String(format:"%.1f m",s.gradeInput.elevation)
        }
    }
    var item:SurveyStake? {
        if let i=s.selectedStake,s.alignment.stakes.indices.contains(i){return s.alignment.stakes[i]}
        return nil
    }
    var setup:some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:5) {
                ForEach(Formation.allCases,id:\.self){form in
                    Button{s.editFormation(form)}label:{
                        VStack(spacing:5){
                            Image(systemName:form.icon).font(.system(size:14))
                            Text(t(form.rawValue)).instrument(11).lineLimit(1).minimumScaleFactor(0.76)
                        }.frame(maxWidth:.infinity,minHeight:44)
                    }.buttonStyle(TouchPoint(on:(((s.selectedStake ?? 0)>0 ? item?.incoming:nil) ?? s.gradeInput.form) == form,hue:primary))
                }
            }
            HStack(spacing:4){
                ForEach(ElevationReference.allCases,id:\.self){datum in
                    Button{
                        if datum == .absoluteDatum,s.gradeInput.datum != datum {
                            s.gradeInput.elevation=((s.alignment.stakes.last?.point.y ?? s.city.rig.camera.focus.y)*2).rounded()/2
                        }
                        s.selectedStake=nil;s.gradeInput.datum=datum;s.refreshNeeded=true
                    }label:{
                        Text(t(datum.rawValue)).instrument(11.5).lineLimit(1).minimumScaleFactor(0.75)
                            .frame(maxWidth:.infinity,minHeight:27)
                    }.buttonStyle(TouchPoint(on:s.gradeInput.datum==datum && item==nil,hue:primary))
                }
            }
            HStack(spacing:7){
                ForEach([-5,-0.5] as [Float],id:\.self){d in adjust(d)}
                Text(value).instrument(12.5,weight:.bold).monospacedDigit().foregroundStyle(primary).frame(maxWidth:.infinity)
                ForEach([0.5,5] as [Float],id:\.self){d in adjust(d)}
            }
            HStack {
                Picker(t("profileSnap"),selection:$s.gradeInput.level){
                    ForEach(PickLevel.allCases,id:\.self){p in Text(t(p.rawValue)).tag(p)}
                }.controlSize(.small).onChange(of:s.gradeInput.level){s.refreshNeeded=true}
                Toggle(t("smoothRoute"),isOn:$s.alignment.curved).toggleStyle(.switch).controlSize(.mini)
                    .onChange(of:s.alignment.curved){s.previewAlignment(s.alignment)}
            }.font(.caption)
        }
    }
    func adjust(_ change:Float)->some View {
        Button{s.offsetStake(change)}label:{
            Text(String(format:abs(change)>1 ? "%+.0f":"%+.1f",change)).instrument(12).frame(width:38,height:25)
        }.buttonStyle(TouchPoint()).disabled(item==nil && s.gradeInput.datum == .holdLevel)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:8){
            setup
            if !s.alignment.stakes.isEmpty {
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:4){
                        Button{s.selectStake(nil)}label:{
                            Text(t("nextStake")).instrument(11.5).padding(.horizontal,6).frame(height:26)
                        }.buttonStyle(TouchPoint(on:item==nil,hue:primary))
                        ForEach(s.alignment.stakes.indices,id:\.self){i in
                            Button{s.selectStake(i)}label:{
                                Text("\(i+1)").instrument(11.5).frame(width:28,height:26)
                            }.buttonStyle(TouchPoint(on:s.selectedStake==i,hue:primary))
                        }
                    }
                }
                if let path=s.draft.paths.first,path.count>1 {
                    VerticalSection(guide:path,ground:s.city.land).frame(height:66)
                }
            }
            Text(t(item==nil ? "stakeHelp":"stakeAdjust")).instrument(11.5).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:6){
                Button{s.buildProfile()}label:{
                    Label(t("buildProfile"),systemImage:"checkmark").instrument(12,weight:.semibold).frame(maxWidth:.infinity,minHeight:30)
                }.buttonStyle(TouchPoint(on:true,hue:primary)).disabled(s.alignment.stakes.count<2 || s.busy)
                BadgeButton(symbol:"delete.left",title:t("remove"),extent:29){s.removeStake()}
                BadgeButton(symbol:"xmark",title:t("cadEscape"),extent:29){s.cancel()}
            }
        }.padding(10).recess(13)
    }
}
